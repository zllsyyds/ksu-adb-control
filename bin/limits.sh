# SPDX-FileCopyrightText: 2026 zllsyyds
# 限制条件
# 评估环境和保护阈值。触发与恢复可以使用不同阈值，避免数值在边界附近反复开关。
# SPDX-License-Identifier: MIT
# No polling or state writes unless an option is explicitly enabled.
LIMIT_DEFAULT='0 0 0 0 0 0 0 0 0 0 0 0 0 0 0'
# limits_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
limits_valid(){
    [ "$#" = 15 ] || return 1
    for number in "$@";do case "$number" in ''|*[!0-9]*|0?*|????*)return 1;;esac;done
    if [ "$1$2" != 00 ];then [ "$1" -gt 0 ] && [ "$1" -lt "$2" ] && [ "$2" -le 100 ] || return 1;fi
    if [ "$3$4" != 00 ];then [ "$3" -le 60 ] && [ "$3" -gt "$4" ] && [ "$4" -ge 20 ] || return 1;fi
    for flag8 in "$5" "$6" "$7" "$8" "$9" "${10}" "${11}" "${12}";do case "$flag8" in 0|1);;*)return 1;;esac;done
    [ "${13}" -le 300 ] && [ "${14}" -le 3 ] && [ "${15}" -le 60 ]
}
# limits_read：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
limits_read(){
    limits_line=$LIMIT_DEFAULT
    if [ -e "$DATA_DIR/limits.v1" ];then
        IFS= read -r limits_line < "$DATA_DIR/limits.v1" || limits_line=invalid
    fi
    if [ "$limits_line" = "${last_limits:-unset}" ] && [ -n "${limits_error+x}" ];then return;fi
    last_limits=$limits_line
    limits_error=0 low_fence=0 hot_fence=0 release_after=0 probe_time=0 sys_hold= boot_ok=0
    case "$limits_line" in ''|*[!0-9\ ]*)limits_error=1;;*)limits_valid $limits_line || limits_error=1;;esac
    if [ "$limits_error" = 1 ];then limits_line=$LIMIT_DEFAULT;fi
    read -r min_bat resume_bat max_heat resume_heat unlock_guard saver_guard zen_guard health_guard water_guard dev_unplug report_on air_guard exit_delay once_mode cooldown8 <<EOF
$limits_line
EOF
}
limits_cmd(){
    case "$1" in
    limits-get) limits_read;echo "$limits_line";;
    limits-set) shift;limits_valid "$@" || return 2;suite_write "$DATA_DIR/limits.v1" "$@" && echo OK;;
    reports) if [ -s "${HIST29:-$STATE_DIR}/session.reports" ];then tail -n 40 "${HIST29:-$STATE_DIR}/session.reports";fi;;
    reports-clear) rm -f "${HIST29:-$STATE_DIR}/session.reports" && echo OK;;
    users-list) pm list users 2>/dev/null | sed -n 's/.*UserInfo{\([0-9][0-9]*\):.*/\1/p' | head -n 32;;
    esac
}
limits_sensors(){
    limit_block=
    if [ "$limits_error" = 1 ];then limit_block=invalid_rules;return;fi
    if [ "$min_bat" != 0 ];then
        pct8=
        if [ -r "$USB_SYSFS_ROOT/battery/capacity" ];then read -r pct8 < "$USB_SYSFS_ROOT/battery/capacity";fi
        case "$pct8" in 0|[1-9]|[1-9][0-9]|100)
            if [ "$pct8" -le "$min_bat" ];then low_fence=1
            elif [ "$pct8" -ge "$resume_bat" ];then low_fence=0;fi;;
            *)low_fence=1;;
        esac
        if [ "$low_fence" = 1 ];then limit_block=low_fence;fi
    fi
    if [ "$max_heat" != 0 ];then
        temp8=
        if [ -r "$USB_SYSFS_ROOT/battery/temp" ];then read -r temp8 < "$USB_SYSFS_ROOT/battery/temp";fi
        case "$temp8" in ''|0?*|*[!0-9]*|?????*)hot_fence=1;;*)
            if [ "$temp8" -ge $((max_heat*10)) ];then hot_fence=1
            elif [ "$temp8" -le $((resume_heat*10)) ];then hot_fence=0;fi;;
        esac
        if [ "$hot_fence" = 1 ];then limit_block=hot_fence;fi
    fi
    if [ "$health_guard" = 1 ];then
        health8=
        if [ -r "$USB_SYSFS_ROOT/battery/health" ];then read -r health8 < "$USB_SYSFS_ROOT/battery/health";fi
        case "$health8" in Good|good|GOOD);;*)limit_block=health_guard;;esac
    fi
    if [ "$water_guard" = 1 ];then
        water8=
        for node8 in usb/moisture_detected usb/moisture_detection_status usb/water_detected;do
            if [ -r "$USB_SYSFS_ROOT/$node8" ];then read -r water8 < "$USB_SYSFS_ROOT/$node8";break;fi
        done
        if [ "$water8" != 0 ];then limit_block=water_guard;fi
    fi
    if [ "$unlock_guard" = 1 ] && [ "$boot_ok" != 1 ];then
        case "$(getprop sys.user.0.ce_available 2>/dev/null)" in 1|true)boot_ok=1;;*)
            if [ "$(cmd user is-user-unlocked 0 2>/dev/null)" = true ];then boot_ok=1;else limit_block=initial_unlock;fi;;
        esac
    fi
    if [ "$zen_guard$saver_guard$air_guard" != 000 ];then
        if [ "$now" -ge "$probe_time" ] || [ "${wake_reason:-}" != timeout ];then
            probe_time=$((now+10));sys_hold=
            if [ "$saver_guard" = 1 ] && [ "$(settings_cmd get global low_power)" != 0 ];then sys_hold=saver_guard;fi
            if [ "$zen_guard" = 1 ] && [ "$(settings_cmd get global zen_mode)" != 0 ];then sys_hold=zen_guard;fi
            if [ "$air_guard" = 1 ] && [ "$(settings_cmd get global airplane_mode_on)" != 0 ];then sys_hold=air_guard;fi
        fi
        if [ -n "$sys_hold" ];then limit_block=$sys_hold;fi
    fi
}
# Only the normal automatic opening is subject to quotas. A close is never delayed.
limits_decide(){
    quota_key=
    mode_read 2>/dev/null
    case "$run_mode" in
        readonly|demo|manual|maintenance)
            [ "${r13_sandbox:-0}" = 1 ] || { release_after=0; return 0; };;
    esac
    if [ "$usb" = 0 ];then release_after=0;quota_plug=;fi
    if [ "$usb" = 1 ] || [ "$manual_on" = 1 ];then
        limits_sensors
        if [ -n "$limit_block" ] && [ "$locked$guard" = 00 ];then target=0;due=0;reason=$limit_block;fi
    fi
    if [ "$guard" = 1 ];then release_after=0
    elif [ "$prev_guard" = 1 ] && [ "$exit_delay" -gt 0 ] && [ "$usb" = 1 ];then release_after=$((now+exit_delay));fi
    if [ "$target" = 1 ] && [ "$now" -lt "$release_after" ];then target=0;reason=guard_wait;due=$release_after;fi
    if [ "$reason" != connected ] || [ "$target" != 1 ];then return;fi
    case "$once_mode" in
        1)quota_key="plug.$$.$plug_since";;
        2)quota_key="day.$(date +%Y%m%d)";;
        3)quota_key="boot.$(boot_token)";;
    esac
    if [ "$once_mode" != 0 ] && [ "$quota_key" != "${quota_plug:-}" ];then
        last_key=
        if [ -r "$STATE_DIR/open.$once_mode" ];then read -r last_key < "$STATE_DIR/open.$once_mode";fi
        if [ "$last_key" = "$quota_key" ];then target=keep;reason=quota;due=0;return;fi
    fi
    if [ "${last_auto8:-0}" -gt 0 ] && [ "$now" -lt $((last_auto8+cooldown8)) ] && [ "${prev_target8:-keep}" != 1 ];then
        target=keep;reason=cooldown;due=$((last_auto8+cooldown8))
    fi
}
limits_finish(){
    if [ "$reason" = connected ] && [ "$target" = 1 ] && [ "$actual_after" = 1 ] && [ "$prior8" = 0 ];then
        last_auto8=$now
        if [ -n "$quota_key" ];then
            quota_plug=$quota_key
            (umask 077;echo "$quota_key" > "$STATE_DIR/open.$once_mode.tmp" && mv -f "$STATE_DIR/open.$once_mode.tmp" "$STATE_DIR/open.$once_mode")
        fi
    elif [ "$target" != 1 ];then quota_plug=;fi
    prev_target8=$target
    if [ "$report_on" = 1 ];then
        if [ "$usb" = 1 ] && [ -z "${report_start:-}" ];then
            report_start=$now report_epoch=$(date +%s) report_live=0 report_tick=$now report_last=$actual_after report_errors=0 report_changes=0
        fi
        if [ -n "${report_start:-}" ];then
            if [ "$report_last" = 1 ];then report_live=$((report_live+now-report_tick));fi
            if [ "$verify" = failed ];then report_errors=$((report_errors+1));fi
            if [ "$actual_after" != "$report_last" ];then report_changes=$((report_changes+1));fi
            report_tick=$now report_last=$actual_after
            if [ "$usb" = 0 ];then
                (umask 077;{ tail -n 39 "${HIST29:-$STATE_DIR}/session.reports" 2>/dev/null;echo "$report_epoch $((now-report_start)) $report_live $report_changes $report_errors"; } > "${HIST29:-$STATE_DIR}/reports.$$" && mv -f "${HIST29:-$STATE_DIR}/reports.$$" "${HIST29:-$STATE_DIR}/session.reports")
                if [ "${last_detach8:-0}" -gt 0 ] && [ $((now-last_detach8)) -le 30 ];then detach8=$((detach8+1));else detach8=1;fi
                last_detach8=$now
                if [ "$detach8" = 3 ];then alert_send fault 三十秒内频繁断连;fi
                report_start=
            fi
        fi
    else report_start=;fi
    # 本次拔线若选择了延迟关闭，等实际回读为关闭后再处理一次。
    # 重新插线、取消规则或延迟结束后均不保留旧请求。
    if [ "$dev_unplug" != 1 ] || [ "$usb" != 0 ];then
        dev_pending=0
    elif [ "$prev_usb" = 1 ];then
        dev_pending=1
    fi
    if [ "${dev_pending:-0}" = 1 ] && [ "${delay_pending:-0}" != 1 ];then
        # 只跟随本次关闭已有的有限重试，不额外轮询。
        if [ "$actual_after" != 0 ] && [ "$target" = 0 ] && [ "${verify:-}" = retry ];then return 0;fi
        dev_pending=0
        [ "$actual_after" = 0 ] || return 0
        if wireless_clear && [ "$(usb_state)" = 0 ] && [ "$(dev_get)" = 1 ];then
            set_dev 0
            global_log DEVICE "unplug dev=$(dev_get)"
        else global_log DEVICE 'skip dev close: wireless, state or replug';fi
    fi
}

# On-demand only. Never connect to a port or collect peer addresses.
# local_check：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
local_check(){
    echo "VERSION=$(sed -n 's/^version=//p' "$MODDIR/module.prop" | head -n1)"
    echo "FREE_KB=$(df -k "$DATA_DIR" 2>/dev/null | awk 'END{print $(NF-2)}')"
    echo "MODULE_PATH=$MODDIR"
    if [ -s "$STATE_DIR/reader.v1" ];then echo READER=cmd;else echo READER=settings;fi
    echo "BOOT=$(getprop sys.boot_completed)"
    echo "DEBUGGABLE=$(getprop ro.debuggable)"
    echo "SECURE=$(getprop ro.adb.secure)"
    echo "USB=$(usb_state)"
    echo "ADB=$(adb_get)"
    echo "WIFI=$(settings_cmd get global adb_wifi_enabled)"
    echo "DEV=$(dev_get)"
    echo "ADB_SERVICE=$(getprop init.svc.adbd)"
    echo "MODE=$(getprop sys.usb.state)"
    echo "DEFAULT_MODE=$(getprop persist.sys.usb.config)"
    echo "TCP=$(getprop service.adb.tcp.port)"
    echo "TLS=$(getprop service.adb.tls.port)"
    echo "PERSIST_TCP=$(getprop persist.adb.tcp.port)"
    moisture_found=0
        for p8 in usb/moisture_detected usb/moisture_detection_status usb/water_detected;do
            if [ -r "$USB_SYSFS_ROOT/$p8" ];then moisture_found=1;break;fi
        done
    echo "WATER_SUPPORTED=$moisture_found"
    if [ -r "$DECISION" ];then
        read -r pid8 reason8 target8 due8 link8 sess8 stamp8 usb8 verify8 < "$DECISION"
        echo "LAST_RULE=$reason8";echo "VERIFY=$verify8"
    fi
    if [ -r "$STATE_DIR/trace" ];then cat "$STATE_DIR/trace";fi
    return 0
}
