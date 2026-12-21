#!/system/bin/sh
# =========================================================
# KernelSU 热安装完成后执行的脚本
# 对应 customize.sh 中：
#   export MODULE_HOT_INSTALL_REQUEST=true
#   export MODULE_HOT_RUN_SCRIPT=hotinstall.sh
#
# 执行时模块已替换到 /data/adb/modules/<id>，
# 此脚本负责让新版本立即生效，无需重启设备。
# =========================================================

# 推导模块目录：兼容绝对路径执行与在模块目录内执行两种方式。
case "$0" in
    */*) MODDIR=${0%/*} ;;
    *) MODDIR=$(pwd) ;;
esac

# 热安装时模块目录已替换为最新版本；common.sh 负责路径、配置和监听工具函数。
. "$MODDIR/bin/common.sh"

# 安全模式检测：与 service.sh 保持一致，安全模式下不执行自动卸载与监听。
if [ "$(getprop ro.boot.safeboot 2>/dev/null)" = "1" ] || \
   [ "$(getprop persist.sys.safemode 2>/dev/null)" = "1" ] || \
   [ "$(getprop ro.bootmode 2>/dev/null)" = "safemode" ]; then
    exit 0
fi

load_config

# 按配置卸载内核模块（默认 inte 反作弊模块，失败忽略）
unload_modules

# 按当前状态立即应用一次（插线状态 + 所选应用前台）。
# 这样热安装完成后无需重启即可立刻恢复正确的 USB 调试状态。
usb=$(usb_state 2>/dev/null)
[ "$usb" = "1" ] || usb=0

guard=0
if app_guard_active; then
    guard=1
fi
apply_state "$usb" "$guard"

# 清理可能残留的旧监听（无 PID 文件或旧版本路径）后再启动新监听，
# 防止热安装后出现两个 usb_watch.sh 同时写状态。
cleanup_stray_watchers
start_watcher

exit 0
