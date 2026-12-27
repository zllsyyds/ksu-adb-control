# SPDX-FileCopyrightText: 2026 zllsyyds
# 扩展设置
# 处理组合保护、时间表和无线设置。一天用从零点开始的分钟数表示，跨午夜的时段还要检查前一天。
# SPDX-License-Identifier: MIT
# Fixed-field data only. No shell expressions in profiles.
SUITE="$DATA_DIR/suite.v1"
DEFAULT_SUITE='0 0 0 0 0 0 - 0 0 0 7 0'
# suite_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
suite_valid() {
    [ "$#" = 12 ] || return 1
    case "$1" in 0|1|2|3|5|10) ;;*) return 1;;esac
    case "$2$4$5$6${12}" in *[!01]*|'') return 1;;esac
    [ "${#2}${#4}${#5}${#6}${#12}" = 11111 ] || return 1
    case "$3" in 0|[3-5][0-9]|60) ;;*) return 1;;esac
    if [ "$7" != - ];then
        case "$7" in ''|.*|*.|*..*|*[!a-f0-9.]*)return 1;;esac
        ssids=$7 ssid_n=0
        while [ -n "$ssids" ];do
            ssid_n=$((ssid_n+1));ssid_one=${ssids%%.*}
            [ "$ssid_n" -le 8 ] && [ "${#ssid_one}" -le 64 ] && [ $((${#ssid_one}%2)) = 0 ] || return 1
            if [ "$ssids" = "$ssid_one" ];then break;fi
            ssids=${ssids#*.}
        done
    fi
    case "$8" in 0|1|2) ;;*) return 1;;esac
    case "$9" in 0|3|5|10) ;;*) return 1;;esac
    case "${10}" in 0|1|2) ;;*) return 1;;esac
    case "${11}" in 1|7|14|30) ;;*) return 1;;esac
}
# suite_load：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
suite_load() {
    raw_suite=$DEFAULT_SUITE
    if [ -f "$SUITE" ];then
        IFS= read -r raw_suite < "$SUITE" || raw_suite=invalid
    fi
    if [ -z "${suite_bad+x}" ] || [ "$raw_suite" != "${previous_suite:-}" ];then
        previous_suite=$raw_suite; wifi_next=0
        read -r settle hold_off max_temp charge_only wifi_lock wifi_boot trusted pace strike_limit log_mode days_keep block_wifi <<EOF
$raw_suite
EOF
        if ! suite_valid "$settle" "$hold_off" "$max_temp" "$charge_only" "$wifi_lock" "$wifi_boot" "$trusted" "$pace" "$strike_limit" "$log_mode" "$days_keep" "$block_wifi";then
            read -r settle hold_off max_temp charge_only wifi_lock wifi_boot trusted pace strike_limit log_mode days_keep block_wifi <<EOF
$DEFAULT_SUITE
EOF
            suite_bad=1
        else suite_bad=0;fi
    fi
}
# Closed intervals: weekdays, start/end minutes, channel. Overnight belongs to start day.
# window_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
window_valid() {
    case "$1" in ''|*[!1234567]*) return 1;;esac
    [ "${#1}" -le 7 ] || return 1
    for minute in "$2" "$3";do
        case "$minute" in ''|0?*|*[!0-9]*) return 1;;esac
        [ "${#minute}" -le 4 ] && [ "$minute" -lt 1440 ] || return 1
    done
    case "$4" in usb|wifi|both) ;;*) return 1;;esac
}
# window_effective_day：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
window_effective_day(){
    # $1=weekday (1-7), $2=YYYYMMDD (optional). Holidays/adjusted workdays
    # follow the same work=1 / rest|skip=7 mapping as scene_effective_day.
    _wed_wd=$1 _wed_date=${2:-}
    if [ -n "$_wed_date" ];then
        for _wed_file in "$DATA_DIR/calendar.v1" "$DATA_DIR/calendar13.v1";do
            [ -r "$_wed_file" ] || continue
            while read -r _wed_d _wed_k;do
                [ "$_wed_d" = "$_wed_date" ] || continue
                case "$_wed_k" in
                    work) _wed_wd=1;;
                    rest|skip) _wed_wd=7;;
                esac
            done < "$_wed_file"
        done
    fi
    printf '%s' "$_wed_wd"
}
# window_eval：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
window_eval() {
    stop_usb=0 stop_wifi=0 window_no=0 match_usb=0 match_wifi=0
    [ -s "$DATA_DIR/windows.v1" ] || return 0
    w_eff_today=$1
    w_eff_prev=$((( $1+5)%7+1))
    w_date=${3:-}
    if [ -z "$w_date" ];then w_date=$(date +%Y%m%d 2>/dev/null);fi
    if [ -n "$w_date" ];then
        w_eff_today=$(window_effective_day "$1" "$w_date")
        if command -v day13 >/dev/null 2>&1;then
            _w_saved_date13=${date13:-}
            if day13 "$w_date" -1 >/dev/null 2>&1;then
                w_eff_prev=$(window_effective_day "$w_eff_prev" "$date13")
            fi
            date13=${_w_saved_date13:-}
        fi
    fi
    while read -r weekdays begin end route;do
        window_no=$((window_no+1))
        if [ "$window_no" -gt 32 ] || ! window_valid "$weekdays" "$begin" "$end" "$route";then stop_usb=1;match_usb=invalid;return;fi
        wd=$w_eff_today
        if [ "$begin" -lt "$end" ];then
            [ "$2" -ge "$begin" ] && [ "$2" -lt "$end" ] || continue
        elif [ "$begin" -gt "$end" ];then
            if [ "$2" -lt "$end" ];then wd=$w_eff_prev
            elif [ "$2" -lt "$begin" ];then continue;fi
        fi
        case "$weekdays" in *"$wd"*) ;;*)continue;;esac
        if [ "$route" != wifi ] && [ "$stop_usb" = 0 ];then stop_usb=1;match_usb=$window_no;fi
        if [ "$route" != usb ] && [ "$stop_wifi" = 0 ];then stop_wifi=1;match_wifi=$window_no;fi
    done < "$DATA_DIR/windows.v1"
}
# suite_clock：处理时间。表示持续时长的数值与日历时间不能直接互相替代。
suite_clock() {
    sc_user= sc_pkg= active10= scene_hits= scene_missing= scene_probe=0 scene_usb=0
    if [ -s "$DATA_DIR/windows.v1" ] || [ -s "$SCENES" ];then
        set -- $(date '+%u %H %M %S %Y%m%d')
        if [ "$#" != 5 ];then stop_usb=1;stop_wifi=0;window_left=10;return;fi
        window_eval "$1" "$(( (1$2-100)*60+1$3-100 ))" "$5"
        window_left=$((160-1$4))
        if [ -s "$SCENES" ];then scene_eval "$1" "$(( (1$2-100)*60+1$3-100 ))" "$5";fi
        if [ "$window_left" -le 0 ] || [ "$window_left" -gt $((160-1$4)) ];then window_left=$((160-1$4));fi
    else stop_usb=0;stop_wifi=0;window_left=0;match_usb=0;match_wifi=0;fi
    usereval10
    host_guard11
    if [ "${live11:-0}" = 1 ] && command -v rules13_tick >/dev/null 2>&1;then rules13_tick;fi
}
# 调度结果同时用于 USB 和无线，不能等 USB 规则执行后才读。
suite_block_flags() {
    r13_block_usb=0 r13_block_wifi=0
    if [ "${r13_block_enable:-1}" = 1 ] && [ -s "$STATE_DIR/rules13.block" ];then
        read -r r13_bu r13_bw r13_until < "$STATE_DIR/rules13.block" 2>/dev/null || :
        case "$r13_bu" in 0|1);;*) r13_bu=1;; esac
        case "$r13_bw" in 0|1);;*) r13_bw=1;; esac
        r13_uint "$r13_until" || r13_until=0
        if [ "$r13_until" = 0 ] || [ "${now:-0}" -lt "$r13_until" ];then
            [ "$r13_bu" = 1 ] && r13_block_usb=1
            [ "$r13_bw" = 1 ] && r13_block_wifi=1
        elif [ "${live11:-0}" = 1 ];then
            rm -f "$STATE_DIR/rules13.block" 2>/dev/null || :
        fi
    fi
    [ "${sim_block_usb:-0}" = 1 ] && r13_block_usb=1
    [ "${sim_block_wifi:-0}" = 1 ] && r13_block_wifi=1
    [ "$r13_block_usb" = 1 ] && stop_usb=1
    [ "$r13_block_wifi" = 1 ] && stop_wifi=1
    return 0
}
suite_restrict() {
    limit_reason=
    suite_block_flags
    if [ "$suite_bad" = 1 ];then limit_reason=invalid_rules
    elif [ "$host_block11" = 1 ];then limit_reason=unknown_key
    elif [ "$r13_block_usb" = 1 ];then limit_reason=schedule
    elif [ "$stop_usb" = 1 ];then if [ "$user_hit10" != 0 ];then limit_reason=user_policy;elif [ "$scene_usb" = 1 ];then limit_reason=scene;else limit_reason=window;fi
    elif [ "$max_temp" != 0 ];then
        thermal=
        if [ -r "$USB_SYSFS_ROOT/battery/temp" ];then read -r thermal < "$USB_SYSFS_ROOT/battery/temp";fi
        case "$thermal" in ''|*[!0-9]*|0?*) limit_reason=temp_unknown;;
          *) if [ "${#thermal}" -gt 4 ] || [ "$thermal" -ge $((max_temp*10)) ];then limit_reason=hot;fi;;
        esac
    fi
    if [ "$charge_only" = 1 ] && [ -z "$limit_reason" ];then
        charging=
        if [ -r "$USB_SYSFS_ROOT/battery/status" ];then read -r charging < "$USB_SYSFS_ROOT/battery/status";fi
        case "$charging" in Charging|Full) ;;*) limit_reason=not_charging;;esac
    fi
    [ -n "$limit_reason" ]
}
# trusted_now：处理时间。表示持续时长的数值与日历时间不能直接互相替代。
trusted_now(){
    wifi_current=$(wifi_id)
    case "$wifi_current" in ''|*[!a-f0-9]*)return 1;;esac
    case ".$trusted." in *".$wifi_current."*)return 0;;*)return 1;;esac
}
suite_radio() {
    if [ "$stop_wifi$wifi_lock$block_wifi$trusted" = 000- ];then wifi_next=0;return;fi
    if [ "$wake_reason" != CONFIG ] && [ "$now" -lt "${wifi_next:-0}" ];then return;fi
    wifi_next=$((now+10))
    [ "$(settings_cmd get global adb_wifi_enabled)" = 1 ] || return
    why_wifi=
    if [ "$block_wifi" = 1 ];then why_wifi=blocked
    elif [ "$stop_wifi" = 1 ];then why_wifi=schedule
    elif [ "$wifi_lock" = 1 ] && screen_locked;then why_wifi=lock
    elif [ "$trusted" != - ] && ! trusted_now;then why_wifi=network;fi
    [ -n "$why_wifi" ] || return
    settings_cmd put global adb_wifi_enabled 0 >/dev/null 2>&1
    if [ "$(settings_cmd get global adb_wifi_enabled)" = 0 ];then
        rm -f "$STATE_DIR/wifi.until"; global_log WIFI "closed=$why_wifi"
    else wifi_next=$((now+60));global_log WIFI "failed=$why_wifi";fi
}
# Wake the existing config subscription without changing config values.
notify_suite() { [ ! -s "$CONFIG" ] || : >> "$CONFIG"; }
# suite_write：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
suite_write() { (
    umask 077
    dest=$1;shift
    trap 'rm -f "$dest.tmp.$$"' EXIT
    printf '%s\n' "$*" > "$dest.tmp.$$" && mv -f "$dest.tmp.$$" "$dest" && notify_suite
); }
# suite_runtime：处理时间。表示持续时长的数值与日历时间不能直接互相替代。
suite_runtime() {
    adb_diag
    wp=$(watcher_pid)
    if watcher_matches "$wp";then
        echo "PID=$wp"
        awk '/^(VmRSS|VmHWM|Threads|FDSize):/{gsub(":","",$1);print $1"="$2}' "/proc/$wp/status" 2>/dev/null
        awk '/^Pss:/{print "PSS="$2}' "/proc/$wp/smaps_rollup" 2>/dev/null
        hz=$(getconf CLK_TCK 2>/dev/null)
        awk -v hz="$hz" -v up="$(ticks)" 'hz>0&&NF>=22{print "UPTIME="int(up-$22/hz);print "CPU_SECONDS="($14+$15)/hz}' "/proc/$wp/stat" 2>/dev/null
        for part in children;do
            awk '{print "CHILDREN="NF}' "/proc/$wp/task/$wp/$part" 2>/dev/null
        done
        if [ -r "$STATE_DIR/trace" ];then cat "$STATE_DIR/trace";fi
    fi
    echo "SELINUX=$(getenforce 2>/dev/null)"
    echo "ABI=$(uname -m)";echo "KERNEL=$(uname -r)"
    for prop in ro.build.version.sdk ro.build.version.release ro.build.type ro.adb.secure service.adb.tcp.port persist.adb.tcp.port service.adb.tls.port;do echo "$prop=$(getprop "$prop" 2>/dev/null)";done
    for node in battery/temp battery/capacity battery/health battery/current_now battery/voltage_now battery/status usb/online usb/real_type usb/usb_type usb/voltage_now usb/current_now wireless/online;do
        if [ -r "$USB_SYSFS_ROOT/$node" ];then read -r value < "$USB_SYSFS_ROOT/$node";echo "$node=$value";fi
    done
    for node in /sys/class/udc/*/current_speed /sys/class/udc/*/state /sys/class/typec/port*/power_role /sys/class/typec/port*/data_role;do
        if [ -r "$node" ];then read -r value < "$node";echo "${node##*/}=$value";fi
    done
    echo "DATA_KB=$(du -sk "$DATA_DIR" 2>/dev/null|awk '{print $1}')"
    echo "MOD_KB=$(du -sk "$MODDIR" 2>/dev/null|awk '{print $1}')"
    echo "SECURED=$(if [ -f "$DATA_DIR/usb.lock" ];then echo 1;else echo 0;fi)"
}
suite_cmd() {
    suite_load
    case "$1" in
    suite-get) echo "$raw_suite";;
    suite-set) shift;suite_valid "$@" || return 2;suite_write "$SUITE" "$@" || return 1;echo OK;;
    windows-get) if [ -f "$DATA_DIR/windows.v1" ];then cat "$DATA_DIR/windows.v1";fi;;
    windows-set) (
        shift;[ "$#" -le 128 ] || exit 2
        umask 077;tmp="$DATA_DIR/windows.$$";trap 'rm -f "$tmp"' EXIT
        : > "$tmp" || exit 1
        while [ "$#" -gt 0 ];do
            [ "$#" -ge 4 ] && window_valid "$1" "$2" "$3" "$4" || exit 2
            echo "$1 $2 $3 $4" >> "$tmp" || exit 1;shift 4
        done
        mv -f "$tmp" "$DATA_DIR/windows.v1" && notify_suite && echo OK
    );;
    simulate)
        case "$2" in [1-7]) ;;*)return 2;;esac
        window_valid 1 "$3" 0 usb || return 2
        window_eval "$2" "$3";echo "USB=$match_usb";echo "WIFI=$match_wifi";;
    lock-usb)
        suite_write "$DATA_DIR/usb.lock" 1 || return 1
        rm -f "$STATE_DIR/manual.v1" "$SESSION_FILE"; set_adb 0
        if [ "$(adb_get)" = 0 ];then echo LOCKED;else echo UNCONFIRMED;fi;;
    unlock-usb) rm -f "$DATA_DIR/usb.lock" && notify_suite && echo OK;;
    lock-status) if [ -f "$DATA_DIR/usb.lock" ];then echo 1;else echo 0;fi;;
    runtime) suite_runtime;;
    wifi-address)
        [ "$(settings_cmd get global adb_wifi_enabled)" = 1 ] || return 1
        port=$(getprop service.adb.tls.port)
        case "$port" in ''|0*|*[!0-9]*)return 1;;esac
        [ "$port" -le 65535 ] || return 1
        ip -4 -o addr show 2>/dev/null | awk -v port="$port" '$2~/^wlan[0-9]+$/{split($4,a,"/");print a[1]":"port}';;
    faults) if [ -s "$LOG28/faults" ];then cat "$LOG28/faults";fi;;
    check-files) (cd "$MODDIR" && sha256sum -c files.sha256 2>&1) || return 1;;
    *) return 2;;
    esac
}

# Data-only USB protection groups. A missing requested sensor fails closed.
# group_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
group_valid() {
    [ "$#" = 8 ] || return 1
    case "$1" in 0|1) ;;*)return 1;;esac
    case "$2" in all|any|two|three|four|five) ;;*)return 1;;esac
    case "$3" in yes|no) ;;*)return 1;;esac
    case "$4" in -|0|[1-9]|[1-9][0-9]|100) ;;*)return 1;;esac
    case "$5" in -|[3-5][0-9]|60) ;;*)return 1;;esac
    case "$6" in -|1|0) ;;*)return 1;;esac
    case "$7" in -|data|charger|unknown) ;;*)return 1;;esac
    case "$8" in -|0|1) ;;*)return 1;;esac
    gc=0
    for val in "$4" "$5" "$6" "$7" "$8";do [ "$val" = - ] || gc=$((gc+1));done
    case "$2" in two) [ "$gc" -ge 2 ];;three) [ "$gc" -ge 3 ];;four) [ "$gc" -ge 4 ];;five) [ "$gc" -ge 5 ];;*) [ "$gc" -ge 1 ];;esac
}
group_sensors(){
    gp=- gt=- gs=- gv=-
    if [ -r "$USB_SYSFS_ROOT/battery/capacity" ];then read -r gp < "$USB_SYSFS_ROOT/battery/capacity";fi
    if [ -r "$USB_SYSFS_ROOT/battery/temp" ];then read -r gt < "$USB_SYSFS_ROOT/battery/temp";fi
    if [ -r "$USB_SYSFS_ROOT/battery/status" ];then
        read -r gs < "$USB_SYSFS_ROOT/battery/status"
        case "$gs" in Charging|Full)gs=1;;Discharging|'Not charging')gs=0;;*)gs=-;;esac
    fi
    if [ -r "$USB_SYSFS_ROOT/wireless/online" ];then read -r gv < "$USB_SYSFS_ROOT/wireless/online";fi
}
group_eval(){
    group_hit=0 gi=0
    while read -r en how invert p t c l w;do
        gi=$((gi+1))
        if ! group_valid "$en" "$how" "$invert" "$p" "$t" "$c" "$l" "$w" || [ "$gi" -gt 24 ];then group_hit=invalid;return;fi
        [ "$en" = 1 ] || continue
        hits=0
        if [ "$p" != - ];then
            case "$gp" in 0|[1-9]|[1-9][0-9]|100) ;;*)group_hit=unknown;return;;esac
            if [ "$gp" -le "$p" ];then hits=$((hits+1));fi
        fi
        if [ "$t" != - ];then
            case "$gt" in ''|*[!0-9]*|0?*)group_hit=unknown;return;;esac
            if [ "${#gt}" -gt 4 ];then group_hit=unknown;return;fi
            if [ "$gt" -ge $((t*10)) ];then hits=$((hits+1));fi
        fi
        if [ "$c" != - ];then
            case "$gs" in 0|1) ;;*)group_hit=unknown;return;;esac
            if [ "$gs" = "$c" ];then hits=$((hits+1));fi
        fi
        if [ "$l" != - ] && [ "$l" = "$link" ];then hits=$((hits+1));fi
        if [ "$w" != - ];then
            case "$gv" in 0|1) ;;*)group_hit=unknown;return;;esac
            if [ "$gv" = "$w" ];then hits=$((hits+1));fi
        fi
        case "$how" in any) threshold=1;;two)threshold=2;;three)threshold=3;;four)threshold=4;;five)threshold=5;;all)threshold=$gc;;esac
        if [ "$hits" -ge "$threshold" ];then matched=yes;else matched=no;fi
        if [ "$matched" != "$invert" ];then group_hit=$gi;return;fi
    done < "$DATA_DIR/groups.v1"
}
group_cmd(){
    case "$1" in
        groups-get) if [ -f "$DATA_DIR/groups.v1" ];then cat "$DATA_DIR/groups.v1";fi;;
        groups-set) (
            shift;[ "$#" -le 192 ] || exit 2
            umask 077;tmp="$DATA_DIR/groups.$$";trap 'rm -f "$tmp"' EXIT
            : > "$tmp" || exit 1
            while [ "$#" -gt 0 ];do
                [ "$#" -ge 8 ] && group_valid "$1" "$2" "$3" "$4" "$5" "$6" "$7" "$8" || exit 2
                echo "$1 $2 $3 $4 $5 $6 $7 $8" >> "$tmp" || exit 1;shift 8
            done
            mv -f "$tmp" "$DATA_DIR/groups.v1" && notify_suite && echo OK
        );;
        groups-test)
            shift
            group_valid 1 all no "$@" || return 2
            gp=$1 gt=$2 gs=$3 link=$4 gv=$5
            if [ "$gt" != - ];then gt=$((gt*10));fi
            group_hit=0
            if [ -s "$DATA_DIR/groups.v1" ];then group_eval;fi
            echo "$group_hit";;
    esac
}

# Bounded postfix interpreter. The stack contains only 0, 1 or x (unknown).
nested_eval(){
    stack= nested_hit=invalid netcache10= pos12=0 next12=
    if [ "${expr12:-}" != "$*" ];then delays12=;expr12="$*";fi
    [ "$#" -le 63 ] || return 2
    for term in "$@";do
        pos12=$((pos12+1))
        r13_sflag= r13_sus=0 r13_rel=0
        case "$term" in
        *@*)
            r13_base=${term%%@*}; r13_suf=${term#*@}
            case "$r13_suf" in
                *@*) r13_sus=${r13_suf%%@*}; r13_rel=${r13_suf#*@};;
                *) r13_sus=$r13_suf; r13_rel=0;;
            esac
            case "$r13_sus$r13_rel" in ''|*[!0-9]*)return 2;;esac
            [ "${#r13_sus}" -le 4 ] && [ "${#r13_rel}" -le 4 ] && [ "$r13_sus" -le 3600 ] && [ "$r13_rel" -le 3600 ] || return 2
            term=$r13_base; r13_sflag=1;;
        esac
        bit=0
        case "$term" in
        p[0-9]|p[1-9][0-9]|p100)
            case "$gp" in [0-9]|[1-9][0-9]|100) if [ "$gp" -le "${term#p}" ];then bit=1;fi;;*)bit=x;;esac;;
        t[3-5][0-9]|t60)
            case "$gt" in ''|*[!0-9]*|0?*)bit=x;;*)
                if [ "${#gt}" -gt 4 ];then bit=x
                elif [ "$gt" -ge "${term#t}0" ];then bit=1;fi;;esac;;
        charging|wireless)
            if [ "$term" = charging ];then bit=$gs;else bit=$gv;fi
            case "$bit" in 0|1);;*)bit=x;;esac;;
        app|vpn|cell|hotspot|wlan|flight|saver|dnd|locked|dev|boot|unlocked|usb|adb|wifi|headset|game|cast|bt|full|health)
            if [ "${validating10:-0}" = 1 ];then bit=x;else sense10 "$term";scene_probe=1;fi;;
        charger|data|unknown)
            case "$link" in charger|data|unknown) if [ "$term" = "$link" ];then bit=1;fi;;*)bit=x;;esac;;
        d[1-9]|d[1-9][0-9]|d[1-9][0-9][0-9]|d[1-3][0-9][0-9][0-9])
            delay12=${term#d}
            [ "$delay12" -le 3600 ] && [ -n "$stack" ] || return 2
            bit=${stack%"${stack#?}"};stack=${stack#?}
            if [ "$bit" = 1 ];then
                since12=${now:-0}
                for old12 in $delays12;do case "$old12" in "$pos12":*)since12=${old12#*:};;esac;done
                next12="$next12 $pos12:$since12"
                left12=$((since12+delay12-${now:-0}))
                if [ "$left12" -gt 0 ];then
                    bit=0
                    if [ "${window_left:-0}" -le 0 ] || [ "$left12" -lt "$window_left" ];then window_left=$left12;fi
                fi
            fi;;
        r[1-9]|r[1-9][0-9]|r[1-9][0-9][0-9]|r[1-3][0-9][0-9][0-9])
            wait13=${term#r}
            [ "$wait13" -le 3600 ] && [ -n "$stack" ] || return 2
            bit=${stack%"${stack#?}"};stack=${stack#?}
            held13=
            for old12 in $delays12;do case "$old12" in "$pos12":*)held13=${old12#*:};;esac;done
            case "$bit" in
            1)next12="$next12 $pos12:on";;
            0)if [ -n "$held13" ];then
                if [ "$held13" = on ];then held13=${now:-0};fi
                left12=$((held13+wait13-${now:-0}))
                if [ "$left12" -gt 0 ];then
                    bit=1;next12="$next12 $pos12:$held13"
                    if [ "${window_left:-0}" -le 0 ] || [ "$left12" -lt "$window_left" ];then window_left=$left12;fi
                fi
            fi;;
            x)if [ -n "$held13" ];then next12="$next12 $pos12:on";fi;;
            esac;;
        k*)
            r13_k=${term#k}
            case "$r13_k" in *_*) ;; *) return 2;; esac
            r13_m=${r13_k%%_*}; r13_n=${r13_k#*_}
            case "$r13_m$r13_n" in ''|*[!0-9]*) return 2;; esac
            [ "$r13_m" -ge 1 ] && [ "$r13_m" -le 63 ] && [ "$r13_n" -ge 1 ] && [ "$r13_n" -le "$r13_m" ] || return 2
            [ "${#stack}" -ge "$r13_m" ] || return 2
            r13_ones=0 r13_unk=0 r13_sk=$stack r13_i=0
            while [ "$r13_i" -lt "$r13_m" ];do
                r13_c=${r13_sk%"${r13_sk#?}"}
                case "$r13_c" in 1)r13_ones=$((r13_ones+1));;x)r13_unk=$((r13_unk+1));;esac
                r13_sk=${r13_sk#?}; r13_i=$((r13_i+1))
            done
            stack=$r13_sk
            if [ "$r13_ones" -ge "$r13_n" ];then bit=1
            elif [ $((r13_ones+r13_unk)) -lt "$r13_n" ];then bit=0
            else bit=x;fi;;
        not)
            case "$stack" in 0*)bit=1;;1*)bit=0;;x*)bit=x;;*)return 2;;esac
            stack=${stack#?};;
        and|or)
            [ "${#stack}" -ge 2 ] || return 2
            case "$term:$stack" in or:1*|or:?1*|and:11*)bit=1;;and:0*|and:?0*|or:00*)bit=0;;*)bit=x;;esac
            stack=${stack#??};;
        *)return 2;;
        esac
        if [ "$r13_sflag" = 1 ];then
            r13_old=
            for old12 in $delays12;do case "$old12" in "$pos12":*)r13_old=${old12#*:};;esac;done
            r13_st= r13_stamp=0
            case "$r13_old" in
                A*|P*|R*) r13_st=${r13_old%"${r13_old#?}"}; r13_stamp=${r13_old#?};;
            esac
            r13_uint "$r13_stamp" || r13_stamp=0
            r13_now=${now:-0} r13_newst= r13_left=0
            if [ "$bit" = 1 ];then
                case "$r13_st" in
                    A) r13_newst="A$r13_stamp";;
                    R) r13_newst="A$r13_now";;
                    P) if [ $((r13_now-r13_stamp)) -ge "$r13_sus" ];then r13_newst="A$r13_stamp";else r13_newst="P$r13_stamp";bit=0;r13_left=$((r13_stamp+r13_sus-r13_now));fi;;
                    *) if [ "$r13_sus" -le 0 ];then r13_newst="A$r13_now";else r13_newst="P$r13_now";bit=0;r13_left=$r13_sus;fi;;
                esac
            elif [ "$bit" = 0 ];then
                case "$r13_st" in
                    A) if [ "$r13_rel" -le 0 ];then r13_newst=;bit=0;else r13_newst="R$r13_now";bit=1;r13_left=$r13_rel;fi;;
                    P) r13_newst=;bit=0;;
                    R) if [ $((r13_now-r13_stamp)) -ge "$r13_rel" ];then r13_newst=;bit=0;else r13_newst="R$r13_stamp";bit=1;r13_left=$((r13_stamp+r13_rel-r13_now));fi;;
                    *) r13_newst=;bit=0;;
                esac
            else
                case "$r13_st" in A|P|R) r13_newst="$r13_st$r13_stamp";; *) r13_newst=;; esac
                bit=x
            fi
            [ -n "$r13_newst" ] && next12="$next12 $pos12:$r13_newst"
            if [ "$r13_left" -gt 0 ] && { [ "${window_left:-0}" -le 0 ] || [ "$r13_left" -lt "$window_left" ]; };then window_left=$r13_left;fi
        fi
        stack="$bit$stack"
    done
    [ "${#stack}" = 1 ] || return 2
    nested_hit=$stack delays12=$next12
}
# nested_read：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
nested_read(){
    nested_hit=0
    if [ "${wake_reason:-}" = CONFIG ];then delays12=;fi
    [ -e "$DATA_DIR/nested.v1" ] || return 0
    IFS= read -r expression < "$DATA_DIR/nested.v1" || { nested_hit=invalid;return 2; }
    case "$expression" in off)return 0;;"")nested_hit=invalid;return 2;;*[!a-z0-9_@,:,\ ]*)nested_hit=invalid;return 2;;esac
    nested_eval $expression
}
nested_cmd(){
    case "$1" in
    nested-get) if [ -s "$DATA_DIR/nested.v1" ];then cat "$DATA_DIR/nested.v1";else echo off;fi;;
    nested-set)
        shift
        if [ "$#" != 1 ] || [ "$1" != off ];then validating10=1 nested_eval "$@" || return 2;fi
        suite_write "$DATA_DIR/nested.v1" "$@" && echo OK;;
    nested-test)
        shift;[ "$#" -gt 5 ] || return 2
        if [ "$1$2$3$4$5" != ----- ];then group_valid 1 all no "$1" "$2" "$3" "$4" "$5" || return 2;fi
        gp=$1 gt=$2 gs=$3 link=$4 gv=$5
        if [ "$gt" != - ];then gt=$((gt*10));fi
        shift 5;nested_eval "$@" || return 2
        echo "$nested_hit";;
    esac
}
# combined_check：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
combined_check(){
    group_hit=0 nested_hit=0
    if [ ! -s "$DATA_DIR/groups.v1" ];then
        if [ ! -e "$DATA_DIR/nested.v1" ];then delays12=;return 0;fi
        if ! IFS= read -r nrow < "$DATA_DIR/nested.v1";then nested_hit=invalid;return 0;fi
        if [ "$nrow" = off ];then delays12=;return 0;fi
        case "$nrow" in *[!a-z0-9_@,:,\ ]*)nested_hit=invalid;return 0;;esac
        case "$nrow" in *p[0-9]*|*t[0-9]*|*charging*|*wireless*)group_sensors;;esac
        if [ "${wake_reason:-}" = CONFIG ];then delays12=;fi
        nested_eval $nrow || :
        return 0
    fi
    group_sensors
    group_eval
    nested_read || :
}
