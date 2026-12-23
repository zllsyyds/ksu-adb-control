#!/system/bin/sh
# SPDX-License-Identifier: MIT
# =========================================================
# USB 数据线监听脚本
# 每 2 秒检测一次插拔状态，只在状态或配置变化时执行设置
# 本进程由 service.sh 或 WebUI 启动，独立常驻后台
# 调用关系：由 common.sh 的 start_watcher 启动（service.sh / hotinstall.sh /
#           bin/apply.sh / ctl.sh restart-watcher 都会间接调用它）。
# 输入：$1 为模块目录（可选，不传则按脚本路径推导）；
#       每 2 秒重新读取 config.prop 与 applist.txt。
# 输出：无标准输出；日志追加到 state/watcher.log，PID 写入 state/watcher.pid。
# 依赖：bin/common.sh、config.prop、applist.txt、系统 settings/ps/dumpsys/sysfs。
# 修改注意：保持循环内的操作轻量；不要在循环里做全量 /proc 扫描或长时间阻塞。
# =========================================================
#
# 【给第一次看代码的人】
# 这个脚本会一直运行（常驻后台），像一个每 2 秒醒一次的“值班员”：
#   1. 看看数据线有没有插着（usb_state）；
#   2. 看看你选中的应用是不是在前台（foreground_pkg / is_pkg_selected）；
#   3. 如果状态和上一次不一样，才去改系统的 USB 调试开关（apply_state）。
# 变量说明：
#   $$        当前脚本自己的进程号（PID），写进 watcher.pid 方便以后停止它。
#   $1        启动脚本时传入的第一个参数，这里是模块目录。
#   while true; do ...; done  无限循环，除非内部 exit。
#   sleep 2   暂停 2 秒，避免一直占用 CPU。
# =========================================================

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
cleanup() {
    cur=""
    read -r cur < "$WATCHER_PID_FILE" 2>/dev/null
    if [ "$cur" = "$$" ]; then
        read_session "$$"
        case "$session" in timer|plug) set_adb 0;; esac
        rm -f "$WATCHER_PID_FILE" 2>/dev/null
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
    echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$WATCHER_LOG" 2>/dev/null
    sz=$(wc -c < "$WATCHER_LOG" 2>/dev/null | tr -d ' ')
    [ -n "$sz" ] || sz=0
    if [ "$sz" -gt 8192 ] 2>/dev/null; then
        tail -n 30 "$WATCHER_LOG" > "$WATCHER_LOG.tmp" 2>/dev/null && \
            mv -f "$WATCHER_LOG.tmp" "$WATCHER_LOG" 2>/dev/null
    fi
}

log "watcher started (pid $$)"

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
    now=$(ticks)
    [ -n "$now" ] || now=0

    # 插拔状态变化时刷新一次 USB 功能缓存，供 WebUI 快速状态显示；
    # 不放在每轮循环里，避免频繁启动 svc 造成卡顿。
    if [ "$usb" != "$prev_usb" ]; then
        usb_funcs=$(usb_functions_get)
        usb_functions_cache_write "$usb_funcs"
    fi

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
            if [ "$UNPLUG_DELAY" -gt 0 ] 2>/dev/null && [ "$AUTO_SWITCH" = "开启" ] && [ "$UNPLUG_ADB_OFF" = "开启" ] && [ "$(adb_get)" = "1" ]; then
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
    if [ "$usb" != "$prev_usb" ];then ctx_sig=;fi
    context_reason=
    if context_stop;then context_reason=$reason;fi
    decide
    if [ "$usb" = 0 ] && [ "${end_session:-0}" = 1 ]; then
        reason=unplug target=0 due=0
    fi
    sig="$sig|$target|$reason|$due|$link|$session"
    if [ "${close_retry:-0}" -gt 0 ] && [ "$now" -ge "$close_retry" ] && [ "$target" = 0 ];then prev_sig=;fi
    # 只在 USB、保护、锁屏、超时、延迟或配置变化时执行 apply_state，
    # 避免每 2 秒重复写入系统设置。
    if [ "$usb" != "$prev_usb" ] || [ "$guard" != "$prev_guard" ] || [ "$locked" != "$prev_lock" ] || [ "$sig" != "$prev_sig" ] || [ "$timeout_done" != "$prev_timeout" ] || [ "$delay_pending" != "$prev_delay" ]; then
        # USB 模式切换的辅助函数也有 target 变量，不允许污染裁决值。
        before_automatic=unknown
        if [ "$stats_on" = 1 ]; then before_automatic=$(adb_get);fi
        (apply_state "$usb" "$guard" "$locked" "$timeout_done" "$delay_pending" "$target")
        rm -f "$STATE_DIR/manual.v1"
        printf '%s %s %s %s %s %s %s\n' "$$" "$reason" "$target" "$due" "$link" "$session" "$(date +%s)" > "$DECISION.$$" && mv -f "$DECISION.$$" "$DECISION"
        actual_after=$(adb_get)
        if [ "$usb" = 0 ] && [ "$actual_after" = 0 ]; then end_session=0;fi
        count_change "$before_automatic" "$actual_after"
        record_event "$reason" "$actual_after" "$usb"
        # apply_state 内部会重新加载配置，这里使用最新值记录日志
        log "USB=$usb guard=$guard lock=$locked timeout=$timeout_done delay=$delay_pending rule=$reason"
        prev_usb="$usb"
        prev_guard="$guard"
        prev_lock="$locked"
        prev_sig="$sig"
        close_retry=0
        if [ "$target" = 0 ] && [ "$actual_after" != 0 ]; then close_retry=$((now+10));fi
        prev_timeout="$timeout_done"
        prev_delay="$delay_pending"
    fi

    # 每 2 秒检查一次；这个间隔足够及时发现插拔，又不会明显耗电。
    sample_stats
    sleep 2
done
