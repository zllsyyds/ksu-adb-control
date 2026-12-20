#!/system/bin/sh
# =========================================================
# 控制脚本：供 WebUI 调用
# 用法：
#   ctl.sh status
#   ctl.sh toggle KEY
#   ctl.sh set-apps   (从标准输入读取包名，每行一个)
#   ctl.sh adb-on | adb-off
#   ctl.sh dev-on | dev-off
#   ctl.sh apply
#   ctl.sh restart-watcher
# =========================================================

case "$0" in
    */*) SDIR=${0%/*} ;;
    *) SDIR=$(pwd) ;;
esac
MODDIR=$(cd "$SDIR/.." 2>/dev/null && pwd)
[ -n "$MODDIR" ] || exit 1

. "$MODDIR/bin/common.sh"

# 兼容 CRLF 换行，避免配置值末尾带 \r 导致开关判断失败
if [ -f "$CONFIG" ]; then
    sed -i 's/\r$//' "$CONFIG" 2>/dev/null || true
fi

load_config

cmd="${1:-status}"

case "$cmd" in
    status)
        usb=$(usb_state 2>/dev/null)
        [ "$usb" = "1" ] || usb=0

        adb=$(adb_get)
        [ -n "$adb" ] || adb=unknown

        dev=$(dev_get)
        [ -n "$dev" ] || dev=unknown

        if watcher_alive; then alive=1; else alive=0; fi

        if grep -q '^inte ' /proc/modules 2>/dev/null; then
            inte=1
        else
            inte=0
        fi

        echo "USB=$usb"
        echo "ADB=$adb"
        echo "DEV=$dev"
        echo "WATCHER=$alive"
        echo "INTE=$inte"
        ;;

    toggle)
        key="${2:-}"
        case "$key" in
            AUTO_SWITCH|PLUG_ADB_ON|UNPLUG_ADB_OFF|APP_GUARD|BOOT_UNLOAD_INTE|BOOT_CLOSE_ADB|BOOT_CLOSE_DEV) ;;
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
        if watcher_needed; then
            if ! watcher_alive; then
                start_watcher
            fi
        else
            stop_watcher
        fi

        echo "${key}=${result}"
        ;;

    set-apps)
        mkdir -p "$STATE_DIR" 2>/dev/null
        tmp="$STATE_DIR/applist.tmp"
        tmp_out="$STATE_DIR/applist.out"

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

    adb-on)
        # 只开启 USB 调试，不连带开启开发者选项
        set_adb 1
        echo "ADB=$(adb_get) DEV=$(dev_get)"
        ;;

    adb-off)
        set_adb 0
        echo "ADB=$(adb_get)"
        ;;

    dev-on)
        set_dev 1
        echo "DEV=$(dev_get)"
        ;;

    dev-off)
        set_dev 0
        echo "DEV=$(dev_get)"
        ;;

    apply)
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
        cleanup_stray_watchers
        start_watcher
        echo "WATCHER=started"
        ;;

    *)
        echo "usage: ctl.sh {status|toggle KEY|set-apps|adb-on|adb-off|dev-on|dev-off|apply|restart-watcher}" >&2
        exit 2
        ;;
esac

exit 0
