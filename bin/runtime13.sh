#!/system/bin/sh
# SPDX-FileCopyrightText: 2026 zllsyyds
# 事件与诊断
# 将运行事件写入有容量限制的记录。读取位置用游标表示，便于界面只获取新内容。读取硬件信息失败时保留未知状态。
# SPDX-License-Identifier: MIT
# =========================================================
# 运行时后端：事件日志 ack/cursor/replay、事件源整合、
# 系统受限区三态探针、运行计数、服务/资源概览、健康分、
# 故障现场环、兼容性学习复查、安装体检与一键修复。
#
# 本文件只定义函数与路径变量，source 时不产生其它副作用。
# 调用方式（ctl.sh 加载 common.sh / policy.sh / health.sh 之后）：
#   . "$MODDIR/bin/runtime13.sh"
#   runtime13_cmd <sub> [args...]
# 监听进程 usb_watch.sh 通过 r13_watch_* 钩子接入（见文件尾部）。
#
# 兼容性：
#   - 事件日志复用 state/events11.jsonl 的 v1 行格式与 .1/.2/.3 轮转，
#     旧命令 events-read / events-since / events-ack 不受影响。
#   - 新增事件类型 USER / SCREEN / NET / KEYS 仅来自辅助事件源。
#   - 所有探针 best-effort：能证实输出 observed，能证伪输出 absent，
#     其余一律 unknown；绝不把包名/密钥原文写入日志或故障环。
#   - 只读命令零副作用；修复/写入类子命令必须显式调用，默认不执行。
#
# 测试钩子（环境变量可覆盖）：
#   R13_JOURNAL R13_CURSOR_DIR R13_COUNTERS R13_FAULTS R13_RESOURCES
#   R13_KEYS_BASE R13_KEYS_FILE R13_TYPEC_ROOT R13_GADGET_ROOT
#   R13_SELINUX_ENFORCE USB_SYSFS_ROOT DISABLE_ADB_DATA_DIR
# =========================================================

if [ -z "${STATE_DIR:-}" ]; then
    STATE_DIR="${DATA_DIR:-/data/adb/disable_adb_inte}/state"
fi
if [ -z "${DATA_DIR:-}" ]; then
    DATA_DIR="/data/adb/disable_adb_inte"
fi

R13_JOURNAL="${R13_JOURNAL:-${HIST29:-$STATE_DIR}/events11.jsonl}"
R13_CURSOR_DIR="${R13_CURSOR_DIR:-$STATE_DIR/consumers13}"
R13_COUNTERS="${R13_COUNTERS:-$STATE_DIR/counters13}"
R13_FAULTS="${R13_FAULTS:-$STATE_DIR/faults13}"
R13_RESOURCES="${R13_RESOURCES:-$STATE_DIR/resources13}"
R13_KEYS_BASE="${R13_KEYS_BASE:-$DATA_DIR/keys13.base}"
R13_KEYS_FILE="${R13_KEYS_FILE:-/data/misc/adb/adb_keys}"
R13_TYPEC_ROOT="${R13_TYPEC_ROOT:-/sys/class/typec}"
R13_GADGET_ROOT="${R13_GADGET_ROOT:-/sys/class/android_usb/android0}"
R13_SELINUX_ENFORCE="${R13_SELINUX_ENFORCE:-/sys/fs/selinux/enforce}"
R13_AUX_STATE="${R13_AUX_STATE:-$STATE_DIR/aux13}"
R13_MAX_CONSUMERS="${R13_MAX_CONSUMERS:-16}"
R13_JOURNAL_BYTES="${R13_JOURNAL_BYTES:-196608}"
R13_FAULT_MAX="${R13_FAULT_MAX:-20}"
R13_RES_MAX="${R13_RES_MAX:-30}"
R13_MERGE_WINDOW_MS="${R13_MERGE_WINDOW_MS:-2000}"
R13_CR=$(printf '\r')

# ---------- 通用小工具 ----------

# 毫秒时钟：优先 date +%s%3N，不支持时退化为秒*1000（精度降级但可用）。
# r13_ms：处理时间。表示持续时长的数值与日历时间不能直接互相替代。
r13_ms() {
    if [ -z "${R13_MS_MODE:-}" ]; then
        _r13m=$(date +%s%3N 2>/dev/null | tr -d '\r\n ')
        case "$_r13m" in ''|*[!0-9]*) R13_MS_MODE=s ;; *) R13_MS_MODE=ms ;; esac
    fi
    if [ "$R13_MS_MODE" = ms ]; then
        date +%s%3N 2>/dev/null | tr -d '\r\n '
    else
        _r13m=$(date +%s 2>/dev/null | tr -d '\r\n ')
        case "$_r13m" in ''|*[!0-9]*) _r13m=0 ;; esac
        printf '%s000' "$_r13m"
    fi
}

# 带超时执行（timeout 不存在时直接执行，调用方自行保证命令轻量）。
_r13_to() {
    _r13t=$1
    shift
    if command -v timeout >/dev/null 2>&1; then
        timeout "$_r13t" "$@" 2>/dev/null
    else
        "$@" 2>/dev/null
    fi
}

# 开机秒数（与 policy.sh ticks 一致；未加载时自带兜底）。
# _r13_ticks：处理时间。表示持续时长的数值与日历时间不能直接互相替代。
_r13_ticks() {
    if command -v ticks >/dev/null 2>&1; then
        ticks
    else
        _r13u=0
        if IFS=" ." read -r _r13u _r13rest < /proc/uptime; then :; fi
        case "$_r13u" in ''|*[!0-9]*) _r13u=0 ;; esac
        printf '%s' "$_r13u"
    fi
}

# 监听进程存活判定：与 common.sh 的 watcher_alive 同口径（PID + /proc/<pid>/cmdline
# 核对），不扫描 /proc、不回写 PID 文件，只读命令可安全调用。
# 只做 kill -0 会把被 SIGKILL 后尚未回收的僵尸、或 PID 被复用的进程误判为“运行中”。
# _r13_watcher_live：检查或管理监听状态。监听是接收变化提醒的过程，与是否允许调试是两回事。
_r13_watcher_live() {
    case "${1:-}" in ''|*[!0-9]*) return 1 ;; esac
    if command -v watcher_matches >/dev/null 2>&1; then
        watcher_matches "$1"
    else
        kill -0 "$1" 2>/dev/null
    fi
}

# 事件类型白名单：旧类型 + 辅助源类型。
# _r13_kind_ok：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
_r13_kind_ok() {
    case "${1:-}" in
        ALL|USB|ADB|DEV|CONFIG|RADIO|CONTEXT|LIMITED|DECISION|USER|SCREEN|NET|KEYS) return 0 ;;
    esac
    return 1
}

# 消费者 ID：小写字母开头，仅小写字母/数字/下划线/连字符，最长 32。
# _r13_consumer_ok：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
_r13_consumer_ok() {
    _r13c="${1:-}"
    [ -n "$_r13c" ] || return 1
    [ "${#_r13c}" -le 32 ] || return 1
    case "$_r13c" in [a-z]*) ;; *) return 1 ;; esac
    case "$_r13c" in *[!a-z0-9_-]*) return 1 ;; esac
    return 0
}

# 事件 ID：epoch-pid-seq-tick，只允许数字和连字符，最长 80。
# _r13_id_ok：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
_r13_id_ok() {
    _r13i="${1:-}"
    [ -n "$_r13i" ] || return 1
    [ "${#_r13i}" -le 80 ] || return 1
    case "$_r13i" in *[!0-9-]*) return 1 ;; esac
    return 0
}

# 按旧→新顺序输出全部轮转日志（与 ctl.sh events-read 相同顺序）。
# _r13_cat_journal：按事件记录的位置读取或更新历史，记录过去发生的事情并不会让手机再次执行它。
_r13_cat_journal() {
    for _r13p in "$R13_JOURNAL.3" "$R13_JOURNAL.2" "$R13_JOURNAL.1" "$R13_JOURNAL"; do
        if [ -r "$_r13p" ]; then cat "$_r13p"; fi
    done
}

# ---------- 事件日志：追加 / 轮转 / 去抖合并 ----------

# 追加一条 v1 事件（与 modes.sh event11 完全相同的行格式与轮转策略）。
# 参数：$1=类型 $2=usb(0|1) $3=target(0|1|keep)。订阅关闭时不记录。
# r13_journal_add：按事件记录的位置读取或更新历史，记录过去发生的事情并不会让手机再次执行它。
r13_journal_add() {
    _r13_kind_ok "$1" || return 2
    [ "$1" = ALL ] && return 2
    [ -s "$DATA_DIR/subscription.v1" ] || return 0
    case "${2:-}" in 0|1) ;; *) set -- "$1" 0 "${3:-keep}" ;; esac
    case "${3:-}" in 0|1) ;; *) set -- "$1" "$2" keep ;; esac
    [ -d "$STATE_DIR" ] || mkdir -p "$STATE_DIR" 2>/dev/null || return 1
    r13_seq=$(( ${r13_seq:-0} + 1 ))
    (
        umask 077
        if [ -f "$R13_JOURNAL" ] &&
           [ "$(wc -c < "$R13_JOURNAL" | tr -d ' ')" -ge "$R13_JOURNAL_BYTES" ] 2>/dev/null; then
            for _r13o in 2 1; do
                if [ -f "$R13_JOURNAL.$_r13o" ]; then
                    mv -f "$R13_JOURNAL.$_r13o" "$R13_JOURNAL.$((_r13o + 1))" || exit 1
                fi
            done
            mv -f "$R13_JOURNAL" "$R13_JOURNAL.1" || exit 1
        fi
        _r13e=$(date +%s) || exit 1
        printf '{"v":1,"id":"%s-%s-%s-%s","time":%s,"event":"%s","usb":%s,"target":"%s"}\n' \
            "$_r13e" "$$" "$r13_seq" "${now:-$(_r13_ticks)}" "$_r13e" "$1" "$2" "$3" >> "$R13_JOURNAL"
    ) || return 1
    r13_count EVENTS
    return 0
}

# 去抖合并后追加：窗口内相同 类型+usb+target 只记一次，其余计入 MERGED。
# 返回 0=已写入，1=被合并，2=参数非法。
# r13_journal_emit：按事件记录的位置读取或更新历史，记录过去发生的事情并不会让手机再次执行它。
r13_journal_emit() {
    _r13_kind_ok "$1" || return 2
    _r13sig="$1:${2:-0}:${3:-keep}"
    _r13now=$(r13_ms)
    if [ "${r13_last_sig:-}" = "$_r13sig" ] &&
       [ $((_r13now - ${r13_last_ms:-0})) -lt "$R13_MERGE_WINDOW_MS" ] 2>/dev/null; then
        r13_count MERGED
        return 1
    fi
    r13_last_sig=$_r13sig
    r13_last_ms=$_r13now
    r13_journal_add "$@"
}

# 日志统计（只读）。
# r13_journal_stats：按事件记录的位置读取或更新历史，记录过去发生的事情并不会让手机再次执行它。
r13_journal_stats() {
    _r13lines=0; _r13bytes=0; _r13rot=0
    for _r13p in "$R13_JOURNAL.3" "$R13_JOURNAL.2" "$R13_JOURNAL.1" "$R13_JOURNAL"; do
        [ -r "$_r13p" ] || continue
        _r13n=$(wc -l < "$_r13p" | tr -d ' ')
        _r13b=$(wc -c < "$_r13p" | tr -d ' ')
        case "$_r13n" in ''|*[!0-9]*) _r13n=0 ;; esac
        case "$_r13b" in ''|*[!0-9]*) _r13b=0 ;; esac
        _r13lines=$((_r13lines + _r13n))
        _r13bytes=$((_r13bytes + _r13b))
        case "$_r13p" in "$R13_JOURNAL") ;; *) _r13rot=$((_r13rot + 1)) ;; esac
    done
    _r13old=$(_r13_cat_journal | head -n 1 | sed -n 's/.*"id":"\([0-9-]*\)".*/\1/p')
    _r13new=$(_r13_cat_journal | tail -n 1 | sed -n 's/.*"id":"\([0-9-]*\)".*/\1/p')
    _r13cons=0
    if [ -d "$R13_CURSOR_DIR" ]; then
        for _r13f in "$R13_CURSOR_DIR"/cursor.*; do
            [ -f "$_r13f" ] && _r13cons=$((_r13cons + 1))
        done
    fi
    printf 'JOURNAL_LINES=%s\nJOURNAL_BYTES=%s\nOLDEST_ID=%s\nNEWEST_ID=%s\nROTATIONS=%s\nCONSUMERS=%s\n' \
        "$_r13lines" "$_r13bytes" "$_r13old" "$_r13new" "$_r13rot" "$_r13cons"
}

# 读取日志：$1=类型(默认 ALL) $2=条数(默认 200，最大 500)，旧→新。
# r13_journal_read：按事件记录的位置读取或更新历史，记录过去发生的事情并不会让手机再次执行它。
r13_journal_read() {
    _r13k="${1:-ALL}"
    _r13_kind_ok "$_r13k" || return 2
    _r13n="${2:-200}"
    case "$_r13n" in ''|*[!0-9]*|0*) return 2 ;; esac
    [ "$_r13n" -le 500 ] || _r13n=500
    _r13_cat_journal | awk -v k="$_r13k" 'k=="ALL"||index($0,"\"event\":\"" k "\"")' | tail -n "$_r13n"
}

# 清空日志与全部消费者游标（显式写操作）。
# r13_journal_clear：按事件记录的位置读取或更新历史，记录过去发生的事情并不会让手机再次执行它。
r13_journal_clear() {
    rm -f "$R13_JOURNAL" "$R13_JOURNAL.1" "$R13_JOURNAL.2" "$R13_JOURNAL.3" 2>/dev/null
    rm -f "$R13_CURSOR_DIR"/cursor.* 2>/dev/null
    if [ -e "$R13_JOURNAL" ]; then echo "CLEARED=0"; return 1; fi
    echo "CLEARED=1"
}

# ---------- 消费者 ack / cursor / replay ----------

# ack <consumer> [event_id]：无 id 查询游标；有 id 校验存在后原子保存。
r13_ack() {
    _r13_consumer_ok "${1:-}" || return 2
    _r13cf="$R13_CURSOR_DIR/cursor.$1"
    if [ -z "${2:-}" ]; then
        _r13cur=""
        if [ -r "$_r13cf" ]; then read -r _r13cur _r13stamp < "$_r13cf"; fi
        printf 'CURSOR=%s\n' "$_r13cur"
        return 0
    fi
    _r13_id_ok "$2" || return 2
    if ! _r13_cat_journal | grep -Fq "\"id\":\"$2\""; then
        echo "GAP"
        return 2
    fi
    mkdir -p "$R13_CURSOR_DIR" 2>/dev/null || return 1
    if [ ! -f "$_r13cf" ]; then
        _r13n=0
        for _r13f in "$R13_CURSOR_DIR"/cursor.*; do
            [ -f "$_r13f" ] && _r13n=$((_r13n + 1))
        done
        if [ "$_r13n" -ge "$R13_MAX_CONSUMERS" ]; then echo "FULL=1"; return 1; fi
    fi
    (umask 077; printf '%s %s\n' "$2" "$(date +%s)" > "$_r13cf.$$" && mv -f "$_r13cf.$$" "$_r13cf") || return 1
    r13_count ACKED
    echo "OK"
}

# cursor <consumer>：只读游标。
# r13_cursor：按事件记录的位置读取或更新历史，记录过去发生的事情并不会让手机再次执行它。
r13_cursor() {
    _r13_consumer_ok "${1:-}" || return 2
    _r13cur=""
    if [ -r "$R13_CURSOR_DIR/cursor.$1" ]; then
        read -r _r13cur _r13stamp < "$R13_CURSOR_DIR/cursor.$1"
    fi
    printf 'CURSOR=%s\n' "$_r13cur"
}

# replay <consumer> [kind] [limit]：游标之后的事件；锚点被轮转掉输出 GAP。
# 游标为空时从头回放。语义与旧 events-since 一致。
# r13_replay：按事件记录的位置读取或更新历史，记录过去发生的事情并不会让手机再次执行它。
r13_replay() {
    _r13_consumer_ok "${1:-}" || return 2
    _r13k="${2:-ALL}"
    _r13_kind_ok "$_r13k" || return 2
    _r13n="${3:-500}"
    case "$_r13n" in ''|*[!0-9]*|0*) return 2 ;; esac
    [ "$_r13n" -le 500 ] || _r13n=500
    _r13cur=""
    if [ -r "$R13_CURSOR_DIR/cursor.$1" ]; then
        read -r _r13cur _r13stamp < "$R13_CURSOR_DIR/cursor.$1"
    fi
    if [ -n "$_r13cur" ]; then
        _r13_cat_journal | awk -v k="$_r13k" -v anchor="$_r13cur" -v lim="$_r13n" '
            index($0,"\"id\":\"" anchor "\""){ok=1;next}
            ok&&(k=="ALL"||index($0,"\"event\":\"" k "\"")){print;if(++n>=lim)exit}
            END{if(!ok)print "GAP"}'
    else
        _r13_cat_journal | awk -v k="$_r13k" -v lim="$_r13n" '
            k=="ALL"||index($0,"\"event\":\"" k "\""){print;if(++n>=lim)exit}'
    fi
    r13_count REPLAYED
    return 0
}

# consumers：每行 <consumer> <cursor|->。
r13_consumers() {
    [ -d "$R13_CURSOR_DIR" ] || return 0
    for _r13f in "$R13_CURSOR_DIR"/cursor.*; do
        [ -f "$_r13f" ] || continue
        _r13name=${_r13f##*/cursor.}
        _r13_consumer_ok "$_r13name" || continue
        _r13cur="-"
        read -r _r13cur _r13stamp < "$_r13f" 2>/dev/null
        [ -n "$_r13cur" ] || _r13cur="-"
        printf '%s %s\n' "$_r13name" "$_r13cur"
    done
}

# ---------- 运行计数 ----------
# 计数文件 KEY=VALUE；监听进程用内存累计 + 定期 flush，
# 一次性命令用 r13_count 直接原子累加，两者按增量合并不会互相覆盖。

R13_COUNTER_KEYS="EVENTS FALLBACK WAKES SHELL_CALLS SETTINGS_READS SETTINGS_WRITES LOG_WRITES MERGED REPLAYED ACKED RESP_MS_LAST RULE_MS_LAST RULE_MS_TOTAL"

# _r13_counter_name_ok：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
_r13_counter_name_ok() {
    case " $R13_COUNTER_KEYS " in *" ${1:-} "*) return 0 ;; esac
    return 1
}

# r13_count NAME [N]：把增量直接合并进计数文件（原子替换）。
r13_count() {
    if command -v mode_passive >/dev/null 2>&1 && mode_passive; then return 0; fi
    _r13_counter_name_ok "$1" || return 2
    _r13d="${2:-1}"
    case "$_r13d" in ''|*[!0-9]*) return 2 ;; esac
    [ -d "$STATE_DIR" ] || mkdir -p "$STATE_DIR" 2>/dev/null || return 1
    (
        umask 077
        if [ -r "$R13_COUNTERS" ]; then cat "$R13_COUNTERS"; fi
    ) | awk -v k="$1" -v d="$_r13d" '
        BEGIN{done=0}
        {
            split($0,kv,"=")
            if(kv[1]==k){print k"="(kv[2]+d);done=1;next}
            print
        }
        END{if(!done)print k"="d}' > "$R13_COUNTERS.$$" 2>/dev/null &&
        mv -f "$R13_COUNTERS.$$" "$R13_COUNTERS" 2>/dev/null || {
            rm -f "$R13_COUNTERS.$$" 2>/dev/null
            return 1
        }
    return 0
}

# 设置“最后值”类计数（RESP_MS_LAST / RULE_MS_LAST）：覆盖而非累加。
_r13_counter_set() {
    _r13_counter_name_ok "$1" || return 2
    case "${2:-}" in ''|*[!0-9]*) return 2 ;; esac
    [ -d "$STATE_DIR" ] || mkdir -p "$STATE_DIR" 2>/dev/null || return 1
    (
        umask 077
        if [ -r "$R13_COUNTERS" ]; then grep -v "^$1=" "$R13_COUNTERS" 2>/dev/null; fi
        printf '%s=%s\n' "$1" "$2"
    ) > "$R13_COUNTERS.$$" 2>/dev/null &&
        mv -f "$R13_COUNTERS.$$" "$R13_COUNTERS" 2>/dev/null || {
            rm -f "$R13_COUNTERS.$$" 2>/dev/null
            return 1
        }
    return 0
}

# 监听进程内存计数初始化 / 累计 / 落盘。flush 只写增量，
# 与一次性命令的 r13_count 并发安全（都走原子替换，增量不丢）。
# r13_watch_init：检查或管理监听状态。监听是接收变化提醒的过程，与是否允许调试是两回事。
r13_watch_init() {
    r13_c_events=0; r13_c_fallback=0; r13_c_wakes=0; r13_c_log=0
    r13_f_events=0; r13_f_fallback=0; r13_f_wakes=0; r13_f_log=0
    r13_flush_at=0
    r13_aux_at=0
    r13_seq=0
    r13_last_sig=""; r13_last_ms=0
    r13_t_wake=0; r13_t_rule0=0
    r13_rule_last=0; r13_rule_total=0
    r13_resp_last=0
}

r13_counters_flush() {
    _r13d=""
    [ "$((${r13_c_events:-0} - ${r13_f_events:-0}))" -le 0 ] ||
        _r13d="$_r13d EVENTS=$((r13_c_events - r13_f_events))"
    [ "$((${r13_c_fallback:-0} - ${r13_f_fallback:-0}))" -le 0 ] ||
        _r13d="$_r13d FALLBACK=$((r13_c_fallback - r13_f_fallback))"
    [ "$((${r13_c_wakes:-0} - ${r13_f_wakes:-0}))" -le 0 ] ||
        _r13d="$_r13d WAKES=$((r13_c_wakes - r13_f_wakes))"
    [ "$((${r13_c_log:-0} - ${r13_f_log:-0}))" -le 0 ] ||
        _r13d="$_r13d LOG_WRITES=$((r13_c_log - r13_f_log))"
    if [ -n "$_r13d" ]; then
        [ -d "$STATE_DIR" ] || mkdir -p "$STATE_DIR" 2>/dev/null || return 1
        (
            umask 077
            if [ -r "$R13_COUNTERS" ]; then cat "$R13_COUNTERS"; fi
        ) | awk -v d="${_r13d# }" '
            BEGIN{n=split(d,a," ");for(i=1;i<=n;i++){split(a[i],b,"=");add[b[1]]=b[2]}}
            {
                split($0,kv,"=")
                if(kv[1] in add){print kv[1]"="(kv[2]+add[kv[1]]);delete add[kv[1]];next}
                print
            }
            END{for(k in add)print k"="add[k]}' > "$R13_COUNTERS.$$" 2>/dev/null &&
            mv -f "$R13_COUNTERS.$$" "$R13_COUNTERS" 2>/dev/null || {
                rm -f "$R13_COUNTERS.$$" 2>/dev/null
                return 1
            }
        r13_f_events=$r13_c_events; r13_f_fallback=$r13_c_fallback
        r13_f_wakes=$r13_c_wakes; r13_f_log=$r13_c_log
    fi
    if [ "${r13_rule_last:-0}" -gt 0 ] 2>/dev/null; then
        _r13_counter_set RULE_MS_LAST "$r13_rule_last"
        r13_count RULE_MS_TOTAL "$r13_rule_last"
        r13_rule_last=0
    fi
    if [ "${r13_resp_last:-0}" -gt 0 ] 2>/dev/null; then
        _r13_counter_set RESP_MS_LAST "$r13_resp_last"
        r13_resp_last=0
    fi
    return 0
}

# r13_counters_report：为定位问题整理运行信息。记录只代表采样当时，不能替代最新回读。
r13_counters_report() {
    for _r13k in $R13_COUNTER_KEYS; do
        _r13v=0
        if [ -r "$R13_COUNTERS" ]; then
            _r13v=$(awk -F= -v k="$_r13k" '$1==k{print $2;exit}' "$R13_COUNTERS" 2>/dev/null)
        fi
        case "$_r13v" in ''|*[!0-9]*) _r13v=0 ;; esac
        printf '%s=%s\n' "$_r13k" "$_r13v"
    done
}

# r13_counters_reset：结束当前工作或清理旧状态。检查操作针对的是页面、临时数据还是持久配置。
r13_counters_reset() {
    rm -f "$R13_COUNTERS" 2>/dev/null
    r13_watch_init
    echo "OK"
}

# 计数包装：settings 读/写与外部 shell 调用（探针内部使用）。
r13_settings_get() {
    r13_count SETTINGS_READS
    settings_cmd get "$@"
}
r13_settings_put() {
    r13_count SETTINGS_WRITES
    settings_cmd put "$@"
}

# ---------- 事件源整合（无新增常驻进程） ----------

r13_abi() {
    # 内核可以是 64 位，Android 用户空间却只装了 32 位程序。
    # 先按系统首选 ABI 选择动态库，属性缺失时再看内核报告。
    _abi300=$(getprop ro.product.cpu.abi 2>/dev/null)
    case "$_abi300" in
        arm64-v8a) printf aarch64;return 0;;
        armeabi-v7a|armeabi) printf armv7a;return 0;;
        x86) printf i686;return 0;;
        x86_64|riscv64) printf %s "$_abi300";return 0;;
    esac
    case "$(uname -m)" in
        aarch64|arm64*) printf 'aarch64' ;;
        arm*) printf 'armv7a' ;;
        x86_64) printf 'x86_64' ;;
        i?86) printf 'i686' ;;
        riscv64) printf 'riscv64' ;;
        *) return 1 ;;
    esac
}

# 自适应轮询建议：与 usb_watch wait_usb 的核心间隔策略一致。
# 参数：event_running missed usb resting [unified channel]
r13_poll_plan() {
    _r13er="${1:-0}"; _r13miss="${2:-0}"; _r13usb="${3:-0}"; _r13rest="${4:-0}"
    _r13uni="${5:-0}"; _r13chan="${6:-}"
    if [ "$_r13er" = 1 ]; then
        if [ "$_r13miss" = 1 ]; then
            printf 'INTERVAL=2\nPOLL_REASON=missed_event\n'
        elif [ "$_r13usb" = 1 ]; then
            printf 'INTERVAL=5\nPOLL_REASON=cable_attached\n'
        elif [ "$_r13rest" = 1 ] && [ "$_r13uni" = 1 ] && [ "$_r13chan" = READY ]; then
            printf 'INTERVAL=30\nPOLL_REASON=resting_calibrated\n'
        else
            printf 'INTERVAL=15\nPOLL_REASON=event_idle\n'
        fi
    else
        if [ "$_r13usb" = 1 ]; then
            printf 'INTERVAL=1\nPOLL_REASON=poll_attached\n'
        else
            printf 'INTERVAL=2\nPOLL_REASON=poll_fallback\n'
        fi
    fi
}

# 当前事件模式（只读 events.mode；owner 已退出视为 off）。
_r13_event_mode() {
    _r13em=off
    if [ -r "$STATE_DIR/events.mode" ]; then
        read -r _r13own _r13val < "$STATE_DIR/events.mode" 2>/dev/null
        case "$_r13own" in
            ''|*[!0-9]*) ;;
            *)
                if _r13_watcher_live "$_r13own"; then
                    case "$_r13val" in READY|SYSFS|POLL|HYBRID) _r13em=$_r13val ;; esac
                fi ;;
        esac
    fi
    printf '%s' "$_r13em"
}

# 事件源可用性总览（只读）。
r13_sources() {
    _r13abi=$(r13_abi) || _r13abi=""
    _r13native=0; _r13unified=0
    if [ -n "$_r13abi" ] && [ -x "$MODDIR/bin/cable-event-$_r13abi" ]; then _r13native=1; fi
    if [ -n "$_r13abi" ] && [ -r "$MODDIR/bin/events-$_r13abi.so" ] &&
       [ -r "$MODDIR/bin/observer.dex" ] && command -v app_process >/dev/null 2>&1; then
        _r13unified=1
    fi
    _r13ino=unknown
    if [ -r /proc/sys/fs/inotify/max_user_watches ]; then _r13ino=1; fi
    _r13lc=0
    command -v logcat >/dev/null 2>&1 && _r13lc=1
    _r13em=$(_r13_event_mode)
    _r13usb=$(usb_state 2>/dev/null)
    case "$_r13usb" in 0|1) ;; *) _r13usb=0 ;; esac
    _r13er=0; _r13uni=0
    case "$_r13em" in READY|SYSFS|HYBRID) _r13er=1 ;; esac
    [ "$_r13em" = READY ] && _r13uni=1
    printf 'SOURCE_NATIVE=%s\nSOURCE_UNIFIED=%s\nSOURCE_INOTIFY=%s\nSOURCE_LOGCAT=%s\nEVENT_MODE=%s\n' \
        "$_r13native" "$_r13unified" "$_r13ino" "$_r13lc" "$_r13em"
    r13_poll_plan "$_r13er" 0 "$_r13usb" 0 "$_r13uni" "$_r13em"
}

# 一次性有界 logcat 事件读取：用户切换/屏幕/锁屏/网络线索。
# 输出 epoch|logcat|kind；logcat 不可用输出 LOGCAT=unavailable。
# r13_logcat_events：为定位问题整理运行信息。记录只代表采样当时，不能替代最新回读。
r13_logcat_events() {
    if ! command -v logcat >/dev/null 2>&1; then
        echo "LOGCAT=unavailable"
        return 0
    fi
    r13_count SHELL_CALLS
    _r13raw=$(_r13_to 3 logcat -d -b events -t 300 2>/dev/null)
    _r13rc=$?
    # 命令存在但执行失败且无输出（如桩命令 exit 127 / 权限拒绝）视为不可用。
    if [ -z "$_r13raw" ] && [ "$_r13rc" -ne 0 ]; then
        echo "LOGCAT=unavailable"
        return 0
    fi
    printf '%s\n' "$_r13raw" | awk '
        /am_switch_user|am_user_switch|user_switch/{kind="user_switch"}
        /screen_toggled|power_screen_state/{kind="screen"}
        /keyguard/{kind="lock"}
        /connectivity_change|wifi_network_switch|netd_connected/{kind="net"}
        kind!=""{
            # 事件日志时间戳 MM-DD HH:MM:SS.mmm；尽力换算 epoch，失败记 0。
            ts=$1" "$2
            sub(/\.[0-9]+$/,"",ts)
            print ts"|"kind
            kind=""
        }' | head -n 40 | while IFS='|' read -r _r13ts _r13kind; do
            _r13e=$(date -d "$_r13ts" +%s 2>/dev/null | tr -d '\r\n ')
            case "$_r13e" in ''|*[!0-9]*) _r13e=0 ;; esac
            printf '%s|logcat|%s\n' "$_r13e" "$_r13kind"
        done
    return 0
}

# ---------- 三态探针（10 个系统受限区） ----------
# 约定：observed=有正面证据；absent=有明确反证；unknown=无法判断。

# 1) 当前 PC 证据与置信度。
r13_probe_pc() {
    _r13usb=$(usb_state 2>/dev/null)
    case "$_r13usb" in 0|1) ;; *) _r13usb=unknown ;; esac
    _r13st=$(diag_prop sys.usb.state)
    _r13gadget=unknown
    if [ -r "$R13_GADGET_ROOT/state" ]; then
        read -r _r13gadget < "$R13_GADGET_ROOT/state" 2>/dev/null
        _r13gadget=$(printf '%s' "$_r13gadget" | tr -d '\r\n' | tr -cd 'A-Za-z_')
        [ -n "$_r13gadget" ] || _r13gadget=unknown
    fi
    _r13tcp=$(getprop service.adb.tcp.port 2>/dev/null | tr -d '\r\n ')
    case "$_r13tcp" in ''|0|-1) _r13tcp= ;; esac
    _r13ev=unknown; _r13conf=unknown
    case "$_r13st" in
        *adb*)
            if [ "$_r13usb" = 1 ] || [ "$_r13gadget" = CONFIGURED ]; then
                _r13ev=observed; _r13conf=high
            else
                _r13ev=observed; _r13conf=medium
            fi ;;
        *)
            if [ "$_r13gadget" = CONFIGURED ] && [ "$_r13usb" = 1 ]; then
                _r13ev=observed; _r13conf=medium
            elif [ -n "$_r13tcp" ]; then
                _r13ev=observed; _r13conf=low
            elif [ "$_r13usb" = 0 ] && [ "$_r13gadget" != unknown ] && [ "$_r13gadget" != CONFIGURED ]; then
                _r13ev=absent; _r13conf=medium
            fi ;;
    esac
    printf 'PC_EVIDENCE=%s\nPC_CONFIDENCE=%s\n' "$_r13ev" "$_r13conf"
}

# 2) 授权密钥集合：基线 / 变化。只输出数量与状态，绝不输出密钥内容。
# _r13_keys_digest：计算或比较内容摘要，帮助发现文件改变或传输不完整。
_r13_keys_digest() {
    if [ -r "$R13_KEYS_FILE" ]; then
        _r13n=$(awk 'NF{n++} END{print n+0}' "$R13_KEYS_FILE" 2>/dev/null)
        _r13h=none
        if command -v sha256sum >/dev/null 2>&1; then
            _r13h=$(sha256sum "$R13_KEYS_FILE" 2>/dev/null | awk '{print $1}')
            case "$_r13h" in ''|*[!a-f0-9]*) _r13h=none ;; esac
        fi
        printf '%s %s' "${_r13n:-0}" "$_r13h"
        return 0
    fi
    return 1
}

r13_keys_baseline() {
    _r13d=$(_r13_keys_digest) || { echo "KEYS_BASELINE=unreadable"; return 1; }
    (umask 077; printf '%s\n' "$_r13d" > "$R13_KEYS_BASE.$$" && mv -f "$R13_KEYS_BASE.$$" "$R13_KEYS_BASE") || return 1
    echo "OK"
}

r13_probe_keys() {
    _r13d=$(_r13_keys_digest) || { printf 'KEYS_STATE=unknown\nKEYS_COUNT=unknown\n'; return 0; }
    _r13n=${_r13d%% *}
    if [ ! -s "$R13_KEYS_BASE" ]; then
        printf 'KEYS_STATE=no_baseline\nKEYS_COUNT=%s\n' "$_r13n"
        return 0
    fi
    read -r _r13bn _r13bh < "$R13_KEYS_BASE" 2>/dev/null
    if [ "$_r13d" = "$_r13bn $_r13bh" ]; then
        printf 'KEYS_STATE=unchanged\nKEYS_COUNT=%s\n' "$_r13n"
    else
        printf 'KEYS_STATE=changed\nKEYS_COUNT=%s\n' "$_r13n"
    fi
}

# keys-check：变化时向事件日志记一条 KEYS（订阅开启且非被动模式）。
# r13_keys_check：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_keys_check() {
    _r13out=$(r13_probe_keys)
    printf '%s\n' "$_r13out"
    case "$_r13out" in
        KEYS_STATE=changed*)
            if ! command -v mode_passive >/dev/null 2>&1 || ! mode_passive; then
                r13_journal_emit KEYS 0 keep
            fi ;;
    esac
}

# 3) 临时授权信息与队列钩子。
r13_probe_tempauth() {
    _r13n=0; _r13next=unknown
    for _r13f in "$DATA_DIR"/expiry11/key.*; do
        [ -f "$_r13f" ] || continue
        _r13n=$((_r13n + 1))
        read -r _r13end < "$_r13f" 2>/dev/null || continue
        case "$_r13end" in ''|*[!0-9]*) continue ;; esac
        if [ "$_r13next" = unknown ] || [ "$_r13end" -lt "$_r13next" ]; then
            _r13next=$_r13end
        fi
    done
    _r13q=unknown
    if command -v dumpsys >/dev/null 2>&1; then
        if _r13_to 2 dumpsys usb | grep -Eq 'mPermissionRequest|pending.*authoriz|UsbDebuggingManager.*request'; then
            _r13q=observed
        fi
    fi
    printf 'TEMP_AUTH_COUNT=%s\nTEMP_AUTH_NEXT=%s\nTEMP_AUTH_QUEUE=%s\n' "$_r13n" "$_r13next" "$_r13q"
}

# 4) ADB 写入者线索（与 signals11 相同口径）。
# r13_probe_writer：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
r13_probe_writer() {
    _r13w=unknown
    if command -v dumpsys >/dev/null 2>&1; then
        _r13w=$(_r13_to 2 dumpsys settings | grep -E 'name=adb_enabled([ ,]|$)' | head -1 |
            sed -n 's/.*packageName=\([a-zA-Z0-9_.]*\).*/\1/p')
        [ -n "$_r13w" ] || _r13w=unknown
    fi
    printf 'WRITER_HINT=%s\n' "$_r13w"
}

# 5) USB 传输证据。
r13_probe_transfer() {
    _r13fs=unknown; _r13ta=unknown
    if command -v dumpsys >/dev/null 2>&1; then
        _r13u=$(_r13_to 2 dumpsys usb | grep -Ei 'mCurrentFunctions=|mMtpEnabled=|mTransferInProgress=' | head -10)
        case "$_r13u" in *mtp*|*ptp*|*mMtpEnabled=true*) _r13fs=observed ;; esac
        case "$_r13u" in *mTransferInProgress=true*) _r13ta=reported ;; esac
    fi
    printf 'FILE_SESSION=%s\nTRANSFER_ACTIVITY=%s\n' "$_r13fs" "$_r13ta"
}

# 6) 多窗口 / PiP / 分身解析。
# r13_probe_window：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_probe_window() {
    _r13mw=unknown; _r13pip=unknown; _r13clone=unknown; _r13ru=unknown
    if command -v dumpsys >/dev/null 2>&1; then
        _r13w=$(_r13_to 2 dumpsys activity activities |
            grep -Ei 'windowingMode=|mResumedActivity|topResumedActivity|split-screen|multi-window|pinned' | head -80)
        if [ -n "$_r13w" ]; then
            case "$_r13w" in
                *split-screen*|*multi-window*|*windowingMode=3*|*windowingMode=4*|*windowingMode=6*) _r13mw=observed ;;
                *) _r13mw=absent ;;
            esac
            case "$_r13w" in *pinned*|*windowingMode=2*) _r13pip=observed ;; *) _r13pip=absent ;; esac
            _r13ru=$(printf '%s\n' "$_r13w" | sed -n 's/.* u\([0-9][0-9]*\) [a-zA-Z0-9_.]*\/.*/\1/p' | head -1)
            [ -n "$_r13ru" ] || _r13ru=unknown
        fi
        _r13users=$(_r13_to 2 dumpsys user)
        if [ -n "$_r13users" ]; then
            case "$_r13users" in
                *[Cc]lone*|*u999*) _r13clone=observed ;;
                *) _r13clone=absent ;;
            esac
        fi
    fi
    printf 'MULTI_WINDOW=%s\nPIP=%s\nCLONE=%s\nRESUMED_USER=%s\n' "$_r13mw" "$_r13pip" "$_r13clone" "$_r13ru"
}

# 7) 投屏 / 游戏 / 耳机线索。
r13_probe_media() {
    _r13proj=unknown; _r13game=unknown; _r13head=unknown
    if command -v dumpsys >/dev/null 2>&1; then
        if _r13_to 1 dumpsys media_projection | grep -Eq 'packageName=|mProjectionGrant=[^n ]'; then _r13proj=observed; fi
        if _r13_to 1 dumpsys game | grep -Eq 'game mode: (performance|battery)|mGameMode=[23]'; then _r13game=observed; fi
        if _r13_to 1 dumpsys audio | grep -Eiq 'connected.*(headset|headphone|a2dp)|(headset|headphone|a2dp).*connected'; then _r13head=observed; fi
    fi
    printf 'PROJECTION=%s\nGAME=%s\nHEADSET=%s\n' "$_r13proj" "$_r13game" "$_r13head"
}

# 8) 线缆 / 供电 / Type-C 细节（只读 sysfs，测试可改根目录）。
r13_probe_cable() {
    _r13seen=0
    if [ -r "$R13_GADGET_ROOT/state" ]; then
        read -r _r13v < "$R13_GADGET_ROOT/state" 2>/dev/null
        _r13v=$(printf '%s' "$_r13v" | tr -d '\r\n' | tr -cd 'A-Za-z_')
        if [ -n "$_r13v" ]; then printf 'GADGET_STATE=%s\n' "$_r13v"; _r13seen=1; fi
    fi
    _r13ps="${USB_SYSFS_ROOT:-/sys/class/power_supply}"
    for _r13f in "$_r13ps/usb/real_type" "$_r13ps/usb/usb_type" "$_r13ps/usb/input_current_limit" \
                 "$_r13ps/usb/current_max" "$_r13ps/usb/voltage_max" "$_r13ps/usb/pd_active" \
                 "$_r13ps/usb/moisture_detected" \
                 "$R13_TYPEC_ROOT"/port*/data_role "$R13_TYPEC_ROOT"/port*/power_role \
                 "$R13_TYPEC_ROOT"/port*/port_type "$R13_TYPEC_ROOT"/port*/power_operation_mode \
                 "$R13_TYPEC_ROOT"/port*/usb_power_delivery_revision \
                 "$R13_TYPEC_ROOT"/port*-cable/type "$R13_TYPEC_ROOT"/port*-cable/plug_type \
                 /sys/class/udc/*/current_speed /sys/class/udc/*/state; do
        [ -r "$_r13f" ] || continue
        read -r _r13v < "$_r13f" 2>/dev/null || continue
        _r13v=$(printf '%.100s' "$_r13v" | tr -d '\r' | tr -cd 'A-Za-z0-9_ .,-')
        [ -n "$_r13v" ] || continue
        printf '%s=%s\n' "${_r13f##*/}" "$_r13v"
        _r13seen=1
    done
    if [ "$_r13seen" = 1 ]; then echo "CABLE=observed"; else echo "CABLE=unknown"; fi
}

# 9) 通知能力。
r13_probe_notify() {
    if command -v cmd >/dev/null 2>&1 && _r13_to 2 cmd notification help | grep -q post; then
        echo "NOTIFY=post"
    else
        echo "NOTIFY=local_or_unknown"
    fi
}

# 10) 每用户范围感知。
r13_probe_users() {
    _r13cur=unknown; _r13n=unknown
    if command -v am >/dev/null 2>&1; then
        _r13cur=$(_r13_to 2 am get-current-user | tr -d '\r\n ')
        case "$_r13cur" in ''|*[!0-9]*|0?*) _r13cur=unknown ;; esac
    fi
    if command -v dumpsys >/dev/null 2>&1; then
        _r13u=$(_r13_to 2 dumpsys user | grep -c 'UserInfo{')
        case "$_r13u" in ''|*[!0-9]*) ;; *) [ "$_r13u" -gt 0 ] && _r13n=$_r13u ;; esac
    fi
    printf 'CURRENT_USER=%s\nUSERS_COUNT=%s\nSCOPE=device\n' "$_r13cur" "$_r13n"
}

# probes [area]：单区或全部 10 区。
r13_probes() {
    _r13area="${1:-all}"
    case "$_r13area" in
        all)
            for _r13a in pc keys tempauth writer transfer window media cable notify users; do
                "r13_probe_$_r13a"
            done ;;
        pc|keys|tempauth|writer|transfer|window|media|cable|notify|users)
            "r13_probe_$_r13area" ;;
        *) return 2 ;;
    esac
}

# ---------- 服务概览与资源采样 ----------

r13_services() {
    _r13wp=""
    if command -v watcher_pid >/dev/null 2>&1; then
        _r13wp=$(watcher_pid 2>/dev/null) || _r13wp=""
    elif [ -r "$WATCHER_PID_FILE" ]; then
        read -r _r13wp < "$WATCHER_PID_FILE" 2>/dev/null || _r13wp=""
    fi
    case "$_r13wp" in ''|*[!0-9]*) _r13wp="" ;; esac
    _r13wstate=stopped
    if [ -n "$_r13wp" ] && _r13_watcher_live "$_r13wp"; then _r13wstate=running; fi
    printf 'SERVICE=watcher STATE=%s PID=%s\n' "$_r13wstate" "$_r13wp"
    _r13adbd=$(diag_prop init.svc.adbd)
    case "$_r13adbd" in running|stopped|restarting) ;; *) _r13adbd=unknown ;; esac
    _r13apid=""
    for _r13p in $(pidof adbd 2>/dev/null); do
        case "$_r13p" in ''|*[!0-9]*) continue ;; esac
        _r13apid=$_r13p; break
    done
    printf 'SERVICE=adbd STATE=%s PID=%s\n' "$_r13adbd" "$_r13apid"
    # 监听的子进程：统一 observer / 兼容 cable-event 助手（只读 /proc）。
    _r13obs=stopped; _r13helper=stopped; _r13opid=""; _r13hpid=""
    if [ -n "$_r13wp" ] && [ -r "/proc/$_r13wp/task/$_r13wp/children" ]; then
        read -r _r13kids < "/proc/$_r13wp/task/$_r13wp/children" 2>/dev/null
        for _r13k in $_r13kids; do
            case "$_r13k" in ''|*[!0-9]*) continue ;; esac
            [ -r "/proc/$_r13k/cmdline" ] || continue
            _r13cmd=$(tr '\0' ' ' < "/proc/$_r13k/cmdline" 2>/dev/null)
            case "$_r13cmd" in
                *adb_usb_observer*|*adb_usb_events*|*AdbObserver*) _r13obs=running; _r13opid=$_r13k ;;
                *cable-event*) _r13helper=running; _r13hpid=$_r13k ;;
            esac
        done
    fi
    printf 'SERVICE=observer STATE=%s PID=%s\n' "$_r13obs" "$_r13opid"
    printf 'SERVICE=events_helper STATE=%s PID=%s\n' "$_r13helper" "$_r13hpid"
    printf 'EVENT_MODE=%s\n' "$(_r13_event_mode)"
}

# resources [pid]：PSS/RSS/CPU/线程/fd，默认取监听进程。
r13_resources() {
    _r13pid="${1:-}"
    if [ -z "$_r13pid" ]; then
        if command -v watcher_pid >/dev/null 2>&1; then
            _r13pid=$(watcher_pid 2>/dev/null) || _r13pid=""
        fi
    fi
    case "$_r13pid" in ''|*[!0-9]*) printf 'PID=\nRSS_KB=unknown\nPSS_KB=unknown\nCPU_TICKS=unknown\nTHREADS=unknown\nFDS=unknown\n'; return 0 ;; esac
    [ "${#_r13pid}" -le 7 ] || return 2
    if [ ! -r "/proc/$_r13pid/status" ]; then
        printf 'PID=%s\nRSS_KB=unknown\nPSS_KB=unknown\nCPU_TICKS=unknown\nTHREADS=unknown\nFDS=unknown\n' "$_r13pid"
        return 0
    fi
    _r13rss=$(awk '/^VmRSS:/{print $2;exit}' "/proc/$_r13pid/status" 2>/dev/null)
    _r13thr=$(awk '/^Threads:/{print $2;exit}' "/proc/$_r13pid/status" 2>/dev/null)
    case "$_r13rss" in ''|*[!0-9]*) _r13rss=unknown ;; esac
    case "$_r13thr" in ''|*[!0-9]*) _r13thr=unknown ;; esac
    # comm 可能含空格/括号：去掉最后一个 ')' 之前的内容再取字段。
    _r13cpu=$(sed 's/.*) //' "/proc/$_r13pid/stat" 2>/dev/null | awk '{print $12+$13}')
    case "$_r13cpu" in ''|*[!0-9]*) _r13cpu=unknown ;; esac
    _r13fds=$(ls -1 "/proc/$_r13pid/fd" 2>/dev/null | wc -l | tr -d ' ')
    case "$_r13fds" in ''|*[!0-9]*) _r13fds=unknown ;; esac
    _r13pss=unknown
    if command -v dumpsys >/dev/null 2>&1; then
        _r13pss=$(_r13_to 3 dumpsys meminfo "$_r13pid" | awk '/TOTAL PSS:/{print $3;exit} /TOTAL:/{print $2;exit}')
        case "$_r13pss" in ''|*[!0-9]*) _r13pss=unknown ;; esac
    fi
    printf 'PID=%s\nRSS_KB=%s\nPSS_KB=%s\nCPU_TICKS=%s\nTHREADS=%s\nFDS=%s\n' \
        "$_r13pid" "$_r13rss" "$_r13pss" "$_r13cpu" "$_r13thr" "$_r13fds"
}

# 显式采样：追加到有界资源环（最近 30 条）。
r13_resource_sample() {
    _r13out=$(r13_resources "${1:-}")
    _r13pid=""; _r13rss=unknown; _r13pss=unknown; _r13cpu=unknown; _r13thr=unknown; _r13fds=unknown
    while IFS='=' read -r _r13k _r13v; do
        case "$_r13k" in
            PID) _r13pid=$_r13v ;; RSS_KB) _r13rss=$_r13v ;; PSS_KB) _r13pss=$_r13v ;;
            CPU_TICKS) _r13cpu=$_r13v ;; THREADS) _r13thr=$_r13v ;; FDS) _r13fds=$_r13v ;;
        esac
    done <<R13RES
$_r13out
R13RES
    [ -d "$STATE_DIR" ] || mkdir -p "$STATE_DIR" 2>/dev/null || return 1
    (
        umask 077
        {
            if [ -r "$R13_RESOURCES" ]; then tail -n $((R13_RES_MAX - 1)) "$R13_RESOURCES" 2>/dev/null; fi
            printf '%s|%s|%s|%s|%s|%s|%s\n' "$(date +%s)" "$_r13pid" "$_r13rss" "$_r13pss" "$_r13cpu" "$_r13thr" "$_r13fds"
        } > "$R13_RESOURCES.$$" && mv -f "$R13_RESOURCES.$$" "$R13_RESOURCES"
    ) || { rm -f "$R13_RESOURCES.$$" 2>/dev/null; return 1; }
    echo "OK"
}

r13_resource_history() {
    [ -r "$R13_RESOURCES" ] && cat "$R13_RESOURCES"
    return 0
}

# ---------- 健康分（只读） ----------

r13_health_score() {
    _r13score=100
    _r13basis=""
    _r13hr=""
    if command -v health_report >/dev/null 2>&1; then
        _r13hr=$(health_report 2>/dev/null)
    fi
    _r13ded() {
        _r13score=$((_r13score - $1))
        [ "$_r13score" -ge 0 ] || _r13score=0
        if [ -z "$_r13basis" ]; then _r13basis=$2; else _r13basis="$_r13basis,$2"; fi
    }
    case "$_r13hr" in
        *"ROOT=0"*) _r13ded 30 no_root ;;
    esac
    case "$_r13hr" in
        *"CONFIG=0"*) _r13ded 10 no_config ;;
    esac
    case "$_r13hr" in
        *"USB_DETECT=0"*) _r13ded 10 no_usb_detect ;;
    esac
    if printf '%s\n' "$_r13hr" | grep -q 'WATCHER_NEEDED=1' &&
       printf '%s\n' "$_r13hr" | grep -q 'WATCHER=0'; then
        _r13ded 25 watcher_down
    fi
    _r13em=$(_r13_event_mode)
    case "$_r13em" in
        POLL) _r13ded 10 poll_mode ;;
        HYBRID) _r13ded 5 hybrid_mode ;;
    esac
    if [ -r "$R13_FAULTS" ]; then
        _r13fn=$(wc -l < "$R13_FAULTS" | tr -d ' ')
        case "$_r13fn" in ''|*[!0-9]*) _r13fn=0 ;; esac
        if [ "$_r13fn" -gt 0 ]; then
            _r13pen=$((_r13fn * 5))
            [ "$_r13pen" -le 20 ] || _r13pen=20
            _r13ded "$_r13pen" recent_faults
        fi
    fi
    [ -n "$_r13basis" ] || _r13basis=ok
    printf 'HEALTH_SCORE=%s\nHEALTH_BASIS=%s\n' "$_r13score" "$_r13basis"
}

# ---------- 故障现场环 ----------
# 行格式：epoch|wake|usb|rule|target|before|after|retry|verify
# 字段全部白名单校验，不含包名/路径/密钥。最多 20 条。

# _r13_code_ok：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
_r13_code_ok() {
    case "${1:-}" in ''|*[!A-Za-z0-9_-]*) return 1 ;; esac
    [ "${#1}" -le 48 ] || return 1
    return 0
}

# r13_fault_add wake usb rule target before after retry verify
r13_fault_add() {
    _r13_code_ok "$1" || return 2
    _r13_code_ok "$3" || return 2
    _r13_code_ok "$8" || return 2
    case "$2:$4" in [01]:[01]) ;; *) return 2 ;; esac
    case "$5" in 0|1|unknown) ;; *) set -- "$1" "$2" "$3" "$4" unknown "$6" "$7" "$8" ;; esac
    case "$6" in 0|1|unknown) ;; *) set -- "$1" "$2" "$3" "$4" "$5" unknown "$7" "$8" ;; esac
    case "$7" in ''|*[!0-9]*) set -- "$1" "$2" "$3" "$4" "$5" "$6" 0 "$8" ;; esac
    [ -d "$STATE_DIR" ] || mkdir -p "$STATE_DIR" 2>/dev/null || return 1
    (
        umask 077
        {
            if [ -r "$R13_FAULTS" ]; then tail -n $((R13_FAULT_MAX - 1)) "$R13_FAULTS" 2>/dev/null; fi
            printf '%s|%s|%s|%s|%s|%s|%s|%s|%s\n' "$(date +%s)" "$1" "$2" "$3" "$4" "$5" "$6" "$7" "$8"
        } > "$R13_FAULTS.$$" && mv -f "$R13_FAULTS.$$" "$R13_FAULTS"
    ) || { rm -f "$R13_FAULTS.$$" 2>/dev/null; return 1; }
    return 0
}

# faults：每行 fN|epoch|wake|usb|rule|target|before|after|retry|verify。
# fN 为当前环内序号（旧→新）；环滚动后序号会移动，导出文件里带原始行。
r13_faults_list() {
    [ -r "$R13_FAULTS" ] || return 0
    awk -F'|' 'NF==9{printf "f%d|%s\n",NR,$0}' "$R13_FAULTS"
}

_r13_fault_line() {
    case "${1:-}" in f[0-9]*) ;; *) return 2 ;; esac
    _r13n=${1#f}
    case "$_r13n" in ''|*[!0-9]*|0*) return 2 ;; esac
    [ "$_r13n" -le "$R13_FAULT_MAX" ] || return 2
    [ -r "$R13_FAULTS" ] || return 1
    sed -n "${_r13n}p" "$R13_FAULTS"
}

# fault-compare fA fB：逐字段差异；完全一致输出 SAME=1。
r13_fault_compare() {
    _r13a=$(_r13_fault_line "$1") || return 2
    _r13b=$(_r13_fault_line "$2") || return 2
    [ -n "$_r13a" ] && [ -n "$_r13b" ] || return 2
    if [ "$_r13a" = "$_r13b" ]; then echo "SAME=1"; return 0; fi
    printf '%s\n%s\n' "$_r13a" "$_r13b" | awk -F'|' '
        NR==1{for(i=1;i<=9;i++)a[i]=$i;next}
        NR==2{
            names[1]="epoch";names[2]="wake";names[3]="usb";names[4]="rule";names[5]="target"
            names[6]="before";names[7]="after";names[8]="retry";names[9]="verify"
            for(i=1;i<=9;i++)if(a[i]!=$i)printf "FIELD=%s A=%s B=%s\n",names[i],a[i],$i
        }'
}

# 脱敏导出：环内只有状态码，无包名/路径；固定文件名 + noclobber。
# r13_faults_export：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
r13_faults_export() {
    _r13ts=$(date '+%Y%m%d-%H%M%S' 2>/dev/null | tr -d '\r\n ')
    case "$_r13ts" in ''|*[!0-9-]*) _r13ts=0 ;; esac
    _r13dir=""
    if command -v export_dir >/dev/null 2>&1; then _r13dir=$(export_dir 2>/dev/null); fi
    if [ -z "$_r13dir" ]; then
        if [ -n "${DISABLE_ADB_EXPORT_DIR:-}" ]; then _r13dir="$DISABLE_ADB_EXPORT_DIR"
        elif [ -d /storage/emulated/0/Download ]; then _r13dir=/storage/emulated/0/Download
        else _r13dir=/data/local/tmp; fi
    fi
    _r13dir=$(printf '%s' "$_r13dir" | tr -d '\r\n')
    _r13dir=${_r13dir%/}
    [ -n "$_r13dir" ] || _r13dir=/data/local/tmp
    _r13seen=""
    for _r13base in "$_r13dir" /data/local/tmp; do
        [ -n "$_r13base" ] || continue
        [ "$_r13base" = "$_r13seen" ] && continue
        _r13seen=$_r13base
        mkdir -p "$_r13base" 2>/dev/null || continue
        _r13i=0
        while [ "$_r13i" -lt 50 ]; do
            if [ "$_r13i" -eq 0 ]; then
                _r13out="$_r13base/disable_adb_inte-faults-$_r13ts.txt"
            else
                _r13out="$_r13base/disable_adb_inte-faults-$_r13ts-$_r13i.txt"
            fi
            if ( set -C; r13_faults_list > "$_r13out" ) 2>/dev/null; then
                chmod 644 "$_r13out" 2>/dev/null || true
                echo "FAULTS=$_r13out"
                return 0
            fi
            _r13i=$((_r13i + 1))
        done
    done
    echo "faults export failed" >&2
    return 1
}

# r13_faults_clear：结束当前工作或清理旧状态。检查操作针对的是页面、临时数据还是持久配置。
r13_faults_clear() {
    rm -f "$R13_FAULTS" 2>/dev/null
    if [ -e "$R13_FAULTS" ]; then echo "CLEARED=0"; return 1; fi
    echo "CLEARED=1"
}

# ---------- 兼容性学习 / 复查 ----------

r13_compat_status() {
    if [ -s "$DATA_DIR/learn.v1" ]; then echo "COMPAT_LEARN=on"; else echo "COMPAT_LEARN=off"; fi
    _r13n=0; _r13last=""
    if [ -s "$STATE_DIR/learned.v1" ]; then
        read -r _r13n _r13last < "$STATE_DIR/learned.v1" 2>/dev/null
        case "$_r13n" in ''|*[!0-9]*) _r13n=0 ;; esac
    fi
    _r13em=$(_r13_event_mode)
    case "$_r13em" in
        READY|SYSFS) _r13mode=unified ;;
        HYBRID) _r13mode=compat ;;
        POLL) _r13mode=poll ;;
        *) _r13mode=off ;;
    esac
    if [ "$_r13n" -ge 2 ] && [ "$_r13mode" = unified ]; then _r13mode=compat; fi
    printf 'COMPAT_MODE=%s\nCOMPAT_FAILURES=%s\nCOMPAT_LAST=%s\n' "$_r13mode" "$_r13n" "$_r13last"
}

# 显式复查：清空失败记录并请求监听在空闲时重试合并 observer。
# r13_compat_recheck：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_compat_recheck() {
    rm -f "$STATE_DIR/learned.v1" 2>/dev/null
    [ -d "$STATE_DIR" ] || mkdir -p "$STATE_DIR" 2>/dev/null || return 1
    (umask 077; date +%s > "$STATE_DIR/recheck13.$$" && mv -f "$STATE_DIR/recheck13.$$" "$STATE_DIR/recheck13") || return 1
    echo "OK"
}

# ---------- 安装 / 版本 / ABI / 管理器 / SELinux 体检（只读） ----------

# r13_install_check：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_install_check() {
    _r13ver=unknown; _r13vc=unknown
    if [ -r "$MODDIR/module.prop" ]; then
        _r13ver=$(grep '^version=' "$MODDIR/module.prop" 2>/dev/null | head -1 | cut -d= -f2 | tr -d '\r' | tr -cd 'A-Za-z0-9._-')
        _r13vc=$(grep '^versionCode=' "$MODDIR/module.prop" 2>/dev/null | head -1 | cut -d= -f2 | tr -d '\r\n ')
        [ -n "$_r13ver" ] || _r13ver=unknown
        case "$_r13vc" in ''|*[!0-9]*) _r13vc=unknown ;; esac
    fi
    _r13abi=$(r13_abi) || _r13abi=unknown
    _r13helper=0
    if [ "$_r13abi" != unknown ] && [ -x "$MODDIR/bin/cable-event-$_r13abi" ]; then _r13helper=1; fi
    _r13mgr=unknown
    if command -v _health_manager >/dev/null 2>&1; then
        _r13mgr=$(_health_manager)
    fi
    _r13se=unknown
    if command -v getenforce >/dev/null 2>&1; then
        _r13se=$(getenforce 2>/dev/null | tr -d '\r\n ')
        case "$_r13se" in Enforcing|Permissive|Disabled) ;; *) _r13se=unknown ;; esac
    fi
    if [ "$_r13se" = unknown ] && [ -r "$R13_SELINUX_ENFORCE" ]; then
        read -r _r13se < "$R13_SELINUX_ENFORCE" 2>/dev/null
        case "$_r13se" in 0) _r13se=Permissive ;; 1) _r13se=Enforcing ;; *) _r13se=unknown ;; esac
    fi
    _r13dis=0; _r13rem=0
    [ -e "$MODDIR/disable" ] && _r13dis=1
    [ -e "$MODDIR/remove" ] && _r13rem=1
    _r13install=ok
    if [ "$_r13ver" = unknown ] || [ "$_r13rem" = 1 ]; then _r13install=fail
    elif [ "$_r13helper" = 0 ] || [ "$_r13dis" = 1 ]; then _r13install=degraded; fi
    printf 'INSTALL=%s\nVERSION=%s\nVERSIONCODE=%s\nABI=%s\nHELPER=%s\nMANAGER=%s\nSELINUX=%s\nDISABLED=%s\nREMOVE=%s\n' \
        "$_r13install" "$_r13ver" "$_r13vc" "$_r13abi" "$_r13helper" "$_r13mgr" "$_r13se" "$_r13dis" "$_r13rem"
}

# preflight：安装体检 + 基础健康项，全部只读。
r13_preflight() {
    _r13ic=$(r13_install_check)
    printf '%s\n' "$_r13ic"
    _r13hr=""
    if command -v health_report >/dev/null 2>&1; then
        _r13hr=$(health_report 2>/dev/null)
        printf '%s\n' "$_r13hr" | grep -E '^(ROOT|CONFIG|APPLIST|WATCHER|WATCHER_NEEDED|USB_DETECT)='
    fi
    _r13pf=ok
    case "$_r13ic" in *"INSTALL=degraded"*) _r13pf=warn ;; *"INSTALL=fail"*) _r13pf=fail ;; esac
    case "$_r13hr" in *"ROOT=0"*) [ "$_r13pf" = ok ] && _r13pf=warn ;; esac
    if printf '%s\n' "$_r13hr" | grep -q 'WATCHER_NEEDED=1' &&
       printf '%s\n' "$_r13hr" | grep -q 'WATCHER=0'; then
        [ "$_r13pf" = fail ] || _r13pf=warn
    fi
    printf 'PREFLIGHT=%s\n' "$_r13pf"
}

# ---------- 一键修复（全部显式调用，默认不执行） ----------

r13_repair() {
    _r13what="${1:-}"
    case "$_r13what" in
        config|watcher|journal|perms|reader|compat) ;;
        *)
            echo "usage: runtime13 repair {config|watcher|journal|perms|reader|compat}" >&2
            return 2 ;;
    esac
    if command -v mode_passive >/dev/null 2>&1 && mode_passive; then
        printf 'REPAIR=%s RESULT=skipped\n' "$_r13what"
        return 3
    fi
    _r13rc=ok
    case "$_r13what" in
        config)
            if command -v repair_config >/dev/null 2>&1; then
                repair_config >/dev/null 2>&1 || _r13rc=failed
            else _r13rc=failed; fi ;;
        watcher)
            if command -v watcher_needed >/dev/null 2>&1 && watcher_needed; then
                stop_watcher
                cleanup_stray_watchers
                start_watcher || _r13rc=failed
            else _r13rc=skipped; fi ;;
        journal)
            r13_journal_clear >/dev/null || _r13rc=failed ;;
        perms)
            chmod 700 "$DATA_DIR" "$STATE_DIR" 2>/dev/null
            for _r13f in "$R13_JOURNAL" "$R13_JOURNAL.1" "$R13_JOURNAL.2" "$R13_JOURNAL.3" \
                         "$R13_COUNTERS" "$R13_FAULTS" "$R13_RESOURCES" "$R13_KEYS_BASE" \
                         "$WATCHER_PID_FILE" "$WATCHER_LOG" "$GLOBAL_LOG"; do
                [ -f "$_r13f" ] && chmod 600 "$_r13f" 2>/dev/null
            done
            [ -d "$R13_CURSOR_DIR" ] && chmod 700 "$R13_CURSOR_DIR" 2>/dev/null ;;
        reader)
            rm -f "$STATE_DIR/reader.v1" 2>/dev/null ;;
        compat)
            r13_compat_recheck >/dev/null || _r13rc=failed ;;
    esac
    printf 'REPAIR=%s RESULT=%s\n' "$_r13what" "$_r13rc"
    [ "$_r13rc" = failed ] && return 1
    return 0
}

# ---------- 汇总状态（只读） ----------

r13_status() {
    _r13em=$(_r13_event_mode)
    _r13wp=""
    if command -v watcher_pid >/dev/null 2>&1; then
        _r13wp=$(watcher_pid 2>/dev/null) || _r13wp=""
    fi
    case "$_r13wp" in ''|*[!0-9]*) _r13wp="" ;; esac
    _r13alive=0
    [ -n "$_r13wp" ] && _r13_watcher_live "$_r13wp" && _r13alive=1
    _r13lines=0
    for _r13p in "$R13_JOURNAL.3" "$R13_JOURNAL.2" "$R13_JOURNAL.1" "$R13_JOURNAL"; do
        [ -r "$_r13p" ] || continue
        _r13n=$(wc -l < "$_r13p" | tr -d ' ')
        case "$_r13n" in ''|*[!0-9]*) _r13n=0 ;; esac
        _r13lines=$((_r13lines + _r13n))
    done
    _r13cons=0
    if [ -d "$R13_CURSOR_DIR" ]; then
        for _r13f in "$R13_CURSOR_DIR"/cursor.*; do
            [ -f "$_r13f" ] && _r13cons=$((_r13cons + 1))
        done
    fi
    _r13cm=$(r13_compat_status | awk -F= '$1=="COMPAT_MODE"{print $2}')
    _r13hs=$(r13_health_score | awk -F= '$1=="HEALTH_SCORE"{print $2}')
    printf 'EVENT_MODE=%s\nWATCHER=%s\nWATCHER_PID=%s\nJOURNAL_LINES=%s\nCONSUMERS=%s\nCOMPAT_MODE=%s\nHEALTH_SCORE=%s\n' \
        "$_r13em" "$_r13alive" "$_r13wp" "$_r13lines" "$_r13cons" "$_r13cm" "$_r13hs"
}

# ---------- 监听进程钩子（usb_watch.sh 调用，内存累计，轻量） ----------

# 每轮唤醒计数；到点落盘（默认 30 秒一次）。参数：wake_reason now。
# r13_watch_wake：检查或管理监听状态。监听是接收变化提醒的过程，与是否允许调试是两回事。
r13_watch_wake() {
    r13_c_wakes=$(( ${r13_c_wakes:-0} + 1 ))
    case "$1" in
        USB|ADB|CONFIG|DEV|RADIO|CONTEXT|LIMITED|DECISION) r13_c_events=$(( ${r13_c_events:-0} + 1 )) ;;
        timeout|timer) r13_c_fallback=$(( ${r13_c_fallback:-0} + 1 )) ;;
    esac
    if [ "${2:-0}" -ge "${r13_flush_at:-0}" ] 2>/dev/null; then
        r13_counters_flush
        r13_flush_at=$(( ${2:-0} + 30 ))
    fi
}

# r13_watch_log：检查或管理监听状态。监听是接收变化提醒的过程，与是否允许调试是两回事。
r13_watch_log() {
    r13_c_log=$(( ${r13_c_log:-0} + 1 ))
}

# 决策落地钩子：故障入环 + 响应耗时 + 计数落盘。
# 参数：reason target verify attempts usb wake before after
# r13_watch_decision：检查或管理监听状态。监听是接收变化提醒的过程，与是否允许调试是两回事。
r13_watch_decision() {
    if [ "$3" != ok ] || [ "${4:-0}" -gt 0 ] 2>/dev/null; then
        r13_fault_add "$6" "$5" "$1" "$2" "$7" "$8" "$4" "$3" 2>/dev/null
    fi
    if [ "${r13_t_wake:-0}" -gt 0 ] 2>/dev/null; then
        _r13now=$(r13_ms)
        if [ "$_r13now" -ge "$r13_t_wake" ] 2>/dev/null; then
            r13_resp_last=$((_r13now - r13_t_wake))
        fi
        r13_t_wake=0
    fi
    r13_counters_flush
}

# 辅助事件源：logcat 用户切换/屏幕/网络线索（60 秒一次，一次性读取）。
# 有新线索返回 0（调用方把 wake_reason 设为 CONTEXT），否则返回 1。
# r13_watch_aux：检查或管理监听状态。监听是接收变化提醒的过程，与是否允许调试是两回事。
r13_watch_aux() {
    [ "${1:-0}" -ge "${r13_aux_at:-0}" ] 2>/dev/null || return 1
    # logcat 缺失：30 秒后再试，不频繁空转。
    if ! command -v logcat >/dev/null 2>&1; then
        r13_aux_at=$(( ${1:-0} + 30 ))
        return 1
    fi
    _r13ev=$(r13_logcat_events)
    # 读到空/不可用：5 秒后快速重试（避免启动瞬间空读把 aux 压死 60 秒）。
    case "$_r13ev" in
        ''|LOGCAT=unavailable)
            r13_aux_at=$(( ${1:-0} + 5 ))
            if command -v global_log >/dev/null 2>&1; then
                if [ "${R13_DEBUG:-0}" = 1 ]; then
                    _r13dbg=$(_r13_to 3 logcat -d -b events -t 300 2>/dev/null); _r13rc=$?
                    global_log WATCH "aux=retry ev=0 lc=$(command -v logcat 2>/dev/null) rc=$_r13rc rawlines=$(printf '%s' "$_r13dbg" | grep -c .)"
                else
                    global_log WATCH "aux=retry ev=0 lc=$(command -v logcat 2>/dev/null)"
                fi
            fi
            return 1 ;;
    esac
    r13_aux_at=$(( ${1:-0} + 60 ))
    [ -d "$STATE_DIR" ] || mkdir -p "$STATE_DIR" 2>/dev/null || return 1
    _r13found=1
    _r13tmp="$R13_AUX_STATE.$$"
    : > "$_r13tmp" 2>/dev/null || return 1
    # 用专用 fd 喂循环，避免循环体内的命令吞掉剩余输入；
    # here-doc 使循环在当前 shell 执行，可直接置位 _r13found，无需标志文件。
    while IFS='|' read -r _r13e _r13src _r13kind <&3; do
        case "$_r13kind" in user_switch|screen|lock|net) ;; *) continue ;; esac
        _r13prev=""
        if [ -r "$R13_AUX_STATE" ]; then
            _r13prev=$(awk -F'|' -v k="$_r13kind" '$1==k{print $2;exit}' "$R13_AUX_STATE" 2>/dev/null)
        fi
        if [ -n "$_r13prev" ] && [ "$_r13e" -le "$_r13prev" ] 2>/dev/null; then
            printf '%s|%s\n' "$_r13kind" "$_r13prev" >> "$_r13tmp"
            continue
        fi
        printf '%s|%s\n' "$_r13kind" "$_r13e" >> "$_r13tmp"
        case "$_r13kind" in
            user_switch) r13_journal_emit USER 0 keep ;;
            screen|lock) r13_journal_emit SCREEN 0 keep ;;
            net) r13_journal_emit NET 0 keep ;;
        esac
        _r13found=0
    done 3<<R13AUX
$_r13ev
R13AUX
    mv -f "$_r13tmp" "$R13_AUX_STATE" 2>/dev/null || rm -f "$_r13tmp" 2>/dev/null
    command -v global_log >/dev/null 2>&1 && global_log WATCH "aux=emit found=$_r13found ev=$(printf '%s\n' "$_r13ev" | wc -l | tr -d ' ')"
    return "$_r13found"
}

# 消费复查请求文件（compat-recheck 写入）。存在则返回 0。
# r13_watch_recheck：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_watch_recheck() {
    [ -e "$STATE_DIR/recheck13" ] || return 1
    rm -f "$STATE_DIR/recheck13" 2>/dev/null
    return 0
}

# ---------- 子命令分发 ----------

# _r13_write_allowed：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
_r13_write_allowed() {
    if command -v mode_passive >/dev/null 2>&1 && mode_passive; then
        echo '当前模式禁止控制与配置写入' >&2
        return 3
    fi
    return 0
}

# runtime13_cmd：处理时间。表示持续时长的数值与日历时间不能直接互相替代。
runtime13_cmd() {
    _r13sub="${1:-help}"
    [ "$#" -gt 0 ] && shift
    case "$_r13sub" in
        status) r13_status ;;
        journal-read) r13_journal_read "$@" ;;
        journal-stats) r13_journal_stats ;;
        journal-clear) _r13_write_allowed || return $?; r13_journal_clear ;;
        ack)
            if [ -n "${2:-}" ]; then _r13_write_allowed || return $?; fi
            r13_ack "$@" ;;
        cursor) r13_cursor "$@" ;;
        replay) r13_replay "$@" ;;
        consumers) r13_consumers ;;
        sources) r13_sources ;;
        logcat-events) r13_logcat_events ;;
        probes|probe) r13_probes "$@" ;;
        keys-baseline) _r13_write_allowed || return $?; r13_keys_baseline ;;
        keys-check) r13_keys_check ;;
        counters) r13_counters_report ;;
        counters-reset) _r13_write_allowed || return $?; r13_counters_reset ;;
        services) r13_services ;;
        resources) r13_resources "$@" ;;
        resource-sample) _r13_write_allowed || return $?; r13_resource_sample "$@" ;;
        resource-history) r13_resource_history ;;
        health-score|score) r13_health_score ;;
        preflight) r13_preflight ;;
        faults) r13_faults_list ;;
        fault-compare) r13_fault_compare "$@" ;;
        faults-export) _r13_write_allowed || return $?; r13_faults_export ;;
        faults-clear) _r13_write_allowed || return $?; r13_faults_clear ;;
        compat-status) r13_compat_status ;;
        compat-recheck) _r13_write_allowed || return $?; r13_compat_recheck ;;
        install-check) r13_install_check ;;
        repair) r13_repair "$@" ;;
        help|*)
            cat >&2 <<'R13USAGE'
usage: ctl.sh runtime13 <sub> [args]
  status | journal-read [KIND] [LIMIT] | journal-stats | journal-clear
  ack <consumer> [EVENT_ID] | cursor <consumer> | replay <consumer> [KIND] [LIMIT] | consumers
  sources | logcat-events | probes [pc|keys|tempauth|writer|transfer|window|media|cable|notify|users]
  keys-baseline | keys-check | counters | counters-reset
  services | resources [PID] | resource-sample | resource-history
  health-score | preflight | install-check
  faults | fault-compare <fA> <fB> | faults-export | faults-clear
  compat-status | compat-recheck | repair {config|watcher|journal|perms|reader|compat}
R13USAGE
            [ "$_r13sub" = help ] && return 0
            return 2 ;;
    esac
}
