#!/system/bin/sh
# SPDX-FileCopyrightText: 2026 zllsyyds
# 卸载清理
# 卸载时结束监听、清理模块产生的文件。删除不会自动进入回收站，不要把它当成普通重置按钮。
# SPDX-License-Identifier: MIT
# Best-effort cleanup when the module manager removes this module.
# Persistent configuration, lists, rules, history and logs are kept by default.
ADB_DATA="${DISABLE_ADB_DATA_DIR:-/data/adb/disable_adb_inte}"
ADB_STATE="$ADB_DATA/state"
ADB_PID=""
if [ -r "$ADB_STATE/watcher.pid" ]; then
    IFS= read -r ADB_PID < "$ADB_STATE/watcher.pid" 2>/dev/null || ADB_PID=""
fi
case "$ADB_PID" in
    ''|*[!0-9]*) ;;
    *)
        if [ -r "/proc/$ADB_PID/cmdline" ] && tr '\0' ' ' < "/proc/$ADB_PID/cmdline" 2>/dev/null | grep -q 'usb_watch.sh'; then
            kill "$ADB_PID" 2>/dev/null || true
        fi
        ;;
esac
rm -f "$ADB_STATE/watcher.pid" "$ADB_STATE"/.usb-events.* "$ADB_STATE"/cable-* \
    "$ADB_STATE/connection.v1" "$ADB_STATE/decision.v1" "$ADB_STATE/manual.v1" \
    "$ADB_STATE/manual.pending" 2>/dev/null || true
if [ ! -L "$ADB_DATA" ] && [ ! -L "$ADB_STATE" ] && [ -f "$ADB_DATA/options27" ];then
    read -r expire27 clear27 < "$ADB_DATA/options27" || clear27=0
    if [ "$clear27" = 1 ];then
        rm -f "$ADB_STATE/incident28" "$ADB_STATE/watcher.log" "$ADB_STATE/global.log" "$ADB_STATE/global.log.1" "$ADB_STATE/faults" "$ADB_STATE/activity27" "$ADB_STATE/links" "$ADB_STATE"/day.???????? "$ADB_STATE"/count.????????
    fi
fi
exit 0
