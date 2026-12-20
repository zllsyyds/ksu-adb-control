#!/system/bin/sh
# =========================================================
# KernelSU 模块服务脚本
# 执行阶段：late_start service（开机过程中自动执行）
# 功能：
#   1. 安全模式检测，安全模式下不执行
#   2. 按配置卸载 inte 内核模块
#   3. 等待系统完全开机（最多 120 秒）
#   4. 按配置关闭 ADB 调试与开发者选项
#   5. 启动后台 USB 监听脚本（插线自动开启 ADB）
# 注意：本脚本执行完毕后立即 exit，不循环；监听由独立脚本负责
# =========================================================

MODDIR=${0%/*}

# 加载公共函数与配置读取
. "$MODDIR/bin/common.sh"

# 兼容在电脑上编辑配置后留下的 CRLF 换行，统一转成 LF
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
# 卸载 inte 内核模块（失败忽略）
# ---------------------------------------------------------
if [ "$BOOT_UNLOAD_INTE" = "开启" ]; then
    rmmod inte 2>/dev/null || true
fi

# ---------------------------------------------------------
# 等待系统开机完成（带超时保护）
# ---------------------------------------------------------
count=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ]; do
    sleep 1
    count=$((count + 1))
    [ "$count" -ge 120 ] && exit 0
done

# ---------------------------------------------------------
# 第二次安全模式检测（开机后复核）
# ---------------------------------------------------------
if [ "$(getprop ro.boot.safeboot 2>/dev/null)" = "1" ] || \
   [ "$(getprop persist.sys.safemode 2>/dev/null)" = "1" ]; then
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
