#!/system/bin/sh
# =========================================================
# KernelSU 模块服务脚本
# 执行阶段：late_start service（开机过程中自动执行）
# 功能：
#   1. 安全模式检测，安全模式下不执行
#   2. 按配置卸载内核模块（默认 inte 系统反作弊检测）
#   3. 等待系统完全开机（最多 240 秒，兼容较慢的平板设备）
#   4. 按配置关闭 ADB 调试与开发者选项
#   5. 启动后台 USB 监听脚本（插线自动开启 ADB）
# 注意：本脚本执行完毕后立即 exit，不循环；监听由独立脚本负责
# =========================================================

# 推导模块目录：正常由 KernelSU 以绝对路径执行；兼容从模块目录内手动执行。
case "$0" in
    */*) MODDIR=${0%/*} ;;
    *) MODDIR=$(pwd) ;;
esac

# 加载公共函数库；common.sh 会设置 DATA_DIR / CONFIG / WATCHER 等全局路径，
# 并提供 load_config、unload_modules、start_watcher 等基础函数。
. "$MODDIR/bin/common.sh"

# 兼容在电脑上编辑配置后留下的 CRLF 换行，统一转成 LF。
# 这一步必须先于 load_config，否则值末尾的 \r 会导致“开启/关闭”判断失败。
if [ -f "$CONFIG" ]; then
    sed -i 's/\r$//' "$CONFIG" 2>/dev/null || true
fi

# ---------------------------------------------------------
# 第一次安全模式检测（前置拦截）
# ---------------------------------------------------------
if [ "$(getprop ro.boot.safeboot 2>/dev/null)" = "1" ] || \
   [ "$(getprop persist.sys.safemode 2>/dev/null)" = "1" ] || \
   [ "$(getprop ro.bootmode 2>/dev/null)" = "safemode" ]; then
    exit 0
fi

load_config

# ---------------------------------------------------------
# 按配置卸载 inte 等内核模块（具体列表由 UNLOAD_MODULES 决定）。
# 失败时函数内部会忽略错误，避免影响后续开机流程。
# ---------------------------------------------------------
unload_modules

# ---------------------------------------------------------
# 等待系统开机完成（带超时保护）。
# 部分平板/慢速设备开机较慢，最多等待 240 秒；超时后直接退出，不阻塞后续流程。
# ---------------------------------------------------------
count=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ]; do
    sleep 1
    count=$((count + 1))
    [ "$count" -ge 240 ] && exit 0
done

# ---------------------------------------------------------
# 第二次安全模式检测（开机后复核），防止等待期间进入安全模式后继续执行自动逻辑
# ---------------------------------------------------------
if [ "$(getprop ro.boot.safeboot 2>/dev/null)" = "1" ] || \
   [ "$(getprop persist.sys.safemode 2>/dev/null)" = "1" ] || \
   [ "$(getprop ro.bootmode 2>/dev/null)" = "safemode" ]; then
    exit 0
fi

# 重新读取配置，确保使用最新值
load_config

# ---------------------------------------------------------
# 开机后默认状态：关闭 ADB / 开发者选项（可分别开关）
# 随后由监听脚本根据是否插线自动接管
# ---------------------------------------------------------
if [ "$BOOT_CLOSE_ADB" = "开启" ]; then
    settings put global adb_enabled 0 2>/dev/null || true
fi

if [ "$BOOT_CLOSE_DEV" = "开启" ]; then
    settings put global development_settings_enabled 0 2>/dev/null || true
fi

# ---------------------------------------------------------
# 启动 USB 数据线监听（独立后台进程）
# service.sh 本身在这里结束，不驻留
# ---------------------------------------------------------
cleanup_stray_watchers
start_watcher

exit 0
