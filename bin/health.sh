#!/system/bin/sh
# SPDX-FileCopyrightText: 2026 zllsyyds
# 健康检查
# 查看管理器、进程和运行资源。目录存在仅是识别线索；进程还在也不代表正在正常处理事件。
# SPDX-License-Identifier: MIT
# =========================================================
# 诊断后端：只读自检 + 有界事件历史
# 被 bin/ctl.sh 在加载 common.sh 并执行 load_config 之后 source 引入。
# 本文件只定义函数，不直接运行，也不在 source 时产生副作用。
#
# 调用方式：
#   . "$MODDIR/bin/common.sh"
#   load_config
#   . "$MODDIR/bin/health.sh"
#   health_cmd "$@"     # health | events | events-clear | events-export
#
# 接口速查：
#   record_event <英文原因码> <ADB值> <USB值>
#       追加一条事件。只由 watcher 在状态变化时调用，不要每轮循环调用。
#       原因码只允许 [A-Za-z][A-Za-z0-9_-]{0,47}；带点、空格、竖线、中文的
#       值会被拒绝，避免把包名、前台应用或任意文本写进历史。
#       ADB/USB 值只保存 0、1 或 unknown；其它值统一记为 unknown。
#       返回 0=成功，2=原因码非法，1=写入失败。
#   events_list / health_cmd events
#       每行 epoch|reason|adb|usb，最新在前；没有事件时没有输出。
#   health_cmd events-clear
#       删除事件文件，输出 CLEARED=1（失败输出 CLEARED=0 并返回 1）。
#   health_cmd events-export
#       把事件安全导出到 Download（export_dir 可用 DISABLE_ADB_EXPORT_DIR 覆盖），
#       输出 EVENTS=<导出文件路径>；无法写入导出目录时回退 /data/local/tmp。
#   health_cmd health / health_report
#       只读自检，逐行输出：
#         ROOT=1|0                           是否 euid=0
#         CONFIG=1|0                         配置文件是否存在且可读
#         APPLIST=1|0                        应用列表是否存在且可读
#         APPS=<数量>                        应用列表行数（不输出包名）
#         USB=1|0                            当前数据线连接状态
#         USB_DETECT=1|0                     USB 识别来源（sysfs/dumpsys）是否可用
#         WATCHER=1|0                        监听进程是否存活
#         WATCHER_PID=<pid|空>               只读扫描得到的监听进程号
#         WATCHER_NEEDED=1|0                 当前配置是否要求监听
#         FOREGROUND=1|0                     能否识别当前前台应用（不输出包名）
#         MANAGER=kernelsu|magisk|apatch|unknown
#       health 不创建目录、不写文件、不回写 watcher.pid、不修改系统设置。
#
# 持久化：HEALTH_EVENTS_FILE，默认 $STATE_DIR/health_events.log，
#         最多保留 100 行，权限 600；每次事件只含 epoch、原因码、ADB、USB。
# 测试钩子：HEALTH_EVENTS_FILE、HEALTH_ADB_ROOT（默认 /data/adb）；
#           DISABLE_ADB_DATA_DIR / DISABLE_ADB_EXPORT_DIR / USB_SYSFS_ROOT
#           沿用 common.sh 的约定。
# =========================================================

# 若调用方没有加载 common.sh，也保证事件路径有一个安全默认值。
if [ -z "${STATE_DIR:-}" ]; then
    STATE_DIR="${DATA_DIR:-/data/adb/disable_adb_inte}/state"
fi
if [ -z "${HEALTH_EVENTS_FILE:-}" ]; then
    HEALTH_EVENTS_FILE="$STATE_DIR/health_events.log"
fi
HEALTH_ADB_ROOT="${HEALTH_ADB_ROOT:-/data/adb}"
# 回车符常量，读取历史/配置文件时清除可能残留的 CRLF 行尾。
HEALTH_CR=$(printf '\r')

# 原因码校验：英文开头，只允许字母、数字、下划线和连字符，最长 48 字符。
# 不允许点号，因此包名（com.example.app）无法通过校验。
# _health_reason_ok：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
_health_reason_ok() {
    _hrc_r="${1:-}"
    [ -n "$_hrc_r" ] || return 1
    [ "${#_hrc_r}" -le 48 ] || return 1
    case "$_hrc_r" in
        [A-Za-z]*) ;;
        *) return 1 ;;
    esac
    case "$_hrc_r" in
        *[!A-Za-z0-9_-]*) return 1 ;;
    esac
    return 0
}

# 状态值校验：只接受 0、1、unknown，其它内容一律归一为 unknown。
# _health_value_ok：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
_health_value_ok() {
    case "${1:-}" in
        0|1|unknown) return 0 ;;
    esac
    return 1
}

# 记录一条事件，新事件放在最前，文件最多保留 100 行。
# 参数：$1=英文原因码，$2=ADB 值，$3=USB 值。
# 说明：只应由 watcher 在 USB/ADB/保护/锁屏等状态变化时调用；
#       这里不判断状态是否变化，也不接收包名等隐私字段。
record_event() {
    _hre_reason="${1:-}"
    _hre_adb="${2:-}"
    _hre_usb="${3:-}"

    _health_reason_ok "$_hre_reason" || return 2
    if ! _health_value_ok "$_hre_adb"; then _hre_adb=unknown; fi
    if ! _health_value_ok "$_hre_usb"; then _hre_usb=unknown; fi

    [ -d "$STATE_DIR" ] || mkdir -p "$STATE_DIR" 2>/dev/null || return 1

    _hre_ts=$(date +%s 2>/dev/null | tr -d '\r\n ')
    case "$_hre_ts" in
        ''|*[!0-9]*) _hre_ts=0 ;;
    esac
    _hre_line="$_hre_ts|$_hre_reason|$_hre_adb|$_hre_usb"
    _hre_tmp="$HEALTH_EVENTS_FILE.tmp.$$"

    {
        printf '%s\n' "$_hre_line"
        if [ -r "$HEALTH_EVENTS_FILE" ]; then
            head -n 99 "$HEALTH_EVENTS_FILE" 2>/dev/null
        fi
    } > "$_hre_tmp" 2>/dev/null || {
        rm -f "$_hre_tmp" 2>/dev/null
        return 1
    }
    chmod 600 "$_hre_tmp" 2>/dev/null || true
    mv -f "$_hre_tmp" "$HEALTH_EVENTS_FILE" 2>/dev/null || {
        rm -f "$_hre_tmp" 2>/dev/null
        return 1
    }
    return 0
}

# 输出合法事件：每行 epoch|reason|adb|usb，最新在前，最多 100 行。
# 会过滤被手工改动、格式错误或含非法原因码的行，避免把包名等内容输出。
events_list() {
    [ -r "$HEALTH_EVENTS_FILE" ] || return 0
    _hel_n=0
    while IFS='|' read -r _hel_ts _hel_reason _hel_adb _hel_usb || [ -n "$_hel_ts" ]; do
        # 兼容被 CRLF 编辑器写坏的行尾。
        _hel_ts=${_hel_ts%"$HEALTH_CR"}
        _hel_reason=${_hel_reason%"$HEALTH_CR"}
        _hel_adb=${_hel_adb%"$HEALTH_CR"}
        _hel_usb=${_hel_usb%"$HEALTH_CR"}

        case "$_hel_ts" in
            ''|*[!0-9]*) continue ;;
        esac
        _health_reason_ok "$_hel_reason" || continue
        case "$_hel_adb" in
            0|1|unknown) ;;
            *) continue ;;
        esac
        case "$_hel_usb" in
            0|1|unknown) ;;
            *) continue ;;
        esac

        printf '%s|%s|%s|%s\n' "$_hel_ts" "$_hel_reason" "$_hel_adb" "$_hel_usb"
        _hel_n=$((_hel_n + 1))
        if [ "$_hel_n" -ge 100 ]; then
            break
        fi
    done < "$HEALTH_EVENTS_FILE"
    return 0
}

# 清空事件历史；文件不存在也视为成功。
# events_clear：结束当前工作或清理旧状态。检查操作针对的是页面、临时数据还是持久配置。
events_clear() {
    rm -f "$HEALTH_EVENTS_FILE" 2>/dev/null || true
    if [ -e "$HEALTH_EVENTS_FILE" ]; then
        echo "CLEARED=0"
        return 1
    fi
    echo "CLEARED=1"
    return 0
}

# 选择事件导出目录：优先复用 common.sh 的 export_dir()，
# 测试/自定义环境没有加载 common.sh 时按同样顺序回退。
# _health_export_dir：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
_health_export_dir() {
    _hed_dir=""
    if command -v export_dir >/dev/null 2>&1; then
        _hed_dir=$(export_dir 2>/dev/null)
    fi
    if [ -z "$_hed_dir" ]; then
        if [ -n "${DISABLE_ADB_EXPORT_DIR:-}" ]; then
            _hed_dir="$DISABLE_ADB_EXPORT_DIR"
        elif [ -d /storage/emulated/0/Download ]; then
            _hed_dir=/storage/emulated/0/Download
        elif [ -d /sdcard/Download ]; then
            _hed_dir=/sdcard/Download
        else
            _hed_dir=/data/local/tmp
        fi
    fi
    printf '%s' "$_hed_dir"
}

# 将事件导出到 Download（或配置的导出目录），输出 EVENTS=<路径>。
# 安全措施：
#   - 只用固定的文件名前缀 + 纯数字时间戳，不接受任意路径参数；
#   - 用 set -C（noclobber）创建，已存在或为符号链接时不覆盖；
#   - 只写入经过 events_list 过滤的合法事件，不写包名；
#   - 导出目录不可写时才回退 /data/local/tmp，并把最终路径输出给调用方。
# events_export：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
events_export() {
    _hee_ts=$(date '+%Y%m%d-%H%M%S' 2>/dev/null | tr -d '\r\n ')
    case "$_hee_ts" in
        ''|*[!0-9-]*) _hee_ts=$(date +%s 2>/dev/null | tr -d '\r\n ') ;;
    esac
    case "$_hee_ts" in
        ''|*[!0-9-]*) _hee_ts=0 ;;
    esac

    _hee_dir=$(_health_export_dir)
    _hee_dir=$(printf '%s' "$_hee_dir" | tr -d '\r\n')
    case "$_hee_dir" in
        */) _hee_dir=${_hee_dir%/} ;;
    esac
    [ -n "$_hee_dir" ] || _hee_dir=/data/local/tmp

    _hee_seen=""
    for _hee_base in "$_hee_dir" /data/local/tmp; do
        [ -n "$_hee_base" ] || continue
        if [ "$_hee_base" = "$_hee_seen" ]; then
            continue
        fi
        _hee_seen="$_hee_base"
        mkdir -p "$_hee_base" 2>/dev/null || continue

        _hee_i=0
        while [ "$_hee_i" -lt 50 ]; do
            if [ "$_hee_i" -eq 0 ]; then
                _hee_name="disable_adb_inte-events-$_hee_ts.txt"
            else
                _hee_name="disable_adb_inte-events-$_hee_ts-$_hee_i.txt"
            fi
            _hee_out="$_hee_base/$_hee_name"
            if ( set -C; events_list > "$_hee_out" ) 2>/dev/null; then
                chmod 644 "$_hee_out" 2>/dev/null || true
                echo "EVENTS=$_hee_out"
                return 0
            fi
            _hee_i=$((_hee_i + 1))
        done
    done

    echo "events export failed" >&2
    return 1
}

# 只读获取当前 euid；先尝试 id -u，再兼容输出 uid=0(...) 的老式 id。
_health_uid() {
    _hhu_uid=$(id -u 2>/dev/null | tr -d '\r\n ')
    case "$_hhu_uid" in
        ''|*[!0-9]*)
            _hhu_uid=$(id 2>/dev/null | tr -d '\r\n' | sed -n 's/.*uid=\([0-9][0-9]*\).*/\1/p' | head -n 1)
            ;;
    esac
    printf '%s' "$_hhu_uid"
}

# USB 识别来源探测：只要存在可读的 sysfs 节点或 dumpsys usb 有输出，
# 就认为 USB 识别能力可用。仅读取，不缓存、不修改任何状态。
_health_usb_detect() {
    _hud_root="${USB_SYSFS_ROOT:-/sys/class/power_supply}"
    for _hud_f in \
        "$_hud_root/usb/connected" \
        "$_hud_root/pc_port/connected" \
        "$_hud_root/usb/typec_connected" \
        "$_hud_root/pc_port/typec_connected" \
        "$_hud_root/usb/connected_to_source" \
        "$_hud_root/usb/otg_online" \
        "$_hud_root/usb/online" \
        "$_hud_root/pc_port/online" \
        "$_hud_root/usb/typec_online" \
        "$_hud_root/pc_port/typec_online"
    do
        if [ -r "$_hud_f" ]; then return 0; fi
    done

    if [ -d "$_hud_root" ]; then
        for _hud_d in "$_hud_root"/*; do
            [ -d "$_hud_d" ] || continue
            case "${_hud_d##*/}" in
                *usb*|*pc_port*|*typec*|*otg*) ;;
                *) continue ;;
            esac
            for _hud_leaf in connected typec_connected online; do
                if [ -r "$_hud_d/$_hud_leaf" ]; then return 0; fi
            done
        done
    fi

    # 旧版/部分厂商的 android_usb 节点（路径由内核固定，不跟随测试根目录）。
    for _hud_f in \
        /sys/class/android_usb/android0/state \
        /sys/class/android_usb/android0/connected \
        /sys/devices/virtual/android_usb/android0/state
    do
        if [ -r "$_hud_f" ]; then return 0; fi
    done

    if dumpsys usb 2>/dev/null | head -n 1 | grep -q .; then
        return 0
    fi
    return 1
}

# 只读获取监听进程号：先核对 PID 文件，再只读扫描真实的 usb_watch.sh 进程。
# 注意：不调用 watcher_alive，因为它可能把 PID 回写到 watcher.pid，
#       而 health 必须保证零副作用。
# _health_watcher_pid：检查或管理监听状态。监听是接收变化提醒的过程，与是否允许调试是两回事。
_health_watcher_pid() {
    _hwp_pid=""
    if command -v watcher_pid >/dev/null 2>&1; then
        _hwp_pid=$(watcher_pid 2>/dev/null) || _hwp_pid=""
    elif [ -n "${WATCHER_PID_FILE:-}" ] && [ -r "$WATCHER_PID_FILE" ]; then
        read -r _hwp_pid < "$WATCHER_PID_FILE" 2>/dev/null || _hwp_pid=""
    fi
    case "$_hwp_pid" in
        ''|*[!0-9]*) _hwp_pid="" ;;
    esac
    if [ -n "$_hwp_pid" ]; then
        if kill -0 "$_hwp_pid" 2>/dev/null; then
            if [ -r "/proc/$_hwp_pid/cmdline" ]; then
                if tr '\0' ' ' < "/proc/$_hwp_pid/cmdline" 2>/dev/null | grep -q 'usb_watch.sh'; then
                    printf '%s' "$_hwp_pid"
                    return 0
                fi
            else
                printf '%s' "$_hwp_pid"
                return 0
            fi
        fi
    fi

    if command -v watcher_find_pid >/dev/null 2>&1; then
        _hwp_scan=$(watcher_find_pid 2>/dev/null) || _hwp_scan=""
        case "$_hwp_scan" in
            ''|*[!0-9]*) ;;
            *)
                printf '%s' "$_hwp_scan"
                return 0
                ;;
        esac
    fi
    return 1
}

# 管理器检测：只按固定目录判断，不执行管理器可执行文件，避免副作用。
_health_manager() {
    # 升级框架后旧目录可能仍存在。运行环境明确声明的框架比目录名更可靠。
    if [ "${HEALTH_ADB_ROOT:-/data/adb}" = /data/adb ];then
        if [ -n "${KSU_VER_CODE:-}${KSU_VER:-}${KSU:-}" ];then printf kernelsu;return 0;fi
        if [ -n "${APATCH_VER_CODE:-}${APATCH_VER:-}${APATCH:-}" ];then printf apatch;return 0;fi
        if [ -n "${MAGISK_VER_CODE:-}${MAGISK_VER:-}" ];then printf magisk;return 0;fi
    fi
    _hmm_root="${HEALTH_ADB_ROOT:-/data/adb}"
    if [ -d "$_hmm_root/ksu" ]; then
        printf 'kernelsu'
        return 0
    fi
    if [ -d "$_hmm_root/ap" ] || [ -d "$_hmm_root/apd" ]; then
        printf 'apatch'
        return 0
    fi
    if [ -d "$_hmm_root/magisk" ]; then
        printf 'magisk'
        return 0
    fi
    printf 'unknown'
    return 0
}

# 只读自检：逐行输出 KEY=VALUE，不创建目录、不写文件、不改系统设置。
# 前台包名和应用列表内容都不会出现在输出中，只报告“识别/数量”。
# health_report：为定位问题整理运行信息。记录只代表采样当时，不能替代最新回读。
health_report() {
    _hr_uid=$(_health_uid)
    if [ "$_hr_uid" = "0" ]; then
        echo "ROOT=1"
    else
        echo "ROOT=0"
    fi

    if [ -n "${CONFIG:-}" ] && [ -r "$CONFIG" ]; then
        echo "CONFIG=1"
    else
        echo "CONFIG=0"
    fi

    _hr_applist=0
    _hr_apps=0
    if [ -n "${APP_LIST_FILE:-}" ] && [ -r "$APP_LIST_FILE" ]; then
        _hr_applist=1
        _hr_apps=$(wc -l < "$APP_LIST_FILE" 2>/dev/null | tr -d '\r\n ')
        case "$_hr_apps" in
            ''|*[!0-9]*) _hr_apps=0 ;;
        esac
    fi
    echo "APPLIST=$_hr_applist"
    echo "APPS=$_hr_apps"

    _hr_usb=$(usb_state 2>/dev/null | tr -d '\r\n ')
    case "$_hr_usb" in
        1|0) ;;
        *) _hr_usb=0 ;;
    esac
    echo "USB=$_hr_usb"
    if _health_usb_detect; then
        echo "USB_DETECT=1"
    else
        echo "USB_DETECT=0"
    fi

    _hr_wpid=$(_health_watcher_pid 2>/dev/null) || _hr_wpid=""
    if [ -n "$_hr_wpid" ]; then
        echo "WATCHER=1"
        echo "WATCHER_PID=$_hr_wpid"
    else
        echo "WATCHER=0"
        echo "WATCHER_PID="
    fi

    _hr_needed=0
    if command -v watcher_needed >/dev/null 2>&1; then
        if ( AUTO_SWITCH="${AUTO_SWITCH:-}"; watcher_needed ) >/dev/null 2>&1; then
            _hr_needed=1
        fi
    fi
    echo "WATCHER_NEEDED=$_hr_needed"

    _hr_pkg=$(foreground_pkg 2>/dev/null)
    case "$_hr_pkg" in
        ''|*[!A-Za-z0-9_.]*) echo "FOREGROUND=0" ;;
        *) echo "FOREGROUND=1" ;;
    esac

    echo "MANAGER=$(_health_manager)"
    return 0
}

# 预检（只读）：优先委托 runtime13 的完整体检；
# runtime13.sh 未加载时降级为基础只读检查，仍保证零副作用。
health_preflight() {
    if command -v r13_preflight >/dev/null 2>&1; then
        r13_preflight
        return $?
    fi
    health_report
    echo "PREFLIGHT=unknown"
    return 0
}

# 健康分（只读）：runtime13 未加载时输出 unknown。
health_score() {
    if command -v r13_health_score >/dev/null 2>&1; then
        r13_health_score
        return $?
    fi
    echo "HEALTH_SCORE=unknown"
    echo "HEALTH_BASIS=unavailable"
    return 0
}

# 子命令分发：ctl.sh 在 source 本文件后调用 health_cmd "$@"。
health_cmd() {
    _hc_cmd="${1:-}"
    case "$_hc_cmd" in
        health) health_report ;;
        events) events_list ;;
        events-clear) events_clear ;;
        events-export) events_export ;;
        preflight) health_preflight ;;
        score) health_score ;;
        *)
            echo "usage: ctl.sh {health|events|events-clear|events-export|preflight|score}" >&2
            return 2
            ;;
    esac
}
