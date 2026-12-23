# SPDX-License-Identifier: MIT
# 规则和会话都是数据，不作为 shell 脚本执行。计时取开机秒数，时段取本地时间。
RULES="$DATA_DIR/automation.v1"
SESSION_FILE="$STATE_DIR/connection.v1"
DECISION="$STATE_DIR/decision.v1"

ticks() {
    if read -r up rest < /proc/uptime; then echo "${up%%.*}"; else date +%s; fi
}

valid_clock() {
    case "$1" in [01][0-9]:[0-5][0-9]|2[0-3]:[0-5][0-9]) return 0;; *) return 1;; esac
}

valid_rules() {
    case "$#" in
        4) ;;
        8)
            case "$5" in 0|[1-9]|[1-9][0-9]) ;; *) return 1;; esac
            case "$6" in 0|1) ;; *) return 1;; esac
            case "$7" in all|weekday|weekend) ;; *) return 1;; esac
            case "$8" in any|both) ;; *) return 1;; esac;;
        *) return 1;;
    esac
    case "$1" in 0|[1-9]|[1-9][0-9]|[1-9][0-9][0-9]) [ "$1" -le 300 ] || return 1;; *) return 1;; esac
    case "$2" in 0|1) ;; *) return 1;; esac
    [ "$3:$4" = '-:-' ] || { valid_clock "$3" && valid_clock "$4" && [ "$3" != "$4" ]; }
}

read_rules() {
    low=0 full=0 days=all logic=any
    if [ -r "$RULES" ]; then
        read -r delay data_only qs qe low full days logic < "$RULES" || :
        logic=${logic%"${CR:-}"}
        qe=${qe%"${CR:-$(printf '\r')}"}
        if valid_rules "$delay" "$data_only" "$qs" "$qe" "$low" "$full" "$days" "$logic"; then return 0; fi
        low=0 full=0 days=all logic=any
        if valid_rules "$delay" "$data_only" "$qs" "$qe"; then return 0; fi
    fi
    delay=0 data_only=0 qs=- qe=-
}

quiet_now() {
    [ "$qs" != - ] || return 1
    # 固定宽度并加前缀，避免 08、09 被当成八进制。
    start=1${qs%:*}${qs#*:} end=1${qe%:*}${qe#*:} current=1${1%:*}${1#*:}
    if [ "$start" -lt "$end" ]; then [ "$current" -ge "$start" ] && [ "$current" -lt "$end" ]
    else [ "$current" -ge "$start" ] || [ "$current" -lt "$end" ]; fi
}

link_type() {
    # PD / 快充协议本身不能证明数据通道存在。优先确认 USB 设备枚举。
    for node in /sys/class/udc/*/state /sys/class/android_usb/android0/state; do
        [ -r "$node" ] && read -r mode < "$node" || continue
        case "$mode" in configured|CONFIGURED|addressed) echo data; return;; esac
    done
    for node in "$USB_SYSFS_ROOT/usb/real_type" "$USB_SYSFS_ROOT/usb/usb_type"; do
        [ -r "$node" ] && read -r mode < "$node" || continue
        case "$mode" in *'[SDP]'*|*'[CDP]'*|USB_SDP|USB_CDP|SDP|CDP) echo data; return;;
            *'[DCP]'*|DCP|USB_DCP) echo charger; return;; esac
    done
    echo unknown
}

read_session() {
    session=none until_tick=0
    [ -r "$SESSION_FILE" ] || return 0
    read -r owner kind deadline < "$SESSION_FILE" || return 0
    [ "$owner" = "$1" ] || return 0
    case "$deadline" in ''|*[!0-9]*) return 0;; esac
    case "$kind" in pause|stop|plug|timer|expired) session=$kind until_tick=$deadline;; esac
}

save_session() {
    (umask 077; printf '%s %s %s\n' "$1" "$2" "$3" > "$SESSION_FILE.$$" && mv -f "$SESSION_FILE.$$" "$SESSION_FILE")
}

# 只计算期望值，不执行系统操作。锁屏、应用、定时和超时优先于临时开启。
extra_stop() {
    power_hit=0 day_hit=0
    if [ "${low:-0}" != 0 ] || [ "${full:-0}" = 1 ]; then
        pct=
        if [ -r "$USB_SYSFS_ROOT/battery/capacity" ]; then read -r pct < "$USB_SYSFS_ROOT/battery/capacity" || :; fi
        case "$pct" in
            0|[1-9]|[1-9][0-9]|100)
                if [ "$low" -gt 0 ] && [ "$pct" -le "$low" ]; then power_hit=1; fi
                if [ "$full" = 1 ] && [ "$pct" = 100 ]; then power_hit=1; fi;;
            *) reason=battery_unknown; return 0;;
        esac
    fi
    if [ "${days:-all}" != all ]; then
        weekday_no=$(date +%u)
        if [ -s "$DATA_DIR/calendar.v1" ];then
            today_key=$(date +%Y%m%d)
            while read -r special_date special_mode; do
                if [ "$special_date" = "$today_key" ];then
                    case "$special_mode" in rest) weekday_no=7;; work) weekday_no=1;; esac
                fi
            done < "$DATA_DIR/calendar.v1"
        fi
        case "$days:$weekday_no" in weekday:[1-5]|weekend:[67]) ;; *) day_hit=1;; esac
    fi
    if [ "${logic:-any}" = both ] && [ "$days" != all ] && { [ "$low" != 0 ] || [ "$full" = 1 ]; }; then
        [ "$power_hit$day_hit" = 11 ] || return 1
        reason=combined
    elif [ "$power_hit" = 1 ]; then reason=battery
    elif [ "$day_hit" = 1 ]; then reason=calendar
    else return 1; fi
    return 0
}

decide() {
    reason=idle target=keep due=0
    if [ "$locked" = 1 ]; then reason=locked target=0
    elif [ "$guard" = 1 ]; then reason=guard target=0
    elif [ "$qs" != - ] && quiet_now "${clock:-$(date +%H:%M)}"; then reason=quiet target=0
    elif [ "$timeout_done" = 1 ]; then reason=timeout target=0
    elif [ -n "${context_reason:-}" ]; then reason=$context_reason target=0
    elif extra_stop; then target=0
    elif [ "$usb" != 1 ]; then
        if [ "$delay_pending" = 1 ]; then reason=disconnect_wait due=$((unplug_since + UNPLUG_DELAY))
        elif [ "$UNPLUG_ADB_OFF" = 开启 ] || [ "$session" = timer ] || [ "$session" = plug ]; then reason=unplug target=0; fi
    elif [ "$session" = stop ] || [ "$session" = expired ]; then reason=$session target=0
    elif [ "$session" = pause ]; then reason=pause
    elif [ "$data_only" = 1 ] && [ "$link" != data ]; then reason=filtered target=0
    elif [ "$now" -lt $((plug_since + delay)) ]; then reason=delay target=0 due=$((plug_since + delay))
    elif [ "$session" = timer ] || [ "$session" = plug ]; then reason=temporary target=1 due=$until_tick
    elif [ "$PLUG_ADB_ON" = 开启 ]; then reason=connected target=1; fi
    if [ "$usb" = 1 ] && [ "$ADB_TIMEOUT" -gt 0 ] && [ "$target" = 1 ]; then
        cutoff=$((plug_since + ADB_TIMEOUT * 60))
        if [ "$due" = 0 ] || [ "$cutoff" -lt "$due" ]; then due=$cutoff; fi
    fi
}

policy_status() {
    read_rules
    printf 'LOW=%s\nFULL=%s\nDAYS=%s\nLOGIC=%s\n' "$low" "$full" "$days" "$logic"
    printf 'DELAY=%s\nDATA_ONLY=%s\nQUIET_START=%s\nQUIET_END=%s\n' "$delay" "$data_only" "$qs" "$qe"
    [ "${alive:-1}" = 1 ] && [ -r "$DECISION" ] && [ -r "$WATCHER_PID_FILE" ] || return 0
    read -r daemon < "$WATCHER_PID_FILE" || return 0
    IFS= read -r line_now < "$DECISION" || return 0
    read -r pid why want due_tick cable kind stamp decided_usb verify <<EOF
$line_now
EOF
    # 读取系统设置期间发生插拔或后台决策更替时，不返回跨轮次的规则。
    if [ "${snapshot_check:-0}" = 1 ] && { [ "$line_before" != "$line_now" ] || [ "$decided_usb" != "$usb" ]; }; then
        echo PENDING=1
        return 0
    fi
    [ "$daemon" = "$pid" ] || return 0
    case "$due_tick" in ''|*[!0-9]*) return 0;; esac
    printf 'VERIFY=%s\n' "${verify:-unknown}"
    remain=$((due_tick - $(ticks))); [ "$remain" -gt 0 ] || remain=0
    printf 'REASON=%s\nTARGET=%s\nREMAIN=%s\nLINK=%s\nSESSION=%s\nCHANGED=%s\n' "$why" "$want" "$remain" "$cable" "$kind" "$stamp"
}

policy_cmd() {
    case "$1" in
        policy-set)
            shift
            if [ "$#" = 4 ]; then set -- "$@" 0 0 all any; fi
            valid_rules "$@" || return 2
            (umask 077; printf '%s %s %s %s %s %s %s %s\n' "$@" > "$RULES.$$" && mv -f "$RULES.$$" "$RULES") || return 1
            echo POLICY=1;;
        policy-status) policy_status;;
        session)
            if force_active; then echo '请先解除强制关闭' >&2;return 1;fi
            watcher_needed && watcher_alive 0 && [ "$(usb_state)" = 1 ] && read -r daemon < "$WATCHER_PID_FILE" || return 1
            read_session "$daemon"
            deadline=0
            case "$2" in
                pause) case "$session" in timer|plug) return 2;; esac; kind=pause;;
                resume) kind=none;;
                stop|plug) kind=$2;;
                ''|0*|*[!0-9]*) return 2;;
                *) [ "${#2}" -le 4 ] && [ "$2" -le 1440 ] || return 2
                   kind=timer deadline=$(($(ticks) + $2 * 60));;
            esac
            save_session "$daemon" "$kind" "$deadline" || return 1
            echo "REQUEST=$kind";;
        *) return 2;;
    esac
}

ENV_FILE="$DATA_DIR/context.v1"
env_valid() {
    [ "$#" = 5 ] || return 1
    case "$1" in -) ;; ''|*[!0-9a-f]*) return 1;; *) [ "${#1}" -le 64 ] && [ "$((${#1} % 2))" = 0 ] || return 1;; esac
    case "$2" in -) ;; *[!0-9A-F:]*) return 1;; *) printf '%s\n' "$2" | grep -Eq '^([0-9A-F]{2}:){5}[0-9A-F]{2}$' || return 1;; esac
    case "$3" in all|any) ;; *) return 1;; esac
    case "$4" in 0|15|30|60|120|300|600) ;; *) return 1;; esac
    case "$5" in 0|1) return 0;; *) return 1;; esac
}
read_env() {
    net=- radio=- combine=all idle_sec=0 stats_on=0
    if [ -f "$ENV_FILE" ]; then
        if ! read -r net radio combine idle_sec stats_on < "$ENV_FILE" || ! env_valid "$net" "$radio" "$combine" "$idle_sec" "$stats_on"; then
            net=invalid radio=- combine=all idle_sec=0 stats_on=0
        fi
    fi
}
wifi_id() {
    ss=$(cmd wifi status 2>/dev/null | sed -n 's/.*SSID: "\(.*\)", BSSID:.*/\1/p' | head -n1)
    case "$ss" in ''|'<unknown ssid>') return 1;; esac
    printf '%s' "$ss" | od -An -tx1 | tr -d ' \n'
}
bt_present() {
    dumpsys bluetooth_manager 2>/dev/null | awk -v addr="$radio" '
    {line=toupper($0)}
    /[0-9][0-9]:[0-9][0-9]:[0-9][0-9][.]/ {next}
    index(line,addr) && line !~ /DISCONNECTED|BONDED|PREV|OLDSTATE|HISTORY|TRANSITION/ &&
     (line ~ /STATE[ :=]+(STATE_)?CONNECTED([^A-Z]|$)/ || line ~ /^[[:space:]]*CONNECTED[ :]/) {found=1}
    END {exit !found}'
}
context_stop() {
    if [ "$net" = invalid ]; then reason=invalid_rules; return 0; fi
    if [ "$idle_sec" != 0 ]; then
        wake_state=$(dumpsys power 2>/dev/null | sed -n 's/.*mWakefulness=\([A-Za-z]*\).*/\1/p' | head -n1)
        case "$wake_state" in
            Awake) dark_at=;;
            Asleep|Dozing|Dreaming) dark_at=${dark_at:-$now}
                if [ $((now-dark_at)) -ge "$idle_sec" ]; then reason=screen_off;return 0;fi;;
            *) reason=screen_unknown;return 0;;
        esac
    else dark_at=;fi
    if [ "$net" = - ] && [ "$radio" = - ]; then ctx_sig=;return 1; fi
    if [ "${ctx_sig:-}" != "$net/$radio/$combine" ] || [ "$now" -ge "${ctx_next:-0}" ]; then
        ctx_sig="$net/$radio/$combine";ctx_next=$((now+6))
        ok_count=0;need_count=0
        if [ "$net" != - ]; then need_count=$((need_count+1));if [ "$(wifi_id)" = "$net" ]; then ok_count=$((ok_count+1));fi;fi
        if [ "$radio" != - ]; then need_count=$((need_count+1));if bt_present; then ok_count=$((ok_count+1));fi;fi
    fi
    if [ "$ok_count" = "$need_count" ] || { [ "$combine" = any ] && [ "$ok_count" -gt 0 ]; }; then return 1;fi
    reason=network;return 0
}
sample_stats() {
    if [ "$stats_on" != 1 ]; then last_sample=;return 0;fi
    [ "$now" -ge "${sample_next:-0}" ] || return 0
    sample_next=$((now+10))
    today=$(date +%Y%m%d)
    case "$today" in ????????) ;; *) return 1;; esac
    if [ "${sample_day:-}" != "$today" ]; then
        sample_day=$today;last_sample=
        find "$STATE_DIR" -maxdepth 1 \( -name 'day.????????' -o -name 'count.????????' \) -mtime +7 -type f -exec rm -f {} \; 2>/dev/null
    fi
    elapsed_sample=0
    if [ -n "${last_sample:-}" ]; then elapsed_sample=$((now-last_sample));fi
    last_sample=$now
    [ "$elapsed_sample" -le 25 ] || elapsed_sample=0
    active_adb=${sampled_adb:-$(adb_get)}
    live_sec=0 seen_sec=0
    dayfile="$STATE_DIR/day.$today"
    if [ -r "$dayfile" ];then read -r live_sec seen_sec < "$dayfile" || return 1;fi
    for v_sec in "$live_sec" "$seen_sec";do
        case "$v_sec" in ''|0?*|*[!0-9]*) return 1;;esac
        [ "${#v_sec}" -le 8 ] || return 1
    done
    case "$active_adb" in 1) live_sec=$((live_sec+elapsed_sample));;0) ;;*) return 0;;esac
    seen_sec=$((seen_sec+elapsed_sample))
    (umask 077;echo "$live_sec $seen_sec" > "$dayfile.$$" && mv -f "$dayfile.$$" "$dayfile")
}

# 仅在已确认的状态变化时计数，手动操作及重复回读不计入。
count_change() {
    [ "$stats_on" = 1 ] || return 0
    change_day=$(date +%Y%m%d)
    case "$change_day" in ''|*[!0-9]*) return 1;; esac
    counts="$STATE_DIR/count.$change_day"
    n_on=0 n_off=0 n_guard=0
    if [ -r "$counts" ]; then
        read -r n_on n_off n_guard < "$counts" || return 1
        for value in "$n_on" "$n_off" "$n_guard";do
            case "$value" in 0|[1-9]|[1-9][0-9]*) ;; *) return 1;;esac
            case "$value" in *[!0-9]*) return 1;;esac
            [ "${#value}" -le 8 ] || return 1
        done
    fi
    case "$1:$2:$target" in
        0:1:1) n_on=$((n_on+1));;
        1:0:0) n_off=$((n_off+1));;
    esac
    if [ "$guard" = 1 ] && [ "$prev_guard" != 1 ];then n_guard=$((n_guard+1));fi
    (umask 077;echo "$n_on $n_off $n_guard" > "$counts.$$" && mv -f "$counts.$$" "$counts")
}
