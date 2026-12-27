#!/system/bin/sh
# SPDX-FileCopyrightText: 2026 zllsyyds
# 热安装
# 支持热安装的管理器可以不重启手机就替换运行中的模块。旧监听必须先退出，否则两个进程可能抢着改同一开关。
# SPDX-License-Identifier: MIT
# =========================================================
# KernelSU 热安装完成后执行的脚本
# 对应 customize.sh 中：
#   export MODULE_HOT_INSTALL_REQUEST=true
#   export MODULE_HOT_RUN_SCRIPT=hotinstall.sh
#
# 执行时模块已替换到 /data/adb/modules/<id>，
# 此脚本负责让新版本立即生效，无需重启设备。
# 调用关系：由支持 KernelSU 热安装协议的管理器在热安装完成后自动执行；
#           内部加载 bin/common.sh。
# 输入：无命令行参数，配置来自 /data/adb/disable_adb_inte/config.prop。
# 输出：无固定标准输出；副作用是卸载内核模块、应用 ADB 规则、重启监听。
# 依赖：bin/common.sh、config.prop、applist.txt。
# 修改注意：必须保持可执行（0755），脚本结束前不要留下后台子进程以外的阻塞任务。
# 注意：Magisk / APatch 没有 KernelSU 官方热安装协议，不会调用本脚本；
#       它们由下次开机的 service.sh 接管。
# =========================================================
#
# 【给第一次看代码的人】
# 这个脚本是 KernelSU“热安装”完成后的收尾动作：
# 此时模块目录里的文件已经换成新版本，但系统里的设置和后台进程还是旧的。
# 所以这里重新读取配置、卸载配置的内核模块、立即应用一次规则，
# 再启动新的后台监听，让新版本不重启也能工作。
# =========================================================

# ---------------------------------------------------------
# 推导模块目录。
# 热安装时管理器可能用绝对路径调用，也可能在模块目录内执行 `sh hotinstall.sh`；
# 如果管理器导出 MODDIR 或脚本仍位于 modules_update 临时目录，也会回退到最终目录。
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

# 读取系统属性：正常系统一定有 getprop，这里仍保留 /system/bin 回退。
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

# 安全模式检测，与 service.sh 保持一致：
# 命中 ro.boot.safeboot / persist.sys.safemode / ro.sys.safemode / 安全模式 bootmode
# 时不做自动卸载、不修改系统设置、不启动监听。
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

# 模块被禁用或标记删除时不执行热安装逻辑。
module_inactive() {
    [ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ]
}

if module_inactive || safe_mode_active; then
    exit 0
fi

# 如果解析到的仍是安装用的 modules_update 临时目录（最终模块目录尚未就绪），
# 不要从这里启动监听，交给重启后的 service.sh 处理。
case "$MODDIR" in
    /data/adb/modules_update/*)
        exit 0
        ;;
esac

# 热安装时模块目录已替换为最新版本；common.sh 负责路径、配置和监听工具函数。
if [ ! -f "$MODDIR/bin/common.sh" ]; then
    exit 0
fi
. "$MODDIR/bin/common.sh"
recover9 || exit 1
if mode_passive || [ "$run_mode" = safe ];then
    if [ "$run_mode" = observe ] || [ "$run_mode" = safe ];then start_watcher;fi
    exit 0
fi

recover_config26 || exit 1
startup27 || exit 1
load_config
global_log INSTALL "hotinstall 3.0.0"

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
if [ -f "$MODDIR/bin/usb_watch.sh" ]; then
    cleanup_stray_watchers
    start_watcher
else
    echo "$(date '+%Y-%m-%d %H:%M:%S') hotinstall: watcher script missing" >> "$WATCHER_LOG" 2>/dev/null || true
fi

exit 0
