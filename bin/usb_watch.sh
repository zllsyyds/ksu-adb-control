#!/system/bin/sh
# SPDX-License-Identifier: MIT
# =========================================================
# USB 数据线监听脚本
# 监听插拔事件，超时后轮询兜底；关闭操作回读确认
# 本进程由 service.sh 或 WebUI 启动，独立常驻后台
# 调用关系：由 common.sh 的 start_watcher 启动（service.sh / hotinstall.sh /
#           bin/apply.sh / ctl.sh restart-watcher 都会间接调用它）。
# 输入：$1 为模块目录（可选，不传则按脚本路径推导）；
#       每轮重新读取 config.prop 与 applist.txt。
# 输出：无标准输出；日志追加到 state/watcher.log，PID 写入 state/watcher.pid。
# 依赖：bin/common.sh、config.prop、applist.txt、系统 settings/ps/dumpsys/sysfs。
# 修改注意：保持循环内的操作轻量；不要在循环里做全量 /proc 扫描或长时间阻塞。
# =========================================================
#
MODDIR="${1:-}"
if [ -z "$MODDIR" ]; then
    # 未显式传入模块目录时，按脚本所在位置推导出模块根目录。
    MODDIR=$(cd "${0%/*}/.." 2>/dev/null && pwd)
fi
[ -n "$MODDIR" ] || exit 1

# 尽早忽略挂断信号，避免父脚本（WebUI/热安装/开机脚本）退出时
# 在 trap 注册前发送 SIGHUP 导致监听进程刚启动就被终止。
trap '' HUP

. "$MODDIR/bin/common.sh"
. "$MODDIR/bin/policy.sh"
. "$MODDIR/bin/health.sh"

# 状态目录不存在就创建；PID 文件和日志都放在这里。
mkdir -p "$STATE_DIR" 2>/dev/null
load_config

# 自动开关总开关关闭或没有任何自动项目时无需监听，直接退出
if ! watcher_needed; then
    echo "$(date '+%Y-%m-%d %H:%M:%S') watcher not needed: auto=$AUTO_SWITCH plug=$PLUG_ADB_ON unplug=$UNPLUG_ADB_OFF guard=$APP_GUARD usb_mode=$USB_MODE lock=$LOCK_CLOSE_ADB timeout=$ADB_TIMEOUT awake=$PLUG_KEEP_AWAKE delay=$UNPLUG_DELAY" >> "$WATCHER_LOG" 2>/dev/null
    exit 0
fi

# 把当前进程号写入 watcher.pid；WebUI 的“监听是否运行”就是靠这个文件判断。
# 监听意外退出或被主动重启后，不续期临时调试。若旧授权仍在，先关闭，等待重新插线。
stale_session=0
if [ -r "$SESSION_FILE" ] && read -r old_pid old_kind old_deadline < "$SESSION_FILE"; then
    case "$old_kind" in timer|plug|expired|stop) stale_session=1;; esac
fi
rm -f "$SESSION_FILE" "$DECISION"
if [ "$stale_session" = 1 ]; then
    set_adb 0
    save_session "$$" stop 0
fi
echo $$ > "$WATCHER_PID_FILE" 2>/dev/null

# 退出清理：只有 PID 文件仍指向自己时才删除，避免误删新监听进程写入的 PID。
unified=0
compat=0
merged_failures=0
obs_pid=
obs_pipe=0
obs_at=0
obs_wait=5
obs_ready=0
stop_observer() {
    if [ -n "$obs_pid" ] && [ -r "/proc/$obs_pid/status" ] &&
       [ "$(awk '/^PPid:/{print $2;exit}' "/proc/$obs_pid/status" 2>/dev/null)" = "$$" ];then
        kill -TERM "$obs_pid" 2>/dev/null || :
    fi
    obs_pid=
    obs_ready=0
}
monitor_settings() {
    if [ -n "$obs_pid" ];then
        if kill -0 "$obs_pid" 2>/dev/null;then
            if [ "$obs_ready" = 1 ];then
                if [ $((now-obs_since)) -ge 60 ];then obs_wait=5;fi
                return
            fi
            [ $((now-obs_since)) -lt 15 ] && return
            stop_observer
        else
            wait "$obs_pid" 2>/dev/null || :
            obs_pid=
            obs_ready=0
        fi
        obs_at=$((now+obs_wait))
        log "adb_observer=fallback retry=${obs_wait}s"
        obs_wait=$((obs_wait*2))
        [ "$obs_wait" -le 900 ] || obs_wait=900
    fi
    [ "$now" -ge "$obs_at" ] || return
    if ! command -v app_process >/dev/null 2>&1 || [ ! -r "$MODDIR/bin/observer.dex" ];then
        obs_at=$((now+900))
        return
    fi
    # 同一匿名管道，写端仅交给子进程；不落盘、不轮询设置。
    obs_fd=8
    if [ "$event_running" = 0 ];then
        if [ "$obs_pipe" = 0 ];then
            tmp_pipe="$STATE_DIR/.adb-events.$$"
            if ! (printf 'ok\n' | read -r -t 1 token) 2>/dev/null ||
               ! (umask 077; mkfifo "$tmp_pipe") 2>/dev/null;then
                obs_at=$((now+300));return
            fi
            exec 6<>"$tmp_pipe"
            rm -f "$tmp_pipe"
            obs_pipe=1
        fi
        obs_fd=6
    fi
    (export CLASSPATH="$MODDIR/bin/observer.dex"
     exec app_process /system/bin --nice-name=adb_usb_observer AdbObserver "$$"
    ) 2>/dev/null >"/proc/$$/fd/$obs_fd" 8<&- 6<&- &
    obs_pid=$!
    obs_since=$now
}
cleanup() {
    stop_observer
    if [ "$event_running" = 1 ]; then
        exec 8<&-
        if [ -r "/proc/$event_pid/status" ] && [ "$(awk '/^PPid:/{print $2;exit}' "/proc/$event_pid/status" 2>/dev/null)" = "$$" ];then
            kill -TERM "$event_pid" 2>/dev/null || :
        fi
    fi
    cur=""
    read -r cur < "$WATCHER_PID_FILE" 2>/dev/null
    if [ "$cur" = "$$" ]; then
        read_session "$$"
        case "$session" in timer|plug) set_adb 0;; esac
        rm -f "$STATE_DIR/events.mode" "$WATCHER_PID_FILE" 2>/dev/null
    fi
    exit 0
}

# 忽略 SIGHUP，父脚本（service.sh / WebUI）退出后仍继续常驻；
# 收到 TERM/INT 时正常清理 PID 文件再退出。
trap '' HUP
trap cleanup TERM INT

# 追加监听日志；文件超过 8KB 时只保留最后 30 行，防止日志无限增长。
# 参数：$* 为要写入日志的文字。
# 返回：无。
log() {
    global_log WATCH "$*"
    echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$WATCHER_LOG" 2>/dev/null
    sz=$(wc -c < "$WATCHER_LOG" 2>/dev/null | tr -d ' ')
    [ -n "$sz" ] || sz=0
    if [ "$sz" -gt 8192 ] 2>/dev/null; then
        tail -n 30 "$WATCHER_LOG" > "$WATCHER_LOG.tmp" 2>/dev/null && \
            mv -f "$WATCHER_LOG.tmp" "$WATCHER_LOG" 2>/dev/null
    fi
}

log "watcher started (pid $$) uid=$(process_uid "$$")"

daemon_boot=$(boot_token)
prev_usb=""
prev_guard=""
prev_lock=""
prev_sig=""
prev_timeout=""
prev_delay=""
last_front=""
plug_since=""
timeout_done=0
unplug_pending=0
unplug_since=""

event_running=0
missed=0
wake_reason=start
# 读端在 shell 存活期间一直打开。通过已打开的描述符传给子进程后立即删除管道文件。
event_at=0
event_delay=2
event_since=0
event_mode() {
    printf '%s %s\n' "$$" "$1" > "$STATE_DIR/events.$$" && mv -f "$STATE_DIR/events.$$" "$STATE_DIR/events.mode"
}
event_failed() {
    if [ "$unified" = 1 ];then
        if [ $(( $(ticks)-event_since )) -ge 60 ];then merged_failures=0;fi
        merged_failures=$((merged_failures+1))
        if [ "$merged_failures" -ge 2 ];then compat=1;fi
    fi
    unified=0
    if [ "$event_running" = 1 ];then stop_observer;fi
    event_running=0
    event_mode POLL
    event_at=$(( $(ticks) + event_delay ))
    log "subscription down cause=$1 rc=${2:-unknown} fallback=poll retry=${event_delay}s"
    event_delay=$((event_delay*2))
    [ "$event_delay" -le 300 ] || event_delay=300
}
start_events() {
    start_rc=unavailable
    case "$(uname -m)" in
        aarch64|arm64*) abi=aarch64;; arm*) abi=armv7a;;
        x86_64) abi=x86_64;; i?86) abi=i686;; riscv64) abi=riscv64;; *) return 1;;
    esac
    helper="$MODDIR/bin/cable-event-$abi"
    [ -x "$helper" ] || return 1
    (printf 'ok\n' | read -r -t 1 token) 2>/dev/null || return 1
    pipe="$STATE_DIR/.usb-events.$$"
    (umask 077; mkfifo "$pipe") 2>/dev/null || return 1
    exec 7<>"$pipe"
    exec 8<"$pipe"
    exec 9>"$pipe"
    rm -f "$pipe"
    unified=0
    if [ "$compat" = 0 ] && [ "$obs_pipe" = 0 ] && [ -r "$MODDIR/bin/events-$abi.so" ] &&
       [ -r "$MODDIR/bin/observer.dex" ] && command -v app_process >/dev/null 2>&1;then
        unified=1
        (export CLASSPATH="$MODDIR/bin/observer.dex"
         exec app_process /system/bin --nice-name=adb_usb_events AdbObserver "$$" "$DATA_DIR" "$STATE_DIR" "$MODDIR" "$abi"
        ) >&9 7>&- 8<&- 9>&- 2>/dev/null &
    else
        "$helper" --watch "$$" "$DATA_DIR" "$STATE_DIR" "$MODDIR" >&9 7>&- 8<&- 9>&- 2>/dev/null &
    fi
    event_pid=$!
    exec 7>&- 9>&-
    if IFS= read -r -t 2 msg <&8 && { [ "$msg" = READY ] || [ "$msg" = SYSFS ]; }; then
        event_running=1
        event_since=$(ticks)
        event_at=0
        missed=0
        channel=$msg
        event_mode "$channel"
        if [ "$unified" = 1 ];then
            log "adb_observer=ready mode=unified pid=$event_pid cable=$channel"
            check_at=0
        else log "USB event subscription ready ($msg) mode=compat";fi
        return 0
    fi
    exec 8<&-
    start_rc=handshake
    if [ "$unified" = 1 ];then
        compat=1
        unified=0
        log "unified startup failed, using compatibility mode"
    fi
    # 握手超时后只清理本轮亲自启动且父进程仍匹配的订阅助手。
    if [ -r "/proc/$event_pid/status" ] &&
       [ "$(awk '/^PPid:/{print $2;exit}' "/proc/$event_pid/status" 2>/dev/null)" = "$$" ];then
        kill -TERM "$event_pid" 2>/dev/null || :
    fi
    if ! kill -0 "$event_pid" 2>/dev/null; then
        wait "$event_pid" 2>/dev/null; start_rc=$?
    fi
    return 1
}
startup_pending=1
wait_usb() {
    wake_reason=timer
    if [ "$fast_checks" -gt 0 ]; then
        fast_checks=$((fast_checks-1))
        sleep 0.35 2>/dev/null || sleep 1
        return
    fi
    interval=2
    if [ "$usb" = 1 ] || [ "$delay_pending" = 1 ]; then interval=1; fi
    if [ "$event_running" = 1 ]; then
        if [ "$missed" = 0 ]; then
            interval=15
            if [ "$usb" = 1 ]; then interval=5; fi
            if [ "$stats_on" = 1 ] && [ "$interval" -gt 10 ]; then interval=10; fi
            if [ "$net" != - ] || [ "$radio" != - ] || [ "$low" != 0 ] || [ "$full" = 1 ]; then interval=5; fi
        fi
        # 没有可靠内核通知的规则，只在用户启用后提高采样频率。
        # 拔线并已确认关闭时，应用/锁屏切换不可能进一步关闭调试。
        # 手动开启会触发 manual.v1 通知，下一轮立即恢复敏感规则的检查频率。
        if [ "$usb" != 0 ] || [ "$UNPLUG_ADB_OFF" != 开启 ] || [ "$delay_pending" = 1 ] ||
           [ "$verify" = retry ] || [ -e "$STATE_DIR/manual.v1" ]; then
            if [ "$LOCK_CLOSE_ADB" = 开启 ] || [ "$idle_sec" != 0 ] ||
               { [ "$APP_GUARD" = 开启 ] && [ -s "$APP_LIST_FILE" ]; }; then interval=1; fi
        fi
        if [ "$qs" != - ] || [ "$days" != all ]; then
            sec=$(date +%S); sec=${sec#0}
            case "$sec" in ''|*[!0-9]*) interval=1;;
                *) if [ $((60-sec)) -lt "$interval" ]; then interval=$((60-sec));fi;;
            esac
        fi
        if IFS=" ." read -r current_tick rest_tick < /proc/uptime;then :;else current_tick=$(ticks);fi
        obs_deadline=0
        if [ "$unified" = 1 ];then obs_deadline=0
        elif [ -n "$obs_pid" ] && [ "$obs_ready" = 0 ];then obs_deadline=$((obs_since+5))
        elif [ -z "$obs_pid" ];then obs_deadline=$obs_at;fi
        for deadline in "$obs_deadline" "${resume_at:-0}" "${daemon_check:-0}" "$retry_at" "$due" "$until_tick" "${sample_next:-0}"; do
            if [ "$deadline" -gt "$now" ] && [ $((deadline-current_tick)) -lt "$interval" ]; then interval=$((deadline-current_tick)); fi
        done
        [ "$interval" -gt 0 ] || return 0
        msg=
        if IFS= read -r -t "$interval" msg <&8; then
            if [ "$msg" = USB ] && [ "$missed" = 1 ];then missed=0;event_mode "$channel";fi
            if [ "$msg" = ADB_READY ];then
                obs_ready=1
                log "adb_observer=ready key=adb_enabled"
                msg=ADB
            fi
            wake_reason=$msg
            return
        fi
        if kill -0 "$event_pid" 2>/dev/null; then
            # EOF 与子进程退出可能不同步，避免失效管道空转。
            if [ "$(ticks)" -le "$current_tick" ];then sleep 0.2 2>/dev/null || sleep 1;fi
            wake_reason=timeout;return
        fi
        exec 8<&-
        wait "$event_pid" 2>/dev/null; event_rc=$?
        event_failed exit "$event_rc"
        return
    fi
    if [ "$obs_pipe" = 1 ];then
        if IFS= read -r -t "$interval" msg <&6;then
            if [ "$msg" = ADB_READY ];then
                obs_ready=1
                log "adb_observer=ready key=adb_enabled cable=poll"
            fi
            wake_reason=ADB
        fi
        return
    fi
    sleep "$interval"
}
manual_starting() {
    [ -r "$STATE_DIR/manual.pending" ] && read -r mpid mtick < "$STATE_DIR/manual.pending" || return 1
    case "$mpid:$mtick" in *[!0-9:]*|:*|*:) return 1;; esac
    [ "$now" -le $((mtick+3)) ] && kill -0 "$mpid" 2>/dev/null
}
fast_checks=0
check_at=0
attempts=0
retry_at=0
verify=ok
while true; do
    # 每一轮都重新读取配置，这样 WebUI 改开关后不用重启监听也能生效。
    load_config
    # 配置签名：即使 USB 状态没变，配置变化也要触发一次重应用。
    sig="${AUTO_SWITCH}|${PLUG_ADB_ON}|${UNPLUG_ADB_OFF}|${APP_GUARD}|${APP_GUARD_MODE}|${APP_GUARD_USB_MODE}|${USB_MODE}|${RESTORE_USB_MODE}|${LOCK_CLOSE_ADB}|${ADB_TIMEOUT}|${PLUG_KEEP_AWAKE}|${UNPLUG_DELAY}"

    # 自动开关总开关关闭且没有其它自动项目时，停止监听（之后仅保留状态查看）
    if [ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ] || ! watcher_needed; then
        log "watcher stopped: no automatic features enabled"
        cleanup
    fi

    usb=$(usb_state 2>/dev/null)
    [ "$usb" = "1" ] || usb=0
    # 若校准时才发现插拔，说明驱动漏发通知；自动缩短后续兜底间隔。
    if [ "$event_running" = 1 ] && [ "$wake_reason" = timeout ] && [ -n "$prev_usb" ] && [ "$usb" != "$prev_usb" ]; then
        missed=1
        event_mode HYBRID
        log "cable notification missed, using shorter fallback"
    fi
    if IFS=" ." read -r now rest_tick < /proc/uptime;then :;else now=$(ticks);fi
    [ -n "$now" ] || now=0

    if [ "$event_running" = 1 ] && [ $((now-event_since)) -ge 60 ];then event_delay=2;fi
    # 应用保护：黑名单模式检查选中应用是否在前台；
    # 白名单模式只有选中应用在前台时才不触发保护。
    guard=0
    front=""
    if [ "$AUTO_SWITCH" = "开启" ] && [ "$APP_GUARD" = "开启" ] && [ -s "$APP_LIST_FILE" ]; then
        if [ "$APP_GUARD_MODE" = "whitelist" ]; then
            front=$(foreground_pkg)
            if [ -n "$front" ]; then
                last_front="$front"
            else
                front="$last_front"
            fi
            if [ -n "$front" ]; then
                if is_pkg_selected "$front"; then
                    guard=0
                else
                    guard=1
                fi
            fi
        elif any_selected_running; then
            front=$(foreground_pkg)
            if [ -n "$front" ]; then
                last_front="$front"
            else
                # dumpsys 偶尔取不到结果时沿用上一次前台包名，避免状态抖动
                front="$last_front"
            fi
            if [ -n "$front" ] && is_pkg_selected "$front"; then
                guard=1
            fi
        fi
    fi

    # 锁屏检测：只有开启 LOCK_CLOSE_ADB 才调用 dumpsys，避免无谓开销。
    locked=0
    if [ "$LOCK_CLOSE_ADB" = "开启" ]; then
        if screen_locked; then locked=1; else locked=0; fi
    fi

    # 记录插线起始时间；每次重新插线重置超时与延迟状态。
    if [ "$usb" = "1" ]; then
        if [ "$prev_usb" != "1" ] || [ -z "$plug_since" ]; then
            plug_since="$now"
            timeout_done=0
            unplug_pending=0
            unplug_since=""
        fi
    else
        if [ "$prev_usb" = "1" ]; then
            # 拔线瞬间：若配置了延迟关闭 ADB，则进入等待状态。
            if [ "$UNPLUG_DELAY" -gt 0 ] 2>/dev/null && [ "$AUTO_SWITCH" = "开启" ] && [ "$UNPLUG_ADB_OFF" = "开启" ] &&
               { [ "$STOP_ADBD" = 开启 ] || [ "$(adb_get)" = "1" ]; }; then
                unplug_pending=1
                unplug_since="$now"
            else
                unplug_pending=0
                unplug_since=""
            fi
        fi
        plug_since=""
        timeout_done=0
    fi

    # 每轮按原插线时间和当前配置裁决，状态写入和计数由 apply_state 统一处理。
    timeout_done=0
    if [ "$usb" = 1 ] && [ "$ADB_TIMEOUT" -gt 0 ] && [ -n "$plug_since" ] && [ "$now" -gt 0 ]; then
        if [ "$((now - plug_since))" -ge "$((ADB_TIMEOUT * 60))" ]; then
            timeout_done=1
        fi
    fi

    # 拔线延迟状态：延迟未到时保持 delay_pending=1，apply_state 不关闭 ADB。
    delay_pending=0
    if [ "$unplug_pending" = "1" ] && [ "$usb" = "0" ]; then
        if [ "$UNPLUG_ADB_OFF" != 开启 ] || [ "$UNPLUG_DELAY" -le 0 ] 2>/dev/null || [ "$now" -le 0 ] || [ -z "$unplug_since" ]; then
            unplug_pending=0
            unplug_since=""
        else
            elapsed=$((now - unplug_since))
            if [ "$elapsed" -lt "$UNPLUG_DELAY" ]; then
                delay_pending=1
            else
                unplug_pending=0
                unplug_since=""
            fi
        fi
    elif [ "$usb" = "1" ]; then
        unplug_pending=0
        unplug_since=""
    fi

    read_rules
    read_session "$$"
    # 时钟来源变化时不能将 epoch 误作开机秒数，任何超过 24 小时的授权都视为已失效。
    if [ "$session" = timer ] && { [ "$now" -ge "$until_tick" ] || [ "$until_tick" -gt $((now + 86400)) ]; }; then
        session=expired
        save_session "$$" expired 0
    fi
    link=none
    if [ "$usb" = 1 ]; then end_session=0;fi
    if [ "$usb" = 1 ]; then
        link=$(link_type)
    elif [ "$session" != none ]; then
        case "$session" in timer|plug|expired|stop) end_session=1; delay_pending=0; unplug_pending=0;; esac
        rm -f "$SESSION_FILE"
        session=none
    fi
    read_env
    if [ "$usb" != "$prev_usb" ];then
        ctx_sig=
        if [ "$usb" = 1 ];then
            for old in "$STATE_DIR"/stop[12].*;do
                [ -d "$old" ] && [ ! -L "$old" ] || continue
                rm -f "$old/done";rmdir "$old" 2>/dev/null
            done
        fi
    fi
    context_reason=
    if context_stop;then context_reason=$reason;fi
    decide
    if [ "$usb" = 0 ] && [ "${end_session:-0}" = 1 ]; then
        reason=unplug target=0 due=0
    fi
    if force_active; then
        reason=force_off target=0 due=0 delay_pending=0 unplug_pending=0
    fi
    sig="$sig|$target|$reason|$due|$link|$session"
    # 规则未变也要检查系统回弹。仅对关闭目标纠偏，手动开启保持到下一次规则变化。
    changed=0
    if [ "$usb" != "$prev_usb" ] || [ "$guard" != "$prev_guard" ] || [ "$locked" != "$prev_lock" ] || [ "$sig" != "$prev_sig" ] || [ "$timeout_done" != "$prev_timeout" ] || [ "$delay_pending" != "$prev_delay" ]; then
        changed=1
        attempts=0
        daemon_check=0
        daemon_follow=0
        stable_at=0
        retry_at=0
        fast_checks=2
        verify=ok
    fi
    repair=0
    recovered=0
    sampled_adb=
    if [ "$changed" = 0 ] && [ "$target" = 0 ] && { [ "$now" -ge "$check_at" ] || [ "$wake_reason" = CONFIG ] || [ "$wake_reason" = ADB ]; }; then
        observed=$(adb_get)
        sampled_adb=$observed
        check_at=$((now+5))
        # 线缆仍按原周期校准；近期拔线、手动覆盖和异常期间保留快速回读。
        if [ "$event_running" = 1 ] && [ "$missed" = 0 ] && [ "$usb" = 0 ] &&
           [ "$reason" = unplug ] && [ "$verify" = ok ] && [ "$observed" = 0 ] &&
           [ "$attempts" = 0 ] && [ "$fast_checks" = 0 ] && [ "$stats_on" = 0 ] &&
           [ "$LOCK_CLOSE_ADB" != 开启 ] && [ ! -s "$APP_LIST_FILE" ] &&
           [ "$STOP_ADBD" != 开启 ] && [ ! -f "$STATE_DIR/manual.v1" ];then
            check_at=$((now+29))
        fi
        if [ "$retry_at" -gt "$now" ] && [ "$retry_at" -lt "$check_at" ];then check_at=$retry_at;fi
        if [ "$fast_checks" -gt 0 ]; then check_at=0; fi
        override=
        if [ -r "$STATE_DIR/manual.v1" ]; then read -r override ignored < "$STATE_DIR/manual.v1"; fi
        if [ "$override" = 1 ] && [ "$observed" = 0 ]; then rm -f "$STATE_DIR/manual.v1"; fi
        if manual_starting;then override=1;check_at=$((now+2));fi
        if [ "$reason" = force_off ]; then override=; fi
        if [ "$observed" = 0 ]; then
            if [ "$verify" != ok ]; then recovered=1; fi
            verify=ok
            # 避免反复开关导致持续密集重试，连续稳定后才重置预算。
            if [ "$now" -ge "${stable_at:-0}" ];then attempts=0; retry_at=0;fi
        elif [ "$override" != 1 ] && [ "$now" -ge "$retry_at" ] &&
             { [ "$observed" = 1 ] || [ "$verify" != ok ]; };then
            if [ "$verify" = ok ];then global_log VERIFY "switch_changed expected=0 actual=${observed:-unknown} source=unknown wake=$wake_reason";fi
            repair=1
        fi
    fi
    if [ "$changed" = 1 ] || [ "$repair" = 1 ] || [ "$recovered" = 1 ]; then
        # USB 模式切换的辅助函数也有 target 变量，不允许污染裁决值。
        before_automatic=unknown
        if [ "$stats_on" = 1 ]; then before_automatic=${sampled_adb:-$(adb_get)};fi
        if [ "$changed" = 1 ]; then
            if [ "$target" = 1 ] && [ "$(usb_state)" != 1 ];then prev_usb=;continue;fi
            rm -f "$STATE_DIR/manual.v1"
            if [ "$target" = 0 ];then
                observed=${sampled_adb:-$(adb_get)}
                log_close auto_before "$observed"
                if [ "$(usb_state)" != "$usb" ];then continue;fi
            fi
            (apply_state "$usb" "$guard" "$locked" "$timeout_done" "$delay_pending" "$target")
        elif [ "$repair" = 1 ]; then
            # 不重复切换 USB 模式，也不把上一次拔线的重试带入新连接。
            if [ "$(usb_state)" != "$usb" ] || [ -e "$MODDIR/disable" ] || [ -e "$MODDIR/remove" ]; then continue; fi
            if [ "$reason" != force_off ] && [ -r "$STATE_DIR/manual.v1" ] && read -r latest stamp < "$STATE_DIR/manual.v1" && [ "$latest" = 1 ];then continue;fi
            if [ "$reason" != force_off ] && manual_starting;then continue;fi
            attempts=$((attempts+1))
            global_log VERIFY "retry=$attempts target=0 before=${observed:-unknown}"
            if [ $((attempts % 2)) = 0 ] && command -v cmd >/dev/null 2>&1; then
                adb_write cmd 0 || :
            else set_adb 0; fi
        fi
        actual_after=$(adb_get)
        if [ "$STOP_ADBD" = 开启 ] && [ "$usb" = 0 ] && [ "$reason" = unplug ] &&
           { [ "$actual_after" = 0 ] || [ "$attempts" = 3 ]; };then
            daemon_check=$(( $(ticks)+1 ))
            daemon_follow=1
        fi
        sampled_adb=$actual_after
        verify=ok
        if [ "$target" = 1 ] && [ "$actual_after" != 1 ];then
            verify=failed
            global_log VERIFY "enable_failed readback=${actual_after:-unknown}"
        fi
        if [ "$target" = 0 ]; then
            check_at=0
            if [ "$repair" = 1 ];then
                stable_at=$((now+30))
                case "$attempts" in 1|2) pause=0;;3) pause=10;;4) pause=30;;5) pause=90;;*) pause=300;;esac
                retry_at=$(( $(ticks) + pause ))
                [ "$pause" = 0 ] || global_log VERIFY "readback=${actual_after:-unknown} cooldown=${pause}s"
                fast_checks=2
            fi
            log_close auto_after "$actual_after"
            if [ "$actual_after" != 0 ]; then
                if [ "$attempts" -ge 3 ]; then verify=failed; check_at=$((now+5))
                else verify=retry; fast_checks=2; fi
                log "close=$verify attempt=$attempts readback=${actual_after:-unknown}"
            elif [ "$usb" = 0 ]; then end_session=0; fi
            if [ "$verify" = failed ] || [ "$changed" = 1 ] || [ "$recovered" = 1 ];then
                global_log DIAG "$(adb_diag | tr '\n' ' ')"
            fi
        fi
        # 先完成回读，再原子发布同一轮的线缆、规则及验证结果。
        printf '%s %s %s %s %s %s %s %s %s\n' "$$" "$reason" "$target" "$due" "$link" "$session" "$(date +%s)" "$usb" "$verify" > "$DECISION.$$" && mv -f "$DECISION.$$" "$DECISION"
        count_change "$before_automatic" "$actual_after"
        record_event "$reason" "$actual_after" "$usb"
        # apply_state 内部会重新加载配置，这里使用最新值记录日志
        log "USB=$usb guard=$guard lock=$locked timeout=$timeout_done delay=$delay_pending rule=$reason target=$target readback=${actual_after:-unknown} verify=$verify"
        prev_usb="$usb"
        prev_guard="$guard"
        prev_lock="$locked"
        prev_sig="$sig"
        # 缓存原来在切换前写入，会一直显示旧的 adb 模式。
        usb_functions_cache_write "$(current_usb_functions)"
        prev_timeout="$timeout_done"
        prev_delay="$delay_pending"
    fi

    # 只恢复本次启动中本模块停止的服务。重试前重新经过规则裁决。
    if [ "$changed" = 1 ];then resume_at=0;resume_count=0;fi
    if [ -s "$STATE_DIR/adbd.stopped" ] && [ "$now" -ge "${resume_at:-0}" ];then
        start_for=
        if wifi_requested;then start_for=wireless
        elif [ "$target" = 1 ] && [ "$usb" = 1 ];then start_for=auto;fi
        if [ "${last_start:-}" != "$start_for" ];then resume_count=0;last_start=$start_for;fi
        resume_at=0
        if [ -n "$start_for" ] && [ "${resume_count:-0}" -lt 3 ];then
            resume_count=$((resume_count+1))
            if ! resume_owned_adbd "$start_for";then
                case "$resume_count" in
                    1) resume_at=$(( $(ticks)+1 ));;
                    2) resume_at=$(( $(ticks)+3 ));;
                    *) global_log ADBD "resume=$start_for limit=3 record=retained";;
                esac
            fi
        else resume_at=$((now+30));fi
    fi
    # 沿用事件等待的超时，复查期间插线可以立即取消。
    if [ "$STOP_ADBD" != 开启 ] || [ "$reason" != unplug ] || [ "$usb" != 0 ];then
        daemon_check=0
    elif [ "$now" -ge "${daemon_check:-0}" ];then
        daemon_check=$((now+30))
        if [ "${daemon_follow:-0}" = 1 ];then
            daemon_follow=0
            daemon_check=$((now+2))
        fi
        if [ ! -d "$STATE_DIR/stop2.$daemon_boot" ] && [ "$(diag_prop init.svc.adbd)" = running ];then
            current_switch=${sampled_adb:-$(adb_get)}
            if [ "$current_switch" = 0 ] || [ "$attempts" -ge 3 ];then
                adbd_fallback auto 0 "$current_switch"
            fi
        fi
    fi
    sample_stats
    # 首轮先执行规则，避免 ART 冷启动延迟首次拔线保护。
    if [ "$startup_pending" = 1 ];then
        startup_pending=0
        start_events || event_failed startup "$start_rc"
    fi
    # 先处理本轮拔线，再重连，避免握手超时拖慢关闭。
    if [ "$event_running" = 0 ] && [ "$now" -ge "$event_at" ] && [ "$fast_checks" = 0 ];then
        if start_events;then
            if [ "$obs_pipe" = 1 ];then stop_observer;exec 6>&-;obs_pipe=0;fi
            wake_reason=reconnect;continue
        else event_failed restart "$start_rc";fi
    fi
    if [ "$unified" = 0 ] && { [ "$merged_failures" = 0 ] || [ "$compat" = 1 ] || [ "$event_running" = 1 ] || [ "$event_delay" -ge 16 ]; };then
        monitor_settings
    fi
    wait_usb
done
