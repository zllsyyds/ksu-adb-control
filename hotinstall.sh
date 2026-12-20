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

MODDIR=${0%/*}

. "$MODDIR/bin/common.sh"

# 安全模式检测
if [ "$(getprop ro.boot.safeboot 2>/dev/null)" = "1" ] || \
   [ "$(getprop persist.sys.safemode 2>/dev/null)" = "1" ] || \
   [ "$(getprop ro.bootmode 2>/dev/null)" = "safemode" ]; then
    exit 0
fi

load_config

# 按配置卸载 inte 内核模块（失败忽略）
if [ "$BOOT_UNLOAD_INTE" = "开启" ]; then
    rmmod inte 2>/dev/null || true
fi

# 按当前状态立即应用一次（插线状态 + 所选应用前台）
usb=$(usb_state 2>/dev/null)
[ "$usb" = "1" ] || usb=0

guard=0
if app_guard_active; then
    guard=1
fi
apply_state "$usb" "$guard"

# 清理可能残留的旧监听后启动监听
cleanup_stray_watchers
start_watcher

exit 0
