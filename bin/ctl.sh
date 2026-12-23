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
. "$MODDIR/bin/policy.sh"
. "$MODDIR/bin/health.sh"

load_config

cmd="${1:-status}"
if [ -f "$MODDIR/disable" ] || [ -f "$MODDIR/remove" ];then
    case "$cmd" in status|panel-status|health|events|adb-off|wifi-off) ;; *) exit 1;; esac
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

case "$cmd" in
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
        case "$pick" in status|off|wifi-off|wireless|settings) echo "$pick";; *) echo status;;esac;;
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
        # 一次性输出 WebUI / 自动化接口需要的全部状态键值。
        usb=$(usb_state 2>/dev/null)
        [ "$usb" = "1" ] || usb=0

        # 一次 settings list 同时读取 ADB 与开发者选项，减少两次启动 app_process 的开销；
        # 若该命令不可用或没有结果，再回退到单独 get。
        adb=""
        dev=""
        all_settings=$(settings_cmd list global 2>/dev/null)
        if [ -n "$all_settings" ]; then
            adb=$(printf '%s\n' "$all_settings" | sed -n 's/^adb_enabled=//p' | head -n1)
            dev=$(printf '%s\n' "$all_settings" | sed -n 's/^development_settings_enabled=//p' | head -n1)
        fi
        [ -n "$adb" ] || adb=$(adb_get)
        [ -n "$dev" ] || dev=$(dev_get)
        [ -n "$adb" ] || adb=unknown
        [ -n "$dev" ] || dev=unknown

        # 默认快速状态只检查 PID 文件；--full/--json 才允许扫描真实进程。
        full=0
        case "${2:-}" in --json|--full) full=1 ;; esac
        # 总开关关闭时直接视为未运行，避免每次状态刷新都扫描进程。
        if watcher_needed; then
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
        names=$(printf '%s' "$UNLOAD_MODULES" | tr ',' ' ')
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

        # 默认快速状态：只读缓存，不调用 svc/dumpsys，避免 WebUI 定时刷新卡顿。
        # --full / --json 才读取实际 USB 功能与锁屏状态，供诊断和自动化使用。
        usbmethod=$(usb_method_get)
        [ -n "$usbmethod" ] || usbmethod=unknown
        locked=unknown
        if [ "$full" = "1" ]; then
            usbfuncs=$(usb_functions_get)
            [ -n "$usbfuncs" ] || usbfuncs=unknown
            usb_functions_cache_write "$usbfuncs"
            if [ "$LOCK_CLOSE_ADB" = "开启" ]; then
                if screen_locked; then locked=1; else locked=0; fi
            fi
        else
            usbfuncs=""
            if [ -r "$USB_FUNCS_CACHE_FILE" ]; then
                usbfuncs=$(tr -d '\r\n ' < "$USB_FUNCS_CACHE_FILE" 2>/dev/null)
            fi
            [ -n "$usbfuncs" ] || usbfuncs=unknown
        fi

        if [ "${2:-}" = "--json" ]; then
            case "$adb" in 1|0) adb_json="$adb" ;; *) adb_json=null ;; esac
            case "$dev" in 1|0) dev_json="$dev" ;; *) dev_json=null ;; esac
            case "$locked" in 1|0) locked_json="$locked" ;; *) locked_json=null ;; esac
            printf '{"module":"disable_adb_inte","usb":%s,"adb":%s,"dev":%s,"watcher":%s,"watcher_needed":%s,"inte":%s,"locked":%s,"usbfuncs":"%s","usbmode":"%s","usbmethod":"%s","config":{"auto_switch":"%s","plug_adb_on":"%s","unplug_adb_off":"%s","app_guard":"%s","app_guard_mode":"%s","app_guard_usb_mode":"%s","usb_mode":"%s","restore_usb_mode":"%s","lock_close_adb":"%s","adb_timeout":"%s","plug_keep_awake":"%s","unplug_delay":"%s","boot_unload_inte":"%s","unload_modules":"%s","boot_close_adb":"%s","boot_close_dev":"%s"}}\n' \
                "$usb" "$adb_json" "$dev_json" "$alive" "$needed" "$inte" "$locked_json" \
                "$(json_escape "$usbfuncs")" "$(json_escape "$USB_MODE")" "$(json_escape "$usbmethod")" \
                "$(json_escape "$AUTO_SWITCH")" "$(json_escape "$PLUG_ADB_ON")" "$(json_escape "$UNPLUG_ADB_OFF")" \
                "$(json_escape "$APP_GUARD")" "$(json_escape "$APP_GUARD_MODE")" "$(json_escape "$APP_GUARD_USB_MODE")" \
                "$(json_escape "$USB_MODE")" "$(json_escape "$RESTORE_USB_MODE")" "$(json_escape "$LOCK_CLOSE_ADB")" \
                "$(json_escape "$ADB_TIMEOUT")" "$(json_escape "$PLUG_KEEP_AWAKE")" "$(json_escape "$UNPLUG_DELAY")" \
                "$(json_escape "$BOOT_UNLOAD_INTE")" "$(json_escape "$UNLOAD_MODULES")" "$(json_escape "$BOOT_CLOSE_ADB")" "$(json_escape "$BOOT_CLOSE_DEV")"
            exit 0
        fi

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
        wifi=$(printf '%s\n' "$all_settings" | sed -n 's/^adb_wifi_enabled=//p' | head -n1)
        echo "WIFI_ADB=${wifi:-unknown}"
        if [ -r /data/misc/adb/adb_keys ]; then
            awk 'NF {n++} END {print "AUTH_COUNT=" n+0}' /data/misc/adb/adb_keys 2>/dev/null
        fi
        policy_status
        if [ -r "$STATE_DIR/manual.v1" ]; then
            read -r manual_adb stamp < "$STATE_DIR/manual.v1"
            if [ "$manual_adb" = "$adb" ]; then
                echo "MANUAL=$manual_adb"; echo "MANUAL_AT=$stamp"
            fi
        fi
        ;;

    toggle)
        # 切换一个布尔配置项。只允许白名单 KEY，防止把任意内容写进 config.prop。
        # 写入后立即回读确认，并同步启动/停止后台监听进程。
        key="${2:-}"
        case "$key" in
            AUTO_SWITCH|PLUG_ADB_ON|UNPLUG_ADB_OFF|APP_GUARD|RESTORE_USB_MODE|LOCK_CLOSE_ADB|PLUG_KEEP_AWAKE|BOOT_UNLOAD_INTE|BOOT_CLOSE_ADB|BOOT_CLOSE_DEV) ;;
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
                AUTO_SWITCH|PLUG_ADB_ON|UNPLUG_ADB_OFF|APP_GUARD|RESTORE_USB_MODE|LOCK_CLOSE_ADB|PLUG_KEEP_AWAKE|BOOT_UNLOAD_INTE|BOOT_CLOSE_ADB|BOOT_CLOSE_DEV)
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
        set_adb "$requested"
        actual=$(adb_get)
        if [ "$actual" = "$requested" ]; then
            if [ "$actual" = 1 ]; then code=manual_on; else code=manual_off; fi
            printf '%s %s\n' "$actual" "$(date +%s)" > "$STATE_DIR/manual.v1"
            record_event "$code" "$actual" "$(usb_state)"
            if [ "$actual" = 0 ] && [ -r "$WATCHER_PID_FILE" ]; then
                read -r daemon < "$WATCHER_PID_FILE"
                read_session "$daemon"
                case "$session" in timer|plug) save_session "$daemon" stop 0;; esac
            fi
        fi
        if [ "$cmd" = adb-on ]; then echo "ADB=$actual DEV=$(dev_get)"; else echo "ADB=$actual"; fi
        ;;

    dev-on)
        # 手动开启开发者选项总开关（不会自动开启 USB 调试）。
        set_dev 1
        echo "DEV=$(dev_get)"
        ;;

    dev-off)
        # 手动关闭开发者选项总开关。
        set_dev 0
        echo "DEV=$(dev_get)"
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
        # 手动重启监听：先清理残留监听进程，再按当前配置决定是否启动；
        # 不在命令内等待 PID（避免 WebUI 卡顿），实际运行状态由下一次 status 刷新。
        cleanup_stray_watchers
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
        echo "usage: ctl.sh {status [--json|--full]|toggle KEY|set-usb-mode MODE|set-timeout MIN|set-guard-mode MODE|set-guard-usb-mode MODE|set-unplug-delay SEC|restore-usb-mode|logs [N]|save-backup|import-config|reset-config|set-apps|set-modules|save-base64|finish-download|adb-on|adb-off|adb-toggle|dev-on|dev-off|export-logs|apply|restart-watcher}" >&2
        exit 2
        ;;
esac

exit 0
