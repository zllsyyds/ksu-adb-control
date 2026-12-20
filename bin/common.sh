#!/system/bin/sh
# =========================================================
# 公共函数库
# 被 service.sh / usb_watch.sh / ctl.sh 引用
# 调用方必须先设置 MODDIR
# =========================================================

DATA_DIR="${DISABLE_ADB_DATA_DIR:-/data/adb/disable_adb_inte}"
CONFIG="$DATA_DIR/config.prop"
APP_LIST_FILE="$DATA_DIR/applist.txt"
STATE_DIR="$DATA_DIR/state"
WATCHER="$MODDIR/bin/usb_watch.sh"
WATCHER_PID_FILE="$STATE_DIR/watcher.pid"
WATCHER_LOG="$STATE_DIR/watcher.log"
USB_SYSFS_ROOT="${USB_SYSFS_ROOT:-/sys/class/power_supply}"

# 兼容不同品牌/机型的 root 命令路径
PATH="$PATH:/system/bin:/system/xbin:/vendor/bin:/data/adb/ksu/bin"
export PATH

# 确保持久化数据目录存在：配置与应用列表放在模块目录之外，
# 这样模块升级或热安装替换模块目录时不会丢失用户设置。
ensure_data_dir() {
    mkdir -p "$DATA_DIR" "$STATE_DIR" 2>/dev/null
    if [ ! -f "$CONFIG" ] && [ -f "$MODDIR/config.prop" ]; then
        cp "$MODDIR/config.prop" "$CONFIG" 2>/dev/null || true
        chmod 644 "$CONFIG" 2>/dev/null || true
    fi
}

# 读取配置：先赋默认值，再用 config.prop 覆盖
load_config() {
    ensure_data_dir
    AUTO_SWITCH=开启
    PLUG_ADB_ON=开启
    UNPLUG_ADB_OFF=开启
    APP_GUARD=开启
    BOOT_UNLOAD_INTE=开启
    BOOT_CLOSE_ADB=开启
    BOOT_CLOSE_DEV=开启
    UNLOAD_MODULES=inte

    if [ -f "$CONFIG" ]; then
        . "$CONFIG" 2>/dev/null
    fi

    # 只接受 开启 / 关闭，异常值回落到默认值
    case "$AUTO_SWITCH" in 开启|关闭) ;; *) AUTO_SWITCH=开启 ;; esac
    case "$PLUG_ADB_ON" in 开启|关闭) ;; *) PLUG_ADB_ON=开启 ;; esac
    case "$UNPLUG_ADB_OFF" in 开启|关闭) ;; *) UNPLUG_ADB_OFF=开启 ;; esac
    case "$APP_GUARD" in 开启|关闭) ;; *) APP_GUARD=开启 ;; esac
    case "$BOOT_UNLOAD_INTE" in 开启|关闭) ;; *) BOOT_UNLOAD_INTE=开启 ;; esac
    case "$BOOT_CLOSE_ADB" in 开启|关闭) ;; *) BOOT_CLOSE_ADB=开启 ;; esac
    case "$BOOT_CLOSE_DEV" in 开启|关闭) ;; *) BOOT_CLOSE_DEV=开启 ;; esac

    # 开机卸载的内核模块名列表：默认 inte，支持空格/逗号分隔
    [ -n "$UNLOAD_MODULES" ] || UNLOAD_MODULES=inte
    UNLOAD_MODULES=$(printf '%s' "$UNLOAD_MODULES" | tr ',' ' ')
}

# 是否还需要后台监听进程：
# 自动开关总开关开启，且插拔线或应用保护至少有一项开启时才需要监听。
# 自动开关关闭时不再启动监听，仅保留 WebUI 状态查看。
# 注意：调用前需先 load_config。
watcher_needed() {
    [ "$AUTO_SWITCH" = "开启" ] || return 1
    if [ "$APP_GUARD" = "开启" ] || [ "$PLUG_ADB_ON" = "开启" ] || [ "$UNPLUG_ADB_OFF" = "开启" ]; then
        return 0
    fi
    return 1
}

settings_cmd() {
    if command -v settings >/dev/null 2>&1; then
        settings "$@"
    elif [ -x /system/bin/settings ]; then
        /system/bin/settings "$@"
    else
        return 127
    fi
}

adb_get() {
    settings_cmd get global adb_enabled 2>/dev/null | tr -d '\r\n '
}

dev_get() {
    settings_cmd get global development_settings_enabled 2>/dev/null | tr -d '\r\n '
}

set_adb() {
    settings_cmd put global adb_enabled "$1" 2>/dev/null || true
}

set_dev() {
    settings_cmd put global development_settings_enabled "$1" 2>/dev/null || true
}

# 按配置卸载内核模块（默认 inte），兼容不同品牌的 rmmod 路径与 busybox。
# 调用前请先 load_config。
unload_modules() {
    [ "$BOOT_UNLOAD_INTE" = "开启" ] || return 0
    names=$(printf '%s' "$UNLOAD_MODULES" | tr ',' ' ')
    [ -n "$names" ] || names="inte"

    for name in $names; do
        case "$name" in
            ''|*[!A-Za-z0-9_-]*) continue ;;
        esac
        {
            rmmod "$name" 2>/dev/null ||
                /system/bin/rmmod "$name" 2>/dev/null ||
                /system/xbin/rmmod "$name" 2>/dev/null ||
                busybox rmmod "$name" 2>/dev/null ||
                /data/adb/ksu/bin/busybox rmmod "$name" 2>/dev/null ||
                true
        } 2>/dev/null
    done
    return 0
}

# 导出诊断日志到用户可访问目录，供 WebUI「导出日志」调用
export_logs() {
    ts=$(date '+%Y%m%d-%H%M%S')
    exp_dir="${DISABLE_ADB_EXPORT_DIR:-}"
    if [ -z "$exp_dir" ]; then
        if [ -d /storage/emulated/0/Download/DSH-Go ]; then
            exp_dir=/storage/emulated/0/Download/DSH-Go
        elif [ -d /sdcard/Download/DSH-Go ]; then
            exp_dir=/sdcard/Download/DSH-Go
        elif [ -d /sdcard/Download ]; then
            exp_dir=/sdcard/Download
        else
            exp_dir=/data/local/tmp
        fi
    fi
    mkdir -p "$exp_dir" 2>/dev/null || true
    out="$exp_dir/disable_adb_inte-log-$ts.txt"
    if ! (: > "$out") 2>/dev/null; then
        out="/data/local/tmp/disable_adb_inte-log-$ts.txt"
        : > "$out" 2>/dev/null || { echo "write failed" >&2; return 1; }
    fi

    {
        echo "ADB 智能控制 日志导出"
        echo "时间: $(date '+%Y-%m-%d %H:%M:%S')"
        echo
        echo "===== module.prop ====="
        cat "$MODDIR/module.prop" 2>/dev/null
        echo
        echo "===== status ====="
        sh "$MODDIR/bin/ctl.sh" status 2>/dev/null
        echo
        echo "===== config.prop ====="
        cat "$CONFIG" 2>/dev/null
        echo
        echo "===== applist.txt ====="
        cat "$APP_LIST_FILE" 2>/dev/null
        echo
        echo "===== watcher.log ====="
        tail -n 200 "$WATCHER_LOG" 2>/dev/null
        echo
        echo "===== configured kernel modules ====="
        names=$(printf '%s' "$UNLOAD_MODULES" | tr ',' ' ')
        [ -n "$names" ] || names=inte
        for m in $names; do
            case "$m" in
                ''|*[!A-Za-z0-9_-]*) continue ;;
            esac
            if grep -q "^${m} " /proc/modules 2>/dev/null; then
                echo "$m: loaded"
            else
                echo "$m: not loaded"
            fi
        done
    } >> "$out" 2>/dev/null

    chmod 644 "$out" 2>/dev/null || true
    echo "LOG=$out"
    return 0
}

# 根据数据线状态应用自动规则
apply_state() {
    state="$1"
    guarded="${2:-0}"
    load_config

    # 自动开关总开关关闭时，所有自动切换均不执行
    if [ "$AUTO_SWITCH" = "关闭" ]; then
        return 0
    fi

    # 所选应用在前台运行时，优先关闭 USB 调试
    if [ "$guarded" = "1" ] && [ "$APP_GUARD" = "开启" ]; then
        [ "$(adb_get)" = "0" ] || set_adb 0
        return 0
    fi

    if [ "$state" = "1" ]; then
        if [ "$PLUG_ADB_ON" = "开启" ]; then
            # 仅开启 USB 调试，不再连带开启开发者选项
            [ "$(adb_get)" = "1" ] || set_adb 1
        fi
    else
        if [ "$UNPLUG_ADB_OFF" = "开启" ]; then
            [ "$(adb_get)" = "0" ] || set_adb 0
        fi
    fi
}

# 包名是否在应用列表中
is_pkg_selected() {
    [ -n "$1" ] || return 1
    [ -r "$APP_LIST_FILE" ] || return 1
    while IFS= read -r p; do
        [ "$p" = "$1" ] && return 0
    done < "$APP_LIST_FILE"
    return 1
}

# 是否有选中的应用进程正在运行（只看进程，开销低）
any_selected_running() {
    [ -s "$APP_LIST_FILE" ] || return 1

    # 先尝试 -o NAME；部分 BusyBox 构建不支持时退回默认输出最后一列
    if ps -A -o NAME 2>/dev/null | sed 's/^[[:space:]]*//;s/[[:space:]]*$//;s/:.*//' | grep -Fxqf "$APP_LIST_FILE" >/dev/null 2>&1; then
        return 0
    fi
    if ps -o NAME 2>/dev/null | sed 's/^[[:space:]]*//;s/[[:space:]]*$//;s/:.*//' | grep -Fxqf "$APP_LIST_FILE" >/dev/null 2>&1; then
        return 0
    fi
    if ps -A 2>/dev/null | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | awk '{print $NF}' | sed 's/:.*//' | grep -Fxqf "$APP_LIST_FILE" >/dev/null 2>&1; then
        return 0
    fi
    # 兼容不支持 -A/-o 的旧版 ps（平板/老系统）
    ps 2>/dev/null | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | awk '{print $NF}' | sed 's/:.*//' | grep -Fxqf "$APP_LIST_FILE" >/dev/null 2>&1
}

# 从 dumpsys 行中解析包名（兼容带 u0 与不带 u0 的格式）
parse_pkg_from_line() {
    p=""
    p=$(printf '%s\n' "$1" | sed -n 's/.* u[0-9][0-9]* \([A-Za-z0-9_.]*\)\/.*/\1/p' | head -n1)
    if [ -z "$p" ]; then
        p=$(printf '%s\n' "$1" | sed -n 's/.* \([A-Za-z0-9_.]*\)\/.*/\1/p' | head -n1)
    fi
    echo "$p"
}

# 当前前台应用包名（取不到时输出空）
foreground_pkg() {
    pkg=""
    line=""

    # 1. Activity 栈中的 resumed activity（覆盖 AOSP 与各厂商输出格式）
    line=$(dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity=|mResumedActivity[:=]|ResumedActivity[:=]|mFocusedActivity[:=]' | grep -E '[A-Za-z0-9_.]+/' | head -n1)
    if [ -n "$line" ]; then
        pkg=$(parse_pkg_from_line "$line")
    fi

    # 2. 窗口焦点
    if [ -z "$pkg" ]; then
        line=$(dumpsys window 2>/dev/null | grep -E 'mCurrentFocus=|mFocusedApp=|mFocusedWindow=' | grep -E '[A-Za-z0-9_.]+/' | head -n1)
        if [ -n "$line" ]; then
            pkg=$(parse_pkg_from_line "$line")
        fi
    fi

    # 3. 顶部 Activity 输出
    if [ -z "$pkg" ]; then
        line=$(dumpsys activity top 2>/dev/null | grep -m1 '^[[:space:]]*ACTIVITY ' | head -n1)
        if [ -n "$line" ]; then
            pkg="${line#*ACTIVITY }"
            pkg="${pkg%%/*}"
            pkg="${pkg%% *}"
        fi
    fi

    # 只接受合法包名字符，避免解析到脏数据
    case "$pkg" in
        ''|*[!A-Za-z0-9_.]*) pkg="" ;;
    esac
    echo "$pkg"
}

# 一次性判断当前是否处于“所选应用前台”状态
app_guard_active() {
    [ "$APP_GUARD" = "开启" ] || return 1
    [ -s "$APP_LIST_FILE" ] || return 1
    any_selected_running || return 1

    pkg=$(foreground_pkg)
    if [ -z "$pkg" ]; then
        # 取不到前台包名时，按“选中应用仍在运行”保守处理
        return 0
    fi
    is_pkg_selected "$pkg"
}

# 判定 sysfs 状态值是否表示已连接/开启
value_is_on() {
    case "$(printf '%s' "$1" | tr 'A-Z' 'a-z')" in
        1|true|yes|on|connected|configured|usb_connected) return 0 ;;
    esac
    return 1
}

# 输出 1=数据线已连接，0=未连接
usb_state() {
    connected_found=0

    # 1. 优先读取 connected（更贴近数据线真实连接状态）
    for f in \
        "$USB_SYSFS_ROOT/usb/connected" \
        "$USB_SYSFS_ROOT/pc_port/connected" \
        "$USB_SYSFS_ROOT/usb/typec_connected" \
        "$USB_SYSFS_ROOT/pc_port/typec_connected" \
        "$USB_SYSFS_ROOT/usb/connected_to_source" \
        "$USB_SYSFS_ROOT/usb/otg_online"
    do
        [ -r "$f" ] || continue
        v=""
        read -r v < "$f" 2>/dev/null || true
        connected_found=1
        if value_is_on "$v"; then
            echo 1
            return 0
        fi
    done

    # 1b. 扫描其它 power_supply 子目录（部分品牌/平板节点命名不同）
    for d in "$USB_SYSFS_ROOT"/*; do
        [ -d "$d" ] || continue
        base="${d##*/}"
        case "$base" in
            *usb*|*pc_port*|*typec*|*otg*) ;;
            *) continue ;;
        esac
        for leaf in connected typec_connected; do
            f="$d/$leaf"
            [ -r "$f" ] || continue
            v=""
            read -r v < "$f" 2>/dev/null || true
            connected_found=1
            if value_is_on "$v"; then
                echo 1
                return 0
            fi
        done
    done

    # 1c. 旧版/部分厂商 android_usb 状态
    for f in \
        /sys/class/android_usb/android0/state \
        /sys/class/android_usb/android0/connected \
        /sys/devices/virtual/android_usb/android0/state
    do
        [ -r "$f" ] || continue
        v=""
        read -r v < "$f" 2>/dev/null || true
        connected_found=1
        if value_is_on "$v"; then
            echo 1
            return 0
        fi
    done

    # 有可读的 connected 状态但都不是开启值 → 未连接
    if [ "$connected_found" = "1" ]; then
        echo 0
        return 0
    fi

    # 2. 没有 connected 节点时退回 online（部分老机型/平板只有 online）
    online_found=0
    for f in \
        "$USB_SYSFS_ROOT/usb/online" \
        "$USB_SYSFS_ROOT/pc_port/online" \
        "$USB_SYSFS_ROOT/usb/typec_online"
    do
        [ -r "$f" ] || continue
        v=""
        read -r v < "$f" 2>/dev/null || true
        online_found=1
        if value_is_on "$v"; then
            echo 1
            return 0
        fi
    done
    if [ "$online_found" = "1" ]; then
        echo 0
        return 0
    fi

    # 3. sysfs 都不可用时用 dumpsys 兜底（兼容不同输出格式）
    if dumpsys usb 2>/dev/null | grep -Eqi 'mUsbConnected=true|mConnected=true|usbconnected=true|connected=true|state=CONNECTED|state=CONFIGURED'; then
        echo 1
    else
        echo 0
    fi
}

# 读取监听进程 PID（校验为纯数字）
watcher_pid() {
    [ -r "$WATCHER_PID_FILE" ] || return 1
    p=""
    read -r p < "$WATCHER_PID_FILE" 2>/dev/null
    case "$p" in
        ''|*[!0-9]*) return 1 ;;
    esac
    echo "$p"
}

# 监听进程是否存活
watcher_alive() {
    p=$(watcher_pid) || return 1
    kill -0 "$p" 2>/dev/null || return 1
    # 尽量确认该 PID 确实是我们的监听脚本
    if [ -r "/proc/$p/cmdline" ]; then
        (tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null | grep -q 'usb_watch.sh') 2>/dev/null || return 1
    fi
    return 0
}

stop_watcher() {
    p=$(watcher_pid)
    if [ -n "$p" ] && watcher_alive; then
        kill "$p" 2>/dev/null || true
        kill -9 "$p" 2>/dev/null || true
    fi
    rm -f "$WATCHER_PID_FILE" 2>/dev/null
    return 0
}

# 扫描 /proc 清理没有 PID 文件的旧监听进程（只在安装/升级/手动重启时调用，
# 不放在 stop_watcher 中，避免每次开关切换都遍历大量进程造成卡顿）。
cleanup_stray_watchers() {
    for d in /proc/[0-9]*; do
        [ -d "$d" ] || continue
        opid="${d#/proc/}"
        [ "$opid" = "$$" ] && continue
        [ -r "$d/cmdline" ] || continue
        ocmd=$( (tr '\0' ' ' < "$d/cmdline") 2>/dev/null )
        first="${ocmd%% *}"
        case "$first" in
            sh|*/sh) ;;
            *) continue ;;
        esac
        rest="${ocmd#* }"
        second="${rest%% *}"
        case "$second" in
            */usb_watch.sh|usb_watch.sh)
                kill "$opid" 2>/dev/null || true
                kill -9 "$opid" 2>/dev/null || true
                ;;
        esac
    done
    return 0
}

start_watcher() {
    mkdir -p "$STATE_DIR" 2>/dev/null
    load_config
    # 自动开关总开关关闭或没有任何自动项目时，不启动监听进程
    if ! watcher_needed; then
        stop_watcher
        return 0
    fi
    stop_watcher

    if command -v nohup >/dev/null 2>&1; then
        nohup sh "$WATCHER" "$MODDIR" </dev/null >/dev/null 2>&1 &
    else
        sh "$WATCHER" "$MODDIR" </dev/null >/dev/null 2>&1 &
    fi
    return 0
}
