#!/system/bin/sh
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
#   ctl.sh finish-download NAME [EXPECTED_SIZE]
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
    case "$cmd" in status|panel-status|health|events|adb-off|wifi-off|force-release|global-log|global-clear|export-logs) ;; *) exit 1;; esac
fi

# 将配置键写入 config.prop；已存在则替换，不存在则追加。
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
sync_watcher() {
    load_config
    if watcher_needed; then
        if ! watcher_alive; then
            start_watcher
        fi
    else
        stop_watcher
    fi
}

# 将任意文本转义为可放入 JSON 双引号字符串的内容。
json_escape() {
    printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g' | tr '\n' ' '
}

# 只记录固定操作名，不记录包名、授权、公钥、网络名称或备份内容。
case "$cmd" in
    adb-on|adb-off|adb-toggle|adb-force-off|force-release|dev-on|dev-off|wifi-off|restart-watcher|session|apply|toggle|set-apps|set-usb-mode|set-unplug-delay|set-timeout|policy-set|env-set|calendar-set|import-config|reset-config|shortcut-set|restore-usb-mode|export-logs)
        global_log CTL "request=$cmd";;
esac
case "$cmd" in
    global-log)
        for gl in "$GLOBAL_LOG.1" "$GLOBAL_LOG"; do
            if [ -r "$gl" ]; then cat "$gl"; fi
        done | tail -n 250
        ;;
    global-clear)
        rm -f "$GLOBAL_LOG" "$GLOBAL_LOG.1" "$STATE_DIR/mismatch.v1" || exit 1
        echo OK;;
    adb-force-off) force_close || exit 1;;
    force-release)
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
    auth-ids)
        # 只输出公钥首字段的 SHA-256 短标识，不输出用户名、主机名或公钥。
        [ -r /data/misc/adb/adb_keys ] && command -v sha256sum >/dev/null 2>&1 || { echo unknown; exit 0; }
        while read -r pub discarded || [ -n "$pub" ];do
            case "$pub" in ''|*[!a-zA-Z0-9+/=]*) continue;;esac
            printf '%s' "$pub" | sha256sum | cut -c1-16
        done < /data/misc/adb/adb_keys | sort -u;;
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
            read -r a b c < "$f" || continue
            echo "${f##*.} $a $b $c"
        done
        exit 0;;
    time-clear) rm -f "$STATE_DIR"/day.???????? "$STATE_DIR"/count.????????;;
    auth-count)
        if [ -r /data/misc/adb/adb_keys ];then awk 'NF {n++} END{print n+0}' /data/misc/adb/adb_keys;else echo unknown;fi;;
    dev-settings)
        result=$(am start -a android.settings.APPLICATION_DEVELOPMENT_SETTINGS 2>&1) || exit 1
        case "$result" in *Error*|*Exception*|*unable*) exit 1;;esac
        echo OK;;
    wifi-off)
        settings_cmd put global adb_wifi_enabled 0 || exit 1
        [ "$(settings_cmd get global adb_wifi_enabled)" = 0 ] || exit 1
        echo OK;;
    health|events|events-clear|events-export) health_cmd "$@"; exit $?;;
    policy-status|policy-set|session) policy_cmd "$@"; exit $?;;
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
            printf '{"module":"disable_adb_inte","usb":%s,"adb":%s,"forced":%s,"dev":%s,"watcher":%s,"watcher_needed":%s,"inte":%s,"locked":%s,"usbfuncs":"%s","usbmode":"%s","usbmethod":"%s","config":{"auto_switch":"%s","plug_adb_on":"%s","unplug_adb_off":"%s","app_guard":"%s","app_guard_mode":"%s","app_guard_usb_mode":"%s","usb_mode":"%s","restore_usb_mode":"%s","lock_close_adb":"%s","adb_timeout":"%s","plug_keep_awake":"%s","unplug_delay":"%s","boot_unload_inte":"%s","unload_modules":"%s","boot_close_adb":"%s","boot_close_dev":"%s"}}\n' \
                "$usb" "$adb_json" "$forced" "$dev_json" "$alive" "$needed" "$inte" "$locked_json" \
                "$(json_escape "$usbfuncs")" "$(json_escape "$USB_MODE")" "$(json_escape "$usbmethod")" \
                "$(json_escape "$AUTO_SWITCH")" "$(json_escape "$PLUG_ADB_ON")" "$(json_escape "$UNPLUG_ADB_OFF")" \
                "$(json_escape "$APP_GUARD")" "$(json_escape "$APP_GUARD_MODE")" "$(json_escape "$APP_GUARD_USB_MODE")" \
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
        echo "USBFUNCS=$(usb_functions_get)"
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
        tmp="$STATE_DIR/import.tmp"
        cat > "$tmp" || { echo "write failed" >&2; exit 1; }
        sz=$(wc -c < "$tmp" 2>/dev/null | tr -d ' ')
        if [ -z "$sz" ] || [ "$sz" -gt 262144 ]; then
            rm -f "$tmp"
            echo "invalid import size" >&2
            exit 1
        fi
        imported=0
        rejected=0
        while IFS= read -r line || [ -n "$line" ]; do
            line=$(printf '%s' "$line" | tr -d '\r')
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
                    for m in $norm; do
                        case "$m" in ''|*[!A-Za-z0-9_-]*) vok=0; break ;; esac
                        out="${out:+$out }$m"
                    done
                    if [ "$vok" = "1" ] && [ -n "$out" ]; then val="$out"; ok=1; fi ;;
            esac
            if [ "$ok" != "1" ]; then
                rejected=$((rejected+1))
                continue
            fi
            if [ "$key" = "UNLOAD_MODULES" ]; then
                if [ -r "$CONFIG" ] && grep -q '^UNLOAD_MODULES=' "$CONFIG" 2>/dev/null; then
                    sed -i "s|^UNLOAD_MODULES=.*|UNLOAD_MODULES=\"${val}\"|" "$CONFIG"
                else
                    printf '\nUNLOAD_MODULES="%s"\n' "$val" >> "$CONFIG"
                fi
            else
                write_config_key "$key" "$val"
            fi
            imported=$((imported+1))
        done < "$tmp"
        rm -f "$tmp"
        sync_watcher
        echo "IMPORTED=$imported REJECTED=$rejected"
        ;;

    reset-config)
        # 恢复默认配置：恢复系统常亮/原始 USB 模式，重置 config.prop 与 applist.txt。
        stay_awake_restore
        rm -f "$DATA_DIR/shortcut.v1" "$DATA_DIR/calendar.v1" "$ENV_FILE" "$RULES" "$SESSION_FILE" "$DECISION" || exit 1
        usb_restore_mode
        if [ -f "$MODDIR/config.prop" ]; then
            cp "$MODDIR/config.prop" "$CONFIG" 2>/dev/null || true
            chmod 644 "$CONFIG" 2>/dev/null || true
        else
            rm -f "$CONFIG" 2>/dev/null || true
        fi
        : > "$APP_LIST_FILE" 2>/dev/null || true
        rm -f "$USB_METHOD_FILE" "$USB_PREV_FILE" "$STAY_ON_PREV_FILE" 2>/dev/null || true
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
        chmod 644 "$APP_LIST_FILE" 2>/dev/null || true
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
        # 合并完成：把 STATE_DIR 下的 .part 复制到用户可见下载目录，
        # 校验期望字节数，成功后清理临时分块文件。
        name="${2:-}"
        expected="${3:-}"
        case "$name" in
            ''|*[!A-Za-z0-9._-]*|.*) echo "invalid filename" >&2; exit 2 ;;
        esac
        case "$name" in
            *.zip) ;;
            *) echo "invalid filename: only .zip" >&2; exit 2 ;;
        esac
        part="$STATE_DIR/download-$name.part"
        if [ ! -f "$part" ]; then
            echo "missing download data" >&2
            exit 1
        fi
        dir=$(export_dir)
        mkdir -p "$dir" 2>/dev/null || true
        final="$dir/$name"
        if ! cp "$part" "$final" 2>/dev/null; then
            if ! cat "$part" > "$final" 2>/dev/null; then
                dir=/data/local/tmp
                final="$dir/$name"
                if ! cat "$part" > "$final" 2>/dev/null; then
                    echo "write failed" >&2
                    exit 1
                fi
            fi
        fi
        if [ -n "$expected" ]; then
            case "$expected" in
                *[!0-9]*) echo "invalid expected size" >&2; rm -f "$final"; exit 2 ;;
            esac
            size=$(wc -c < "$final" 2>/dev/null | tr -d ' ')
            if [ "$size" != "$expected" ]; then
                rm -f "$final"
                echo "size mismatch: $size != $expected" >&2
                exit 1
            fi
        fi
        chmod 644 "$final" 2>/dev/null || true
        rm -f "$part" 2>/dev/null
        echo "DOWNLOAD=$final"
        ;;

    adb-on|adb-off|adb-toggle)
        case "$cmd" in
            adb-on) requested=1;;
            adb-off) requested=0;;
            adb-toggle) case "$(adb_get)" in 1) requested=0;; 0) requested=1;; *) exit 1;; esac;;
        esac
        if [ "$requested" = 1 ] && force_active; then echo '请先解除强制关闭' >&2;exit 1;fi
        if [ "$requested" = 1 ] && watcher_needed; then
            read_rules
            read_env
            now=$(ticks)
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
                case "$session" in timer|plug) save_session "$daemon" stop 0;; esac
            fi
        fi
        if [ "$requested" = 1 ];then
            printf '%s %s\n' "$$" "$(ticks)" > "$STATE_DIR/pending.$$" && mv -f "$STATE_DIR/pending.$$" "$STATE_DIR/manual.pending"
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
        echo 'v1.4: policy-status | policy-set DELAY DATA_ONLY START END | session MINUTES|plug|pause|resume|stop | wireless | health | events | events-clear | events-export' >&2
        echo "usage: ctl.sh {status [--json|--full]|toggle KEY|set-usb-mode MODE|set-timeout MIN|set-guard-mode MODE|set-guard-usb-mode MODE|set-unplug-delay SEC|restore-usb-mode|logs [N]|save-backup|import-config|reset-config|set-apps|set-modules|save-base64|finish-download|adb-on|adb-off|adb-toggle|adb-force-off|force-release|global-log|global-clear|dev-on|dev-off|export-logs|apply|restart-watcher}" >&2
        exit 2
        ;;
esac

exit 0
