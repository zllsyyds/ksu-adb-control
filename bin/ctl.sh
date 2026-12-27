#!/system/bin/sh
# SPDX-FileCopyrightText: 2026 zllsyyds
# 控制入口
# WebUI 把按钮转换为命令。第一个参数选择操作，其余参数提供数据。先核对权限与格式，再执行；退出码和输出一起决定结果。
# SPDX-License-Identifier: MIT
# =========================================================
# 控制脚本：供 WebUI 调用
# 用法：
#   ctl.sh status
#   ctl.sh status --json
#   ctl.sh toggle KEY
#   ctl.sh set-usb-mode keep|mtp|ptp|rndis|ncm|midi|audio_source|uvc
#   ctl.sh set-timeout MIN
#   ctl.sh set-guard-mode blacklist|whitelist
#   ctl.sh set-guard-usb-mode keep|mtp|ptp|rndis|ncm|midi|audio_source|uvc
#   ctl.sh set-unplug-delay SECONDS
#   ctl.sh restore-usb-mode
#   ctl.sh import-config (从标准输入读取 KEY=VALUE)
#   ctl.sh reset-config
#   ctl.sh save-backup (从标准输入读取备份 JSON)
#   ctl.sh logs [N]
#   ctl.sh set-apps   (从标准输入读取包名，每行一个)
#   ctl.sh set-modules "inte [其他模块名]"
#   ctl.sh save-base64 NAME reset|append   (从标准输入读取 base64 分块)
#   ctl.sh finish-download NAME SIZE SHA256 TAG
#   ctl.sh adb-on | adb-off
#   ctl.sh adb-toggle
#   ctl.sh dev-on | dev-off
#   ctl.sh export-logs
#   ctl.sh apply
#   ctl.sh restart-watcher
# 调用关系：由 WebUI 通过 ksu.exec("sh bin/ctl.sh 命令 ...") 调用；
#           内部加载 bin/common.sh，不直接常驻。
# 输入：$1 为命令名，$2/$3 为命令参数；set-apps/save-base64 从标准输入读取数据。
# 输出：固定格式的 KEY=VALUE 文本到标准输出；错误信息写到标准错误（stderr）。
# 依赖：bin/common.sh、config.prop、applist.txt、系统 settings/base64 等。
# 修改注意：新增命令时同步更新 usage、WebUI 调用处和 README；所有参数必须白名单校验。
# =========================================================
#
# 【给第一次看代码的人】
# WebUI 不能直接修改系统设置，它会把要做的动作交给这个脚本执行。
# 例如 WebUI 执行 `sh ctl.sh status`，脚本就输出当前状态；
# 执行 `sh ctl.sh toggle AUTO_SWITCH`，脚本就切换“自动开关”这一项配置。
# 命令参数说明：
#   $0   脚本自己的路径
#   $1   第一个参数，例如 status / toggle / set-apps
#   $2   第二个参数，例如 toggle 的配置名、下载文件名
# 文件最后的 case "$cmd" in ... esac 相当于“根据命令名字选择执行哪一段”。
# =========================================================

case "$0" in
    */*) SDIR=${0%/*} ;;
    *) SDIR=$(pwd) ;;
esac
MODDIR=$(cd "$SDIR/.." 2>/dev/null && pwd)
[ -n "$MODDIR" ] || exit 1

. "$MODDIR/bin/common.sh"
# 事件订阅只返回变更提示。独立于自动化监听，不调用 apply_state。
case "${1:-}" in
    cable-events|cable-stop)
        case "${2:-}" in ''|*[!0-9]*) exit 2;; esac
        [ "${#2}" -le 22 ] || exit 2
        cd "$STATE_DIR" || exit 1
        if [ "$1" = cable-stop ]; then rm -f "cable-$2"; exit; fi
        case "$(uname -m)" in
            aarch64|arm64*) abi=aarch64;;
            arm*) abi=armv7a;;
            x86_64) abi=x86_64;;
            i?86) abi=i686;;
            riscv64) abi=riscv64;;
            *) exit 3;;
        esac
        exec "$MODDIR/bin/cable-event-$abi" "$2";;
esac
# 仅供前台首页读线缆。此分支不加载配置、不写设置、不启动后台进程。
if [ "${1:-}" = cable-check ]; then
    printf 'USB=%s\n' "$(usb_state 2>/dev/null)"
    exit 0
fi
# 首页先核验进程，避免等待 settings、USB 探测和诊断脚本。
if [ "${1:-}" = watcher-check ]; then
    if [ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ]; then
        echo WATCHER=0; echo WATCHER_NEEDED=0
    elif watcher_alive 0; then
        echo WATCHER=1; echo WATCHER_NEEDED=1
    else
        load_config
        echo WATCHER=0
        if watcher_needed; then echo WATCHER_NEEDED=1; else echo WATCHER_NEEDED=0; fi
    fi
    printf 'USB=%s\n' "$(usb_state 2>/dev/null)"
    exit 0
fi
. "$MODDIR/bin/policy.sh"
. "$MODDIR/bin/health.sh"

load_config

cmd="${1:-status}"
if [ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ];then
    case "$cmd" in status|audit31|panel-status|health|events|adb-off|wifi-off|force-release|global-log|global-clear|export-logs) ;; *) exit 1;; esac
fi

case "$cmd" in
    joint-save|joint-load|space-background|space-current|space-apply|space-save|space-delete|undo|redo|toggle|set-*|*-set|profile-apply|restore-save|restore-apply|reset-config|import-config|config-repair|upgrade-restore|reset-section|category27|recover27|options27-set|options27-purge|auto27-set|clean28|reader28)
        if [ "${ADB_CTL_LOCKED:-0}" != 1 ] && command -v flock >/dev/null 2>&1;then
            mkdir -p "$STATE_DIR" || exit 1
            (
                tries10=0
                until flock -n 9;do
                    tries10=$((tries10+1));[ "$tries10" -lt 30 ] || exit 4
                    sleep 0.1 || exit 4
                done
                ADB_CTL_LOCKED=1 sh "$MODDIR/bin/ctl.sh" "$@" 9>&-
            ) 9>"$STATE_DIR/settings.lock"
            exit $?
        fi;;
esac
mode_guard "$cmd" || exit 3
if [ -d "$DATA_DIR/history9/pending" ] || [ -f "$DATA_DIR/history9/owner" ];then recover9 || exit 4;load_config;fi
case "$cmd" in
    timings-set|userguard-set|monitor-set|toggle|set-usb-mode|set-guard-mode|set-guard-usb-mode|set-timeout|set-unplug-delay|set-apps|set-modules|limits-set|suite-set|groups-set|windows-set|chains-set|scenes-set|nested-set|alerts-set|calendar-set|order-set|env-set|policy-set|shortcut-set|import-config|reset-config)
        if command -v sha256sum >/dev/null 2>&1;then save9 undo "$cmd" || global_log HISTORY skipped;fi;;
esac
case "$cmd" in
    features14-get)
        if [ -s "$DATA_DIR/features14" ];then cat "$DATA_DIR/features14";else echo "0 0";fi;exit 0;;
    features14-set)
        case "$2:$3" in [01]:[01]);;*)exit 2;;esac
        suite_write "$DATA_DIR/features14" "$2" "$3" || exit 1
        rm -f "$STATE_DIR/user14" "$STATE_DIR/evidence14";echo OK;exit 0;;
    records14)
        for log14 in "$GLOBAL_LOG.1" "$GLOBAL_LOG" "${HIST29:-$STATE_DIR}/events11.jsonl.3" "${HIST29:-$STATE_DIR}/events11.jsonl.2" "${HIST29:-$STATE_DIR}/events11.jsonl.1" "${HIST29:-$STATE_DIR}/events11.jsonl";do
            [ -f "$log14" ] || continue
            [ "${log14##*/}" = "$2" ] || continue
            cat "$log14";exit $?
        done;exit 0;;
    archive14-list|archive14-read)
        dir14="$DATA_DIR/history9"
        for f14 in "$dir14"/space.* "$dir14"/prev.* "$dir14"/undo[1-5] "$dir14"/redo[1-5] "$dir14"/joint.*;do
            [ -s "$f14/.digest" ] || continue
            key14=${f14##*/}
            case "$key14" in *[!a-z0-9.]*)continue;;esac
            if [ "$cmd" = archive14-list ];then echo "$key14";continue;fi
            [ "$key14" = "$2" ] || continue
            command -v base64 >/dev/null 2>&1 || exit 1
            (cd "$f14" && sha256sum -c .digest >/dev/null 2>&1) || exit 1
            before14=$(sha256sum "$f14/.digest") || exit 1
            for n14 in info $HISTORY9;do
                [ -f "$f14/$n14" ] || continue
                printf '%s ' "$n14"
                encoded14=$(base64 < "$f14/$n14") || exit 1
                printf '%s' "$encoded14" | tr -d '\r\n' 
                printf '\n'
            done
            [ "$(sha256sum "$f14/.digest")" = "$before14" ] || exit 1
            exit 0
        done
        [ "$cmd" = archive14-list ] && exit 0;exit 2;;
    events-ack)
        [ -s "$DATA_DIR/subscription.v1" ] || exit 1
        case "$2" in ALL|DEV|USB|ADB|CONFIG|RADIO|CONTEXT|LIMITED|DECISION);;*)exit 2;;esac
        case "$3" in ''|*[!0-9]*|0?*)exit 2;;esac
        [ "${#3}" -le 6 ] || exit 2
        ack14="$STATE_DIR/event14.$3.$2"
        if [ "$#" = 3 ];then
            if [ -s "$ack14" ];then cat "$ack14";fi
            exit 0
        fi
        case "$4" in ''|*[!0-9-]*)exit 2;;esac
        [ "${#4}" -le 80 ] || exit 2
        (umask 077;echo "$4" > "$ack14.$$" && mv "$ack14.$$" "$ack14") && echo OK;exit $?;;
    events-since)
        case "$2" in ALL|DEV|USB|ADB|CONFIG|RADIO|CONTEXT|LIMITED|DECISION);;*)exit 2;;esac
        case "$3" in ''|*[!0-9-]*)exit 2;;esac
        [ "${#3}" -le 80 ] || exit 2
        for path11 in "${HIST29:-$STATE_DIR}/events11.jsonl.3" "${HIST29:-$STATE_DIR}/events11.jsonl.2" "${HIST29:-$STATE_DIR}/events11.jsonl.1" "${HIST29:-$STATE_DIR}/events11.jsonl";do
            if [ -r "$path11" ];then cat "$path11";fi
        done | awk -v k="$2" -v anchor="$3" '
          index($0,"\"id\":\"" anchor "\""){ok=1;next}
          ok&&(k=="ALL"||index($0,"\"event\":\"" k "\"")){print;if(++n>=500)exit}
          END{if(!ok)print "GAP"}'
        exit $?;;
    events-read|events-follow)
        case "$2" in ""|ALL|DEV|USB|ADB|CONFIG|RADIO|CONTEXT|LIMITED|DECISION);;*)exit 2;;esac
        if [ "$cmd" = events-read ];then
            for path11 in "${HIST29:-$STATE_DIR}/events11.jsonl.3" "${HIST29:-$STATE_DIR}/events11.jsonl.2" "${HIST29:-$STATE_DIR}/events11.jsonl.1" "${HIST29:-$STATE_DIR}/events11.jsonl";do if [ -r "$path11" ];then cat "$path11";fi;done |
                awk -v k="$2" 'k==""||k=="ALL"||index($0,"\"event\":\"" k "\"")' | tail -n 500
        else
            [ -s "$DATA_DIR/subscription.v1" ] || exit 1
            if [ -z "$2" ] || [ "$2" = ALL ];then exec tail -n 0 -F "${HIST29:-$STATE_DIR}/events11.jsonl";fi
            tail -n 0 -F "${HIST29:-$STATE_DIR}/events11.jsonl" | while IFS= read -r line11;do case "$line11" in *\"event\":\"$2\"*)printf '%s\n' "$line11" || break;;esac;done
        fi;exit $?;;
    subscription-get|learn-get)
        k11=${cmd%-get};if [ -s "$DATA_DIR/$k11.v1" ];then echo 1;else echo 0;fi;exit 0;;
    subscription-set|learn-set)
        k11=${cmd%-set}
        case "$2" in
        1)if [ "$k11" = subscription ];then (umask 077;: >> "${HIST29:-$STATE_DIR}/events11.jsonl") || exit 1;fi
            suite_write "$DATA_DIR/$k11.v1" 1 || exit 1;;
        0)rm -f "$DATA_DIR/$k11.v1" || exit 1
           if [ "$k11" = learn ];then rm -f "$STATE_DIR/learned.v1";else rm -f "$STATE_DIR"/event14.* "${HIST29:-$STATE_DIR}/events11.jsonl" "${HIST29:-$STATE_DIR}/events11.jsonl.1" "${HIST29:-$STATE_DIR}/events11.jsonl.2" "${HIST29:-$STATE_DIR}/events11.jsonl.3";fi;;
        *)exit 2;;esac
        echo OK;exit 0;;
    follow-events)
        [ -r "$GLOBAL_LOG" ] || exit 1
        exec tail -n 0 -F "$GLOBAL_LOG";;
    trust-get)
        if [ -s "$DATA_DIR/trusted11" ];then cat "$DATA_DIR/trusted11";fi;exit 0;;
    trust-set)
        if [ "$2" = off ];then rm -f "$DATA_DIR/trusted11" || exit 1
        else
            shift;[ "$#" -gt 0 ] && [ "$#" -le 128 ] || exit 2
            for key11 in "$@";do
                [ "${#key11}" = 16 ] || exit 2
                case "$key11" in *[!0-9a-f]*)exit 2;;esac
            done
            (umask 077;printf '%s\n' "$@" > "$DATA_DIR/trusted11.$$" && mv -f "$DATA_DIR/trusted11.$$" "$DATA_DIR/trusted11") || exit 1
        fi
        notify_suite;echo OK;exit 0;;
    lease|leases)lease11 "$@";exit $?;;
    signals-read)signals11;exit $?;;
    user-current)
        uid12=$(timeout 2 am get-current-user 2>/dev/null)
        case "$uid12" in ''|*[!0-9]*|0?*)echo unknown;;*)echo "$uid12";;esac;exit 0;;
    timeline)shift;timeline12 "$@";exit $?;;
    replay)shift;replay11 "$@";exit $?;;
    archive-open|archive-part|archive-end|archive-cancel)archive11 "$@";exit $?;;
    timings-get)if [ -r "$DATA_DIR/timings.v1" ];then cat "$DATA_DIR/timings.v1";fi;exit 0;;
    timings-set)shift;timing_store11 "$@";exit $?;;
    userguard-get)if [ -s "$DATA_DIR/users.v1" ];then cat "$DATA_DIR/users.v1";fi;exit 0;;
    userguard-set)shift;userstore10 "$@";exit $?;;
    monitor-get|monitor-set|sensors|packages-user)cmd10 "$@";exit $?;;
    mode-get) echo "$run_mode";exit 0;;
    mode-set) mode_set "$2";exit $?;;
    observations) if [ -s "${HIST29:-$STATE_DIR}/observed.log" ];then tail -n 80 "${HIST29:-$STATE_DIR}/observed.log";fi;exit 0;;
    perf-status) perf_status;exit $?;;
    chains-get) if [ -s "$DATA_DIR/chains.v1" ];then cat "$DATA_DIR/chains.v1";fi;exit 0;;
    chains-set) shift;chain_store "$@";exit $?;;
    chains-test) case "$2" in plug|unplug|blocked|corrected|failed|expired|developer|radio|scene*)chain_trigger "$2" test;exit $?;;*)exit 2;;esac;;
esac
bridge() {
    CLASSPATH="$MODDIR/bin/bridge.dex" timeout 5 app_process /system/bin "$@" >/dev/null 2>&1
}
# 将配置键写入 config.prop；已存在则替换，不存在则追加。
# write_config_key：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
write_config_key() {
    key="$1"
    value="$2"
    if [ -r "$CONFIG" ] && grep -q "^${key}=" "$CONFIG" 2>/dev/null; then
        sed -i "s|^${key}=.*|${key}=${value}|" "$CONFIG"
    else
        printf '\n%s=%s\n' "$key" "$value" >> "$CONFIG"
    fi
}

# 配置变化后同步监听进程：需要监听则启动，不需要则停止。
# sync_watcher：检查或管理监听状态。监听是接收变化提醒的过程，与是否允许调试是两回事。
sync_watcher() {
    load_config
    if watcher_needed; then
        if ! watcher_alive; then
            start_watcher
        fi
    else
        rm -f "$STATE_DIR/wifi.until"
        stop_watcher
    fi
}

case "$cmd" in
    joint-save|joint-load)
        case "$2" in ''|*[!0-9]*|0?*)exit 2;;esac
        case "$3" in undo|redo|import|safety|point[0-9]);;*)exit 2;;esac
        case "$4" in ''|*[!a-f0-9]*)exit 2;;esac
        [ "${#2}" -le 6 ] && [ "${#4}" -eq 16 ] || exit 2
        slot12="joint.$2.$3"
        dir12="$DATA_DIR/history9"
        if [ "$cmd" = joint-save ];then
            save9 "new12.$$" "$4" || exit 1
            rm -rf "$dir12/$slot12.old"
            if [ -d "$dir12/$slot12" ];then mv "$dir12/$slot12" "$dir12/$slot12.old" || exit 1;fi
            mv "$dir12/new12.$$" "$dir12/$slot12" && flush11 && echo OK
        else
            for pick12 in "$slot12" "$slot12.old";do
                if [ -f "$dir12/$pick12/info" ] && read -r epoch12 key12 < "$dir12/$pick12/info" && [ "$key12" = "$4" ];then
                    begin9 joint || exit 1
                    if restore9 "$pick12";then finish9 ok && sync_watcher && echo OK;exit $?;fi
                    finish9 fail;exit 1
                fi
            done
            exit 2
        fi;exit $?;;
    space-background)
        [ "$#" = 2 ] && [ -s "$DATA_DIR/features14" ] || exit 2
        read -r bg14 rest14 < "$DATA_DIR/features14"
        [ "$bg14" = 1 ] && [ "$AUTO_SWITCH" = 开启 ] || exit 2
        case "$run_mode" in normal|eco|compat|diagnostic);;*)exit 2;;esac
        case "$2" in ''|*[!0-9]*|0?*)exit 2;;esac
        [ "${#2}" -le 6 ] && [ "$(timeout 2 am get-current-user 2>/dev/null)" = "$2" ] || exit 2
        grep -qx 'AUTO_SWITCH=开启' "$DATA_DIR/history9/space.$2/config.prop" || exit 2
        space11 space-apply "$2";exit $?;;
    space-current)
        [ "$#" = 2 ] && [ "$(timeout 2 am get-current-user 2>/dev/null)" = "$2" ] || exit 2
        case "$2" in ''|*[!0-9]*|0?*)exit 2;;esac
        [ -s "$DATA_DIR/history9/space.$2/.digest" ] || exit 2
        space11 space-apply "$2";exit $?;;
    space-apply|space-save|space-delete)space11 "$@";exit $?;;
    undo|redo)step11 "$cmd";exit $?;;
    restore-list|restore-save|restore-apply)history9 "$@";exit $?;;
esac
# 将任意文本转义为可放入 JSON 双引号字符串的内容。
json_escape() {
    printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\n' ' '
}

# 只记录固定操作名，不记录包名、授权、公钥、网络名称或备份内容。
case "$cmd" in
    limits-set|nested-set|scenes-set|alerts-set|lock-usb|unlock-usb|suite-set|groups-set|windows-set|adb-on|adb-off|adb-toggle|adb-force-off|force-release|dev-on|dev-off|wifi-off|restart-watcher|session|apply|toggle|set-apps|set-usb-mode|set-unplug-delay|set-timeout|policy-set|env-set|calendar-set|import-config|reset-config|shortcut-set|restore-usb-mode|export-logs)
        global_log CTL "request=$cmd";;
esac
case "$cmd" in
    stats-json) stats_json;exit $?;;
    reader-reset) rm -f "$STATE_DIR/reader.v1" && echo OK;;
    local-check) local_check;exit $?;;
    port-read) port_read;exit 0;;
    profile-check) profile_apply "$@";exit $?;;
    profile-apply)
        begin9 "$cmd" || exit 1
        if profile_apply "$@" >/dev/null && save_previous9;then
            finish9 ok || exit 1
            global_log CTL profile-apply;echo OK
        else finish9 fail;exit 1;fi;;
    scenes-get|scenes-set|scenes-test|alerts-get|alerts-set|inbox|inbox-clear|alerts-test) plus_cmd "$@";exit $?;;
    limits-get|limits-set|reports|reports-clear|users-list) limits_cmd "$@";exit $?;;
    nested-get|nested-set|nested-test) nested_cmd "$@";exit $?;;
    groups-get|groups-set|groups-test) group_cmd "$@";exit $?;;
    suite-get|suite-set|windows-get|windows-set|simulate|lock-usb|unlock-usb|lock-status|runtime|wifi-address|faults|check-files)
        suite_cmd "$@";exit $?;;
    suite-get-stats)
        echo "VERSION=1"
        echo "API=$(getprop ro.build.version.sdk 2>/dev/null)"
        for utility in settings cmd app_process dumpsys sha256sum ip;do
            if command -v "$utility" >/dev/null;then echo "$utility=1";else echo "$utility=0";fi
        done
        for path in battery/temp battery/status battery/capacity wireless/online;do
            if [ -r "$USB_SYSFS_ROOT/$path" ];then echo "$path=1";else echo "$path=0";fi
        done;;
    global-log)
        for gl in "$GLOBAL_LOG.1" "$GLOBAL_LOG"; do
            if [ -r "$gl" ]; then cat "$gl"; fi
        done | tail -n 250
        ;;
    global-clear)
        rm -f "$LOG28/faults" "$GLOBAL_LOG" "$GLOBAL_LOG.1" "$STATE_DIR/mismatch.v1" || exit 1
        echo OK;;
    adb-force-off) force_close || exit 1;;
    force-release)
        [ ! -f "$DATA_DIR/usb.lock" ] || exit 1
        rm -f "$FORCE_FILE" || exit 1
        global_log FORCE "released"
        echo FORCED=0;;
    calendar-get)
        if [ -f "$DATA_DIR/calendar.v1" ];then cat "$DATA_DIR/calendar.v1";fi
        exit 0;;
    calendar-set)
        shift
        [ "$#" -le 128 ] || exit 2
        for item in "$@"; do
            case "$item" in
                20[0-9][0-9][01][0-9][0-3][0-9]:rest|20[0-9][0-9][01][0-9][0-3][0-9]:work) ;;
                *) exit 2;;
            esac
            day13 "${item%:*}" 0 >/dev/null 2>&1 || exit 2
        done
        (umask 077; for item in "$@";do printf '%s %s\n' "${item%:*}" "${item#*:}";done > "$DATA_DIR/calendar.$$" && mv -f "$DATA_DIR/calendar.$$" "$DATA_DIR/calendar.v1") || exit 1
        echo OK;;
    profiles)
        pm list users 2>/dev/null | sed -n 's/.*UserInfo{\([0-9][0-9]*\):.*/\1/p';;
    startup-time)
        cat "$STATE_DIR/startup_seconds" 2>/dev/null || echo unknown;;
    shortcut-get)
        pick=status
        if [ -f "$DATA_DIR/shortcut.v1" ];then read -r pick < "$DATA_DIR/shortcut.v1" || pick=status;fi
        case "$pick" in force-off) echo off;; status|off|wifi-off|wireless|settings) echo "$pick";; *) echo status;;esac;;
    shortcut-set)
        case "$2" in status|off|wifi-off|wireless|settings) ;; *) exit 2;;esac
        (umask 077;echo "$2" > "$DATA_DIR/shortcut.$$" && mv -f "$DATA_DIR/shortcut.$$" "$DATA_DIR/shortcut.v1") || exit 1
        echo OK;;
    auth-revoke)
        id=$2
        case "$id" in ''|*[!0-9a-f]*) exit 2;;esac
        [ "${#id}" = 16 ] || exit 2
        keys=/data/misc/adb/adb_keys
        [ -r "$keys" ] || exit 1
        chosen=
        while read -r pub discarded || [ -n "$pub" ]; do
            case "$pub" in ''|*[!a-zA-Z0-9+/=]*) continue;;esac
            [ "$(printf '%s' "$pub" | sha256sum | cut -c1-16)" = "$id" ] || continue
            [ -z "$chosen" ] || exit 1
            chosen=$pub
        done < "$keys"
        [ -n "$chosen" ] || { echo STALE;exit 0; }
        # Android's legacy display fingerprint is over decoded public bytes.
        fp=$(printf '%s' "$chosen" | base64 -d 2>/dev/null | md5sum | awk '{for(i=1;i<=32;i+=2)printf "%s%s",i==1?"":":",toupper(substr($1,i,2))}')
        case "$fp" in ''|D4:1D:8C:D9*|*[!0-9A-F:]*) exit 1;;esac
        [ "${#fp}" = 47 ] || exit 1
        bridge UnpairHost "$fp" || { echo UNSUPPORTED;exit 0; }
        for wait_time in 0.2 0.4 0.8;do
            sleep "$wait_time"
            if awk -v key="$chosen" '$1==key{found=1} END{if(found)exit 1}' "$keys" 2>/dev/null;then
                global_log AUTH revoked
                echo OK;exit 0
            fi
        done
        echo UNCONFIRMED;;
    wifi-on)
        now=$(ticks)
        suite_load; suite_clock
        suite_block_flags
        # 首次保存到监听刷新之间也要遵守当前时段。用只读计算，不触发动作链。
        if [ -s "$DATA_DIR/sched13.v1" ] || [ -s "$DATA_DIR/presets13.v1" ]; then
            set -- $(date '+%u %H %M %Y%m%d')
            [ "$#" = 4 ] || exit 1
            minute=$(( (1$2-100)*60+1$3-100 ))
            battery=-
            if [ -r "$USB_SYSFS_ROOT/battery/capacity" ]; then
                read -r battery < "$USB_SYSFS_ROOT/battery/capacity" || battery=-
            fi
            for result in "$(r13_sched_compute test "$1" "$minute" "$4" 0)" "$(r13_scene_compute test "$1" "$minute" "$4" "$battery")"; do
                case "${result#*|}" in wifi\|*|both\|*) exit 1;; esac
            done
        fi
        [ "$suite_bad$block_wifi$stop_wifi" = 000 ] || exit 1
        if [ "$wifi_lock" = 1 ] && screen_locked;then exit 1;fi
        if [ "$trusted" != - ] && ! trusted_now;then exit 1;fi
        [ "$(settings_cmd get global development_settings_enabled)" = 1 ] || { echo DEV_OFF;exit 0; }
        settings_cmd put global adb_wifi_enabled 1 >/dev/null || exit 1
        sleep 0.6
        if [ "$(settings_cmd get global adb_wifi_enabled)" = 1 ];then echo OK;else echo CHECK;fi;;
    pair-qr)
        [ "$(settings_cmd get global adb_wifi_enabled)" = 1 ] || exit 1
        IFS= read -r service || exit 2
        IFS= read -r passwd || exit 2
        case "$service" in studio-?*) ;; *) exit 2;;esac
        case "$service$passwd" in *[!a-zA-Z0-9._-]*) exit 2;;esac
        [ "${#service}" -le 63 ] && [ "${#passwd}" -ge 8 ] && [ "${#passwd}" -le 64 ] || exit 2
        printf '%s\n%s\n' "$service" "$passwd" | bridge PairQr || exit 1
        echo REQUESTED;;
    pair-stop)
        bridge PairCancel || exit 1
        echo REQUESTED;;
    order-get) read_priority;echo "$priority";;
    order-set)
        shift
        valid_priority "$@" || exit 2
        (umask 077;echo "$*" > "$DATA_DIR/order.$$" && mv -f "$DATA_DIR/order.$$" "$DATA_DIR/order.v1") || exit 1
        echo OK;;
    source-history)
        # On demand only. Discard unrelated lines and never persist package names.
        timeout 3 dumpsys settings 2>/dev/null | awk '
        /name[=: ]+adb_enabled([ ,}]|$)/ && /value[=: ]+1([ ,}]|$)/ {
            if(match($0,/(packageName|package|pkg)[=: ]+[a-zA-Z0-9_.]+/)){
                p=substr($0,RSTART,RLENGTH); sub(/^[^=: ]+[=: ]+/,"",p)
                t="时间未知";if(match($0,/[0-9][0-9]:[0-9][0-9]:[0-9][0-9]/))t=substr($0,RSTART,8)
                print t,"·",p
            }
        }' | head -n 12;;
    auth-ids)
        # 只输出公钥首字段的 SHA-256 短标识，不输出用户名、主机名或公钥。
        [ -r /data/misc/adb/adb_keys ] && command -v sha256sum >/dev/null 2>&1 || { echo unknown; exit 0; }
        while read -r pub discarded || [ -n "$pub" ];do
            case "$pub" in ''|*[!a-zA-Z0-9+/=]*) continue;;esac
            printf '%s' "$pub" | sha256sum | cut -c1-16
        done < /data/misc/adb/adb_keys | sort -u;;
    wifi-timer)
        case "$2" in
            cancel) rm -f "$STATE_DIR/wifi.until" || exit 1;;
            10|30|60)
                watcher_needed && watcher_alive 0 || exit 1
                [ "$(settings_cmd get global adb_wifi_enabled)" = 1 ] || exit 1
                epoch=$(boot_token); [ -n "$epoch" ] || exit 1
                (umask 077; echo "$epoch $(($(ticks)+$2*60))" > "$STATE_DIR/.wifi.$$" &&
                  mv -f "$STATE_DIR/.wifi.$$" "$STATE_DIR/wifi.until") || exit 1;;
            *) exit 2;;
        esac
        global_log WIFI "timer=$2"
        echo OK;;
    wifi-info)
        now=$(ticks);daemon_boot=$(boot_token);wifi_deadline
        left=$((wifi_due-now));[ "$left" -gt 0 ] || left=0
        printf 'LEFT=%s\n' "$left"
        if watcher_needed && watcher_alive 0;then echo RUN=1;else echo RUN=0;fi
        case "$(settings_cmd get global adb_wifi_enabled)" in 0) echo WIFI=0;;1) echo WIFI=1;;*) echo WIFI=unknown;;esac
        port=$(getprop service.adb.tls.port 2>/dev/null)
        case "$port" in ''|*[!0-9]*|0) port=-;;esac
        echo "TLS=$port";;
    audit31)
        # Explicit snapshot only. Do not apply rules, start services or change ADB.
        printf 'UID31=%s\nSDK31=%s\n' "$(id -u)" "$(getprop ro.build.version.sdk 2>/dev/null)"
        # 点“一键检查”才执行耗时的环境查询，不给后台增加定时任务。
        r13_install_check
        pg300=$(getconf PAGESIZE 2>/dev/null) || pg300=$(getconf PAGE_SIZE 2>/dev/null)
        case "$pg300" in 4096|16384|65536)echo "PAGE300=$pg300";;*)echo PAGE300=unknown;;esac
        if [ ! -f "$MODDIR/disable" ] && [ ! -f "$MODDIR/remove" ] && watcher_needed;then
            echo NEEDED31=1
        else
            echo NEEDED31=0
        fi
        auditpid31=
        if watcher_alive 0;then auditpid31="$p";echo LIVE31=1;else echo LIVE31=0;fi
        if [ ! -r "$CONFIG" ];then echo CFG31=unknown
        elif _i13_validate_config "$CONFIG" >/dev/null 2>&1;then echo CFG31=1;else echo CFG31=0;fi
        if command -v sha256sum >/dev/null && [ -r "$MODDIR/files.sha256" ];then
            if (cd "$MODDIR" && sha256sum -c files.sha256 >/dev/null 2>&1);then echo HASH31=1;else echo HASH31=0;fi
        fi
        printf 'USB31=%s\nADB31=%s\nWIFI31=%s\nDEV31=%s\n' "$(usb_state 2>/dev/null)" "$(adb_get)" "$(settings_cmd get global adb_wifi_enabled 2>/dev/null)" "$(dev_get)"
        for tool31 in getprop settings dumpsys cmd pm am stat awk;do
            if command -v "$tool31" >/dev/null;then echo "$tool31=1";else echo "$tool31=0";fi
        done
        if [ -r /data/misc/adb/adb_keys ];then echo KEYS31=1;fi
        if [ -r /proc/uptime ];then echo CLOCK31=1;fi
        if [ -r "$MODDIR/bin/observer.dex" ] && command -v app_process >/dev/null;then echo OBS31=1;fi
        if [ -w "$DATA_DIR" ];then echo WRITE31=1;fi
        # 监听退出后可能留有旧快照。只报告仍属于当前进程的完整决策。
        if [ -n "$auditpid31" ] && [ -r "$DECISION" ] &&
           read -r pid31 why31 goal31 t31 l31 s31 epoch31 cable31 verified31 < "$DECISION" &&
           [ "$pid31" = "$auditpid31" ] && [ -n "$verified31" ];then
            printf 'TARGET31=%s\nCHECK31=%s\n' "$goal31" "$verified31"
        fi
        read_priority
        echo "ORDER32=$priority"
        read_rules
        echo "QUIET32=$qs $qe"
        printf 'AUTO32=%s %s %s\n' "$AUTO_SWITCH" "$PLUG_ADB_ON" "$UNPLUG_ADB_OFF"
        for cal32 in "$DATA_DIR/calendar.v1" "$DATA_DIR/calendar13.v1";do
            [ ! -s "$cal32" ] || awk 'NR<=1024 && $1~/^[0-9]+$/ && length($1)==8 && $2~/^(work|rest|skip)$/ {print "CAL32=" $1,$2}' "$cal32"
        done
        # Compare scene identifiers and user constraints locally. Export row numbers only.
        (cd "$DATA_DIR" || exit 1
         set --
         for path32 in scenes.v1 chains.v1 groups.v1;do [ ! -s "$path32" ] || set -- "$@" "$path32";done
         [ "$#" -gt 0 ] || exit 0
         awk '
           FNR>64 {next}
           FILENAME=="scenes.v1" && NF==10 && $1==1 {
             if(!($2 in names))names[$2]=FNR
             if(!($9 in users))users[$9]=FNR
             print "SC31=" $3,$4,$5,$6,$7,FNR,($9=="-"?0:users[$9]),($8$9$10=="---"?0:1),names[$2]
           }
           FILENAME=="chains.v1" && NF==5 && $2==1 {
             t=$1
             if(t~/^scene/){n=substr(t,6);t="scene" (n in names?names[n]:0)}
             print "CHAIN32=" FNR,t,$3,$4,$5
           }
           FILENAME=="chains.v1" && NF==14 && $3==1 {
             advanced[$1]=FNR; steps[FNR]=$7
             print "CHAIN32=" FNR,"extended",$4,$5,($7~/(^|_)wifi(_|$)/?"wifi":"other"),"extended"
           }
           END {
             for(id in steps){
               printf "REF32=%s",id
               count=split(steps[id],items,"_")
               for(i=1;i<=count;i++)if(items[i]~/^chain:/){name=substr(items[i],7);printf " %s",(name in advanced?advanced[name]:0)}
               print ""
             }
           }
           FILENAME=="groups.v1" && NF==8 && $1==1 {print "GROUP32=" FNR,$2,$3,$4,$5,$6,$7,$8}
         ' "$@")
        if [ -s "$DATA_DIR/windows.v1" ];then
            awk 'NR<=32 && NF==4 {print "WIN31=" $1,$2,$3,$4,"-",NR,0,0,0}' "$DATA_DIR/windows.v1"
        fi
        if [ -r "$HIST29/activity27" ];then tail -n 120 "$HIST29/activity27" | awk 'NF>=6{print "EV31=" $1,$2,$3,$4,$5,$6,$7}';fi
        if [ -r "$HIST29/test31" ];then tail -n 60 "$HIST29/test31" | sed 's/^/TEST31=/';fi
        echo END31=1;;
    observe31-set)
        case "$2" in
          1) read -r start31 rest31 < /proc/uptime || exit 1
             (umask 077;echo "${start31%%.*} $$" > "$STATE_DIR/observe31.$$" && mv -f "$STATE_DIR/observe31.$$" "$STATE_DIR/observe31") || exit 1;;
          0) rm -f "$STATE_DIR/observe31" || exit 1;;
          *)exit 2;;
        esac
        if [ "$2" = 1 ];then echo "OK $$";else echo OK;fi;;
    retention29-get) if [ "${2:-}" = full ];then echo "$ttl29 $((limit29/1024)) $budget30";else echo "$ttl29 $((limit29/1024))";fi;;
    retention29-set)
        case "$2" in 0|1|3|7|14|30);;*)exit 2;;esac
        case "$3" in 32|64|128|256);;*)exit 2;;esac
        case "${4:-$budget30}" in 0|256|512|1024|2048|4096);;*)exit 2;;esac
        (umask 077;echo "$2 $3 ${4:-$budget30}" > "$DATA_DIR/retention29.$$" && mv -f "$DATA_DIR/retention29.$$" "$DATA_DIR/retention29") || exit 1
        retention29
        [ "$ttl29 $((limit29/1024))" = "$2 $3" ] && expire29 || exit 1
        notify_suite;echo OK;;
    logs28-get)
        if [ "$LOG28" = /dev/null ];then echo unavailable;else echo "$pref28";fi;;
    logs28-set)
        case "$2" in ram|volatile)ram28 >/dev/null || exit 3;;disk);;*)exit 2;;esac
        (umask 077;echo "$2" > "$DATA_DIR/logs28.$$" && mv -f "$DATA_DIR/logs28.$$" "$DATA_DIR/logs28") || exit 1
        logs28
        [ "$pref28" = "$2" ] && [ "$LOG28" != /dev/null ] || exit 1
        notify_suite;echo OK;;
    clean28)
        case "$2" in
          disk) d28="$STATE_DIR";;
          ram) d28=$(ram28) || exit 1;;
          *)exit 2;;
        esac
        [ ! -L "$d28" ] || exit 1
        rm -f "$d28/global.log" "$d28/global.log.1" "$d28/watcher.log" "$d28/faults" "$d28/incident28" "$d28/test31" && echo OK;;
    incident28)
        if [ -s "$LOG28/incident28" ];then tail -n 20 "$LOG28/incident28";else echo NONE;fi;;
    reader28)
        # Compare only local read APIs. Never issue settings writes.
        best28=none;max28=0;min28=999999;value28=;disagree28=0
        for method28 in settings cmd;do
            n28=0;total28=0
            for try28 in 1 2 3;do
                start28=$(r13_ms)
                result28=$(adb_reader "$method28") || continue
                stop28=$(r13_ms)
                case "$result28" in 0|1);;*)continue;;esac
                [ -z "$value28" ] || [ "$value28" = "$result28" ] || disagree28=1
                value28=$result28
                elapsed28=$((stop28-start28))
                [ "$elapsed28" -ge 0 ] && [ "$elapsed28" -le 10000 ] || continue
                total28=$((total28+elapsed28));n28=$((n28+1))
            done
            if [ "$n28" = 0 ];then echo "$method28 0/3";continue;fi
            avg28=$((total28/n28))
            echo "$method28 $n28/3 ${avg28}ms"
            if [ "$n28" -gt "$max28" ] || { [ "$n28" = "$max28" ] && [ $((avg28+5)) -lt "$min28" ]; };then
                best28=$method28;max28=$n28;min28=$avg28
            fi
        done
        if [ "$disagree28" = 1 ] || [ "$max28" -lt 2 ];then echo UNSTABLE;exit 0;fi
        (umask 077;echo "$best28" > "$STATE_DIR/reader.$$" && mv -f "$STATE_DIR/reader.$$" "$STATE_DIR/reader.v1") || exit 1
        grep -qx "$best28" "$STATE_DIR/reader.v1" && echo "READER=$best28";;
    sources28)
        for node28 in usb/connected pc_port/connected usb/typec_connected pc_port/typec_connected usb/connected_to_source usb/online usb/usb_type usb/real_type;do
            f28="$USB_SYSFS_ROOT/$node28"
            [ -r "$f28" ] || continue
            good28=0;first28='';stable28=1
            for i28 in 1 2 3;do
                v28=
                IFS= read -r v28 < "$f28" || [ -n "$v28" ] || continue
                [ -n "$v28" ] || continue
                if [ "$good28" = 0 ];then first28=$v28;elif [ "$first28" != "$v28" ];then stable28=0;fi
                good28=$((good28+1))
            done
            case "$node28" in */online|*/usb_type|*/real_type) weight28=0;;*)weight28=$((good28*30+stable28*10));[ "$good28" != 0 ] || weight28=0;;esac
            printf '%s %d %d %.80s\n' "$node28" "$weight28" "$good28" "$first28"
        done
        echo "USB=$(usb_state)";;
    review27) review27 "$2";exit $?;;
    options27) opts27;echo "$detail27 $purge27";;
    auto27-get)
        if [ -f "$DATA_DIR/auto27" ] && grep -qx 1 "$DATA_DIR/auto27";then echo 1;else echo 0;fi;;
    auto27-set)
        case "$2" in 0|1);;*)exit 2;;esac
        (umask 077;echo "$2" > "$DATA_DIR/auto27.$$" && mv -f "$DATA_DIR/auto27.$$" "$DATA_DIR/auto27") || exit 1
        grep -qx "$2" "$DATA_DIR/auto27" && echo OK;;
    options27-purge)
        case "$2" in 0|1);;*) exit 2;;esac
        opts27
        (umask 077;echo "$detail27 $2" > "$DATA_DIR/options27.$$" && mv -f "$DATA_DIR/options27.$$" "$DATA_DIR/options27") || exit 1
        opts27;[ "$purge27" = "$2" ] && echo OK;;
    options27-set)
        case "$2:$3" in 0:0|0:1|15:0|15:1|60:0|60:1);;*)exit 2;;esac
        until27=0
        if [ "$2" != 0 ];then until27=$(($(date +%s)+60*$2));fi
        (umask 077;echo "$until27 $3" > "$DATA_DIR/options27.$$" && mv -f "$DATA_DIR/options27.$$" "$DATA_DIR/options27") || exit 1
        opts27
        [ "$detail27 $purge27" = "$until27 $3" ] || exit 1
        echo OK;;
    category27|recover27)
        result27=$(change27 "$cmd" "$2") || exit 1
        if [ "$result27" = OK ];then sync_watcher;fi
        echo "$result27";;
    reset-section)
        case "$2" in
            cable) keys26='PLUG_ADB_ON UNPLUG_ADB_OFF UNPLUG_DELAY ADB_TIMEOUT PLUG_KEEP_AWAKE LOCK_CLOSE_ADB STOP_ADBD';;
            usb) keys26='USB_MODE RESTORE_USB_MODE';;
            apps) keys26='APP_GUARD APP_GUARD_MODE APP_GUARD_USB_MODE';;
            boot) keys26='BOOT_CLOSE_ADB BOOT_CLOSE_DEV BOOT_UNLOAD_INTE UNLOAD_MODULES';;
            *) exit 2;;
        esac
        [ ! -L "$CONFIG" ] && _i13_validate_config "$CONFIG" || exit 1
        umask 077
        tmp26="$DATA_DIR/reset26.$$"
        trap 'rm -f "$tmp26"' EXIT
        awk -F= -v keys="$keys26" 'BEGIN{n=split(keys,k," ")}
        NR==FNR{v[$1]=$0;next}
        {for(i=1;i<=n;i++)if($1==k[i])next;print}
        END{for(i=1;i<=n;i++){if(!(k[i] in v))exit 1;print v[k[i]]}}' "$MODDIR/config.prop" "$CONFIG" > "$tmp26" &&
        _i13_validate_config "$tmp26" && save9 undo reset && mv -f "$tmp26" "$CONFIG" || exit 1
        notify_suite;sync_watcher;echo OK;;
    upgrade-restore)
        case "$2" in last|prev) src26="$DATA_DIR/upgrade.$2";;*) exit 2;;esac
        valid_backup26 "$src26/config.prop" && [ -s "$src26/.digest" ] || exit 1
        begin9 upgrade || exit 1
        (
            umask 077
            cd "$src26" || exit 1
            for name26 in $HISTORY9;do
                [ ! -L "$name26" ] && [ ! -L "$DATA_DIR/$name26" ] || exit 1
                if [ ! -f "$name26" ];then
                    grep -Fq "  ./$name26" .digest && exit 1
                    continue
                fi
                hash26=$(sha256sum "./$name26") && grep -Fqx "$hash26" .digest || exit 1
                if [ "$name26" = applist.txt ];then _i13_validate_applist "$name26" || exit 1;fi
                _i13_validate_advanced "$name26" "$src26/$name26" || exit 1
            done
            save9 undo upgrade || exit 1
            for name26 in $HISTORY9;do
                [ -f "$name26" ] || continue
                cp "$name26" "$DATA_DIR/.up26.$$" && chmod 600 "$DATA_DIR/.up26.$$" && mv -f "$DATA_DIR/.up26.$$" "$DATA_DIR/$name26" || exit 1
            done
            exit 0
        ) || { rm -f "$DATA_DIR/.up26.$$";finish9 fail;exit 1; }
        finish9 ok && sync_watcher && echo OK;;
    upgrade-read)
        case "$2" in last|prev) src="$DATA_DIR/upgrade.$2";;*) exit 2;;esac
        [ -s "$src/config.prop" ] && [ ! -L "$src" ] || exit 1
        for part in config.prop applist.txt automation.v1;do
            [ ! -L "$src/$part" ] || exit 1
            [ -f "$src/$part" ] || continue
            echo "::$part"
            cat "$src/$part" || exit 1
            echo
        done;;
    corrections)
        for gl in "$GLOBAL_LOG.1" "$GLOBAL_LOG";do
            if [ -r "$gl" ];then cat "$gl";fi
        done | awk '/\[VERIFY\] switch_changed .*actual=1 /{print $1,$2,"检测到重新开启",($6=="wake=ADB"||$7=="wake=ADB"?"· 开关事件":"· 状态复查"),($8~/^rule=[a-z_]+$/?$8:"")}
        /\[VERIFY\] correction=/{print $1,$2,($4=="correction=0"?"已关闭":"未确认关闭")}' | tail -n 60;;
    wifi-state)
        case "$(settings_cmd get global adb_wifi_enabled)" in 0) echo 0;;1) echo 1;;*) echo unknown;;esac;;
    panel-status)
        case "$(adb_get)" in 1) msg=已开启;;0) msg=已关闭;;*) msg=未知;;esac
        if watcher_alive 0; then st=运行中;else st=未运行;fi
        echo "USB 调试$msg · 监听$st";;
    env-get)
        read_env
        printf '%s %s %s %s %s\n' "$net" "$radio" "$combine" "$idle_sec" "$stats_on";;
    env-set)
        shift
        env_valid "$@" || exit 2
        (umask 077;printf '%s %s %s %s %s\n' "$@" > "$ENV_FILE.$$" && mv -f "$ENV_FILE.$$" "$ENV_FILE") || exit 1
        echo OK;;
    env-check)
        shift
        env_valid "$@" || exit 2
        net=$1 radio=$2 combine=$3 idle_sec=0 now=0
        if context_stop; then echo NO;else echo YES;fi;;
    current-wifi) wifi_id;;
    animation-scale) settings_cmd get global animator_duration_scale;;
    config-repair) repair_config;;
    links) if [ -f "${HIST29:-$STATE_DIR}/links" ];then tail -n 2048 "${HIST29:-$STATE_DIR}/links";fi;;
    conflict-scan)
        # Scan only common module entry scripts, never execute third-party code.
        for folder in "${MODDIR%/*}"/*;do
            [ -d "$folder" ] && [ ! -L "$folder" ] && [ "$folder" != "$MODDIR" ] &&
                [ -f "$folder/module.prop" ] && [ ! -e "$folder/disable" ] && [ ! -e "$folder/remove" ] || continue
            label=${folder##*/}
            case "$label" in *[!A-Za-z0-9_.-]*) continue;;esac
            for part in service.sh post-fs-data.sh boot-completed.sh system.prop;do
                src="$folder/$part"
                [ -f "$src" ] && [ ! -L "$src" ] || continue
                if head -c 131072 "$src" 2>/dev/null | grep -Eq 'adb(_wifi)?_enabled|sys[.]usb[.]config|ctl[.](start|stop).*adbd|stop +adbd|setFunctions';then
                    echo "$label  ·  $part";break
                fi
            done
        done
        exit 0;;
    time-report)
        for f in "$STATE_DIR"/day.????????;do
            [ -f "$f" ] || continue
            read -r a b < "$f" || continue
            echo "${f##*.} $a $b"
        done
        exit 0;;
    count-report)
        for f in "$STATE_DIR"/count.????????; do
            [ -f "$f" ] || continue
            read -r a b c d < "$f" || continue
            echo "${f##*.} $a $b $c ${d:-0}"
        done
        exit 0;;
    time-clear) rm -f "${HIST29:-$STATE_DIR}/activity27" "${HIST29:-$STATE_DIR}/links" "$STATE_DIR"/day.???????? "$STATE_DIR"/count.????????;;
    auth-count)
        if [ -r /data/misc/adb/adb_keys ];then awk 'NF {n++} END{print n+0}' /data/misc/adb/adb_keys;else echo unknown;fi;;
    dev-settings)
        result=$(am start -a android.settings.APPLICATION_DEVELOPMENT_SETTINGS 2>&1) || exit 1
        case "$result" in *Error*|*Exception*|*unable*) exit 1;;esac
        echo OK;;
    wifi-off)
        rm -f "$STATE_DIR/wifi.until"
        settings_cmd put global adb_wifi_enabled 0 || exit 1
        [ "$(settings_cmd get global adb_wifi_enabled)" = 0 ] || exit 1
        echo OK;;
    health|events|events-clear|events-export) health_cmd "$@"; exit $?;;
    policy-status|policy-set|session) policy_cmd "$@"; exit $?;;
    runtime13) shift; runtime13_cmd "$@"; exit $?;;
    rules13) shift; rules13_cmd "$@"; exit $?;;
    integrity13) shift; integrity13_cmd "$@"; exit $?;;
    wireless)
        # 交给系统展示配对和授权；部分 ROM 仅支持跳转至开发者选项。
        for action in android.settings.WIRELESS_DEBUGGING_SETTINGS android.settings.APPLICATION_DEVELOPMENT_SETTINGS; do
            result=$(am start -a "$action" 2>&1) || continue
            case "$result" in *Error*|*Exception*|*unable*) continue;; esac
            echo "OPENED=$action"; exit 0
        done
        exit 1
        ;;
    status)
        snapshot_check=1
        line_before=
        if [ -r "$DECISION" ]; then IFS= read -r line_before < "$DECISION"; fi
        # 一次性输出 WebUI / 自动化接口需要的全部状态键值。
        usb=$(usb_state 2>/dev/null)
        [ "$usb" = "1" ] || usb=0

        # 一次 settings list 同时读取 ADB 与开发者选项，减少两次启动 app_process 的开销；
        # 若该命令不可用或没有结果，再回退到单独 get。
        adb=""
        dev=""
        # 单次过滤，避免将整个设置表分别复制到多个管道。
        read -r adb dev wifi <<VALUES
$(settings_cmd list global 2>/dev/null | awk -F= '
    BEGIN{a=d=w="-"}
    {sub(/\r$/,"",$2)}
    $2~/^[01]$/ {
        if($1=="adb_enabled")a=$2
        if($1=="development_settings_enabled")d=$2
        if($1=="adb_wifi_enabled")w=$2
    }
    END{print a,d,w}')
VALUES
        [ "$dev" != - ] || dev=
        [ "$wifi" != - ] || wifi=
        case "$adb" in 0|1) ;; *) adb=$(adb_get);;esac
        [ -n "$dev" ] || dev=$(dev_get)
        [ -n "$adb" ] || adb=unknown
        [ -n "$dev" ] || dev=unknown

        # 默认快速状态只检查 PID 文件；--full/--json 才允许扫描真实进程。
        full=0
        case "${2:-}" in --json|--full) full=1 ;; esac
        # 总开关关闭时直接视为未运行，避免每次状态刷新都扫描进程。
        if [ ! -f "$MODDIR/disable" ] && [ ! -f "$MODDIR/remove" ] && watcher_needed; then
            needed=1
            if [ "$full" = "1" ]; then
                if watcher_alive; then alive=1; else alive=0; fi
            else
                if watcher_alive 0; then alive=1; else alive=0; fi
            fi
        else
            needed=0
            alive=0
        fi

        loaded=0
        names=$UNLOAD_MODULES
        [ -n "$names" ] || names=inte
        for m in $names; do
            case "$m" in
                ''|*[!A-Za-z0-9_-]*) continue ;;
            esac
            if grep -q "^${m} " /proc/modules 2>/dev/null; then
                loaded=1
                break
            fi
        done
        inte=$loaded

        if force_active; then forced=1; else forced=0; fi
        # 默认快速状态：只读缓存，不调用 svc/dumpsys，避免 WebUI 定时刷新卡顿。
        # --full / --json 才读取实际 USB 功能与锁屏状态，供诊断和自动化使用。
        usbmethod=$(usb_method_get)
        [ -n "$usbmethod" ] || usbmethod=unknown
        locked=unknown
        if [ "$full" = "1" ]; then
            usbfuncs=$(current_usb_functions)
            [ -n "$usbfuncs" ] || usbfuncs=unknown
            usb_functions_cache_write "$usbfuncs"
            if [ "$LOCK_CLOSE_ADB" = "开启" ]; then
                if screen_locked; then locked=1; else locked=0; fi
            fi
        else
            # 直接读取系统 USB 状态，避免手动切换后继续显示上一次的缓存。
            usbfuncs=$(getprop sys.usb.state 2>/dev/null)
            case "$usbfuncs" in *[!a-z_,]*) usbfuncs="";; esac
            # 旧缓存无法证明当前 USB 通道仍然开启。
            [ -n "$usbfuncs" ] || usbfuncs=unknown
        fi

        snapshot=$(policy_status)
        # 强制关闭或列表与规则冲突时用直接读数校正，避免异步列表误报。
        case "$forced:$adb:$snapshot" in
            1:*|0:1:*TARGET=0*)
                direct=$(adb_get)
                case "$direct" in 0|1) adb=$direct;;esac;;
        esac
        if [ "${2:-}" = "--json" ]; then
            case "$adb" in 1|0) adb_json="$adb" ;; *) adb_json=null ;; esac
            case "$dev" in 1|0) dev_json="$dev" ;; *) dev_json=null ;; esac
            case "$locked" in 1|0) locked_json="$locked" ;; *) locked_json=null ;; esac
            printf '{"module":"disable_adb_inte","usb":%s,"adb":%s,"forced":%s,"dev":%s,"watcher":%s,"watcher_needed":%s,"inte":%s,"locked":%s,"usbfuncs":"%s","usbmode":"%s","usbmethod":"%s","config":{"auto_switch":"%s","plug_adb_on":"%s","unplug_adb_off":"%s","stop_adbd":"%s","app_guard":"%s","app_guard_mode":"%s","app_guard_usb_mode":"%s","usb_mode":"%s","restore_usb_mode":"%s","lock_close_adb":"%s","adb_timeout":"%s","plug_keep_awake":"%s","unplug_delay":"%s","boot_unload_inte":"%s","unload_modules":"%s","boot_close_adb":"%s","boot_close_dev":"%s"}}\n' \
                "$usb" "$adb_json" "$forced" "$dev_json" "$alive" "$needed" "$inte" "$locked_json" \
                "$(json_escape "$usbfuncs")" "$(json_escape "$USB_MODE")" "$(json_escape "$usbmethod")" \
                "$(json_escape "$AUTO_SWITCH")" "$(json_escape "$PLUG_ADB_ON")" "$(json_escape "$UNPLUG_ADB_OFF")" \
                "$(json_escape "$STOP_ADBD")" "$(json_escape "$APP_GUARD")" "$(json_escape "$APP_GUARD_MODE")" "$(json_escape "$APP_GUARD_USB_MODE")" \
                "$(json_escape "$USB_MODE")" "$(json_escape "$RESTORE_USB_MODE")" "$(json_escape "$LOCK_CLOSE_ADB")" \
                "$(json_escape "$ADB_TIMEOUT")" "$(json_escape "$PLUG_KEEP_AWAKE")" "$(json_escape "$UNPLUG_DELAY")" \
                "$(json_escape "$BOOT_UNLOAD_INTE")" "$(json_escape "$UNLOAD_MODULES")" "$(json_escape "$BOOT_CLOSE_ADB")" "$(json_escape "$BOOT_CLOSE_DEV")"
            exit 0
        fi

        if [ "$full" = 1 ]; then adb_diag; fi
        if [ "$full" = 0 ];then
            echo "ADBD_SERVICE=$(diag_prop init.svc.adbd)"
        fi
        if [ -s "$STATE_DIR/adbd.stopped" ];then echo ADBD_RECOVERY=pending;else echo ADBD_RECOVERY=none;fi
        echo "FORCED=$forced"
        echo "RUN_MODE=$run_mode"
        if [ -f "$DATA_DIR/usb.lock" ];then echo PERSIST_LOCK=1;fi
        echo "USB=$usb"
        echo "ADB=$adb"
        echo "DEV=$dev"
        echo "WATCHER=$alive"
        echo "WATCHER_NEEDED=$needed"
        echo "INTE=$inte"
        echo "USBFUNCS=$usbfuncs"
        echo "USBMODE=$USB_MODE"
        echo "USBMETHOD=$usbmethod"
        echo "LOCKED=$locked"
        echo "WIFI_ADB=${wifi:-unknown}"
        if [ -r /data/misc/adb/adb_keys ]; then
            awk 'NF {n++} END {print "AUTH_COUNT=" n+0}' /data/misc/adb/adb_keys 2>/dev/null
        fi
        printf '%s\n' "$snapshot"
        if [ "$forced" = 0 ] && [ -r "$STATE_DIR/manual.v1" ]; then
            read -r manual_adb stamp < "$STATE_DIR/manual.v1"
            if [ "$manual_adb" = "$adb" ]; then
                echo "MANUAL=$manual_adb"; echo "MANUAL_AT=$stamp"
            fi
        fi
        case "$forced:$snapshot" in
            1:*|*TARGET=0*)
                if [ "$adb" = 1 ] && [ "${manual_adb:-}" != 1 ]; then
                    if [ ! -e "$STATE_DIR/mismatch.v1" ]; then
                        : > "$STATE_DIR/mismatch.v1"
                        global_log STATUS "mismatch usb=$usb expected=0 actual=1 direct=${direct:-unknown} funcs=$usbfuncs"
                    fi
                elif [ -f "$STATE_DIR/mismatch.v1" ]; then rm -f "$STATE_DIR/mismatch.v1";fi;;
            *) if [ -f "$STATE_DIR/mismatch.v1" ];then rm -f "$STATE_DIR/mismatch.v1";fi;;
        esac
        ;;

    toggle)
        # 切换一个布尔配置项。只允许白名单 KEY，防止把任意内容写进 config.prop。
        # 写入后立即回读确认，并同步启动/停止后台监听进程。
        key="${2:-}"
        case "$key" in
            AUTO_SWITCH|PLUG_ADB_ON|UNPLUG_ADB_OFF|STOP_ADBD|APP_GUARD|RESTORE_USB_MODE|LOCK_CLOSE_ADB|PLUG_KEEP_AWAKE|BOOT_UNLOAD_INTE|BOOT_CLOSE_ADB|BOOT_CLOSE_DEV) ;;
            *) echo "invalid key: $key" >&2; exit 2 ;;
        esac

        cur=""
        if [ -r "$CONFIG" ]; then
            cur=$(sed -n "s/^${key}=//p" "$CONFIG" 2>/dev/null | tr -d '\r' | head -n1)
        fi

        case "$cur" in
            开启) new=关闭 ;;
            关闭) new=开启 ;;
            *)
                eval "cur=\${$key}"
                if [ "$cur" = "关闭" ]; then new=开启; else new=关闭; fi
                ;;
        esac

        if [ -r "$CONFIG" ] && grep -q "^${key}=" "$CONFIG" 2>/dev/null; then
            sed -i "s/^${key}=.*/${key}=${new}/" "$CONFIG"
        else
            printf '\n%s=%s\n' "$key" "$new" >> "$CONFIG"
        fi

        result=$(sed -n "s/^${key}=//p" "$CONFIG" 2>/dev/null | tr -d '\r' | head -n1)
        if [ "$result" != "$new" ]; then
            echo "write failed: $key" >&2
            exit 1
        fi

        # 配置变化后同步监听进程状态：
        # 自动开关关闭或没有自动项目时停止监听；重新开启任一功能时自动恢复监听
        load_config
        # 关闭插线常亮时立刻恢复原 stay_on 设置；关闭 USB 恢复时恢复之前保存的 USB 模式。
        if [ "$key" = "PLUG_KEEP_AWAKE" ] && [ "$new" = "关闭" ]; then
            stay_awake_restore
        fi
        if [ "$key" = "RESTORE_USB_MODE" ] && [ "$new" = "关闭" ]; then
            usb_restore_mode
        fi
        # 关闭总开关时强制清理所有监听进程，避免 PID 文件缺失时残留。
        if [ "$key" = "AUTO_SWITCH" ] && [ "$new" = "关闭" ]; then
            rm -f "$STATE_DIR/wifi.until"
            cleanup_stray_watchers
        fi
        if watcher_needed; then
            if ! watcher_alive; then
                start_watcher
            fi
        else
            stop_watcher
        fi

        global_log CONFIG "$key=$result"
        echo "${key}=${result}"
        ;;

    set-usb-mode)
        # 设置 USB 模式选择器：keep 表示不修改用户/系统当前设置。
        mode="${2:-keep}"
        case "$mode" in
            keep|mtp|ptp|rndis|ncm|midi|audio_source|uvc) ;;
            *) echo "invalid usb mode: $mode" >&2; exit 2 ;;
        esac

        if [ -r "$CONFIG" ] && grep -q '^USB_MODE=' "$CONFIG" 2>/dev/null; then
            sed -i "s/^USB_MODE=.*/USB_MODE=${mode}/" "$CONFIG"
        else
            printf '\nUSB_MODE=%s\n' "$mode" >> "$CONFIG"
        fi

        result=$(sed -n 's/^USB_MODE=//p' "$CONFIG" 2>/dev/null | tr -d '\r' | head -n1)
        if [ "$result" != "$mode" ]; then
            echo "write failed: USB_MODE" >&2
            exit 1
        fi

        load_config
        # 切回“保持默认”且开启恢复功能时，恢复切换前的 USB 模式。
        if [ "$result" = "keep" ] && [ "$RESTORE_USB_MODE" = "开启" ]; then
            usb_restore_mode
        fi
        if watcher_needed; then
            if ! watcher_alive; then
                start_watcher
            fi
        else
            stop_watcher
        fi

        echo "USB_MODE=${result}"
        ;;

    set-timeout)
        # 设置插线超时关闭 ADB 的分钟数；0 表示关闭。
        val="${2:-0}"
        case "$val" in ''|*[!0-9]*) echo "invalid timeout: $val" >&2; exit 2 ;; esac
        [ "$val" -le 1440 ] || { echo "invalid timeout: $val" >&2; exit 2; }
        write_config_key ADB_TIMEOUT "$val"
        result=$(sed -n 's/^ADB_TIMEOUT=//p' "$CONFIG" 2>/dev/null | tr -d '\r' | head -n1)
        if [ "$result" != "$val" ]; then echo "write failed: ADB_TIMEOUT" >&2; exit 1; fi
        sync_watcher
        echo "ADB_TIMEOUT=${result}"
        ;;

    set-guard-mode)
        # 设置应用保护模式：blacklist 所选应用关闭 ADB；whitelist 仅所选应用保持 ADB。
        val="${2:-blacklist}"
        case "$val" in blacklist|whitelist) ;; *) echo "invalid guard mode: $val" >&2; exit 2 ;; esac
        write_config_key APP_GUARD_MODE "$val"
        result=$(sed -n 's/^APP_GUARD_MODE=//p' "$CONFIG" 2>/dev/null | tr -d '\r' | head -n1)
        if [ "$result" != "$val" ]; then echo "write failed: APP_GUARD_MODE" >&2; exit 1; fi
        sync_watcher
        echo "APP_GUARD_MODE=${result}"
        ;;

    set-guard-usb-mode)
        # 设置应用保护触发时使用的 USB 模式。
        val="${2:-keep}"
        case "$val" in keep|mtp|ptp|rndis|ncm|midi|audio_source|uvc) ;; *) echo "invalid guard usb mode: $val" >&2; exit 2 ;; esac
        write_config_key APP_GUARD_USB_MODE "$val"
        result=$(sed -n 's/^APP_GUARD_USB_MODE=//p' "$CONFIG" 2>/dev/null | tr -d '\r' | head -n1)
        if [ "$result" != "$val" ]; then echo "write failed: APP_GUARD_USB_MODE" >&2; exit 1; fi
        sync_watcher
        echo "APP_GUARD_USB_MODE=${result}"
        ;;

    set-unplug-delay)
        # 设置拔线后延迟关闭 ADB 的秒数；0 表示立即关闭。
        val="${2:-0}"
        case "$val" in ''|*[!0-9]*) echo "invalid delay: $val" >&2; exit 2 ;; esac
        [ "$val" -le 300 ] || { echo "invalid delay: $val" >&2; exit 2; }
        write_config_key UNPLUG_DELAY "$val"
        result=$(sed -n 's/^UNPLUG_DELAY=//p' "$CONFIG" 2>/dev/null | tr -d '\r' | head -n1)
        if [ "$result" != "$val" ]; then echo "write failed: UNPLUG_DELAY" >&2; exit 1; fi
        sync_watcher
        echo "UNPLUG_DELAY=${result}"
        ;;

    restore-usb-mode)
        # 手动恢复切换前的 USB 功能列表。
        if [ -f "$USB_PREV_FILE" ]; then
            usb_restore_mode
            if [ -f "$USB_PREV_FILE" ]; then
                echo "RESTORED=0"
            else
                echo "RESTORED=1"
            fi
        else
            echo "RESTORED=0"
        fi
        echo "USBFUNCS=$(usb_functions_get live)"
        ;;

    logs)
        # 输出最近 N 行监听日志供 WebUI 诊断面板显示。
        n="${2:-80}"
        case "$n" in ''|*[!0-9]*) n=80 ;; esac
        [ "$n" -ge 1 ] 2>/dev/null || n=80
        [ "$n" -le 200 ] 2>/dev/null || n=200
        if [ -f "$WATCHER_LOG" ]; then
            tail -n "$n" "$WATCHER_LOG" 2>/dev/null
        fi
        ;;

    save-backup)
        # 将 WebUI 通过 stdin 传入的备份 JSON 保存到下载目录。
        mkdir -p "$STATE_DIR" 2>/dev/null
        tmp="$STATE_DIR/backup.tmp"
        cat > "$tmp" || { echo "write failed" >&2; exit 1; }
        sz=$(wc -c < "$tmp" 2>/dev/null | tr -d ' ')
        if [ -z "$sz" ] || [ "$sz" -le 0 ] || [ "$sz" -gt 262144 ]; then
            rm -f "$tmp"
            echo "invalid backup size" >&2
            exit 1
        fi
        ts=$(date '+%Y%m%d-%H%M%S')
        exp_dir=$(export_dir)
        mkdir -p "$exp_dir" 2>/dev/null || true
        out="$exp_dir/disable_adb_inte-backup-$ts.json"
        if ! cp "$tmp" "$out" 2>/dev/null; then
            out="/data/local/tmp/disable_adb_inte-backup-$ts.json"
            if ! cp "$tmp" "$out" 2>/dev/null; then
                rm -f "$tmp"
                echo "write failed" >&2
                exit 1
            fi
        fi
        chmod 644 "$out" 2>/dev/null || true
        rm -f "$tmp"
        echo "BACKUP=$out"
        ;;

    import-config)
        # 从 stdin 读取 KEY=VALUE，仅写入白名单内的合法配置项。
        mkdir -p "$STATE_DIR" 2>/dev/null
        umask 077
        tmp="$STATE_DIR/import.tmp.$$"
        prior="$DATA_DIR/config.prior.$$"
        prepared="$DATA_DIR/config.ready.$$"
        trap 'rm -f "$tmp" "$prior" "$prepared"' EXIT
        cp "$CONFIG" "$prior" && cp "$prior" "$prepared" || exit 1
        live_config=$CONFIG;CONFIG=$prepared
        cat > "$tmp" || { echo "write failed" >&2; exit 1; }
        sz=$(wc -c < "$tmp" 2>/dev/null | tr -d ' ')
        if [ -z "$sz" ] || [ "$sz" -gt 262144 ]; then
            rm -f "$tmp"
            echo "invalid import size" >&2
            exit 1
        fi
        seen_keys=" "
        imported=0
        rejected=0
        while IFS= read -r line || [ -n "$line" ]; do
            line=${line%"$CR"}
            case "$line" in ''|'#'*) continue ;; esac
            case "$line" in *=*) ;; *) rejected=$((rejected+1)); continue ;; esac
            key=${line%%=*}
            val=${line#*=}
            ok=0
            case "$key" in
                AUTO_SWITCH|PLUG_ADB_ON|UNPLUG_ADB_OFF|STOP_ADBD|APP_GUARD|RESTORE_USB_MODE|LOCK_CLOSE_ADB|PLUG_KEEP_AWAKE|BOOT_UNLOAD_INTE|BOOT_CLOSE_ADB|BOOT_CLOSE_DEV)
                    case "$val" in 开启|关闭) ok=1 ;; esac ;;
                USB_MODE|APP_GUARD_USB_MODE)
                    case "$val" in keep|mtp|ptp|rndis|ncm|midi|audio_source|uvc) ok=1 ;; esac ;;
                APP_GUARD_MODE)
                    case "$val" in blacklist|whitelist) ok=1 ;; esac ;;
                ADB_TIMEOUT)
                    case "$val" in ''|*[!0-9]*) ;; *) [ "$val" -le 1440 ] && ok=1 ;; esac ;;
                UNPLUG_DELAY)
                    case "$val" in ''|*[!0-9]*) ;; *) [ "$val" -le 300 ] && ok=1 ;; esac ;;
                UNLOAD_MODULES)
                    norm=$(printf '%s' "$val" | tr -d '"' | tr ',' ' ' | tr '\t' ' ' | tr -s ' ' | sed 's/^ *//;s/ *$//')
                    vok=1
                    out=""
                    set -f
                    for m in $norm; do
                        case "$m" in ''|*[!A-Za-z0-9_-]*) vok=0; break ;; esac
                        out="${out:+$out }$m"
                    done
                    set +f
                    if [ "$vok" = "1" ] && [ -n "$out" ]; then val="$out"; ok=1; fi ;;
            esac
            if [ "$ok" != "1" ]; then
                rejected=$((rejected+1))
                continue
            fi
            case "$seen_keys" in *" $key "*) rejected=$((rejected+1));continue;;esac
            seen_keys="$seen_keys$key "
            if [ "$key" = "UNLOAD_MODULES" ]; then
                if [ -r "$CONFIG" ] && grep -q '^UNLOAD_MODULES=' "$CONFIG" 2>/dev/null; then
                    sed -i "s|^UNLOAD_MODULES=.*|UNLOAD_MODULES=\"${val}\"|" "$CONFIG"
                else
                    printf '\nUNLOAD_MODULES="%s"\n' "$val" >> "$CONFIG"
                fi
            else
                write_config_key "$key" "$val"
            fi
            if [ "$?" != 0 ];then exit 1;fi
            imported=$((imported+1))
        done < "$tmp"
        CONFIG=$live_config
        if [ "$rejected" != 0 ] || [ "$imported" = 0 ];then
            echo "IMPORTED=0 REJECTED=$rejected";exit 2
        fi
        cmp -s "$prior" "$CONFIG" || { echo '配置在导入过程中有变化' >&2;exit 1; }
        mv -f "$prior" "$DATA_DIR/config.before-import" && mv -f "$prepared" "$CONFIG" || exit 1
        sync_watcher
        echo "IMPORTED=$imported REJECTED=$rejected"
        ;;

    reset-config)
        # 恢复默认配置：恢复系统常亮/原始 USB 模式，重置 config.prop 与 applist.txt。
        stay_awake_restore
        rm -f "$STATE_DIR/wifi.until" "$DATA_DIR/order.v1" "$SUITE" "$SCENES" "$ALERTS" "$DATA_DIR/chains.v1" "$DATA_DIR/monitor.v1" "$DATA_DIR/users.v1" "$DATA_DIR/timings.v1" "$DATA_DIR/clock12" "$DATA_DIR/features14" "$STATE_DIR/user14" "$STATE_DIR/evidence14" "$DATA_DIR/trusted11" "$DATA_DIR/learn.v1" "$DATA_DIR/subscription.v1" "$DATA_DIR/limits.v1" "$DATA_DIR/nested.v1" "$DATA_DIR/windows.v1" "$DATA_DIR/groups.v1" "$DATA_DIR/shortcut.v1" "$DATA_DIR/calendar.v1" "$ENV_FILE" "$RULES" "$SESSION_FILE" "$DECISION" || exit 1
        usb_restore_mode
        if [ -f "$MODDIR/config.prop" ]; then
            cp "$MODDIR/config.prop" "$CONFIG" 2>/dev/null || true
            chmod 600 "$CONFIG" 2>/dev/null || true
        else
            rm -f "$CONFIG" 2>/dev/null || true
        fi
        : > "$APP_LIST_FILE" 2>/dev/null || true
        rm -f "$USB_METHOD_FILE" 2>/dev/null || true
        sync_watcher
        echo "RESET=1"
        ;;

    set-apps)
        # WebUI 保存应用列表：从标准输入读取原始文本，逐行校验为合法包名后
        # 排序去重并原子替换 APP_LIST_FILE，避免读写过程中出现半截文件。
        mkdir -p "$STATE_DIR" 2>/dev/null
        tmp="$STATE_DIR/applist.tmp.$$"
        tmp_out="$STATE_DIR/applist.out.$$"

        cat > "$tmp" || { echo "write failed" >&2; exit 1; }

        # 去 CR、去首尾空白、只保留合法包名、排序去重
        tr -d '\r' < "$tmp" | \
            sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | \
            grep -E '^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)+$' | \
            sort -u > "$tmp_out" || true

        if ! mv -f "$tmp_out" "$APP_LIST_FILE" 2>/dev/null; then
            rm -f "$tmp" "$tmp_out" 2>/dev/null
            echo "write failed: $APP_LIST_FILE" >&2
            exit 1
        fi
        chmod 600 "$APP_LIST_FILE" 2>/dev/null || true
        rm -f "$tmp" 2>/dev/null

        count=$(wc -l < "$APP_LIST_FILE" 2>/dev/null | tr -d ' ')
        [ -n "$count" ] || count=0
        echo "APPS=$count"
        ;;

    set-modules)
        # 保存需要开机卸载的内核模块列表；规范化空格/逗号并校验字符集，
        # 配置文件中使用双引号包裹，方便 load_config 读取时保留空格分隔列表。
        raw="${2:-}"
        norm=$(printf '%s' "$raw" | tr ',' ' ' | tr '\t' ' ' | tr -s ' ' | sed 's/^ *//;s/ *$//')
        valid=1
        out=""
        for m in $norm; do
            case "$m" in
                ''|*[!A-Za-z0-9_-]*) valid=0; break ;;
            esac
            out="${out:+$out }$m"
        done
        if [ "$valid" != "1" ] || [ -z "$out" ]; then
            echo "invalid modules: $raw" >&2
            exit 2
        fi

        if [ -r "$CONFIG" ] && grep -q '^UNLOAD_MODULES=' "$CONFIG" 2>/dev/null; then
            sed -i "s|^UNLOAD_MODULES=.*|UNLOAD_MODULES=\"${out}\"|" "$CONFIG"
        else
            printf '\nUNLOAD_MODULES="%s"\n' "$out" >> "$CONFIG"
        fi

        result=$(sed -n 's/^UNLOAD_MODULES=//p' "$CONFIG" 2>/dev/null | tr -d '\r"' | head -n1)
        if [ "$result" != "$out" ]; then
            echo "write failed: UNLOAD_MODULES" >&2
            exit 1
        fi
        echo "UNLOAD_MODULES=${result}"
        ;;

    save-base64)
        # 内置更新下载使用：WebUI 将 ZIP 切成 base64 分块逐次写入。
        # mode=reset 表示第一块（覆盖旧临时文件），其它值为追加。
        # 只允许安全的 .zip 文件名，防止路径穿越。
        name="${2:-}"
        mode="${3:-}"
        case "$name" in
            ''|*[!A-Za-z0-9._-]*|.*) echo "invalid filename" >&2; exit 2 ;;
        esac
        case "$name" in
            *.zip) ;;
            *) echo "invalid filename: only .zip" >&2; exit 2 ;;
        esac
        mkdir -p "$STATE_DIR" 2>/dev/null
        part="$STATE_DIR/download-$name.part"
        tmp="$STATE_DIR/download-$name.tmp"
        b64="$STATE_DIR/download-$name.b64"
        cat > "$tmp" || { echo "write failed" >&2; exit 1; }
        tr -d '\r\n' < "$tmp" > "$b64"
        if [ ! -s "$b64" ] || ! grep -Eq '^[A-Za-z0-9+/=]+$' "$b64"; then
            rm -f "$tmp" "$b64"
            echo "invalid base64" >&2
            exit 2
        fi
        if [ "$mode" = "reset" ]; then
            if ! decode_base64_file "$b64" "$part" reset; then
                rm -f "$tmp" "$b64" "$part"
                echo "decode failed" >&2
                exit 1
            fi
        else
            if ! decode_base64_file "$b64" "$part" append; then
                rm -f "$tmp" "$b64"
                echo "decode failed" >&2
                exit 1
            fi
        fi
        rm -f "$tmp" "$b64"
        size=$(wc -c < "$part" 2>/dev/null | tr -d ' ')
        [ -n "$size" ] || size=0
        echo "PART=$size"
        ;;

    finish-download)
        # 只接受与发布附件完全匹配的模块。校验成功前不动已有的下载文件。
        name=${2:-}; expected=${3:-}; digest=${4:-}; tag=${5:-}
        case "$digest" in *[!0-9a-f]*) exit 2;; esac
        case "$expected" in ''|*[!0-9]*|?????????*) exit 2;; esac
        case "$tag" in *[!0-9v.]*) exit 2;; esac
        [ "${#digest}" = 64 ] && [ "$expected" -gt 0 ] && [ "$expected" -le 67108864 ] &&
            printf '%s\n' "$tag" | grep -Eq '^v[1-9][0-9]*\.[0-9]+\.[0-9]+$' || exit 2
        [ "$name" = "disable_adb_inte-$tag.zip" ] || exit 2
        part="$STATE_DIR/download-$name.part"
        [ -f "$part" ] || exit 1
        command -v sha256sum >/dev/null && command -v unzip >/dev/null || {
            echo "缺少校验工具，请从发布页下载" >&2; exit 1
        }
        # 取走本次完成的临时包，避免另一页面重试时覆盖正在核对的文件。
        work=$(mktemp -d "$STATE_DIR/verify.XXXXXX") || exit 1
        stage=''
        trap 'rm -f "$work/package.zip" "$work/prop"; rmdir "$work" 2>/dev/null; if [ -n "$stage" ];then rm -f "$stage";fi' EXIT
        file="$work/package.zip"
        mv "$part" "$file" || exit 1
        verify_package_bytes() {
            [ "$(wc -c < "$1" | tr -d ' ')" = "$expected" ] || return 1
            sum=$(sha256sum "$1") || return 1
            [ "${sum%% *}" = "$digest" ]
        }
        verify_package_bytes "$file" || { echo "附件大小或 SHA-256 不符" >&2; exit 1; }
        unzip -p "$file" module.prop > "$work/prop" 2>/dev/null &&
            [ "$(sed -n 's/^id=//p' "$work/prop")" = disable_adb_inte ] &&
            [ "$(sed -n 's/^version=//p' "$work/prop")" = "$tag" ] || {
            echo "ZIP、模块 ID 或版本不符" >&2; exit 1
        }
        for dir in "$(export_dir)" /data/local/tmp; do
            mkdir -p "$dir" 2>/dev/null || continue
            final="$dir/$name"
            [ ! -d "$final" ] || continue
            stage=$(mktemp "$dir/.$name.XXXXXX") || continue
            if cat "$file" > "$stage" && verify_package_bytes "$stage";then
                chmod 644 "$stage" 2>/dev/null || true
                if mv -f "$stage" "$final";then
                    stage=''; echo "DOWNLOAD=$final"; exit 0
                fi
            fi
            rm -f "$stage"
        done
        echo "保存失败" >&2; exit 1
        ;;

    adb-on|adb-off|adb-toggle)
        case "$cmd" in
            adb-on) requested=1;;
            adb-off) requested=0;;
            adb-toggle) case "$(adb_get)" in 1) requested=0;; 0) requested=1;; *) exit 1;; esac;;
        esac
        if [ "$requested" = 1 ] && force_active; then echo '请先解除强制关闭' >&2;exit 1;fi
        if [ "$requested" = 1 ] && watcher_needed; then
            suite_load;suite_clock
            limits_read;now=$(ticks);limits_sensors
            if [ -n "$limit_block" ];then echo "受限 $limit_block" >&2;exit 1;fi
            if [ -s "$DATA_DIR/groups.v1" ] || [ -e "$DATA_DIR/nested.v1" ];then
                link=$(link_type);combined_check
                if [ "$group_hit$nested_hit" != 00 ];then echo '组合保护生效中' >&2;exit 1;fi
            fi
            if suite_restrict;then echo "受限 $limit_reason" >&2;exit 1;fi
            read_rules
            read_env
            now=$(ticks)
            # 断线待机已省去前台和锁屏扫描，手动开启前必须即时核对。
            if [ "$LOCK_CLOSE_ADB" = 开启 ] && screen_locked;then echo '锁屏保护生效中' >&2;exit 1;fi
            if app_guard_active;then echo '应用保护生效中' >&2;exit 1;fi
            if context_stop;then echo '环境限制生效中' >&2;exit 1;fi
            if extra_stop; then echo "电量或日期保护生效中" >&2; exit 1; fi
            if [ "$qs" != - ] && quiet_now "$(date +%H:%M)"; then echo '定时关闭生效中' >&2; exit 1; fi
            if [ -r "$DECISION" ] && watcher_alive 0; then
                read -r owner why rest < "$DECISION"
                case "$why" in locked|guard|quiet|timeout|filtered|delay|screen_off|screen_unknown|network|invalid_rules|battery|calendar|combined|battery_unknown) echo '保护规则生效中' >&2; exit 1;; esac
            fi
        fi
        # 先撤销上次手动开启的标识，关闭失败时仍允许监听器纠偏。
        if [ "$requested" = 0 ]; then
            manual_usb=$(usb_state)
            log_close manual_before "$(adb_get)"
            rm -f "$STATE_DIR/manual.v1"
            if [ -r "$WATCHER_PID_FILE" ] && read -r daemon < "$WATCHER_PID_FILE"; then
                read_session "$daemon"
                suite_load
                if [ "$hold_off" = 1 ] && [ "$manual_usb" = 1 ] && watcher_alive 0;then save_session "$daemon" stop 0
                else case "$session" in timer|plug) save_session "$daemon" stop 0;; esac;fi
            fi
        fi
        if [ "$requested" = 1 ];then
            printf '%s %s\n' "$$" "$(ticks)" > "$STATE_DIR/pending.$$" && mv -f "$STATE_DIR/pending.$$" "$STATE_DIR/manual.pending"
        fi
        if [ "$requested" = 1 ] && [ -r "$WATCHER_PID_FILE" ] && read -r daemon < "$WATCHER_PID_FILE";then
            read_session "$daemon";if [ "$session" = stop ];then save_session "$daemon" none 0;fi
        fi
        set_adb "$requested"
        if [ "$requested" = 1 ] && [ -s "$STATE_DIR/adbd.stopped" ];then
            resume_owned_adbd manual || resume_owned_adbd manual || :
        fi
        actual=$(adb_get)
        global_log MANUAL "target=$requested readback=${actual:-unknown}"
        if [ "$requested" = 0 ]; then
            sleep 0.22 2>/dev/null || sleep 1
            actual=$(adb_get)
            if [ "$actual" != 0 ]; then
                if command -v cmd >/dev/null 2>&1;then adb_write cmd 0 || :;else set_adb 0;fi
                sleep 0.32 2>/dev/null || sleep 1
                actual=$(adb_get)
            fi
            if [ "$STOP_ADBD" = 开启 ];then
                adbd_fallback manual "$manual_usb" "$actual"
                actual=$(adb_get)
            fi
            log_close manual_after "$actual"
            global_log DIAG "$(adb_diag | tr '\n' ' ')"
            manual_funcs=$(current_usb_functions)
            usb_functions_cache_write "$manual_funcs"
            global_log MANUAL "verify=${actual:-unknown} funcs=${manual_funcs:-unknown}"
        fi
        if [ "$actual" = "$requested" ] && ! force_active; then
            if [ "$actual" = 1 ]; then code=manual_on; else code=manual_off; fi
            printf '%s %s\n' "$actual" "$(date +%s)" > "$STATE_DIR/manual.$$" && mv -f "$STATE_DIR/manual.$$" "$STATE_DIR/manual.v1"
            record_event "$code" "$actual" "$(usb_state)"
        fi
        if [ "$requested" = 1 ] && read -r pending_owner stamp < "$STATE_DIR/manual.pending" && [ "$pending_owner" = "$$" ];then
            rm -f "$STATE_DIR/manual.pending"
        fi
        if [ "$cmd" = adb-on ]; then echo "ADB=$actual DEV=$(dev_get) ADBD_SERVICE=$(diag_prop init.svc.adbd)"; else echo "ADB=$actual"; fi
        ;;

    dev-on)
        # 手动开启开发者选项总开关（不会自动开启 USB 调试）。
        set_dev 1
        dev_actual=$(dev_get)
        case "$dev_actual" in 0|1) ;;*) dev_actual=unknown;;esac
        global_log MANUAL "dev_target=1 readback=$dev_actual"
        echo "DEV=$dev_actual"
        ;;

    dev-off)
        # 手动关闭开发者选项总开关。
        set_dev 0
        dev_actual=$(dev_get)
        case "$dev_actual" in 0|1) ;;*) dev_actual=unknown;;esac
        global_log MANUAL "dev_target=0 readback=$dev_actual"
        echo "DEV=$dev_actual"
        ;;

    export-logs)
        # 生成诊断日志文件，并把文件路径以 LOG=... 形式输出给 WebUI。
        export_logs || exit 1
        ;;

    apply)
        # 立即重新判断一次并应用规则，通常用于调试或手动触发。
        usb=$(usb_state 2>/dev/null)
        [ "$usb" = "1" ] || usb=0
        guard=0
        if app_guard_active; then
            guard=1
        fi
        apply_state "$usb" "$guard"
        if watcher_needed;then notify_suite;fi
        echo "APPLIED USB=$usb GUARD=$guard"
        ;;

    restart-watcher)
        # 正常重启直接由 start_watcher 停止已核验 PID，丢失 PID 才扫描残留。
        watcher_alive 0 || cleanup_stray_watchers
        load_config
        if watcher_needed; then
            start_watcher
            echo "WATCHER=started"
        else
            stop_watcher
            echo "WATCHER=stopped"
        fi
        ;;

    *)
        echo 'v1.4: policy-status | policy-set DELAY DATA_ONLY START END | session MINUTES|plug|pause|pause10|pause30|resume|stop | wireless | wifi-info | wifi-timer 10|30|60|cancel | corrections | upgrade-read last|prev | health | events | events-clear | events-export' >&2
        echo "usage: ctl.sh {status [--json|--full]|toggle KEY|set-usb-mode MODE|set-timeout MIN|set-guard-mode MODE|set-guard-usb-mode MODE|set-unplug-delay SEC|restore-usb-mode|logs [N]|save-backup|import-config|reset-config|set-apps|set-modules|save-base64|finish-download|adb-on|adb-off|adb-toggle|adb-force-off|force-release|global-log|global-clear|dev-on|dev-off|export-logs|apply|restart-watcher}" >&2
        exit 2
        ;;
esac

exit 0
