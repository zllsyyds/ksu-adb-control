# SPDX-FileCopyrightText: 2026 zllsyyds
# 运行模式与动作链
# 模式决定哪些命令允许执行。动作链把一个事件对应到多个操作，冷却时间用于防止同一事件重复触发。
# SPDX-License-Identifier: MIT
# mode_read：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
mode_read(){
    run_mode=normal
    if [ -e "$DATA_DIR/mode.v1" ];then
        IFS= read -r run_mode < "$DATA_DIR/mode.v1" || run_mode=readonly
        case "$run_mode" in normal|readonly|observe|manual|safe|compat|diagnostic|eco|maintenance|demo);;*)run_mode=readonly;;esac
    fi
}
mode_passive(){
    mode_read
    case "$run_mode" in readonly|observe|manual|maintenance|demo)return 0;;*)return 1;;esac
}
mode_guard(){
    mode_read
    case "$run_mode" in
    readonly|observe|demo)
        case "$1" in
        status|audit31|retention29-get|sources28|logs28-get|incident28|review27|auto27-get|options27|mode-get|panel-status|mode-set|auth-ids|auth-count|env-get|suite-get|groups-get|windows-get|scenes-get|alerts-get|nested-get|limits-get|order-get|calendar-get|shortcut-get|policy-status|lock-status|global-log|faults|events|time-report|count-report|links|reports|inbox|runtime|port-read|health|users-list|local-check|wifi-info|wifi-state|corrections|animation-scale|stats-json|check-files|suite-get-stats|current-wifi|learn-get|subscription-get|features14-get|records14|archive14-list|archive14-read|events-read|events-since|events-follow|trust-get|leases|signals-read|user-current|timeline|replay|timings-get|userguard-get|follow-events|sensors|monitor-get|packages-user|chains-get|chains-test|observations|simulate|nested-test|groups-test|scenes-test|perf-status|restore-list|history-view|rules13|runtime13|integrity13) return 0;;
        *)echo '当前模式禁止控制与配置写入' >&2;return 1;;
        esac;;
    maintenance)
        case "$1" in adb-on|adb-toggle|dev-on|wifi-on|restart-watcher|apply|session|wifi-timer|pair-qr|shortcut-run) return 1;;esac;;
    manual)
        case "$1" in apply|session|wifi-timer|restart-watcher)return 1;;esac;;
    esac
    case "$run_mode:$1" in safe:pair-qr|safe:adb-on|safe:adb-toggle|safe:session|safe:wifi-on)return 1;;esac
    return 0
}
mode_set(){
    case "$1" in normal|readonly|observe|manual|safe|compat|diagnostic|eco|maintenance|demo);;*)return 2;;esac
    if [ -s "$STATE_DIR/connection.v1" ];then
        read -r owner9 kind9 rest9 < "$STATE_DIR/connection.v1"
        case "$kind9" in plug|timer)echo '请先结束临时会话' >&2;return 1;;esac
    fi
    if [ -s "$STATE_DIR/wifi.until" ];then echo '请先取消无线定时器' >&2;return 1;fi
    (umask 077;printf '%s\n' "$1" > "$DATA_DIR/mode.$$" && mv -f "$DATA_DIR/mode.$$" "$DATA_DIR/mode.v1") || return 1
    stop_watcher
    rm -f "$STATE_DIR/decision.v1" "$STATE_DIR/trace" "$STATE_DIR/manual.v1"
    mode_read
    if watcher_needed;then start_watcher || return 1;fi
    echo "$run_mode"
}
# chain_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
chain_valid(){
    [ "$#" = 5 ] || return 1
    case "$1" in plug|unplug|blocked|corrected|failed|expired|developer|radio);;
        scene*) key10=${1#scene};case "$key10" in ''|*[!a-f0-9]*)return 1;;esac;[ "${#key10}" -le 144 ] || return 1;;*)return 1;;esac
    case "$2" in 0|1);;*)return 1;;esac
    case "$3" in 0|10|30|60|300|900);;*)return 1;;esac
    case "$4" in always|plug|boot|day);;*)return 1;;esac
    case "$5" in ''|*[!a-z_]*|_*|*_|*__*)return 1;;esac
    tail9=$5 seen9=_
    while [ -n "$tail9" ];do
        act9=${tail9%%_*}
        case "$act9" in log|alert|snapshot|stop|wifi|lock);;*)return 1;;esac
        case "$seen9" in *"_${act9}_"*)return 1;;esac
        seen9="$seen9${act9}_"
        if [ "$act9" = "$tail9" ];then break;fi
        tail9=${tail9#*_}
    done
}
# chain_store：动作链按规则顺序处理。先看触发事件，再看启用条件和是否需要停止后续动作。
chain_store(){ (
    umask 077
    [ "$#" -le 60 ] || exit 2
    tmp="$DATA_DIR/chain.$$";trap 'rm -f "$tmp"' EXIT
    : > "$tmp" || exit 1
    while [ "$#" -gt 0 ];do
        [ "$#" -ge 5 ] && chain_valid "$1" "$2" "$3" "$4" "$5" || exit 2
        echo "$1 $2 $3 $4 $5" >> "$tmp" || exit 1;shift 5
    done
    mv -f "$tmp" "$DATA_DIR/chains.v1" && notify_suite && echo OK
); }
# chain_trigger：动作链按规则顺序处理。先看触发事件，再看启用条件和是否需要停止后续动作。
chain_trigger(){ (
    [ -s "$DATA_DIR/chains.v1" ] || exit 0
    ev9=$1; test9=${2:-live}
    umask 077
    n9=0
    while IFS= read -r line9 || [ -n "$line9" ];do
        case "$line9" in ''|\#*)continue;;esac
        set -f
        set -- $line9
        [ "$#" = 14 ] && continue
        n9=$((n9+1));[ "$n9" -le 12 ] || exit 1
        [ "$#" = 5 ] || continue
        trig9=$1 en9=$2 gap9=$3 once9=$4 actions9=$5
        [ "$trig9" = "$ev9" ] && [ "$en9" = 1 ] || continue
        chain_valid "$trig9" "$en9" "$gap9" "$once9" "$actions9" || continue
        if [ "$test9" = test ];then echo "$n9 $actions9";case "_${actions9}_" in *_stop_*)exit 0;;esac;continue;fi
        key9="$trig9.$gap9.$once9.$actions9"
        file9="$STATE_DIR/chain.$n9"
        prev9= stamp9=0 cycle9= lastboot9=
        if [ -s "$file9" ];then read -r prev9 stamp9 cycle9 lastboot9 < "$file9";fi
        case "$once9" in plug)id9="$$.${serial9:-0}";;boot)id9=$daemon_boot;;day)id9=$(date +%Y%m%d);;*)id9=all;;esac
        if [ "$prev9" = "$key9" ];then
            if [ "$once9" != always ] && [ "$cycle9" = "$id9" ];then continue;fi
            case "$stamp9" in ''|*[!0-9]*)stamp9=0;;esac
            if [ "$lastboot9" = "$daemon_boot" ] && [ $((now-stamp9)) -lt "$gap9" ];then continue;fi
        fi
        echo "$key9 $now $id9 $daemon_boot" > "$file9.tmp" && mv -f "$file9.tmp" "$file9" || continue
        while [ -n "$actions9" ];do
            a9=${actions9%%_*}
            mode_passive && exit 0
            [ ! -e "$MODDIR/disable" ] && [ ! -e "$MODDIR/remove" ] || exit 0
            mode_read;case "$run_mode" in observe|manual|readonly|maintenance|demo)exit 0;;esac
            case "$a9" in
            log)global_log CHAIN "rule=$n9 event=$ev9";;
            alert)alert_send usb "联动规则 $n9 · $ev9";;
            snapshot) (printf 'EVENT=%s\n' "$ev9";cat "$STATE_DIR/trace") > "$STATE_DIR/action.tmp" && mv -f "$STATE_DIR/action.tmp" "$STATE_DIR/action.snapshot";;
            stop)global_log CHAIN "stop=$n9";exit 0;;
            wifi|lock)
                [ "$(usb_state)" = "$usb" ] || break
                if [ "$a9" = wifi ];then
                    if [ "$(settings_cmd get global adb_wifi_enabled)" = 1 ];then
                        settings_cmd put global adb_wifi_enabled 0 >/dev/null 2>&1
                        if [ "$(settings_cmd get global adb_wifi_enabled)" = 0 ];then rm -f "$STATE_DIR/wifi.until";else global_log CHAIN wifi_failed;break;fi
                    fi
                else
                    if [ ! -e "$DATA_DIR/usb.lock" ];then
                        suite_write "$DATA_DIR/usb.lock" 1 || break
                        rm -f "$STATE_DIR/manual.v1" "$STATE_DIR/connection.v1"
                        set_adb 0
                    fi
                fi
                global_log CHAIN "rule=$n9 action=$a9";;
            esac
            [ "$a9" != "$actions9" ] || break
            actions9=${actions9#*_}
        done
    done < "$DATA_DIR/chains.v1"
    if command -v chain13_trigger >/dev/null 2>&1;then chain13_trigger "$ev9" "$test9";fi
); }
perf_status(){
    pid9=$(watcher_pid)
    if watcher_matches "$pid9";then
        echo "FD_COUNT=$(ls -1 /proc/"$pid9"/fd 2>/dev/null | wc -l)"
        echo "OBSERVERS=$(awk '{print NF}' /proc/"$pid9"/task/"$pid9"/children 2>/dev/null)"
    fi
    if [ -f "$GLOBAL_LOG" ];then echo "LOG_BYTES=$(wc -c < "$GLOBAL_LOG")";else echo LOG_BYTES=0;fi
    echo "MODEL=$(getprop ro.product.model)"
    echo "ROM=$(getprop ro.build.display.id)"
    echo "ANDROID=$(getprop ro.build.version.release)"
    echo "UID=$(id -u)"
    if [ -s "$STATE_DIR/action.snapshot" ];then cat "$STATE_DIR/action.snapshot";fi
    return 0
}

# Only data files are journaled. No locks, authorizations, scripts or timers.
HISTORY9='config.prop applist.txt automation.v1 context.v1 calendar.v1 calendar13.v1 shortcut.v1 suite.v1 windows.v1 order.v1 groups.v1 scenes.v1 alerts.v1 nested.v1 limits.v1 chains.v1 monitor.v1 users.v1 timings.v1 sched13.v1 presets13.v1 scene13.v1 catchup.v1 features14 subscription.v1 learn.v1'
# save9：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
save9(){ (
    umask 077
    root9="$DATA_DIR/history9"
    mkdir -p "$root9" || exit 1
    temp9="$root9/.write.$$"
    mkdir "$temp9" || exit 1
    trap 'rm -rf "$temp9"' EXIT
    for item9 in $HISTORY9;do
        if [ -f "$DATA_DIR/$item9" ];then
            cp "$DATA_DIR/$item9" "$temp9/$item9" || exit 1
        else : > "$temp9/absent.$item9" || exit 1;fi
    done
    echo "$(date +%s) $2" > "$temp9/info" || exit 1
    (cd "$temp9" && sha256sum ./* > .digest) || exit 1
    if [ "$1" = undo ];then
        rm -rf "$root9"/redo[1-5]
        rm -rf "$root9/undo5"
        for i9 in 4 3 2 1;do
            if [ -d "$root9/undo$i9" ];then mv "$root9/undo$i9" "$root9/undo$((i9+1))" || exit 1;fi
        done
        slot9=undo1
    else
        slot9=$1
        [ ! -e "$root9/$slot9" ] || exit 1
    fi
    mv "$temp9" "$root9/$slot9" || exit 1
); }
# restore9：从保存的状态尝试恢复。注意区分恢复文件与让系统重新读取文件。
restore9(){ (
    umask 077
    from9="$DATA_DIR/history9/$1"
    [ -d "$from9" ] && [ -f "$from9/.digest" ] || exit 1
    (cd "$from9" && sha256sum -c .digest >/dev/null 2>&1) || exit 1
    for item9 in $HISTORY9;do
        case "$item9" in
            timings.v1|calendar13.v1|sched13.v1|presets13.v1|scene13.v1|catchup.v1|features14|subscription.v1|learn.v1)
                if [ ! -f "$from9/$item9" ] && [ ! -f "$from9/absent.$item9" ];then continue;fi;;
        esac
        [ -f "$from9/$item9" ] || [ -f "$from9/absent.$item9" ] || exit 1
    done
    for item9 in $HISTORY9;do
        case "$item9" in
            timings.v1|calendar13.v1|sched13.v1|presets13.v1|scene13.v1|catchup.v1|features14|subscription.v1|learn.v1)
                if [ ! -f "$from9/$item9" ] && [ ! -f "$from9/absent.$item9" ];then continue;fi;;
        esac
        if [ -f "$from9/$item9" ];then
            cp "$from9/$item9" "$DATA_DIR/.recover.$$" && mv -f "$DATA_DIR/.recover.$$" "$DATA_DIR/$item9" || exit 1
        else rm -f "$DATA_DIR/$item9" || exit 1;fi
    done
); }
# recover9：从保存的状态尝试恢复。注意区分恢复文件与让系统重新读取文件。
recover9(){
    [ -d "$DATA_DIR/history9/pending" ] || [ -f "$DATA_DIR/history9/owner" ] || return 0
    if read -r owner9 < "$DATA_DIR/history9/owner" 2>/dev/null;then
        case "$owner9" in ''|*[!0-9]*) ;;*) if kill -0 "$owner9" 2>/dev/null;then return 1;fi;;esac
    fi
    if [ ! -d "$DATA_DIR/history9/pending" ];then rm -f "$DATA_DIR/history9/owner";return 0;fi
    if ! restore9 pending; then
        # A damaged pending snapshot must not block every later ctl command.
        # Keep it aside for manual inspection and continue with the current files.
        quarantine13="$DATA_DIR/history9/pending.corrupt.$(date +%s).$$"
        if mv "$DATA_DIR/history9/pending" "$quarantine13" 2>/dev/null; then
            global_log RECOVER "pending_quarantined path=${quarantine13##*/}"
        else
            rm -rf "$DATA_DIR/history9/pending"
            global_log RECOVER "pending_removed_unreadable"
        fi
        rm -f "$DATA_DIR/history9/owner"
        return 0
    fi
    rm -rf "$DATA_DIR/history9/pending"
    rm -f "$DATA_DIR/history9/owner"
    global_log RECOVER interrupted_transaction
}
begin9(){
    mkdir -p "$DATA_DIR/history9" || return 1
    recover9 || return 1
    (umask 077;set -C;echo $$ > "$DATA_DIR/history9/owner") 2>/dev/null || return 1
    save9 pending "$1" && flush11 || { rm -f "$DATA_DIR/history9/owner";return 1; }
}
finish9(){
    if [ "$1" = fail ];then restore9 pending || { rm -f "$DATA_DIR/history9/owner";return 1; };fi
    flush11 || return 1
    committed11="$DATA_DIR/history9/committed"
    rm -rf "$committed11" || return 1
    mv "$DATA_DIR/history9/pending" "$committed11" || return 1
    rm -f "$DATA_DIR/history9/owner"
    rm -rf "$committed11"
    notify_suite
}
history9(){
    case "$1" in
    restore-list)
        for v9 in undo1 undo2 undo3 undo4 undo5;do
            if [ -f "$DATA_DIR/history9/$v9/info" ];then printf '%s ' "$v9";cat "$DATA_DIR/history9/$v9/info";fi
        done;;
    restore-save) save9 undo manual && echo OK;;
    restore-apply)
        case "$2" in undo[1-5]);;*)return 2;;esac
        begin9 restore || return 1
        if restore9 "$2";then
            if ! save_previous9;then finish9 fail;return 1;fi
            finish9 ok && sync_watcher && echo OK
        else finish9 fail;return 1;fi;;
    esac
}
# save_previous9：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
save_previous9(){ (
    d9="$DATA_DIR/history9"
    rm -rf "$d9/undo5" "$d9"/redo[1-5]
    for i9 in 4 3 2 1;do
        if [ -d "$d9/undo$i9" ];then mv "$d9/undo$i9" "$d9/undo$((i9+1))" || exit 1;fi
    done
    cp -R "$d9/pending" "$d9/undo1"
); }

# Read only when a rule requests the sensor. Never infer a negative from denial.
net10(){
    if [ -z "${netcache10:-}" ];then
        netcache10=$(dumpsys connectivity 2>/dev/null | awk '
        /NetworkAgentInfo|Transports:/{if($0~/CONNECTED|Transports:/){ok=1;if($0~/(^|[^_A-Z])VPN([^_A-Z]|$)/)v=1;if($0~/(^|[^_A-Z])(CELLULAR|MOBILE)([^_A-Z]|$)/)m=1;if($0~/(^|[^_A-Z])WIFI([^_A-Z]|$)/)w=1}}
        END{if(ok)printf "%d%d%d",v,m,w;else printf "xxx"}')
    fi
    case "$1:$netcache10" in vpn:1??|cell:?1?|wlan:??1)bit=1;;vpn:0??|cell:?0?|wlan:??0)bit=0;;*)bit=x;;esac
}
sense10(){
    bit=x
    case "$1" in
    vpn|cell|wlan)net10 "$1";;
    hotspot)
        val10=$(dumpsys wifi 2>/dev/null | grep -iE 'Wi-Fi AP state:|mWifiApState[=: ]' | head -n1)
        case "$val10" in *enabled*|*13)bit=1;;*disabled*|*11)bit=0;;esac;;
    app)
        if [ -s "$APP_LIST_FILE" ];then
            val10=$(foreground_pkg)
            if [ -n "$val10" ];then if grep -Fxq "$val10" "$APP_LIST_FILE";then bit=1;else bit=0;fi;fi
        fi;;
    dev)bit=$(dev_get);;
    flight)bit=$(settings_cmd get global airplane_mode_on);;
    saver)bit=$(settings_cmd get global low_power);;
    dnd)bit=$(settings_cmd get global zen_mode);case "$bit" in 2|3)bit=1;;esac;;
    locked)if screen_locked;then bit=1;else bit=0;fi;;
    usb)bit=$(usb_state);;
    adb)bit=$(adb_get);;
    wifi)bit=$(settings_cmd get global adb_wifi_enabled);;
    full)
        if [ -r "$USB_SYSFS_ROOT/battery/capacity" ];then
            read -r val10 < "$USB_SYSFS_ROOT/battery/capacity"
            if [ "$val10" = 100 ];then bit=1;else bit=0;fi
        fi;;
    health)
        if [ -r "$USB_SYSFS_ROOT/battery/health" ];then
            read -r val10 < "$USB_SYSFS_ROOT/battery/health"
            case "$val10" in Good|good|GOOD)bit=1;;*)bit=0;;esac
        fi;;
    boot)
        val10=$(getprop sys.boot_completed 2>/dev/null)
        case "$val10" in 1)bit=1;;0)bit=0;;esac;;
    unlocked)
        val10=$(getprop sys.user.0.ce_available 2>/dev/null)
        case "$val10" in 1|true)bit=1;;0|false)bit=0;;*)
            val10=$(cmd user is-user-unlocked 0 2>/dev/null)
            case "$val10" in true)bit=1;;false)bit=0;;esac;;
        esac;;
    headset)
        val10=$(dumpsys audio 2>/dev/null | grep -Ei 'connected.*(headset|headphone|a2dp)|(headset|headphone|a2dp).*connected' | head -n1)
        if [ -n "$val10" ];then bit=1;else bit=0;fi;;
    game)
        val10=$(dumpsys game 2>/dev/null | grep -Ei 'game mode: (performance|battery)|mGameMode=[23]' | head -n1)
        if [ -n "$val10" ];then bit=1;else bit=0;fi;;
    cast)
        val10=$(dumpsys media_projection 2>/dev/null | grep -E 'packageName=|mProjectionGrant=[^n ]' | head -n1)
        if [ -n "$val10" ];then bit=1;else bit=0;fi;;
    bt)
        val10=$(dumpsys bluetooth_manager 2>/dev/null | grep -Ei 'STATE_CONNECTED|^[[:space:]]*CONNECTED' | grep -viE 'DISCONNECTED|BONDED|PREV|OLDSTATE|HISTORY|TRANSITION' | head -n1)
        if [ -n "$val10" ];then bit=1;else bit=0;fi;;
    esac
    case "$bit" in 1|0);;*)bit=x;;esac
}
monitor10(){
    [ -r "$DATA_DIR/monitor.v1" ] || return 0
    read -r protect10 rss10 < "$DATA_DIR/monitor.v1" || return 0
    if [ "$protect10" = 1 ] && [ "$usb" = 0 ] && [ "$now" -ge "${dev_at10:-0}" ];then
        case "$wake_reason" in DEV|CONFIG|ADB|USB)dev_check10=0;;esac
        if [ "$now" -ge "${dev_check10:-0}" ];then
            dev_check10=$((now+60))
            if [ "$(dev_get)" = 1 ] && [ "$(adb_get)" = 0 ] && wireless_clear && [ "$(usb_state)" = 0 ];then
                mode_read
                case "$run_mode" in observe|manual|maintenance|readonly|demo)return;;esac
                set_dev 0
                dev_at10=$((now+10))
                global_log DEVICE "guard_dev=$(dev_get)"
            fi
        fi
    fi
    case "$rss10" in 1024|2048|4096|8192|16384);;*)return 0;;esac
    if [ "$now" -ge "${mem_at10:-0}" ];then
        mem_at10=$((now+300))
        while read -r key10 value10 rest10;do
            if [ "$key10" = VmRSS: ];then
                if [ "$value10" -gt "${base10:-$value10}" ] && [ $((value10-base10)) -ge "$rss10" ];then
                    global_log MEMORY "rss=$value10 base=$base10"
                    alert_send fault "监听内存增长 $((value10-base10)) KB"
                    base10=$value10
                fi
                base10=${base10:-$value10};break
            fi
        done < /proc/$$/status
    fi
}
cmd10(){
    case "$1" in
    monitor-get)if [ -s "$DATA_DIR/monitor.v1" ];then cat "$DATA_DIR/monitor.v1";else echo '0 0';fi;;
    monitor-set)
        case "$2" in 0|1);;*)return 2;;esac
        case "$3" in 0|1024|2048|4096|8192|16384);;*)return 2;;esac
        suite_write "$DATA_DIR/monitor.v1" "$2" "$3" && echo OK;;
    sensors)
        for sensor10 in vpn cell wlan hotspot flight saver dnd dev;do sense10 "$sensor10";echo "$sensor10=$bit";done
        echo "USER=$(am get-current-user 2>/dev/null)"
        echo "BUILD=$(getprop ro.build.version.sdk)"
        echo "BRAND=$(getprop ro.product.brand)"
        if [ -f "$DATA_DIR/active.days" ];then echo "DAYS=$(wc -l < "$DATA_DIR/active.days")";else echo DAYS=0;fi;;
    packages-user)
        case "$2" in ''|*[!0-9]*)return 2;;esac
        [ "${#2}" -le 6 ] || return 2
        pm list packages --user "$2" 2>/dev/null | sed -n 's/^package:\([a-zA-Z0-9_.]*\)$/\1/p';;
    esac
}
# One foreground policy per Android user. Match both user and package.
# usercheck10：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
usercheck10(){
    case "$1" in ''|*[!0-9]*|0?*)return 2;;esac
    [ "${#1}" -le 6 ] && [ "${#3}" -le 2048 ] || return 2
    case "$2" in off|usb|both|wifi);;*)return 2;;esac
    case "$3" in -)return 0;;allow-*|deny-*) ;;*)return 2;;esac
    case "$3" in *[!a-zA-Z0-9_.-]*|*-|*--*)return 2;;esac
}
# userstore10：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
userstore10(){ (
    set -f;umask 077
    f10="$DATA_DIR/users.v1"
    tmp10="$f10.$$"
    trap 'rm -f "$tmp10"' EXIT
    : > "$tmp10" || exit 1
    n10=0 seen10=' '
    while [ "$#" -gt 0 ];do
        [ "$#" -ge 3 ] && usercheck10 "$1" "$2" "$3" || exit 2
        n10=$((n10+1));[ "$n10" -le 16 ] || exit 2
        case "$seen10" in *" $1 "*)exit 2;;esac
        seen10="$seen10$1 "
        if [ "$2" != off ];then echo "$1 $2 $3" >> "$tmp10" || exit 1;fi
        shift 3
    done
    mv -f "$tmp10" "$f10" && notify_suite && echo OK
); }
usereval10(){
    user_hit10=0
    [ -s "$DATA_DIR/users.v1" ] || return 0
    if [ "${resting:-0}" = 1 ] && ! grep -qE ' (wifi|both) ' "$DATA_DIR/users.v1";then return 0;fi
    scene_probe=1
    if [ -z "$sc_user" ];then
        line10=$(dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity=|mResumedActivity[:=]|ResumedActivity[:=]' | grep -E ' u[0-9]+ [A-Za-z0-9_.]+/' | head -n1)
        sc_user=- sc_pkg=-
        if [ -n "$line10" ];then
            pair10=${line10#* u};sc_user=${pair10%% *};pair10=${pair10#* };sc_pkg=${pair10%%/*}
        fi
    fi
    while read -r u10 route10 pk10;do
        usercheck10 "$u10" "$route10" "$pk10" || { stop_usb=1;user_hit10=invalid;return; }
        if [ "$sc_user" != - ] && [ -n "$sc_pkg" ];then
            [ "$sc_user" = "$u10" ] || continue
            case "$pk10" in
                allow-*)case "-${pk10#allow-}-" in *"-$sc_pkg-"*)continue;;esac;;
                deny-*)case "-${pk10#deny-}-" in *"-$sc_pkg-"*);;*)continue;;esac;;
            esac
        fi
        user_hit10=1
        case "$route10" in usb)stop_usb=1;;both)stop_usb=1;stop_wifi=1;;wifi)stop_wifi=1;;esac
    done < "$DATA_DIR/users.v1"
}

# Each live scene owns an independent monotonic timer. No extra scheduler.
# timing_valid11：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
timing_valid11(){
    case "$1" in ''|*[!a-f0-9]*)return 1;;esac
    [ "${#1}" -le 144 ] && [ $((${#1} % 2)) = 0 ] || return 1
    for v11 in "$2" "$3";do case "$v11" in 0|1|2|3|5|10|15|30|60|120|300|600|900|1800|3600);;*)return 1;;esac;done
    case "$4" in 0|5|15|30|60|120|360)return 0;;*)return 1;;esac
}
# timing_store11：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
timing_store11(){ (
    umask 077
    tmp11="$DATA_DIR/timings.$$";trap 'rm -f "$tmp11"' EXIT
    [ "$#" -le 96 ] || exit 2
    : > "$tmp11" || exit 1
    ids11=' '
    while [ "$#" -gt 0 ];do
        [ "$#" -ge 4 ] && timing_valid11 "$1" "$2" "$3" "$4" || exit 2
        case "$ids11" in *" $1 "*)exit 2;;esac
        ids11="$ids11$1 "
        echo "$1 $2 $3 $4" >> "$tmp11" || exit 1;shift 4
    done
    mv -f "$tmp11" "$DATA_DIR/timings.v1" && notify_suite && echo OK
); }
# Only restriction windows may resume from a recent checkpoint.
timing_start11(){
    clock11=0 timers_next11= gap11=0 bits11=
    [ "${live11:-0}" = 1 ] && [ -s "$DATA_DIR/timings.v1" ] || { timers11=;last_min11=;return 0; }
    clock11=1
    hasGrace12=0 entries12=
    while read -r item12 start12 end12 grace12;do
        timing_valid11 "$item12" "$start12" "$end12" "$grace12" || { stop_usb=1;continue; }
        entries12="$entries12 $item12:$start12"
        if [ "$grace12" != 0 ];then hasGrace12=1;fi
    done < "$DATA_DIR/timings.v1"
    if [ "$hasGrace12" = 1 ] && [ "${fixture11:-0}" != 1 ] && [ "${wake_reason:-}" = start ] && [ -z "${last_min11:-}" ] && [ -s "$DATA_DIR/clock12" ] && [ ! "$SCENES" -nt "$DATA_DIR/clock12" ] && [ ! "$DATA_DIR/timings.v1" -nt "$DATA_DIR/clock12" ];then
        read -r old12 < "$DATA_DIR/clock12"
        case "$old12" in [1-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9])
            wall12=$(date +%s)
            diff12=$((wall12-old12))
            if [ "$diff12" -gt 60 ] && [ "$diff12" -le 21600 ];then gap11=$((diff12/60));fi;;
        esac
    fi
    if [ "${fixture11:-0}" != 1 ] && { [ -z "${stamp12:-}" ] || [ $((now-stamp12)) -ge 300 ] || [ "${wake_reason:-}" = CONFIG ]; };then
        stamp12=$now
        if [ "$hasGrace12" = 1 ];then
            (umask 077;date +%s > "$DATA_DIR/clock12.tmp" && mv "$DATA_DIR/clock12.tmp" "$DATA_DIR/clock12")
        elif [ -f "$DATA_DIR/clock12" ];then rm -f "$DATA_DIR/clock12";fi
    fi
    if [ "${wake_reason:-}" = CONFIG ];then timers11=;last_min11=;gap11=0;fi
    if [ -n "${last_min11:-}" ];then
        gap11=$((($1-last_day11+7)%7*1440+$2-last_min11))
        delta11=$((now-last_tick11))
        if [ "$gap11" -gt 361 ] || [ "$delta11" -lt 0 ] || [ $((gap11*60-delta11)) -gt 90 ] || [ $((delta11-gap11*60)) -gt 90 ];then
            gap11=0
            [ "${fixture11:-0}" = 1 ] || global_log CLOCK recalibrated
        fi
    fi
    last_min11=$2 last_day11=$1 last_tick11=$now
}
# Evaluate both entering and leaving, including rows no longer matching.
timing_finish11(){
    [ "$clock11" = 1 ] || return 0
    while read -r id11 on11 off11 grace11;do
        timing_valid11 "$id11" "$on11" "$off11" "$grace11" || { stop_usb=1;continue; }
        rec11=
        for r11 in $bits11;do case "$r11" in "$id11":*)rec11=${r11#*:};break;;esac;done
        [ -n "$rec11" ] || continue
        chan11=${rec11%%:*};rec11=${rec11#*:};idx11=${rec11%%:*};miss11=${rec11#*:}
        state11=idle since11=$now
        for r11 in ${timers11:-};do case "$r11" in "$id11":*)z11=${r11#*:};state11=${z11%%:*};since11=${z11#*:};break;;esac;done
        case " $raw11 " in
        *" $id11 "*)
            case "$state11" in active|leaving)state11=active;;entering);;*)state11=entering;since11=$now;;esac
            if [ $((now-since11)) -ge "$on11" ];then state11=active;fi;;
        *)
            case "$state11" in active)state11=leaving;since11=$now;;leaving);;*)state11=idle;;esac
            if [ "$state11" = leaving ] && [ $((now-since11)) -ge "$off11" ];then state11=idle;fi
            if [ "$state11" = idle ] && [ "$miss11" -gt 0 ] && [ "$miss11" -le "$grace11" ];then
                state11=catchup;since11=$now;[ "${fixture11:-0}" = 1 ] || global_log CLOCK "missed_scene=$idx11"
            fi;;
        esac
        case "$state11" in
            entering)deadline11=$((since11+on11-now));;
            leaving)deadline11=$((since11+off11-now));;
            *)deadline11=0;;
        esac
        if [ "$deadline11" -gt 0 ] && { [ "$window_left" -le 0 ] || [ "$window_left" -gt "$deadline11" ]; };then window_left=$deadline11;fi
        timers_next11="$timers_next11 $id11:$state11:$since11"
        case "$state11" in
            active|leaving|catchup)
                scene_hits="${scene_hits}$idx11,"
                if [ "$chan11" != wifi ];then stop_usb=1;scene_usb=1;fi
                if [ "$chan11" != usb ];then stop_wifi=1;fi
                if [ "$state11" != catchup ];then active10="$active10 $id11";fi;;
        esac
    done < "$DATA_DIR/timings.v1"
    if [ "$hasGrace12" = 1 ] && [ "${fixture11:-0}" != 1 ] && [ "${stamp12:-}" != "$now" ];then
        case "$timers_next11" in *:catchup:*)stamp12=;;esac
        if [ "${raw11:-}" != "${lastRaw12:-}" ] || [ -z "$stamp12" ];then
            stamp12=$now
            (umask 077;date +%s > "$DATA_DIR/clock12.tmp" && mv "$DATA_DIR/clock12.tmp" "$DATA_DIR/clock12")
        fi
    fi
    lastRaw12=${raw11:-}
    timers11=$timers_next11
}

# Journal durability and history stacks, called inside the configuration writer lock.
flush11(){
    if command -v sync >/dev/null 2>&1;then sync -f "$DATA_DIR" 2>/dev/null || sync "$DATA_DIR" 2>/dev/null || sync 2>/dev/null || return 1;fi
    return 0
}
step11(){ (
    case "$1" in undo)src11=undo dst11=redo;;redo)src11=redo dst11=undo;;*)exit 2;;esac
    dir11="$DATA_DIR/history9"
    [ -d "$dir11/${src11}1" ] || exit 2
    begin9 "$1" || exit 1
    if ! restore9 "${src11}1";then finish9 fail;exit 1;fi
    if ! cp -R "$dir11/pending" "$dir11/step.$$";then finish9 fail;exit 1;fi
    rm -rf "$dir11/${dst11}5"
    for n11 in 4 3 2 1;do
        if [ -d "$dir11/$dst11$n11" ];then mv "$dir11/$dst11$n11" "$dir11/$dst11$((n11+1))" || { finish9 fail;exit 1; };fi
    done
    mv "$dir11/step.$$" "$dir11/${dst11}1" || { finish9 fail;exit 1; }
    finish9 ok || exit 1
    rm -rf "$dir11/${src11}1"
    for n11 in 2 3 4 5;do
        if [ -d "$dir11/$src11$n11" ];then mv "$dir11/$src11$n11" "$dir11/$src11$((n11-1))" || exit 1;fi
    done
    sync_watcher && echo OK
); }
event11(){
    [ -s "$DATA_DIR/subscription.v1" ] || return 0
    case "$1" in USB|DEV|ADB|CONFIG|CONTEXT|RADIO|LIMITED|DECISION);;*)return 0;;esac
    seq12=$((${seq12:-0}+1))
    (
        umask 077
        file11="${HIST29:-$STATE_DIR}/events11.jsonl"
        if [ -f "$file11" ] && [ "$(wc -c < "$file11")" -ge "${R13_JOURNAL_BYTES:-196608}" ];then
            for old14 in 2 1;do
                if [ -f "$file11.$old14" ];then mv -f "$file11.$old14" "$file11.$((old14+1))" || exit 1;fi
            done
            mv -f "$file11" "$file11.1" || exit 1
        fi
        case "${target:-keep}" in 0|1)val11=$target;;*)val11=keep;;esac
        stamp13=$(date +%s) || exit 1
        printf '{"v":1,"id":"%s-%s-%s-%s","time":%s,"event":"%s","usb":%s,"target":"%s"}\n' "$stamp13" "$$" "${seq12:-0}" "${now:-0}" "$stamp13" "$1" "$usb" "$val11" >> "$file11"
    )
}
learn11(){
    [ -s "$DATA_DIR/learn.v1" ] || return 0
    case "$1" in fail)
        n11=0
        if [ -s "$STATE_DIR/learned.v1" ];then read -r n11 last11 < "$STATE_DIR/learned.v1";fi
        case "$n11" in 0|1);;2|3)n11=1;;*)n11=0;;esac
        echo "$((n11+1)) $(ticks)" > "$STATE_DIR/learned.v1";;
    start)
        if [ -s "$STATE_DIR/learned.v1" ];then
            read -r n11 last11 < "$STATE_DIR/learned.v1"
            case "$last11" in ''|*[!0-9]*|0?*)return 0;;esac
            age11=$(($(ticks)-last11))
            if [ "$age11" -ge 0 ] && [ "$age11" -lt 1800 ] && [ "$n11" -ge 2 ];then compat=1;else
                if [ "$age11" -ge 1800 ] || [ "$age11" -lt 0 ];then rm -f "$STATE_DIR/learned.v1";fi
            fi
        fi;;
    esac
}
# replay11：按事件记录的位置读取或更新历史，记录过去发生的事情并不会让手机再次执行它。
replay11(){
    [ "$#" = 11 ] || exit 2
    case "$1:$2" in [1-7]:[0-9]*) ;;*)exit 2;;esac
    window_valid "$1" "$2" 0 usb || exit 2
    case "$3" in 20[0-9][0-9][01][0-9][0-3][0-9]);;*)exit 2;;esac
    case "$4" in ''|*[!0-9]*|0?*)exit 2;;esac
    case "$5" in ''|*[!A-Za-z0-9_.]*)exit 2;;esac
    case "${11}" in ''|*[!01x]*)exit 2;;esac
    case "${#11}" in 10|20|22) ;; *) exit 2;; esac
    [ "${#4}" -le 6 ] && [ "${#5}" -le 255 ] || exit 2
    if [ "$6$7$8$9${10}" != ----- ];then group_valid 1 all no "$6" "$7" "$8" "$9" "${10}" || exit 2;fi
    fixture11=1 live11=${timeline12:-0} window_left=0 active10= scene_usb=0 who11=$4 pkg11=$5 sensors11=${11} gp=$6 gt=$7 gs=$8 link=$9 gv=${10}
    if [ "$gt" != - ];then gt=$((gt*10));fi
    writefail13=$(printf '%s' "$sensors11" | cut -c 21)
    listener13=$(printf '%s' "$sensors11" | cut -c 22)
    case "$writefail13" in 1) ;; *) writefail13=0;; esac
    case "$listener13" in 1) ;; *) listener13=0;; esac
    sim_writefail=$writefail13
    sense10(){
        case "$1" in
            app)n11=1;;vpn)n11=2;;cell)n11=3;;wlan)n11=4;;hotspot)n11=5;;dev)n11=6;;
            flight)n11=7;;saver)n11=8;;dnd)n11=9;;locked)n11=10;;usb)n11=11;;adb)n11=12;;
            wifi)n11=13;;boot)n11=14;;unlocked)n11=15;;headset)n11=16;;game)n11=17;;
            cast)n11=18;;bt)n11=19;;full)n11=20;;*)n11=0;;
        esac
        if [ "$n11" = 0 ];then bit=x;return 0;fi
        bit=$(printf '%s' "$sensors11" | cut -c "$n11")
        case "$bit" in 0|1|x);;*)bit=x;;esac
    }
    window_eval "$1" "$2" "$3"
    sc_user=$4 sc_pkg=$5
    scene_eval "$1" "$2" "$3"
    usereval10
    group_hit=0
    if [ -s "$DATA_DIR/groups.v1" ];then group_eval;fi
    nested_read || :
    if [ "$group_hit$nested_hit" != 00 ];then stop_usb=1;fi
    printf 'USB=%s\nWIFI=%s\nWINDOW=%s/%s\nSCENE=%s\nUSER=%s\nUNKNOWN=%s\nGROUP=%s\nNESTED=%s\n' "$stop_usb" "$stop_wifi" "$match_usb" "$match_wifi" "${scene_hits:-0}" "$user_hit10" "${scene_missing:-0}" "$group_hit" "$nested_hit"
    if [ "${timeline12:-0}" = 1 ];then printf 'TIMERS=%s\n' "$timers11";fi
    if [ "${#sensors11}" -gt 10 ];then
        printf 'WRITE=%s\nLISTENER=%s\n' "$([ "$writefail13" = 1 ] && echo fail || echo ok)" "$([ "$listener13" = 1 ] && echo down || echo up)"
    fi
    if [ "$listener13" != 1 ];then
        for id11 in $active10;do chain_trigger "scene$id11" test;done
    fi
}
day13(){
    case "$1" in 20[0-9][0-9][01][0-9][0-3][0-9]);;*)return 2;;esac
    case "$2" in
        ''|-)return 2;;
        -*)case "${2#-}" in *[!0-9]*)return 2;;esac;;
        *[!0-9]*)return 2;;
    esac
    year13=$(($1/10000));month13=$(($1/100%100));daynum13=$(($1%100))
    month_length13(){
        case "$month13" in
            2)days13=28;if [ $((year13%4)) = 0 ];then days13=29;fi;;
            4|6|9|11)days13=30;;
            1|3|5|7|8|10|12)days13=31;;
            *)return 2;;
        esac
    }
    month_length13 || return 2
    [ "$daynum13" -ge 1 ] && [ "$daynum13" -le "$days13" ] || return 2
    daynum13=$((daynum13+$2))
    # Normalize by whole months so offsets larger than one month (used by
    # rules13 schedules and scene compensation) remain correct.
    while [ "$daynum13" -gt "$days13" ];do
        daynum13=$((daynum13-days13))
        month13=$((month13+1))
        if [ "$month13" -gt 12 ];then month13=1;year13=$((year13+1));fi
        month_length13
    done
    while [ "$daynum13" -lt 1 ];do
        month13=$((month13-1))
        if [ "$month13" -lt 1 ];then month13=12;year13=$((year13-1));fi
        month_length13
        daynum13=$((daynum13+days13))
    done
    date13=$((year13*10000+month13*100+daynum13))
}
# timeline12：处理时间。表示持续时长的数值与日历时间不能直接互相替代。
timeline12(){ (
    set -f
    [ "$#" -ge 13 ] && [ "$#" -le 220 ] && [ $((($#-13)%9)) = 0 ] || exit 2
    for arg14 in "$@";do case "$arg14" in ''|*[!A-Za-z0-9_.-]*)exit 2;;esac;done
    start14="$1 $2 $3 $4 $5 $6 $7 $8 $9 ${10} ${11} ${12} ${13}"
    shift 13;changes14="$*";last14=1
    while [ "$#" -gt 0 ];do
        case "$1" in [2-9]|1[0-9]|2[0-4]);;*)exit 2;;esac
        [ "$1" -gt "$last14" ] || exit 2
        last14=$1;shift 9
    done
    set -- $start14
    [ "$last14" -le "$2" ] 2>/dev/null || exit 2
    case "$1" in 1|2|5|10|15|30|60);;*)exit 2;;esac
    case "$2" in [1-9]|1[0-9]|2[0-4]);;*)exit 2;;esac
    stride12=$1 count12=$2;shift 2
    day13 "$3" 0 || exit 2
    timeline12=1 now=0 wake_reason=SIM sample13=0 collect14=0
    if [ -s "$DATA_DIR/features14" ];then read -r skip14 collect14 < "$DATA_DIR/features14";fi
    while [ "$count12" -gt 0 ];do
        sample13=$((sample13+1))
        if [ "${changes14%% *}" = "$sample13" ];then
            dayargs14="$1 $2 $3";set -- $changes14;shift
            inputs14="$1 $2 $3 $4 $5 $6 $7 $8";shift 8;changes14="$*"
            set -- $dayargs14 $inputs14
        fi
        echo "MINUTE=$2"
        echo "DATE=$3"
        replay11 "$@" || exit 2
        minute12=$(($2+stride12));first12=$1;date13=$3
        if [ "$minute12" -ge 1440 ];then
            day13 "$3" 1 || exit 2
            minute12=$((minute12-1440));first12=$(($1%7+1))
        fi
        shift 3;set -- "$first12" "$minute12" "$date13" "$@"
        count12=$((count12-1));now=$((now+60*stride12))
    done
); }
# Chunks are opaque base64 of a JSON backup. No caller-defined file paths.
archive11(){ (
    umask 077
    case "$2" in ''|*[!a-f0-9]*)exit 2;;esac
    [ "${#2}" = 16 ] || exit 2
    dir11="$STATE_DIR/backup11.$2"
    case "$1" in
    archive-open)mkdir "$dir11" && : > "$dir11/data" && echo OK;;
    archive-cancel)rm -rf "$dir11";;
    archive-part)
        [ -f "$dir11/data" ] || exit 1
        case "$4" in ''|*[!a-zA-Z0-9+/=]*)exit 2;;esac
        [ "${#4}" -le 48000 ] && [ "$(wc -c < "$dir11/data" | tr -d ' ')" = "$3" ] && [ "$3" -lt 24000000 ] || exit 2
        printf '%s' "$4" >> "$dir11/data" && echo OK;;
    archive-end)
        [ -s "$dir11/data" ] || exit 1
        trap 'rm -rf "$dir11"' EXIT
        base64 -d < "$dir11/data" > "$dir11/final" || exit 1
        [ "$(wc -c < "$dir11/final" | tr -d ' ')" = "$3" ] || exit 1
        root11=$(export_dir);[ -n "$root11" ] || exit 1
        mkdir -p "$root11" || exit 1
        final11="$root11/disable_adb_inte-backup-$(date +%Y%m%d-%H%M%S)-$2.json"
        cp "$dir11/final" "$final11" && echo "BACKUP=$final11";;
    esac
); }

lease11(){ (
    umask 077
    dir11="$DATA_DIR/expiry11"
    if [ "$1" = leases ];then
        for file11 in "$dir11"/key.*;do
            if [ -f "$file11" ];then printf '%s ' "${file11##*.}";cat "$file11";fi
        done
        exit 0
    fi
    case "$2" in ''|*[!a-f0-9]*)exit 2;;esac
    [ "${#2}" = 16 ] || exit 2
    case "$3" in
        cancel)rm -f "$dir11/key.$2" && echo OK;exit;;
        10|30|60|1440|10080);;
        *)exit 2;;
    esac
    watcher_needed && watcher_alive 0 || exit 1
    sh "$MODDIR/bin/ctl.sh" auth-ids | grep -Fxq "$2" || exit 1
    mkdir -p "$dir11" || exit 1
    start11=$(date +%s)
    echo "$((start11+60*$3))" > "$dir11/.new.$$" && mv -f "$dir11/.new.$$" "$dir11/key.$2" && notify_suite && echo OK
); }
lease_tick11(){
    [ -d "$DATA_DIR/expiry11" ] || { next_lease11=0;return 0; }
    if [ "$wake_reason" = CONFIG ];then next_lease11=0;fi
    [ "$now" -ge "${next_lease11:-0}" ] || return 0
    next_lease11=$((now+60))
    epoch12=
    for f11 in "$DATA_DIR"/expiry11/key.*;do
        [ -f "$f11" ] && read -r end11 < "$f11" || continue
        case "$end11" in ''|*[!0-9]*|0?*)continue;;esac
        [ "${#end11}" -le 11 ] || continue
        if [ -z "$epoch12" ];then epoch12=$(date +%s) || return 1;fi
        remaining11=$((end11-epoch12))
        if [ "$remaining11" -gt 0 ];then
            if [ $((now+remaining11)) -lt "$next_lease11" ];then next_lease11=$((now+remaining11));fi
            continue
        fi
        if [ "$usb" != 0 ] || ! wireless_clear || [ "$(usb_state)" != 0 ];then continue;fi
        [ -r "$f11" ] && read -r verify11 < "$f11" && [ "$verify11" = "$end11" ] || continue
        result11=$(sh "$MODDIR/bin/ctl.sh" auth-revoke "${f11##*.}" 2>/dev/null)
        case "$result11" in OK|STALE)global_log AUTH expiry_checked;;*)alert_send fault 到期授权需手动复核;global_log AUTH expiry_unconfirmed;;esac
        if [ -r "$f11" ] && read -r verify11 < "$f11" && [ "$verify11" = "$end11" ];then rm -f "$f11";fi
    done
    rmdir "$DATA_DIR/expiry11" 2>/dev/null || :
}
signals11(){ (
    # Probe only on demand. Never export raw dumpsys or authorization records.
    command -v timeout >/dev/null 2>&1 || { echo 'PROBE=unsupported';exit 0; }
    probe11(){
        raw11=$(timeout 1 dumpsys "$2" 2>/dev/null | grep -Ei "$3" | head -1)
        if [ -n "$raw11" ];then echo "$1=observed";else echo "$1=unknown";fi
    }
    window12=$(timeout 1 dumpsys activity activities 2>/dev/null | grep -Ei 'windowingMode=|mResumedActivity|topResumedActivity' | head -80)
    case "$window12" in *split-screen*|*multi-window*)echo MULTI_WINDOW=observed;;*)echo MULTI_WINDOW=unknown;;esac
    case "$window12" in *pinned*)echo PIP=observed;;*)echo PIP=unknown;;esac
    printf '%s\n' "$window12" | sed -n 's/.* u\([0-9]*\) [a-zA-Z0-9_.]*\/.*/RESUMED_USER=\1/p' | head -3
    writer12=$(timeout 1 dumpsys settings 2>/dev/null | grep -E 'name=adb_enabled([ ,]|$)' | head -1 | sed -n 's/.*packageName=\([a-zA-Z0-9_.]*\).*/\1/p')
    echo "WRITER_HINT=${writer12:-unknown}"
    echo "USB_SCOPE=device"
    if [ -s "$DATA_DIR/trusted11" ];then echo KEY_GUARD=enabled;else echo KEY_GUARD=off;fi
    count12=0
    for key12 in "$DATA_DIR"/expiry11/key.*;do if [ -f "$key12" ];then count12=$((count12+1));fi;done
    echo "LEASES=$count12"
    if timeout 1 cmd notification help 2>/dev/null | grep -q post;then echo NOTIFY=post;else echo NOTIFY=local_or_unknown;fi
    probe11 PROJECTION media_projection 'packageName=|mProjectionGrant=[^n ]'
    probe11 HEADSET audio 'connected.*(headset|headphone|a2dp)|(headset|headphone|a2dp).*connected'
    if [ -r /sys/class/android_usb/android0/state ];then read -r gadget14 < /sys/class/android_usb/android0/state;echo "GADGET_STATE=$gadget14";fi
    for f14 in /sys/class/udc/*/current_speed /sys/class/udc/*/maximum_speed /sys/class/udc/*/state /sys/class/typec/port*/port_type /sys/class/power_supply/usb/real_type /sys/class/power_supply/usb/input_current_limit;do
        if [ -r "$f14" ] && read -r val14 < "$f14";then printf '%s=%.100s\n' "${f14##*/}" "$val14";fi
    done
    probe11 GAME game 'game mode: (performance|battery)|mGameMode=[23]'
    functions12=$(timeout 1 dumpsys usb 2>/dev/null | grep -Ei 'mCurrentFunctions=|mMtpEnabled=|mTransferInProgress=' | head -10)
    case "$functions12" in *mtp*|*ptp*|*mMtpEnabled=true*)echo FILE_SESSION=observed;;*)echo FILE_SESSION=unknown;;esac
    case "$functions12" in *mTransferInProgress=true*)echo TRANSFER_ACTIVITY=reported;;*)echo TRANSFER_ACTIVITY=unknown;;esac
    echo 'HOST_ID=unknown'
    echo 'HOST_AUTH=post_authorization_only' 
    for file11 in /sys/class/typec/port*/data_role /sys/class/typec/port*/power_role /sys/class/typec/port*/usb_power_delivery_revision /sys/class/power_supply/usb/pd_active /sys/class/typec/port*-cable/type /sys/class/typec/port*-cable/plug_type /sys/class/typec/port*/power_operation_mode /sys/class/power_supply/usb/usb_type /sys/class/power_supply/usb/voltage_max /sys/class/power_supply/usb/current_max /sys/class/power_supply/usb/moisture_detected;do
        if [ -r "$file11" ] && read -r sensor11 < "$file11";then printf '%s=%.120s\n' "${file11##*/}" "$sensor11";fi
    done
); }

host_guard11(){
    host_block11=0
    [ -s "$DATA_DIR/trusted11" ] || return 0
    if [ "${live11:-0}" = 1 ] && [ "$resting" = 1 ];then return 0;fi
    if [ "${live11:-0}" = 1 ];then
        scene_probe=1
        case "$wake_reason" in CONFIG|ADB|USB)host_check11=0;;esac
        if [ "$now" -lt "${host_check11:-0}" ];then
            host_block11=$old_block11
            [ "$host_block11" = 0 ] || stop_usb=1
            return 0
        fi
        host_check11=$((now+5))
    fi
    public11=$(sh "$MODDIR/bin/ctl.sh" auth-ids 2>/dev/null) || public11=unknown
    if [ -z "$public11" ] || [ "$public11" = unknown ];then host_block11=1
    else
        while read -r h11;do
            grep -Fxq "$h11" "$DATA_DIR/trusted11" || { host_block11=1;break; }
        done <<HOST_IDS
$public11
HOST_IDS
    fi
    if [ "$host_block11" = 1 ];then
        stop_usb=1
        if [ "${old_block11:-0}" != 1 ] && [ "${live11:-0}" = 1 ];then alert_send fault 授权列表出现未知密钥或不可读;fi
    fi
    old_block11=$host_block11
}

space11(){
    case "$2" in ''|*[!0-9]*|0?*)return 2;;esac
    [ "${#2}" -le 6 ] || return 2
    root11="$DATA_DIR/history9"
    slot11="space.$2"
    case "$1" in
        space-save)
            save9 "new.$2.$$" space || return 1
            if [ -d "$root11/$slot11" ];then
                rm -rf "$root11/prev.$2"
                mv "$root11/$slot11" "$root11/prev.$2" || return 1
            fi
            mv "$root11/new.$2.$$" "$root11/$slot11" || return 1
            echo OK;;
        space-apply)
            if [ ! -d "$root11/$slot11" ];then slot11="prev.$2";fi
            [ -f "$root11/$slot11/.digest" ] || return 1
            begin9 space || return 1
            if restore9 "$slot11" && save_previous9;then finish9 ok && sync_watcher && echo OK
            else finish9 fail;return 1;fi;;
        space-delete)rm -rf "$root11/$slot11" "$root11/prev.$2" && echo OK;;
    esac
}
