#!/system/bin/sh
# SPDX-FileCopyrightText: 2026 zllsyyds
# 开机入口
# 系统启动后由管理器调用。它负责准备配置并判断是否启动监听；开机脚本执行完不等于监听已经退出。
# SPDX-License-Identifier: MIT
# =========================================================
# KernelSU / Magisk / APatch 模块服务脚本
# 执行阶段：late_start service（开机过程中自动执行）
# 功能：
#   1. 安全模式 / 模块禁用检测，命中时不执行
#   2. 按配置卸载内核模块（默认 inte 系统反作弊检测）
#   3. 等待系统完全开机（最多 240 秒，兼容较慢的平板设备）
#   4. 按配置关闭 ADB 调试与开发者选项
#   5. 启动后台 USB 监听脚本（插线自动开启 ADB）
# 注意：本脚本执行完毕后立即 exit，不循环；监听由独立脚本负责
# 调用关系：由 KernelSU / Magisk / APatch 在开机 late_start service 阶段直接执行；
#           内部加载 bin/common.sh，并启动 bin/usb_watch.sh 后台进程。
# 输入：无命令行参数，配置来自 /data/adb/disable_adb_inte/config.prop。
# 输出：无固定标准输出；副作用是卸载内核模块、写入系统设置、启动监听。
# 依赖：bin/common.sh、config.prop、系统命令 getprop/settings/sed/rmmod。
# 修改注意：不要删掉安全模式检查；不要在脚本末尾写死循环。
# =========================================================
#
# 【给第一次看代码的人】
# 1. 以 # 开头的行是注释，只给人看，手机不会执行。
# 2. 这是一个“开机时由管理器自动运行一次”的脚本，不是常驻程序；
#    它做完检查、设置和启动后台监听后就结束。
# 3. 变量：MODDIR 保存“模块文件夹在哪里”，后面用 "$MODDIR/xxx" 拼出文件路径。
# 4. 函数：像 load_config 这种名字，是 common.sh 里预先写好的“命令集合”，
#    调用它等于执行里面的一串命令。
# 5. 2>/dev/null 表示“如果命令报错，把错误信息丢掉，不在屏幕刷红字”；
#    || true 表示“即使前一条命令失败，也继续往下执行，不算脚本失败”。
# =========================================================

# ---------------------------------------------------------
# 推导模块目录。
# 正常由管理器执行绝对路径，此时 $0 就是 /data/adb/modules/disable_adb_inte/service.sh。
# 部分管理器或手动测试可能用 `sh service.sh`、从其它目录执行，或者导出 MODDIR；
# 因此依次尝试：脚本所在目录、当前目录、MODDIR 环境变量、最终模块目录。
# 安装中的 /data/adb/modules_update 目录会被替换，若最终目录已就绪则优先使用最终目录。
# 返回：0 表示成功并通过标准输出打印模块目录；1 表示找不到 bin/common.sh。
# ---------------------------------------------------------
resolve_moddir() {
    _adb_d=""
    case "$0" in
        */*) _adb_d=${0%/*} ;;
        *) _adb_d=$(pwd) ;;
    esac
    [ -f "$_adb_d/bin/common.sh" ] || _adb_d=""
    if [ -z "$_adb_d" ] && [ -n "${MODDIR:-}" ] && [ -f "$MODDIR/bin/common.sh" ]; then
        _adb_d=$MODDIR
    fi
    if [ -z "$_adb_d" ] && [ -f "/data/adb/modules/disable_adb_inte/bin/common.sh" ]; then
        _adb_d=/data/adb/modules/disable_adb_inte
    fi
    if [ -z "$_adb_d" ] && [ -f "/data/adb/modules_update/disable_adb_inte/bin/common.sh" ]; then
        _adb_d=/data/adb/modules_update/disable_adb_inte
    fi
    [ -n "$_adb_d" ] || return 1
    case "$_adb_d" in
        /data/adb/modules_update/*)
            if [ -f "/data/adb/modules/disable_adb_inte/bin/common.sh" ]; then
                _adb_d=/data/adb/modules/disable_adb_inte
            fi
            ;;
    esac
    (cd "$_adb_d" 2>/dev/null && pwd) || printf '%s' "$_adb_d"
}

MODDIR=$(resolve_moddir) || exit 0
read -r boot_begin _rest < /proc/uptime || boot_begin=0

# 读取系统属性：正常系统一定有 getprop，这里仍保留 /system/bin 回退，
# 避免个别精简环境或 PATH 不完整时读不到安全模式属性。
getprop_value() {
    if command -v getprop >/dev/null 2>&1; then
        getprop "$1" 2>/dev/null
    elif [ -x /system/bin/getprop ]; then
        /system/bin/getprop "$1" 2>/dev/null
    fi
}

# 布尔属性判断：Android 的 bool 属性可能写成 1/true/yes/on。
prop_is_on() {
    case "$1" in
        1|true|TRUE|True|yes|YES|Yes|on|ON|On) return 0 ;;
    esac
    return 1
}

# 安全模式检测：不同厂商、不同引导方式使用的属性不完全一致，
# 因此同时检查 ro.boot.safeboot、persist.sys.safemode、ro.sys.safemode
# 以及 ro.bootmode / ro.boot.bootmode。任一命中即认为处于安全模式。
# 返回：0 表示安全模式；1 表示未检测到安全模式。
safe_mode_active() {
    prop_is_on "$(getprop_value ro.boot.safeboot)" && return 0
    prop_is_on "$(getprop_value persist.sys.safemode)" && return 0
    prop_is_on "$(getprop_value ro.sys.safemode)" && return 0
    case "$(getprop_value ro.bootmode)" in
        safemode|safe_mode|reboot,safemode) return 0 ;;
    esac
    case "$(getprop_value ro.boot.bootmode)" in
        safemode|safe_mode|reboot,safemode) return 0 ;;
    esac
    return 1
}

# 模块被管理器禁用（disable 标记）或已标记待删除（remove 标记）时，
# 不再执行自动卸载、设置修改和监听启动。
module_inactive() {
    [ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ]
}

# ---------------------------------------------------------
# 第一次安全模式 / 禁用检测（前置拦截）
# 必须在加载配置、卸载内核模块、修改系统设置之前执行。
# 安全模式下直接 exit 0，避免影响设备排障。
# ---------------------------------------------------------
if module_inactive; then
    exit 0
fi
if safe_mode_active; then
    exit 0
fi

# 加载公共函数库。开头一个点“.”表示“把另一个文件的内容引入当前脚本执行”。
# common.sh 会设置 DATA_DIR（保存配置的目录）、CONFIG（配置文件路径）、
# WATCHER（监听脚本路径）等变量，并提供 load_config、unload_modules、
# start_watcher 等基础函数。
if [ ! -f "$MODDIR/bin/common.sh" ]; then
    exit 0
fi
. "$MODDIR/bin/common.sh"
recover9 || exit 1
if mode_passive || [ "$run_mode" = safe ];then
    if [ "$run_mode" = observe ] || [ "$run_mode" = safe ];then start_watcher;fi
    exit 0
fi

# 兼容在电脑上编辑配置后留下的 CRLF 换行，统一转成 LF。
# 这一步必须先于 load_config，否则值末尾的 \r 会导致“开启/关闭”判断失败。
# sed -i 表示“直接修改文件”；'s/\r$//' 表示“把每行末尾的回车符删掉”。
if [ -f "$CONFIG" ]; then
    sed -i 's/\r$//' "$CONFIG" 2>/dev/null || true
fi

# 读取 config.prop，把 AUTO_SWITCH、PLUG_ADB_ON 等开关读进变量里。
recover_config26 || exit 1
startup27 || exit 1
load_config
repair_config >/dev/null || global_log CONFIG repair_skipped
suite_load
if [ "$wifi_boot" = 1 ];then settings_cmd put global adb_wifi_enabled 0 >/dev/null 2>&1;fi
if [ -f "$DATA_DIR/usb.lock" ];then set_adb 0;fi
global_log BOOT "service start"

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
while [ "$(getprop_value sys.boot_completed)" != "1" ]; do
    sleep 1
    count=$((count + 1))
    if [ "$count" -ge 240 ]; then
        # 超时后不启动监听，避免在系统尚未就绪时反复修改设置。
        # 记录一条日志，方便之后通过 WebUI/日志导出排查。
        echo "$(date '+%Y-%m-%d %H:%M:%S') service: wait boot_completed timeout" >> "$WATCHER_LOG" 2>/dev/null || true
        exit 0
    fi
done

# ---------------------------------------------------------
# 第二次安全模式 / 禁用检测（开机后复核）
# 防止等待期间进入安全模式，或等待期间模块被标记禁用/删除后继续执行自动逻辑。
# ---------------------------------------------------------
if module_inactive || safe_mode_active; then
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
mode_passive && exit 0
if [ "$BOOT_CLOSE_ADB" = "开启" ]; then
    set_adb 0
    global_log BOOT "close_adb readback=$(adb_get)"
fi

if [ "$BOOT_CLOSE_DEV" = "开启" ]; then
    settings put global development_settings_enabled 0 2>/dev/null || true
fi

# ---------------------------------------------------------
# 启动 USB 数据线监听（独立后台进程）
# service.sh 本身在这里结束，不驻留
# cleanup_stray_watchers：清理之前可能残留、没有 PID 记录的旧监听进程。
# start_watcher：按当前配置决定是否启动 bin/usb_watch.sh。
# 监听脚本缺失时不启动，避免启动一个会立即失败的进程。
# ---------------------------------------------------------
if [ -f "$MODDIR/bin/usb_watch.sh" ]; then
    cleanup_stray_watchers
    start_watcher
else
    echo "$(date '+%Y-%m-%d %H:%M:%S') service: watcher script missing" >> "$WATCHER_LOG" 2>/dev/null || true
fi

if read -r boot_end _rest < /proc/uptime;then
    echo "$((${boot_end%%.*}-${boot_begin%%.*}))" > "$STATE_DIR/startup_seconds"
fi
exit 0
