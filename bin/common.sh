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
    NOUSB_DEV_OFF=开启
    APP_GUARD=开启
    BOOT_UNLOAD_INTE=开启
    BOOT_CLOSE_ADB=开启
    BOOT_CLOSE_DEV=开启

    if [ -f "$CONFIG" ]; then
        . "$CONFIG" 2>/dev/null
    fi

    # 只接受 开启 / 关闭，异常值回落到默认值
    case "$AUTO_SWITCH" in 开启|关闭) ;; *) AUTO_SWITCH=开启 ;; esac
    case "$PLUG_ADB_ON" in 开启|关闭) ;; *) PLUG_ADB_ON=开启 ;; esac
    case "$UNPLUG_ADB_OFF" in 开启|关闭) ;; *) UNPLUG_ADB_OFF=开启 ;; esac
    case "$NOUSB_DEV_OFF" in 开启|关闭) ;; *) NOUSB_DEV_OFF=开启 ;; esac
    case "$APP_GUARD" in 开启|关闭) ;; *) APP_GUARD=开启 ;; esac
    case "$BOOT_UNLOAD_INTE" in 开启|关闭) ;; *) BOOT_UNLOAD_INTE=开启 ;; esac
    case "$BOOT_CLOSE_ADB" in 开启|关闭) ;; *) BOOT_CLOSE_ADB=开启 ;; esac
    case "$BOOT_CLOSE_DEV" in 开启|关闭) ;; *) BOOT_CLOSE_DEV=开启 ;; esac
}

# 是否还需要后台监听进程：
# 只有自动开关（插拔线/无数据线）或应用保护至少有一项开启时才需要监听。
# AUTO_SWITCH 关闭且 APP_GUARD 关闭时不再启动监听，仅保留 WebUI 状态查看。
# 注意：调用前需先 load_config。
watcher_needed() {
    if [ "$APP_GUARD" = "开启" ]; then
        return 0
    fi
    if [ "$AUTO_SWITCH" = "开启" ]; then
        if [ "$PLUG_ADB_ON" = "开启" ] || [ "$UNPLUG_ADB_OFF" = "开启" ] || [ "$NOUSB_DEV_OFF" = "开启" ]; then
            return 0
        fi
    fi
    return 1
}

adb_get() {
    settings get global adb_enabled 2>/dev/null | tr -d '\r\n '
}

dev_get() {
    settings get global development_settings_enabled 2>/dev/null | tr -d '\r\n '
}

set_adb() {
    settings put global adb_enabled "$1" 2>/dev/null || true
}

set_dev() {
    settings put global development_settings_enabled "$1" 2>/dev/null || true
}

# 根据数据线状态应用自动规则
apply_state() {
    state="$1"
    guarded="${2:-0}"
    load_config

    # 所选应用在前台运行时，优先关闭 USB 调试（应用保护独立于自动开关全局开关）
    if [ "$guarded" = "1" ] && [ "$APP_GUARD" = "开启" ]; then
        [ "$(adb_get)" = "0" ] || set_adb 0
        if [ "$state" != "1" ] && [ "$NOUSB_DEV_OFF" = "开启" ]; then
            [ "$(dev_get)" = "0" ] || set_dev 0
        fi
        return 0
    fi

    # 自动开关全局开关：关闭后停止插拔线/无数据线时的自动切换（手动按钮与开机行为不受影响）
    if [ "$AUTO_SWITCH" = "关闭" ]; then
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
        if [ "$NOUSB_DEV_OFF" = "开启" ]; then
            [ "$(dev_get)" = "0" ] || set_dev 0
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
    ps -A 2>/dev/null | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | awk '{print $NF}' | sed 's/:.*//' | grep -Fxqf "$APP_LIST_FILE" >/dev/null 2>&1
}

# 当前前台应用包名（取不到时输出空）
foreground_pkg() {
    pkg=""
    line=""

    # 1. Activity 栈中的 resumed activity
    line=$(dumpsys activity activities 2>/dev/null | grep -E 'topResumedActivity=|mResumedActivity:' | head -n1)
    if [ -n "$line" ]; then
        pkg=$(printf '%s\n' "$line" | sed -n 's/.* u[0-9][0-9]* \([A-Za-z0-9_.]*\)\/.*/\1/p')
    fi

    # 2. 窗口焦点
    if [ -z "$pkg" ]; then
        line=$(dumpsys window 2>/dev/null | grep -E 'mCurrentFocus=|mFocusedApp=' | head -n1)
        if [ -n "$line" ]; then
            pkg=$(printf '%s\n' "$line" | sed -n 's/.* u[0-9][0-9]* \([A-Za-z0-9_.]*\)\/.*/\1/p')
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

# 输出 1=数据线已连接，0=未连接
usb_state() {
    # 1. 优先读取 connected（更贴近数据线真实连接状态）
    for f in \
        "$USB_SYSFS_ROOT/usb/connected" \
        "$USB_SYSFS_ROOT/pc_port/connected" \
        "$USB_SYSFS_ROOT/usb/typec_connected"
    do
        [ -r "$f" ] || continue
        v=""
        read -r v < "$f" 2>/dev/null
        case "$v" in
            1|true|TRUE|yes) echo 1 ;;
            *) echo 0 ;;
        esac
        return 0
    done

    # 2. 没有 connected 节点时退回 online（部分老机型只有 online）
    for f in \
        "$USB_SYSFS_ROOT/usb/online" \
        "$USB_SYSFS_ROOT/pc_port/online"
    do
        [ -r "$f" ] || continue
        v=""
        read -r v < "$f" 2>/dev/null
        case "$v" in
            1|true|TRUE|yes) echo 1 ;;
            *) echo 0 ;;
        esac
        return 0
    done

    # 3. sysfs 都不可用时用 dumpsys 兜底
    if dumpsys usb 2>/dev/null | grep -Eq 'mUsbConnected=true|mConnected=true|connected=true'; then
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
        tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null | grep -q 'usb_watch.sh' || return 1
    fi
    return 0
}

stop_watcher() {
    p=$(watcher_pid)
    if [ -n "$p" ] && watcher_alive; then
        kill "$p" 2>/dev/null
        sleep 1
        if watcher_alive; then
            kill -9 "$p" 2>/dev/null
            sleep 1
        fi
    fi

    # 模块热安装/升级时模块目录会被替换，旧监听脚本的 PID 文件可能已经不在。
    # 扫描 /proc 清理名称匹配的旧监听进程，避免新旧实例同时运行。
    for d in /proc/[0-9]*; do
        [ -d "$d" ] || continue
        opid="${d#/proc/}"
        [ "$opid" = "$$" ] && continue
        [ -r "$d/cmdline" ] || continue
        ocmd=$(tr '\0' ' ' < "$d/cmdline" 2>/dev/null)
        case "$ocmd" in
            *disable_adb_inte*usb_watch.sh*|*usb_watch.sh*disable_adb_inte*)
                kill "$opid" 2>/dev/null || true
                ;;
        esac
    done
    sleep 1
    rm -f "$WATCHER_PID_FILE" 2>/dev/null
    return 0
}

start_watcher() {
    mkdir -p "$STATE_DIR" 2>/dev/null
    load_config
    # 自动开关与应用保护都关闭时，不启动监听进程
    if ! watcher_needed; then
        stop_watcher
        return 0
    fi
    stop_watcher

    if command -v nohup >/dev/null 2>&1; then
        nohup sh "$WATCHER" "$MODDIR" >/dev/null 2>&1 &
    else
        sh "$WATCHER" "$MODDIR" >/dev/null 2>&1 &
    fi
    return 0
}
