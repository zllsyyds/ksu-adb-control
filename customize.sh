# SPDX-License-Identifier: MIT
# KernelSU 模块安装脚本（由安装器 sourced 执行）
# 注意：本文件不是独立运行的 sh 脚本，而是由安装器加载；
# 因此不要使用 exit，也不要在顶层覆盖安装器变量。
# 调用关系：KernelSU 安装模块时自动加载；不直接运行。
# 输入：安装器提供 MODPATH、KSU_HAS_HOT_INSTALL 等变量。
# 输出：通过 ui_print 打印安装提示；副作用是设置权限、迁移持久化配置、
#       请求热安装或调用 bin/apply.sh。
# 依赖：KernelSU 安装器的 set_perm/set_perm_recursive/ui_print 函数、模块文件清单。
# 修改注意：安装脚本里不能 exit；webroot 权限交给 KernelSU 自动设置，不要 chmod。
#
# 【给第一次看代码的人】
# 安装模块时，KernelSU 会读取本文件并执行里面的命令。
# 下面几个名字是 KernelSU 安装器提前准备好的变量/函数，不是我们自己定义的：
#   MODPATH       本次安装包被解压到的临时目录（里面就是模块文件）
#   ui_print      在安装界面打印一行文字的函数
#   set_perm       设置单个文件的权限（数字 0755 表示可执行，0644 表示只读）
#   set_perm_recursive 递归设置整个目录的权限
#   KSU_HAS_HOT_INSTALL  KernelSU 是否支持“不重启直接替换模块”的热安装
# SKIPUNZIP=0 表示让安装器正常解压模块文件（不要跳过解压）。
SKIPUNZIP=0

# 如果安装器没有提供 ui_print，就用 echo 代替，保证脚本仍能运行。
command -v ui_print >/dev/null 2>&1 || ui_print() { echo "$1"; }

# KernelSU/Magisk 安装器在运行 customize.sh 前已经按默认规则设置了所有文件的
# 权限与 SELinux 上下文；webroot 目录的上下文由 KernelSU 自动处理，绝不能递归
# 覆盖（否则可能导致 WebUI 无法加载）。
# 这里只使用 set_perm 给需要执行的脚本补上 0755 权限，不触碰 webroot。
# 0755 = 所有者可读可写可执行，其他人可读可执行；0644 = 普通文件权限。
# 老版本管理器没有 set_perm 时退回普通 chmod，也只修改脚本文件。
if command -v set_perm >/dev/null 2>&1; then
    set_perm "$MODPATH/service.sh" 0 0 0755
    set_perm "$MODPATH/customize.sh" 0 0 0755
    set_perm "$MODPATH/hotinstall.sh" 0 0 0755
    set_perm "$MODPATH/bin/usb_watch.sh" 0 0 0755
    set_perm "$MODPATH/bin/ctl.sh" 0 0 0755
    set_perm "$MODPATH/bin/apply.sh" 0 0 0755
    set_perm "$MODPATH/bin/common.sh" 0 0 0644
else
    # 兜底：安装器未提供 set_perm 时直接 chmod
    chmod 755 "$MODPATH" "$MODPATH/bin" 2>/dev/null
    chmod 755 "$MODPATH/service.sh" "$MODPATH/hotinstall.sh" "$MODPATH/bin/usb_watch.sh" "$MODPATH/bin/ctl.sh" "$MODPATH/bin/apply.sh" 2>/dev/null
    chmod 644 "$MODPATH/module.prop" "$MODPATH/config.prop" "$MODPATH/bin/common.sh" 2>/dev/null
fi

# 注意：webroot 目录的权限与 SELinux 上下文由 KernelSU 安装器自动设置，
# 官方文档要求不要自行修改该目录权限。

# 清理安装目录内的旧状态文件（真正的持久状态在 /data/adb/disable_adb_inte/state）
rm -rf "$MODPATH/state" 2>/dev/null

# 持久化数据目录（位于模块目录之外，热安装/升级替换模块目录时不丢配置）。
# DATA_DIR 必须与 bin/common.sh 中的默认路径保持一致。
DATA_DIR=/data/adb/disable_adb_inte
OLD_MOD=/data/adb/modules/disable_adb_inte
mkdir -p "$DATA_DIR/state" 2>/dev/null

# 首次安装迁移：旧版模块可能把配置/应用列表放在模块目录内，优先迁移过来；
# 已存在持久化配置时不覆盖，保护用户设置。
# `[ ! -f 文件 ]` 表示“文件不存在”；`[ -f 文件 ]` 表示“文件存在”。
# cp 是复制文件；|| true 表示复制失败也不让安装中断。
if [ ! -f "$DATA_DIR/config.prop" ]; then
    if [ -f "$OLD_MOD/config.prop" ]; then
        cp "$OLD_MOD/config.prop" "$DATA_DIR/config.prop" 2>/dev/null || true
    elif [ -f "$MODPATH/config.prop" ]; then
        cp "$MODPATH/config.prop" "$DATA_DIR/config.prop" 2>/dev/null || true
    fi
fi
if [ ! -f "$DATA_DIR/applist.txt" ] && [ -f "$OLD_MOD/applist.txt" ]; then
    cp "$OLD_MOD/applist.txt" "$DATA_DIR/applist.txt" 2>/dev/null || true
fi
chmod 644 "$DATA_DIR/config.prop" "$DATA_DIR/applist.txt" 2>/dev/null || true

ui_print "- ADB 智能控制 v1.0.1 已安装"
ui_print "- 插线自动开启 USB 调试，拔线自动关闭"
ui_print "- 提供自动开关 USB 调试总开关，关闭后折叠选项并停止监听"
ui_print "- 提供开发者选项独立开启/关闭按钮"
ui_print "- WebUI 可选择应用，所选应用前台运行时自动关闭 USB 调试"
ui_print "- 开机卸载 inte（系统反作弊检测；仅测试过一加手机）"
ui_print "- 支持自定义卸载内核模块列表；已加入多品牌/平板兼容回退"
ui_print "- 开机时可分别关闭 USB 调试/开发者选项"

# 按 KernelSU 官方“热安装”机制请求立即应用：
# customize.sh 成功结束后，KernelSU 会用新版本替换模块目录并执行 hotinstall.sh，
# 不留下 update 标记，管理器不会提示重启。
# KSU_HAS_HOT_INSTALL 不同版本可能为 true/TRUE/1，因此三种都接受。
# 如果安装器支持热安装，就告诉它“安装完请运行 hotinstall.sh”；
# 否则调用 apply.sh 尝试立即生效（部分功能可能需要重启后才完全可用）。
case "${KSU_HAS_HOT_INSTALL:-}" in
    true|TRUE|1)
        export MODULE_HOT_INSTALL_REQUEST=true
        export MODULE_HOT_RUN_SCRIPT=hotinstall.sh
        ui_print "- 已请求 KernelSU 热安装：安装完成即生效，无需重启"
        ;;
    *)
        # 老版本 KernelSU 不支持热安装：尽力先应用一次，WebUI 仍需重启后可用
        ui_print "- 当前 KernelSU 不支持热安装，已尽力立即应用；WebUI 可能需重启后可用"
        sh "$MODPATH/bin/apply.sh" "$MODPATH" >/dev/null 2>&1 || true
        ;;
esac
