# KernelSU 模块安装脚本（由安装器 sourced 执行）
SKIPUNZIP=0

command -v ui_print >/dev/null 2>&1 || ui_print() { echo "$1"; }

if command -v set_perm >/dev/null 2>&1; then
    set_perm_recursive "$MODPATH" 0 0 0755 0644
    set_perm "$MODPATH/service.sh" 0 0 0755
    set_perm "$MODPATH/customize.sh" 0 0 0755
    set_perm "$MODPATH/hotinstall.sh" 0 0 0755
    set_perm "$MODPATH/bin/usb_watch.sh" 0 0 0755
    set_perm "$MODPATH/bin/ctl.sh" 0 0 0755
    set_perm "$MODPATH/bin/apply.sh" 0 0 0755
    set_perm "$MODPATH/bin/common.sh" 0 0 0644
else
    # 兜底：安装器未提供 set_perm 时直接 chmod
    chmod 755 "$MODPATH" "$MODPATH/bin" "$MODPATH/webroot" 2>/dev/null
    chmod 755 "$MODPATH/service.sh" "$MODPATH/hotinstall.sh" "$MODPATH/bin/usb_watch.sh" "$MODPATH/bin/ctl.sh" "$MODPATH/bin/apply.sh" 2>/dev/null
    chmod 644 "$MODPATH/module.prop" "$MODPATH/config.prop" "$MODPATH/bin/common.sh" 2>/dev/null
fi

# 注意：webroot 目录的权限与 SELinux 上下文由 KernelSU 安装器自动设置，
# 官方文档要求不要自行修改该目录权限。

# 清理安装目录内的旧状态文件
rm -rf "$MODPATH/state" 2>/dev/null

# 持久化数据目录（位于模块目录之外，热安装/升级替换模块目录时不丢配置）
DATA_DIR=/data/adb/disable_adb_inte
OLD_MOD=/data/adb/modules/disable_adb_inte
mkdir -p "$DATA_DIR/state" 2>/dev/null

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

ui_print "- ADB 智能控制 v0.10.4 已安装"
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
