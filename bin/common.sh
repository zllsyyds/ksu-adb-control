#!/system/bin/sh
# =========================================================
# 公共函数库
# 被 service.sh / usb_watch.sh / ctl.sh 引用
# 调用方必须先设置 MODDIR
# =========================================================

CONFIG="$MODDIR/config.prop"
STATE_DIR="$MODDIR/state"
WATCHER="$MODDIR/bin/usb_watch.sh"
WATCHER_PID_FILE="$STATE_DIR/watcher.pid"
WATCHER_LOG="$STATE_DIR/watcher.log"
USB_SYSFS_ROOT="${USB_SYSFS_ROOT:-/sys/class/power_supply}"

# 读取配置：先赋默认值，再用 config.prop 覆盖
load_config() {
    PLUG_ADB_ON=开启
    UNPLUG_ADB_OFF=开启
    NOUSB_DEV_OFF=开启
    BOOT_UNLOAD_INTE=开启
    BOOT_CLOSE_ADB=开启
    BOOT_CLOSE_DEV=开启

    if [ -f "$CONFIG" ]; then
        . "$CONFIG" 2>/dev/null
    fi

    # 只接受 开启 / 关闭，异常值回落到默认值
    case "$PLUG_ADB_ON" in 开启|关闭) ;; *) PLUG_ADB_ON=开启 ;; esac
    case "$UNPLUG_ADB_OFF" in 开启|关闭) ;; *) UNPLUG_ADB_OFF=开启 ;; esac
    case "$NOUSB_DEV_OFF" in 开启|关闭) ;; *) NOUSB_DEV_OFF=开启 ;; esac
    case "$BOOT_UNLOAD_INTE" in 开启|关闭) ;; *) BOOT_UNLOAD_INTE=开启 ;; esac
    case "$BOOT_CLOSE_ADB" in 开启|关闭) ;; *) BOOT_CLOSE_ADB=开启 ;; esac
    case "$BOOT_CLOSE_DEV" in 开启|关闭) ;; *) BOOT_CLOSE_DEV=开启 ;; esac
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
    load_config

    if [ "$state" = "1" ]; then
        if [ "$PLUG_ADB_ON" = "开启" ]; then
            # 开启 ADB 的同时打开开发者选项，避免部分机型开关不生效
            [ "$(adb_get)" = "1" ] || set_adb 1
            [ "$(dev_get)" = "1" ] || set_dev 1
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
    rm -f "$WATCHER_PID_FILE" 2>/dev/null
    return 0
}

start_watcher() {
    mkdir -p "$STATE_DIR" 2>/dev/null
    stop_watcher

    if command -v nohup >/dev/null 2>&1; then
        nohup sh "$WATCHER" "$MODDIR" >/dev/null 2>&1 &
    else
        sh "$WATCHER" "$MODDIR" >/dev/null 2>&1 &
    fi
    return 0
}
