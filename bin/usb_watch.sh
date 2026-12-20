#!/system/bin/sh
# =========================================================
# USB 数据线监听脚本
# 每 2 秒检测一次插拔状态，只在状态或配置变化时执行设置
# 本进程由 service.sh 或 WebUI 启动，独立常驻后台
# =========================================================

MODDIR="${1:-}"
if [ -z "$MODDIR" ]; then
    MODDIR=$(cd "${0%/*}/.." 2>/dev/null && pwd)
fi
[ -n "$MODDIR" ] || exit 1

. "$MODDIR/bin/common.sh"

mkdir -p "$STATE_DIR" 2>/dev/null
load_config

# 自动开关与应用保护都关闭时无需监听，直接退出
if ! watcher_needed; then
    exit 0
fi

echo $$ > "$WATCHER_PID_FILE" 2>/dev/null

cleanup() {
    cur=""
    read -r cur < "$WATCHER_PID_FILE" 2>/dev/null
    if [ "$cur" = "$$" ]; then
        rm -f "$WATCHER_PID_FILE" 2>/dev/null
    fi
    exit 0
}

# 父脚本退出时不跟随退出；正常终止/中断时清理 PID 文件
trap '' HUP
trap cleanup TERM INT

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
prev_sig=""
last_front=""

while true; do
    load_config
    sig="${AUTO_SWITCH}|${PLUG_ADB_ON}|${UNPLUG_ADB_OFF}|${NOUSB_DEV_OFF}|${APP_GUARD}"

    # 自动开关与应用保护都关闭时，停止监听（之后仅保留状态查看）
    if ! watcher_needed; then
        log "watcher stopped: auto switch and app guard disabled"
        cleanup
    fi

    usb=$(usb_state 2>/dev/null)
    [ "$usb" = "1" ] || usb=0

    # 所选应用在前台时，关闭 USB 调试
    guard=0
    front=""
    if [ "$APP_GUARD" = "开启" ] && [ -s "$APP_LIST_FILE" ] && any_selected_running; then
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

    if [ "$usb" != "$prev_usb" ] || [ "$guard" != "$prev_guard" ] || [ "$sig" != "$prev_sig" ]; then
        apply_state "$usb" "$guard"
        # apply_state 内部会重新加载配置，这里使用最新值记录日志
        log "USB=$usb guard=$guard front=$front auto_switch=$AUTO_SWITCH auto_on=$PLUG_ADB_ON auto_off=$UNPLUG_ADB_OFF dev_off=$NOUSB_DEV_OFF app_guard=$APP_GUARD"
        prev_usb="$usb"
        prev_guard="$guard"
        prev_sig="$sig"
    fi

    sleep 2
done
