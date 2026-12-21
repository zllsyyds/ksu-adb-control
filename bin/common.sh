#!/system/bin/sh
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
#   watcher_needed         判断当前配置是否需要后台监听
#   settings_cmd           调用系统 settings 命令（带路径回退）
#   adb_get / dev_get      读取 USB 调试 / 开发者选项状态
#   set_adb / set_dev      修改 USB 调试 / 开发者选项状态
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
#   watcher_pid / watcher_alive  读取/校验监听进程
#   stop_watcher           停止监听进程
#   cleanup_stray_watchers 清理没有 PID 记录的旧监听进程
#   start_watcher          按配置启动监听进程
# =========================================================

# 持久化数据目录：故意放在模块目录之外，模块升级/热安装替换目录时不会丢配置。
DATA_DIR="${DISABLE_ADB_DATA_DIR:-/data/adb/disable_adb_inte}"
CONFIG="$DATA_DIR/config.prop"          # 用户配置（KEY=VALUE，可被 shell source）
APP_LIST_FILE="$DATA_DIR/applist.txt"   # WebUI 选择的包名列表，每行一个包名
STATE_DIR="$DATA_DIR/state"             # 运行状态、监听日志、下载临时文件
WATCHER="$MODDIR/bin/usb_watch.sh"      # 后台监听脚本绝对路径
WATCHER_PID_FILE="$STATE_DIR/watcher.pid"
WATCHER_LOG="$STATE_DIR/watcher.log"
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
    mkdir -p "$DATA_DIR" "$STATE_DIR" 2>/dev/null
    if [ ! -f "$CONFIG" ] && [ -f "$MODDIR/config.prop" ]; then
        cp "$MODDIR/config.prop" "$CONFIG" 2>/dev/null || true
        chmod 644 "$CONFIG" 2>/dev/null || true
    fi
}

# 读取配置：先赋默认值，再用 config.prop 覆盖；所有布尔开关只接受“开启/关闭”。
# 调用方应保证 MODDIR 与 DATA_DIR 已设置（由本文件顶部完成）。
# 参数：无
# 返回：无；结果保存在 AUTO_SWITCH / PLUG_ADB_ON / ... 这些全局变量里。
# 为什么先给默认值：如果配置文件丢了、被删了或某一行写错，脚本仍然能正常工作。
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

    # 去掉配置值末尾可能存在的回车符（CRLF 文件兼容），保证开关判断稳定。
    AUTO_SWITCH=${AUTO_SWITCH%"$CR"}
    PLUG_ADB_ON=${PLUG_ADB_ON%"$CR"}
    UNPLUG_ADB_OFF=${UNPLUG_ADB_OFF%"$CR"}
    APP_GUARD=${APP_GUARD%"$CR"}
    BOOT_UNLOAD_INTE=${BOOT_UNLOAD_INTE%"$CR"}
    BOOT_CLOSE_ADB=${BOOT_CLOSE_ADB%"$CR"}
    BOOT_CLOSE_DEV=${BOOT_CLOSE_DEV%"$CR"}
    UNLOAD_MODULES=${UNLOAD_MODULES%"$CR"}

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
# 返回：0 表示“需要监听”，1 表示“不需要监听”。
watcher_needed() {
    [ "$AUTO_SWITCH" = "开启" ] || return 1
    if [ "$APP_GUARD" = "开启" ] || [ "$PLUG_ADB_ON" = "开启" ] || [ "$UNPLUG_ADB_OFF" = "开启" ]; then
        return 0
    fi
    return 1
}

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
adb_get() {
    settings_cmd get global adb_enabled 2>/dev/null | tr -d '\r\n '
}

# 读取当前开发者选项总开关状态（1/0/空字符串）。
# 参数：无
# 返回：通过标准输出打印 1、0 或空字符串。
dev_get() {
    settings_cmd get global development_settings_enabled 2>/dev/null | tr -d '\r\n '
}

# 写入 USB 调试开关状态；失败时静默忽略，由调用方稍后通过状态刷新确认。
# 参数：$1 为 1（开启）或 0（关闭）。
# 返回：无。
set_adb() {
    settings_cmd put global adb_enabled "$1" 2>/dev/null || true
}

# 写入开发者选项开关状态；失败时静默忽略。
# 参数：$1 为 1（开启）或 0（关闭）。
# 返回：无。
set_dev() {
    settings_cmd put global development_settings_enabled "$1" 2>/dev/null || true
}

# 按配置卸载内核模块（默认 inte），兼容不同品牌的 rmmod 路径与 busybox。
# 模块名只允许字母、数字、下划线和连字符，避免参数注入。
# 调用前请先 load_config。
# 参数：无（读取 BOOT_UNLOAD_INTE 与 UNLOAD_MODULES）
# 返回：始终返回 0，失败不影响开机流程。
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
export_logs() {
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

# 根据数据线状态应用自动规则。
# 参数：$1=usb 状态（1 已连接 / 0 未连接），$2=应用保护状态（1 命中 / 0 未命中）。
# 规则优先级：总开关关闭 > 应用保护 > 插线开启/拔线关闭。
# 返回：无；只负责按规则调用 set_adb 修改系统设置。
# 例子：数据线插着且 PLUG_ADB_ON=开启 -> 把 adb_enabled 设成 1；
#       数据线拔掉且 UNPLUG_ADB_OFF=开启 -> 把 adb_enabled 设成 0。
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
    # 2a. 先扫描所有名称包含 usb/pc_port/typec/otg 的电源节点目录中的 online 文件，
    #     兼容厂商自定义节点名（例如部分平板/折叠屏）。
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
        online_found=1
        if value_is_on "$v"; then
            echo 1
            return 0
        fi
    done
    # 2b. 再检查常见固定路径（保持对老机型的兼容）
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
# 参数：无
# 返回：0 表示读取成功并通过标准输出打印 PID；1 表示没有或格式非法。
watcher_pid() {
    [ -r "$WATCHER_PID_FILE" ] || return 1
    p=""
    read -r p < "$WATCHER_PID_FILE" 2>/dev/null
    case "$p" in
        ''|*[!0-9]*) return 1 ;;
    esac
    echo "$p"
}

# 监听进程是否存活：先检查 PID，再核对 /proc/<pid>/cmdline 是否确实是 usb_watch.sh，
# 避免 PID 被其它进程复用后误判。
# 参数：无
# 返回：0 表示存活且确实是监听脚本，1 表示没有运行。
watcher_alive() {
    p=$(watcher_pid) || return 1
    kill -0 "$p" 2>/dev/null || return 1
    # 尽量确认该 PID 确实是我们的监听脚本
    if [ -r "/proc/$p/cmdline" ]; then
        (tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null | grep -q 'usb_watch.sh') 2>/dev/null || return 1
    fi
    return 0
}

# 停止当前记录的监听进程并清理 PID 文件；不扫描 /proc，适合频繁调用。
# 参数：无
# 返回：始终返回 0（即使本来就没有监听进程）。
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
# 参数：无
# 返回：始终返回 0。
# /proc/[0-9]* 是系统中每个正在运行的进程目录；cmdline 是该进程的启动命令。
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
        # 只清理本模块的监听脚本，避免误杀其它模块同名的进程
        case "$second" in
            "$WATCHER"|"$MODDIR/bin/usb_watch.sh"|*/disable_adb_inte/bin/usb_watch.sh)
                kill "$opid" 2>/dev/null || true
                kill -9 "$opid" 2>/dev/null || true
                ;;
        esac
    done
    return 0
}

# 启动后台监听进程。
# 调用前会重新读取配置并判断 watcher_needed：不需要监听时直接停止旧进程。
# 使用 nohup（存在时）防止父脚本退出导致监听被挂断。
# 参数：无
# 返回：始终返回 0；监听是否真正运行可用 watcher_alive 检查。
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
