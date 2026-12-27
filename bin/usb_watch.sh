#!/system/bin/sh
# SPDX-FileCopyrightText: 2026 zllsyyds
# 自动监听
# 等待插拔或设置变化，读取最新状态，调用策略，再核对执行结果。事件只是提醒，不能直接当作插线成功。等待超时还能补查漏掉的事件。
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
# 运行时后端：事件计数 / 故障现场环 / 辅助事件源 / 复查请求。
# 文件缺失时全部钩子自动降级，不影响旧监听逻辑。
r13_on=0
if [ -r "$MODDIR/bin/runtime13.sh" ]; then
    . "$MODDIR/bin/runtime13.sh"
    r13_watch_init
    r13_on=1
fi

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
mode_read
if [ "$run_mode" = compat ];then compat=1;else learn11 start;fi
merged_failures=0
obs_pid=
obs_pipe=0
obs_at=0
obs_wait=5
obs_ready=0
# stop_observer：检查或管理监听状态。监听是接收变化提醒的过程，与是否允许调试是两回事。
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
    trap - EXIT
    trap "" TERM INT
    stop_observer
    [ "${r13_on:-0}" = 1 ] && r13_counters_flush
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
# A normal disable/stop disarms EXIT. Limit crash recovery to two attempts.
# recover_exit：从保存的状态尝试恢复。注意区分恢复文件与让系统重新读取文件。
recover_exit() {
    trap - EXIT
    [ ! -e "$MODDIR/disable" ] && [ ! -e "$MODDIR/remove" ] || return
    read -r owner < "$WATCHER_PID_FILE" && [ "$owner" = "$$" ] || return
    current=$(ticks)
    failures=0 start_tick=$current
    if [ -s "$STATE_DIR/crash.retry" ];then
        read -r when count < "$STATE_DIR/crash.retry"
        case "$when" in ''|*[!0-9]*) ;; *)
            if [ "$current" -ge "$when" ] && [ $((current-when)) -lt 120 ];then
                case "$count" in 1|2) failures=$count;start_tick=$when;;esac
            fi;;esac
    fi
    if [ "$failures" -ge 2 ];then global_log WATCH recovery_limit;cleanup;fi
    echo "$start_tick $((failures+1))" > "$STATE_DIR/crash.retry"
    global_log WATCH "recover=$((failures+1))"
    (sleep $((2+failures*4));load_config
     if [ ! -e "$MODDIR/disable" ] && [ ! -e "$MODDIR/remove" ] && watcher_needed && ! watcher_alive 0;then start_watcher;fi) </dev/null >/dev/null 2>&1 &
    cleanup
}
trap recover_exit EXIT

# 追加监听日志；文件超过 8KB 时只保留最后 30 行，防止日志无限增长。
# 参数：$* 为要写入日志的文字。
# 返回：无。
# log：为定位问题整理运行信息。记录只代表采样当时，不能替代最新回读。
log() {
    if [ "${last_log_msg:-}" = "$*" ] && [ $((${now:-0}-${last_log_tick:-0})) -lt 60 ];then return 0;fi
    last_log_msg=$* last_log_tick=${now:-0}
    global_log WATCH "$*"
    [ "${r13_on:-0}" = 1 ] && r13_watch_log
    echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$WATCHER_LOG" 2>/dev/null
    logtick28=$((${logtick28:-0}+1))
    [ "$logtick28" = 1 ] || [ $((logtick28%8)) = 0 ] || return 0
    sz=$(wc -c 2>/dev/null < "$WATCHER_LOG")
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
    if [ -s "$ALERTS" ];then alert_send fault 事件监听降级;fi
    event_at=$(( $(ticks) + event_delay ))
    log "subscription down cause=$1 rc=${2:-unknown} fallback=poll retry=${event_delay}s"
    event_delay=$((event_delay*2))
    [ "$event_delay" -le 300 ] || event_delay=300
}
start_events() {
    start_rc=unavailable
    # 和诊断页共用架构判断。找不到匹配程序时交回原有的低频检查路径。
    abi=$(r13_abi) || return 1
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
        ) >&9 5<&- 6<&- 7>&- 8<&- 9>&- 2>/dev/null &
    else
        "$helper" --watch "$$" "$DATA_DIR" "$STATE_DIR" "$MODDIR" >&9 5<&- 6<&- 7>&- 8<&- 9>&- 2>/dev/null &
    fi
    event_pid=$!
    exec 7>&- 9>&-
    # Native READY and Java callbacks share a pipe. A startup callback
    # must not be mistaken for a failed handshake.
    msg=;early10=0
    while IFS= read -r -t 2 msg <&8;do
        case "$msg" in READY|SYSFS)break;;USB|DEV|ADB|CONTEXT|RADIO|LIMITED)early10=$((early10+1));[ "$early10" -lt 6 ] || break;;*)break;;esac
    done
    if [ "$msg" = READY ] || [ "$msg" = SYSFS ];then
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
    if [ "$unified" = 1 ];then learn11 fail;fi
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
            # 可靠双事件链路仅在确认断线后合并空闲校准。
            if [ "$resting" = 1 ] && [ "$unified" = 1 ] && [ "$channel" = READY ] &&
               [ "$verify" = ok ];then
                interval=30
                if [ "$pace" = 1 ] && [ "$stats_on" = 0 ] && [ "$STOP_ADBD" != 开启 ];then interval=60;fi
            fi
            if [ "$usb" = 1 ]; then interval=5; fi
            if [ "$stats_on" = 1 ] && [ "$resting" != 1 ] && [ "$interval" -gt 10 ];then interval=10;fi
            if [ "$resting" = 0 ] && { [ "$net" != - ] || [ "$radio" != - ] || [ "$low" != 0 ] || [ "$full" = 1 ]; }; then interval=5; fi
        fi
        if [ "$pace" = 2 ] && [ "$interval" -gt 3 ];then interval=3;fi
        if [ "$usb" = 1 ] && [ "$max_temp$charge_only" != 00 ] && [ "$interval" -gt 5 ];then interval=5;fi
        if [ "$scene_probe" = 1 ] && [ "$interval" -gt 5 ];then interval=5;fi
        if [ "$window_left" -gt 0 ] && [ "$interval" -gt "$window_left" ];then interval=$window_left;fi
        # 没有可靠内核通知的规则，只在用户启用后提高采样频率。
        # 拔线并已确认关闭时，应用/锁屏切换不可能进一步关闭调试。
        # 手动开启会触发 manual.v1 通知，下一轮立即恢复敏感规则的检查频率。
        if [ "$usb" != 0 ] || [ "$UNPLUG_ADB_OFF" != 开启 ] || [ "$delay_pending" = 1 ] ||
           [ "$verify" = retry ] || [ "$manual_on" = 1 ]; then
            if [ "$LOCK_CLOSE_ADB" = 开启 ] || [ "$idle_sec" != 0 ] ||
               { [ "$APP_GUARD" = 开启 ] && [ -s "$APP_LIST_FILE" ]; }; then interval=1; fi
        fi
        if [ "$resting" = 0 ] && { [ "$qs" != - ] || [ "$days" != all ]; }; then
            sec=$(date +%S); sec=${sec#0}
            case "$sec" in ''|*[!0-9]*) interval=1;;
                *) if [ $((60-sec)) -lt "$interval" ]; then interval=$((60-sec));fi;;
            esac
        fi
        if IFS=" ." read -r current_tick rest_tick < /proc/uptime;then :;else current_tick=$(ticks);fi
        obs_deadline=0
        if [ "$unified" != 1 ];then
            if [ -z "$obs_pid" ];then obs_deadline=$obs_at
            elif [ "$obs_ready" = 0 ];then obs_deadline=$((obs_since+15));fi
        fi
        verify_due=0; if [ "$target" = 0 ] && [ "$check_at" -gt "$now" ];then verify_due=$check_at;fi
        for deadline in "${next_lease11:-0}" "${wifi_next:-0}" "$verify_due" "${wifi_due:-0}" "$obs_deadline" "${resume_at:-0}" "${daemon_check:-0}" "$retry_at" "$due" "$until_tick" "${sample_next:-0}"; do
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
        if [ "$unified" = 1 ] && [ $(($(ticks)-event_since)) -lt 120 ];then learn11 fail;learn11 start;fi
        event_failed exit "$event_rc"
        return
    fi
    if [ "$obs_pipe" = 1 ];then
        if IFS= read -r -t "$interval" msg <&6;then
            if [ "$msg" = ADB_READY ];then
                obs_ready=1
                log "adb_observer=ready key=adb_enabled cable=poll"
            fi
            case "$msg" in DEV|RADIO|CONTEXT|LIMITED)wake_reason=$msg;;*)wake_reason=ADB;;esac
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
# publish_trace：为定位问题整理运行信息。记录只代表采样当时，不能替代最新回读。
publish_trace() {
    if [ "$changed$repair$recovered" != 000 ] || [ "$wake_reason" = CONFIG ] || [ "${last_hits:-}" != "$match_usb/$group_hit/$nested_hit/$scene_hits/$scene_missing" ];then
        last_hits="$match_usb/$group_hit/$nested_hit/$scene_hits/$scene_missing"
        (umask 077;printf 'SESSION_ID=%s-%s\nLOCK=%s\nGUARD=%s\nSCHEDULE=%s\nGROUP=%s\nTIMEOUT=%s\nTARGET=%s\nREASON=%s\nVERIFY=%s\nEVENTS=%s\nTIMERS=%s\nSCENES=%s\nMISSING=%s\nNESTED=%s\n' "$$" "${plug_since:-none}" "$locked" "$guard" "$match_usb" "$group_hit" "$timeout_done" "$target" "$reason" "$verify" "${event_total:-0}" "${tick_total:-0}" "${scene_hits:-0}" "${scene_missing:-0}" "$nested_hit" > "$STATE_DIR/trace.$$" && mv -f "$STATE_DIR/trace.$$" "$STATE_DIR/trace")
    fi
}

while true; do
    if [ -d "$DATA_DIR/history9/pending" ];then
        if ! recover9;then sleep 1;continue;fi
    fi
    if IFS=" ." read -r now begin31 rest_tick < /proc/uptime;then :;else now=$(ticks);fi
    [ -n "$now" ] || now=0
    logs28
    if [ "${now:-0}" -ge "${nextCleanup29:-0}" ] || [ "${wake_reason:-}" = CONFIG ] || [ "${storage29:-}" != "$pref28" ];then
        retention29
        if [ "$ttl29" != 0 ] || [ "$budget30" != 0 ];then expire29 || :;fi
        storage29=$pref28
        nextCleanup29=$((${now:-0}+3600))
    fi
    follow14=0 collect14=0
    if [ -s "$DATA_DIR/features14" ];then read -r follow14 collect14 < "$DATA_DIR/features14";fi
    # A user probe must never run ahead of an unplug decision.
    # 先取连接状态，再加载配置，避免重连握手期间的新拔线沿用旧延迟。
    usb=$(usb_state 2>/dev/null)
    [ "$usb" = "1" ] || usb=0
    if [ "$usb" = 1 ] && [ "${prev_usb:-}" != 1 ] && [ ! -r "$USB_SYSFS_ROOT/usb/connected" ];then
        for src28 in "$USB_SYSFS_ROOT/usb/connected" "$USB_SYSFS_ROOT/pc_port/connected";do
            [ -r "$src28" ] || continue
            read -r state28 < "$src28" || continue
            if value_is_on "$state28";then hint28=$src28;break;fi
        done
    elif [ "$usb" = 0 ];then hint28=;fi
    # 每一轮都重新读取配置，这样 WebUI 改开关后不用重启监听也能生效。
    load_config
    # suite_load caches unchanged input. Invalidate an earlier eco override.
    if [ "${eco_override25:-0}" = 1 ];then pace=$saved_pace25;fi
    suite_load
    saved_pace25=$pace eco_override25=0
    limits_read
    mode_read
    if [ "$run_mode" = eco ];then pace=1 eco_override25=1;fi
    # 配置签名：即使 USB 状态没变，配置变化也要触发一次重应用。
    sig="${AUTO_SWITCH}|${PLUG_ADB_ON}|${UNPLUG_ADB_OFF}|${APP_GUARD}|${APP_GUARD_MODE}|${APP_GUARD_USB_MODE}|${USB_MODE}|${RESTORE_USB_MODE}|${LOCK_CLOSE_ADB}|${ADB_TIMEOUT}|${PLUG_KEEP_AWAKE}|${UNPLUG_DELAY}|${STOP_ADBD}"

    # 自动开关总开关关闭且没有其它自动项目时，停止监听（之后仅保留状态查看）
    if [ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ] || ! watcher_needed loaded25; then
        rm -f "$STATE_DIR/wifi.until"
        stay_awake_restore
        log "watcher stopped: no automatic features enabled"
        cleanup
    fi

    # 若校准时才发现插拔，说明驱动漏发通知；自动缩短后续兜底间隔。
    if [ "$event_running" = 1 ] && [ "$wake_reason" = timeout ] && [ -n "$prev_usb" ] && [ "$usb" != "$prev_usb" ]; then
        missed=1
        event_mode HYBRID
        log "cable notification missed, using shorter fallback"
    fi

    if [ "$run_mode" != observe ] && [ "$now" -ge "${days_at10:-0}" ];then
        days_at10=$((now+3600))
        day10=$(date +%Y%m%d)
        case "$day10" in 20??????)grep -qx "$day10" "$DATA_DIR/active.days" 2>/dev/null || echo "$day10" >> "$DATA_DIR/active.days";;esac
    fi
    if [ "$event_running" = 1 ] && [ $((now-event_since)) -ge 60 ];then
        event_delay=2
        if [ "$unified" = 1 ] && [ $((now-event_since)) -ge 120 ] && [ "${healthy12:-}" != "$event_since" ];then
            healthy12=$event_since
            if [ -f "$STATE_DIR/learned.v1" ];then rm -f "$STATE_DIR/learned.v1";fi
        fi
    fi
    case "$wake_reason" in USB|ADB|CONFIG|DEV|RADIO|CONTEXT) event_total=$((${event_total:-0}+1));;timeout|timer) tick_total=$((${tick_total:-0}+1));;esac
    # 唤醒/事件/兜底计数（内存累计，30 秒落盘一次）。
    [ "${r13_on:-0}" = 1 ] && r13_watch_wake "$wake_reason" "$now"
    # 响应耗时只在用户开启统计采集时采样，避免默认路径额外 fork。
    [ "${r13_on:-0}" = 1 ] && [ "${stats_on:-0}" = 1 ] && r13_t_wake=$(r13_ms)
    # 已拔线且关闭已确认时，前台、锁屏和网络不会改变关闭目标。
    # 已确认关闭的手动记录只用于展示，不应一直触发一秒检查。
    manual_on=0
    if [ -r "$STATE_DIR/manual.v1" ] && read -r manual_value manual_when < "$STATE_DIR/manual.v1" && [ "$manual_value" = 1 ];then manual_on=1;fi
    if manual_starting;then manual_on=1;fi
    resting=0
    if [ "$report_on" = 0 ];then report_start=;fi
    if [ "$usb" = 0 ] && [ "$prev_usb" = 0 ] && [ "$UNPLUG_ADB_OFF" = 开启 ] &&
       [ "${target:-keep}" = 0 ] && [ "$verify" = ok ] &&
       [ "${delay_pending:-0}" = 0 ] && [ ! -s "$FORCE_FILE" ] &&
       [ "$manual_on" = 0 ] &&
       [ "$wake_reason" != CONFIG ];then resting=1;fi
    if [ "$run_mode" = observe ];then
        next_lease11=0
        observation="$usb $(adb_get) $(dev_get)"
        if [ "$observation" != "${last_obs:-}" ];then
            (umask 077;{ tail -n 79 "${HIST29:-$STATE_DIR}/observed.log" 2>/dev/null;echo "$(date +%s) $observation"; } > "$STATE_DIR/obs.$$" && mv -f "$STATE_DIR/obs.$$" "${HIST29:-$STATE_DIR}/observed.log")
            last_obs=$observation
        fi
        prev_usb=$usb
        scene_probe=0 window_left=0 target=keep due=0 until_tick=0 delay_pending=0 stats_on=0 idle_sec=0 low=0 full=0 qs=- days=all net=- radio=-
        if [ "$event_running" = 0 ] && [ "$now" -ge "$event_at" ];then
            if start_events;then
                if [ "$obs_pipe" = 1 ];then stop_observer;exec 6>&-;obs_pipe=0;fi
                wake_reason=reconnect;continue
            else event_failed observe "$start_rc";fi
        fi
        if [ "$unified" = 0 ];then monitor_settings;fi
        wait_usb
        continue
    fi
    if [ "$usb" = 1 ] && [ "$prev_usb" != 1 ];then serial9=$((${serial9:-0}+1));fi
    case "$wake_reason" in RADIO|CONTEXT)wifi_next=0;;LIMITED)global_log OBSERVER key_unavailable;;esac
    event11 "$wake_reason"
    lease_tick11
    monitor10
    live11=1
    suite_clock
    # 无线独立裁决，无论是否插线。没有调度文件时不启动额外进程。
    case "$run_mode" in
        manual|maintenance|readonly|demo) ;;
        *) suite_block_flags;;
    esac
    if [ -s "$DATA_DIR/chains.v1" ];then
        for scene10 in $active10;do
            case " ${prev10:-} " in *" $scene10 "*)continue;;esac
            chain_trigger "scene$scene10" live
        done
        prev10=$active10
        case "$wake_reason" in DEV)chain_trigger developer live;;RADIO)chain_trigger radio live;;esac
    fi
    if [ "$stop_wifi" != "${last_wifi_window:-0}" ];then wifi_next=0;last_wifi_window=$stop_wifi;fi
    suite_radio
    if [ -s "$STATE_DIR/wifi.until" ];then wifi_alarm;else wifi_due=0;fi
    # 应用保护：黑名单模式检查选中应用是否在前台；
    # 白名单模式只有选中应用在前台时才不触发保护。
    guard=0
    front=""
    if [ "$resting" = 0 ] && [ "$AUTO_SWITCH" = "开启" ] && [ "$APP_GUARD" = "开启" ] && [ -s "$APP_LIST_FILE" ]; then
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
    if [ "$resting" = 0 ] && [ "$LOCK_CLOSE_ADB" = "开启" ]; then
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
        if [ "$prev_usb" = 1 ] && [ -n "$plug_since" ] && [ "$stats_on" = 1 ];then
            finished_length=$((now-plug_since))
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

    [ "${r13_on:-0}" = 1 ] && [ "${stats_on:-0}" = 1 ] && r13_t_rule0=$(r13_ms)
    read_rules
    if [ "$delay" -lt "$settle" ];then delay=$settle;fi
    read_session "$$"
    if [ "$session" = pause ] && [ "$until_tick" -gt 0 ] && [ "$now" -ge "$until_tick" ];then
        session=none until_tick=0
        save_session "$$" none 0
    fi
    # 时钟来源变化时不能将 epoch 误作开机秒数，任何超过 24 小时的授权都视为已失效。
    if [ "$session" = timer ] && { [ "$now" -ge "$until_tick" ] || [ "$until_tick" -gt $((now + 86400)) ]; }; then
        session=expired
        save_session "$$" expired 0
    fi
    link=none
    if [ "$usb" = 1 ]; then end_session=0;fi
    if [ "$usb" = 1 ]; then
        if [ "$wake_reason" = USB ] || [ "$wake_reason" = CONFIG ] || [ "$prev_usb" != 1 ] || [ "$now" -ge "${link_until:-0}" ] || [ "${link_cached:-unknown}" = unknown ];then
            link_cached=$(link_type);link_until=$((now+2))
        fi
        link=$link_cached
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
    if [ "$resting" = 1 ];then
        reason=unplug target=0 due=0 ctx_sig=
    else
        if context_stop;then context_reason=$reason;fi
        decide
    fi
    group_hit=0 nested_hit=0
    if [ "$usb" != 1 ] || [ "$prev_usb" != 1 ];then delays12=;fi
    if [ "$usb" = 1 ] || [ "$manual_on" = 1 ];then
        combined_check
        if [ "$locked$guard" = 00 ];then
            if suite_restrict;then reason=$limit_reason;target=0;due=0
            elif [ "$group_hit" != 0 ];then reason=group;target=0;due=0
            elif [ "$nested_hit" != 0 ];then reason=nested;target=0;due=0;fi
        fi
    fi
    limits_decide
    # 规则计算耗时（仅统计开启时）。
    if [ "${r13_on:-0}" = 1 ] && [ "${r13_t_rule0:-0}" -gt 0 ] 2>/dev/null; then
        r13_t_rule1=$(r13_ms)
        if [ "$r13_t_rule1" -ge "$r13_t_rule0" ] 2>/dev/null; then
            r13_rule_last=$((r13_t_rule1 - r13_t_rule0))
            r13_rule_total=$(( ${r13_rule_total:-0} + r13_rule_last ))
        fi
        r13_t_rule0=0
    fi
    causes14=
    [ "${match_usb:-0}" = 0 ] || causes14=window
    [ "$group_hit" = 0 ] || causes14="$causes14 group"
    [ "$nested_hit" = 0 ] || causes14="$causes14 nested"
    [ "$locked" != 1 ] || causes14="$causes14 lock"
    [ "$guard" != 1 ] || causes14="$causes14 app"
    [ "${user_hit10:-0}" = 0 ] || causes14="$causes14 user"
    [ -z "$scene_hits" ] || causes14="$causes14 scenes=$scene_hits"
    causes14=${causes14# }
    if [ "$causes14" != "${previous14:-}" ];then
        previous14=$causes14
        case "$causes14" in *" "*)global_log OVERLAP "matched=$causes14 decision=$reason";;esac
    fi
    if [ "$stop_usb" = 1 ] && [ "$usb" = 0 ] && [ "$target" != 0 ];then reason=window;target=0;due=0;fi
    if [ "$usb" = 0 ] && [ "${end_session:-0}" = 1 ]; then
        reason=unplug target=0 due=0
    fi
    if force_active || [ "$run_mode" = safe ]; then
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
    if [ "$changed" = 0 ] && [ "$target" = 0 ] && { [ "$now" -ge "$check_at" ] || [ "$wake_reason" = CONFIG ] || [ "$wake_reason" = ADB ] || [ "$wake_reason" = USB ]; }; then
        observed=$(adb_get)
        sampled_adb=$observed
        check_at=$((now+5))
        # 线缆仍按原周期校准；近期拔线、手动覆盖和异常期间保留快速回读。
        if [ "$event_running" = 1 ] && [ "$missed" = 0 ] && [ "$usb" = 0 ] &&
           [ "$reason" = unplug ] && [ "$verify" = ok ] && [ "$observed" = 0 ] &&
           [ "$attempts" = 0 ] && [ "$fast_checks" = 0 ] &&
           [ "$resting" = 1 ] &&
           { [ "$STOP_ADBD" != 开启 ] || { [ "$unified" = 1 ] && [ "$channel" = READY ]; }; } &&
           [ "$manual_on" = 0 ];then
            # adbd has its own deadline. ADB notifications bypass this calibration.
            check_at=$((now+30))
            if [ "$STOP_ADBD" != 开启 ] && [ "$pace" = 1 ] && [ "$stats_on" = 0 ] && [ "$unified" = 1 ] && [ "$channel" = READY ];then check_at=$((now+60));fi
            if [ "$pace" = 2 ];then check_at=$((now+3));fi
            if [ "$stats_on" = 1 ] && [ "${sample_next:-0}" -gt "$now" ] && [ "$sample_next" -le $((now+10)) ] && [ $((now-${last_sample:-0})) -le 2 ];then sample_next=$check_at;fi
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
            if [ "$verify" = ok ] && [ "$observed" = 1 ];then
                if [ "$strike_limit" -gt 0 ];then
                    if [ "$now" -ge "${burst_end:-0}" ];then burst_count=0;burst_end=$((now+300));fi
                    burst_count=$((burst_count+1))
                    if [ "$burst_count" -ge "$strike_limit" ];then
                        suite_write "$DATA_DIR/usb.lock" 1 && global_log FORCE locked
                        burst_count=0
                    fi
                fi
                global_log VERIFY "switch_changed expected=0 actual=1 source=unknown wake=$wake_reason rule=$reason"
            fi
            repair=1
        fi
    fi
    if [ "$changed" = 1 ] || [ "$repair" = 1 ] || [ "$recovered" = 1 ]; then
        # USB 模式切换的辅助函数也有 target 变量，不允许污染裁决值。
        prior8=unknown
        if [ "$target" = 1 ] && [ "$once_mode$cooldown8" != 00 ];then
            prior8=${sampled_adb:-$(adb_get)};sampled_adb=$prior8
        fi
        before_automatic=unknown
        if [ "$stats_on" = 1 ]; then before_automatic=${sampled_adb:-$(adb_get)};sampled_adb=$before_automatic;fi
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
        if [ "$repair" = 1 ];then
            global_log VERIFY "correction=$actual_after attempt=$attempts"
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
        limits_finish
        publish_trace
        # 先完成回读，再原子发布同一轮的线缆、规则及验证结果。
        stamp31=$(date +%s)
        printf '%s %s %s %s %s %s %s %s %s\n' "$$" "$reason" "$target" "$due" "$link" "$session" "$stamp31" "$usb" "$verify" > "$DECISION.$$" && mv -f "$DECISION.$$" "$DECISION"
        if [ -r "$STATE_DIR/observe31" ] && read -r start31 tag31 < "$STATE_DIR/observe31";then
            case "$start31" in ''|*[!0-9]*)start31=0;;esac
            if [ "$now" -lt "$start31" ] || [ $((now-start31)) -ge 600 ];then
                rm -f "$STATE_DIR/observe31"
            elif [ "$HIST29" != /dev/null ] && [ "$log_mode" != 2 ];then
                IFS=" ." read -r sec31 frac31 rest31 < /proc/uptime
                elapsed31=$(((sec31-now)*1000+(1${frac31:-00}-1${begin31:-00})*10))
                case "$wake_reason" in USB|ADB|DEV|RADIO)obs31=1;;*)obs31=0;;esac
                if [ "$obs31" = 1 ] || [ "${seen31:-}" != "$tag31/$usb/$actual_after/$verify/$target" ];then
                    seen31="$tag31/$usb/$actual_after/$verify/$target"
                    wf31=$(settings_cmd get global adb_wifi_enabled 2>/dev/null)
                    case "$wf31" in 0|1);;*)wf31=unknown;;esac
                    (umask 077;{ tail -n 59 "$HIST29/test31" 2>/dev/null
                      echo "$stamp31 $usb $reason $target ${actual_after:-unknown} $verify $wake_reason $elapsed31 $wf31 $tag31"
                    } > "$HIST29/test31.$$" && mv -f "$HIST29/test31.$$" "$HIST29/test31")
                fi
            fi
        fi
        if [ "$stats_on" = 1 ] && [ "$prev_usb" != "$usb" ];then
            # One record per transition, bounded and local. A start with a cable
            # already attached is observed from watcher startup only.
            if [ "$usb" = 1 ] || [ "$prev_usb" = 1 ];then
                (umask 077
                 { if [ -r "${HIST29:-$STATE_DIR}/links" ];then tail -n 2047 "${HIST29:-$STATE_DIR}/links";fi
                   echo "$stamp31 $usb ${finished_length:-0} ${actual_after:-unknown}"
                 } > "${HIST29:-$STATE_DIR}/links.$$" && mv -f "${HIST29:-$STATE_DIR}/links.$$" "${HIST29:-$STATE_DIR}/links")
            fi
            finished_length=0
        fi
        if [ "$log_mode" != 2 ] && [ "$LOG28" != /dev/null ] && { [ "$verify" != ok ] || [ "$repair" = 1 ]; };then
            (umask 077
             { if [ -f "$LOG28/faults" ];then tail -n 19 "$LOG28/faults";fi
               echo "$(date '+%F %T') wake=$wake_reason usb=$usb rule=$reason target=$target before=${observed:-unknown} after=$actual_after retry=$attempts verify=$verify"
             } > "$LOG28/faults.$$" && mv -f "$LOG28/faults.$$" "$LOG28/faults")
        fi
        if [ "$stats_on" = 1 ] && { [ "$prev_usb" != "$usb" ] || [ "${lastActual28:-}" != "$actual_after" ] || [ "${lastVerifyStats28:-}" != "$verify" ] || [ "$reason/${scene_hits:-none}" != "${last_rule27:-}" ]; };then
            lastActual28=$actual_after lastVerifyStats28=$verify
            last_rule27="$reason/${scene_hits:-none}"
            # One writer. Compact in batches instead of rewriting 1024 records per change.
            entries29=$((${entries29:-0}+1))
            (umask 077
             act29="$HIST29/activity27"
             echo "$stamp31 $usb $reason $target ${actual_after:-unknown} $verify ${wake_reason:-unknown} ${scene_hits:-none}" >> "$act29" || exit 1
             if [ "$entries29" = 1 ] || [ $((entries29%64)) = 0 ];then
                 if [ "$(wc -l < "$act29")" -gt 1024 ];then
                     tail -n 1024 "$act29" > "$act29.$$" && mv -f "$act29.$$" "$act29"
                 fi
             fi)
        fi
        if [ "$log_mode" != 2 ] && [ "$LOG28" != /dev/null ];then
            current28="usb=$usb rule=$reason target=$target adb=${actual_after:-unknown} verify=$verify mode=$run_mode lock=$locked guard=$guard scene=${scene_hits:-none} listener=${event_running:-0}"
            case "$verify:${lastverify28:-ok}:$repair" in
              failed:*|retry:*|ok:failed:*|ok:retry:*|*:*:1)
                if [ "$current28" != "${lastincident28:-}" ];then
                    (umask 077
                     { if [ -f "$LOG28/incident28" ];then tail -n 19 "$LOG28/incident28";fi
                       printf '%s | %s | %s | %s\n' "$stamp31" "${prev28:-unknown}" "$current28" "wake=$wake_reason retries=$attempts"
                     } > "$LOG28/incident28.$$" && mv -f "$LOG28/incident28.$$" "$LOG28/incident28")
                    lastincident28=$current28
                fi;;
              *)lastincident28=;;
            esac
            prev28=$current28;lastverify28=$verify
        else
            prev28=;lastverify28=;lastincident28=
        fi
        count_change "$before_automatic" "$actual_after"
        record_event "$reason" "$actual_after" "$usb"
        # 故障入环 + 响应耗时 + 计数落盘。
        [ "${r13_on:-0}" = 1 ] && r13_watch_decision "$reason" "$target" "$verify" "$attempts" "$usb" "$wake_reason" "${observed:-unknown}" "$actual_after"
        # apply_state 内部会重新加载配置，这里使用最新值记录日志
        log "USB=$usb guard=$guard lock=$locked timeout=$timeout_done delay=$delay_pending rule=$reason target=$target readback=${actual_after:-unknown} verify=$verify"
        if [ -s "$ALERTS" ];then
            if [ "$verify" = failed ];then alert_send fault 开关回读失败
            elif [ "$repair" = 1 ];then alert_send fault 检测到调试重新开启
            elif [ "$prev_usb" != "$usb" ];then
                if [ "$usb" = 1 ];then alert_send usb 数据线已连接;else alert_send usb 数据线已断开;fi
            elif [ "$reason" = expired ];then alert_send usb 临时会话到期
            elif [ "$target" = 0 ];then alert_send usb 规则要求关闭
            elif [ "$target" = 1 ];then alert_send usb 规则要求开启;fi
        fi
        if [ "$run_mode" = diagnostic ];then global_log TRACE "wake=$wake_reason rule=$reason usb=$usb target=$target verify=$verify";fi
        if [ -s "$DATA_DIR/chains.v1" ];then
            if [ "$prev_usb" != "$usb" ];then
                if [ "$usb" = 1 ];then chain_trigger plug live
                elif [ "$prev_usb" = 1 ];then chain_trigger unplug live;fi
            fi
            if [ "$verify" = failed ];then chain_trigger failed live
            elif [ "$repair" = 1 ];then chain_trigger corrected live
            elif [ "$reason" = expired ];then chain_trigger expired live
            elif [ "$target" = 0 ] && [ "$usb" = 1 ] && [ "$reason" != force_off ];then chain_trigger blocked live;fi
        fi
        event11 DECISION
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
    if [ "${prev_sample_usb:-}" != "$usb" ];then sample_next=0;prev_sample_usb=$usb;fi
    if [ "$follow14" = 1 ] && [ "$fast_checks" = 0 ] && [ "$now" -ge "${follow_next14:-0}" ] && [ "$verify" = ok ];then
        follow_next14=$((now+15))
        active14=$(timeout 2 am get-current-user 2>/dev/null) || active14=
        case "$active14" in ''|*[!0-9]*|0?*)active14=;;esac
        if [ -n "$active14" ] && [ "$active14" != "${seen14:-}" ];then
            seen14=$active14
            if [ -r "$DATA_DIR/history9/space.$seen14/.digest" ];then
                if sh "$MODDIR/bin/ctl.sh" space-background "$seen14" >/dev/null 2>&1;then
                    global_log USER "profile_applied user=$seen14";wake_reason=CONFIG;continue
                else
                    global_log USER "profile_deferred user=$seen14";seen14=;follow_next14=$((now+120))
                fi
            else global_log USER "no_saved_profile user=$seen14";fi
        fi
    elif [ "$follow14" != 1 ];then seen14=;follow_next14=0;fi
    sample_stats
    if [ "${last_hits:-}" != "$match_usb/$group_hit/$nested_hit/$scene_hits/$scene_missing" ];then publish_trace;fi
    # 首轮先执行规则，避免 ART 冷启动延迟首次拔线保护。
    if [ "$startup_pending" = 1 ];then
        startup_pending=0
        start_events || event_failed startup "$start_rc"
    fi
    # Retry the merged observer only while idle. Keep the compatibility pipe until READY.
    # 消费 compat-recheck 请求，空闲时立即重试合并 observer。
    if [ "${r13_on:-0}" = 1 ] && r13_watch_recheck; then probe_at13=0; fi
    if [ "$compat" = 1 ] && [ "$run_mode" != compat ] && [ "$event_running" = 1 ] &&
       [ "$resting" = 1 ] && [ "$verify" = ok ] && [ "$manual_on" = 0 ] &&
       [ "$now" -ge "${probe_at13:-0}" ] && [ -s "$DATA_DIR/learn.v1" ];then
        if [ -z "${probe_at13:-}" ];then probe_at13=$((now+1800))
        else
            probe_at13=$((now+1800))
            if [ -r "$MODDIR/bin/events-$abi.so" ] && command -v app_process >/dev/null 2>&1;then
                oldpid13=$event_pid oldpipe13=$obs_pipe
                exec 5<&8
                compat=0 obs_pipe=0
                if start_events;then
                    exec 5<&-
                    if [ -r "/proc/$oldpid13/status" ] && [ "$(awk '/^PPid:/{print $2;exit}' "/proc/$oldpid13/status" 2>/dev/null)" = "$$" ];then kill -TERM "$oldpid13" 2>/dev/null || :;fi
                    stop_observer;obs_at=0; if [ "$oldpipe13" = 1 ];then exec 6>&-;fi
                    merged_failures=0;probe_at13=;log "compatibility retry ready"
                else
                    exec 8<&5 5<&-
                    event_pid=$oldpid13 obs_pipe=$oldpipe13 compat=1 unified=0
                    log "compatibility retry failed; original listener kept"
                fi
                wake_reason=reconnect;continue
            fi
        fi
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
    # 辅助事件源：兼容轮询态下 60 秒一次读取 logcat 线索
    # （用户切换/屏幕/锁屏/网络），一次性有界读取，不新增常驻进程。
    if [ "${r13_on:-0}" = 1 ] && [ "$unified" = 0 ] && [ "$resting" = 0 ] &&
       [ "$now" -ge "${r13_aux_at:-0}" ]; then
        if r13_watch_aux "$now"; then wake_reason=CONTEXT; fi
    fi
    wait_usb
done
