#!/system/bin/sh
# SPDX-FileCopyrightText: 2026 zllsyyds
# 共享工具
# 其他脚本用点号加载这里的函数。连接状态、调试开关和 adbd 进程是三种不同信息；无线调试也可能使用同一进程。
# SPDX-License-Identifier: MIT
# =========================================================
# 公共函数库
# 被 service.sh / usb_watch.sh / ctl.sh 引用
# 调用方必须先设置 MODDIR
# 调用关系：不直接运行；由 service.sh、hotinstall.sh、bin/apply.sh、
#           bin/ctl.sh、bin/usb_watch.sh 通过 `. common.sh` 加载。
# 输入：依赖调用方设置 MODDIR；可选环境变量 DISABLE_ADB_DATA_DIR、
#       DISABLE_ADB_EXPORT_DIR、USB_SYSFS_ROOT（用于测试或自定义路径）。
# 输出：通过函数返回值/标准输出给调用方使用，不直接向用户打印。
# 依赖：系统 settings/ps/dumpsys/rmmod/base64 等命令；路径常量见下方定义。
# 修改注意：新增配置项时要同步 load_config 校验、config.prop 和 WebUI。
# =========================================================
#
# 【给第一次看代码的人】
# 这个文件本身不直接运行，它像一个“工具箱”：
#   - 里面写着很多函数（function），每个函数是一段可以重复执行的命令。
#   - 其它脚本用 `. "$MODDIR/bin/common.sh"` 把这个工具箱加载进来后，
#     就可以直接写函数名（例如 load_config）来执行对应的一串操作。
#   - “变量”是保存文字的盒子：定义时写 NAME=值，读取时写 $NAME。
#   - 下面所有路径默认都放在 /data/adb/disable_adb_inte，这样升级模块不会丢配置。
#   - 所有开关只认“开启 / 关闭”两个中文词，其它值会自动回退默认值。
#
# 本文件函数速查（按出现顺序）：
#   ensure_data_dir        创建数据/状态目录，首次运行时复制默认配置
#   load_config            读取 config.prop 到全局变量并校验取值
#   watcher_needed         判断总开关是否需要后台监听
#   settings_cmd           调用系统 settings 命令（带路径回退）
#   adb_get / dev_get      读取 USB 调试 / 开发者选项状态
#   set_adb / set_dev      修改 USB 调试 / 开发者选项状态
#   usb_functions_get      读取当前 USB 功能模式（如 mtp、mtp,adb）
#   apply_usb_mode         按 USB_MODE 配置尝试切换 USB 模式
#   usb_apply_named_mode   按指定模式切换 USB，并记录切换方案
#   usb_restore_mode       恢复切换前的 USB 功能
#   screen_locked          判断当前是否处于锁屏/熄屏状态
#   stay_awake_enable/restore  插线保持屏幕常亮与恢复原设置
#   usb_method_record/get  记录/读取最近一次 USB 切换方案
#   unload_modules         按配置卸载内核模块（默认 inte）
#   decode_base64_file     base64 解码（系统 base64 与各管理器 busybox 回退）
#   export_dir             选择日志/下载输出目录
#   export_logs            生成诊断日志文件
#   apply_state            按 USB 状态与应用保护状态执行自动规则
#   is_pkg_selected        判断包名是否在应用列表中
#   any_selected_running   判断是否有已选应用进程在运行
#   parse_pkg_from_line    从 dumpsys 输出行提取包名
#   foreground_pkg         获取当前前台应用包名
#   app_guard_active       判断是否命中应用保护
#   value_is_on            判断 sysfs 文本是否表示连接/开启
#   usb_state              判断数据线是否连接（多路径回退）
#   watcher_pid / watcher_alive / watcher_find_pid  读取/校验/查找监听进程
#   stop_watcher           停止监听进程
#   cleanup_stray_watchers 清理没有 PID 记录的旧监听进程
#   start_watcher          按配置启动监听进程
# =========================================================

# 持久化数据目录：故意放在模块目录之外，模块升级/热安装替换目录时不会丢配置。
DATA_DIR="${DISABLE_ADB_DATA_DIR:-/data/adb/disable_adb_inte}"
CONFIG="$DATA_DIR/config.prop"          # 用户配置（KEY=VALUE，按数据读取）
APP_LIST_FILE="$DATA_DIR/applist.txt"   # WebUI 选择的包名列表，每行一个包名
STATE_DIR="$DATA_DIR/state"             # 运行状态、监听日志、下载临时文件
WATCHER="$MODDIR/bin/usb_watch.sh"      # 后台监听脚本绝对路径
WATCHER_PID_FILE="$STATE_DIR/watcher.pid"
WATCHER_LOG="$STATE_DIR/watcher.log"
USB_PREV_FILE="$STATE_DIR/usb_prev_functions"   # 自动切换前保存的 USB 功能列表
USB_METHOD_FILE="$STATE_DIR/usb_mode.method"    # 最近一次 USB 模式切换使用的方案
USB_FUNCS_CACHE_FILE="$STATE_DIR/usb_functions.cache"  # 最近一次读取到的 USB 功能缓存
STAY_ON_PREV_FILE="$STATE_DIR/stay_on_prev"     # 插线常亮前的 stay_on 设置值
# 允许测试环境覆盖 sysfs 路径，便于在非 Android 环境做单元测试。
USB_SYSFS_ROOT="${USB_SYSFS_ROOT:-/sys/class/power_supply}"

# 兼容不同品牌/机型与不同 root 管理器（KernelSU、Magisk、APatch 及其分支）的命令路径。
# 这些目录不存在也不会出错，只是作为 PATH 的候选项。
PATH="$PATH:/system/bin:/system/xbin:/vendor/bin:/data/adb/ksu/bin:/data/adb/magisk:/data/adb/ap/bin:/data/adb/apd/bin"
export PATH
# 回车符常量：用于清理 Windows 记事本编辑配置时残留的行尾 \r。
# 只计算一次，避免在每轮监听循环中反复启动外部命令。
CR=$(printf '\r')

# 确保持久化数据目录存在：配置与应用列表放在模块目录之外，
# 这样模块升级或热安装替换模块目录时不会丢失用户设置。
# 确保持久化数据目录、状态目录存在，并在首次运行时从模块自带配置复制一份。
# 注意：只做“不存在才复制”，不会覆盖用户已经修改过的配置。
# 参数：无
# 返回：无（目录创建失败时静默忽略，后面读取配置会走默认值）
ensure_data_dir() {
    [ -d "$STATE_DIR" ] || mkdir -p "$DATA_DIR" "$STATE_DIR" 2>/dev/null
    if [ ! -s "$CONFIG" ];then
        for candidate25 in "$DATA_DIR/upgrade.last/config.prop" "$DATA_DIR/upgrade.prev/config.prop";do
            valid_backup26 "$candidate25" || continue
            (umask 077; cp "$candidate25" "$CONFIG.restore.$$" && chmod 600 "$CONFIG.restore.$$" && mv -f "$CONFIG.restore.$$" "$CONFIG") && break
            rm -f "$CONFIG.restore.$$"
        done
    fi
    if [ ! -s "$CONFIG" ] && [ -f "$MODDIR/config.prop" ]; then
        cp "$MODDIR/config.prop" "$CONFIG" 2>/dev/null || true
        chmod 600 "$CONFIG" 2>/dev/null || true
    fi
}

# 读取配置：先赋默认值，再用 config.prop 覆盖；所有布尔开关只接受“开启/关闭”。
# 调用方应保证 MODDIR 与 DATA_DIR 已设置（由本文件顶部完成）。
# 参数：无
# 返回：无；结果保存在 AUTO_SWITCH / PLUG_ADB_ON / ... 这些全局变量里。
# 为什么先给默认值：如果配置文件丢了、被删了或某一行写错，脚本仍然能正常工作。
# load_config：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
load_config() {
    ensure_data_dir
    AUTO_SWITCH=开启
    PLUG_ADB_ON=开启
    UNPLUG_ADB_OFF=开启
    APP_GUARD=开启
    has_mode_key=0
    USB_MODE=keep
    RESTORE_USB_MODE=关闭
    APP_GUARD_MODE=blacklist
    APP_GUARD_USB_MODE=keep
    LOCK_CLOSE_ADB=关闭
    STOP_ADBD=关闭
    ADB_TIMEOUT=0
    PLUG_KEEP_AWAKE=关闭
    UNPLUG_DELAY=0
    BOOT_UNLOAD_INTE=开启
    BOOT_CLOSE_ADB=开启
    BOOT_CLOSE_DEV=开启
    UNLOAD_MODULES=inte

    # 清空 v1.0.2/v1.0.3 的旧 USB 模式布尔变量，避免多次 load_config 时残留旧值。
    AUTO_MTP= AUTO_PTP= AUTO_RNDIS= AUTO_NCM= AUTO_MIDI= AUTO_AUDIO= AUTO_UVC=

    if [ -f "$CONFIG" ]; then
        while IFS= read -r cfg_line || [ -n "$cfg_line" ]; do
            cfg_line=${cfg_line%"$CR"}
            case "$cfg_line" in ''|\#*) continue;; *=*) ;; *) continue;; esac
            cfg_key=${cfg_line%%=*};cfg_val=${cfg_line#*=}
            case "$cfg_val" in
                \"*\") cfg_val=${cfg_val#\"};cfg_val=${cfg_val%\"};;
                \'*\') cfg_val=${cfg_val#\'};cfg_val=${cfg_val%\'};;
            esac
            case "$cfg_key" in
                AUTO_SWITCH) AUTO_SWITCH="$cfg_val";;
                PLUG_ADB_ON) PLUG_ADB_ON="$cfg_val";;
                UNPLUG_ADB_OFF) UNPLUG_ADB_OFF="$cfg_val";;
                USB_MODE) has_mode_key=1; USB_MODE="$cfg_val";;
                RESTORE_USB_MODE) RESTORE_USB_MODE="$cfg_val";;
                APP_GUARD) APP_GUARD="$cfg_val";;
                APP_GUARD_MODE) APP_GUARD_MODE="$cfg_val";;
                APP_GUARD_USB_MODE) APP_GUARD_USB_MODE="$cfg_val";;
                LOCK_CLOSE_ADB) LOCK_CLOSE_ADB="$cfg_val";;
                STOP_ADBD) STOP_ADBD="$cfg_val";;
                ADB_TIMEOUT) ADB_TIMEOUT="$cfg_val";;
                PLUG_KEEP_AWAKE) PLUG_KEEP_AWAKE="$cfg_val";;
                UNPLUG_DELAY) UNPLUG_DELAY="$cfg_val";;
                BOOT_UNLOAD_INTE) BOOT_UNLOAD_INTE="$cfg_val";;
                UNLOAD_MODULES) UNLOAD_MODULES="$cfg_val";;
                BOOT_CLOSE_ADB) BOOT_CLOSE_ADB="$cfg_val";;
                BOOT_CLOSE_DEV) BOOT_CLOSE_DEV="$cfg_val";;
                AUTO_MTP) AUTO_MTP="$cfg_val";;
                AUTO_PTP) AUTO_PTP="$cfg_val";;
                AUTO_RNDIS) AUTO_RNDIS="$cfg_val";;
                AUTO_NCM) AUTO_NCM="$cfg_val";;
                AUTO_MIDI) AUTO_MIDI="$cfg_val";;
                AUTO_AUDIO) AUTO_AUDIO="$cfg_val";;
                AUTO_UVC) AUTO_UVC="$cfg_val";;
            esac
        done < "$CONFIG"
    fi

    # 去掉配置值末尾可能存在的回车符（CRLF 文件兼容），保证开关判断稳定。
    AUTO_SWITCH=${AUTO_SWITCH%"$CR"}
    PLUG_ADB_ON=${PLUG_ADB_ON%"$CR"}
    UNPLUG_ADB_OFF=${UNPLUG_ADB_OFF%"$CR"}
    APP_GUARD=${APP_GUARD%"$CR"}
    USB_MODE=${USB_MODE%"$CR"}
    RESTORE_USB_MODE=${RESTORE_USB_MODE%"$CR"}
    APP_GUARD_MODE=${APP_GUARD_MODE%"$CR"}
    APP_GUARD_USB_MODE=${APP_GUARD_USB_MODE%"$CR"}
    LOCK_CLOSE_ADB=${LOCK_CLOSE_ADB%"$CR"}
    STOP_ADBD=${STOP_ADBD%"$CR"}
    ADB_TIMEOUT=${ADB_TIMEOUT%"$CR"}
    PLUG_KEEP_AWAKE=${PLUG_KEEP_AWAKE%"$CR"}
    UNPLUG_DELAY=${UNPLUG_DELAY%"$CR"}
    AUTO_MTP=${AUTO_MTP%"$CR"}
    AUTO_PTP=${AUTO_PTP%"$CR"}
    AUTO_RNDIS=${AUTO_RNDIS%"$CR"}
    AUTO_NCM=${AUTO_NCM%"$CR"}
    AUTO_MIDI=${AUTO_MIDI%"$CR"}
    AUTO_AUDIO=${AUTO_AUDIO%"$CR"}
    AUTO_UVC=${AUTO_UVC%"$CR"}
    BOOT_UNLOAD_INTE=${BOOT_UNLOAD_INTE%"$CR"}
    BOOT_CLOSE_ADB=${BOOT_CLOSE_ADB%"$CR"}
    BOOT_CLOSE_DEV=${BOOT_CLOSE_DEV%"$CR"}
    UNLOAD_MODULES=${UNLOAD_MODULES%"$CR"}

    # 只接受 开启 / 关闭，异常值回落到默认值
    case "$AUTO_SWITCH" in 开启|关闭) ;; *) AUTO_SWITCH=开启 ;; esac
    case "$PLUG_ADB_ON" in 开启|关闭) ;; *) PLUG_ADB_ON=开启 ;; esac
    case "$UNPLUG_ADB_OFF" in 开启|关闭) ;; *) UNPLUG_ADB_OFF=开启 ;; esac
    case "$APP_GUARD" in 开启|关闭) ;; *) APP_GUARD=开启 ;; esac
    case "$USB_MODE" in
        keep|mtp|ptp|rndis|ncm|midi|audio_source|uvc) ;;
        *) USB_MODE=keep ;;
    esac
    case "$RESTORE_USB_MODE" in 开启|关闭) ;; *) RESTORE_USB_MODE=关闭 ;; esac
    case "$APP_GUARD_MODE" in blacklist|whitelist) ;; *) APP_GUARD_MODE=blacklist ;; esac
    case "$APP_GUARD_USB_MODE" in
        keep|mtp|ptp|rndis|ncm|midi|audio_source|uvc) ;;
        *) APP_GUARD_USB_MODE=keep ;;
    esac
    case "$LOCK_CLOSE_ADB" in 开启|关闭) ;; *) LOCK_CLOSE_ADB=关闭 ;; esac
    case "$STOP_ADBD" in 开启|关闭) ;; *) STOP_ADBD=关闭 ;; esac
    case "$PLUG_KEEP_AWAKE" in 开启|关闭) ;; *) PLUG_KEEP_AWAKE=关闭 ;; esac
    case "$ADB_TIMEOUT" in 0?*) ADB_TIMEOUT=$(printf '%s' "$ADB_TIMEOUT" | sed 's/^0*//');; esac
    case "$ADB_TIMEOUT" in
        ''|*[!0-9]*) ADB_TIMEOUT=0 ;;
        *) [ "$ADB_TIMEOUT" -le 1440 ] || ADB_TIMEOUT=1440 ;;
    esac
    case "$UNPLUG_DELAY" in 0?*) UNPLUG_DELAY=$(printf '%s' "$UNPLUG_DELAY" | sed 's/^0*//');; esac
    case "$UNPLUG_DELAY" in
        ''|*[!0-9]*) UNPLUG_DELAY=0 ;;
        *) [ "$UNPLUG_DELAY" -le 300 ] || UNPLUG_DELAY=300 ;;
    esac
    case "$BOOT_UNLOAD_INTE" in 开启|关闭) ;; *) BOOT_UNLOAD_INTE=开启 ;; esac
    case "$BOOT_CLOSE_ADB" in 开启|关闭) ;; *) BOOT_CLOSE_ADB=开启 ;; esac
    case "$BOOT_CLOSE_DEV" in 开启|关闭) ;; *) BOOT_CLOSE_DEV=开启 ;; esac

    # 兼容旧配置：如果 config.prop 没有 USB_MODE 行，但旧版本开启了某个模式开关，
    # 就把它迁移为新的 USB_MODE 值，并写回配置文件一次（后续 WebUI 也能读到）。
    if [ -f "$CONFIG" ] && [ "$has_mode_key" = 0 ]; then
        legacy=keep
        [ "$AUTO_MTP" = "开启" ] && legacy=mtp
        [ "$legacy" = "keep" ] && [ "$AUTO_PTP" = "开启" ] && legacy=ptp
        [ "$legacy" = "keep" ] && [ "$AUTO_RNDIS" = "开启" ] && legacy=rndis
        [ "$legacy" = "keep" ] && [ "$AUTO_NCM" = "开启" ] && legacy=ncm
        [ "$legacy" = "keep" ] && [ "$AUTO_MIDI" = "开启" ] && legacy=midi
        [ "$legacy" = "keep" ] && [ "$AUTO_AUDIO" = "开启" ] && legacy=audio_source
        [ "$legacy" = "keep" ] && [ "$AUTO_UVC" = "开启" ] && legacy=uvc
        if [ "$legacy" != "keep" ]; then
            USB_MODE="$legacy"
            printf '\nUSB_MODE=%s\n' "$legacy" >> "$CONFIG" 2>/dev/null || true
        fi
    fi

    # 开机卸载的内核模块名列表：默认 inte，支持空格/逗号分隔
    [ -n "$UNLOAD_MODULES" ] || UNLOAD_MODULES=inte
    case "$UNLOAD_MODULES" in *,*) UNLOAD_MODULES=$(printf '%s' "$UNLOAD_MODULES" | tr ',' ' ');;esac
}

# 是否还需要后台监听进程：
# 自动开关总开关开启，且插拔线或应用保护至少有一项开启时才需要监听。
# AUTO_SWITCH 是总开关：关闭后监听服务必须停止，所有自动功能暂停；
# 重新开启后由 service.sh / WebUI / ctl.sh 自动恢复监听。
# 返回：0 表示需要监听，1 表示不需要。
# watcher_needed：检查或管理监听状态。监听是接收变化提醒的过程，与是否允许调试是两回事。
watcher_needed() {
    [ "${1:-}" = loaded25 ] || mode_read
    case "$run_mode" in readonly|demo|manual|maintenance)return 1;;esac
    [ "$AUTO_SWITCH" = "开启" ] || return 1
    return 0
}

. "$MODDIR/bin/suite.sh"
. "$MODDIR/bin/plus.sh"
. "$MODDIR/bin/limits.sh"
. "$MODDIR/bin/modes.sh"
# feature modules. Kept optional so upgrades from older
# snapshots and partial test copies still load the base helpers.
for _adb_mod13 in rules13.sh runtime13.sh integrity13.sh; do
    [ -f "$MODDIR/bin/$_adb_mod13" ] && . "$MODDIR/bin/$_adb_mod13"
done
# 统一调用系统 settings 命令：优先依赖 PATH，找不到时回退到 /system/bin。
# 参数：和 settings 命令完全相同，例如 get global adb_enabled
# 返回：settings 命令的退出码（找不到命令时返回 127）。
settings_cmd() {
    if command -v settings >/dev/null 2>&1; then
        settings "$@"
    elif [ -x /system/bin/settings ]; then
        /system/bin/settings "$@"
    else
        return 127
    fi
}

# 读取当前 USB 调试开关状态（1/0/空字符串），去掉换行和空格便于比较。
# 参数：无
# 返回：通过标准输出打印 1、0 或空字符串。
# adb_reader：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
adb_reader(){
    if [ "$1" = cmd ];then
        command -v cmd >/dev/null 2>&1 || return 1
        adb_value=$(cmd settings get global adb_enabled 2>/dev/null) || return 1
    else
        adb_value=$(settings_cmd get global adb_enabled 2>/dev/null) || return 1
    fi
    adb_value=${adb_value%"$CR"}
    case "$adb_value" in *' '*) adb_value=$(printf '%s' "$adb_value" | tr -d ' ');;esac
    case "$adb_value" in 0|1)printf '%s' "$adb_value";;*)return 1;;esac
}
adb_get() {
    # Only remember a working read path. No extra persistent process or probe on success.
    reader8=settings
    if [ -s "$STATE_DIR/reader.v1" ];then read -r reader8 < "$STATE_DIR/reader.v1" || reader8=settings;fi
    if [ "$reader8" = cmd ];then
        if adb_reader cmd;then return 0;fi
        if adb_reader settings;then rm -f "$STATE_DIR/reader.v1";fi
    elif ! adb_reader settings && adb_reader cmd;then
        (umask 077;printf 'cmd\n' > "$STATE_DIR/reader.v1") 2>/dev/null || :
    fi
    return 0
}

# 读取当前开发者选项总开关状态（1/0/空字符串）。
# 参数：无
# 返回：通过标准输出打印 1、0 或空字符串。
dev_get() {
    settings_cmd get global development_settings_enabled 2>/dev/null | tr -d '\r\n '
}

# 只写模块运行事件，不抓 logcat。单个文件约 64 KiB，保留上一份。
# 日志存储仅影响全局、监听与故障摘要。不可用时禁写而非回落到磁盘。
ram28(){
    for mount28 in /dev/shm /dev;do
        [ -d "$mount28" ] && [ ! -L "$mount28" ] || continue
        awk -v m="$mount28" '$2==m&&$3=="tmpfs"{yes=1}END{exit !yes}' /proc/mounts || continue
        dir28="$mount28/disable_adb_inte.logs"
        if [ "$DATA_DIR" != /data/adb/disable_adb_inte ];then
            dir28="$dir28.$(printf '%s' "$DATA_DIR" | cksum | cut -d' ' -f1)"
        fi
        [ ! -L "$dir28" ] || continue
        [ -d "$dir28" ] || (umask 077;mkdir "$dir28") 2>/dev/null || continue
        [ "$(stat -c %u "$dir28")" = "$(id -u)" ] && chmod 700 "$dir28" && [ -w "$dir28" ] || continue
        printf '%s\n' "$dir28";return 0
    done
    return 1
}
journal29=${R13_JOURNAL:-$STATE_DIR/events11.jsonl}
faults29=${R13_FAULTS:-$STATE_DIR/faults13}
health29=${HEALTH_EVENTS_FILE:-$STATE_DIR/health_events.log}
resources29=${R13_RESOURCES:-$STATE_DIR/resources13}
maxlog29=${R13_JOURNAL_BYTES:-196608}
# logs28：为定位问题整理运行信息。记录只代表采样当时，不能替代最新回读。
logs28(){
    pref28=disk
    if [ -f "$DATA_DIR/logs28" ];then read -r pref28 < "$DATA_DIR/logs28" || pref28=none;fi
    if [ "$pref28" = "${last28:-}" ];then
        case "$pref28" in disk)return 0;;ram|volatile)[ -d "$LOG28" ] && [ ! -L "$LOG28" ] && return 0;;esac
    fi
    case "$pref28" in
      disk) LOG28=$STATE_DIR;;
      ram|volatile) LOG28=$(ram28) || LOG28=/dev/null;;
      *) LOG28=/dev/null;;
    esac
    HIST29=$STATE_DIR
    R13_JOURNAL=$journal29 R13_FAULTS=$faults29 HEALTH_EVENTS_FILE=$health29 R13_RESOURCES=$resources29
    case "$pref28" in
      disk|ram) ;;
      *) HIST29=$LOG28
         R13_JOURNAL="$HIST29/events11.jsonl" R13_FAULTS="$HIST29/faults13"
         HEALTH_EVENTS_FILE="$HIST29/health_events.log" R13_RESOURCES="$HIST29/resources13";;
    esac
    last28=$pref28
    GLOBAL_LOG="$LOG28/global.log"
    WATCHER_LOG="$LOG28/watcher.log"
}
retention29(){
    budget30=0 ttl29=0 limit29=65536 R13_JOURNAL_BYTES=$maxlog29
    if [ -s "$DATA_DIR/retention29" ];then
        read -r days29 kib29 total30 < "$DATA_DIR/retention29" || return 0
        case "$total30" in 256|512|1024|2048|4096)budget30=$total30;;esac
        case "$days29" in 0|1|3|7|14|30) ttl29=$days29;;esac
        case "$kib29" in 32|64|128|256)limit29=$((kib29*1024));R13_JOURNAL_BYTES=$limit29;;esac
    fi
}
expire29(){ (
    if [ "$budget30" -gt 0 ];then
        # Only prune completed rotations. Never unlink a live writer.
        used30=0
        for f30 in "$GLOBAL_LOG" "$WATCHER_LOG" "$R13_JOURNAL" "$LOG28/incident28" "$LOG28/faults" "$HIST29/activity27" "$HIST29/test31" "$HIST29/links" "$HIST29/observed.log" "$HIST29/inbox" "$HIST29/session.reports" "$R13_RESOURCES" "$HEALTH_EVENTS_FILE" "$R13_FAULTS" "$GLOBAL_LOG.1" "$R13_JOURNAL.1" "$R13_JOURNAL.2" "$R13_JOURNAL.3";do
            [ -f "$f30" ] && [ ! -L "$f30" ] || continue
            n30=$(stat -c %s "$f30" 2>/dev/null) || continue
            case "$n30" in ''|*[!0-9]*)continue;;esac
            if [ $((used30+n30)) -gt $((budget30*1024)) ];then
                case "$f30" in "$GLOBAL_LOG.1"|"$R13_JOURNAL".[123])rm -f "$f30" || exit 1;continue;;esac
            fi
            used30=$((used30+n30))
        done
    fi
    [ "$ttl29" -gt 0 ] || exit 0
    cutoff29=$(($(date +%s)-ttl29*86400))
    for file29 in "$GLOBAL_LOG" "$GLOBAL_LOG.1" "$WATCHER_LOG" "$LOG28/faults" "$LOG28/incident28" "$R13_JOURNAL" "$R13_JOURNAL.1" "$R13_JOURNAL.2" "$R13_JOURNAL.3" "$R13_FAULTS" "$HEALTH_EVENTS_FILE" "$HIST29/observed.log" "$HIST29/inbox" "$HIST29/session.reports" "$HIST29/activity27" "$HIST29/links" "$HIST29/test31" "$R13_RESOURCES";do
        [ -f "$file29" ] && [ ! -L "$file29" ] || continue
        time29=$(stat -c %Y "$file29" 2>/dev/null) || continue
        if [ "$time29" -lt "$cutoff29" ] 2>/dev/null;then rm -f "$file29" || exit 1;fi
    done
); }
logs28
retention29

FORCE_FILE="$STATE_DIR/force_off.v1"
# 完整诊断只在导出、诊断页和关闭验证时采集。绝不以 UID 推断 USB 是否可用。
# diag_prop：为定位问题整理运行信息。记录只代表采样当时，不能替代最新回读。
diag_prop() {
    dp=$(getprop "$1" 2>/dev/null)
    case "$dp" in ''|*[!a-zA-Z0-9_,.-]*) echo unknown;; *) printf '%.80s' "$dp";; esac
}
process_uid() {
    case "$1" in ''|*[!0-9]*) echo unknown;return;;esac
    duid=$(awk '/^Uid:/{print $3;exit}' "/proc/$1/status" 2>/dev/null)
    case "$duid" in ''|*[!0-9]*) echo unknown;; *) echo "$duid";;esac
}
adb_diag() (
    svcstate=$(diag_prop init.svc.adbd)
    apid=unknown
    for ap in $(pidof adbd 2>/dev/null);do
        case "$ap" in ''|*[!0-9]*) continue;;esac
        apid=$ap;break
    done
    wp=$(watcher_pid)
    mode=off
    if [ "$wp" = "$$" ] || watcher_matches "$wp"; then
        mode=unknown
        if [ -r "$STATE_DIR/events.mode" ] && read -r own val < "$STATE_DIR/events.mode" && [ "$own" = "$wp" ];then
            case "$val" in READY|SYSFS|POLL|HYBRID) mode=$val;;esac
        fi
    else wp=;fi
    printf 'MODULE_UID=%s\nWATCH_UID=%s\nEVENT_MODE=%s\nADBD_SERVICE=%s\nADBD_PID=%s\nADBD_UID=%s\nUSB_STATE=%s\nUSB_CONFIG=%s\n' \
      "$(process_uid "$$")" "$(process_uid "$wp")" "$mode" "$svcstate" "$apid" "$(process_uid "$apid")" "$(diag_prop sys.usb.state)" "$(diag_prop sys.usb.config)"
)
log_close() (
    global_log CHECK "phase=$1 switch=${2:-unknown} uid=$(process_uid "$$") service=$(diag_prop init.svc.adbd) usb=$(diag_prop sys.usb.state) config=$(diag_prop sys.usb.config)"
)
# global_log：为定位问题整理运行信息。记录只代表采样当时，不能替代最新回读。
global_log() { (
    if [ -s "$DATA_DIR/suite.v1" ];then
        suite_load
        case "$log_mode:$1" in
          2:*) exit 0;;
          1:WATCH|1:CTL|1:STATUS|1:CHECK) opts27; [ "$detail27" -gt "$(date +%s)" ] 2>/dev/null || exit 0;;
        esac
    fi
    [ -d "$STATE_DIR" ] || exit 0
    umask 077
    [ "$LOG28" != /dev/null ] || exit 0
    gl_size=$(wc -c 2>/dev/null < "$GLOBAL_LOG") || gl_size=0
    if [ "${gl_size:-0}" -ge "$limit29" ]; then
        mv -f "$GLOBAL_LOG" "$GLOBAL_LOG.1" 2>/dev/null || :
    fi
    printf '%s [%s] %.320s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$1" "$2" >> "$GLOBAL_LOG"
) 2>/dev/null || :; }

# 只在本次开机抑制自动开启；若 ROM 屏蔽 boot_id，使用 btime 作为启动标识。
boot_token() {
    if [ -r /proc/sys/kernel/random/boot_id ] && IFS= read -r bt_id < /proc/sys/kernel/random/boot_id && [ -n "$bt_id" ];then
        printf '%s' "$bt_id"
    else
        awk '$1=="btime"{print $2; exit}' /proc/stat 2>/dev/null
    fi
}
force_active() {
    [ ! -f "$DATA_DIR/usb.lock" ] || return 0
    [ -s "$FORCE_FILE" ] || return 1
    IFS= read -r held_boot < "$FORCE_FILE" || return 1
    [ -n "$held_boot" ] && [ "$held_boot" = "$(boot_token)" ]
}
# 只记录状态码，不把系统异常里的路径、包名和其他原文写入日志。
# adb_write：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
adb_write() {
    write_method=$1
    write_rc=0
    if [ "$write_method" = cmd ]; then
        write_reply=$(cmd settings put global adb_enabled "$2" 2>&1) || write_rc=$?
    else
        write_reply=$(settings_cmd put global adb_enabled "$2" 2>&1) || write_rc=$?
    fi
    case "$write_reply" in
        *Permission*|*denied*|*SecurityException*|*not\ allowed*) write_status=denied;;
        *Exception*|*Error*|*Failed*) write_status=error;;
        *) case "$write_rc" in 0) write_status=sent;;127) write_status=missing;;*) write_status=error;;esac;;
    esac
    global_log ADB "uid=$(process_uid "$$") method=$write_method target=$2 rc=$write_rc result=$write_status"
    [ "$write_status" = sent ]
}
# 同时保护安装、启动、快捷操作和监听器。最终成功与否由系统读回值决定。
# USB 与无线共用 adbd。无法核实无线状态时不停止服务。
# wireless_clear：处理无线调试相关信息。无线通道和数据线通道要分别判断，不能只看进程是否存在。
wireless_clear() {
    wifi_flag=$(settings_cmd get global adb_wifi_enabled 2>/dev/null) || return 1
    [ "$wifi_flag" = 0 ] || return 1
    for prop_name in persist.adb.tls_server.enable service.adb.tls.port service.adb.tcp.port persist.adb.tcp.port;do
        port_val=$(getprop "$prop_name" 2>/dev/null) || return 1
        case "$port_val" in ''|0|-1|false) ;; *) return 1;;esac
    done
}
# 保留现场信息，只有模块停止过且后续规则请求开启时才恢复。
# wifi_requested：处理无线调试相关信息。无线通道和数据线通道要分别判断，不能只看进程是否存在。
wifi_requested() {
    [ "$(settings_cmd get global adb_wifi_enabled 2>/dev/null)" = 1 ] && return 0
    case "$(diag_prop persist.adb.tls_server.enable)" in 1|true) return 0;;esac
    for prop in service.adb.tls.port service.adb.tcp.port persist.adb.tcp.port;do
        port=$(diag_prop "$prop")
        case "$port" in ''|*[!0-9]*|??????*) continue;;esac
        if [ "$port" -gt 0 ] && [ "$port" -le 65535 ];then return 0;fi
    done
    return 1
}
resume_owned_adbd() (
    owner_file="$STATE_DIR/adbd.stopped"
    [ -s "$owner_file" ] || exit 0
    read -r owner_boot ticket < "$owner_file" || exit 1
    if [ "$owner_boot" != "$(boot_token)" ];then rm -f "$owner_file";exit 0;fi
    reason_start=$1
    case "$reason_start" in
        wireless) wifi_requested || exit 1;;
        auto|manual)
            [ "$(adb_get)" = 1 ] && ! force_active || exit 1
            if [ "$reason_start" = auto ];then
                [ "$(usb_state)" = 1 ] && [ "$(watcher_pid)" = "$$" ] || exit 1
                if [ -r "$STATE_DIR/manual.v1" ] && read -r act stamp < "$STATE_DIR/manual.v1" && [ "$act" = 0 ];then exit 1;fi
            fi;;
        *) exit 1;;
    esac
    [ ! -e "$MODDIR/disable" ] && [ ! -e "$MODDIR/remove" ] || exit 1
    rc=observe
    if [ "$(diag_prop init.svc.adbd)" = stopped ];then
        setprop ctl.start adbd 2>/dev/null; rc=$?
    fi
    sleep 0.25 2>/dev/null || sleep 1
    state_now=$(diag_prop init.svc.adbd)
    pid_now=$(adbd_pid)
    if [ "$state_now" = running ] && [ -n "$pid_now" ];then
        sleep 0.15 2>/dev/null || sleep 1
        if [ "$(diag_prop init.svc.adbd)" = running ] && [ "$(adbd_pid)" = "$pid_now" ];then
            if read -r newer tag < "$owner_file" && [ "$newer:$tag" = "$owner_boot:$ticket" ];then
                rm -f "$owner_file"
            fi
            global_log ADBD "resume=$reason_start rc=$rc verified=running pid=$pid_now"
            exit 0
        fi
    fi
    global_log ADBD "resume=$reason_start rc=$rc unconfirmed=$state_now pid=${pid_now:-unknown}"
    exit 1
)
# 分开检查服务和进程。无线、开关状态不明确时不停止。
adbd_pid() {
    pids=$(pidof adbd 2>/dev/null) || return 1
    case "$pids" in ''|0*|1|*[!0-9]*) return 1;; esac
    printf '%s' "$pids"
}
adbd_fallback() (
    [ "${STOP_ADBD:-关闭}" = 开启 ] || exit 0
    source_kind=$1
    initial_usb=$2
    initial_switch=$3
    skip_stop(){ global_log ADBD "source=$source_kind skip=$1";exit 0; }
    case "$initial_switch" in 0|1) ;;*) skip_stop unknown_switch;;esac
    [ "$(id -u 2>/dev/null)" = 0 ] || skip_stop not_root
    boot=$(boot_token)
    [ -n "$boot" ] || skip_stop unknown_boot
    for round in 1 2;do
        if [ "$source_kind" = auto ];then
            [ "$round" = 1 ] || exit 0
        elif [ "$round" = 1 ];then sleep 0.65 2>/dev/null || sleep 1
        else sleep 1.25 2>/dev/null || sleep 2;fi
        service_now=$(diag_prop init.svc.adbd)
        if [ "$service_now" != running ];then
            exit 0
        fi
        pid_before=$(adbd_pid) || skip_stop ambiguous_pid
        wireless_clear || skip_stop wireless_or_unknown
        sleep 0.25 2>/dev/null || sleep 1
        load_config
        [ "$STOP_ADBD" = 开启 ] && [ ! -e "$MODDIR/disable" ] && [ ! -e "$MODDIR/remove" ] || exit 0
        if [ "$source_kind" = auto ];then
            [ "$AUTO_SWITCH" = 开启 ] && [ "$UNPLUG_ADB_OFF" = 开启 ] && [ "$(watcher_pid)" = "$$" ] || skip_stop rule_changed
        fi
        if [ -r "$STATE_DIR/manual.v1" ] && read -r last stamp < "$STATE_DIR/manual.v1" && [ "$last" = 1 ];then skip_stop manual_on;fi
        sw=$(adb_get)
        case "$sw" in 0|1) ;;*) skip_stop unknown_switch;;esac
        [ "$sw" != 1 ] || [ "$initial_switch" = 1 ] || skip_stop switch_changed
        [ "$(diag_prop init.svc.adbd)" = running ] && [ "$(adbd_pid)" = "$pid_before" ] || skip_stop process_changed
        [ "$(usb_state)" = "$initial_usb" ] || skip_stop cable_changed
        wireless_clear || skip_stop wireless_changed
        # 同一次断开共用两个原子名额，避免手动操作和监听器同时重复停止。
        slot=$round
        if [ "$initial_usb" = 0 ];then
            slot=1
            if ! mkdir "$STATE_DIR/stop1.$boot" 2>/dev/null;then
                [ -f "$STATE_DIR/stop1.$boot/done" ] || exit 0
                slot=2
                mkdir "$STATE_DIR/stop2.$boot" 2>/dev/null || exit 0
            fi
        fi
        # 最后检查拔插与无线状态。先持久化恢复信息，防止停止后监听被重启。
        if [ "$(usb_state)" != "$initial_usb" ] || ! wireless_clear;then
            if [ "$initial_usb" = 0 ];then rmdir "$STATE_DIR/stop$slot.$boot" 2>/dev/null || :;fi
            skip_stop cable_or_wireless_changed
        fi
        owner_file="$STATE_DIR/adbd.stopped"
        ticket="$$-$(ticks)-$slot"
        (umask 077;printf '%s %s\n' "$boot" "$ticket" > "$owner_file.$$" && mv -f "$owner_file.$$" "$owner_file") || skip_stop no_recovery_record
        setprop ctl.stop adbd 2>/dev/null; rc=$?
        sleep 0.35 2>/dev/null || sleep 1
        service_now=$(diag_prop init.svc.adbd)
        actual_now=$(adb_get)
        global_log ADBD "source=$source_kind attempt=$slot before=$sw pid=$pid_before stop_rc=$rc service=$service_now switch=${actual_now:-unknown}"
        if [ "$initial_usb" = 0 ] && [ "$slot" = 1 ];then : > "$STATE_DIR/stop1.$boot/done" 2>/dev/null || :;fi
        if [ "$rc" != 0 ] && [ "$service_now" = running ];then
            if read -r old_boot old_ticket < "$owner_file" && [ "$old_ticket" = "$ticket" ];then rm -f "$owner_file";fi
        fi
        if ! wireless_clear;then
            if wifi_requested;then
                resume_owned_adbd wireless || resume_owned_adbd wireless || :
            fi
            exit 0
        fi
        [ "$slot" != 2 ] || exit 0
    done
    exit 0
)

set_adb() {
    mode_read
    case "$run_mode" in observe|readonly|demo)return 1;;safe) [ "$1" != 1 ] || return 1;;esac
    if [ "$1" = 1 ] && force_active; then
        global_log ADB "blocked=force_off"
        return 0
    fi
    if ! adb_write settings "$1"; then
        printf '%s adb_enabled=%s result=%s rc=%s\n' "$(date +%T)" "$1" "$write_status" "$write_rc" >> "$WATCHER_LOG" 2>/dev/null
        if [ "$1" = 0 ] && command -v cmd >/dev/null 2>&1; then adb_write cmd 0 || :; fi
    fi
    return 0
}

# 恢复数据传输模式时剥离旧快照中的 adb 标记。只保留其他功能。
without_adb() (
    case "$1" in ''|*[!a-z_,]*) return 1;; esac
    IFS=,
    clean=
    for fn in $1; do
        case "$fn" in adb|none|'') continue;; esac
        clean=${clean:+$clean,}$fn
    done
    printf '%s' "${clean:-none}"
)

# 仅用户点“强制关闭”且读回仍含 adb 时，尝试刷新公开的 USB 功能组合。
# 不更改授权、无线调试、开发者选项，也不强停系统服务。
current_usb_functions() {
    live_funcs=$(getprop sys.usb.state 2>/dev/null)
    case "$live_funcs" in ''|*[!a-z_,]*) usb_functions_get live;; *) printf '%s' "$live_funcs";; esac
}
force_close() {
    token_now=$(boot_token)
    [ -n "$token_now" ] || { echo '无法确认本次启动标识' >&2; return 1; }
    (umask 077;printf '%s\n' "$token_now" > "$FORCE_FILE.$$" && mv -f "$FORCE_FILE.$$" "$FORCE_FILE") || return 1
    rm -f "$STATE_DIR/manual.v1" "$STATE_DIR/connection.v1"
    before=$(adb_get)
    global_log FORCE "start adb=${before:-unknown} usb=$(usb_state)"
    # 按回读结果尝试，不能把命令返回 0 当作开关已关闭。
    for attempt in 1 2 3; do
        force_active || return 1
        if [ "$attempt" = 2 ] && command -v cmd >/dev/null 2>&1;then
            adb_write cmd 0 || :
        else
            set_adb 0
        fi
        sleep 0.25 2>/dev/null || sleep 1
        actual=$(adb_get)
        global_log FORCE "attempt=$attempt readback=${actual:-unknown}"
        if [ "$actual" = 0 ]; then
            sleep 0.4 2>/dev/null || sleep 1
            actual=$(adb_get)
            [ "$actual" = 0 ] && break
            global_log FORCE "rebound=${actual:-unknown}"
        fi
    done
    funcs=$(current_usb_functions)
    global_log FORCE "before_refresh adb=${actual:-unknown} funcs=${funcs:-unknown}"
    case ",$funcs," in
        *,adb,*)
            clean_funcs=$(without_adb "$funcs")
            case "$clean_funcs" in
                none|mtp|ptp|midi|rndis|ncm|uvc|audio_source)
                    if force_active;then
                        usb_run_svc "$clean_funcs"; force_rc=$?
                        global_log FORCE "usb_refresh=$clean_funcs rc=$force_rc"
                        sleep 0.45 2>/dev/null || sleep 1
                    fi;;
                *) global_log FORCE "usb_refresh=skipped_custom_mode";;
            esac;;
    esac
    actual=$(adb_get)
    funcs=$(current_usb_functions)
    if [ -z "$funcs" ] || [ "$funcs" = unknown ];then rm -f "$USB_FUNCS_CACHE_FILE";else usb_functions_cache_write "$funcs";fi
    case "$actual" in
        0) case ",$funcs," in *,adb,*) verdict=transport;; *,unknown,*|,,) verdict=setting_only;; *) verdict=off;; esac;;
        1) verdict=still_on;;
        *) verdict=unknown;;
    esac
    global_log FORCE "result=$verdict adb=${actual:-unknown} funcs=${funcs:-unknown}"
    record_event force_off "${actual:-unknown}" "$(usb_state)"
    printf 'ADB=%s\nFORCED=1\nRESULT=%s\n' "${actual:-unknown}" "$verdict"
}

# 写入开发者选项开关状态；失败时静默忽略。
# 参数：$1 为 1（开启）或 0（关闭）。
# 返回：无。
set_dev() {
    settings_cmd put global development_settings_enabled "$1" 2>/dev/null || true
}

# 读取当前 USB 功能模式（支持 svc usb getFunctions 与 sys.usb.state/config 回退）。
# 注意：AOSP 的 svc usb getFunctions 把结果写到 stderr，所以必须合并 stderr/stdout。
# 参数：无
# 返回：通过标准输出打印当前模式（如 mtp、mtp,adb）；读取失败时输出空字符串。
usb_functions_get() {
    out=""
    if command -v svc >/dev/null 2>&1; then
        out=$(svc usb getFunctions 2>&1 | tr -d '\r\n ')
    elif [ -x /system/bin/svc ]; then
        out=$(/system/bin/svc usb getFunctions 2>&1 | tr -d '\r\n ')
    fi
    case "$out" in ''|*[!a-z_,]*) out="" ;; esac

    # 旧版 Android 或部分厂商不提供 svc usb getFunctions，回退读取 sys.usb.state/config。
    if [ -z "$out" ]; then
        # config 是请求值，验证时只接受实际状态或 svc 的返回。
        props=sys.usb.state
        if [ "${1:-}" != live ]; then props="$props sys.usb.config";fi
        for prop in $props; do
            if command -v getprop >/dev/null 2>&1; then
                out=$(getprop "$prop" 2>/dev/null | tr -d '\r\n ')
            elif [ -x /system/bin/getprop ]; then
                out=$(/system/bin/getprop "$prop" 2>/dev/null | tr -d '\r\n ')
            fi
            case "$out" in ''|*[!a-z_,]*) out="" ;; esac
            [ -n "$out" ] && break
        done
    fi
    printf '%s' "$out"
}

# 判断当前 USB 功能列表是否已经满足目标模式与 ADB 状态。
# 参数：$1=当前功能列表，$2=目标模式（mtp/ptp/rndis/ncm/midi/audio_source/uvc），
#       $3=是否要求包含 adb（1 要求，0 不要求）。
# 返回：0 表示已满足，1 表示需要切换。
usb_functions_match() {
    current="$1"
    mode="$2"
    adb_want="$3"
    has_mode=0
    has_adb=0
    case ",$current," in *",$mode,"*) has_mode=1 ;; esac
    case ",$current," in *,adb,*) has_adb=1 ;; esac
    [ "$has_mode" = "1" ] || return 1
    if [ "$adb_want" != "$has_adb" ]; then
        return 1
    fi
    return 0
}

# 方案 1：Android 官方 svc usb setFunctions（Android 8+ 标准方式）。
usb_run_svc() {
    if command -v svc >/dev/null 2>&1; then
        svc usb setFunctions "$1" >/dev/null 2>&1
    elif [ -x /system/bin/svc ]; then
        /system/bin/svc usb setFunctions "$1" >/dev/null 2>&1
    else
        return 127
    fi
}

# 方案 2：部分 ROM 提供的 cmd usb setFunctions。
usb_run_cmd() {
    if command -v cmd >/dev/null 2>&1; then
        cmd usb setFunctions "$1" >/dev/null 2>&1
    elif [ -x /system/bin/cmd ]; then
        /system/bin/cmd usb setFunctions "$1" >/dev/null 2>&1
    else
        return 127
    fi
}

# 方案 3：锁屏时设置解锁后应用的 USB 功能（Android 8+ 部分机型）。
# usb_run_unlocked：解除之前的限制或释放占用，后续操作才能继续。
usb_run_unlocked() {
    if command -v svc >/dev/null 2>&1; then
        svc usb setScreenUnlockedFunctions "$1" >/dev/null 2>&1
    elif [ -x /system/bin/svc ]; then
        /system/bin/svc usb setScreenUnlockedFunctions "$1" >/dev/null 2>&1
    else
        return 127
    fi
}

# 方案 4：旧版 Android / 部分厂商使用 sys.usb.config 属性切换。
usb_run_setprop() {
    if command -v setprop >/dev/null 2>&1; then
        setprop sys.usb.config "$1" >/dev/null 2>&1
    elif [ -x /system/bin/setprop ]; then
        /system/bin/setprop sys.usb.config "$1" >/dev/null 2>&1
    else
        return 127
    fi
}

# 记录最近一次 USB 模式切换使用的方法（供诊断面板读取）。
usb_method_record() {
    printf '%s' "$1" > "$USB_METHOD_FILE" 2>/dev/null || true
}

# 读取最近一次 USB 模式切换方法；没有记录时输出空字符串。
usb_method_get() {
    [ -f "$USB_METHOD_FILE" ] || return 0
    tr -d '\r\n ' < "$USB_METHOD_FILE" 2>/dev/null
}

# 写入最近一次读取到的 USB 功能缓存，供快速状态查询使用（避免每次刷新都调用 svc）。
# 参数：$1=USB 功能列表，例如 mtp,adb；非法值会被忽略。
# usb_functions_cache_write：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
usb_functions_cache_write() {
    val="$1"
    [ -n "$val" ] || return 0
    case "$val" in
        unknown|*[!a-z_,]*) return 0 ;;
    esac
    printf '%s' "$val" > "$USB_FUNCS_CACHE_FILE.$$" && mv -f "$USB_FUNCS_CACHE_FILE.$$" "$USB_FUNCS_CACHE_FILE"
}

# 恢复自动切换前保存的 USB 功能列表；只有保存过原始值时才执行。
# 参数：无；返回：始终返回 0。
# usb_restore_mode：从保存的状态尝试恢复。注意区分恢复文件与让系统重新读取文件。
usb_restore_mode() {
    [ -f "$USB_PREV_FILE" ] || return 0
    prev=$(tr -d '\r\n ' < "$USB_PREV_FILE" 2>/dev/null)
    case "$prev" in
        ''|*[!a-z_,]*) rm -f "$USB_PREV_FILE" 2>/dev/null; return 0 ;;
    esac
    current=$(usb_functions_get live)
    # 即使系统尚未完成关闭也不能从旧快照重新打开调试。
    if [ "${block_adb:-0}" = 1 ] || force_active || [ "$(adb_get)" != 1 ]; then
        saved_funcs=$prev
        prev=$(without_adb "$prev") || return 0
        if [ "$prev" != "$saved_funcs" ]; then global_log USB "restore stripped_adb target=$prev";fi
    fi
    if [ "$current" = "$prev" ]; then
        rm -f "$USB_PREV_FILE" 2>/dev/null
        usb_method_record restore
        usb_functions_cache_write "$current"
        return 0
    fi
    usb_run_svc "$prev" || true
    current=$(usb_functions_get live)
    if [ "$current" != "$prev" ]; then
        sleep 1 2>/dev/null || true
        current=$(usb_functions_get live)
    fi
    if [ "$current" != "$prev" ]; then
        usb_run_cmd "$prev" || true
        if [ "$prev" != none ] && [ "$(usb_functions_get live)" != "$prev" ]; then
            usb_run_unlocked "$prev" || true
            usb_run_setprop "$prev" || true
        fi
    fi
    current=$(usb_functions_get live)
    if [ "$current" = "$prev" ]; then
        rm -f "$USB_PREV_FILE" 2>/dev/null
        usb_method_record restore
        usb_functions_cache_write "$current"
    else
        # 请求已提交也可能还没生效。保留原始快照供下次恢复。
        usb_method_record failed
    fi
    return 0
}

# 按指定 USB 模式切换；记录使用的方案，并在开启恢复功能时保存原始功能列表。
# 参数：$1=目标 USB 模式（mtp/ptp/rndis/ncm/midi/audio_source/uvc/keep）。
# 返回：始终返回 0，失败时记录 failed 并静默忽略。
usb_apply_named_mode() {
    mode="$1"
    [ "$mode" != "keep" ] || return 0
    adb_state=$(adb_get)
    if [ "$adb_state" = 1 ] && [ "${block_adb:-0}" != 1 ] && ! force_active; then
        adb_want=1
        target="$mode,adb"
    else
        adb_want=0
        target="$mode"
    fi

    # 第一次自动切换前保存原始 USB 功能，后续切换保留最早的原值。
    if [ "$RESTORE_USB_MODE" = "开启" ] && [ ! -f "$USB_PREV_FILE" ]; then
        prev_now=$(usb_functions_get live)
        case "$prev_now" in
            ''|*[!a-z_,]*) ;;
            *) printf '%s' "$prev_now" > "$USB_PREV_FILE" 2>/dev/null || true ;;
        esac
    fi

    current=$(usb_functions_get live)
    if usb_functions_match "$current" "$mode" "$adb_want"; then
        usb_method_record already
        usb_functions_cache_write "$current"
        return 0
    fi

    # 方案 1：标准 svc，等待 1 秒兼容异步生效。
    usb_run_svc "$target" || true
    current=$(usb_functions_get live)
    if usb_functions_match "$current" "$mode" "$adb_want"; then usb_method_record svc; usb_functions_cache_write "$current"; return 0; fi
    sleep 1 2>/dev/null || true
    current=$(usb_functions_get live)
    if usb_functions_match "$current" "$mode" "$adb_want"; then usb_method_record svc; usb_functions_cache_write "$current"; return 0; fi

    # 方案 2：cmd usb。
    usb_run_cmd "$target" || true
    current=$(usb_functions_get live)
    if usb_functions_match "$current" "$mode" "$adb_want"; then usb_method_record cmd; usb_functions_cache_write "$current"; return 0; fi

    # 方案 3：锁屏解锁后应用；方案 4：旧版 sys.usb.config 属性。
    usb_run_unlocked "$target" || true
    usb_run_setprop "$target" || true
    current=$(usb_functions_get live)
    if usb_functions_match "$current" "$mode" "$adb_want"; then usb_method_record setprop; usb_functions_cache_write "$current"; return 0; fi

    # 方案 5：RNDIS / NCM 互为备选。
    case "$mode" in
        rndis) alt="ncm" ;;
        ncm) alt="rndis" ;;
        *) alt="" ;;
    esac
    if [ -n "$alt" ]; then
        if [ "$adb_want" = "1" ]; then alt_target="$alt,adb"; else alt_target="$alt"; fi
        usb_run_svc "$alt_target" || true
        current=$(usb_functions_get live)
        if usb_functions_match "$current" "$alt" "$adb_want"; then usb_method_record "alt-$alt"; usb_functions_cache_write "$current"; return 0; fi
        usb_run_cmd "$alt_target" || true
        usb_run_unlocked "$alt_target" || true
        usb_run_setprop "$alt_target" || true
        current=$(usb_functions_get live)
        if usb_functions_match "$current" "$alt" "$adb_want"; then usb_method_record "alt-$alt"; usb_functions_cache_write "$current"; return 0; fi
    fi
    usb_method_record failed; usb_functions_cache_write "$current"
    return 0
}

# 按 USB_MODE 配置尝试切换 USB 模式；USB_MODE=keep 时不修改用户/系统设置。
apply_usb_mode() {
    usb_apply_named_mode "$USB_MODE"
}

# 判断当前是否处于锁屏或熄屏状态（多 Android 版本回退）。
# 返回：0 表示锁定/熄屏，1 表示已解锁且亮屏，无法判断时返回 1（不误关 ADB）。
screen_locked() {
    out=$(dumpsys window policy 2>/dev/null | head -n 200)
    case "$out" in
        *mShowingLockscreen=true*|*isStatusBarKeyguard=true*|*mKeyguardShowing=true*) return 0 ;;
    esac
    out=$(dumpsys window 2>/dev/null | head -n 200)
    case "$out" in
        *mDreamingLockscreen=true*|*mShowingLockscreen=true*|*mKeyguardShowing=true*) return 0 ;;
    esac
    wake=$(dumpsys power 2>/dev/null | sed -n 's/.*mWakefulness=\([A-Za-z]*\).*/\1/p' | head -n 1)
    case "$wake" in
        Awake) return 1 ;;
        Asleep|Dozing) return 0 ;;
    esac
    return 1
}

# 插线保持屏幕常亮：保存原 stay_on_while_plugged_in 值，再添加 USB 常亮位。
# Android 位掩码：AC=1，USB=2，Wireless=4。
stay_awake_enable() {
    [ -f "$STAY_ON_PREV_FILE" ] && return 0
    prev=$(settings_cmd get global stay_on_while_plugged_in 2>/dev/null | tr -d '\r\n ')
    # 读取失败时不修改系统设置，避免无法恢复原值。
    [ -n "$prev" ] || return 0
    case "$prev" in null) ;; *[!0-9]*) return 0;; esac
    printf '%s' "$prev" > "$STAY_ON_PREV_FILE" 2>/dev/null || return 0
    case "$prev" in ''|null|*[!0-9]*) prev=0 ;; esac
    new=$((prev | 2))
    settings_cmd put global stay_on_while_plugged_in "$new" 2>/dev/null || true
    return 0
}

# 恢复插线常亮前的 stay_on_while_plugged_in 设置。
# stay_awake_restore：从保存的状态尝试恢复。注意区分恢复文件与让系统重新读取文件。
stay_awake_restore() {
    [ -f "$STAY_ON_PREV_FILE" ] || return 0
    prev=$(tr -d '\r\n ' < "$STAY_ON_PREV_FILE" 2>/dev/null)
    # 写回失败时保留快照，避免原值丢失。
    if [ -z "$prev" ] || [ "$prev" = "null" ]; then
        settings_cmd delete global stay_on_while_plugged_in 2>/dev/null || return 1
    else
        settings_cmd put global stay_on_while_plugged_in "$prev" 2>/dev/null || return 1
    fi
    rm -f "$STAY_ON_PREV_FILE" 2>/dev/null
    return 0
}

# 按配置卸载内核模块（默认 inte），兼容不同品牌的 rmmod 路径与 busybox。
# 模块名只允许字母、数字、下划线和连字符，避免参数注入。
# 调用前请先 load_config。
# 参数：无（读取 BOOT_UNLOAD_INTE 与 UNLOAD_MODULES）
# 返回：始终返回 0，失败不影响开机流程。
# unload_modules：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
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
                /data/adb/magisk/busybox rmmod "$name" 2>/dev/null ||
                /data/adb/ap/bin/busybox rmmod "$name" 2>/dev/null ||
                /data/adb/apd/bin/busybox rmmod "$name" 2>/dev/null ||
                true
        } 2>/dev/null
    done
    return 0
}

# 将 base64 文本文件解码到目标文件。
# 参数：$1=base64 输入文件，$2=输出文件，$3=reset（覆盖）或 append（追加）。
# 返回：0 表示成功；非 0 表示系统 base64 与各管理器 busybox 均失败。
# 兼容性：优先使用 Android 自带 base64，缺失时依次尝试 KernelSU / Magisk /
#         APatch 自带的 busybox，适配不同面具与精简系统。
# decode_base64_file：把存储或传输用的文本还原成程序可以处理的值。遇到错误格式需要保留失败结果。
decode_base64_file() {
    input="$1"
    output="$2"
    mode="${3:-append}"
    if command -v base64 >/dev/null 2>&1; then
        if [ "$mode" = "reset" ]; then
            base64 -d < "$input" > "$output" 2>/dev/null
        else
            base64 -d < "$input" >> "$output" 2>/dev/null
        fi
        return $?
    fi
    for bb in \
        /data/adb/ksu/bin/busybox \
        /data/adb/magisk/busybox \
        /data/adb/ap/bin/busybox \
        /data/adb/apd/bin/busybox
    do
        [ -x "$bb" ] || continue
        if [ "$mode" = "reset" ]; then
            "$bb" base64 -d < "$input" > "$output" 2>/dev/null && return 0
        else
            "$bb" base64 -d < "$input" >> "$output" 2>/dev/null && return 0
        fi
    done
    return 1
}

# 选择用户可访问的下载目录（可用于日志导出与内置更新下载）
# 参数：无
# 返回：通过标准输出打印目录路径，优先 /storage/emulated/0/Download。
# export_dir：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
export_dir() {
    if [ -n "${DISABLE_ADB_EXPORT_DIR:-}" ]; then
        echo "$DISABLE_ADB_EXPORT_DIR"
    elif [ -d /storage/emulated/0/Download ]; then
        echo /storage/emulated/0/Download
    elif [ -d /sdcard/Download ]; then
        echo /sdcard/Download
    else
        echo /data/local/tmp
    fi
}

# 导出诊断日志到用户可访问目录，供 WebUI「导出日志」调用。
# 输出内容包含模块版本、实时状态、配置、应用列表、最近监听日志和模块加载情况。
# 参数：无
# 返回：成功时打印 LOG=文件路径 并返回 0；失败返回 1。
# export_logs：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
export_logs() {
    umask 077
    ts=$(date '+%Y%m%d-%H%M%S')
    exp_dir=$(export_dir)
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
        sh "$MODDIR/bin/ctl.sh" status --full 2>/dev/null | awk -F= 'tolower($1)!~/(user|uid|wifi_name|ssid|serial|package|pkg|token|alias|fingerprint|path|host|address|account|key|foreground|android_id)/'
        echo
        echo "===== module log ====="
        for gl in "$GLOBAL_LOG.1" "$GLOBAL_LOG";do
            if [ -f "$gl" ];then
                # 只导出模块自身的结构化事件，去掉可能关联设备或用户的字段。
                awk '$3 ~ /^\[(WATCH|USB|CHECK|VERIFY|DIAG|ADBD|ADB|FORCE|MANUAL|INSTALL|WIFI|CONFIG|STATUS|CTL)\]$/ {
                    for(i=4;i<=NF;i++) if(tolower($i) ~ /^(ssid|bssid|pkg|package|serial|address|path|mac|key_id|alias|ip|host|account|token|password|secret|fingerprint|android_id|device_id|serialno|hostname|uid|user|ssid_name|wifi_name|key|certificate)=/ || $i ~ /@|\//) $i="[hidden]"
                    print
                }' "$gl"
            fi
        done
        echo
        echo "===== rules ====="
        grep -E '^(AUTO_SWITCH|PLUG_ADB_ON|UNPLUG_ADB_OFF|STOP_ADBD|RESTORE_USB_MODE|USB_MODE|LOCK_CLOSE_ADB|APP_GUARD|ADB_TIMEOUT|UNPLUG_DELAY)=' "$CONFIG"
        echo "===== watcher ====="
        # 只导出已知格式的运行记录，不导出第三方错误原文和应用清单。
        if [ -r "$WATCHER_LOG" ];then grep -E ' (USB=[01] guard=|close=|USB (event )?subscription|watcher (started|stopped))' "$WATCHER_LOG" | tail -n 100;fi
        echo
    } >> "$out" 2>/dev/null || return 1
    [ -s "$out" ] || return 1

    chmod 600 "$out" 2>/dev/null || true
    echo "LOG=$out"
    return 0
}

# 根据数据线状态应用自动规则。
# 参数：
#   $1=usb 状态（1 已连接 / 0 未连接）
#   $2=应用保护状态（1 命中 / 0 未命中）
#   $3=锁屏状态（可选，1 锁定 / 0 解锁；不传且开启锁屏关闭时自动检测）
#   $4=超时关闭标记（可选，1 表示本次插线已因超时关闭 ADB，不再自动开启）
#   $5=拔线延迟关闭标记（可选，1 表示正在等待延迟，不立即关闭 ADB）
# ADB 规则优先级：锁屏关闭 > 总开关关闭 > 应用保护 > 插线开启/拔线关闭。
# USB 模式独立处理，应用保护触发时可选使用 APP_GUARD_USB_MODE 覆盖。
# 返回：无；按规则修改系统设置与 USB 模式。
apply_state() {
    mode_passive && return 0
    if [ "$run_mode" = safe ];then set_adb 0;return;fi
    state="$1"
    guarded="${2:-0}"
    locked="${3:-}"
    timeout_block="${4:-0}"
    delay_pending="${5:-0}"
    load_config

    # 总开关关闭时不应用任何自动规则（锁屏/超时/常亮/USB 模式也暂停）。
    if [ "$AUTO_SWITCH" != "开启" ]; then
        return 0
    fi

    # 未传入锁屏状态时，如果开启了锁屏关闭，再自行检测一次。
    if [ -z "$locked" ] && [ "$LOCK_CLOSE_ADB" = "开启" ]; then
        if screen_locked; then locked=1; else locked=0; fi
    fi
    [ -n "$locked" ] || locked=0

    block_adb=0
    if [ "${6:-}" = 0 ] || { [ "$locked" = 1 ] && [ "$LOCK_CLOSE_ADB" = 开启 ]; } ||
       { [ "$guarded" = 1 ] && [ "$APP_GUARD" = 开启 ]; } ||
       { [ "$state" = 0 ] && [ "$UNPLUG_ADB_OFF" = 开启 ] && [ "$delay_pending" != 1 ]; }; then block_adb=1; fi
    # 1) 锁屏关闭优先于所有 ADB 自动规则。
    if force_active; then
        block_adb=1
        [ "$(adb_get)" = 0 ] || set_adb 0
    elif [ "$LOCK_CLOSE_ADB" = "开启" ] && [ "$locked" = "1" ]; then
        [ "$(adb_get)" = "0" ] || set_adb 0
    elif [ "$guarded" = 1 ] && [ "$APP_GUARD" = 开启 ]; then
        [ "$(adb_get)" = 0 ] || set_adb 0
    elif [ -n "${6:-}" ]; then
        # 监听器统一裁决；keep 表示不改动当前调试开关。
        case "$6" in 0|1) [ "$(adb_get)" = "$6" ] || set_adb "$6";; esac
    elif [ -s "$DATA_DIR/trusted11" ] || [ -s "$DATA_DIR/users.v1" ] || [ -s "$DATA_DIR/limits.v1" ] || [ -e "$DATA_DIR/nested.v1" ] || [ -s "$DATA_DIR/scenes.v1" ] || [ -s "$DATA_DIR/groups.v1" ] || [ -s "$DATA_DIR/suite.v1" ] || [ -s "$DATA_DIR/windows.v1" ] || [ -s "$DATA_DIR/context.v1" ] || [ -s "$DATA_DIR/automation.v1" ] || [ -s "$STATE_DIR/connection.v1" ]; then
        # 启动/热安装入口无完整计时上下文，交给监听器，避免提前开启。
        if [ "$state" = 0 ] && [ "$UNPLUG_ADB_OFF" = 开启 ]; then set_adb 0; fi
    else
        if [ "$state" = "1" ]; then
            # 3) 插线自动开启 ADB；超时关闭后不重复开启。
            if [ "$PLUG_ADB_ON" = "开启" ] && [ "$timeout_block" != "1" ]; then
                [ "$(adb_get)" = "1" ] || set_adb 1
            fi
        else
            # 4) 拔线自动关闭 ADB；处于用户配置的拔线延迟中时暂不关闭。
            if [ "$UNPLUG_ADB_OFF" = "开启" ] && [ "$delay_pending" != "1" ]; then
                [ "$(adb_get)" = "0" ] || set_adb 0
            fi
        fi
    fi

    # 插线保持屏幕常亮；拔线、关闭功能或离开插线状态时恢复原设置。
    if [ "$state" = "1" ] && [ "$PLUG_KEEP_AWAKE" = "开启" ]; then
        stay_awake_enable
    else
        stay_awake_restore
    fi

    # USB 模式自动切换/恢复。
    desired="$USB_MODE"
    if [ "$guarded" = "1" ] && [ "$APP_GUARD" = "开启" ] && [ "$APP_GUARD_USB_MODE" != "keep" ]; then
        desired="$APP_GUARD_USB_MODE"
    fi
    if [ "$state" = "1" ]; then
        if [ "$desired" != "keep" ]; then
            usb_apply_named_mode "$desired"
        elif [ "$RESTORE_USB_MODE" = "开启" ]; then
            usb_restore_mode
        fi
    else
        if [ "$RESTORE_USB_MODE" = "开启" ]; then
            usb_restore_mode
        fi
    fi
}

# 判断指定包名是否存在于 APP_LIST_FILE 中；空文件名或文件不存在返回失败。
# 参数：$1 为包名，例如 com.example.app
# 返回：0 表示在列表里，1 表示不在。逐行比较，避免被包名前缀/正则误判。
is_pkg_selected() {
    [ -n "$1" ] || return 1
    [ -r "$APP_LIST_FILE" ] || return 1
    while IFS= read -r p; do
        [ "$p" = "$1" ] && return 0
    done < "$APP_LIST_FILE"
    return 1
}

# 是否有选中的应用进程正在运行（只看进程名，不调用 dumpsys，开销低）。
# 不同 Android 版本的 ps 参数差异较大，因此依次尝试多种格式。
# 参数：无
# 返回：0 表示有任一已选应用进程存在，1 表示没有。
# 为什么先看进程：如果选中应用根本没运行，就不需要再执行耗时的前台应用查询。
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
# 参数：$1 为 dumpsys 输出的一行，例如
#   topResumedActivity=ActivityRecord{... u0 com.example.app/.MainActivity t123}
# 返回：通过标准输出打印包名；解析不到时输出空字符串。
# parse_pkg_from_line：把存储或传输用的文本还原成程序可以处理的值。遇到错误格式需要保留失败结果。
parse_pkg_from_line() {
    p=""
    p=$(printf '%s\n' "$1" | sed -n 's/.* u[0-9][0-9]* \([A-Za-z0-9_.]*\)\/.*/\1/p' | head -n1)
    if [ -z "$p" ]; then
        p=$(printf '%s\n' "$1" | sed -n 's/.* \([A-Za-z0-9_.]*\)\/.*/\1/p' | head -n1)
    fi
    echo "$p"
}

# 当前前台应用包名（取不到时输出空）
# 参数：无
# 返回：通过标准输出打印前台应用包名，例如 com.example.app；取不到时输出空。
# 依次尝试：Activity 栈的 resumed activity -> 窗口焦点 -> 顶部 Activity，
# 以兼容 AOSP 和各品牌修改过的 dumpsys 输出格式。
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

# 一次性判断当前是否处于“所选应用前台”状态。
# 取不到前台包名时按“选中应用仍在运行”保守处理，避免保护短暂失效。
# 参数：无（读取 APP_GUARD、APP_LIST_FILE）
# 返回：0 表示需要保护（关闭 USB 调试），1 表示不需要。
app_guard_active() {
    [ "$APP_GUARD" = "开启" ] || return 1
    [ -s "$APP_LIST_FILE" ] || return 1
    if [ "$APP_GUARD_MODE" = "whitelist" ]; then
        # 白名单模式：只有所选应用在前台时保持 ADB 开启，其它应用触发保护。
        pkg=$(foreground_pkg)
        [ -n "$pkg" ] || return 1
        is_pkg_selected "$pkg" && return 1
        return 0
    fi
    # 黑名单模式：所选应用在前台时触发保护。
    any_selected_running || return 1
    pkg=$(foreground_pkg)
    if [ -z "$pkg" ]; then
        # 取不到前台包名时，按“选中应用仍在运行”保守处理
        return 0
    fi
    is_pkg_selected "$pkg"
}

# 判定 sysfs 状态值是否表示已连接/开启；兼容不同厂商的字符串格式。
# 参数：$1 为读取到的文本，如 1 / true / yes / connected / configured。
# 返回：0 表示为开启/连接，1 表示否。
value_is_on() {
    case "$1" in
        1|true|TRUE|yes|YES|on|ON|connected|CONNECTED|configured|CONFIGURED|usb_connected|USB_CONNECTED) return 0;;
        0|false|FALSE|off|OFF|disconnected|DISCONNECTED|'') return 1;;
    esac
    case "$(printf '%s' "$1" | tr 'A-Z' 'a-z')" in
        1|true|yes|on|connected|configured|usb_connected) return 0 ;;
    esac
    return 1
}

# 输出 1=数据线已连接，0=未连接。
# 检测顺序：
#   1) 优先读取 connected 类节点（最接近物理插线状态）；
#   1b) 扫描其它名称包含 usb/pc_port/typec/otg 的 power_supply 子目录；
#   1c) 兼容旧版 android_usb 节点；
#   2) 没有 connected 节点时退回 online 节点；
#   3) 最后用 dumpsys usb 兜底。
# 参数：无
# 返回：通过标准输出打印 1（已连接）或 0（未连接）。
# 说明：/sys/class/power_supply 是 Linux 内核提供的“电源状态文本文件”，
# 手机厂商给节点的命名不完全一样，所以这里按顺序尝试多种可能路径。
# 检查 power_supply 的 online 状态，用于补充 connected 节点不准确的机型。
# 返回：0 表示存在任意 online=1 的 USB/PC/Type-C/OTG 电源节点。
usb_online_any() {
    for f in \
        "$USB_SYSFS_ROOT/usb/online" \
        "$USB_SYSFS_ROOT/pc_port/online" \
        "$USB_SYSFS_ROOT/usb/typec_online" \
        "$USB_SYSFS_ROOT/pc_port/typec_online"
    do
        [ -r "$f" ] || continue
        v=""
        read -r v < "$f" 2>/dev/null || true
        value_is_on "$v" && return 0
    done
    for d in "$USB_SYSFS_ROOT"/*; do
        [ -d "$d" ] || continue
        base="${d##*/}"
        case "$base" in
            *usb*|*pc_port*|*typec*|*otg*) ;;
            *) continue ;;
        esac
        f="$d/online"
        [ -r "$f" ] || continue
        v=""
        read -r v < "$f" 2>/dev/null || true
        value_is_on "$v" && return 0
    done
    return 1
}

# 判断数据线是否连接。
# 优先 connected 节点；部分机型在充电/数据连接时 connected 仍为 0，
# 但 power_supply 的 online 为 1，此时用 online 兜底，避免显示“未连接”。
# usb_state：先看设备提供的直接读数，再尝试其他来源。读取不到某一个位置不代表所有设备都未连接。
usb_state() {
    connected_found=0

    # 只把之前成功的正读数作为快速路径，阴性或异常仍重新核对其他节点。
    if [ "${hint28:-}" = "$USB_SYSFS_ROOT/pc_port/connected" ] && [ -r "$hint28" ];then
        v=
        read -r v < "$hint28" 2>/dev/null || :
        if value_is_on "$v";then echo 1;return 0;fi
    fi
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
        case "$v" in ""|unknown|UNKNOWN|N/A)continue;;esac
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
            case "$v" in ""|unknown|UNKNOWN|N/A)continue;;esac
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
        case "$v" in ""|unknown|UNKNOWN|N/A)continue;;esac
        connected_found=1
        if value_is_on "$v"; then
            echo 1
            return 0
        fi
    done

    # 部分新设备没有 android_usb。UDC 是 USB 设备控制器，枚举成功说明数据链路存在。
    # 只把明确的正读数当作证据，空值和找不到节点均继续走旧版判断。
    if [ "$USB_SYSFS_ROOT" = /sys/class/power_supply ] || [ -n "${ADB_UDC_ROOT:-}" ];then
        for udc300 in "${ADB_UDC_ROOT:-/sys/class/udc}"/*/state;do
            [ -r "$udc300" ] || continue
            state300=
            read -r state300 < "$udc300" 2>/dev/null || :
            case "$state300" in configured|CONFIGURED|addressed|ADDRESSED)echo 1;return 0;;esac
        done
    fi

    # 1d. 有 connected 节点但都显示 0：用 online 兜底（兼容充电/部分厂商节点）。
    if [ "$connected_found" = "1" ]; then
        if usb_online_any; then
            echo 1
        else
            echo 0
        fi
        return 0
    fi

    # 2. 没有 connected 节点时退回 online（部分老机型/平板只有 online）
    if usb_online_any; then
        echo 1
        return 0
    fi

    # 3. sysfs 都不可用时用 dumpsys 兜底（兼容不同输出格式）
    if dumpsys usb 2>/dev/null | grep -Eqi '(^|[^[:alnum:]_])((m?usbconnected|m?connected)[ :=]+true|state[ :=]+(CONNECTED|CONFIGURED))([^[:alnum:]_]|$)'; then
        echo 1
    else
        echo 0
    fi
}

# 读取监听进程 PID（校验为纯数字）
# 参数：无
# 返回：0 表示读取成功并通过标准输出打印 PID；1 表示没有或格式非法。
# watcher_pid：检查或管理监听状态。监听是接收变化提醒的过程，与是否允许调试是两回事。
watcher_pid() {
    [ -r "$WATCHER_PID_FILE" ] || return 1
    p=""
    read -r p < "$WATCHER_PID_FILE" 2>/dev/null
    case "$p" in
        ''|0*|1|*[!0-9]*) return 1 ;;
    esac
    [ "${#p}" -le 7 ] || return 1
    echo "$p"
}

# 扫描当前实际运行的监听脚本 PID（仅在 PID 文件缺失/失效时调用）。
# 优先单次 ps；失败时用一次 grep -l 扫描 /proc。
# 返回：通过标准输出打印找到的 PID；没有则输出空。
# watcher_find_pid：检查或管理监听状态。监听是接收变化提醒的过程，与是否允许调试是两回事。
watcher_find_pid() {
    out=$(ps -A -o PID,ARGS 2>/dev/null)
    if [ -n "$out" ]; then
        printf '%s\n' "$out" | while IFS= read -r line; do
            set -- $line
            opid="$1"
            shift
            first="${1:-}"
            second="${2:-}"
            case "$opid" in
                ''|*[!0-9]*) continue ;;
            esac
            [ "$opid" = "$$" ] && continue
            case "$first" in
                sh|*/sh) ;;
                *) continue ;;
            esac
            case "$second" in
                "$WATCHER"|"$MODDIR/bin/usb_watch.sh"|*/disable_adb_inte/bin/usb_watch.sh)
                    echo "$opid"
                    break
                    ;;
            esac
        done
        return 0
    fi

    grep -l 'usb_watch[.]sh' /proc/[0-9]*/cmdline 2>/dev/null | while IFS= read -r f; do
        opid="${f#/proc/}"
        opid="${opid%/cmdline}"
        case "$opid" in
            ''|*[!0-9]*) continue ;;
        esac
        [ "$opid" = "$$" ] && continue
        ocmd=$( (tr '\0' ' ' < "/proc/$opid/cmdline") 2>/dev/null )
        first="${ocmd%% *}"
        rest="${ocmd#* }"
        second="${rest%% *}"
        case "$first" in
            sh|*/sh) ;;
            *) continue ;;
        esac
        case "$second" in
            "$WATCHER"|"$MODDIR/bin/usb_watch.sh"|*/disable_adb_inte/bin/usb_watch.sh)
                echo "$opid"
                break
                ;;
        esac
    done
    return 0
}

# 监听进程是否存活：先检查 PID 文件并核对 /proc/<pid>/cmdline，
# PID 文件缺失或失效时扫描真实进程并回写 PID 文件。
# 参数：$1 可选，0 表示只检查 PID 文件、不做进程扫描（用于快速状态）。
# 返回：0 表示存活且确实是监听脚本，1 表示没有运行。
# watcher_matches：检查或管理监听状态。监听是接收变化提醒的过程，与是否允许调试是两回事。
watcher_matches() {
    case "$1" in ''|0*|1|*[!0-9]*) return 1;; esac
    [ "${#1}" -le 7 ] && [ "$1" != "$$" ] && [ -r "/proc/$1/cmdline" ] || return 1
    cmd_args=$(tr '\000' '\n' 2>/dev/null < "/proc/$1/cmdline") || return 1
    {
        IFS= read -r cmd_sh || return 1
        IFS= read -r cmd_path || return 1
    } <<ARGS
$cmd_args
ARGS
    case "$cmd_sh" in sh|*/sh) ;; *) return 1;; esac
    case "$cmd_path" in "$WATCHER"|"$MODDIR/bin/usb_watch.sh") return 0;; *) return 1;;esac
}

# watcher_alive：检查或管理监听状态。监听是接收变化提醒的过程，与是否允许调试是两回事。
watcher_alive() {
    allow_scan="${1:-1}"
    p=$(watcher_pid) || p=""
    if [ -n "$p" ] && watcher_matches "$p"; then return 0;fi

    [ "$allow_scan" = "0" ] && return 1

    # PID 文件不存在、进程已退出或 PID 被复用时，尝试找回正在运行的监听进程。
    p=$(watcher_find_pid)
    if [ -n "$p" ] && watcher_matches "$p"; then
        echo "$p" > "$WATCHER_PID_FILE" 2>/dev/null || true
        return 0
    fi
    return 1
}

# 停止当前记录的监听进程并清理 PID 文件；不扫描 /proc，适合频繁调用。
# 参数：无
# 返回：始终返回 0（即使本来就没有监听进程）。
# stop_watcher：检查或管理监听状态。监听是接收变化提醒的过程，与是否允许调试是两回事。
stop_watcher() {
    p=$(watcher_pid)
    if [ -n "$p" ] && watcher_alive 0; then
        # stop_watcher 可能强制结束监听，不能只依赖退出信号清理临时授权。
        if [ -r "$STATE_DIR/connection.v1" ] && read -r owner session_kind rest < "$STATE_DIR/connection.v1" && [ "$owner" = "$p" ]; then
            case "$session_kind" in timer|plug) set_adb 0;; esac
            # 重启时交由新监听读取旧会话并转为 stop，拔线后再清除。
            if [ "${1:-}" != restart ]; then rm -f "$STATE_DIR/connection.v1"; fi
        fi
        watcher_matches "$p" && kill "$p" 2>/dev/null || true
        watcher_matches "$p" && kill -9 "$p" 2>/dev/null || true
    fi
    rm -f "$WATCHER_PID_FILE" 2>/dev/null
    if [ "${1:-}" != restart ]; then stay_awake_restore; fi
    return 0
}

# 扫描 /proc 清理没有 PID 文件的旧监听进程（只在安装/升级/手动重启时调用，
# 不放在 stop_watcher 中，避免每次开关切换都遍历大量进程造成卡顿）。
# 参数：无
# 返回：始终返回 0。
# /proc/[0-9]* 是系统中每个正在运行的进程目录；cmdline 是该进程的启动命令。
# cleanup_stray_watchers：检查或管理监听状态。监听是接收变化提醒的过程，与是否允许调试是两回事。
cleanup_stray_watchers() {
    # 优先用 ps 一次性列出进程，避免遍历 /proc 对每个进程启动 tr/grep 造成卡顿。
    out=$(ps -A -o PID,ARGS 2>/dev/null)
    if [ -n "$out" ]; then
        printf '%s\n' "$out" | while IFS= read -r line; do
            set -- $line
            opid="$1"
            shift
            first="${1:-}"
            second="${2:-}"
            case "$opid" in
                ''|*[!0-9]*) continue ;;
            esac
            [ "$opid" = "$$" ] && continue
            # 只匹配 `sh .../usb_watch.sh ...`，避免误杀命令行里恰好包含该路径的父 shell。
            case "$first" in
                sh|*/sh) ;;
                *) continue ;;
            esac
            case "$second" in
                "$WATCHER"|"$MODDIR/bin/usb_watch.sh"|*/disable_adb_inte/bin/usb_watch.sh)
                    watcher_matches "$opid" && kill "$opid" 2>/dev/null || true
                    watcher_matches "$opid" && kill -9 "$opid" 2>/dev/null || true
                    ;;
            esac
        done
        return 0
    fi

    # ps 不可用时才回退到 /proc 扫描；用一次 grep -l 找出候选，避免逐个进程 fork。
    # 用 [.] 避免 grep 匹配到自己的命令行。
    grep -l 'usb_watch[.]sh' /proc/[0-9]*/cmdline 2>/dev/null | while IFS= read -r f; do
        opid="${f#/proc/}"
        opid="${opid%/cmdline}"
        case "$opid" in
            ''|*[!0-9]*) continue ;;
        esac
        [ "$opid" = "$$" ] && continue
        ocmd=$( (tr '\0' ' ' < "/proc/$opid/cmdline") 2>/dev/null )
        first="${ocmd%% *}"
        rest="${ocmd#* }"
        second="${rest%% *}"
        case "$first" in
            sh|*/sh) ;;
            *) continue ;;
        esac
        case "$second" in
            "$WATCHER"|"$MODDIR/bin/usb_watch.sh"|*/disable_adb_inte/bin/usb_watch.sh)
                watcher_matches "$opid" && kill "$opid" 2>/dev/null || true
                watcher_matches "$opid" && kill -9 "$opid" 2>/dev/null || true
                ;;
        esac
    done
    return 0
}

# 启动后台监听进程。
# 调用前会重新读取配置并判断 watcher_needed：不需要监听时直接停止旧进程。
# 优先 setsid 脱离当前进程组/会话，再用 nohup 忽略挂断信号；
# 不等待 PID 写入，避免 WebUI 点击“重启监听/刷新状态”时长时间卡顿。
# 参数：无
# 返回：0 表示已发出启动请求（或不需要监听）。
# start_watcher：检查或管理监听状态。监听是接收变化提醒的过程，与是否允许调试是两回事。
start_watcher() {
    mkdir -p "$STATE_DIR" 2>/dev/null
    load_config
    # 自动开关总开关关闭且没有任何自动项目时，不启动监听进程
    if ! watcher_needed; then
        stop_watcher
        return 0
    fi
    stop_watcher restart

    # 启动日志：stderr 也写入日志，便于诊断启动失败（例如 shell 语法/环境问题）。
    echo "$(date '+%Y-%m-%d %H:%M:%S') starting watcher" >> "$WATCHER_LOG" 2>/dev/null || true
    SH_BIN=/system/bin/sh
    [ -x "$SH_BIN" ] || SH_BIN=sh
    if command -v setsid >/dev/null 2>&1 && setsid true 2>/dev/null; then
        if command -v nohup >/dev/null 2>&1; then
            nohup setsid "$SH_BIN" "$WATCHER" "$MODDIR" </dev/null >>"$WATCHER_LOG" 2>&1 &
        else
            setsid "$SH_BIN" "$WATCHER" "$MODDIR" </dev/null >>"$WATCHER_LOG" 2>&1 &
        fi
    elif command -v nohup >/dev/null 2>&1; then
        nohup "$SH_BIN" "$WATCHER" "$MODDIR" </dev/null >>"$WATCHER_LOG" 2>&1 &
    else
        "$SH_BIN" "$WATCHER" "$MODDIR" </dev/null >>"$WATCHER_LOG" 2>&1 &
    fi
    return 0
}

# Only at boot or explicit repair. Preserve comments, external keys and the old file.
repair_config() { (
    umask 077
    original="$DATA_DIR/config.before.$$"
    fixed="$DATA_DIR/config.after.$$"
    trap 'rm -f "$original" "$fixed"' EXIT
    cp "$CONFIG" "$original" || exit 1
    load_config
    {
        printf '%s\n' "AUTO_SWITCH=$AUTO_SWITCH"
        printf '%s\n' "PLUG_ADB_ON=$PLUG_ADB_ON"
        printf '%s\n' "UNPLUG_ADB_OFF=$UNPLUG_ADB_OFF"
        printf '%s\n' "STOP_ADBD=$STOP_ADBD"
        printf '%s\n' "USB_MODE=$USB_MODE"
        printf '%s\n' "RESTORE_USB_MODE=$RESTORE_USB_MODE"
        printf '%s\n' "APP_GUARD=$APP_GUARD"
        printf '%s\n' "APP_GUARD_MODE=$APP_GUARD_MODE"
        printf '%s\n' "APP_GUARD_USB_MODE=$APP_GUARD_USB_MODE"
        printf '%s\n' "LOCK_CLOSE_ADB=$LOCK_CLOSE_ADB"
        printf '%s\n' "ADB_TIMEOUT=$ADB_TIMEOUT"
        printf '%s\n' "PLUG_KEEP_AWAKE=$PLUG_KEEP_AWAKE"
        printf '%s\n' "UNPLUG_DELAY=$UNPLUG_DELAY"
        printf '%s\n' "BOOT_UNLOAD_INTE=$BOOT_UNLOAD_INTE"
        printf '%s\n' "UNLOAD_MODULES=$UNLOAD_MODULES"
        printf '%s\n' "BOOT_CLOSE_ADB=$BOOT_CLOSE_ADB"
        printf '%s\n' "BOOT_CLOSE_DEV=$BOOT_CLOSE_DEV"
    } | awk -F= 'NR==FNR {v[$1]=$0;keys[++n]=$1;next}
      $1 in v {if(!seen[$1]++)print v[$1];next}
      {print}
      END{for(i=1;i<=n;i++)if(!seen[keys[i]])print v[keys[i]]}' - "$original" > "$fixed" || exit 1
    cmp -s "$original" "$fixed" && { echo CLEAN;exit 0; }
    cmp -s "$original" "$CONFIG" || exit 1
    mv -f "$original" "$DATA_DIR/config.before-repair" && mv -f "$fixed" "$CONFIG" || exit 1
    global_log CONFIG repaired
    echo REPAIRED
); }

# valid_backup26：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
valid_backup26(){ (
    [ -f "$1" ] && [ ! -L "$1" ] && [ ! -L "${1%/*}" ] || exit 1
    _i13_validate_config "$1" && grep -Eq '^AUTO_SWITCH=(开启|关闭)$' "$1" || exit 1
    cd "${1%/*}" || exit 1
    if [ -e .digest ] || [ -L .digest ];then
        [ -f .digest ] && [ ! -L .digest ] && hash26=$(sha256sum ./config.prop) && grep -Fqx "$hash26" .digest || exit 1
    fi
); }
# recover_config26：从保存的状态尝试恢复。注意区分恢复文件与让系统重新读取文件。
recover_config26(){ (
    umask 077
    [ ! -L "$CONFIG" ] || exit 1
    [ -d "$STATE_DIR" ] || mkdir -p "$STATE_DIR" || exit 1
    [ -s "$CONFIG" ] || exit 0
    _i13_validate_config "$CONFIG" && grep -Eq '^AUTO_SWITCH=(开启|关闭)$' "$CONFIG" && exit 0
    # Preserve extensions in otherwise well-formed legacy files.
    awk -F= 'BEGIN{ok=1} /^[[:space:]]*($|#)/{next}
    NF<2||++seen[$1]>1{ok=0}
    $1=="AUTO_SWITCH"&&$2~/^(开启|关闭)$/{master=1}
    END{exit !(ok&&master)}' "$CONFIG" && grep -Eq '^[A-Z][A-Z0-9_]*=' "$CONFIG" && {
        awk -F= 'NR==FNR{if(NF>1)a[$1]=1;next} $1 in a' "$MODDIR/config.prop" "$CONFIG" > "$STATE_DIR/known.$$" || exit 1
        if _i13_validate_config "$STATE_DIR/known.$$";then rm -f "$STATE_DIR/known.$$";exit 0;fi
        rm -f "$STATE_DIR/known.$$"
    }
    tmp26="$DATA_DIR/.repair26.$$"
    mkdir "$tmp26" || exit 1
    trap 'rm -rf "$tmp26"' EXIT
    if [ -f "$DATA_DIR/config.damaged" ];then
        if [ -f "$DATA_DIR/config.damaged.1" ];then mv -f "$DATA_DIR/config.damaged.1" "$DATA_DIR/config.damaged.2" || exit 1;fi
        mv -f "$DATA_DIR/config.damaged" "$DATA_DIR/config.damaged.1" || exit 1
    fi
    cp "$CONFIG" "$tmp26/original" && chmod 600 "$tmp26/original" && mv -f "$tmp26/original" "$DATA_DIR/config.damaged" || exit 1
    for src26 in "$DATA_DIR/upgrade.last/config.prop" "$DATA_DIR/upgrade.prev/config.prop" "$DATA_DIR/config.before-repair";do
        valid_backup26 "$src26" || continue
        cp "$src26" "$tmp26/new" || exit 1
        break
    done
    [ -s "$tmp26/new" ] || sed 's/^AUTO_SWITCH=.*/AUTO_SWITCH=关闭/' "$MODDIR/config.prop" > "$tmp26/new" || exit 1
    if grep -qx 'AUTO_SWITCH=关闭' "$CONFIG" || ! grep -qx 'AUTO_SWITCH=开启' "$CONFIG";then
        sed -i 's/^AUTO_SWITCH=.*/AUTO_SWITCH=关闭/' "$tmp26/new" || exit 1
    fi
    _i13_validate_config "$tmp26/new" && chmod 600 "$tmp26/new" && mv -f "$tmp26/new" "$CONFIG" || exit 1
    global_log CONFIG recovered26
); }

# 只处理已知数据文件。正常运行不主动扫描目录。
group27(){
    case "$1" in
      scenes) echo 'scenes.v1 presets13.v1 scene13.v1';;
      clock) echo 'windows.v1 calendar.v1 calendar13.v1 sched13.v1 catchup.v1';;
      logic) echo 'groups.v1 nested.v1 chains.v1 order.v1 timings.v1';;
      alert) echo 'alerts.v1';;
      monitor) echo 'monitor.v1';;
      action) echo 'shortcut.v1';;
      limits)echo 'limits.v1';;
      context)echo 'context.v1';;
      policy)echo 'automation.v1';;
      priority)echo 'order.v1';;
      schedule)echo 'sched13.v1 catchup.v1';;
      subscription)echo 'subscription.v1';;
      learning) echo 'learn.v1';;
      *)return 2;;
    esac
}
# valid27：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
valid27(){ (
    [ ! -L "$2" ] && [ -f "$2" ] || exit 1
    case "$1" in
      config.prop) _i13_validate_config "$2" && grep -Eq '^AUTO_SWITCH=(开启|关闭)$' "$2";;
      applist.txt) _i13_validate_applist "$2";;
      *) _i13_validate_advanced "$1" "$2";;
    esac
); }
candidate27(){ (
    for d27 in "$DATA_DIR/upgrade.last" "$DATA_DIR/upgrade.prev";do
        [ -d "$d27" ] && [ ! -L "$d27" ] && [ ! -L "$d27/.digest" ] && [ -s "$d27/.digest" ] || continue
        valid27 "$1" "$d27/$1" || continue
        h27=$(cd "$d27" && sha256sum "./$1") && grep -Fqx "$h27" "$d27/.digest" || continue
        echo "$d27/$1"; exit 0
    done
    exit 1
); }
change27(){ (
    umask 077
    case "$1" in
      category27) list27=$(group27 "$2") || exit 2;;
      recover27) list27=$HISTORY9;;
      auto27) list27='monitor.v1 alerts.v1 shortcut.v1 sched13.v1 catchup.v1';;
      *)exit 2;;
    esac
    stage27="$DATA_DIR/.stage27.$$"
    mkdir "$stage27" || exit 1
    trap 'rm -rf "$stage27"' EXIT
    todo27=
    for v27 in $list27;do
        a27="$DATA_DIR/$v27"
        [ ! -L "$a27" ] || exit 1
        [ -f "$a27" ] || continue
        if [ "$1" != category27 ];then
            case "$v27" in config.prop|applist.txt) continue;; esac
            valid27 "$v27" "$a27" && continue
            from27=$(candidate27 "$v27") || exit 3
            cp "$from27" "$stage27/$v27" && valid27 "$v27" "$stage27/$v27" || exit 1
        fi
        todo27="$todo27 $v27"
    done
    [ -n "$todo27" ] || { echo NONE;exit 0; }
    begin9 "$1" || exit 1
    save9 undo "$1" || { finish9 fail;exit 1; }
    for v27 in $todo27;do
        a27="$DATA_DIR/$v27"
        if [ "$1" != category27 ];then
            mv -f "$stage27/$v27" "$a27" && valid27 "$v27" "$a27"
        else
            rm -f "$a27" && [ ! -e "$a27" ]
        fi || { finish9 fail;exit 1; }
    done
    finish9 ok || exit 1
    global_log CONFIG "$1 count=$(echo "$todo27" | wc -w)"
    echo OK
); }
opts27(){
    detail27=0;purge27=0
    if [ -f "$DATA_DIR/options27" ];then
        read -r detail27 purge27 < "$DATA_DIR/options27" || detail27=0
        case "$detail27" in ''|*[!0-9]*)detail27=0;;esac
        [ "$purge27" = 1 ] || purge27=0
    fi
}
# review27：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
review27(){ (
    case "$1" in
      config)
        for n27 in $HISTORY9;do
            p27="$DATA_DIR/$n27"
            if [ -L "$p27" ];then echo "$n27 : LINK";continue;fi
            [ -f "$p27" ] || continue
            if valid27 "$n27" "$p27";then result27=OK
            elif candidate27 "$n27" >/dev/null;then result27=INVALID_BACKUP
            else result27=INVALID;fi
            echo "$n27 : $result27"
        done;;
      safety)
        echo "ADB=$(adb_get)"
        pid27=$(adbd_pid 2>/dev/null)
        case "$pid27" in ''|*[!0-9]*)echo ADBD_UID=?;;*)echo "ADBD_UID=$(process_uid "$pid27")";;esac
        echo "ADBD=$(getprop init.svc.adbd)"
        echo "WIFI=$(settings_cmd get global adb_wifi_enabled)"
        if wireless_clear;then echo WIRELESS=CLEAR;else echo WIRELESS=RESERVED;fi
        for k27 in ro.adb.secure ro.debuggable service.adb.tls.port service.adb.tcp.port persist.adb.tcp.port sys.usb.state;do
            v27=$(getprop "$k27" 2>/dev/null)
            echo "$k27=${v27:-?}"
        done
        for k27 in service.adb.tcp.port persist.adb.tcp.port;do
            tcp27=$(getprop "$k27" 2>/dev/null)
            case "$tcp27" in ''|0|-1|*[!0-9]*)continue;;esac
            [ "$tcp27" -le 65535 ] 2>/dev/null || continue
            hex27=$(printf '%04X' "$tcp27") || continue
            for proto27 in tcp tcp6;do
                src27="/proc/net/$proto27"
                [ -r "$src27" ] || { echo "$proto27=?";continue; }
                awk -v port="$hex27" -v proto="$proto27" '$4=="0A"{split($2,p,":");if(p[2]==port){seen=1;print proto,port,(p[1]~/^0+$/?"ANY":"BOUND")}}END{if(!seen)print proto,port,"NOT_OBSERVED"}' "$src27" 2>/dev/null || echo "$proto27=?"
            done
        done
        for k27 in /sys/class/typec/port*/data_role /sys/class/typec/port*/power_role /sys/class/udc/*/current_speed /sys/class/udc/*/maximum_speed "$USB_SYSFS_ROOT"/usb/real_type "$USB_SYSFS_ROOT"/usb/usb_type "$USB_SYSFS_ROOT"/usb/moisture_detected;do
            [ -r "$k27" ] || continue
            echo "${k27##*/}=$(head -c 128 "$k27" 2>/dev/null)"
        done;;
      faults)
        if [ -s "$LOG28/faults" ];then
          awk '{s=$5" "$6" "$10;count[s]++;last[s]=$1" "$2; first[s]=first[s]?first[s]:last[s]}END{for(s in count) print s,"x"count[s],first[s],"->",last[s]}' "$LOG28/faults"
          tail -n 2 "$LOG28/faults"
        else echo NONE;fi;;
      health)
        echo "SDK=$(getprop ro.build.version.sdk) ABI=$(getprop ro.product.cpu.abi)"
        echo "MODE=$run_mode"
        if watcher_alive;then
            p27=$(watcher_pid)
            echo "PID=$p27"
            case "$p27" in ''|*[!0-9]*)exit 1;;esac
            awk '/^(VmRSS|VmHWM|Threads|voluntary_ctxt_switches|nonvoluntary_ctxt_switches):/{print}' "/proc/$p27/status" 2>/dev/null || echo 'RSS=?'
        else echo PID=-;fi
        df -k "$DATA_DIR" 2>/dev/null | tail -n 1
        du -sk "$STATE_DIR" "$DATA_DIR/history9" 2>/dev/null || :
        for cmd27 in sha256sum flock timeout settings cmd getprop;do
            if command -v "$cmd27" >/dev/null;then echo "$cmd27 OK";else echo "$cmd27 ?";fi
        done;;
      activity)
        if [ -s "${HIST29:-$STATE_DIR}/activity27" ];then tail -n 1024 "${HIST29:-$STATE_DIR}/activity27";else echo NONE;fi;;
      *)exit 2;;
    esac
); }

startup27(){
    [ -f "$DATA_DIR/auto27" ] && [ ! -L "$DATA_DIR/auto27" ] || return 0
    grep -qx 1 "$DATA_DIR/auto27" || return 0
    if ! change27 auto27 >/dev/null;then
        global_log CONFIG 'auto_recovery_unavailable'
        return 1
    fi
}
