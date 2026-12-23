#!/system/bin/sh
# SPDX-License-Identifier: MIT
MODDIR=$(cd "${0%/*}" && pwd) || exit 1
[ -f "$MODDIR/bin/ctl.sh" ] || exit 1
[ ! -f "$MODDIR/disable" ] && [ ! -f "$MODDIR/remove" ] || { echo '模块未启用'; exit 1; }
ctl(){ sh "$MODDIR/bin/ctl.sh" "$@"; }
choice=$(ctl shortcut-get) || exit 1
case "$choice" in
    off) result=$(ctl adb-off) && [ "$result" = ADB=0 ] || { echo '未能确认 USB 调试已关闭'; exit 1; };;
    wifi-off) ctl wifi-off >/dev/null || { echo '未能关闭无线调试'; exit 1; };echo '无线调试已关闭';;
    wireless) ctl wireless >/dev/null || { echo '请手动打开开发者选项'; exit 1; };;
    settings) ctl dev-settings >/dev/null || exit 1;;
    status) ;;
    *) exit 1;;
esac
ctl panel-status
