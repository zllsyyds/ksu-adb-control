# SPDX-FileCopyrightText: 2026 zllsyyds
# 场景与迁移
# 先按日期、时段和设备条件筛选场景。批量恢复时暂存目标配置，避免校验失败后只恢复了一半。
# SPDX-License-Identifier: MIT
SCENES="$DATA_DIR/scenes.v1"
ALERTS="$DATA_DIR/alerts.v1"
# scene_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
scene_valid(){
    [ "$#" = 10 ] || return 1
    case "$1" in 0|1);;*)return 1;;esac
    case "$2" in ''|*[!a-f0-9]*)return 1;;esac
    [ "${#2}" -le 144 ] && [ $((${#2}%2)) = 0 ] || return 1
    window_valid "$3" "$4" "$5" "$6" || return 1
    case "$7" in
        -) ;;
        20[0-9][0-9][01][0-9][0-3][0-9]) day13 "$7" 0 >/dev/null 2>&1 || return 1;;
        *) return 1;;
    esac
    case "$8" in -|[1-9]|[1-9][0-9]|100);;*)return 1;;esac
    case "$9" in -);;''|*[!0-9]*|0?*)return 1;;esac
    [ "${#9}" -le 6 ] || return 1
    case "${10}" in
        allow-*|deny-*)
            app_items=${10#*-}
            case "$app_items" in ''|-*|*-|*--*|*[!A-Za-z0-9_.-]*)return 1;;esac
            [ "${#10}" -le 256 ] ;;
        -)return 0;;
        ''|*[!A-Za-z0-9_.]*)return 1;;
        *)[ "${#10}" -le 160 ];;
    esac
}
# scene_conditions14：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
scene_conditions14(){
        sc_unknown=0
        if [ "$sc_low" != - ];then
            if [ "${sample_only14:-0}" != 1 ];then scene_probe=1;fi
            if [ -z "$sc_power" ];then
                sc_power=-
                if [ -r "$USB_SYSFS_ROOT/battery/capacity" ];then read -r sc_power < "$USB_SYSFS_ROOT/battery/capacity";fi
            fi
            case "$sc_power" in [0-9]|[1-9][0-9]|100)[ "$sc_power" -le "$sc_low" ] || return 1;;*)sc_unknown=1;;esac
        fi
        if [ "$sc_uid$sc_app" != -- ];then
            if [ "${sample_only14:-0}" != 1 ];then scene_probe=1;fi
            if [ -z "$sc_user" ];then
                sc_line=$(timeout 2 dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity=|mResumedActivity[:=]|ResumedActivity[:=]' | grep -E ' u[0-9]+ [A-Za-z0-9_.]+/' | head -n1)
                sc_user=- sc_pkg=-
                if [ -n "$sc_line" ];then
                    sc_pair=${sc_line#* u};sc_user=${sc_pair%% *};sc_pair=${sc_pair#* };sc_pkg=${sc_pair%%/*}
                fi
            fi
            if [ "$sc_user" = - ] || [ -z "$sc_pkg" ];then sc_unknown=1
            else
                [ "$sc_uid" = - ] || [ "$sc_uid" = "$sc_user" ] || return 1
                case "$sc_app" in
                    -) ;;
                    allow-*)case "-${sc_app#allow-}-" in *"-$sc_pkg-"*)return 1;;esac;;
                    deny-*)case "-${sc_app#deny-}-" in *"-$sc_pkg-"*);;*)return 1;;esac;;
                    *)[ "$sc_app" = "$sc_pkg" ] || return 1;;
                esac
            fi
        fi
        return 0
}
# scene_effective_day：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
scene_effective_day(){
    # Return the weekday after applying local holiday/adjusted-workday overrides.
    # $1=weekday (1-7), $2=date (YYYYMMDD, may be empty).
    _sed_wd=$1; _sed_date=$2
    if [ -n "$_sed_date" ];then
        for _sed_file in "$DATA_DIR/calendar.v1" "$DATA_DIR/calendar13.v1";do
            [ -r "$_sed_file" ] || continue
            while read -r _sed_d _sed_k;do
                [ "$_sed_d" = "$_sed_date" ] || continue
                case "$_sed_k" in
                    work) _sed_wd=1;;
                    rest|skip) _sed_wd=7;;
                esac
            done < "$_sed_file"
        done
    fi
    printf '%s' "$_sed_wd"
}
# scene_eval：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
scene_eval(){
    scene_hits= scene_missing= scene_n=0 scene_probe=0
    [ -s "$SCENES" ] || return 0
    sc_eff_today=$(scene_effective_day "$1" "${3:-}")
    sc_eff_prev=$((($1+5)%7+1))
    sc_prev_date=${3:-}
    if [ -n "${3:-}" ];then
        _sc_saved_date13=${date13:-}
        if day13 "$3" -1 >/dev/null 2>&1;then sc_prev_date=$date13;fi
        date13=${_sc_saved_date13:-}
        sc_eff_prev=$(scene_effective_day "$sc_eff_prev" "$sc_prev_date")
    fi
    sc_power= sc_user= sc_pkg= raw11= clock11=0
    if [ "${fixture11:-0}" = 1 ];then sc_user=$who11 sc_pkg=$pkg11 sc_power=$gp;fi
    timing_start11 "$1" "$2"
    new14=
    if [ "${wake_reason:-}" = CONFIG ] || [ "$clock11" != 1 ];then prior14=;fi
    while read -r sc_on sc_id sc_days sc_a sc_b sc_channel sc_date sc_low sc_uid sc_app;do
        scene_n=$((scene_n+1))
        if [ "$scene_n" -gt 24 ] || ! scene_valid "$sc_on" "$sc_id" "$sc_days" "$sc_a" "$sc_b" "$sc_channel" "$sc_date" "$sc_low" "$sc_uid" "$sc_app";then
            stop_usb=1;scene_hits=invalid;return
        fi
        [ "$sc_on" = 1 ] || continue
        timed11=0
        if [ "$clock11" = 1 ];then
            for item12 in $entries12;do
                case "$item12" in "$sc_id":*)aa11=${item12#*:};timed11=1;break;;esac
            done
        fi
        if [ "$timed11" = 1 ];then
            age11=0
            eligible14=0
            if [ "$sc_low$sc_uid$sc_app" = --- ];then eligible14=1
            elif [ "${collect14:-0}" = 1 ] && [ "$sc_channel" = usb ] && [ "$hasGrace12" = 1 ] && { [ "${fixture11:-0}" = 1 ] || [ "${usb:-0}" = 1 ]; };then
                sample_only14=1
                if scene_conditions14 && [ "$sc_unknown" = 0 ];then
                    new14="$new14 $sc_id"
                    case " $prior14 " in *" $sc_id "*)eligible14=1;;esac
                fi
                sample_only14=0
            fi
            if [ "$gap11" -gt 1 ] && [ "$eligible14" = 1 ] && [ "$sc_a" != "$sc_b" ];then
                elapsed11=$((($2-sc_b+1440)%1440))
                length11=$(((sc_b-sc_a+1440)%1440))
                wd11=$1
                wd11_eff=$sc_eff_today
                if [ $((elapsed11+length11)) -gt "$2" ];then wd11=$((($1+5)%7+1));wd11_eff=$sc_eff_prev;fi
                if [ $((elapsed11+length11)) -lt "$gap11" ] && [ $((length11*60)) -ge "$aa11" ];then
                    if [ "$sc_date" = - ];then
                        case "$sc_days" in *"$wd11_eff"*)age11=$((elapsed11+1));;esac
                    elif [ "$sc_date" = "$3" ] && [ "$sc_a" -lt "$sc_b" ] && [ "$2" -ge "$sc_b" ];then age11=$((elapsed11+1))
                    elif [ "$sc_a" -lt "$sc_b" ] && [ "$2" -lt "$sc_b" ] && day13 "$3" -1 && [ "$sc_date" = "$date13" ];then age11=$((elapsed11+1));fi
                fi
            fi
            bits11="$bits11 $sc_id:$sc_channel:$scene_n:$age11"
        fi
        # A confirmed unplug already enforces USB off. Never skip wireless conditions.
        if [ "${resting:-0}" = 1 ] && [ "$sc_channel" = usb ] && [ ! -s "$DATA_DIR/chains.v1" ] && [ "$timed11" = 0 ];then continue;fi
        # One-date windows are confined to that local day.
        if [ "$sc_date" != - ];then [ "$sc_date" = "$3" ] || continue;fi
        sc_day=$1
        sc_day_eff=$sc_eff_today
        if [ "$sc_a" -lt "$sc_b" ];then
            [ "$2" -ge "$sc_a" ] && [ "$2" -lt "$sc_b" ] || continue
        elif [ "$sc_a" -gt "$sc_b" ];then
            if [ "$2" -lt "$sc_b" ];then
                if [ "$sc_date" = - ];then sc_day=$(((sc_day+5)%7+1));sc_day_eff=$sc_eff_prev;fi
            elif [ "$2" -lt "$sc_a" ];then continue;fi
        fi
        if [ "$sc_date" = - ];then case "$sc_days" in *"$sc_day_eff"*) ;;*)continue;;esac;fi
        sample_only14=0;scene_conditions14 || continue
        if [ "$timed11" = 1 ] && [ "$sc_unknown" = 0 ];then raw11="$raw11 $sc_id";continue;fi
        if [ "$sc_unknown" = 1 ];then scene_missing="${scene_missing}$scene_n,";fi
        if [ "$sc_unknown" = 0 ];then active10="${active10:-} $sc_id";fi
        scene_hits="${scene_hits}$scene_n,"
        if [ "$sc_channel" != wifi ];then stop_usb=1;scene_usb=1;fi
        if [ "$sc_channel" != usb ];then stop_wifi=1;fi
    done < "$SCENES"
    prior14=$new14
    timing_finish11
}
# alert_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
alert_valid(){
    [ "$#" = 4 ] || return 1
    case "$1" in off|local|system);;*)return 1;;esac
    case "$2" in all|fault|usb);;*)return 1;;esac
    window_valid 1 "$3" "$4" usb
}
alert_send(){ (
    umask 077
    [ -s "$ALERTS" ] && read -r al_mode al_kind al_a al_b < "$ALERTS" || exit 0
    alert_valid "$al_mode" "$al_kind" "$al_a" "$al_b" || exit 0
    case "$al_mode:$al_kind:$1" in off:*|*:fault:usb|*:usb:fault)exit 0;;esac
    al_t=$(date '+%s %H %M')
    al_epoch=${al_t%% *}
    { tail -n 79 "${HIST29:-$STATE_DIR}/inbox" 2>/dev/null;echo "$al_epoch $1 $2"; } > "${HIST29:-$STATE_DIR}/inbox.$$" && mv -f "${HIST29:-$STATE_DIR}/inbox.$$" "${HIST29:-$STATE_DIR}/inbox"
    [ "$al_mode" = system ] || exit 0
    set -- $al_t "$2"
    al_m=$(((1$2-100)*60+1$3-100))
    if [ "$al_a" -lt "$al_b" ];then
        if [ "$al_m" -ge "$al_a" ] && [ "$al_m" -lt "$al_b" ];then exit 0;fi
    elif [ "$al_a" -gt "$al_b" ];then
        if [ "$al_m" -ge "$al_a" ] || [ "$al_m" -lt "$al_b" ];then exit 0;fi
    fi
    if [ -s "$STATE_DIR/alert.time" ] && read -r al_last < "$STATE_DIR/alert.time";then
        case "$al_last" in ''|*[!0-9]*|0?*)al_last=0;;esac
        if [ "$1" -ge "$al_last" ] && [ $(($1-al_last)) -lt 60 ];then exit 0;fi
    fi
    (umask 077;echo "$1" > "$STATE_DIR/alert.time.$$" && mv -f "$STATE_DIR/alert.time.$$" "$STATE_DIR/alert.time") || exit 0
    if command -v timeout >/dev/null && {
        timeout 2 cmd notification post -t 'ADB 智能控制' -c activity -a android.settings.APPLICATION_DEVELOPMENT_SETTINGS -- adb_control "$4" >/dev/null 2>&1 ||
        timeout 2 cmd notification post -t 'ADB 智能控制' adb_control "$4" >/dev/null 2>&1
    };then echo sent;else echo local;fi > "$STATE_DIR/alert.status"
); }
plus_cmd(){
    case "$1" in
    scenes-get) if [ -f "$SCENES" ];then cat "$SCENES";fi;;
    scenes-set) (
        shift;[ "$#" -le 240 ] || exit 2
        umask 077;tmp="$SCENES.$$";trap 'rm -f "$tmp"' EXIT
        : > "$tmp" || exit 1
        while [ "$#" -gt 0 ];do
            [ "$#" -ge 10 ] && scene_valid "$1" "$2" "$3" "$4" "$5" "$6" "$7" "$8" "$9" "${10}" || exit 2
            printf '%s %s %s %s %s %s %s %s %s %s\n' "$1" "$2" "$3" "$4" "$5" "$6" "$7" "$8" "$9" "${10}" >> "$tmp" || exit 1
            shift 10
        done
        mv -f "$tmp" "$SCENES" && notify_suite && echo OK
    );;
    scenes-test)
        window_valid "$2" "$3" 0 usb && [ "${#2}" = 1 ] || return 2
        case "$4" in 20[0-9][0-9][01][0-9][0-3][0-9]);;*)return 2;;esac
        window_eval "$2" "$3" "$4";scene_eval "$2" "$3" "$4"
        echo "USB=$stop_usb";echo "WIFI=$stop_wifi";echo "MATCH=${scene_hits:-0}";echo "UNKNOWN=${scene_missing:-0}";;
    alerts-get) if [ -s "$ALERTS" ];then cat "$ALERTS";else echo 'off all 0 0';fi;;
    alerts-set) shift;alert_valid "$@" || return 2;suite_write "$ALERTS" "$@" && echo OK;;
    inbox) if [ -s "$STATE_DIR/alert.status" ];then cat "$STATE_DIR/alert.status";fi
        if [ -s "${HIST29:-$STATE_DIR}/inbox" ];then tail -n 80 "${HIST29:-$STATE_DIR}/inbox";fi;;
    inbox-clear) rm -f "${HIST29:-$STATE_DIR}/inbox" "$STATE_DIR/alert.status" && echo OK;;
    alerts-test) alert_send usb 测试提醒;echo OK;;
    esac
}
# Parse each section with the normal validators in a private staging directory.
profile_apply(){ (
    set -f
    umask 077
    base=$DATA_DIR
    hold="$base/.profile.$$"
    mkdir "$hold" || exit 1
    trap 'rm -rf "$hold"' EXIT
    DATA_DIR=$hold SCENES="$hold/scenes.v1" SUITE="$hold/suite.v1" ALERTS="$hold/alerts.v1"
    notify_suite(){ :; }
    [ "$#" = 6 ] || [ "$#" = 7 ] || [ "$#" = 8 ] || [ "$#" = 9 ] || [ "$#" = 15 ] || [ "$#" = 16 ] || exit 2
    for row in "$2" "$3" "$4" "$5" "$6" "${7:-off}" "${8:-0}" "${9:-}";do
        case "$row" in *[!a-zA-Z0-9_.\ -]*)exit 2;;esac
    done
    suite_cmd suite-set $2 >/dev/null && suite_cmd windows-set $3 >/dev/null &&
        group_cmd groups-set $4 >/dev/null && plus_cmd scenes-set $5 >/dev/null &&
        plus_cmd alerts-set $6 >/dev/null || exit 2
    if [ "$#" -ge 9 ];then chain_store $9 >/dev/null || exit 2;fi
    if [ "$#" -ge 8 ];then limits_cmd limits-set $8 >/dev/null || exit 2;fi
    if [ "$#" -ge 7 ];then nested_cmd nested-set $7 >/dev/null || exit 2;fi
    if [ "$#" -ge 15 ];then
        for token10 in "${10}" "${11}" "${12}" "${13}" "${14}" "${15}";do
            case "$token10" in *[!a-zA-Z0-9_.:\ -]*)exit 2;;esac
        done
        cmd10 monitor-set ${10} >/dev/null && userstore10 ${11} >/dev/null || exit 2
        env_valid ${12} && valid_priority ${13} || exit 2
        case "${14}" in status|off|wifi-off|wireless|settings);;*)exit 2;;esac
        echo "${12}" > "$hold/context.v1" && echo "${13}" > "$hold/order.v1" && echo "${14}" > "$hold/shortcut.v1" || exit 1
        total10=0
        : > "$hold/calendar.v1" || exit 1
        for entry10 in ${15};do
            total10=$((total10+1));[ "$total10" -le 128 ] || exit 2
            case "$entry10" in 20[0-9][0-9][01][0-9][0-3][0-9]:rest|20[0-9][0-9][01][0-9][0-3][0-9]:work);;*)exit 2;;esac
            echo "${entry10%:*} ${entry10#*:}" >> "$hold/calendar.v1" || exit 1
        done
    fi
    if [ "$#" = 16 ];then timing_store11 ${16} >/dev/null || exit 2;fi
    if [ "$1" = profile-check ];then echo OK;exit 0;fi
    kinds='suite.v1 windows.v1 groups.v1 scenes.v1 alerts.v1'
    if [ "$#" -ge 9 ];then kinds="$kinds chains.v1";fi
    if [ "$#" -ge 8 ];then kinds="$kinds limits.v1";fi
    if [ "$#" -ge 7 ];then kinds="$kinds nested.v1";fi
    if [ "$#" -ge 15 ];then kinds="$kinds monitor.v1 users.v1 context.v1 order.v1 shortcut.v1 calendar.v1";fi
    if [ "$#" = 16 ];then kinds="$kinds timings.v1";fi
    mkdir "$hold/old" || exit 1
    for file in $kinds;do
        if [ -f "$base/$file" ];then cp "$base/$file" "$hold/old/$file" || exit 1;fi
    done
    for file in $kinds;do
        if [ -e "$hold/old/$file" ];then cmp -s "$base/$file" "$hold/old/$file" || exit 1
        else [ ! -e "$base/$file" ] || exit 1;fi
    done
    for file in $kinds;do
        if ! mv -f "$hold/$file" "$base/$file";then
            for restore in $kinds;do
                if [ -e "$hold/old/$restore" ];then mv -f "$hold/old/$restore" "$base/$restore";else rm -f "$base/$restore";fi
            done
            exit 1
        fi
    done
    echo OK
); }
# port_read：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
port_read(){
    echo "CABLE=$(usb_state)"
    for key in usb/online usb/real_type usb/voltage_now usb/current_now battery/current_now battery/voltage_now battery/temp battery/health battery/capacity wireless/online;do
        if [ -r "$USB_SYSFS_ROOT/$key" ];then
            reading=
            read -r reading < "$USB_SYSFS_ROOT/$key"
            printf '%s=%s\n' "$key" "$reading"
        fi
    done
    for key in /sys/class/typec/port*/power_role /sys/class/typec/port*/data_role /sys/class/udc/*/current_speed /sys/class/udc/*/state /sys/class/udc/*/maximum_speed;do
        if [ -r "$key" ];then read -r reading < "$key";printf '%s=%s\n' "$key" "$reading";fi
    done
    for key in /sys/bus/usb/devices/*/bInterfaceClass;do
        if [ -r "$key" ];then read -r reading < "$key";printf 'CLASS=%s\n' "$reading";fi
    done
}
stats_json(){
    {
        for stat_path in "$STATE_DIR"/day.???????? "$STATE_DIR"/count.????????;do
            [ -f "$stat_path" ] || continue
            if read -r line < "$stat_path";then printf '%s %s\n' "${stat_path##*/}" "$line";fi
        done
    } | awk '
      {split($1,p,"[.]");d=p[2];if(length(d)!=8||d~/[^0-9]/)next;
       for(i=2;i<=NF;i++)if($i~/[^0-9]/||length($i)>10)next;
       if(p[1]=="day"&&NF==3){live[d]=$2;seen[d]=$3;dates[d]=1}
       if(p[1]=="count"&&(NF==4||NF==5)){on[d]=$2;off[d]=$3;protect[d]=$4;fix[d]=$5;dates[d]=1}}
      END{printf "{\"version\":1,\"days\":{";sep="";
      for(d in dates){printf "%s\"%s\":{\"activeSeconds\":%.0f,\"observedSeconds\":%.0f,\"on\":%.0f,\"off\":%.0f,\"guard\":%.0f,\"corrections\":%.0f}",sep,d,live[d]+0,seen[d]+0,on[d]+0,off[d]+0,protect[d]+0,fix[d]+0;sep=","}print "}}"}'
}
