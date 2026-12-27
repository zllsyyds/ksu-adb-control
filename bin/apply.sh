#!/system/bin/sh
# SPDX-FileCopyrightText: 2026 zllsyyds
# 应用设置
# 接收一次设置变更，按当前配置调整服务。写入配置代表用户的意愿，系统是否接受还要看回读结果。
# SPDX-License-Identifier: MIT
# =========================================================
# 立即加载脚本
# 由 customize.sh 在模块安装完成后调用，使功能无需重启即时生效。
# 功能：
#   1. 安全模式检测，安全模式下不执行
#   2. 按配置卸载内核模块（默认 inte 反作弊模块，失败忽略）
#   3. 按当前数据线状态立即应用一次自动规则
#   4. 启动后台 USB 监听脚本，实时响应插拔与所选应用前台
# 调用关系：由 customize.sh 在 KernelSU 不支持热安装时调用；
#           也可手动执行 `sh bin/apply.sh <模块目录>` 立即应用规则。
# 输入：$1 为模块目录（可选，不传则从脚本位置推导）。
# 输出：无固定标准输出；副作用是卸载模块、修改 ADB 设置、启动监听。
# 依赖：bin/common.sh、config.prop、applist.txt。
# 修改注意：执行完必须退出，不要在此脚本里写常驻循环。
# =========================================================
#
# 【给第一次看代码的人】
# 这个脚本 = “安装完后马上把模块逻辑执行一遍”的小工具。
# 它不等待重启，也不常驻；执行完检查、卸载、应用规则、启动监听后就退出。
# $1 是调用者传入的模块目录；没有传时，从脚本所在位置推导。
# =========================================================

MODDIR="${1:-}"
if [ -z "$MODDIR" ]; then
    # 未传入模块目录时，从脚本路径 bin/apply.sh 反推模块根目录。
    BINDIR=${0%/*}
    MODDIR=$(cd "$BINDIR/.." 2>/dev/null && pwd)
fi
[ -n "$MODDIR" ] || exit 1

. "$MODDIR/bin/common.sh"
# ---------------------------------------------------------
# 安全模式检测（与 service.sh 一致）
# 安全模式下不执行任何自动逻辑，避免影响设备排障。
# ---------------------------------------------------------
if [ "$(getprop ro.boot.safeboot 2>/dev/null)" = "1" ] || \
   [ "$(getprop persist.sys.safemode 2>/dev/null)" = "1" ] || \
   [ "$(getprop ro.bootmode 2>/dev/null)" = "safemode" ]; then
    exit 0
fi

recover9 || exit 1
if mode_passive || [ "$run_mode" = safe ];then
    if [ "$run_mode" = observe ] || [ "$run_mode" = safe ];then start_watcher;fi
    exit 0
fi

load_config

# ---------------------------------------------------------
# 卸载 inte 内核模块（失败忽略）
# BOOT_UNLOAD_INTE=关闭 时 unload_modules 会直接返回。
# ---------------------------------------------------------
unload_modules

# ---------------------------------------------------------
# 立即按当前数据线状态应用一次，无需等待重启
# 先在脚本侧算好 usb / guard 两个参数，再交给 apply_state 统一决策。
# ---------------------------------------------------------
usb=$(usb_state 2>/dev/null)
[ "$usb" = "1" ] || usb=0
guard=0
if app_guard_active; then
    guard=1
fi
apply_state "$usb" "$guard"

# ---------------------------------------------------------
# 启动后台监听：实时处理插拔与所选应用前台
# 先清理没有 PID 文件的旧 watcher，避免热安装/升级后出现多个监听进程。
# ---------------------------------------------------------
cleanup_stray_watchers
start_watcher

exit 0
