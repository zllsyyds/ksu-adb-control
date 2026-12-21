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

. "$MODDIR/bin/common.sh"

# 状态目录不存在就创建；PID 文件和日志都放在这里。
mkdir -p "$STATE_DIR" 2>/dev/null
load_config

# 自动开关总开关关闭或没有任何自动项目时无需监听，直接退出
if ! watcher_needed; then
    exit 0
fi

# 把当前进程号写入 watcher.pid；WebUI 的“监听是否运行”就是靠这个文件判断。
echo $$ > "$WATCHER_PID_FILE" 2>/dev/null

# 退出清理：只有 PID 文件仍指向自己时才删除，避免误删新监听进程写入的 PID。
cleanup() {
    cur=""
    read -r cur < "$WATCHER_PID_FILE" 2>/dev/null
    if [ "$cur" = "$$" ]; then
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
prev_sig=""
last_front=""

while true; do
    # 每一轮都重新读取配置，这样 WebUI 改开关后不用重启监听也能生效。
    # 每轮重新读取配置，WebUI 修改开关后无需重启监听进程即可生效。
    load_config
    # 配置签名：即使 USB 状态没变，配置变化也要触发一次重应用。
    sig="${AUTO_SWITCH}|${PLUG_ADB_ON}|${UNPLUG_ADB_OFF}|${APP_GUARD}"

    # 自动开关总开关关闭或没有任何自动项目时，停止监听（之后仅保留状态查看）
    if ! watcher_needed; then
        log "watcher stopped: auto switch and app guard disabled"
        cleanup
    fi

    usb=$(usb_state 2>/dev/null)
    [ "$usb" = "1" ] || usb=0

    # 应用保护：先快速判断是否有选中应用在运行，再读取前台包名。
    # dumpsys 偶尔失败时沿用最近一次前台包名，避免 USB 调试状态来回抖动。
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

    # 只在 USB 状态、应用保护状态或配置发生变化时执行 apply_state，
    # 避免每 2 秒重复写入系统设置。
    if [ "$usb" != "$prev_usb" ] || [ "$guard" != "$prev_guard" ] || [ "$sig" != "$prev_sig" ]; then
        apply_state "$usb" "$guard"
        # apply_state 内部会重新加载配置，这里使用最新值记录日志
        log "USB=$usb guard=$guard front=$front auto_switch=$AUTO_SWITCH auto_on=$PLUG_ADB_ON auto_off=$UNPLUG_ADB_OFF app_guard=$APP_GUARD"
        prev_usb="$usb"
        prev_guard="$guard"
        prev_sig="$sig"
    fi

    # 每 2 秒检查一次；这个间隔足够及时发现插拔，又不会明显耗电。
    sleep 2
done
