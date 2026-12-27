#!/system/bin/sh
# SPDX-FileCopyrightText: 2026 zllsyyds
# 管理器快捷按钮
# 先读用户选择的动作，再把动作交给 ctl.sh。界面上的按钮能否出现取决于管理器。执行后还要读状态确认。
# SPDX-License-Identifier: MIT
MODDIR=$(cd "${0%/*}" && pwd) || exit 1
[ -f "$MODDIR/bin/ctl.sh" ] || exit 1
[ ! -f "$MODDIR/disable" ] && [ ! -f "$MODDIR/remove" ] || { echo '模块未启用'; exit 1; }
ctl(){ sh "$MODDIR/bin/ctl.sh" "$@"; }
choice=$(ctl shortcut-get) || exit 1
case "$choice" in
    off) result=$(ctl adb-off) && [ "$result" = ADB=0 ] || { echo '未能确认 USB 调试已关闭'; exit 1; };;
    force-off)
        result=$(ctl adb-force-off) || { echo '强制关闭请求失败'; exit 1; }
        case "$result" in
            *RESULT=off) echo '已强制关闭 USB 调试，本次开机暂停自动开启';;
            *RESULT=setting_only) echo '调试开关已关闭，USB 模式未确认';;
            *) echo '关闭未确认，请在 WebUI 查看全局日志'; exit 1;;
        esac;;
    wifi-off) ctl wifi-off >/dev/null || { echo '未能关闭无线调试'; exit 1; };echo '无线调试已关闭';;
    wireless) ctl wireless >/dev/null || { echo '请手动打开开发者选项'; exit 1; };;
    settings) ctl dev-settings >/dev/null || exit 1;;
    status) ;;
    *) exit 1;;
esac
ctl panel-status
