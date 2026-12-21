#!/system/bin/sh
# SPDX-License-Identifier: MIT
# =========================================================
# 控制脚本：供 WebUI 调用
# 用法：
#   ctl.sh status
#   ctl.sh toggle KEY
#   ctl.sh set-apps   (从标准输入读取包名，每行一个)
#   ctl.sh set-modules "inte [其他模块名]"
#   ctl.sh save-base64 NAME reset|append   (从标准输入读取 base64 分块)
#   ctl.sh finish-download NAME [EXPECTED_SIZE]
#   ctl.sh adb-on | adb-off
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

# 兼容 CRLF 换行，避免配置值末尾带 \r 导致开关判断失败
if [ -f "$CONFIG" ]; then
    sed -i 's/\r$//' "$CONFIG" 2>/dev/null || true
fi

load_config

cmd="${1:-status}"

case "$cmd" in
    status)
        # 一次性输出 WebUI 需要的全部状态键值，供首页状态卡片解析显示。
        # 输出格式固定为 KEY=VALUE，每行一个：USB/ADB/DEV/WATCHER/INTE。
        usb=$(usb_state 2>/dev/null)
        [ "$usb" = "1" ] || usb=0

        adb=$(adb_get)
        [ -n "$adb" ] || adb=unknown

        dev=$(dev_get)
        [ -n "$dev" ] || dev=unknown

        if watcher_alive; then alive=1; else alive=0; fi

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

        echo "USB=$usb"
        echo "ADB=$adb"
        echo "DEV=$dev"
        echo "WATCHER=$alive"
        echo "INTE=$inte"
        ;;

    toggle)
        # 切换一个布尔配置项。只允许白名单 KEY，防止把任意内容写进 config.prop。
        # 写入后立即回读确认，并同步启动/停止后台监听进程。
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
        # WebUI 保存应用列表：从标准输入读取原始文本，逐行校验为合法包名后
        # 排序去重并原子替换 APP_LIST_FILE，避免读写过程中出现半截文件。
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

    set-modules)
        # 保存需要开机卸载的内核模块列表；规范化空格/逗号并校验字符集，
        # 配置文件中使用双引号包裹，方便 load_config source 时保留空格分隔列表。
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

    adb-on)
        # 手动开启 USB 调试：只改 adb_enabled，不连带开启开发者选项。
        # 只开启 USB 调试，不连带开启开发者选项
        set_adb 1
        echo "ADB=$(adb_get) DEV=$(dev_get)"
        ;;

    adb-off)
        # 手动关闭 USB 调试；开发者选项保持原样。
        set_adb 0
        echo "ADB=$(adb_get)"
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
        # 手动重启监听：先清理残留监听进程（只在安装/升级/手动重启时扫描 /proc），
        # 再按当前配置决定是否启动；输出实际状态，避免配置关闭时误报“已启动”。
        cleanup_stray_watchers
        start_watcher
        if watcher_alive; then
            echo "WATCHER=started"
        else
            echo "WATCHER=stopped"
        fi
        ;;

    *)
        echo "usage: ctl.sh {status|toggle KEY|set-apps|set-modules|save-base64|finish-download|adb-on|adb-off|dev-on|dev-off|export-logs|apply|restart-watcher}" >&2
        exit 2
        ;;
esac

exit 0
