#!/system/bin/sh
# SPDX-License-Identifier: MIT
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
# 调用关系：由 KernelSU 在开机 late_start service 阶段直接执行；
#           内部加载 bin/common.sh，并启动 bin/usb_watch.sh 后台进程。
# 输入：无命令行参数，配置来自 /data/adb/disable_adb_inte/config.prop。
# 输出：无固定标准输出；副作用是卸载内核模块、写入系统设置、启动监听。
# 依赖：bin/common.sh、config.prop、系统命令 getprop/settings/sed/rmmod。
# 修改注意：不要删掉安全模式检查；不要在脚本末尾写死循环。
# =========================================================
#
# 【给第一次看代码的人】
# 1. 以 # 开头的行是注释，只给人看，手机不会执行。
# 2. 这是一个“开机时由 KernelSU 自动运行一次”的脚本，不是常驻程序；
#    它做完检查、设置和启动后台监听后就结束。
# 3. 变量：MODDIR 保存“模块文件夹在哪里”，后面用 "$MODDIR/xxx" 拼出文件路径。
# 4. 函数：像 load_config 这种名字，是 common.sh 里预先写好的“命令集合”，
#    调用它等于执行里面的一串命令。
# 5. 2>/dev/null 表示“如果命令报错，把错误信息丢掉，不在屏幕刷红字”；
#    || true 表示“即使前一条命令失败，也继续往下执行，不算脚本失败”。
# =========================================================

# 推导模块目录：$0 是脚本自己的路径。
# ${0%/*} 的意思是“删掉最后一个 / 及后面的文件名”，得到所在文件夹。
# 例如 /data/adb/modules/disable_adb_inte/service.sh -> /data/adb/modules/disable_adb_inte
# 如果脚本没有带路径（在模块目录里直接 sh service.sh），就用 pwd 取当前目录。
case "$0" in
    */*) MODDIR=${0%/*} ;;
    *) MODDIR=$(pwd) ;;
esac

# 加载公共函数库。开头一个点“.”表示“把另一个文件的内容引入当前脚本执行”。
# common.sh 会设置 DATA_DIR（保存配置的目录）、CONFIG（配置文件路径）、
# WATCHER（监听脚本路径）等变量，并提供 load_config、unload_modules、
# start_watcher 等基础函数。
. "$MODDIR/bin/common.sh"

# 兼容在电脑上编辑配置后留下的 CRLF 换行，统一转成 LF。
# 这一步必须先于 load_config，否则值末尾的 \r 会导致“开启/关闭”判断失败。
# sed -i 表示“直接修改文件”；'s/\r$//' 表示“把每行末尾的回车符删掉”。
if [ -f "$CONFIG" ]; then
    sed -i 's/\r$//' "$CONFIG" 2>/dev/null || true
fi

# ---------------------------------------------------------
# 第一次安全模式检测（前置拦截）
# getprop 是读取 Android 系统属性的命令：
#   ro.boot.safeboot=1 / persist.sys.safemode=1 / ro.bootmode=safemode
# 只要满足任意一个，就说明手机处于安全模式，直接 exit 0 退出脚本。
# [ 条件 ] || [ 条件 ] 表示“或者”；exit 0 表示“正常结束，不报错”。
# ---------------------------------------------------------
if [ "$(getprop ro.boot.safeboot 2>/dev/null)" = "1" ] || \
   [ "$(getprop persist.sys.safemode 2>/dev/null)" = "1" ] || \
   [ "$(getprop ro.bootmode 2>/dev/null)" = "safemode" ]; then
    exit 0
fi

# 读取 config.prop，把 AUTO_SWITCH、PLUG_ADB_ON 等开关读进变量里。
load_config

# ---------------------------------------------------------
# 按配置卸载 inte 等内核模块（具体列表由 UNLOAD_MODULES 决定）。
# 失败时函数内部会忽略错误，避免影响后续开机流程。
# “卸载内核模块”可以理解为把系统已经加载的一个驱动/检测组件从内存里移除；
# 这里默认移除 inte（系统反作弊检测相关模块），模块不存在也不会报错。
# ---------------------------------------------------------
unload_modules

# ---------------------------------------------------------
# 等待系统开机完成（带超时保护）。
# 部分平板/慢速设备开机较慢，最多等待 240 秒；超时后直接退出，不阻塞后续流程。
# getprop sys.boot_completed 返回 1 表示系统已经启动完成。
# while ...; do ...; done 是“只要条件成立就一直循环”。
# sleep 1 是等待 1 秒；count 是计数器，用来防止无限等待。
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
# 因为等待开机可能花了几十秒，期间用户可能通过 WebUI 改过配置。
load_config

# ---------------------------------------------------------
# 开机后默认状态：关闭 ADB / 开发者选项（可分别开关）
# 随后由监听脚本根据是否插线自动接管
# settings put global 是 Android 自带的修改系统设置命令：
#   adb_enabled=0 关闭 USB 调试
#   development_settings_enabled=0 关闭开发者选项
# 这里只负责“开机时恢复默认关闭状态”，插线后是否开启由后台监听决定。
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
# cleanup_stray_watchers：清理之前可能残留、没有 PID 记录的旧监听进程。
# start_watcher：按当前配置决定是否启动 bin/usb_watch.sh。
# ---------------------------------------------------------
cleanup_stray_watchers
start_watcher

exit 0
