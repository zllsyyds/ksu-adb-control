# SPDX-FileCopyrightText: 2026 zllsyyds
# 高级规则
# 把保存的规则拆成字段，核对格式、判断条件并按顺序执行动作。动作可以引用别的动作，深度限制用于防止循环调用。
# SPDX-License-Identifier: MIT
# automation backend: advanced chains, schedules, scene
# center, rule management, share codes, sandbox and migration.
# Data only. No arbitrary shell is ever evaluated from stored rules.
# Sourced from bin/common.sh via modes.sh; ctl.sh dispatches `rules13`.

R13_SCHED="$DATA_DIR/sched13.v1"
R13_PRESETS="$DATA_DIR/presets13.v1"
R13_CAL="$DATA_DIR/calendar13.v1"
R13_SCENE="$DATA_DIR/scene13.v1"

# ---------- small helpers ----------
r13_uint(){ case "$1" in ''|*[!0-9]*)return 1;;esac; [ "${#1}" -le 12 ]; }
r13_id(){ case "$1" in ''|*[!a-z0-9]*)return 1;;esac; [ "${#1}" -le 24 ]; }
r13_hm(){ case "$1" in [01][0-9]:[0-5][0-9]|2[0-3]:[0-5][0-9])return 0;;esac; return 1; }
r13_hm_end(){ [ "$1" = 24:00 ] && return 0; r13_hm "$1"; }
r13_hm2m(){ r13_hh=${1%:*}; r13_mm=${1#*:}; r13_hh=${r13_hh#0}; [ -n "$r13_hh" ] || r13_hh=0; r13_mm=${r13_mm#0}; [ -n "$r13_mm" ] || r13_mm=0; printf '%s' $((r13_hh*60+r13_mm)); }
# r13_date_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_date_valid(){ case "$1" in 20[0-9][0-9][01][0-9][0-3][0-9]) ;; *) return 1;; esac; ( day13 "$1" 0 >/dev/null 2>&1 ); }
r13_date_add(){ day13 "$1" "$2" >/dev/null 2>&1 || return 1; printf '%s' "$date13"; }
# 32-bit safe datetime comparison: 8-digit date and minute are compared
# separately; no packed date/min integer key is used anywhere.
r13_dt_ge(){ # 0 when (date1,min1) >= (date2,min2)
    if [ "$1" -gt "$3" ];then return 0;fi
    if [ "$1" -lt "$3" ];then return 1;fi
    [ "$2" -ge "$4" ]
}
r13_dt_gt(){ # 0 when (date1,min1) > (date2,min2)
    if [ "$1" -gt "$3" ];then return 0;fi
    if [ "$1" -lt "$3" ];then return 1;fi
    [ "$2" -gt "$4" ]
}
# r13_dt_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_dt_valid(){ case "$1" in 20[0-9][0-9][01][0-9][0-3][0-9]-[0-2][0-9]:[0-5][0-9]) ;; *) return 1;; esac; r13_dt_d=${1%-*}; r13_dt_h=${1#*-}; r13_hm "$r13_dt_h" || return 1; r13_date_valid "$r13_dt_d"; }
# r13_days_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_days_valid(){ case "$1" in ''|*[!1-7WR]*)return 1;;esac; [ "${#1}" -le 14 ]; }
r13_enc(){ if [ -z "$1" ];then printf '%s' '-';else printf '%s' "$1" | tr '\r\n' '  ' | base64 2>/dev/null | tr -d '\r\n';fi; }
# r13_dec：把存储或传输用的文本还原成程序可以处理的值。遇到错误格式需要保留失败结果。
r13_dec(){ case "$1" in -|'')return 0;;esac; printf '%s' "$1" | base64 -d 2>/dev/null || printf '%s' "$1" | base64 --decode 2>/dev/null; }
# r13_order_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_order_valid(){ r13_uint "$1" && [ "$1" -ge 1 ] && [ "$1" -le 999 ]; }
# r13_save_hist：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
r13_save_hist(){ command -v sha256sum >/dev/null 2>&1 || return 0; save9 undo "$1" || global_log HISTORY skipped; }
r13_newid(){
    r13_p=$1 r13_t=$(date +%s 2>/dev/null); r13_t=${r13_t:-0}; r13_t=${r13_t#1}; r13_i=0
    while [ "$r13_i" -lt 40 ];do
        r13_c="$r13_p${r13_t}${r13_i}"
        r13_i=$((r13_i+1))
        if command -v grep >/dev/null 2>&1;then
            case "$r13_p" in
                s) r13_f="$DATA_DIR/sched13.v1";;
                p) r13_f="$DATA_DIR/presets13.v1";;
                *) r13_f="$DATA_DIR/chains.v1";;
            esac
            if [ -f "$r13_f" ] && grep -q "^$r13_c " "$r13_f" 2>/dev/null;then continue;fi
        fi
        printf '%s' "$r13_c"; return 0
    done
    printf '%s' "$r13_c"
}

# ---------- condition expressions (comma separated postfix tokens) ----------
# r13_cond_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_cond_valid(){
    [ "$1" = - ] && return 0
    case "$1" in ''|*[!a-z0-9_@,:]*)return 1;;esac
    r13_cv_sp=$(printf '%s' "$1" | tr ',' ' ')
    ( set -f; validating10=1; gp=${gp:--}; gt=${gt:--}; gs=${gs:--}; gv=${gv:--} link=${link:-unknown} now=${now:-0}; nested_eval $r13_cv_sp >/dev/null 2>&1 )
}
# r13_cond_ok：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_cond_ok(){
    ( set -f
      r13_co="$1"
      [ "$r13_co" = - ] && exit 0
      case "$r13_co" in *p[0-9]*|*t[0-9]*|*charging*|*wireless*) [ -n "${gp:-}" ] || group_sensors;; esac
      expr12= delays12= validating10=0
      r13_co_sp=$(printf '%s' "$r13_co" | tr ',' ' ')
      nested_eval $r13_co_sp >/dev/null 2>&1 || exit 1
      [ "$nested_hit" = 1 ]
    )
}

# ---------- advanced action chains ----------
# r13_gap_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_gap_valid(){ case "$1" in 0|10|30|60|300|900|1800|3600)return 0;;esac; return 1; }
# r13_trig_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_trig_valid(){
    case "$1" in plug|unplug|blocked|corrected|failed|expired|developer|radio|timer|interval|schedule|manual)return 0;;esac
    case "$1" in scene*) r13_t=${1#scene}; case "$r13_t" in ''|*[!a-f0-9]*)return 1;;esac; [ "${#r13_t}" -le 144 ];; *)return 1;;esac
}
# r13_chain_plain_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_chain_plain_valid(){ case "$1" in log|alert|snapshot|stop|wifi|lock)return 0;; chain:*) r13_id "${1#chain:}";; *)return 1;;esac; }
# r13_chain_seq_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_chain_seq_valid(){
    r13_seq=$1
    while [ -n "$r13_seq" ];do
        r13_it=${r13_seq%%+*}
        r13_chain_plain_valid "$r13_it" || return 1
        [ "$r13_seq" = "$r13_it" ] && break
        r13_seq=${r13_seq#*+}
    done; return 0
}
# r13_actions_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_actions_valid(){
    [ "$1" = - ] && return 0
    case "$1" in ''|*[!a-z0-9_+.,:@-]*)return 1;;esac
    r13_cand=$1 r13_cnt=0
    while [ -n "$r13_cand" ];do
        r13_item=${r13_cand%%_*}
        r13_cnt=$((r13_cnt+1)); [ "$r13_cnt" -le 32 ] || return 1
        case "$r13_item" in
            if*.*.*)
                r13_rest=${r13_item#if}; r13_bb=${r13_rest#*.}
                case "$r13_bb" in *.*) ;; *) return 1;; esac
                r13_cc=${r13_rest%%.*}; r13_then=${r13_bb%%.*}; r13_else=${r13_bb#*.}
                case "$r13_cc" in ''|*[!a-z0-9_@,:]*)return 1;;esac
                r13_chain_seq_valid "$r13_then" || return 1
                r13_chain_seq_valid "$r13_else" || return 1;;
            *) r13_chain_plain_valid "$r13_item" || return 1;;
        esac
        [ "$r13_cand" = "$r13_item" ] && break
        r13_cand=${r13_cand#*_}
    done; return 0
}
# r13_opts_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_opts_valid(){
    [ "$1" = - ] && return 0
    case "$1" in ''|*[!a-z0-9:,]*)return 1;;esac
    r13_o=$1
    while [ -n "$r13_o" ];do
        r13_it=${r13_o%%,*}
        case "$r13_it" in
            retry:*) r13_v=${r13_it#*:}; r13_uint "$r13_v" && [ "$r13_v" -le 5 ] || return 1;;
            backoff:*) r13_v=${r13_it#*:}; r13_uint "$r13_v" && [ "$r13_v" -ge 1 ] && [ "$r13_v" -le 3600 ] || return 1;;
            maxdelay:*) r13_v=${r13_it#*:}; r13_uint "$r13_v" && [ "$r13_v" -ge 1 ] && [ "$r13_v" -le 3600 ] || return 1;;
            stopok:*) case "${r13_it#*:}" in 0|1);;*)return 1;;esac;;
            interval:*) r13_v=${r13_it#*:}; r13_uint "$r13_v" && [ "$r13_v" -le 86400 ] || return 1;;
            loopcheck:*) case "${r13_it#*:}" in 0|1);;*)return 1;;esac;;
            *) return 1;;
        esac
        [ "$r13_o" = "$r13_it" ] && break
        r13_o=${r13_o#*,}
    done; return 0
}
r13_opt(){ r13_oo=$1 r13_ok=$2 r13_od=${3:-}; [ "$r13_oo" = - ] && { printf '%s' "$r13_od"; return 0; }
    while [ -n "$r13_oo" ];do r13_oi=${r13_oo%%,*}; case "$r13_oi" in "$r13_ok":*) printf '%s' "${r13_oi#*:}"; return 0;; esac; [ "$r13_oo" = "$r13_oi" ] && break; r13_oo=${r13_oo#*,}; done
    printf '%s' "$r13_od"; }
r13_encfield(){ case "$1" in ''|-) printf '%s' '-';return 0;;esac; r13_ef=$(printf '%s' "$1" | tr '\r\n' '  ' | base64 2>/dev/null | tr -d '\r\n'); r13_uint_len=${#r13_ef}; if [ -z "$r13_ef" ] || [ "$r13_uint_len" -gt 800 ];then printf '%s' '-';else printf '%s' "$r13_ef";fi; }
# r13_field_ok：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_field_ok(){ case "$1" in -|'')return 0;;esac; case "$1" in *[!A-Za-z0-9+/=]*)return 1;;esac; [ "${#1}" -le 800 ]; }
# Advanced row: id trig en gap once cond actions opts name note order hits from until
# r13_chain_row_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_chain_row_valid(){
    [ "$#" = 14 ] || return 1
    r13_id "$1" || return 1
    r13_trig_valid "$2" || return 1
    case "$3" in 0|1);;*)return 1;;esac
    r13_gap_valid "$4" || return 1
    case "$5" in always|plug|boot|day);;*)return 1;;esac
    r13_cond_valid "$6" || return 1
    r13_actions_valid "$7" || return 1
    r13_opts_valid "$8" || return 1
    r13_field_ok "$9" || return 1
    r13_field_ok "${10}" || return 1
    r13_order_valid "${11}" || return 1
    r13_uint "${12}" && [ "${12}" -le 10000 ] || return 1
    for r13_dt in "${13}" "${14}";do [ "$r13_dt" = - ] || r13_dt_valid "$r13_dt" || return 1;done
    return 0
}

# Execute one fixed action. Sets r13_prog_skip=1 when the cable changed.
# Returns 0 success, 1 failure (retryable), 3 stop request.
# r13_chain_action：动作链按规则顺序处理。先看触发事件，再看启用条件和是否需要停止后续动作。
r13_chain_action(){
    r13_aa=$1 r13_ae=$2 r13_acid=$3 r13_atest=$4
    case "$r13_aa" in
        chain:*)
            r13_chain_one "${r13_aa#chain:}" "$r13_ae" "${r13_cur_vis:-}" "${r13_cur_dep:-1}" "$r13_atest"
            return $?;;
    esac
    if [ "$r13_atest" = 1 ];then
        r13_prog_out="${r13_prog_out}${r13_prog_out:+,}$r13_aa"
        if [ "$r13_aa" = wifi ] || [ "$r13_aa" = lock ];then
            [ "${sim_writefail:-0}" = 1 ] && return 1
        fi
        [ "$r13_aa" = stop ] && return 3
        return 0
    fi
    case "$r13_aa" in
        log) global_log CHAIN13 "chain=$r13_acid event=$r13_ae"; return 0;;
        alert) alert_send usb "动作链 $r13_acid · $r13_ae"; return 0;;
        snapshot)
            (printf 'EVENT=%s\n' "$r13_ae";cat "$STATE_DIR/trace" 2>/dev/null) > "$STATE_DIR/action.tmp.$$" && mv -f "$STATE_DIR/action.tmp.$$" "$STATE_DIR/action.snapshot" || return 1
            return 0;;
        stop) global_log CHAIN13 "stop=$r13_acid"; return 3;;
        wifi)
            [ "$(usb_state)" = "${usb:-0}" ] || { r13_prog_skip=1; return 0; }
            if [ "$(settings_cmd get global adb_wifi_enabled)" = 1 ];then
                settings_cmd put global adb_wifi_enabled 0 >/dev/null 2>&1
                if [ "$(settings_cmd get global adb_wifi_enabled)" = 0 ];then rm -f "$STATE_DIR/wifi.until";else global_log CHAIN13 "chain=$r13_acid action=wifi result=failed";return 1;fi
            fi
            global_log CHAIN13 "chain=$r13_acid action=wifi"; return 0;;
        lock)
            [ "$(usb_state)" = "${usb:-0}" ] || { r13_prog_skip=1; return 0; }
            if [ ! -e "$DATA_DIR/usb.lock" ];then
                suite_write "$DATA_DIR/usb.lock" 1 || return 1
                rm -f "$STATE_DIR/manual.v1" "$STATE_DIR/connection.v1"
                set_adb 0
                [ "$(adb_get)" = 0 ] || { global_log CHAIN13 "chain=$r13_acid action=lock result=failed";return 1; }
            fi
            global_log CHAIN13 "chain=$r13_acid action=lock"; return 0;;
        *) return 1;;
    esac
}

# Run an action program. Sequence separator `_`; conditional token
# if<cond>.<then+else>.  Empty sequence is allowed. No shell evaluation.
# r13_chain_prog：动作链按规则顺序处理。先看触发事件，再看启用条件和是否需要停止后续动作。
r13_chain_prog(){
    r13_pp=$1 r13_pe=$2 r13_pid=$3 r13_pvis=$4 r13_pdep=$5 r13_ptest=$6
    r13_cur_vis=$r13_pvis r13_cur_dep=$r13_pdep
    [ "$r13_pp" = - ] && { r13_prog_out="${r13_prog_out}${r13_prog_out:+,}-"; return 0; }
    case "$r13_pdep" in ''|*[!0-9]*) return 1;; esac
    [ "$r13_pdep" -le 4 ] || return 1
    r13_pcand=$r13_pp
    while [ -n "$r13_pcand" ];do
        r13_pitem=${r13_pcand%%_*}
        case "$r13_pitem" in
            if*.*.*)
                r13_prest=${r13_pitem#if}; r13_pbb=${r13_prest#*.}
                r13_pcond=${r13_prest%%.*}; r13_pthen=${r13_pbb%%.*}; r13_pelse=${r13_pbb#*.}
                if r13_cond_ok "$r13_pcond";then r13_pseq=$r13_pthen;else r13_pseq=$r13_pelse;fi
                r13_poldifs=${IFS-}; IFS=+
                for r13_psub in $r13_pseq;do
                    IFS=$r13_poldifs
                    r13_cur_vis=$r13_pvis r13_cur_dep=$r13_pdep
                    r13_chain_action "$r13_psub" "$r13_pe" "$r13_pid" "$r13_ptest"; r13_prc=$?
                    if [ "$r13_prc" = 3 ];then IFS=$r13_poldifs; return 3;fi
                    if [ "$r13_prc" != 0 ];then IFS=$r13_poldifs; return "$r13_prc";fi
                    [ "${r13_prog_skip:-0}" = 1 ] && { IFS=$r13_poldifs; return 0; }
                    IFS=+
                done
                IFS=$r13_poldifs;;
            *)
                r13_cur_vis=$r13_pvis r13_cur_dep=$r13_pdep
                r13_chain_action "$r13_pitem" "$r13_pe" "$r13_pid" "$r13_ptest"; r13_prc=$?
                if [ "$r13_prc" = 3 ];then return 3;fi
                [ "$r13_prc" = 0 ] || return "$r13_prc"
                [ "${r13_prog_skip:-0}" = 1 ] && return 0;;
        esac
        [ "$r13_pcand" = "$r13_pitem" ] && break
        r13_pcand=${r13_pcand#*_}
    done
    return 0
}

# Execute another chain referenced by chain:<id> (cycle protected).
# r13_chain_one：动作链按规则顺序处理。先看触发事件，再看启用条件和是否需要停止后续动作。
r13_chain_one(){ (
    set -f
    r13_oi_id=$1 r13_oi_ev=$2 r13_oi_vis=$3 r13_oi_dep=$4 r13_oi_test=$5
    r13_id "$r13_oi_id" || exit 2
    [ "$r13_oi_dep" -le 3 ] || exit 2
    case "$r13_oi_vis" in *":$r13_oi_id:"*) global_log CHAIN13 "loop=$r13_oi_id"; exit 2;; esac
    [ -s "$DATA_DIR/chains.v1" ] || exit 2
    r13_found=0
    while IFS= read -r r13_oi_line || [ -n "$r13_oi_line" ];do
        set -- $r13_oi_line
        [ "$#" = 14 ] || continue
        [ "$1" = "$r13_oi_id" ] || continue
        r13_found=1
        r13_chain_row_valid "$@" || exit 1
        [ "$3" = 1 ] || exit 2
        r13_chain_prog "$7" "$r13_oi_ev" "$1" "$r13_oi_vis$1:" $((r13_oi_dep+1)) "$r13_oi_test"
        exit $?
    done < "$DATA_DIR/chains.v1"
    [ "$r13_found" = 0 ] && exit 2
    exit 0
); }

# r13_chain_state_read：动作链按规则顺序处理。先看触发事件，再看启用条件和是否需要停止后续动作。
r13_chain_state_read(){
    r13_sr_key= r13_sr_stamp=0 r13_sr_cycle= r13_sr_boot= r13_sr_hits=0 r13_sr_retry=0 r13_sr_attempt=0
    [ -s "$STATE_DIR/chain13.$1" ] || return 0
    read -r r13_sr_key r13_sr_stamp r13_sr_cycle r13_sr_boot r13_sr_hits r13_sr_retry r13_sr_attempt < "$STATE_DIR/chain13.$1" 2>/dev/null || :
    for r13_sv in "$r13_sr_stamp" "$r13_sr_hits" "$r13_sr_retry" "$r13_sr_attempt";do r13_uint "$r13_sv" || { r13_sr_stamp=0; r13_sr_hits=0; r13_sr_retry=0; r13_sr_attempt=0; break; };done
}
# r13_chain_state_write：动作链按规则顺序处理。先看触发事件，再看启用条件和是否需要停止后续动作。
r13_chain_state_write(){
    (umask 077; printf '%s %s %s %s %s %s %s\n' "$2" "$3" "$4" "$5" "$6" "$7" "$8" > "$STATE_DIR/chain13.$1.$$" && mv -f "$STATE_DIR/chain13.$1.$$" "$STATE_DIR/chain13.$1") || return 1
    : > "$STATE_DIR/chain13.any" 2>/dev/null || :
}

# Trigger a specific advanced chain by id (used by schedule action chain:<id>).
# chain13_fire_id：动作链按规则顺序处理。先看触发事件，再看启用条件和是否需要停止后续动作。
chain13_fire_id(){ (
    set -f
    r13_fid=$1 r13_fev=${2:-schedule} r13_ftest=${3:-0}
    r13_id "$r13_fid" || exit 2
    [ "$r13_ftest" = 0 ] && { mode_read; case "$run_mode" in observe|readonly|manual|maintenance|demo|safe) exit 0;; esac; }
    [ -s "$DATA_DIR/chains.v1" ] || exit 0
    mode_read 2>/dev/null
    r13_fnow=${now:-$(date +%s)}
    while IFS= read -r r13_fline || [ -n "$r13_fline" ];do
        set -- $r13_fline
        [ "$#" = 14 ] || continue
        [ "$1" = "$r13_fid" ] || continue
        r13_chain_row_valid "$@" || exit 1
        [ "$3" = 1 ] || exit 0
        r13_fcond=$6; r13_fcond=${r13_fcond:-}
        if ! r13_cond_ok "$r13_fcond" && [ "$r13_fcond" != - ];then exit 0;fi
        if [ "$r13_ftest" = 1 ];then printf '%s\n' "$1";exit 0;fi
        r13_prog_out= r13_prog_skip=0
        r13_chain_prog "$7" "$r13_fev" "$1" ":$1:" 1 0
        r13_frc=$?
        if [ "$r13_frc" = 0 ];then
            r13_chain_state_read "$1"
            r13_chain_state_write "$1" "fire.$r13_fev" "$r13_fnow" "$(date +%Y%m%d)" "${daemon_boot:-0}" $((r13_sr_hits+1)) 0 0
        fi
        exit 0
    done < "$DATA_DIR/chains.v1"
    exit 0
); }

# Evaluate advanced chains for an event. `test` never writes or executes.
# chain13_trigger：动作链按规则顺序处理。先看触发事件，再看启用条件和是否需要停止后续动作。
chain13_trigger(){ (
    set -f
    r13_ev=$1 r13_mode=${2:-live}
    [ "$r13_mode" = test ] || r13_mode=live
    if [ "$r13_mode" = live ];then
        mode_read
        case "$run_mode" in observe|readonly|manual|maintenance|demo|safe) exit 0;; esac
    fi
    [ -s "$DATA_DIR/chains.v1" ] || exit 0
    [ "$r13_mode" = live ] && { : > "$STATE_DIR/chain13.any" 2>/dev/null || :; }
    r13_stop=0 r13_found=0
    r13_tnow=${now:-$(date +%s)}
    r13_dnow=$(date '+%Y%m%d-%H:%M')
    r13_daynow=$(date +%Y%m%d)
    while IFS= read -r r13_tline || [ -n "$r13_tline" ];do
        case "$r13_tline" in ''|\#*)continue;;esac
        set -- $r13_tline
        [ "$#" = 14 ] || continue
        r13_found=1
        r13_tid=$1; r13_ttrig=$2; r13_ten=$3; r13_tgap=$4; r13_tonce=$5; r13_tcond=$6; r13_tact=$7; r13_topt=$8
        r13_tname=$9; r13_tnote=${10}; r13_torder=${11}; r13_thits=${12}; r13_tfrom=${13}; r13_tuntil=${14}
        r13_chain_row_valid "$@" || continue
        [ "$r13_ttrig" = "$r13_ev" ] || continue
        [ "$r13_ten" = 1 ] || continue
        [ "$r13_stop" = 0 ] || continue
        if [ "$r13_tfrom" != - ] && [ "$(printf '%s' "$r13_dnow" | tr -d '-:')" -lt "$(printf '%s' "$r13_tfrom" | tr -d '-:')" ];then continue;fi
        if [ "$r13_tuntil" != - ] && [ "$(printf '%s' "$r13_dnow" | tr -d '-:')" -gt "$(printf '%s' "$r13_tuntil" | tr -d '-:')" ];then continue;fi
        r13_chain_state_read "$r13_tid"
        r13_key="$r13_ttrig.$r13_tgap.$r13_tonce.$r13_tcond.$r13_tact.$r13_topt"
        case "$r13_tonce" in plug) r13_cid="$$.${serial9:-0}";; boot) r13_cid="${daemon_boot:-0}";; day) r13_cid=$r13_daynow;; *) r13_cid=all;; esac
        if [ "$r13_mode" = live ];then
            if [ "$r13_sr_key" != "$r13_key" ];then r13_sr_stamp=0;r13_sr_cycle=;r13_sr_hits=0;r13_sr_retry=0;r13_sr_attempt=0;fi
            [ "$r13_tonce" != always ] && [ "$r13_sr_cycle" = "$r13_cid" ] && continue
            if [ "$r13_sr_stamp" -gt 0 ] && [ "$r13_sr_boot" = "${daemon_boot:-0}" ] && [ $((r13_tnow-r13_sr_stamp)) -lt "$r13_tgap" ];then continue;fi
            [ "$r13_thits" -gt 0 ] && [ "$r13_sr_hits" -ge "$r13_thits" ] && continue
            r13_tint=$(r13_opt "$r13_topt" interval 0)
            [ "$r13_tint" -gt 0 ] && [ "$r13_sr_stamp" -gt 0 ] && [ $((r13_tnow-r13_sr_stamp)) -lt "$r13_tint" ] && continue
            [ "$r13_sr_retry" -gt 0 ] && [ "$r13_tnow" -lt "$r13_sr_retry" ] && continue
        fi
        if [ "$r13_tcond" != - ] && ! r13_cond_ok "$r13_tcond";then continue;fi
        if [ "$r13_mode" = test ];then
            printf 'MATCH13=%s\nACTIONS13=%s:%s\n' "$r13_tid" "$r13_tid" "$r13_tact"
            continue
        fi
        r13_prog_out= r13_prog_skip=0
        r13_chain_prog "$r13_tact" "$r13_ev" "$r13_tid" ":$r13_tid:" 1 0
        r13_trc=$?
        # A conditional `stop` or stop-after-success request is rc 3.
        if [ "${r13_prog_skip:-0}" = 1 ];then global_log CHAIN13 "chain=$r13_tid skipped=cable_changed";continue;fi
        r13_stopok=$(r13_opt "$r13_topt" stopok 0)
        if [ "$r13_trc" = 0 ] || [ "$r13_trc" = 3 ];then
            r13_chain_state_write "$r13_tid" "$r13_key" "$r13_tnow" "$r13_cid" "${daemon_boot:-0}" $((r13_sr_hits+1)) 0 0
            [ "$r13_trc" = 3 ] && r13_stop=1
            [ "$r13_stopok" = 1 ] && r13_stop=1
            global_log CHAIN13 "chain=$r13_tid event=$r13_ev result=ok"
        else
            r13_tretry=$(r13_opt "$r13_topt" retry 0)
            r13_tback=$(r13_opt "$r13_topt" backoff 10)
            r13_tcap=$(r13_opt "$r13_topt" maxdelay 300)
            if [ "$r13_sr_attempt" -lt "$r13_tretry" ];then
                r13_tatt=$((r13_sr_attempt+1))
                r13_twait=$r13_tback; r13_ti=1
                while [ "$r13_ti" -lt "$r13_tatt" ];do r13_twait=$((r13_twait*2)); r13_ti=$((r13_ti+1)); done
                [ "$r13_twait" -gt "$r13_tcap" ] && r13_twait=$r13_tcap
                r13_chain_state_write "$r13_tid" "$r13_key" "$r13_tnow" "$r13_cid" "${daemon_boot:-0}" "$r13_sr_hits" $((r13_tnow+r13_twait)) "$r13_tatt"
                global_log CHAIN13 "chain=$r13_tid retry=$r13_tatt wait=$r13_twait"
            else
                r13_chain_state_write "$r13_tid" "$r13_key" "$r13_tnow" "$r13_cid" "${daemon_boot:-0}" "$r13_sr_hits" 0 0
                global_log CHAIN13 "chain=$r13_tid event=$r13_ev result=failed"
            fi
        fi
    done < "$DATA_DIR/chains.v1"
    [ "$r13_found" = 1 ] || rm -f "$STATE_DIR/chain13.any" 2>/dev/null || :
); }

# Pending retries and interval-triggered chains. Called from rules13_tick.
# chain13_tick：动作链按规则顺序处理。先看触发事件，再看启用条件和是否需要停止后续动作。
chain13_tick(){ (
    set -f
    [ -s "$DATA_DIR/chains.v1" ] || exit 0
    r13_tnow=${now:-0}
    r13_tdate=$(date '+%Y%m%d-%H:%M')
    r13_daynow=$(date +%Y%m%d)
    r13_any=0
    while IFS= read -r r13_tline || [ -n "$r13_tline" ];do
        case "$r13_tline" in ''|\#*)continue;;esac
        set -- $r13_tline
        [ "$#" = 14 ] || continue
        r13_any=1
        r13_tid=$1; r13_ttrig=$2; r13_ten=$3; r13_tgap=$4; r13_tonce=$5; r13_tcond=$6; r13_tact=$7; r13_topt=$8
        r13_thits=${12}; r13_tfrom=${13}; r13_tuntil=${14}
        r13_chain_row_valid "$@" || continue
        [ "$r13_ten" = 1 ] || continue
        [ "$r13_ttrig" != interval ] || continue
        r13_chain_state_read "$r13_tid"
        r13_key="$r13_ttrig.$r13_tgap.$r13_tonce.$r13_tcond.$r13_tact.$r13_topt"
        [ "$r13_sr_key" = "$r13_key" ] || { r13_sr_retry=0;r13_sr_attempt=0; }
        if [ "$r13_sr_retry" -gt 0 ] && [ "$r13_tnow" -ge "$r13_sr_retry" ];then
            [ "$r13_tfrom" = - ] || [ "$(printf '%s' "$r13_tdate" | tr -d '-:')" -ge "$(printf '%s' "$r13_tfrom" | tr -d '-:')" ] || continue
            [ "$r13_tuntil" = - ] || [ "$(printf '%s' "$r13_tdate" | tr -d '-:')" -le "$(printf '%s' "$r13_tuntil" | tr -d '-:')" ] || continue
            r13_tcond=$6
            if [ "$r13_tcond" != - ] && ! r13_cond_ok "$r13_tcond";then continue;fi
            r13_prog_out= r13_prog_skip=0
            r13_chain_prog "$r13_tact" retry "$r13_tid" ":$r13_tid:" 1 0; r13_trc=$?
            r13_stopok=$(r13_opt "$r13_topt" stopok 0)
            if [ "$r13_trc" = 0 ] || [ "$r13_trc" = 3 ];then
                r13_chain_state_write "$r13_tid" "$r13_key" "$r13_tnow" "$r13_sr_cycle" "${daemon_boot:-0}" $((r13_sr_hits+1)) 0 0
                global_log CHAIN13 "chain=$r13_tid event=retry result=ok"
            else
                r13_tretry=$(r13_opt "$r13_topt" retry 0); r13_tback=$(r13_opt "$r13_topt" backoff 10); r13_tcap=$(r13_opt "$r13_topt" maxdelay 300)
                if [ "$r13_sr_attempt" -lt "$r13_tretry" ];then
                    r13_tatt=$((r13_sr_attempt+1)); r13_twait=$r13_tback; r13_ti=1
                    while [ "$r13_ti" -lt "$r13_tatt" ];do r13_twait=$((r13_twait*2)); r13_ti=$((r13_ti+1)); done
                    [ "$r13_twait" -gt "$r13_tcap" ] && r13_twait=$r13_tcap
                    r13_chain_state_write "$r13_tid" "$r13_key" "$r13_tnow" "$r13_sr_cycle" "${daemon_boot:-0}" "$r13_sr_hits" $((r13_tnow+r13_twait)) "$r13_tatt"
                else
                    r13_chain_state_write "$r13_tid" "$r13_key" "$r13_tnow" "$r13_sr_cycle" "${daemon_boot:-0}" "$r13_sr_hits" 0 0
                    global_log CHAIN13 "chain=$r13_tid event=retry result=failed"
                fi
            fi
            continue
        fi
    r13_tint=$(r13_opt "$r13_topt" interval 0)
        [ "$r13_tint" -gt 0 ] || r13_tint=$r13_tgap
        [ "$r13_tint" -gt 0 ] || continue
        [ "$r13_sr_stamp" -gt 0 ] && [ $((r13_tnow-r13_sr_stamp)) -lt "$r13_tint" ] && continue
        [ "$r13_thits" -gt 0 ] && [ "$r13_sr_hits" -ge "$r13_thits" ] && continue
        r13_tcond=$6
        [ "$r13_tcond" = - ] || r13_cond_ok "$r13_tcond" || continue
        r13_prog_out= r13_prog_skip=0
        r13_chain_prog "$r13_tact" interval "$r13_tid" ":$r13_tid:" 1 0; r13_trc=$?
        if [ "$r13_trc" = 0 ] || [ "$r13_trc" = 3 ];then
            r13_chain_state_write "$r13_tid" "$r13_key" "$r13_tnow" all "${daemon_boot:-0}" $((r13_sr_hits+1)) 0 0
            global_log CHAIN13 "chain=$r13_tid event=interval result=ok"
        fi
    done < "$DATA_DIR/chains.v1"
    [ "$r13_any" = 1 ] || rm -f "$STATE_DIR/chain13.any" 2>/dev/null || :
); }

# ---------- schedules, calendars, bounded catch-up ----------
R13_CATCHUP_DEFAULT='1 120'
# r13_windows_weekly_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_windows_weekly_valid(){
    r13_ww=$1; r13_wn=0; [ -n "$r13_ww" ] || return 1
    while [ -n "$r13_ww" ];do
        r13_wi=${r13_ww%%,*}
        case "$r13_wi" in
            *:*-*) ;;
            *) return 1;;
        esac
        case "$r13_wi" in *-*-*) return 1;; esac
        r13_wdys=${r13_wi%%:*}; r13_wrng=${r13_wi#*:}
        r13_ws=${r13_wrng%%-*}; r13_we=${r13_wrng#*-}
        r13_days_valid "$r13_wdys" || return 1
        r13_hm "$r13_ws" || return 1
        r13_hm_end "$r13_we" || return 1
        r13_ws=$(r13_hm2m "$r13_ws"); r13_we=$(r13_hm2m "$r13_we")
        [ "$r13_ws" != "$r13_we" ] || { [ "$r13_ws" = 0 ] || return 1; }
        r13_wn=$((r13_wn+1)); [ "$r13_wn" -le 8 ] || return 1
        [ "$r13_ww" = "$r13_wi" ] && break
        r13_ww=${r13_ww#*,}
    done; return 0
}
# r13_windows_once_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_windows_once_valid(){
    r13_ow=$1; r13_on=0; [ -n "$r13_ow" ] || return 1
    while [ -n "$r13_ow" ];do
        r13_oi=${r13_ow%%,*}
        r13_od=${r13_oi%%:*}
        [ "$r13_od" != "$r13_oi" ] || return 1
        r13_orng=${r13_oi#*:}
        r13_date_valid "$r13_od" || return 1
        case "$r13_orng" in
            *-*-*) return 1;;
            *-*) r13_os=${r13_orng%%-*}; r13_oe=${r13_orng#*-}
                r13_hm "$r13_os" && r13_hm "$r13_oe" || return 1
                [ "$(r13_hm2m "$r13_os")" -lt "$(r13_hm2m "$r13_oe")" ] || return 1;;
            *) r13_hm "$r13_orng" || return 1;;
        esac
        r13_on=$((r13_on+1)); [ "$r13_on" -le 16 ] || return 1
        [ "$r13_ow" = "$r13_oi" ] && break
        r13_ow=${r13_ow#*,}
    done; return 0
}
# r13_except_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_except_valid(){
    [ "$1" = - ] && return 0
    r13_ex=$1; r13_en=0
    while [ -n "$r13_ex" ];do
        r13_ei=${r13_ex%%,*}
        r13_date_valid "$r13_ei" || return 1
        r13_en=$((r13_en+1)); [ "$r13_en" -le 32 ] || return 1
        [ "$r13_ex" = "$r13_ei" ] && break
        r13_ex=${r13_ex#*,}
    done; return 0
}
# r13_sact_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_sact_valid(){
    case "$1" in usb|wifi|both|lock|log)return 0;; chain:*) r13_id "${1#chain:}";; *)return 1;;esac
}
# Scheduled row (10): id enabled kind windows except action safe name note order
# r13_sched_row_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_sched_row_valid(){
    [ "$#" = 10 ] || return 1
    r13_id "$1" || return 1
    case "$2" in 0|1);;*)return 1;;esac
    r13_sk=$3 r13_swin=$4
    case "$r13_sk" in
        weekly) r13_windows_weekly_valid "$r13_swin" || return 1;;
        once) r13_windows_once_valid "$r13_swin" || return 1;;
        *) return 1;;
    esac
    r13_except_valid "$5" || return 1
    r13_sact_valid "$6" || return 1
    case "$7" in 0|1);;*)return 1;;esac
    r13_field_ok "$8" || return 1
    r13_field_ok "$9" || return 1
    r13_order_valid "${10}" || return 1
}
r13_dayclass(){
    r13_dc_date=$1; r13_dc_wd=$2
    case "$r13_dc_wd" in [1-5]) r13_dc=work;; *) r13_dc=rest;; esac
    for r13_dc_f in "$DATA_DIR/calendar.v1" "$DATA_DIR/calendar13.v1";do
        [ -r "$r13_dc_f" ] || continue
        while read -r r13_dc_d r13_dc_m;do
            [ "$r13_dc_d" = "$r13_dc_date" ] || continue
            case "$r13_dc_m" in rest) r13_dc=rest;; work) r13_dc=work;; skip) r13_dc=skip;; esac
        done < "$r13_dc_f"
    done
    printf '%s' "$r13_dc"
}
r13_days_match(){
    case "$1" in *"$2"*) return 0;; esac
    case "$3:$1" in work:*W*|rest:*R*) return 0;; esac
    return 1
}
r13_days_between(){
    r13_da=$1 r13_db=$2 r13_dn=0
    while [ "$r13_da" != "$r13_db" ] && [ "$r13_dn" -lt 400 ];do
        r13_da=$(r13_date_add "$r13_da" 1) || return 1
        r13_dn=$((r13_dn+1))
    done
    [ "$r13_da" = "$r13_db" ] || return 1
    printf '%s' "$r13_dn"
}
r13_shift_dt(){
    r13_sd=$1 r13_sm=$2 r13_sf=$3
    [ "$r13_sf" -gt 0 ] || { printf '%s|%s' "$r13_sd" "$r13_sm"; return 0; }
    r13_sm=$((r13_sm+r13_sf))
    while [ "$r13_sm" -ge 1440 ];do
        r13_sm=$((r13_sm-1440)); r13_sd=$(r13_date_add "$r13_sd" 1) || return 1
    done
    printf '%s|%s' "$r13_sd" "$r13_sm"
}
# r13_sched_shift：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_sched_shift(){ r13_ss=0; [ -s "$STATE_DIR/sched13.shift.$1" ] && read -r r13_ss < "$STATE_DIR/sched13.shift.$1" 2>/dev/null || :; r13_uint "$r13_ss" || r13_ss=0; [ "$r13_ss" -le 1440 ] || r13_ss=1440; printf '%s' "$r13_ss"; }
# r13_sched_skipn：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_sched_skipn(){ r13_sn=0; [ -s "$STATE_DIR/sched13.skip.$1" ] && read -r r13_sn < "$STATE_DIR/sched13.skip.$1" 2>/dev/null || :; r13_uint "$r13_sn" || r13_sn=0; [ "$r13_sn" -le 71 ] || r13_sn=71; printf '%s' "$r13_sn"; }

# Weekly window check. Args: days start end weekday minute date except.
# Prints: 1|startdate|startminute|remaining_minutes  or 0||0
# r13_win_check：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_win_check(){
    r13_wch_days=$1 r13_wch_sm=$2 r13_wch_em=$3 r13_wch_wd=$4 r13_wch_min=$5 r13_wch_date=$6 r13_wch_ex=${7:--}
    r13_wch_cls=$(r13_dayclass "$r13_wch_date" "$r13_wch_wd")
    [ "$r13_wch_cls" = skip ] && { printf '0||0'; return 0; }
    if [ "$r13_wch_sm" = 0 ] && [ "$r13_wch_em" = 0 ];then r13_wch_em=1440;fi
    if [ "$r13_wch_sm" -lt "$r13_wch_em" ];then
        if [ "$r13_wch_min" -ge "$r13_wch_sm" ] && [ "$r13_wch_min" -lt "$r13_wch_em" ];then
            r13_days_match "$r13_wch_days" "$r13_wch_wd" "$r13_wch_cls" || { printf '0||0'; return 0; }
            case ",$r13_wch_ex," in *",$r13_wch_date,"*) printf '0||0'; return 0;; esac
            printf '1|%s|%s|%s' "$r13_wch_date" "$r13_wch_sm" $((r13_wch_em-r13_wch_min)); return 0
        fi
        printf '0||0'; return 0
    fi
    if [ "$r13_wch_min" -lt "$r13_wch_em" ];then
        r13_wch_pd=$(r13_date_add "$r13_wch_date" -1) || { printf '0||0'; return 0; }
        r13_wch_pw=$(( (r13_wch_wd+5)%7+1 ))
        r13_wch_pc=$(r13_dayclass "$r13_wch_pd" "$r13_wch_pw")
        [ "$r13_wch_pc" = skip ] && { printf '0||0'; return 0; }
        r13_days_match "$r13_wch_days" "$r13_wch_pw" "$r13_wch_pc" || { printf '0||0'; return 0; }
        case ",$r13_wch_ex," in *",$r13_wch_pd,"*) printf '0||0'; return 0;; esac
        printf '1|%s|%s|%s' "$r13_wch_pd" "$r13_wch_sm" $((r13_wch_em-r13_wch_min)); return 0
    fi
    if [ "$r13_wch_min" -ge "$r13_wch_sm" ];then
        r13_days_match "$r13_wch_days" "$r13_wch_wd" "$r13_wch_cls" || { printf '0||0'; return 0; }
        case ",$r13_wch_ex," in *",$r13_wch_date,"*) printf '0||0'; return 0;; esac
        printf '1|%s|%s|%s' "$r13_wch_date" "$r13_wch_sm" $((1440-r13_wch_min+r13_wch_em)); return 0
    fi
    printf '0||0'
}

# Evaluate all schedules at a given local time. Output one line:
# active|restrict|lock|once|overlap|remaining_minutes|comp
# r13_sched_compute：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_sched_compute(){
    set -f
    r13_sc=$1 r13_wd=$2 r13_min=$3 r13_date=$4 r13_compflag=${5:-0}
    r13_active= r13_restrict=none r13_lock=0 r13_once= r13_overlap= r13_remmin=0 r13_invalid=0
    [ -s "$R13_SCHED" ] || { printf 'none|none|0|none|none|0|%s' "$r13_compflag"; return 0; }
    while IFS= read -r r13_row || [ -n "$r13_row" ];do
        case "$r13_row" in ''|\#*)continue;;esac
        set -- $r13_row
        if ! r13_sched_row_valid "$@";then r13_invalid=1; continue; fi
        r13_sid=$1 r13_sen=$2 r13_skind=$3 r13_swin=$4 r13_sexc=$5 r13_sact=$6
        [ "$r13_sen" = 1 ] || continue
        r13_sshift=$(r13_sched_shift "$r13_sid")
        r13_emin=$r13_min r13_edate=$r13_date r13_ewd=$r13_wd
        if [ "$r13_sshift" -gt 0 ];then
            r13_emin=$((r13_min-r13_sshift))
            while [ "$r13_emin" -lt 0 ];do
                r13_emin=$((r13_emin+1440))
                r13_edate=$(r13_date_add "$r13_edate" -1) || break
                r13_ewd=$(( (r13_ewd+5)%7+1 ))
            done
        fi
        r13_hit=0 r13_hitline=0
        r13_w=$r13_swin
        while [ -n "$r13_w" ];do
            r13_item=${r13_w%%,*}
            if [ "$r13_skind" = weekly ];then
                r13_days=${r13_item%%:*}; r13_rng=${r13_item#*:}; r13_sm=${r13_rng%%-*}; r13_emr=${r13_rng#*-}
                r13_sm=$(r13_hm2m "$r13_sm"); r13_emr=$(r13_hm2m "$r13_emr")
                r13_res=$(r13_win_check "$r13_days" "$r13_sm" "$r13_emr" "$r13_ewd" "$r13_emin" "$r13_edate" "$r13_sexc")
                case "$r13_res" in 1\|*) r13_hit=1; r13_hitline=$r13_res;; esac
            else
                r13_odate=${r13_item%%:*}; r13_orng=${r13_item#*:}
                case "$r13_orng" in *-*) r13_os=${r13_orng%%-*}; r13_oe=${r13_orng#*-};; *) r13_os=$r13_orng; r13_oe=;; esac
                r13_osm=$(r13_hm2m "$r13_os")
                if [ -z "$r13_oe" ];then r13_oem=$((r13_osm+1));else r13_oem=$(r13_hm2m "$r13_oe");fi
                r13_startdt=$(r13_shift_dt "$r13_odate" "$r13_osm" "$r13_sshift")
                r13_sdate=${r13_startdt%%|*}; r13_sminr=${r13_startdt#*|}
                r13_enddt=$(r13_shift_dt "$r13_odate" "$r13_oem" "$r13_sshift")
                r13_edate2=${r13_enddt%%|*}; r13_emin2=${r13_enddt#*|}
                case ",$r13_sexc," in *",$r13_odate,"*) : ;; *)
                    if r13_dt_ge "$r13_date" "$r13_min" "$r13_sdate" "$r13_sminr" && ! r13_dt_ge "$r13_date" "$r13_min" "$r13_edate2" "$r13_emin2";then
                        r13_hit=1
                        r13_dd=$(r13_days_between "$r13_date" "$r13_edate2"); [ -n "$r13_dd" ] || r13_dd=0
                        r13_hitline="1|$r13_odate|$r13_osm|$((r13_dd*1440+r13_emin2-r13_min))"
                    fi;;
                esac
            fi
            [ "$r13_hit" = 1 ] && break
            [ "$r13_w" = "$r13_item" ] && break
            r13_w=${r13_w#*,}
        done
        [ "$r13_hit" = 1 ] || continue
        r13_hl=${r13_hitline#*|}; r13_sd=${r13_hl%%|*}; r13_hl=${r13_hl#*|}; r13_sm0=${r13_hl%%|*}; r13_rem=${r13_hl#*|}
        r13_rem=${r13_rem%%.*}; r13_uint "$r13_rem" || r13_rem=60
        r13_okey="$r13_sd:$r13_sm0"
        r13_active_this=1
        r13_fired=0
        if [ "$r13_sc" = live ];then
            r13_lastf="$STATE_DIR/sched13.last.$r13_sid"
            r13_markf="$STATE_DIR/sched13.skipped.$r13_sid"
            r13_lastk=
            [ -s "$r13_lastf" ] && read -r r13_lastk < "$r13_lastf" 2>/dev/null || :
            if [ "$r13_lastk" != "$r13_okey" ];then
                r13_skipn=$(r13_sched_skipn "$r13_sid")
                (umask 077; printf '%s\n' "$r13_okey" > "$r13_lastf.$$" && mv -f "$r13_lastf.$$" "$r13_lastf") || :
                if [ "$r13_skipn" -gt 0 ];then
                    r13_skipn=$((r13_skipn-1))
                    if [ "$r13_skipn" -gt 0 ];then (umask 077; printf '%s\n' "$r13_skipn" > "$STATE_DIR/sched13.skip.$r13_sid.$$" && mv -f "$STATE_DIR/sched13.skip.$r13_sid.$$" "$STATE_DIR/sched13.skip.$r13_sid");else rm -f "$STATE_DIR/sched13.skip.$r13_sid";fi
                    (umask 077; printf '%s\n' "$r13_okey" > "$r13_markf.$$" && mv -f "$r13_markf.$$" "$r13_markf") || :
                    r13_active_this=0
                    global_log SCHED "skip=$r13_sid at=$r13_okey"
                else
                    rm -f "$r13_markf" 2>/dev/null || :
                    r13_fired=1
                    case "$r13_sact" in
                        chain:*) ( chain13_fire_id "${r13_sact#chain:}" schedule 0 >/dev/null 2>&1 || : ) & ;;
                        log) global_log SCHED "run=$r13_sid at=$r13_okey";;
                    esac
                    [ "$r13_skind" = once ] && global_log SCHED "once=$r13_sid at=$r13_okey"
                fi
            fi
            if [ -s "$r13_markf" ];then
                r13_mk=
                read -r r13_mk < "$r13_markf" 2>/dev/null || :
                [ "$r13_mk" = "$r13_okey" ] && r13_active_this=0
            fi
        fi
        [ "$r13_active_this" = 1 ] || continue
        r13_active="${r13_active:+$r13_active,}$r13_sid"
        [ "$r13_skind" = once ] && r13_once="${r13_once:+$r13_once,}$r13_sid"
        case "$r13_sact" in
            usb|wifi|both)
                case "$r13_restrict:$r13_sact" in
                    *:both) r13_restrict=both;;
                    usb:usb|both:usb) r13_restrict=usb;;
                    usb:wifi|both:wifi) r13_restrict=both;;
                    none:usb) r13_restrict=usb;;
                    none:wifi) r13_restrict=wifi;;
                    wifi:usb) r13_restrict=both;;
                    wifi:wifi) r13_restrict=wifi;;
                esac;;
            lock) r13_lock=1;;
        esac
        [ "$r13_rem" -gt 0 ] || r13_rem=1
        if [ "$r13_remmin" = 0 ] || [ "$r13_rem" -lt "$r13_remmin" ];then r13_remmin=$r13_rem;fi
    done < "$R13_SCHED"
    if [ "$r13_invalid" = 1 ];then
        r13_restrict=both
        r13_active="${r13_active:+$r13_active,}invalid"
    fi
    r13_al=$r13_active
    while [ -n "$r13_al" ];do
        r13_a=${r13_al%%,*}
        [ "$r13_al" = "$r13_a" ] && r13_al= || r13_al=${r13_al#*,}
        [ "$r13_al" = "$r13_a" ] && r13_al=
        r13_rest=$r13_al
        while [ -n "$r13_rest" ];do
            r13_b=${r13_rest%%,*}
            [ "$r13_rest" = "$r13_b" ] && r13_rest= || r13_rest=${r13_rest#*,}
            [ "$r13_rest" = "$r13_b" ] && r13_rest=
            r13_overlap="${r13_overlap:+$r13_overlap;}$r13_a:$r13_b"
        done
    done
    printf '%s|%s|%s|%s|%s|%s|%s' "${r13_active:-none}" "$r13_restrict" "$r13_lock" "${r13_once:-none}" "${r13_overlap:-none}" "$r13_remmin" "${r13_compflag:-0}"
}

# Next start for one schedule row (10 fields) after now. Prints:
# NEXT|NEXT_IN|SKIP|SHIFT  (NEXT=YYYYMMDD-HH:MM or NONE)
# r13_sched_next_row：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_sched_next_row(){
    set -f
    r13_nr_id=$1 r13_nr_en=$2 r13_nr_kind=$3 r13_nr_win=$4 r13_nr_exc=$5 r13_nr_act=$6 r13_nr_safe=$7 r13_nr_name=$8 r13_nr_note=$9 r13_nr_order=${10}
    r13_nr_date=${11:-$(date +%Y%m%d)} r13_nr_wd=${12:-$(date +%u)} r13_nr_min=${13:-0}
    r13_nr_shift=$(r13_sched_shift "$r13_nr_id")
    r13_nr_skip=$(r13_sched_skipn "$r13_nr_id")
    # Currently active?
    r13_nr_emin=$r13_nr_min r13_nr_edate=$r13_nr_date r13_nr_ewd=$r13_nr_wd
    if [ "$r13_nr_shift" -gt 0 ];then
        r13_nr_emin=$((r13_nr_min-r13_nr_shift))
        while [ "$r13_nr_emin" -lt 0 ];do
            r13_nr_emin=$((r13_nr_emin+1440)); r13_nr_edate=$(r13_date_add "$r13_nr_edate" -1) || break; r13_nr_ewd=$(( (r13_nr_ewd+5)%7+1 ))
        done
    fi
    r13_nr_cands=
    # Direct active check + candidate collection
    r13_nr_w=$r13_nr_win
    if [ "$r13_nr_kind" = weekly ];then
        while [ -n "$r13_nr_w" ];do
            r13_it=${r13_nr_w%%,*}
            r13_dys=${r13_it%%:*}; r13_rng=${r13_it#*:}; r13_sm=${r13_rng%%-*}; r13_em=${r13_rng#*-}
            r13_sm=$(r13_hm2m "$r13_sm"); r13_em=$(r13_hm2m "$r13_em")
            r13_res=$(r13_win_check "$r13_dys" "$r13_sm" "$r13_em" "$r13_nr_ewd" "$r13_nr_emin" "$r13_nr_edate" "$r13_nr_exc")
            case "$r13_res" in
                1\|*)
                    r13_hl=${r13_res#*|}; r13_hsd=${r13_hl%%|*}; r13_hl=${r13_hl#*|}; r13_hsm=${r13_hl%%|*}
                    r13_actdt=$(r13_shift_dt "$r13_hsd" "$r13_hsm" "$r13_nr_shift")
                    r13_adate=${r13_actdt%%|*}; r13_amin=${r13_actdt#*|}
                    r13_ah=$((r13_amin/60)); r13_amin2=$((r13_amin%60))
                    printf '%s-%02d:%02d|0|%s|%s' "$r13_adate" "$r13_ah" "$r13_amin2" "$r13_nr_skip" "$r13_nr_shift"; return 0;;
            esac
            [ "$r13_nr_w" = "$r13_it" ] && break; r13_nr_w=${r13_nr_w#*,}
        done
        r13_nr_horizon=$((21+7*r13_nr_skip)); [ "$r13_nr_horizon" -le 560 ] || r13_nr_horizon=560
        r13_off=0
        while [ "$r13_off" -le "$r13_nr_horizon" ];do
            r13_d=$(r13_date_add "$r13_nr_date" "$r13_off") || break
            r13_wd2=$(( (r13_nr_wd-1+r13_off)%7+1 ))
            r13_cls=$(r13_dayclass "$r13_d" "$r13_wd2")
            if [ "$r13_cls" != skip ];then
                r13_nr_w=$r13_nr_win
                while [ -n "$r13_nr_w" ];do
                    r13_it=${r13_nr_w%%,*}
                    r13_dys=${r13_it%%:*}; r13_rng=${r13_it#*:}; r13_sm=${r13_rng%%-*}; r13_em=${r13_rng#*-}
                    r13_sm=$(r13_hm2m "$r13_sm")
                    if r13_days_match "$r13_dys" "$r13_wd2" "$r13_cls";then
                        case ",$r13_nr_exc," in *",$r13_d,"*) :;; *)
                            r13_sdt=$(r13_shift_dt "$r13_d" "$r13_sm" "$r13_nr_shift")
                            r13_sdd=${r13_sdt%%|*}; r13_smm=${r13_sdt#*|}
                            if r13_dt_gt "$r13_sdd" "$r13_smm" "$r13_nr_date" "$r13_nr_min";then
                                r13_ck=$(printf '%s%02d%02d' "$r13_sdd" $((r13_smm/60)) $((r13_smm%60)))
                                r13_nr_cands="$r13_nr_cands $r13_ck"
                            fi;;
                        esac
                    fi
                    [ "$r13_nr_w" = "$r13_it" ] && break; r13_nr_w=${r13_nr_w#*,}
                done
            fi
            r13_off=$((r13_off+1))
        done
    else
        while [ -n "$r13_nr_w" ];do
            r13_it=${r13_nr_w%%,*}
            r13_odate=${r13_it%%:*}; r13_orng=${r13_it#*:}
            case "$r13_orng" in *-*) r13_os=${r13_orng%%-*}; r13_oe=${r13_orng#*-};; *) r13_os=$r13_orng; r13_oe=;; esac
            r13_osm=$(r13_hm2m "$r13_os")
            if [ -z "$r13_oe" ];then r13_oem=$((r13_osm+1));else r13_oem=$(r13_hm2m "$r13_oe");fi
            r13_sdt=$(r13_shift_dt "$r13_odate" "$r13_osm" "$r13_nr_shift")
            r13_sdd=${r13_sdt%%|*}; r13_smm=${r13_sdt#*|}
            r13_edt=$(r13_shift_dt "$r13_odate" "$r13_oem" "$r13_nr_shift")
            r13_edd=${r13_edt%%|*}; r13_emm=${r13_edt#*|}
            case ",$r13_nr_exc," in *",$r13_odate,"*) :;; *)
                if r13_dt_ge "$r13_nr_date" "$r13_nr_min" "$r13_sdd" "$r13_smm" && ! r13_dt_ge "$r13_nr_date" "$r13_nr_min" "$r13_edd" "$r13_emm";then
                    r13_ah=$((r13_smm/60)); r13_am=$((r13_smm%60))
                    printf '%s-%02d:%02d|0|%s|%s' "$r13_sdd" "$r13_ah" "$r13_am" "$r13_nr_skip" "$r13_nr_shift"; return 0
                fi
                if r13_dt_gt "$r13_sdd" "$r13_smm" "$r13_nr_date" "$r13_nr_min";then
                    r13_ck=$(printf '%s%02d%02d' "$r13_sdd" $((r13_smm/60)) $((r13_smm%60)))
                    r13_nr_cands="$r13_nr_cands $r13_ck"
                fi;;
            esac
            [ "$r13_nr_w" = "$r13_it" ] && break; r13_nr_w=${r13_nr_w#*,}
        done
    fi
    r13_pick=
    if [ -n "$r13_nr_cands" ];then
        r13_pick=$(printf '%s\n' $r13_nr_cands | sort | awk -v skip="$r13_nr_skip" 'NR==skip+1{print;exit}')
    fi
    if [ -z "$r13_pick" ];then printf 'NONE|unknown|%s|%s' "$r13_nr_skip" "$r13_nr_shift"; return 0;fi
    r13_pd=${r13_pick%????}; r13_phm=${r13_pick#????????}
    r13_ph=${r13_phm%??}; r13_pmin=${r13_phm#??}
    r13_ph=${r13_ph#0}; [ -n "$r13_ph" ] || r13_ph=0
    r13_pmin=${r13_pmin#0}; [ -n "$r13_pmin" ] || r13_pmin=0
    r13_pm=$((r13_ph*60+r13_pmin))
    r13_dd=$(r13_days_between "$r13_nr_date" "$r13_pd"); [ -n "$r13_dd" ] || r13_dd=0
    r13_in=$((r13_dd*1440+r13_pm-r13_nr_min)); [ "$r13_in" -ge 0 ] || r13_in=0
    printf '%s-%02d:%02d|%s|%s|%s' "$r13_pd" "$r13_ph" "$r13_pmin" "$r13_in" "$r13_nr_skip" "$r13_nr_shift"
}

# Weekly overlap segment for one window item (segment 0 or 1).
# Prints days|day_offset|start_minute|end_minute, or none.
r13_ov_seg(){
    r13_seg_it=$1 r13_seg_n=$2
    r13_seg_d=${r13_seg_it%%:*}; r13_seg_rng=${r13_seg_it#*:}
    r13_seg_s=$(r13_hm2m "${r13_seg_rng%%-*}"); r13_seg_e=$(r13_hm2m "${r13_seg_rng#*-}")
    if [ "$r13_seg_s" -eq 0 ] && [ "$r13_seg_e" -eq 0 ];then
        if [ "$r13_seg_n" = 0 ];then printf '%s|0|0|1440' "$r13_seg_d";else printf none;fi
    elif [ "$r13_seg_s" -lt "$r13_seg_e" ];then
        if [ "$r13_seg_n" = 0 ];then printf '%s|0|%s|%s' "$r13_seg_d" "$r13_seg_s" "$r13_seg_e";else printf none;fi
    elif [ "$r13_seg_e" -eq 0 ];then
        if [ "$r13_seg_n" = 0 ];then printf '%s|0|%s|1440' "$r13_seg_d" "$r13_seg_s";else printf none;fi
    elif [ "$r13_seg_n" = 0 ];then
        printf '%s|0|%s|1440' "$r13_seg_d" "$r13_seg_s"
    else
        printf '%s|1|0|%s' "$r13_seg_d" "$r13_seg_e"
    fi
}
# r13_sched_overlap：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_sched_overlap(){
    set -f
    [ -s "$R13_SCHED" ] || { printf 'OVERLAP=none\nCOUNT=0\n'; return 0; }
    r13_ov_all= r13_ov_n=0
    r13_prev_rows=
    # Compare each row against all earlier rows using a simple line list.
    r13_idx=0
    while IFS= read -r r13_row || [ -n "$r13_row" ];do
        case "$r13_row" in ''|\#*)continue;;esac
        set -- $r13_row
        r13_sched_row_valid "$@" || continue
        [ "$2" = 1 ] || continue
        r13_bid=$1 r13_bk=$3 r13_bw=$4
        r13_prev=$r13_prev_rows
        while [ -n "$r13_prev" ];do
            r13_pair=${r13_prev%%;*}
            [ "$r13_prev" = "$r13_pair" ] && r13_prev= || r13_prev=${r13_prev#*;}
            r13_aid=${r13_pair%%|*}; r13_rest=${r13_pair#*|}
            r13_ak=${r13_rest%%|*}; r13_aw=${r13_rest#*|}
            if [ "$r13_bk" = "$r13_ak" ] && [ "$r13_bk" = weekly ];then
                r13_w1=$r13_aw
                while [ -n "$r13_w1" ];do
                    r13_i1=${r13_w1%%,*}; [ "$r13_w1" = "$r13_i1" ] && r13_w1= || r13_w1=${r13_w1#*,}
                    r13_segA=0
                    while [ "$r13_segA" -le 1 ];do
                        r13_sg1=$(r13_ov_seg "$r13_i1" "$r13_segA"); r13_segA=$((r13_segA+1))
                        [ "$r13_sg1" = none ] && continue
                        r13_d1=${r13_sg1%%|*}; r13_sg1=${r13_sg1#*|}
                        r13_o1=${r13_sg1%%|*}; r13_sg1=${r13_sg1#*|}
                        r13_s1=${r13_sg1%%|*}; r13_e1=${r13_sg1#*|}
                        r13_d1x=$r13_d1
                        case "$r13_d1" in *W*) r13_d1x="${r13_d1x}12345";; esac
                        case "$r13_d1" in *R*) r13_d1x="${r13_d1x}67";; esac
                        r13_w2=$r13_bw
                        while [ -n "$r13_w2" ];do
                            r13_i2=${r13_w2%%,*}; [ "$r13_w2" = "$r13_i2" ] && r13_w2= || r13_w2=${r13_w2#*,}
                            r13_segB=0
                            while [ "$r13_segB" -le 1 ];do
                                r13_sg2=$(r13_ov_seg "$r13_i2" "$r13_segB"); r13_segB=$((r13_segB+1))
                                [ "$r13_sg2" = none ] && continue
                                r13_d2=${r13_sg2%%|*}; r13_sg2=${r13_sg2#*|}
                                r13_o2=${r13_sg2%%|*}; r13_sg2=${r13_sg2#*|}
                                r13_s2=${r13_sg2%%|*}; r13_e2=${r13_sg2#*|}
                                r13_d2x=$r13_d2
                                case "$r13_d2" in *W*) r13_d2x="${r13_d2x}12345";; esac
                                case "$r13_d2" in *R*) r13_d2x="${r13_d2x}67";; esac
                                # Align both segments onto a common effective weekday.
                                r13_sh=0
                                for r13_E in 1 2 3 4 5 6 7;do
                                    r13_ddA=$(( (r13_E-1-r13_o1+7)%7+1 ))
                                    r13_ddB=$(( (r13_E-1-r13_o2+7)%7+1 ))
                                    case "$r13_d1x" in *"$r13_ddA"*) case "$r13_d2x" in *"$r13_ddB"*) r13_sh=1;; esac;; esac
                                done
                                if [ "$r13_sh" = 1 ];then
                                    r13_lo=$(( r13_s1 > r13_s2 ? r13_s1 : r13_s2 ))
                                    r13_hi=$(( r13_e1 < r13_e2 ? r13_e1 : r13_e2 ))
                                    if [ "$r13_lo" -lt "$r13_hi" ];then
                                        r13_ov_n=$((r13_ov_n+1))
                                        r13_ov_all="${r13_ov_all:+$r13_ov_all;}${r13_aid}:${r13_bid}:$(printf '%02d:%02d-%02d:%02d' $((r13_lo/60)) $((r13_lo%60)) $((r13_hi/60)) $((r13_hi%60)))"
                                    fi
                                fi
                            done
                        done
                    done
                done
            fi
        done
        r13_prev_rows="${r13_prev_rows:+$r13_prev_rows;}${r13_bid}|${r13_bk}|${r13_bw}"
        r13_idx=$((r13_idx+1))
        [ "$r13_idx" -le 32 ] || break
    done < "$R13_SCHED"
    printf 'OVERLAP=%s\nCOUNT=%s\n' "${r13_ov_all:-none}" "$r13_ov_n"
}

r13_catchup_get(){ r13_cu=1 r13_cmax=120
    if [ -s "$DATA_DIR/catchup.v1" ];then read -r r13_cu r13_cmax < "$DATA_DIR/catchup.v1" 2>/dev/null || :; fi
    case "$r13_cu" in 0|1);;*)r13_cu=1;;esac
    r13_uint "$r13_cmax" && [ "$r13_cmax" -le 120 ] || r13_cmax=120
}

# ---------- scene center presets ----------
# Preset row (11): id enabled weekdays start end channel low cond name note order
# r13_preset_row_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_preset_row_valid(){
    [ "$#" = 11 ] || return 1
    r13_id "$1" || return 1
    case "$2" in 0|1);;*)return 1;;esac
    r13_days_valid "$3" || return 1
    r13_hm "$4" || return 1
    r13_hm_end "$5" || return 1
    r13_ps=$(r13_hm2m "$4"); r13_pe=$(r13_hm2m "$5")
    [ "$r13_ps" != "$r13_pe" ] || { [ "$r13_ps" = 0 ] || return 1; }
    case "$6" in usb|wifi|both|allow);;*)return 1;;esac
    case "$7" in -|0|[1-9]|[1-9][0-9]|100);;*)return 1;;esac
    r13_cond_valid "$8" || return 1
    r13_field_ok "$9" || return 1
    r13_field_ok "${10}" || return 1
    r13_order_valid "${11}"
}
# r13_scene_cfg_read：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_scene_cfg_read(){
    r13_cfg_default=- r13_cfg_mode=auto r13_cfg_quick=
    [ -s "$R13_SCENE" ] || return 0
    while read -r r13_ck r13_cv r13_cr || [ -n "$r13_ck" ];do
        case "$r13_ck" in
            default) r13_cfg_default=$r13_cv;;
            mode) case "$r13_cv" in auto|manual) r13_cfg_mode=$r13_cv;; esac;;
            quick) r13_cfg_quick=$r13_cv;;
        esac
    done < "$R13_SCENE"
    [ -n "$r13_cfg_quick" ] || r13_cfg_quick=-
}
# r13_scene_cfg_write：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_scene_cfg_write(){
    # args: default mode quick
    ( umask 077
      r13_sc_tmp="$R13_SCENE.$$"
      {
        printf 'default %s\n' "$1"
        printf 'mode %s\n' "$2"
        printf 'quick %s\n' "$3"
      } > "$r13_sc_tmp" && mv -f "$r13_sc_tmp" "$R13_SCENE" && notify_suite
    )
}
# r13_scene_active：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_scene_active(){ r13_sa=auto; [ -s "$STATE_DIR/scene13.active" ] && read -r r13_sa < "$STATE_DIR/scene13.active" 2>/dev/null || :; [ -n "$r13_sa" ] || r13_sa=auto; case "$r13_sa" in auto|*[!a-z0-9]*) r13_sa=auto;; esac; printf '%s' "$r13_sa"; }
r13_restrict_union(){ # current action -> result
    case "$1:$2" in
        *:both) printf both;;
        usb:usb|both:usb) printf usb;;
        usb:wifi|both:wifi) printf both;;
        none:usb) printf usb;;
        none:wifi) printf wifi;;
        wifi:usb) printf both;;
        wifi:wifi) printf wifi;;
        *) printf '%s' "$1";;
    esac
}

# Evaluate scene center presets. Output: preset|restrict|matched|overlap
# Args: test|live weekday minute date battery
# r13_scene_compute：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_scene_compute(){
    set -f
    r13_scm=$1 r13_scwd=$2 r13_scmin=$3 r13_scdate=$4 r13_scbat=${5:--}
    r13_sc_preset=none r13_sc_restrict=none r13_sc_matched= r13_sc_overlap=none r13_sc_invalid=0
    [ -s "$R13_PRESETS" ] || { printf 'none|none|none|none'; return 0; }
    r13_scene_cfg_read
    r13_sc_active=$(r13_scene_active)
    r13_sc_manual=0
    if [ "$r13_cfg_mode" = manual ] && [ "$r13_sc_active" != auto ];then r13_sc_manual=1;fi
    while IFS= read -r r13_prow || [ -n "$r13_prow" ];do
        case "$r13_prow" in ''|\#*)continue;;esac
        set -- $r13_prow
        if ! r13_preset_row_valid "$@";then r13_sc_invalid=1; continue; fi
        r13_pid=$1 r13_pen=$2 r13_pdays=$3 r13_pstart=$4 r13_pend=$5 r13_pchan=$6 r13_plow=$7 r13_pcond=$8
        if [ "$r13_sc_manual" = 1 ];then
            [ "$r13_pid" = "$r13_sc_active" ] || continue
        else
            [ "$r13_pen" = 1 ] || continue
        fi
        r13_psm=$(r13_hm2m "$r13_pstart"); r13_pem=$(r13_hm2m "$r13_pend")
        r13_wres=$(r13_win_check "$r13_pdays" "$r13_psm" "$r13_pem" "$r13_scwd" "$r13_scmin" "$r13_scdate" -)
        case "$r13_wres" in 1\|*) ;; *) continue;; esac
        if [ "$r13_plow" != - ];then
            case "$r13_scbat" in 0|[1-9]|[1-9][0-9]|100) [ "$r13_scbat" -le "$r13_plow" ] || continue;; *) continue;; esac
        fi
        if [ "$r13_pcond" != - ] && ! r13_cond_ok "$r13_pcond";then continue;fi
        r13_sc_matched="${r13_sc_matched:+$r13_sc_matched,}$r13_pid"
        [ "$r13_sc_preset" = none ] && r13_sc_preset=$r13_pid
        case "$r13_pchan" in
            usb|wifi|both) r13_sc_restrict=$(r13_restrict_union "$r13_sc_restrict" "$r13_pchan");;
        esac
    done < "$R13_PRESETS"
    if [ "$r13_sc_manual" = 1 ];then
        [ "$r13_sc_preset" = none ] && r13_sc_preset=$r13_sc_active
    elif [ "$r13_sc_preset" = none ] && [ "$r13_cfg_default" != - ];then
        r13_sc_preset=$r13_cfg_default
    fi
    if [ "$r13_sc_invalid" = 1 ] && [ "$r13_sc_manual" = 0 ];then
        r13_sc_restrict=both
        r13_sc_preset=invalid
    fi
    # overlap list
    r13_ml=$r13_sc_matched
    while [ -n "$r13_ml" ];do
        r13_a=${r13_ml%%,*}
        [ "$r13_ml" = "$r13_a" ] && r13_ml= || r13_ml=${r13_ml#*,}
        r13_rest=$r13_ml
        while [ -n "$r13_rest" ];do
            r13_b=${r13_rest%%,*}
            [ "$r13_rest" = "$r13_b" ] && r13_rest= || r13_rest=${r13_rest#*,}
            r13_sc_overlap="${r13_sc_overlap:+$r13_sc_overlap;}$r13_a:$r13_b"
        done
    done
    printf '%s|%s|%s|%s' "${r13_sc_preset:-none}" "$r13_sc_restrict" "${r13_sc_matched:-none}" "$r13_sc_overlap"
}

# r13_preset_fields：结束当前工作或清理旧状态。检查操作针对的是页面、临时数据还是持久配置。
r13_preset_fields(){ # template -> sets r13_tf_days/start/end/channel/low/cond/label
    r13_tf_days=1234567 r13_tf_start=00:00 r13_tf_end=00:00 r13_tf_channel=allow r13_tf_low=- r13_tf_cond=- r13_tf_label=
    case "$1" in
        daily) r13_tf_label=日常;;
        security) r13_tf_label=安全; r13_tf_channel=both;;
        dev) r13_tf_label=开发;;
        maintenance) r13_tf_label=临时维护; r13_tf_start=02:00; r13_tf_end=04:00; r13_tf_channel=both;;
        charging) r13_tf_label=充电; r13_tf_channel=wifi;;
        transfer) r13_tf_label=传输;;
        wireless_dev) r13_tf_label=无线开发; r13_tf_channel=usb;;
        away) r13_tf_label=外出; r13_tf_channel=both;;
        night) r13_tf_label=夜间; r13_tf_start=22:00; r13_tf_end=07:00; r13_tf_channel=both;;
        low_charge) r13_tf_label=低电量; r13_tf_channel=both; r13_tf_low=20;;
        compat) r13_tf_label=兼容;;
        eco) r13_tf_label=省电; r13_tf_channel=both; r13_tf_low=30;;
        manual) r13_tf_label=手动;;
        trouble) r13_tf_label=排障;;
        *) return 1;;
    esac
    return 0
}
# r13_preset_next_order：结束当前工作或清理旧状态。检查操作针对的是页面、临时数据还是持久配置。
r13_preset_next_order(){
    [ -s "$R13_PRESETS" ] || { printf 1; return 0; }
    awk 'NF==11 && $11+0>m{m=$11+0} END{print m+1}' "$R13_PRESETS" 2>/dev/null || printf 1
}
# r13_preset_add：结束当前工作或清理旧状态。检查操作针对的是页面、临时数据还是持久配置。
r13_preset_add(){ # id enabled days start end channel low cond name note order
    r13_pa_tmp="$R13_PRESETS.$$"
    { [ -f "$R13_PRESETS" ] && cat "$R13_PRESETS"; printf '%s %s %s %s %s %s %s %s %s %s %s\n' "$1" "$2" "$3" "$4" "$5" "$6" "$7" "$8" "$9" "${10}" "${11}"; } > "$r13_pa_tmp" && mv -f "$r13_pa_tmp" "$R13_PRESETS" || return 1
    notify_suite
}
# r13_preset_template_apply：结束当前工作或清理旧状态。检查操作针对的是页面、临时数据还是持久配置。
r13_preset_template_apply(){ # template [id] [name]
    r13_pta=$1; r13_ptid=${2:-}; r13_ptname=${3:-}
    r13_preset_fields "$r13_pta" || return 2
    [ -n "$r13_ptid" ] || r13_ptid=$(r13_newid p)
    r13_id "$r13_ptid" || return 2
    if [ -n "$(r13_get_row preset "$r13_ptid")" ];then return 2;fi
    [ -n "$r13_ptname" ] || r13_ptname=$r13_tf_label
    r13_ptorder=$(r13_preset_next_order)
    r13_ptnameb=$(r13_encfield "$r13_ptname")
    r13_ptrow="$r13_ptid 1 $r13_tf_days $r13_tf_start $r13_tf_end $r13_tf_channel $r13_tf_low $r13_tf_cond $r13_ptnameb - $r13_ptorder"
    r13_preset_row_valid $r13_ptrow || return 2
    r13_save_hist "preset-template-$r13_pta"
    r13_preset_add $r13_ptrow || return 1
    printf 'OK=1\nID=%s\nKIND=preset\nTEMPLATE=%s\n' "$r13_ptid" "$r13_pta"
}

# ---------- rule/scene lookup and management ----------
r13_kind_file(){
    case "$1" in
        chain) printf '%s' "$DATA_DIR/chains.v1";;
        sched) printf '%s' "$R13_SCHED";;
        preset) printf '%s' "$R13_PRESETS";;
        *) return 1;;
    esac
}
r13_kind_ncols(){ case "$1" in chain) printf 14;; sched) printf 10;; preset) printf 11;; *) return 1;; esac; }
r13_kind_cols(){ case "$1" in chain) r13_kc_en=3; r13_kc_name=9; r13_kc_note=10; r13_kc_order=11;; sched) r13_kc_en=2; r13_kc_name=8; r13_kc_note=9; r13_kc_order=10;; preset) r13_kc_en=2; r13_kc_name=9; r13_kc_note=10; r13_kc_order=11;; *) return 1;; esac; }

# Print canonical row for a rule id (legacy 5-field chains convert to 14).
# r13_get_row：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
r13_get_row(){
    r13_gr_kind=$1 r13_gr_id=$2
    r13_gr_file=$(r13_kind_file "$r13_gr_kind") || return 1
    [ -s "$r13_gr_file" ] || return 0
    case "$r13_gr_kind" in
        chain)
            awk -v id="$r13_gr_id" '
                NF==5{lg++; if("legacy" lg==id){printf "legacy%d %s %s %s %s - %s - - - 999 0 - -\n",lg,$1,$2,$3,$4,$5; found=1}}
                NF==14{if($1==id){print; found=1}}
                END{exit !found}' "$r13_gr_file";;
        *) awk -v id="$r13_gr_id" '$1==id{print; found=1; exit} END{exit !found}' "$r13_gr_file";;
    esac
}
r13_rule_list(){
    r13_rl_kind=$1
    r13_rl_file=$(r13_kind_file "$r13_rl_kind") || return 2
    r13_rl_lg=0
    [ -s "$r13_rl_file" ] || return 0
    while IFS= read -r r13_rl_line || [ -n "$r13_rl_line" ];do
        case "$r13_rl_line" in ''|\#*)continue;;esac
        set -- $r13_rl_line
        if [ "$r13_rl_kind" = chain ];then
            if [ "$#" = 5 ];then
                r13_rl_lg=$((r13_rl_lg+1))
                r13_rl_id="legacy$r13_rl_lg"; r13_rl_en=$2; r13_rl_order=0; r13_rl_nb=-; r13_rl_tb=-
            elif [ "$#" = 14 ];then
                r13_rl_id=$1; r13_rl_en=$3; r13_rl_order=${11}; r13_rl_nb=$9; r13_rl_tb=${10}
            else continue;fi
        elif [ "$r13_rl_kind" = sched ];then
            [ "$#" = 10 ] || continue
            r13_rl_id=$1; r13_rl_en=$2; r13_rl_order=${10}; r13_rl_nb=$8; r13_rl_tb=$9
        else
            [ "$#" = 11 ] || continue
            r13_rl_id=$1; r13_rl_en=$2; r13_rl_order=${11}; r13_rl_nb=$9; r13_rl_tb=${10}
        fi
        r13_rl_name=$(r13_dec "$r13_rl_nb" | tr '\r\n' '  ')
        r13_rl_note=$(r13_dec "$r13_rl_tb" | tr '\r\n' '  ')
        printf 'RULE kind=%s id=%s enabled=%s order=%s name_b64=%s note_b64=%s name=%s note=%s\n' "$r13_rl_kind" "$r13_rl_id" "$r13_rl_en" "$r13_rl_order" "$r13_rl_nb" "$r13_rl_tb" "$r13_rl_name" "$r13_rl_note"
    done < "$r13_rl_file"
}
r13_rule_set_enabled(){ # kind id 0|1
    r13_rs_kind=$1 r13_rs_id=$2 r13_rs_val=$3
    case "$r13_rs_val" in 0|1);;*)return 2;;esac
    r13_rs_file=$(r13_kind_file "$r13_rs_kind") || return 2
    [ -s "$r13_rs_file" ] || return 1
    r13_rs_tmp="$r13_rs_file.$$"
    awk -v kind="$r13_rs_kind" -v id="$r13_rs_id" -v val="$r13_rs_val" 'BEGIN{OFS=" "}
        { n=NF
          if(kind=="chain" && n==5){ lg++; if("legacy" lg==id){ $2=val; hit=1 } print; next }
          if(n==(kind=="chain"?14:(kind=="sched"?10:11)) && $1==id){ if(kind=="chain") $3=val; else $2=val; hit=1 }
          print }
        END{exit !hit}' "$r13_rs_file" > "$r13_rs_tmp" || { rm -f "$r13_rs_tmp"; return 2; }
    mv -f "$r13_rs_tmp" "$r13_rs_file" || return 1
    notify_suite
}
r13_rule_unmigrated(){ # kind id -> 0 when an old 5-field chain legacyN is still unmigrated
    [ "$1" = chain ] || return 1
    case "$2" in legacy*) ;; *) return 1;; esac
    [ -s "$DATA_DIR/chains.v1" ] || return 1
    awk -v id="$2" '
        NF==14 && $1==id { adv=1 }
        NF==5 { lg++; if(("legacy" lg)==id) five=1 }
        END { exit !(five && !adv) }' "$DATA_DIR/chains.v1"
}
r13_rule_migrate_hint(){
    printf 'MIGRATE=1\n'
    printf 'legacy chain %s is not migrated; run: ctl.sh rules13 migrate\n' "$1" >&2
}
r13_rule_set_field(){ # kind id fieldcol value(base64 or raw)
    r13_rf_kind=$1 r13_rf_id=$2 r13_rf_col=$3 r13_rf_val=$4
    if r13_rule_unmigrated "$r13_rf_kind" "$r13_rf_id";then
        r13_rule_migrate_hint "$r13_rf_id"
        return 2
    fi
    r13_rf_file=$(r13_kind_file "$r13_rf_kind") || return 2
    [ -s "$r13_rf_file" ] || return 1
    r13_rf_nc=$(r13_kind_ncols "$r13_rf_kind")
    r13_rf_tmp="$r13_rf_file.$$"
    awk -v id="$r13_rf_id" -v col="$r13_rf_col" -v val="$r13_rf_val" -v nc="$r13_rf_nc" 'BEGIN{OFS=" "}
        NF==nc && $1==id { $col=val; hit=1 } {print}
        END{exit !hit}' "$r13_rf_file" > "$r13_rf_tmp" || { rm -f "$r13_rf_tmp"; return 2; }
    mv -f "$r13_rf_tmp" "$r13_rf_file" || return 1
    notify_suite
}
r13_rule_ids_order(){ # kind -> advanced ids in persistent order
    r13_ro_file=$(r13_kind_file "$1") || return 1
    [ -s "$r13_ro_file" ] || return 0
    case "$1" in
        chain) awk 'NF==14{print $11" "$1}' "$r13_ro_file" | sort -n | awk '{print $2}';;
        sched) awk 'NF==10{print $10" "$1}' "$r13_ro_file" | sort -n | awk '{print $2}';;
        preset) awk 'NF==11{print $11" "$1}' "$r13_ro_file" | sort -n | awk '{print $2}';;
    esac
}
r13_rule_reorder(){ # kind id...
    r13_rr_kind=$1; shift
    r13_kind_cols "$r13_rr_kind" || return 2
    r13_rr_file=$(r13_kind_file "$r13_rr_kind") || return 2
    r13_rr_nc=$(r13_kind_ncols "$r13_rr_kind")
    r13_rr_map= r13_rr_list= r13_rr_rank=0
    for r13_rr_id in "$@";do
        r13_id "$r13_rr_id" || return 2
        if r13_rule_unmigrated "$r13_rr_kind" "$r13_rr_id";then
            r13_rule_migrate_hint "$r13_rr_id"
            return 2
        fi
        [ -z "$(r13_get_row "$r13_rr_kind" "$r13_rr_id")" ] && return 2
        case "$r13_rr_map" in *",$r13_rr_id="*) continue;; esac
        r13_rr_rank=$((r13_rr_rank+1))
        r13_rr_map="$r13_rr_map,$r13_rr_id=$r13_rr_rank"
        r13_rr_list="${r13_rr_list:+$r13_rr_list,}$r13_rr_id"
    done
    r13_rr_existing=$(r13_rule_ids_order "$r13_rr_kind")
    for r13_rr_id in $r13_rr_existing;do
        case "$r13_rr_map" in *",$r13_rr_id="*) ;; *) r13_rr_rank=$((r13_rr_rank+1)); r13_rr_map="$r13_rr_map,$r13_rr_id=$r13_rr_rank"; r13_rr_list="${r13_rr_list:+$r13_rr_list,}$r13_rr_id";; esac
    done
    r13_rr_tmp="$r13_rr_file.$$"
    awk -v map="$r13_rr_map" -v nc="$r13_rr_nc" -v kind="$r13_rr_kind" 'BEGIN{OFS=" "; n=split(map,a,","); for(i=1;i<=n;i++){split(a[i],b,"="); if(b[1]!="") want[b[1]]=b[2]}}
        NF==nc && ($1 in want){ if(kind=="chain") $11=want[$1]; else if(kind=="sched") $10=want[$1]; else $11=want[$1] }
        {print}' "$r13_rr_file" > "$r13_rr_tmp" && mv -f "$r13_rr_tmp" "$r13_rr_file" || { rm -f "$r13_rr_tmp"; return 1; }
    notify_suite
    printf 'OK=1\nORDER=%s\n' "$r13_rr_list"
}
r13_rule_move(){ # kind id before|after target
    r13_rm_kind=$1 r13_rm_id=$2 r13_rm_where=$3 r13_rm_target=$4
    case "$r13_rm_where" in before|after);;*)return 2;;esac
    [ "$r13_rm_id" != "$r13_rm_target" ] || return 2
    if r13_rule_unmigrated "$r13_rm_kind" "$r13_rm_id";then
        r13_rule_migrate_hint "$r13_rm_id"
        return 2
    fi
    if r13_rule_unmigrated "$r13_rm_kind" "$r13_rm_target";then
        r13_rule_migrate_hint "$r13_rm_target"
        return 2
    fi
    r13_rm_existing=$(r13_rule_ids_order "$r13_rm_kind")
    r13_rm_new= r13_rm_placed=0 r13_rm_ok=0
    for r13_rm_x in $r13_rm_existing;do
        if [ "$r13_rm_x" = "$r13_rm_id" ];then r13_rm_ok=1; continue;fi
        if [ "$r13_rm_x" = "$r13_rm_target" ];then
            [ "$r13_rm_where" = before ] && r13_rm_new="$r13_rm_new $r13_rm_id"
            r13_rm_new="$r13_rm_new $r13_rm_x"
            [ "$r13_rm_where" = after ] && r13_rm_new="$r13_rm_new $r13_rm_id"
            r13_rm_placed=1
        else r13_rm_new="$r13_rm_new $r13_rm_x";fi
    done
    [ "$r13_rm_ok" = 1 ] && [ "$r13_rm_placed" = 1 ] || return 2
    r13_rule_reorder "$r13_rm_kind" $r13_rm_new
}
r13_rule_delete(){ # kind id
    r13_rd_kind=$1 r13_rd_id=$2
    r13_rd_file=$(r13_kind_file "$r13_rd_kind") || return 2
    [ -s "$r13_rd_file" ] || return 1
    r13_rd_tmp="$r13_rd_file.$$"
    awk -v kind="$r13_rd_kind" -v id="$r13_rd_id" '
        { n=NF
          if(kind=="chain" && n==5){ lg++; if("legacy" lg==id){hit=1; next} print; next }
          if(n==(kind=="chain"?14:(kind=="sched"?10:11)) && $1==id){hit=1; next}
          print }
        END{exit !hit}' "$r13_rd_file" > "$r13_rd_tmp" || { rm -f "$r13_rd_tmp"; return 2; }
    mv -f "$r13_rd_tmp" "$r13_rd_file" || return 1
    notify_suite
}
r13_rule_batch(){ # kind enable|disable all|ids...
    r13_rb_kind=$1 r13_rb_op=$2; shift 2
    case "$r13_rb_op" in enable) r13_rb_val=1;; disable) r13_rb_val=0;; *) return 2;;esac
    r13_rb_file=$(r13_kind_file "$r13_rb_kind") || return 2
    [ -s "$r13_rb_file" ] || { printf 'OK=1\nUPDATED=0\n'; return 0; }
    r13_rb_map= r13_rb_all=0
    if [ "$1" = all ] && [ "$#" = 1 ];then r13_rb_all=1;else
        for r13_rb_id in "$@";do r13_rb_map="$r13_rb_map,$r13_rb_id=$r13_rb_val";done
    fi
    r13_rb_tmp="$r13_rb_file.$$" r13_rb_cnt="$r13_rb_file.$$.n"
    awk -v map="$r13_rb_map" -v all="$r13_rb_all" -v val="$r13_rb_val" -v kind="$r13_rb_kind" -v cntf="$r13_rb_cnt" 'BEGIN{OFS=" "; n=split(map,a,","); for(i=1;i<=n;i++){split(a[i],b,"="); if(b[1]!="") want[b[1]]=b[2]}}
        { nf=NF
          if(kind=="chain" && nf==5){ lg++; lid="legacy" lg; if(all==1 || (lid in want)){ $2=val; hit++ } print; next }
          nc=(kind=="chain"?14:(kind=="sched"?10:11))
          if(nf==nc){ if(all==1 || ($1 in want)){ if(kind=="chain") $3=val; else $2=val; hit++ } }
          print }
        END{print hit+0 > cntf}' "$r13_rb_file" > "$r13_rb_tmp" || { rm -f "$r13_rb_tmp" "$r13_rb_cnt"; return 1; }
    mv -f "$r13_rb_tmp" "$r13_rb_file" || { rm -f "$r13_rb_tmp" "$r13_rb_cnt"; return 1; }
    r13_rb_n=0; [ -r "$r13_rb_cnt" ] && read -r r13_rb_n < "$r13_rb_cnt" || :; rm -f "$r13_rb_cnt"
    notify_suite
    printf 'OK=1\nUPDATED=%s\n' "$r13_rb_n"
}
r13_rule_copy(){ # kind id [new-id]
    r13_rc_kind=$1 r13_rc_id=$2 r13_rc_new=${3:-}
    r13_rc_row=$(r13_get_row "$r13_rc_kind" "$r13_rc_id") || { return 2; }
    [ -n "$r13_rc_row" ] || return 2
    [ -n "$r13_rc_new" ] || r13_rc_new=$(r13_newid "$(printf '%s' "$r13_rc_kind" | cut -c1)")
    r13_id "$r13_rc_new" || return 2
    [ -z "$(r13_get_row "$r13_rc_kind" "$r13_rc_new")" ] || return 2
    r13_rc_file=$(r13_kind_file "$r13_rc_kind") || return 2
    r13_kind_cols "$r13_rc_kind"
    r13_rc_max=0
    [ -s "$r13_rc_file" ] && r13_rc_max=$(awk -v nc="$(r13_kind_ncols "$r13_rc_kind")" -v c="$r13_kc_order" 'NF==nc && $c+0>m{m=$c+0} END{print m+0}' "$r13_rc_file")
    r13_rc_order=$((r13_rc_max+1)); [ "$r13_rc_order" -le 999 ] || r13_rc_order=999
    r13_rc_newrow=$(printf '%s' "$r13_rc_row" | awk -v id="$r13_rc_new" -v ord="$r13_rc_order" -v kind="$r13_rc_kind" 'BEGIN{OFS=" "} { $1=id; if(kind=="chain") $11=ord; else if(kind=="sched") $10=ord; else $11=ord; print }')
    r13_rc_nc=$(r13_kind_ncols "$r13_rc_kind")
    r13_rc_ok=0
    set -- $r13_rc_newrow
    if [ "$#" = "$r13_rc_nc" ];then
        case "$r13_rc_kind" in
            chain) r13_chain_row_valid "$@" && r13_rc_ok=1;;
            sched) r13_sched_row_valid "$@" && r13_rc_ok=1;;
            preset) r13_preset_row_valid "$@" && r13_rc_ok=1;;
        esac
    fi
    [ "$r13_rc_ok" = 1 ] || return 2
    r13_save_hist "rule-copy-$r13_rc_id"
    { [ -f "$r13_rc_file" ] && cat "$r13_rc_file"; printf '%s\n' "$r13_rc_newrow"; } > "$r13_rc_file.$$" && mv -f "$r13_rc_file.$$" "$r13_rc_file" || return 1
    notify_suite
    printf 'OK=1\nKIND=%s\nID=%s\n' "$r13_rc_kind" "$r13_rc_new"
}
r13_rule_history(){
    r13_rh_n=${1:-20}; r13_uint "$r13_rh_n" || r13_rh_n=20
    r13_rh_i=0
    for r13_rh_slot in undo1 undo2 undo3 undo4 undo5;do
        r13_rh_info="$DATA_DIR/history9/$r13_rh_slot/info"
        [ -f "$r13_rh_info" ] || continue
        r13_rh_i=$((r13_rh_i+1)); [ "$r13_rh_i" -le "$r13_rh_n" ] || break
        r13_rh_line=; IFS= read -r r13_rh_line < "$r13_rh_info" || :
        printf 'HISTORY=%s:%s\n' "$r13_rh_slot" "$r13_rh_line"
    done
}

# ---------- share codes ----------
# r13_share_parse：把存储或传输用的文本还原成程序可以处理的值。遇到错误格式需要保留失败结果。
r13_share_parse(){ # code
    set -f
    r13_sh_ok=0 r13_sh_kind= r13_sh_row= r13_sh_id= r13_sh_name= r13_sh_sum=
    r13_sh_code=$1
    case "$r13_sh_code" in S13-*) ;; *) return 1;; esac
    r13_sh_rest=${r13_sh_code#S13-}
    r13_sh_sum=${r13_sh_rest%%-*}
    r13_sh_b64=${r13_sh_rest#*-}
    [ "$r13_sh_rest" != "$r13_sh_b64" ] || return 1
    case "$r13_sh_sum" in [0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;; *) return 1;; esac
    case "$r13_sh_b64" in ''|*[!A-Za-z0-9+/=]*) return 1;; esac
    [ "${#r13_sh_b64}" -le 4096 ] || return 1
    r13_sh_payload=$(r13_dec "$r13_sh_b64")
    case "$r13_sh_payload" in R13-*\|*) ;; *) return 1;; esac
    r13_sh_payload=${r13_sh_payload#R13-}
    r13_sh_kind=${r13_sh_payload%%|*}
    r13_sh_row=${r13_sh_payload#*|}
    case "$r13_sh_kind" in chain|sched|preset) ;; *) return 1;; esac
    r13_sh_want=$(printf '%s' "R13-$r13_sh_payload" | sha256sum 2>/dev/null | cut -c1-8)
    [ -n "$r13_sh_want" ] && [ "$r13_sh_want" = "$r13_sh_sum" ] || return 1
    set -- $r13_sh_row
    r13_sh_nc=$(r13_kind_ncols "$r13_sh_kind")
    [ "$#" = "$r13_sh_nc" ] || return 1
    case "$r13_sh_kind" in
        chain) r13_chain_row_valid "$@" || return 1; r13_sh_name=$(r13_dec "$9");;
        sched) r13_sched_row_valid "$@" || return 1; r13_sh_name=$(r13_dec "$8");;
        preset) r13_preset_row_valid "$@" || return 1; r13_sh_name=$(r13_dec "$9");;
    esac
    r13_sh_id=$1
    r13_sh_ok=1
    return 0
}
r13_share_encode(){ # kind id
    r13_she_kind=$1 r13_she_id=$2
    r13_she_row=$(r13_get_row "$r13_she_kind" "$r13_she_id") || return 2
    [ -n "$r13_she_row" ] || return 2
    r13_she_payload="R13-$r13_she_kind|$r13_she_row"
    r13_she_b64=$(printf '%s' "$r13_she_payload" | base64 2>/dev/null | tr -d '\r\n')
    r13_she_sum=$(printf '%s' "$r13_she_payload" | sha256sum 2>/dev/null | cut -c1-8)
    [ -n "$r13_she_b64" ] && [ -n "$r13_she_sum" ] || return 1
    [ "${#r13_she_b64}" -le 4096 ] || return 1
    printf 'CODE=S13-%s-%s\n' "$r13_she_sum" "$r13_she_b64"
}
r13_share_import(){ # code [name]
    r13_sii_code=$1 r13_sii_name=${2:-}
    r13_share_parse "$r13_sii_code" || return 2
    r13_sii_kind=$r13_sh_kind r13_sii_row=$r13_sh_row r13_sii_nc=$r13_sh_nc
    r13_sii_new=$(r13_newid "$(printf '%s' "$r13_sii_kind" | cut -c1)")
    r13_sii_file=$(r13_kind_file "$r13_sii_kind") || return 2
    r13_kind_cols "$r13_sii_kind"
    r13_sii_max=0
    [ -s "$r13_sii_file" ] && r13_sii_max=$(awk -v nc="$r13_sii_nc" -v c="$r13_kc_order" 'NF==nc && $c+0>m{m=$c+0} END{print m+0}' "$r13_sii_file")
    r13_sii_ord=$((r13_sii_max+1)); [ "$r13_sii_ord" -le 999 ] || r13_sii_ord=999
    if [ -n "$r13_sii_name" ];then r13_sii_nb=$(r13_encfield "$r13_sii_name");else r13_sii_nb=;fi
    r13_sii_newrow=$(printf '%s' "$r13_sii_row" | awk -v id="$r13_sii_new" -v ord="$r13_sii_ord" -v kind="$r13_sii_kind" -v nb="$r13_sii_nb" 'BEGIN{OFS=" "} { $1=id; if(kind=="chain"){ $11=ord; if(nb!="") $9=nb } else if(kind=="sched"){ $10=ord; if(nb!="") $8=nb } else { $11=ord; if(nb!="") $9=nb } print }')
    set -- $r13_sii_newrow
    [ "$#" = "$r13_sii_nc" ] || return 2
    case "$r13_sii_kind" in
        chain) r13_chain_row_valid "$@" || return 2;;
        sched) r13_sched_row_valid "$@" || return 2;;
        preset) r13_preset_row_valid "$@" || return 2;;
    esac
    r13_save_hist "share-import"
    { [ -f "$r13_sii_file" ] && cat "$r13_sii_file"; printf '%s\n' "$r13_sii_newrow"; } > "$r13_sii_file.$$" && mv -f "$r13_sii_file.$$" "$r13_sii_file" || return 1
    notify_suite
    printf 'OK=1\nKIND=%s\nID=%s\n' "$r13_sii_kind" "$r13_sii_new"
}

# ---------- setters (key=value arguments) ----------
r13_kv_bool(){ case "$1" in 0|1)return 0;;esac; return 1; }
r13_kind_next_order(){
    r13_kno_file=$(r13_kind_file "$1") || { printf 1; return 0; }
    r13_kind_cols "$1"
    r13_kno_nc=$(r13_kind_ncols "$1")
    [ -s "$r13_kno_file" ] || { printf 1; return 0; }
    awk -v nc="$r13_kno_nc" -v c="$r13_kc_order" 'NF==nc && $c+0>m{m=$c+0} END{print m+1}' "$r13_kno_file"
}
# r13_cmd_chain_set：动作链按规则顺序处理。先看触发事件，再看启用条件和是否需要停止后续动作。
r13_cmd_chain_set(){ # key=value...
    r13_cs_id= r13_cs_trig=plug r13_cs_en=1 r13_cs_gap=60 r13_cs_once=always
    r13_cs_cond=- r13_cs_act=log r13_cs_opts=- r13_cs_name= r13_cs_note=
    r13_cs_order= r13_cs_hits=0 r13_cs_from=- r13_cs_until=- r13_cs_exists=0 r13_cs_gn=0 r13_cs_gt=0
    for r13_cs_kv in "$@";do case "$r13_cs_kv" in id=*) r13_cs_id=${r13_cs_kv#id=};; esac; done
    if [ -n "$r13_cs_id" ] && r13_id "$r13_cs_id";then
        r13_cs_row=$(r13_get_row chain "$r13_cs_id" 2>/dev/null) || :
        if [ -n "$r13_cs_row" ];then
            r13_cs_exists=1
            IFS=' ' read -r r13_cs_id r13_cs_trig r13_cs_en r13_cs_gap r13_cs_once r13_cs_cond r13_cs_act r13_cs_opts r13_cs_nb r13_cs_tb r13_cs_order r13_cs_hits r13_cs_from r13_cs_until <<R13EOF
$r13_cs_row
R13EOF
            r13_cs_name=$(r13_dec "$r13_cs_nb"); r13_cs_note=$(r13_dec "$r13_cs_tb")
        fi
    fi
    for r13_cs_kv in "$@";do
        r13_cs_k=${r13_cs_kv%%=*}; r13_cs_v=${r13_cs_kv#*=}
        [ "$r13_cs_k" != "$r13_cs_kv" ] || return 2
        case "$r13_cs_k" in
            id) r13_cs_id=$r13_cs_v; r13_id "$r13_cs_id" || return 2;;
            trig) r13_cs_trig=$r13_cs_v;;
            enabled) r13_cs_en=$r13_cs_v;;
            gap) r13_cs_gap=$r13_cs_v;;
            once) r13_cs_once=$r13_cs_v;;
            cond) r13_cs_cond=$r13_cs_v;;
            actions) r13_cs_act=$r13_cs_v;;
            opts) r13_cs_opts=$r13_cs_v;;
            name) r13_cs_name=$r13_cs_v; r13_cs_gn=1;;
            note) r13_cs_note=$r13_cs_v; r13_cs_gt=1;;
            name_b64) r13_cs_nb=$r13_cs_v; r13_field_ok "$r13_cs_nb" || return 2; r13_cs_gn=2;;
            note_b64) r13_cs_tb=$r13_cs_v; r13_field_ok "$r13_cs_tb" || return 2; r13_cs_gt=2;;
            order) r13_cs_order=$r13_cs_v;;
            hits) r13_cs_hits=$r13_cs_v;;
            from) r13_cs_from=$r13_cs_v;;
            until) r13_cs_until=$r13_cs_v;;
            *) return 2;;
        esac
    done
    [ -n "$r13_cs_id" ] || r13_cs_id=$(r13_newid c)
    if [ "$r13_cs_exists" = 0 ];then [ -z "$(r13_get_row chain "$r13_cs_id" 2>/dev/null)" ] || return 2;fi
    case "$r13_cs_gn" in 1) r13_cs_nb=$(r13_encfield "$r13_cs_name");; esac
    case "$r13_cs_gt" in 1) r13_cs_tb=$(r13_encfield "$r13_cs_note");; esac
    [ -n "$r13_cs_nb" ] || r13_cs_nb=-
    [ -n "$r13_cs_tb" ] || r13_cs_tb=-
    if [ -z "$r13_cs_order" ];then r13_cs_order=$(r13_kind_next_order chain);fi
    r13_cs_newrow="$r13_cs_id $r13_cs_trig $r13_cs_en $r13_cs_gap $r13_cs_once $r13_cs_cond $r13_cs_act $r13_cs_opts $r13_cs_nb $r13_cs_tb $r13_cs_order $r13_cs_hits $r13_cs_from $r13_cs_until"
    IFS=' ' read -r r13_c1 r13_c2 r13_c3 r13_c4 r13_c5 r13_c6 r13_c7 r13_c8 r13_c9 r13_c10 r13_c11 r13_c12 r13_c13 r13_c14 <<R13EOF
$r13_cs_newrow
R13EOF
    r13_chain_row_valid "$r13_c1" "$r13_c2" "$r13_c3" "$r13_c4" "$r13_c5" "$r13_c6" "$r13_c7" "$r13_c8" "$r13_c9" "$r13_c10" "$r13_c11" "$r13_c12" "$r13_c13" "$r13_c14" || return 2
    r13_save_hist "chain-set-$r13_cs_id"
    r13_cs_file="$DATA_DIR/chains.v1"
    r13_cs_tmp="$r13_cs_file.$$"
    {
        if [ -f "$r13_cs_file" ];then
            awk -v id="$r13_cs_id" 'NF==5{ lg++; if("legacy" lg==id) next; print; next } NF==14{ if($1==id) next; print; next } { print }' "$r13_cs_file"
        fi
        printf '%s\n' "$r13_cs_newrow"
    } > "$r13_cs_tmp" && mv -f "$r13_cs_tmp" "$r13_cs_file" || { rm -f "$r13_cs_tmp"; return 1; }
    notify_suite
    r13_cs_cr=0; [ "$r13_cs_exists" = 1 ] || r13_cs_cr=1
    printf 'OK=1\nID=%s\nCREATED=%s\n' "$r13_cs_id" "$r13_cs_cr"
}
# r13_cmd_sched_set：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_cmd_sched_set(){ # key=value...
    r13_ss_id= r13_ss_en=1 r13_ss_kind=weekly r13_ss_win= r13_ss_exc=-
    r13_ss_act=both r13_ss_safe=1 r13_ss_name= r13_ss_note= r13_ss_order=
    r13_ss_exists=0 r13_ss_gn=0 r13_ss_gt=0
    for r13_ss_kv in "$@";do case "$r13_ss_kv" in id=*) r13_ss_id=${r13_ss_kv#id=};; esac; done
    if [ -n "$r13_ss_id" ] && r13_id "$r13_ss_id";then
        r13_ss_row=$(r13_get_row sched "$r13_ss_id" 2>/dev/null) || :
        if [ -n "$r13_ss_row" ];then
            r13_ss_exists=1
            IFS=' ' read -r r13_ss_id r13_ss_en r13_ss_kind r13_ss_win r13_ss_exc r13_ss_act r13_ss_safe r13_ss_nb r13_ss_tb r13_ss_order <<R13EOF
$r13_ss_row
R13EOF
            r13_ss_name=$(r13_dec "$r13_ss_nb"); r13_ss_note=$(r13_dec "$r13_ss_tb")
        fi
    fi
    for r13_ss_kv in "$@";do
        r13_ss_k=${r13_ss_kv%%=*}; r13_ss_v=${r13_ss_kv#*=}
        [ "$r13_ss_k" != "$r13_ss_kv" ] || return 2
        case "$r13_ss_k" in
            id) r13_ss_id=$r13_ss_v; r13_id "$r13_ss_id" || return 2;;
            enabled) r13_ss_en=$r13_ss_v;;
            kind) r13_ss_kind=$r13_ss_v;;
            windows) r13_ss_win=$r13_ss_v;;
            except) r13_ss_exc=$r13_ss_v;;
            action) r13_ss_act=$r13_ss_v;;
            safe) r13_ss_safe=$r13_ss_v;;
            name) r13_ss_name=$r13_ss_v; r13_ss_gn=1;;
            note) r13_ss_note=$r13_ss_v; r13_ss_gt=1;;
            name_b64) r13_ss_nb=$r13_ss_v; r13_field_ok "$r13_ss_nb" || return 2; r13_ss_gn=2;;
            note_b64) r13_ss_tb=$r13_ss_v; r13_field_ok "$r13_ss_tb" || return 2; r13_ss_gt=2;;
            order) r13_ss_order=$r13_ss_v;;
            *) return 2;;
        esac
    done
    [ -n "$r13_ss_win" ] || return 2
    r13_id "$r13_ss_id" 2>/dev/null || r13_ss_id=$(r13_newid s)
    if [ "$r13_ss_exists" = 0 ];then [ -z "$(r13_get_row sched "$r13_ss_id" 2>/dev/null)" ] || return 2;fi
    case "$r13_ss_gn" in 1) r13_ss_nb=$(r13_encfield "$r13_ss_name");; esac
    case "$r13_ss_gt" in 1) r13_ss_tb=$(r13_encfield "$r13_ss_note");; esac
    [ -n "$r13_ss_nb" ] || r13_ss_nb=-
    [ -n "$r13_ss_tb" ] || r13_ss_tb=-
    if [ -z "$r13_ss_order" ];then r13_ss_order=$(r13_kind_next_order sched);fi
    r13_ss_newrow="$r13_ss_id $r13_ss_en $r13_ss_kind $r13_ss_win $r13_ss_exc $r13_ss_act $r13_ss_safe $r13_ss_nb $r13_ss_tb $r13_ss_order"
    IFS=' ' read -r r13_s1 r13_s2 r13_s3 r13_s4 r13_s5 r13_s6 r13_s7 r13_s8 r13_s9 r13_s10 <<R13EOF
$r13_ss_newrow
R13EOF
    r13_sched_row_valid "$r13_s1" "$r13_s2" "$r13_s3" "$r13_s4" "$r13_s5" "$r13_s6" "$r13_s7" "$r13_s8" "$r13_s9" "$r13_s10" || return 2
    r13_save_hist "sched-set-$r13_ss_id"
    r13_ss_tmp="$R13_SCHED.$$"
    { [ -f "$R13_SCHED" ] && awk -v id="$r13_ss_id" 'NF==10 && $1==id{next} {print}' "$R13_SCHED"; printf '%s\n' "$r13_ss_newrow"; } > "$r13_ss_tmp" && mv -f "$r13_ss_tmp" "$R13_SCHED" || { rm -f "$r13_ss_tmp"; return 1; }
    notify_suite
    r13_ss_cr=0; [ "$r13_ss_exists" = 1 ] || r13_ss_cr=1
    printf 'OK=1\nID=%s\nCREATED=%s\n' "$r13_ss_id" "$r13_ss_cr"
}
# r13_cmd_preset_set：结束当前工作或清理旧状态。检查操作针对的是页面、临时数据还是持久配置。
r13_cmd_preset_set(){ # key=value...
    r13_ps_id= r13_ps_en=1 r13_ps_days=1234567 r13_ps_start=00:00 r13_ps_end=00:00
    r13_ps_chan=allow r13_ps_low=- r13_ps_cond=- r13_ps_name= r13_ps_note= r13_ps_order=
    r13_ps_exists=0 r13_ps_gn=0 r13_ps_gt=0 r13_ps_act=
    for r13_ps_kv in "$@";do case "$r13_ps_kv" in id=*) r13_ps_id=${r13_ps_kv#id=};; esac; done
    if [ -n "$r13_ps_id" ] && r13_id "$r13_ps_id";then
        r13_ps_row=$(r13_get_row preset "$r13_ps_id" 2>/dev/null) || :
        if [ -n "$r13_ps_row" ];then
            r13_ps_exists=1
            IFS=' ' read -r r13_ps_id r13_ps_en r13_ps_days r13_ps_start r13_ps_end r13_ps_chan r13_ps_low r13_ps_cond r13_ps_nb r13_ps_tb r13_ps_order <<R13EOF
$r13_ps_row
R13EOF
            r13_ps_name=$(r13_dec "$r13_ps_nb"); r13_ps_note=$(r13_dec "$r13_ps_tb")
        fi
    fi
    for r13_ps_kv in "$@";do
        r13_ps_k=${r13_ps_kv%%=*}; r13_ps_v=${r13_ps_kv#*=}
        [ "$r13_ps_k" != "$r13_ps_kv" ] || return 2
        case "$r13_ps_k" in
            id) r13_ps_id=$r13_ps_v; r13_id "$r13_ps_id" || return 2;;
            enabled) r13_ps_en=$r13_ps_v;;
            weekdays) r13_ps_days=$r13_ps_v;;
            start) r13_ps_start=$r13_ps_v;;
            end) r13_ps_end=$r13_ps_v;;
            channel) r13_ps_chan=$r13_ps_v;;
            low) r13_ps_low=$r13_ps_v;;
            cond) r13_ps_cond=$r13_ps_v;;
            action) r13_ps_act=$r13_ps_v;;
            name) r13_ps_name=$r13_ps_v; r13_ps_gn=1;;
            note) r13_ps_note=$r13_ps_v; r13_ps_gt=1;;
            name_b64) r13_ps_nb=$r13_ps_v; r13_field_ok "$r13_ps_nb" || return 2; r13_ps_gn=2;;
            note_b64) r13_ps_tb=$r13_ps_v; r13_field_ok "$r13_ps_tb" || return 2; r13_ps_gt=2;;
            order) r13_ps_order=$r13_ps_v;;
            *) return 2;;
        esac
    done
    case "$r13_ps_act" in
        allow) r13_ps_chan=allow;;
        restrict) case "$r13_ps_chan" in allow) r13_ps_chan=both;; esac;;
        '') ;;
        *) return 2;;
    esac
    [ -n "$r13_ps_id" ] || r13_ps_id=$(r13_newid p)
    if [ "$r13_ps_exists" = 0 ];then [ -z "$(r13_get_row preset "$r13_ps_id" 2>/dev/null)" ] || return 2;fi
    case "$r13_ps_gn" in 1) r13_ps_nb=$(r13_encfield "$r13_ps_name");; esac
    case "$r13_ps_gt" in 1) r13_ps_tb=$(r13_encfield "$r13_ps_note");; esac
    [ -n "$r13_ps_nb" ] || r13_ps_nb=-
    [ -n "$r13_ps_tb" ] || r13_ps_tb=-
    if [ -z "$r13_ps_order" ];then r13_ps_order=$(r13_kind_next_order preset);fi
    r13_ps_newrow="$r13_ps_id $r13_ps_en $r13_ps_days $r13_ps_start $r13_ps_end $r13_ps_chan $r13_ps_low $r13_ps_cond $r13_ps_nb $r13_ps_tb $r13_ps_order"
    IFS=' ' read -r r13_p1 r13_p2 r13_p3 r13_p4 r13_p5 r13_p6 r13_p7 r13_p8 r13_p9 r13_p10 r13_p11 <<R13EOF
$r13_ps_newrow
R13EOF
    r13_preset_row_valid "$r13_p1" "$r13_p2" "$r13_p3" "$r13_p4" "$r13_p5" "$r13_p6" "$r13_p7" "$r13_p8" "$r13_p9" "$r13_p10" "$r13_p11" || return 2
    r13_save_hist "preset-set-$r13_ps_id"
    r13_ps_tmp="$R13_PRESETS.$$"
    { [ -f "$R13_PRESETS" ] && awk -v id="$r13_ps_id" 'NF==11 && $1==id{next} {print}' "$R13_PRESETS"; printf '%s\n' "$r13_ps_newrow"; } > "$r13_ps_tmp" && mv -f "$r13_ps_tmp" "$R13_PRESETS" || { rm -f "$r13_ps_tmp"; return 1; }
    notify_suite
    r13_ps_cr=0; [ "$r13_ps_exists" = 1 ] || r13_ps_cr=1
    printf 'OK=1\nID=%s\nCREATED=%s\n' "$r13_ps_id" "$r13_ps_cr"
}

# ---------- scene center commands ----------
# r13_scene_default_set：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_scene_default_set(){
    r13_sd_id=$1
    r13_scene_cfg_read
    if [ "$r13_sd_id" != - ];then
        r13_id "$r13_sd_id" || return 2
        [ -n "$(r13_get_row preset "$r13_sd_id" 2>/dev/null)" ] || return 2
    fi
    r13_save_hist scene-default
    r13_scene_cfg_write "$r13_sd_id" "$r13_cfg_mode" "$r13_cfg_quick" || return 1
    printf 'OK=1\nDEFAULT=%s\n' "$r13_sd_id"
}
# r13_scene_quick_set：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_scene_quick_set(){
    r13_sq_ids= r13_sq_n=0
    r13_scene_cfg_read
    if [ "$#" = 1 ] && [ "$1" = - ];then
        r13_save_hist scene-quick
        r13_scene_cfg_write "$r13_cfg_default" "$r13_cfg_mode" - || return 1
        printf 'OK=1\nQUICK=-\n'; return 0
    fi
    [ "$#" -ge 1 ] || return 2
    for r13_sq_id in "$@";do
        r13_id "$r13_sq_id" || return 2
        [ -n "$(r13_get_row preset "$r13_sq_id" 2>/dev/null)" ] || return 2
        r13_sq_n=$((r13_sq_n+1)); [ "$r13_sq_n" -le 8 ] || return 2
        case ",$r13_sq_ids," in *",$r13_sq_id,"*) continue;; esac
        r13_sq_ids="${r13_sq_ids:+$r13_sq_ids,}$r13_sq_id"
    done
    [ -n "$r13_sq_ids" ] || return 2
    r13_save_hist scene-quick
    r13_scene_cfg_write "$r13_cfg_default" "$r13_cfg_mode" "$r13_sq_ids" || return 1
    printf 'OK=1\nQUICK=%s\n' "$r13_sq_ids"
}
# r13_scene_quick_apply：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_scene_quick_apply(){
    r13_sqa=$1
    r13_id "$r13_sqa" || return 2
    [ -n "$(r13_get_row preset "$r13_sqa" 2>/dev/null)" ] || return 2
    r13_scene_cfg_read
    r13_save_hist scene-quick-apply
    (umask 077; printf '%s\n' "$r13_sqa" > "$STATE_DIR/scene13.active.$$" && mv -f "$STATE_DIR/scene13.active.$$" "$STATE_DIR/scene13.active") || return 1
    r13_scene_cfg_write "$r13_cfg_default" manual "$r13_cfg_quick" || return 1
    printf 'OK=1\nACTIVE=%s\nMODE=manual\n' "$r13_sqa"
}
# r13_scene_auto_mode：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_scene_auto_mode(){
    r13_sam=$1
    r13_scene_cfg_read
    if [ "$r13_sam" = auto ];then
        r13_save_hist scene-auto-mode
        rm -f "$STATE_DIR/scene13.active"
        r13_scene_cfg_write "$r13_cfg_default" auto "$r13_cfg_quick" || return 1
        printf 'OK=1\nMODE=auto\nACTIVE=auto\n'; return 0
    fi
    r13_id "$r13_sam" || return 2
    [ -n "$(r13_get_row preset "$r13_sam" 2>/dev/null)" ] || return 2
    r13_save_hist scene-auto-mode
    (umask 077; printf '%s\n' "$r13_sam" > "$STATE_DIR/scene13.active.$$" && mv -f "$STATE_DIR/scene13.active.$$" "$STATE_DIR/scene13.active") || return 1
    r13_scene_cfg_write "$r13_cfg_default" manual "$r13_cfg_quick" || return 1
    printf 'OK=1\nMODE=manual\nACTIVE=%s\n' "$r13_sam"
}
# r13_scene_auto_set：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_scene_auto_set(){
    r13_sas_id=$1 r13_sas_cond=$2
    r13_id "$r13_sas_id" || return 2
    r13_cond_valid "$r13_sas_cond" || return 2
    [ -n "$(r13_get_row preset "$r13_sas_id" 2>/dev/null)" ] || return 2
    r13_save_hist scene-auto-set
    r13_rule_set_field preset "$r13_sas_id" 8 "$r13_sas_cond" || return 1
    printf 'OK=1\nID=%s\nCOND=%s\n' "$r13_sas_id" "$r13_sas_cond"
}
# r13_scene_center_get：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_scene_center_get(){
    r13_scene_cfg_read
    r13_sc_active=$(r13_scene_active)
    r13_sc_ids=
    printf 'DEFAULT=%s\nACTIVE=%s\nMODE=%s\nQUICK=%s\n' "$r13_cfg_default" "$r13_sc_active" "$r13_cfg_mode" "$r13_cfg_quick"
    if [ -s "$R13_PRESETS" ];then
        while IFS= read -r r13_sc_line || [ -n "$r13_sc_line" ];do
            case "$r13_sc_line" in ''|\#*)continue;;esac
            IFS=' ' read -r r13_sc_id r13_sc_en r13_sc_days r13_sc_start r13_sc_end r13_sc_chan r13_sc_low r13_sc_cond r13_sc_nb r13_sc_tb r13_sc_order <<R13EOF
$r13_sc_line
R13EOF
            r13_preset_row_valid "$r13_sc_id" "$r13_sc_en" "$r13_sc_days" "$r13_sc_start" "$r13_sc_end" "$r13_sc_chan" "$r13_sc_low" "$r13_sc_cond" "$r13_sc_nb" "$r13_sc_tb" "$r13_sc_order" || continue
            r13_sc_ids="${r13_sc_ids:+$r13_sc_ids,}$r13_sc_id"
            r13_sc_name=$(r13_dec "$r13_sc_nb" | tr '\r\n' '  ')
            r13_sc_note=$(r13_dec "$r13_sc_tb" | tr '\r\n' '  ')
            r13_sc_act=restrict; [ "$r13_sc_chan" = allow ] && r13_sc_act=allow
            printf 'SCENE=%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s|%s\n' "$r13_sc_id" "$r13_sc_en" "$r13_sc_days" "$r13_sc_start" "$r13_sc_end" "$r13_sc_chan" "$r13_sc_low" "$r13_sc_cond" "$r13_sc_act" "$r13_sc_order" "$r13_sc_nb" "$r13_sc_name" "$r13_sc_note"
        done < "$R13_PRESETS"
    fi
    printf 'PRESETS=%s\n' "${r13_sc_ids:-none}"
}
# r13_scene_export：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
r13_scene_export(){
    r13_scene_cfg_read
    printf 'SCENE13=1\n'
    printf 'DEFAULT=%s\n' "$r13_cfg_default"
    printf 'MODE=%s\n' "$r13_cfg_mode"
    printf 'QUICK=%s\n' "$r13_cfg_quick"
    if [ -s "$R13_PRESETS" ];then awk 'NF==11{print "PRESET " $0}' "$R13_PRESETS";fi
}
# r13_scene_export_b64：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
r13_scene_export_b64(){
    r13_se_txt=$(r13_scene_export)
    r13_se_b64=$(printf '%s\n' "$r13_se_txt" | base64 2>/dev/null | tr -d '\r\n')
    [ -n "$r13_se_b64" ] || return 1
    printf 'DATA=%s\n' "$r13_se_b64"
}
# r13_scene_import_b64：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_scene_import_b64(){
    set -f
    r13_si_b64=$1 r13_si_mode=${2:-merge}
    case "$r13_si_mode" in merge|replace);;*) return 2;;esac
    case "$r13_si_b64" in ''|*[!A-Za-z0-9+/=]*) return 2;;esac
    [ "${#r13_si_b64}" -le 48000 ] || return 2
    r13_si_txt=$(r13_dec "$r13_si_b64")
    r13_si_tf="$STATE_DIR/.r13import.$$"
    printf '%s\n' "$r13_si_txt" > "$r13_si_tf" || return 1
    r13_si_bad=0 r13_si_hdr=0 r13_si_def=- r13_si_cfgmode=auto r13_si_quick=-
    r13_si_rows= r13_si_ids= r13_si_count=0
    while IFS= read -r r13_si_line;do
        case "$r13_si_line" in *"$CR"*) r13_si_line=${r13_si_line%"$CR"};; esac
        case "$r13_si_line" in
            ''|SCENE13=1)
                [ "$r13_si_line" = SCENE13=1 ] && r13_si_hdr=1;;
            DEFAULT=*) r13_si_def=${r13_si_line#DEFAULT=};;
            MODE=*) r13_si_cfgmode=${r13_si_line#MODE=};;
            QUICK=*) r13_si_quick=${r13_si_line#QUICK=};;
            PRESET\ *)
                r13_si_row=${r13_si_line#PRESET }
                IFS=' ' read -r r13_q1 r13_q2 r13_q3 r13_q4 r13_q5 r13_q6 r13_q7 r13_q8 r13_q9 r13_q10 r13_q11 <<R13EOF
$r13_si_row
R13EOF
                r13_preset_row_valid "$r13_q1" "$r13_q2" "$r13_q3" "$r13_q4" "$r13_q5" "$r13_q6" "$r13_q7" "$r13_q8" "$r13_q9" "$r13_q10" "$r13_q11" || { r13_si_bad=1; continue; }
                case ",$r13_si_ids," in *",$r13_q1,"*) r13_si_bad=1; continue;; esac
                r13_si_ids="${r13_si_ids:+$r13_si_ids,}$r13_q1"
                if [ -z "$r13_si_rows" ];then r13_si_rows=$r13_si_row;else r13_si_rows="${r13_si_rows}
${r13_si_row}";fi
                r13_si_count=$((r13_si_count+1)); [ "$r13_si_count" -le 32 ] || r13_si_bad=1
                ;;
            *) r13_si_bad=1;;
        esac
    done < "$r13_si_tf"
    rm -f "$r13_si_tf"
    [ "$r13_si_hdr" = 1 ] || return 2
    [ "$r13_si_bad" = 0 ] || return 2
    case "$r13_si_cfgmode" in auto|manual);;*) return 2;;esac
    if [ "$r13_si_def" != - ];then
        case ",$r13_si_ids," in *",$r13_si_def,"*) ;; *) return 2;; esac
    fi
    if [ -n "$r13_si_quick" ] && [ "$r13_si_quick" != - ];then
        r13_si_ql=$r13_si_quick
        while [ -n "$r13_si_ql" ];do
            r13_si_q=${r13_si_ql%%,*}
            [ "$r13_si_ql" = "$r13_si_q" ] && r13_si_ql= || r13_si_ql=${r13_si_ql#*,}
            r13_id "$r13_si_q" || return 2
            case ",$r13_si_ids," in *",$r13_si_q,"*) ;; *) return 2;; esac
        done
    else r13_si_quick=-; fi
    r13_save_hist "scene-import-$r13_si_mode"
    r13_si_tmp="$R13_PRESETS.$$"
    : > "$r13_si_tmp" || return 1
    if [ "$r13_si_mode" = merge ] && [ -s "$R13_PRESETS" ];then
        while IFS= read -r r13_si_old || [ -n "$r13_si_old" ];do
            r13_si_oid=${r13_si_old%% *}
            case ",$r13_si_ids," in *",$r13_si_oid,"*) continue;; esac
            printf '%s\n' "$r13_si_old" >> "$r13_si_tmp"
        done < "$R13_PRESETS"
    fi
    if [ -n "$r13_si_rows" ];then printf '%s\n' "$r13_si_rows" >> "$r13_si_tmp";fi
    mv -f "$r13_si_tmp" "$R13_PRESETS" || { rm -f "$r13_si_tmp"; return 1; }
    r13_scene_cfg_write "$r13_si_def" "$r13_si_cfgmode" "$r13_si_quick" || return 1
    printf 'OK=1\nIMPORTED=%s\nSKIPPED=0\n' "$r13_si_count"
}
# r13_scene_duplicate：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_scene_duplicate(){
    r13_dup= r13_sim= r13_prev_rows=
    if [ -s "$R13_PRESETS" ];then
        while IFS= read -r r13_dl || [ -n "$r13_dl" ];do
            case "$r13_dl" in ''|\#*)continue;;esac
            IFS=' ' read -r r13_did r13_den r13_ddys r13_dst r13_det r13_dch r13_dlo r13_dco r13_dnb r13_dtb r13_dor <<R13EOF
$r13_dl
R13EOF
            r13_preset_row_valid "$r13_did" "$r13_den" "$r13_ddys" "$r13_dst" "$r13_det" "$r13_dch" "$r13_dlo" "$r13_dco" "$r13_dnb" "$r13_dtb" "$r13_dor" || continue
            r13_prev=$r13_prev_rows
            while [ -n "$r13_prev" ];do
                r13_pp=${r13_prev%%;*}
                [ "$r13_prev" = "$r13_pp" ] && r13_prev= || r13_prev=${r13_prev#*;}
                r13_pid2=${r13_pp%%|*}; r13_pr=${r13_pp#*|}
                r13_pd2=${r13_pr%%|*}; r13_pr=${r13_pr#*|}; r13_pst2=${r13_pr%%|*}; r13_pr=${r13_pr#*|}
                r13_pet2=${r13_pr%%|*}; r13_pr=${r13_pr#*|}; r13_pch2=${r13_pr%%|*}; r13_pr=${r13_pr#*|}
                r13_plo2=${r13_pr%%|*}; r13_pr=${r13_pr#*|}; r13_pco2=${r13_pr%%|*}
                if [ "$r13_pd2|$r13_pst2|$r13_pet2|$r13_pch2|$r13_plo2|$r13_pco2" = "$r13_ddys|$r13_dst|$r13_det|$r13_dch|$r13_dlo|$r13_dco" ];then
                    r13_dup="${r13_dup:+$r13_dup;}$r13_pid2:$r13_did"
                elif [ "$r13_pd2|$r13_pst2|$r13_pet2|$r13_pch2" = "$r13_ddys|$r13_dst|$r13_det|$r13_dch" ];then
                    r13_sim="${r13_sim:+$r13_sim;}$r13_pid2:$r13_did"
                fi
            done
            r13_prev_rows="${r13_prev_rows:+$r13_prev_rows;}${r13_did}|${r13_ddys}|${r13_dst}|${r13_det}|${r13_dch}|${r13_dlo}|${r13_dco}"
        done < "$R13_PRESETS"
    fi
    r13_dc=0
    [ -n "$r13_dup" ] && r13_dc=$(printf '%s' "$r13_dup" | awk -F';' '{print NF}')
    printf 'DUPLICATE=%s\nSIMILAR=%s\nCOUNT=%s\n' "${r13_dup:-none}" "${r13_sim:-none}" "$r13_dc"
}

# ---------- chain commands ----------
# r13_chain_get：动作链按规则顺序处理。先看触发事件，再看启用条件和是否需要停止后续动作。
r13_chain_get(){
    r13_cg_id=$1
    r13_cg_row=$(r13_get_row chain "$r13_cg_id" 2>/dev/null) || return 2
    [ -n "$r13_cg_row" ] || return 2
    IFS=' ' read -r r13_cg_id r13_cg_trig r13_cg_en r13_cg_gap r13_cg_once r13_cg_cond r13_cg_act r13_cg_opts r13_cg_nb r13_cg_tb r13_cg_order r13_cg_hits r13_cg_from r13_cg_until <<R13EOF
$r13_cg_row
R13EOF
    r13_cg_name=$(r13_dec "$r13_cg_nb" | tr '\r\n' '  ')
    r13_cg_note=$(r13_dec "$r13_cg_tb" | tr '\r\n' '  ')
    printf 'ID=%s\nTRIG=%s\nENABLED=%s\nGAP=%s\nONCE=%s\nCOND=%s\nACTIONS=%s\nOPTS=%s\nNAME=%s\nNOTE=%s\nORDER=%s\nHITS=%s\nFROM=%s\nUNTIL=%s\nNAME_B64=%s\nNOTE_B64=%s\n' \
        "$r13_cg_id" "$r13_cg_trig" "$r13_cg_en" "$r13_cg_gap" "$r13_cg_once" "$r13_cg_cond" "$r13_cg_act" "$r13_cg_opts" "$r13_cg_name" "$r13_cg_note" "$r13_cg_order" "$r13_cg_hits" "$r13_cg_from" "$r13_cg_until" "$r13_cg_nb" "$r13_cg_tb"
}
# r13_trigger_event_valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_trigger_event_valid(){ case "$1" in plug|unplug|blocked|corrected|failed|expired|developer|radio|timer|interval|schedule|manual|scene*) return 0;;esac; return 1; }
# r13_chain_test：动作链按规则顺序处理。先看触发事件，再看启用条件和是否需要停止后续动作。
r13_chain_test(){
    r13_ct_ev=$1
    r13_trigger_event_valid "$r13_ct_ev" || return 2
    if [ -n "${2:-}" ];then r13_date_valid "$2" || return 2; fi
    if [ -n "${3:-}" ];then r13_hm "$3" || return 2; fi
    r13_ct_out=$(chain13_trigger "$r13_ct_ev" test 2>/dev/null) || :
    r13_ct_match=$(printf '%s\n' "$r13_ct_out" | awk -F= '/^MATCH13=/{printf "%s%s",(n++?",":""),$2}')
    r13_ct_acts=$(printf '%s\n' "$r13_ct_out" | awk -F= '/^ACTIONS13=/{printf "%s%s",(n++?";":""),$2}')
    r13_ct_retry=
    r13_ct_ml=$r13_ct_match
    while [ -n "$r13_ct_ml" ];do
        r13_ct_id=${r13_ct_ml%%,*}
        [ "$r13_ct_ml" = "$r13_ct_id" ] && r13_ct_ml= || r13_ct_ml=${r13_ct_ml#*,}
        [ -n "$r13_ct_id" ] || continue
        r13_ct_row=$(r13_get_row chain "$r13_ct_id" 2>/dev/null) || continue
        IFS=' ' read -r r13_t1 r13_t2 r13_t3 r13_t4 r13_t5 r13_t6 r13_t7 r13_t8 r13_t9 r13_t10 r13_t11 r13_t12 r13_t13 r13_t14 <<R13EOF
$r13_ct_row
R13EOF
        r13_ct_rn=$(r13_opt "$r13_t8" retry 0); r13_ct_rb=$(r13_opt "$r13_t8" backoff 10)
        if [ "$r13_ct_rn" -gt 0 ];then r13_ct_retry="${r13_ct_retry:+$r13_ct_retry;}${r13_ct_id}:${r13_ct_rn}x${r13_ct_rb}";fi
    done
    printf 'EVENT=%s\nMATCH=%s\nACTIONS=%s\nRETRY=%s\nVALID=1\n' "$r13_ct_ev" "${r13_ct_match:-none}" "${r13_ct_acts:-none}" "${r13_ct_retry:-none}"
}
r13_prog_refs(){ (
    set -f
    r13_pr_pr=$1
    while [ -n "$r13_pr_pr" ];do
        r13_pr_it=${r13_pr_pr%%_*}
        case "$r13_pr_it" in
            if*.*.*)
                r13_pr_rest=${r13_pr_it#if}; r13_pr_bb=${r13_pr_rest#*.}
                r13_pr_seq="${r13_pr_bb%%.*} ${r13_pr_bb#*.}"
                for r13_pr_sub in $(printf '%s' "$r13_pr_seq" | tr '+' ' ');do
                    case "$r13_pr_sub" in chain:*) printf '%s\n' "${r13_pr_sub#chain:}";; esac
                done;;
            chain:*) printf '%s\n' "${r13_pr_it#chain:}";;
        esac
        [ "$r13_pr_pr" = "$r13_pr_it" ] && break
        r13_pr_pr=${r13_pr_pr#*_}
    done
); }
r13_find_loop(){ # start "a>b c>d"
    r13_fl_cur=$1 r13_fl_edges=$2
    r13_fl_path=":$1:" r13_fl_n=0
    while [ "$r13_fl_n" -lt 30 ];do
        r13_fl_n=$((r13_fl_n+1)); r13_fl_next=
        for r13_fl_e in $r13_fl_edges;do
            case "$r13_fl_e" in "$r13_fl_cur>"*) r13_fl_next=${r13_fl_e#*>}; break;; esac
        done
        [ -n "$r13_fl_next" ] || return 1
        case "$r13_fl_path" in *":$r13_fl_next:"*) printf '%s%s' "$r13_fl_path" "$r13_fl_next"; return 0;; esac
        r13_fl_path="$r13_fl_path$r13_fl_next:"
        r13_fl_cur=$r13_fl_next
    done
    return 1
}
# r13_chain_check：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_chain_check(){
    set -f
    r13_cc_err= r13_cc_loops= r13_cc_conf= r13_cc_edges= r13_cc_ids= r13_cc_count=0 r13_cc_seen=
    if [ -s "$DATA_DIR/chains.v1" ];then
        while IFS= read -r r13_cc_line || [ -n "$r13_cc_line" ];do
            case "$r13_cc_line" in ''|\#*)continue;;esac
            IFS=' ' read -r r13_x1 r13_x2 r13_x3 r13_x4 r13_x5 r13_x6 r13_x7 r13_x8 r13_x9 r13_x10 r13_x11 r13_x12 r13_x13 r13_x14 <<R13EOF
$r13_cc_line
R13EOF
            if [ -z "$r13_x14" ] && [ -n "$r13_x5" ] && [ -z "$r13_x6" ];then
                r13_cc_count=$((r13_cc_count+1))
                chain_valid "$r13_x1" "$r13_x2" "$r13_x3" "$r13_x4" "$r13_x5" || r13_cc_err="${r13_cc_err:+$r13_cc_err,}legacy$r13_cc_count:invalid"
                continue
            fi
            r13_cc_count=$((r13_cc_count+1))
            if ! r13_chain_row_valid "$r13_x1" "$r13_x2" "$r13_x3" "$r13_x4" "$r13_x5" "$r13_x6" "$r13_x7" "$r13_x8" "$r13_x9" "$r13_x10" "$r13_x11" "$r13_x12" "$r13_x13" "$r13_x14";then
                r13_cc_err="${r13_cc_err:+$r13_cc_err,}row$r13_cc_count:invalid"; continue
            fi
            case ":$r13_cc_ids:" in *":$r13_x1:"*) r13_cc_err="${r13_cc_err:+$r13_cc_err,}$r13_x1:duplicate";; esac
            r13_cc_ids="${r13_cc_ids:+$r13_cc_ids:}$r13_x1"
            for r13_cc_ref in $(r13_prog_refs "$r13_x7");do
                r13_cc_edges="${r13_cc_edges:+$r13_cc_edges }$r13_x1>$r13_cc_ref"
            done
            if [ "$r13_x3" = 1 ];then
                r13_cc_key="$r13_x2|$r13_x6"
                r13_cc_prev=
                r13_cc_seen_copy=$r13_cc_seen
                r13_cc_pick=
                # keep simple keyed list: key=id^actions
                r13_cc_found=0
                r13_cc_new=
                for r13_cc_ent in $r13_cc_seen;do
                    r13_cc_ek=${r13_cc_ent%%::*}
                    r13_cc_ev=${r13_cc_ent#*::}
                    r13_cc_eid=${r13_cc_ev%%^*}; r13_cc_eact=${r13_cc_ev#*^}
                    if [ "$r13_cc_ek" = "$r13_cc_key" ];then
                        r13_cc_found=1
                        if [ "$r13_cc_eact" != "$r13_x7" ];then r13_cc_conf="${r13_cc_conf:+$r13_cc_conf;}$r13_cc_eid:$r13_x1";fi
                    else r13_cc_new="${r13_cc_new:+$r13_cc_new }$r13_cc_ent";fi
                done
                r13_cc_new="${r13_cc_new:+$r13_cc_new }$r13_cc_key::$r13_x1^$r13_x7"
                r13_cc_seen=$r13_cc_new
            fi
        done < "$DATA_DIR/chains.v1"
    fi
    # missing refs
    for r13_cc_e in $r13_cc_edges;do
        r13_cc_t=${r13_cc_e#*>}
        case ":$r13_cc_ids:" in *":$r13_cc_t:"*) ;; *) r13_cc_err="${r13_cc_err:+$r13_cc_err,}$r13_cc_e:missing";; esac
    done
    # schedule chain references
    if [ -s "$R13_SCHED" ];then
        while IFS= read -r r13_cc_line || [ -n "$r13_cc_line" ];do
            case "$r13_cc_line" in ''|\#*)continue;;esac
            IFS=' ' read -r r13_s1 r13_s2 r13_s3 r13_s4 r13_s5 r13_s6 r13_s7 r13_s8 r13_s9 r13_s10 <<R13EOF
$r13_cc_line
R13EOF
            r13_sched_row_valid "$r13_s1" "$r13_s2" "$r13_s3" "$r13_s4" "$r13_s5" "$r13_s6" "$r13_s7" "$r13_s8" "$r13_s9" "$r13_s10" || continue
            case "$r13_s6" in chain:*)
                r13_cc_t=${r13_s6#chain:}
                case ":$r13_cc_ids:" in *":$r13_cc_t:"*) ;; *) r13_cc_err="${r13_cc_err:+$r13_cc_err,}sched:$r13_s1:missing_chain";; esac;;
            esac
        done < "$R13_SCHED"
    fi
    # loops
    for r13_cc_id in $(printf '%s' "$r13_cc_ids" | tr ':' ' ');do
        r13_cc_lp=$(r13_find_loop "$r13_cc_id" "$r13_cc_edges") && r13_cc_loops="${r13_cc_loops:+$r13_cc_loops;}${r13_cc_lp}"
    done
    r13_cc_valid=1; [ -n "$r13_cc_err$r13_cc_loops" ] && r13_cc_valid=0
    printf 'VALID=%s\nCOUNT=%s\nERRORS=%s\nLOOPS=%s\nCONFLICTS=%s\n' "$r13_cc_valid" "$r13_cc_count" "${r13_cc_err:-none}" "${r13_cc_loops:-none}" "${r13_cc_conf:-none}"
}

# ---------- schedule commands ----------
r13_weekday_of_date(){
    r13_wd_d=$1
    r13_wd_y=$((r13_wd_d/10000)); r13_wd_m=$(((r13_wd_d/100)%100)); r13_wd_day=$((r13_wd_d%100))
    case "$r13_wd_m" in 1|2) r13_wd_m=$((r13_wd_m+12)); r13_wd_y=$((r13_wd_y-1));; esac
    r13_wd_k=$(( (r13_wd_y + r13_wd_y/4 - r13_wd_y/100 + r13_wd_y/400 + (13*r13_wd_m+8)/5 + r13_wd_day) % 7 ))
    [ "$r13_wd_k" -ge 0 ] || r13_wd_k=$((r13_wd_k+7))
    printf '%s' $(( (r13_wd_k+6)%7+1 ))
}
# r13_sched_test：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_sched_test(){
    r13_st_date=$1 r13_st_hm=$2
    r13_date_valid "$r13_st_date" || return 2
    r13_hm "$r13_st_hm" || return 2
    r13_st_min=$(r13_hm2m "$r13_st_hm")
    r13_st_wd=$(r13_weekday_of_date "$r13_st_date")
    r13_st_day=$(r13_dayclass "$r13_st_date" "$r13_st_wd")
    r13_st_line=$(r13_sched_compute test "$r13_st_wd" "$r13_st_min" "$r13_st_date" 0)
    IFS='|' read -r r13_st_act r13_st_res r13_st_lock r13_st_once r13_st_ov r13_st_rem r13_st_comp <<R13EOF
$r13_st_line
R13EOF
    r13_st_next=
    if [ -s "$R13_SCHED" ];then
        r13_st_n=0
        while IFS= read -r r13_st_row || [ -n "$r13_st_row" ];do
            case "$r13_st_row" in ''|\#*)continue;;esac
            IFS=' ' read -r r13_s1 r13_s2 r13_s3 r13_s4 r13_s5 r13_s6 r13_s7 r13_s8 r13_s9 r13_s10 <<R13EOF
$r13_st_row
R13EOF
            r13_sched_row_valid "$r13_s1" "$r13_s2" "$r13_s3" "$r13_s4" "$r13_s5" "$r13_s6" "$r13_s7" "$r13_s8" "$r13_s9" "$r13_s10" || continue
            [ "$r13_s2" = 1 ] || continue
            r13_st_n=$((r13_st_n+1)); [ "$r13_st_n" -le 16 ] || break
            r13_st_nr=$(r13_sched_next_row "$r13_s1" "$r13_s2" "$r13_s3" "$r13_s4" "$r13_s5" "$r13_s6" "$r13_s7" "$r13_s8" "$r13_s9" "$r13_s10" "$r13_st_date" "$r13_st_wd" "$r13_st_min")
            r13_st_nx=${r13_st_nr%%|*}
            [ "$r13_st_nx" = NONE ] || r13_st_next="${r13_st_next:+$r13_st_next,}$r13_s1:$r13_st_nx"
        done < "$R13_SCHED"
    fi
    printf 'DATE=%s\nWEEKDAY=%s\nMINUTE=%s\nDAY=%s\nACTIVE=%s\nRESTRICT=%s\nLOCK=%s\nONCE=%s\nOVERLAP=%s\nCOMP=%s\nNEXT=%s\n' \
        "$r13_st_date" "$r13_st_wd" "$r13_st_min" "$r13_st_day" "${r13_st_act:-none}" "${r13_st_res:-none}" "${r13_st_lock:-0}" "${r13_st_once:-none}" "${r13_st_ov:-none}" "${r13_st_comp:-0}" "${r13_st_next:-none}"
}
# r13_sched_next_cmd：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_sched_next_cmd(){
    r13_sn_id=$1
    r13_sn_row=$(r13_get_row sched "$r13_sn_id" 2>/dev/null) || return 2
    [ -n "$r13_sn_row" ] || return 2
    IFS=' ' read -r r13_s1 r13_s2 r13_s3 r13_s4 r13_s5 r13_s6 r13_s7 r13_s8 r13_s9 r13_s10 <<R13EOF
$r13_sn_row
R13EOF
    r13_sn_date=${2:-$(date +%Y%m%d)}; r13_sn_minw=${3:-$(date +%H:%M)}
    r13_date_valid "$r13_sn_date" || return 2
    r13_hm "$r13_sn_minw" || return 2
    [ "$r13_s2" = 1 ] || { printf 'NEXT=NONE\nNEXT_IN=unknown\nSKIP=%s\nSHIFT=%s\n' "$(r13_sched_skipn "$r13_sn_id")" "$(r13_sched_shift "$r13_sn_id")"; return 0; }
    r13_sn_wd=$(r13_weekday_of_date "$r13_sn_date")
    r13_sn_min=$(r13_hm2m "$r13_sn_minw")
    r13_sn_res=$(r13_sched_next_row "$r13_s1" "$r13_s2" "$r13_s3" "$r13_s4" "$r13_s5" "$r13_s6" "$r13_s7" "$r13_s8" "$r13_s9" "$r13_s10" "$r13_sn_date" "$r13_sn_wd" "$r13_sn_min")
    IFS='|' read -r r13_sn_next r13_sn_in r13_sn_skip r13_sn_shift <<R13EOF
$r13_sn_res
R13EOF
    printf 'NEXT=%s\nNEXT_IN=%s\nSKIP=%s\nSHIFT=%s\n' "$r13_sn_next" "$r13_sn_in" "$r13_sn_skip" "$r13_sn_shift"
}
# r13_sched_skip_cmd：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_sched_skip_cmd(){
    r13_sk_id=$1 r13_sk_n=${2:-1}
    r13_id "$r13_sk_id" || return 2
    [ -n "$(r13_get_row sched "$r13_sk_id" 2>/dev/null)" ] || return 2
    r13_uint "$r13_sk_n" && [ "$r13_sk_n" -le 71 ] || return 2
    (umask 077; printf '%s\n' "$r13_sk_n" > "$STATE_DIR/sched13.skip.$r13_sk_id.$$" && mv -f "$STATE_DIR/sched13.skip.$r13_sk_id.$$" "$STATE_DIR/sched13.skip.$r13_sk_id") || return 1
    printf 'OK=1\nID=%s\nSKIP=%s\n' "$r13_sk_id" "$r13_sk_n"
}
# r13_sched_postpone_cmd：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_sched_postpone_cmd(){
    r13_sp_id=$1 r13_sp_m=$2
    r13_id "$r13_sp_id" || return 2
    [ -n "$(r13_get_row sched "$r13_sp_id" 2>/dev/null)" ] || return 2
    r13_uint "$r13_sp_m" && [ "$r13_sp_m" -ge 1 ] && [ "$r13_sp_m" -le 1440 ] || return 2
    (umask 077; printf '%s\n' "$r13_sp_m" > "$STATE_DIR/sched13.shift.$r13_sp_id.$$" && mv -f "$STATE_DIR/sched13.shift.$r13_sp_id.$$" "$STATE_DIR/sched13.shift.$r13_sp_id") || return 1
    printf 'OK=1\nID=%s\nSHIFT=%s\n' "$r13_sp_id" "$r13_sp_m"
}
# r13_sched_clear_cmd：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_sched_clear_cmd(){
    r13_sc_id=$1
    r13_id "$r13_sc_id" || return 2
    [ -n "$(r13_get_row sched "$r13_sc_id" 2>/dev/null)" ] || return 2
    rm -f "$STATE_DIR/sched13.skip.$r13_sc_id" "$STATE_DIR/sched13.shift.$r13_sc_id" "$STATE_DIR/sched13.last.$r13_sc_id" "$STATE_DIR/sched13.skipped.$r13_sc_id"
    printf 'OK=1\nID=%s\n' "$r13_sc_id"
}
# r13_calendar_set：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_calendar_set(){
    set -f
    [ "$#" -le 128 ] || return 2
    r13_ca_tmp="$R13_CAL.$$"
    : > "$r13_ca_tmp" || return 1
    r13_ca_n=0
    for r13_ca_e in "$@";do
        case "$r13_ca_e" in *:rest|*:work|*:skip) ;; *) rm -f "$r13_ca_tmp"; return 2;; esac
        r13_ca_d=${r13_ca_e%%:*}; r13_ca_m=${r13_ca_e#*:}
        r13_date_valid "$r13_ca_d" || { rm -f "$r13_ca_tmp"; return 2; }
        printf '%s %s\n' "$r13_ca_d" "$r13_ca_m" >> "$r13_ca_tmp" || { rm -f "$r13_ca_tmp"; return 1; }
        r13_ca_n=$((r13_ca_n+1))
    done
    r13_save_hist calendar13-set
    mv -f "$r13_ca_tmp" "$R13_CAL" || { rm -f "$r13_ca_tmp"; return 1; }
    notify_suite
    printf 'OK=1\nCOUNT=%s\n' "$r13_ca_n"
}
# r13_calendar_test：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
r13_calendar_test(){
    r13_cat_date=$1
    r13_date_valid "$r13_cat_date" || return 2
    r13_cat_wd=$(r13_weekday_of_date "$r13_cat_date")
    r13_cat_day=$(r13_dayclass "$r13_cat_date" "$r13_cat_wd")
    printf 'DATE=%s\nWEEKDAY=%s\nDAY=%s\n' "$r13_cat_date" "$r13_cat_wd" "$r13_cat_day"
}
r13_catchup_set(){
    case "$#" in
        1)
            r13_cb_m=$1; r13_uint "$r13_cb_m" && [ "$r13_cb_m" -le 120 ] || return 2
            if [ "$r13_cb_m" = 0 ];then r13_cb_e=0;else r13_cb_e=1;fi;;
        2)
            r13_cb_e=$1 r13_cb_m=$2
            case "$r13_cb_e" in 0|1);;*)return 2;;esac
            r13_uint "$r13_cb_m" && [ "$r13_cb_m" -le 120 ] || return 2;;
        *) return 2;;
    esac
    r13_save_hist catchup-set
    suite_write "$DATA_DIR/catchup.v1" "$r13_cb_e" "$r13_cb_m" >/dev/null || return 1
    printf 'OK=1\nENABLED=%s\nMAX=%s\n' "$r13_cb_e" "$r13_cb_m"
}

# ---------- templates ----------
r13_template_list(){
    printf 'TEMPLATES=chain.plug_log,chain.block_alert,chain.fail_lock,chain.unplug_wifi,sched.workday,sched.night,sched.weekend,sched.once_maintenance,scene.daily,scene.security,scene.dev,scene.maintenance,scene.charging,scene.transfer,scene.wireless_dev,scene.away,scene.night,scene.low_charge,scene.compat,scene.eco,scene.manual,scene.trouble\n'
}
r13_template_apply(){
    r13_ta_tpl=$1 r13_ta_id=${2:-} r13_ta_nm=${3:-}
    case "$r13_ta_tpl" in
        scene.*)
            r13_ta_out=$(r13_preset_template_apply "${r13_ta_tpl#scene.}" "$r13_ta_id" "$r13_ta_nm") || return 2
            r13_ta_got=$(printf '%s\n' "$r13_ta_out" | sed -n 's/^ID=//p')
            printf 'OK=1\nKIND=preset\nID=%s\nTEMPLATE=%s\n' "$r13_ta_got" "$r13_ta_tpl"; return 0;;
        chain.*)
            [ -n "$r13_ta_id" ] || r13_ta_id=$(r13_newid c)
            case "$r13_ta_tpl" in
                chain.plug_log) r13_ta_out=$(r13_cmd_chain_set "id=$r13_ta_id" trig=plug gap=60 once=plug actions=log opts=-) || return 2;;
                chain.block_alert) r13_ta_out=$(r13_cmd_chain_set "id=$r13_ta_id" trig=blocked gap=60 once=plug actions=alert_snapshot opts=-) || return 2;;
                chain.fail_lock) r13_ta_out=$(r13_cmd_chain_set "id=$r13_ta_id" trig=failed gap=300 once=plug actions=alert_lock opts=retry:2,backoff:10,maxdelay:120) || return 2;;
                chain.unplug_wifi) r13_ta_out=$(r13_cmd_chain_set "id=$r13_ta_id" trig=unplug gap=60 once=plug actions=wifi_log opts=-) || return 2;;
                *) return 2;;
            esac
            [ -z "$r13_ta_nm" ] || r13_cmd_chain_set "id=$r13_ta_id" "name=$r13_ta_nm" >/dev/null || return 2
            printf 'OK=1\nKIND=chain\nID=%s\nTEMPLATE=%s\n' "$r13_ta_id" "$r13_ta_tpl"; return 0;;
        sched.*)
            [ -n "$r13_ta_id" ] || r13_ta_id=$(r13_newid s)
            case "$r13_ta_tpl" in
                sched.workday) r13_ta_out=$(r13_cmd_sched_set "id=$r13_ta_id" enabled=1 kind=weekly windows=W:09:00-18:00 except=- action=both safe=1) || return 2;;
                sched.night) r13_ta_out=$(r13_cmd_sched_set "id=$r13_ta_id" enabled=1 kind=weekly windows=1234567:22:00-07:00 except=- action=both safe=1) || return 2;;
                sched.weekend) r13_ta_out=$(r13_cmd_sched_set "id=$r13_ta_id" enabled=1 kind=weekly windows=R:00:00-00:00 except=- action=both safe=1) || return 2;;
                sched.once_maintenance)
                    r13_ta_d=$(r13_date_add "$(date +%Y%m%d)" 1) || return 1
                    r13_ta_out=$(r13_cmd_sched_set "id=$r13_ta_id" enabled=1 kind=once windows="$r13_ta_d:02:00-04:00" except=- action=both safe=1) || return 2;;
                *) return 2;;
            esac
            [ -z "$r13_ta_nm" ] || r13_cmd_sched_set "id=$r13_ta_id" "name=$r13_ta_nm" >/dev/null || return 2
            printf 'OK=1\nKIND=sched\nID=%s\nTEMPLATE=%s\n' "$r13_ta_id" "$r13_ta_tpl"; return 0;;
        *) return 2;;
    esac
}

# ---------- sandbox / rule simulator (read only, no system writes) ----------
r13_sandbox13(){ (
    set -f
    sim_usb=0 sim_adb=0 sim_dev=0 sim_wifi=0 sim_locked=0 sim_battery=- sim_temp=- sim_health=- sim_charge=-
    sim_wd= sim_min=0 sim_date= sim_app=x sim_user=- sim_pkg=- sim_link=unknown
    sim_vpn=x sim_cell=x sim_wlan=x sim_hotspot=x sim_flight=0 sim_saver=0 sim_dnd=0
    sim_headset=x sim_game=x sim_cast=x sim_bt=x sim_boot=1 sim_unlocked=1 sim_wireless=x
    sim_writefail=0 sim_listener=up sim_event=
    for r13_sb_kv in "$@";do
        r13_sb_k=${r13_sb_kv%%=*}; r13_sb_v=${r13_sb_kv#*=}
        [ "$r13_sb_k" != "$r13_sb_kv" ] || exit 2
        case "$r13_sb_k" in
            usb) case "$r13_sb_v" in 0|1) sim_usb=$r13_sb_v;; *) exit 2;; esac;;
            adb) case "$r13_sb_v" in 0|1) sim_adb=$r13_sb_v;; *) exit 2;; esac;;
            dev) case "$r13_sb_v" in 0|1) sim_dev=$r13_sb_v;; *) exit 2;; esac;;
            wifi) case "$r13_sb_v" in 0|1) sim_wifi=$r13_sb_v;; *) exit 2;; esac;;
            locked) case "$r13_sb_v" in 0|1) sim_locked=$r13_sb_v;; *) exit 2;; esac;;
            battery) case "$r13_sb_v" in -|0|[1-9]|[1-9][0-9]|100) sim_battery=$r13_sb_v;; *) exit 2;; esac;;
            temp)
                if [ "$r13_sb_v" = - ];then sim_temp=-
                else
                    case "$r13_sb_v" in -*) r13_sb_t=${r13_sb_v#-};; *) r13_sb_t=$r13_sb_v;; esac
                    r13_uint "$r13_sb_t" && [ "$r13_sb_t" -le 150 ] && [ "$r13_sb_v" -ge -40 ] && [ "$r13_sb_v" -le 150 ] || exit 2
                    sim_temp=$r13_sb_v
                fi;;
            health) case "$r13_sb_v" in -|Good|good|GOOD|Overheat|Dead|Cold) sim_health=$r13_sb_v;; *) exit 2;; esac;;
            charge) case "$r13_sb_v" in -|0|1) sim_charge=$r13_sb_v;; *) exit 2;; esac;;
            weekday) case "$r13_sb_v" in [1-7]) sim_wd=$r13_sb_v;; *) exit 2;; esac;;
            minute) r13_uint "$r13_sb_v" && [ "$r13_sb_v" -le 1439 ] || exit 2; sim_min=$r13_sb_v;;
            date) r13_date_valid "$r13_sb_v" || exit 2; sim_date=$r13_sb_v;;
            app) case "$r13_sb_v" in 0|1|x) sim_app=$r13_sb_v;; *) exit 2;; esac;;
            user) case "$r13_sb_v" in -|''|*[!0-9]*) [ "$r13_sb_v" = - ] || exit 2; sim_user=$r13_sb_v;; *) sim_user=$r13_sb_v;; esac;;
            pkg) case "$r13_sb_v" in -|*[!A-Za-z0-9_.]*) [ "$r13_sb_v" = - ] || exit 2; sim_pkg=$r13_sb_v;; *) [ "${#r13_sb_v}" -le 160 ] || exit 2; sim_pkg=$r13_sb_v;; esac;;
            link) case "$r13_sb_v" in data|charger|unknown) sim_link=$r13_sb_v;; *) exit 2;; esac;;
            vpn) case "$r13_sb_v" in 0|1|x) sim_vpn=$r13_sb_v;; *) exit 2;; esac;;
            cell) case "$r13_sb_v" in 0|1|x) sim_cell=$r13_sb_v;; *) exit 2;; esac;;
            wlan) case "$r13_sb_v" in 0|1|x) sim_wlan=$r13_sb_v;; *) exit 2;; esac;;
            hotspot) case "$r13_sb_v" in 0|1|x) sim_hotspot=$r13_sb_v;; *) exit 2;; esac;;
            headset) case "$r13_sb_v" in 0|1|x) sim_headset=$r13_sb_v;; *) exit 2;; esac;;
            game) case "$r13_sb_v" in 0|1|x) sim_game=$r13_sb_v;; *) exit 2;; esac;;
            cast) case "$r13_sb_v" in 0|1|x) sim_cast=$r13_sb_v;; *) exit 2;; esac;;
            bt) case "$r13_sb_v" in 0|1|x) sim_bt=$r13_sb_v;; *) exit 2;; esac;;
            flight) case "$r13_sb_v" in 0|1|x) sim_flight=$r13_sb_v;; *) exit 2;; esac;;
            saver) case "$r13_sb_v" in 0|1|x) sim_saver=$r13_sb_v;; *) exit 2;; esac;;
            dnd) case "$r13_sb_v" in 0|1|x) sim_dnd=$r13_sb_v;; *) exit 2;; esac;;
            boot) case "$r13_sb_v" in 0|1|x) sim_boot=$r13_sb_v;; *) exit 2;; esac;;
            unlocked) case "$r13_sb_v" in 0|1|x) sim_unlocked=$r13_sb_v;; *) exit 2;; esac;;
            wireless) case "$r13_sb_v" in 0|1|x) sim_wireless=$r13_sb_v;; *) exit 2;; esac;;
            writefail) case "$r13_sb_v" in 0|1) sim_writefail=$r13_sb_v;; *) exit 2;; esac;;
            listenerexit) case "$r13_sb_v" in 0|1) [ "$r13_sb_v" = 1 ] && sim_listener=down || sim_listener=up;; *) exit 2;; esac;;
            event) case "$r13_sb_v" in plug|unplug|blocked|corrected|failed|expired|developer|radio|timer|manual|listener_exit) sim_event=$r13_sb_v;; *) exit 2;; esac;;
            *) exit 2;;
        esac
    done
    [ -n "$sim_date" ] || sim_date=20260101
    [ -n "$sim_wd" ] || sim_wd=$(r13_weekday_of_date "$sim_date")
    [ -n "$sim_event" ] || { [ "$sim_usb" = 1 ] && sim_event=plug || sim_event=unplug; }
    [ "$sim_event" = listener_exit ] && sim_listener=down
    sim_gt=-; [ "$sim_temp" = - ] || sim_gt=$((sim_temp*10))
    # temporary sensor tree: never touches real sysfs or settings
    simroot="$STATE_DIR/r13sandbox.$$"
    mkdir -p "$simroot/battery" "$simroot/wireless" 2>/dev/null || exit 1
    trap 'rm -rf "$simroot"' EXIT
    [ "$sim_battery" = - ] || printf '%s\n' "$sim_battery" > "$simroot/battery/capacity"
    [ "$sim_gt" = - ] || printf '%s\n' "$sim_gt" > "$simroot/battery/temp"
    case "$sim_health" in -) ;; *) printf '%s\n' "$sim_health" > "$simroot/battery/health";; esac
    case "$sim_charge" in 1) printf 'Charging\n' > "$simroot/battery/status";; 0) printf 'Discharging\n' > "$simroot/battery/status";; esac
    [ "$sim_wireless" = x ] || printf '%s\n' "$sim_wireless" > "$simroot/wireless/online"
    USB_SYSFS_ROOT="$simroot"
    usb_state(){ printf '%s\n' "$sim_usb"; }
    adb_get(){ printf '%s\n' "$sim_adb"; }
    dev_get(){ printf '%s\n' "$sim_dev"; }
    screen_locked(){ [ "$sim_locked" = 1 ]; }
    foreground_pkg(){ printf '%s\n' "$sim_pkg"; }
    wireless_clear(){ [ "$sim_wireless" != 1 ]; }
    settings_cmd(){
        case "$1" in
            get) case "$3" in
                    adb_enabled) printf '%s\n' "$sim_adb";;
                    development_settings_enabled) printf '1\n';;
                    adb_wifi_enabled) printf '%s\n' "$sim_wifi";;
                    low_power) printf '%s\n' "$sim_saver";;
                    airplane_mode_on) printf '%s\n' "$sim_flight";;
                    zen_mode) printf '%s\n' "$sim_dnd";;
                    *) printf '0\n';;
                 esac;;
            put) [ "$sim_writefail" = 1 ] && return 1
                 case "$3" in adb_enabled) sim_adb=$4;; adb_wifi_enabled) sim_wifi=$4;; esac
                 return 0;;
            *) return 0;;
        esac
    }
    set_adb(){ [ "$sim_writefail" = 1 ] && return 1; sim_adb=$1; return 0; }
    set_dev(){ [ "$sim_writefail" = 1 ] && return 1; sim_dev=$1; return 0; }
    getprop(){ case "$1" in sys.boot_completed) printf '%s\n' "$sim_boot";; sys.user.0.ce_available) printf '%s\n' "$sim_unlocked";; ro.build.version.sdk) printf '34\n';; *) printf '\n';; esac; }
    sense10(){
        case "$1" in
            app) bit=$sim_app;; vpn) bit=$sim_vpn;; cell) bit=$sim_cell;; wlan) bit=$sim_wlan;;
            hotspot) bit=$sim_hotspot;; dev) bit=$sim_dev;; flight) bit=$sim_flight;; saver) bit=$sim_saver;;
            dnd) bit=$sim_dnd;; locked) bit=$sim_locked;; usb) bit=$sim_usb;; adb) bit=$sim_adb;;
            wifi) bit=$sim_wifi;; boot) bit=$sim_boot;; unlocked) bit=$sim_unlocked;;
            headset) bit=$sim_headset;; game) bit=$sim_game;; cast) bit=$sim_cast;; bt) bit=$sim_bt;;
            full) if [ "$sim_battery" = 100 ];then bit=1;elif [ "$sim_battery" = - ];then bit=x;else bit=0;fi;;
            health) case "$sim_health" in -) bit=x;; Good|good|GOOD) bit=1;; *) bit=0;; esac;;
            *) bit=x;;
        esac
        case "$bit" in 0|1) ;; *) bit=x;; esac
    }
    PLUG_ADB_ON=开启 UNPLUG_ADB_OFF=开启 AUTO_SWITCH=开启 LOCK_CLOSE_ADB=关闭 STOP_ADBD=关闭
    ADB_TIMEOUT=0 UNPLUG_DELAY=0 APP_GUARD=关闭 APP_GUARD_MODE=blacklist APP_GUARD_USB_MODE=keep
    guard=0 prev_guard=0 prev_usb=0 prev_lock=0 prev_target8=keep last_auto8=0 manual_on=0
    host_block11=0 host_check11=0 old_block11=0
    fixture11=1 live11=0 timeline12=0 wake_reason=SIM now=3600
    window_left=0 stop_usb=0 stop_wifi=0
    gp=$sim_battery gt=$sim_gt gs=$sim_charge gv=$sim_wireless link=$sim_link
    suite_load
    window_eval "$sim_wd" "$sim_min" "$sim_date"
    sc_user=$sim_user sc_pkg=$sim_pkg sc_power=$sim_battery raw11= clock11=0
    scene_eval "$sim_wd" "$sim_min" "$sim_date"
    usereval10
    group_hit=0 nested_hit=0 delays12=
    combined_check
    # schedules and scene-center presets (test mode: no state writes)
    r13_sb_sline=$(r13_sched_compute test "$sim_wd" "$sim_min" "$sim_date" 0)
    IFS='|' read -r r13_sb_sact r13_sb_sres r13_sb_slock r13_sb_sonce r13_sb_sov r13_sb_srem r13_sb_scomp <<R13EOF
$r13_sb_sline
R13EOF
    r13_sb_pline=$(r13_scene_compute test "$sim_wd" "$sim_min" "$sim_date" "$sim_battery")
    IFS='|' read -r r13_sb_preset r13_sb_pres r13_sb_pmatch r13_sb_pov <<R13EOF
$r13_sb_pline
R13EOF
    r13_sb_bu=0 r13_sb_bw=0
    for r13_sb_r in "$r13_sb_sres" "$r13_sb_pres";do
        case "$r13_sb_r" in usb) r13_sb_bu=1;; wifi) r13_sb_bw=1;; both) r13_sb_bu=1;r13_sb_bw=1;; esac
    done
    [ "$r13_sb_bu" = 1 ] && stop_usb=1
    [ "$r13_sb_bw" = 1 ] && stop_wifi=1
    r13_block_enable=0 sim_block_usb=$r13_sb_bu sim_block_wifi=$r13_sb_bw
    read_rules
    read_env
    session=none until_tick=0
    delay_pending=0 unplug_since=0 plug_since=0 timeout_done=0 context_reason= dark_at= ctx_sig=
    data_only=${data_only:-0}; locked=$sim_locked; target=keep reason=idle due=0
    r13_sb_mm=$((sim_min%60)); r13_sb_hh=$((sim_min/60))
    clock=$(printf '%02d:%02d' "$r13_sb_hh" "$r13_sb_mm")
    decide
    limits_read
    now=3600 usb=$sim_usb manual_on=0 locked=$sim_locked guard=0 target=$target reason=$reason
    release_after=0 exit_delay=${exit_delay:-0} quota_plug= actual_after=$sim_adb verify=ok
    r13_sandbox=1
    limits_decide
    if [ "$sim_usb" = 1 ] || [ "$sim_adb" = 1 ];then
        if suite_restrict;then reason=$limit_reason;target=0;due=0;fi
    fi
    # action chains: evaluate match and retry plan without execution
    r13_sb_cout=$(chain13_trigger "$sim_event" test 2>/dev/null) || :
    r13_sb_cmatch=$(printf '%s\n' "$r13_sb_cout" | awk -F= '/^MATCH13=/{printf "%s%s",(n++?",":""),$2}')
    r13_sb_cretry=
    r13_sb_ml=$r13_sb_cmatch
    while [ -n "$r13_sb_ml" ];do
        r13_sb_cid=${r13_sb_ml%%,*}
        [ "$r13_sb_ml" = "$r13_sb_cid" ] && r13_sb_ml= || r13_sb_ml=${r13_sb_ml#*,}
        [ -n "$r13_sb_cid" ] || continue
        r13_sb_crow=$(r13_get_row chain "$r13_sb_cid" 2>/dev/null) || continue
        IFS=' ' read -r r13_t1 r13_t2 r13_t3 r13_t4 r13_t5 r13_t6 r13_t7 r13_t8 r13_t9 r13_t10 r13_t11 r13_t12 r13_t13 r13_t14 <<R13EOF
$r13_sb_crow
R13EOF
        r13_sb_crn=$(r13_opt "$r13_t8" retry 0); r13_sb_crb=$(r13_opt "$r13_t8" backoff 10)
        [ "$r13_sb_crn" -gt 0 ] && r13_sb_cretry="${r13_sb_cretry:+$r13_sb_cretry;}${r13_sb_cid}:${r13_sb_crn}x${r13_sb_crb}"
    done
    r13_sb_w=ok; [ "$sim_writefail" = 1 ] && r13_sb_w=fail
    printf 'EVENT=%s\nUSB_STOP=%s\nWIFI_STOP=%s\nTARGET=%s\nREASON=%s\nWINDOW=%s/%s\nSCENE=%s\nUSER=%s\nGROUP=%s\nNESTED=%s\nSCHED=%s\nSCHED_RESTRICT=%s\nSCHED_LOCK=%s\nPRESET=%s\nPRESET_RESTRICT=%s\nPRESET_MATCH=%s\nCHAIN_MATCH=%s\nCHAIN_RETRY=%s\nWRITE=%s\nLISTENER=%s\nSYSTEM_WRITES=0\n' \
        "$sim_event" "$stop_usb" "$stop_wifi" "$target" "${reason:-idle}" "${match_usb:-0}" "${match_wifi:-0}" "${scene_hits:-none}" "${user_hit10:-0}" "${group_hit:-0}" "${nested_hit:-0}" "${r13_sb_sact:-none}" "${r13_sb_sres:-none}" "${r13_sb_slock:-0}" "${r13_sb_preset:-none}" "${r13_sb_pres:-none}" "${r13_sb_pmatch:-none}" "${r13_sb_cmatch:-none}" "${r13_sb_cretry:-none}" "$r13_sb_w" "$sim_listener"
); }
r13_sandbox_compare(){
    r13_scf_a= r13_scf_b= r13_scf_split=0
    for r13_scf_arg in "$@";do
        if [ "$r13_scf_arg" = -- ];then r13_scf_split=1;continue;fi
        if [ "$r13_scf_split" = 0 ];then
            r13_scf_a="${r13_scf_a}${r13_scf_a:+|}${r13_scf_arg}"
        else
            r13_scf_b="${r13_scf_b}${r13_scf_b:+|}${r13_scf_arg}"
        fi
    done
    [ -n "$r13_scf_a" ] || return 2
    r13_scf_fa="$STATE_DIR/.r13cmp.$$.a" r13_scf_fb="$STATE_DIR/.r13cmp.$$.b"
    trap 'rm -f "$r13_scf_fa" "$r13_scf_fb"' EXIT
    : > "$r13_scf_fa"; : > "$r13_scf_fb"
    r13_scf_oldifs=$IFS
    IFS='|'; set -- $r13_scf_a; IFS=$r13_scf_oldifs
    r13_sandbox13 "$@" >> "$r13_scf_fa" || :
    if [ -n "$r13_scf_b" ];then
        IFS='|'; set -- $r13_scf_b; IFS=$r13_scf_oldifs
        r13_sandbox13 "$@" >> "$r13_scf_fb" || :
    fi
    awk -F= 'FNR==NR{a[$1]=$0;next}{if(a[$1]!=$0){d++; split(a[$1],b,"="); print "DIFF=" $1 ":" b[2] ">" substr($0,index($0,"=")+1)}} END{print "CHANGED=" d+0}' "$r13_scf_fa" "$r13_scf_fb"
}

# Past safe restriction lookup for bounded missed compensation.
r13_past_safe_restrict(){ (
    set -f
    r13_pd_base=$1 r13_pwd_base=$2 r13_pmin_base=$3 r13_pbound=$4
    r13_pu=0 r13_pw=0 r13_pci=0
    while [ "$r13_pci" -lt "$r13_pbound" ] && [ "$r13_pu$r13_pw" != 11 ];do
        r13_pci=$((r13_pci+1))
        r13_pmin=$((r13_pmin_base-r13_pci)); r13_pdate=$r13_pd_base; r13_pwd=$r13_pwd_base
        while [ "$r13_pmin" -lt 0 ];do
            r13_pmin=$((r13_pmin+1440))
            r13_pdate=$(r13_date_add "$r13_pdate" -1) || break
            r13_pwd=$(( (r13_pwd+5)%7+1 ))
        done
        [ -s "$R13_SCHED" ] || break
        while IFS= read -r r13_psr_row || [ -n "$r13_psr_row" ];do
            case "$r13_psr_row" in ''|\#*)continue;;esac
            set -- $r13_psr_row
            r13_sched_row_valid "$@" || continue
            r13_pid=$1 r13_pen=$2 r13_pk=$3 r13_pwin=$4 r13_pex=$5 r13_pact=$6 r13_psafe=$7
            [ "$r13_pen" = 1 ] && [ "$r13_psafe" = 1 ] || continue
            case "$r13_pact" in usb|wifi|both) ;; *) continue;; esac
            r13_pshift=$(r13_sched_shift "$r13_pid")
            r13_emin=$r13_pmin r13_edate=$r13_pdate r13_ewd=$r13_pwd
            if [ "$r13_pshift" -gt 0 ];then
                r13_emin=$((r13_pmin-r13_pshift))
                while [ "$r13_emin" -lt 0 ];do
                    r13_emin=$((r13_emin+1440))
                    r13_edate=$(r13_date_add "$r13_edate" -1) || break
                    r13_ewd=$(( (r13_ewd+5)%7+1 ))
                done
            fi
            r13_hitp=0
            r13_w=$r13_pwin
            while [ -n "$r13_w" ];do
                r13_item=${r13_w%%,*}
                if [ "$r13_pk" = weekly ];then
                    r13_dys=${r13_item%%:*}; r13_rng=${r13_item#*:}; r13_sm=$(r13_hm2m "${r13_rng%%-*}"); r13_em=$(r13_hm2m "${r13_rng#*-}")
                    r13_res=$(r13_win_check "$r13_dys" "$r13_sm" "$r13_em" "$r13_ewd" "$r13_emin" "$r13_edate" "$r13_pex")
                    case "$r13_res" in 1\|*) r13_hitp=1;; esac
                else
                    r13_odate=${r13_item%%:*}; r13_orng=${r13_item#*:}
                    case "$r13_orng" in *-*) r13_os=${r13_orng%%-*}; r13_oe=${r13_orng#*-};; *) r13_os=$r13_orng; r13_oe=;; esac
                    r13_osm=$(r13_hm2m "$r13_os")
                    if [ -z "$r13_oe" ];then r13_oem=$((r13_osm+1));else r13_oem=$(r13_hm2m "$r13_oe");fi
                    r13_sdt=$(r13_shift_dt "$r13_odate" "$r13_osm" "$r13_pshift")
                    r13_sdd=${r13_sdt%%|*}; r13_smm=${r13_sdt#*|}
                    r13_edt=$(r13_shift_dt "$r13_odate" "$r13_oem" "$r13_pshift")
                    r13_edd=${r13_edt%%|*}; r13_emm=${r13_edt#*|}
                    case ",$r13_pex," in *",$r13_odate,"*) ;; *)
                        if r13_dt_ge "$r13_pdate" "$r13_pmin" "$r13_sdd" "$r13_smm" && ! r13_dt_ge "$r13_pdate" "$r13_pmin" "$r13_edd" "$r13_emm";then r13_hitp=1;fi;;
                    esac
                fi
                [ "$r13_hitp" = 1 ] && break
                [ "$r13_w" = "$r13_item" ] && break
                r13_w=${r13_w#*,}
            done
            if [ "$r13_hitp" = 1 ];then
                case "$r13_pact" in usb) r13_pu=1;; wifi) r13_pw=1;; both) r13_pu=1;r13_pw=1;; esac
            fi
        done < "$R13_SCHED"
    done
    case "$r13_pu$r13_pw" in 11) printf both;; 10) printf usb;; 01) printf wifi;; *) printf none;; esac
); }

# Called from suite_clock in the watcher main shell. Only r13_* variables
# and the dedicated block file are touched.
rules13_tick(){
    [ "${live11:-0}" = 1 ] || return 0
    [ "${fixture11:-0}" = 1 ] && return 0
    [ "${timeline12:-0}" = 1 ] && return 0
    if [ ! -s "$DATA_DIR/sched13.v1" ] && [ ! -s "$DATA_DIR/presets13.v1" ] && [ ! -e "$STATE_DIR/chain13.any" ] && [ ! -s "$STATE_DIR/rules13.block" ];then return 0;fi
    mode_read
    case "$run_mode" in observe|readonly|manual|maintenance|demo) return 0;; esac
    r13_tnow=${now:-0}
    if [ $((r13_tnow-${r13_tick_at:-0})) -lt 5 ] && [ "${wake_reason:-}" != CONFIG ];then return 0;fi
    r13_tick_at=$r13_tnow
    r13_td=$(date '+%u %H %M %Y%m%d %s') || return 0
    IFS=' ' read -r r13_twd r13_thh r13_tmm r13_tdate r13_tepoch <<R13EOF
$r13_td
R13EOF
    case "$r13_twd$r13_thh$r13_tmm$r13_tdate$r13_tepoch" in ''|*[!0-9]*) return 0;; esac
    r13_thh=${r13_thh#0}; [ -n "$r13_thh" ] || r13_thh=0
    r13_tmm=${r13_tmm#0}; [ -n "$r13_tmm" ] || r13_tmm=0
    r13_tmin=$((r13_thh*60+r13_tmm))
    r13_missed=0 r13_miss_m=0 r13_force_save=0
    if [ "${r13_first_tick:-0}" = 1 ];then
        if [ "${r13_last_boot:-}" != "${daemon_boot:-0}" ];then r13_last_epoch=; r13_last_now=;fi
        if [ -n "${r13_last_epoch:-}" ] && [ -n "${r13_last_now:-}" ];then
            r13_wd13=$((r13_tepoch-r13_last_epoch)); r13_md13=$((r13_tnow-r13_last_now))
            r13_wabs=$r13_wd13; [ "$r13_wabs" -lt 0 ] && r13_wabs=$((-r13_wabs))
            r13_mabs=$r13_md13; [ "$r13_mabs" -lt 0 ] && r13_mabs=$((-r13_mabs))
            if [ "$r13_mabs" -gt 90 ];then
                r13_dd13=$((r13_wabs-r13_mabs)); [ "$r13_dd13" -lt 0 ] && r13_dd13=$((-r13_dd13))
                if [ "$r13_mabs" -le 7200 ] && [ "$r13_dd13" -le 90 ];then
                    r13_missed=1; r13_miss_m=$((r13_mabs/60))
                else global_log CLOCK recalibrated; fi
            elif [ "$r13_wabs" -gt 90 ];then
                global_log CLOCK recalibrated
            fi
        fi
    else
        if [ -s "$STATE_DIR/clock13" ];then
            IFS=' ' read -r r13_fb r13_last_epoch r13_last_now < "$STATE_DIR/clock13" 2>/dev/null || :
        fi
        r13_last_boot=${daemon_boot:-0}
        r13_force_save=1 r13_saved_at=0 r13_saved_date=
    fi
    r13_first_tick=1
    r13_last_epoch=$r13_tepoch r13_last_now=$r13_tnow r13_last_boot=${daemon_boot:-0}
    # bounded missed compensation, safe restriction schedules only
    r13_comp_restrict=none
    if [ "$r13_missed" = 1 ];then
        r13_catchup_get
        if [ "$r13_cu" = 1 ] && [ "$r13_cmax" -gt 0 ];then
            r13_bound=$r13_miss_m; [ "$r13_bound" -gt "$r13_cmax" ] && r13_bound=$r13_cmax
            if [ "$r13_bound" -gt 0 ];then
                r13_comp_restrict=$(r13_past_safe_restrict "$r13_tdate" "$r13_twd" "$r13_tmin" "$r13_bound")
                if [ "$r13_comp_restrict" != none ];then
                    global_log CLOCK "missed_restrict=$r13_comp_restrict"
                fi
            fi
        fi
    fi
    # schedules (live) and scene center (live)
    r13_sline=$(r13_sched_compute live "$r13_twd" "$r13_tmin" "$r13_tdate" 0)
    IFS='|' read -r r13_sactive r13_srestrict r13_slock r13_sonce r13_soverlap r13_srem r13_scomp <<R13EOF
$r13_sline
R13EOF
    r13_uint "$r13_srem" || r13_srem=0
    r13_bat=-
    if [ -r "$USB_SYSFS_ROOT/battery/capacity" ];then read -r r13_bat < "$USB_SYSFS_ROOT/battery/capacity" 2>/dev/null || r13_bat=-; fi
    case "$r13_bat" in 0|[1-9]|[1-9][0-9]|100) ;; *) r13_bat=-;; esac
    r13_pline=$(r13_scene_compute live "$r13_twd" "$r13_tmin" "$r13_tdate" "$r13_bat")
    IFS='|' read -r r13_preset r13_prestrict r13_pmatched r13_poverlap <<R13EOF
$r13_pline
R13EOF
    r13_bu=0 r13_bw=0
    for r13_rr in "$r13_srestrict" "$r13_prestrict" "$r13_comp_restrict";do
        case "$r13_rr" in usb) r13_bu=1;; wifi) r13_bw=1;; both) r13_bu=1;r13_bw=1;; esac
    done
    if [ "$r13_bu" = 1 ] || [ "$r13_bw" = 1 ];then
        r13_until=$((r13_tnow+90))
        if [ "$r13_srem" -gt 0 ] && [ "$r13_srem" -lt 90 ];then r13_until=$((r13_tnow+r13_srem*60));fi
        if [ "$r13_comp_restrict" != none ] && [ "$r13_until" -gt $((r13_tnow+60)) ];then r13_until=$((r13_tnow+60));fi
        [ "$r13_until" -gt "$r13_tnow" ] || r13_until=$((r13_tnow+1))
        (umask 077; printf '%s %s %s\n' "$r13_bu" "$r13_bw" "$r13_until" > "$STATE_DIR/rules13.block.$$" && mv -f "$STATE_DIR/rules13.block.$$" "$STATE_DIR/rules13.block") 2>/dev/null || :
    else
        rm -f "$STATE_DIR/rules13.block" 2>/dev/null || :
    fi
    if [ -e "$STATE_DIR/chain13.any" ];then chain13_tick >/dev/null 2>&1 || :;fi
    # persist a coarse clock baseline for restart calibration
    if [ "${wake_reason:-}" = CONFIG ] || [ "$r13_force_save" = 1 ] || [ "$r13_tdate" != "${r13_saved_date:-}" ] || [ $((r13_tnow-${r13_saved_at:-0})) -ge 60 ];then
        r13_saved_at=$r13_tnow r13_saved_date=$r13_tdate
        (umask 077; printf '%s %s %s %s %s %s\n' "${daemon_boot:-0}" "$r13_tepoch" "$r13_tnow" "$r13_tdate" "$r13_tmin" "$r13_twd" > "$STATE_DIR/clock13.$$" && mv -f "$STATE_DIR/clock13.$$" "$STATE_DIR/clock13") 2>/dev/null || :
    fi
    return 0
}

# ---------- migration of legacy files (idempotent) ----------
r13_migrate(){
    set -f
    r13_mig_ch=0 r13_mig_cal=0 r13_mig_pol=0 r13_mig_changed=0
    r13_save_hist migrate
    # 1. legacy 5-field chains -> 14-field advanced rows (semantics preserved)
    if [ -s "$DATA_DIR/chains.v1" ] && awk 'NF==5{f=1} END{exit !f}' "$DATA_DIR/chains.v1"; then
        r13_mig_tmp="$DATA_DIR/chains.v1.$$"
        awk 'BEGIN{OFS=" "}
            NF==5{ lg++; printf "legacy%d %s %s %s %s - %s - - - %d 0 - -\n", lg,$1,$2,$3,$4,$5,lg; next }
            { print }' "$DATA_DIR/chains.v1" > "$r13_mig_tmp" || { rm -f "$r13_mig_tmp"; return 1; }
        r13_mig_ch=$(awk 'NF==5{n++} END{print n+0}' "$DATA_DIR/chains.v1")
        mv -f "$r13_mig_tmp" "$DATA_DIR/chains.v1" || { rm -f "$r13_mig_tmp"; return 1; }
        r13_mig_changed=1
    fi
    # 2. calendar.v1 -> calendar13.v1 (missing dates only; skip entries ignored)
    if [ -s "$DATA_DIR/calendar.v1" ];then
        r13_mig_missing=0
        while read -r r13_mig_d r13_mig_m;do
            case "$r13_mig_m" in rest|work) ;; *) continue;; esac
            r13_date_valid "$r13_mig_d" || continue
            if [ ! -s "$R13_CAL" ] || ! grep -q "^$r13_mig_d " "$R13_CAL" 2>/dev/null;then
                printf '%s %s\n' "$r13_mig_d" "$r13_mig_m" >> "$R13_CAL" || return 1
                r13_mig_missing=$((r13_mig_missing+1))
            fi
        done < "$DATA_DIR/calendar.v1"
        if [ "$r13_mig_missing" -gt 0 ];then r13_mig_cal=$r13_mig_missing; r13_mig_changed=1;fi
    fi
    # 3. automation.v1 4-field old policy -> 8-field normalized
    if [ -s "$RULES" ];then
        IFS=' ' read -r r13_mig_1 r13_mig_2 r13_mig_3 r13_mig_4 r13_mig_5 r13_mig_6 r13_mig_7 r13_mig_8 < "$RULES" || :
        if [ -z "${r13_mig_5:-}" ] && valid_rules "$r13_mig_1" "$r13_mig_2" "$r13_mig_3" "$r13_mig_4";then
            (umask 077; printf '%s %s %s %s 0 0 all any\n' "$r13_mig_1" "$r13_mig_2" "$r13_mig_3" "$r13_mig_4" > "$RULES.$$" && mv -f "$RULES.$$" "$RULES") || return 1
            r13_mig_pol=1; r13_mig_changed=1
        fi
    fi
    [ "$r13_mig_changed" = 1 ] && notify_suite
    printf 'OK=1\nCHAINS=%s\nCALENDAR=%s\nPOLICY=%s\nPRESETS=0\n' "$r13_mig_ch" "$r13_mig_cal" "$r13_mig_pol"
}

# ---------- dispatcher ----------
r13_rules_status(){
    r13_st_ch=0 r13_st_sc=0 r13_st_pr=0
    [ -s "$DATA_DIR/chains.v1" ] && r13_st_ch=$(awk 'NF==5||NF==14{n++} END{print n+0}' "$DATA_DIR/chains.v1")
    [ -s "$R13_SCHED" ] && r13_st_sc=$(awk 'NF==10{n++} END{print n+0}' "$R13_SCHED")
    [ -s "$R13_PRESETS" ] && r13_st_pr=$(awk 'NF==11{n++} END{print n+0}' "$R13_PRESETS")
    r13_scene_cfg_read
    r13_st_active=$(r13_scene_active)
    r13_st_block=0; [ -s "$STATE_DIR/rules13.block" ] && r13_st_block=1
    r13_st_undo=0 r13_st_redo=0
    for r13_st_s in undo1 undo2 undo3 undo4 undo5;do [ -f "$DATA_DIR/history9/$r13_st_s/info" ] && r13_st_undo=$((r13_st_undo+1));done
    for r13_st_s in redo1 redo2 redo3 redo4 redo5;do [ -f "$DATA_DIR/history9/$r13_st_s/info" ] && r13_st_redo=$((r13_st_redo+1));done
    r13_catchup_get
    mode_read
    printf 'MODE=%s\nCHAINS=%s\nSCHEDULES=%s\nPRESETS=%s\nDEFAULT_SCENE=%s\nACTIVE_SCENE=%s\nSCENE_MODE=%s\nBLOCK=%s\nUNDO=%s\nREDO=%s\nCATCHUP=%s\nCATCHUP_MAX=%s\n' \
        "$run_mode" "$r13_st_ch" "$r13_st_sc" "$r13_st_pr" "$r13_cfg_default" "$r13_st_active" "$r13_cfg_mode" "$r13_st_block" "$r13_st_undo" "$r13_st_redo" "$r13_cu" "$r13_cmax"
}
r13_delete_cmd(){
    r13_dc_kind=$1 r13_dc_id=$2
    r13_kind_file "$r13_dc_kind" >/dev/null || return 2
    r13_id "$r13_dc_id" || return 2
    if [ -z "$(r13_get_row "$r13_dc_kind" "$r13_dc_id" 2>/dev/null)" ];then return 2;fi
    r13_save_hist "$r13_dc_kind-delete"
    r13_rule_delete "$r13_dc_kind" "$r13_dc_id" || return 1
    printf 'OK=1\nKIND=%s\nID=%s\n' "$r13_dc_kind" "$r13_dc_id"
}
# r13_mode_check：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
r13_mode_check(){
    r13_mc_sub=$1
    mode_read
    case "$run_mode" in
        readonly|observe|demo)
            case " status version chain-list chain-get chain-test chain-check sched-list sched-test sched-next sched-overlap calendar13-get calendar13-test catchup-get rule-list rule-history template-list scene-template-list scene-center-get scene-default-get scene-quick-get scene-export scene-export-b64 scene-duplicate-check sandbox-run sandbox-compare " in
                *" $r13_mc_sub "*) return 0;;
            esac
            echo '当前模式禁止控制与配置写入' >&2
            return 3;;
    esac
    return 0
}
rules13_cmd(){
    r13_sub=${1:-status}
    [ "$#" -ge 1 ] && shift
    case " status version migrate chain-list chain-get chain-set chain-delete chain-test chain-check sched-list sched-set sched-delete sched-test sched-next sched-overlap sched-skip sched-postpone sched-clear calendar13-get calendar13-set calendar13-test catchup-get catchup-set rule-list rule-enable rule-disable rule-batch rule-rename rule-note rule-order rule-copy rule-move rule-delete rule-history rule-undo rule-redo template-list template-apply share-encode share-decode share-import scene-center-get preset-set preset-delete scene-default-set scene-default-get scene-quick-set scene-quick-get scene-quick-apply scene-auto-mode scene-auto-set scene-template-list scene-template-apply scene-export-b64 scene-import-b64 scene-duplicate-check sandbox-run sandbox-compare " in
        *" $r13_sub "*) ;;
        *) echo "invalid rules13 subcommand: $r13_sub" >&2; return 2;;
    esac
    r13_mode_check "$r13_sub" || return 3
    case "$r13_sub" in
        status) r13_rules_status;;
        version) printf 'API=13\n';;
        migrate) r13_migrate;;
        chain-list) if [ -s "$DATA_DIR/chains.v1" ];then cat "$DATA_DIR/chains.v1";fi;;
        chain-get) [ "$#" = 1 ] || return 2; r13_chain_get "$1";;
        chain-set) r13_cmd_chain_set "$@";;
        chain-delete) [ "$#" = 1 ] || return 2; r13_delete_cmd chain "$1";;
        chain-test) [ "$#" -ge 1 ] && [ "$#" -le 3 ] || return 2; r13_chain_test "$@";;
        chain-check) r13_chain_check;;
        sched-list) if [ -s "$R13_SCHED" ];then cat "$R13_SCHED";fi;;
        sched-set) r13_cmd_sched_set "$@";;
        sched-delete) [ "$#" = 1 ] || return 2; r13_delete_cmd sched "$1";;
        sched-test) [ "$#" = 2 ] || return 2; r13_sched_test "$1" "$2";;
        sched-next) [ "$#" -ge 1 ] && [ "$#" -le 3 ] || return 2; r13_sched_next_cmd "$@";;
        sched-overlap) r13_sched_overlap;;
        sched-skip) [ "$#" -ge 1 ] && [ "$#" -le 2 ] || return 2; r13_sched_skip_cmd "$@";;
        sched-postpone) [ "$#" = 2 ] || return 2; r13_sched_postpone_cmd "$1" "$2";;
        sched-clear) [ "$#" = 1 ] || return 2; r13_sched_clear_cmd "$1";;
        calendar13-get) if [ -s "$R13_CAL" ];then cat "$R13_CAL";fi;;
        calendar13-set) r13_calendar_set "$@";;
        calendar13-test) [ "$#" = 1 ] || return 2; r13_calendar_test "$1";;
        catchup-get) r13_catchup_get; printf 'ENABLED=%s\nMAX=%s\n' "$r13_cu" "$r13_cmax";;
        catchup-set) r13_catchup_set "$@";;
        rule-list) [ "$#" = 1 ] || return 2; r13_rule_list "$1";;
        rule-enable|rule-disable)
            [ "$#" = 2 ] || return 2
            r13_id "$2" || return 2
            r13_kind_cols "$1" || return 2
            r13_re_val=1; [ "$r13_sub" = rule-disable ] && r13_re_val=0
            r13_save_hist "$r13_sub"
            r13_rule_set_enabled "$1" "$2" "$r13_re_val" || return 2
            printf 'OK=1\nKIND=%s\nID=%s\nENABLED=%s\n' "$1" "$2" "$r13_re_val";;
        rule-batch)
            [ "$#" -ge 3 ] || return 2
            r13_save_hist rule-batch
            r13_rule_batch "$@";;
        rule-rename|rule-note)
            [ "$#" -ge 3 ] || return 2
            r13_rn_kind=$1 r13_rn_id=$2; shift 2
            r13_rn_val=$*
            r13_id "$r13_rn_id" || return 2
            r13_kind_cols "$r13_rn_kind" || return 2
            if r13_rule_unmigrated "$r13_rn_kind" "$r13_rn_id";then
                r13_rule_migrate_hint "$r13_rn_id"
                return 2
            fi
            if [ "$r13_sub" = rule-rename ];then r13_rn_col=$r13_kc_name;else r13_rn_col=$r13_kc_note;fi
            r13_save_hist "$r13_sub"
            r13_rn_b64=$(r13_encfield "$r13_rn_val")
            r13_rule_set_field "$r13_rn_kind" "$r13_rn_id" "$r13_rn_col" "$r13_rn_b64" || return 2
            printf 'OK=1\nKIND=%s\nID=%s\nFIELD=%s\n' "$r13_rn_kind" "$r13_rn_id" "$([ "$r13_sub" = rule-rename ] && echo name || echo note)";;
        rule-order)
            [ "$#" -ge 2 ] || return 2
            r13_do_kind=$1; shift
            for r13_do_id in "$@";do
                r13_id "$r13_do_id" || return 2
                if r13_rule_unmigrated "$r13_do_kind" "$r13_do_id";then
                    r13_rule_migrate_hint "$r13_do_id"
                    return 2
                fi
            done
            r13_save_hist rule-order
            r13_rule_reorder "$r13_do_kind" "$@";;
        rule-copy) [ "$#" -ge 2 ] && [ "$#" -le 3 ] || return 2; r13_rule_copy "$@";;
        rule-move)
            [ "$#" = 4 ] || return 2
            r13_do_kind=$1
            for r13_do_id in "$2" "$4";do
                r13_id "$r13_do_id" || return 2
                if r13_rule_unmigrated "$r13_do_kind" "$r13_do_id";then
                    r13_rule_migrate_hint "$r13_do_id"
                    return 2
                fi
            done
            r13_save_hist rule-move
            r13_rule_move "$1" "$2" "$3" "$4";;
        rule-delete) [ "$#" = 2 ] || return 2; r13_delete_cmd "$1" "$2";;
        rule-history) r13_rule_history "$@";;
        rule-undo|rule-redo)
            r13_ur=undo; [ "$r13_sub" = rule-redo ] && r13_ur=redo
            if step11 "$r13_ur" >/dev/null 2>&1;then printf 'OK=1\nSLOT=%s1\n' "$r13_ur";else printf 'OK=0\n'; return 1;fi;;
        template-list) r13_template_list;;
        template-apply) [ "$#" -ge 1 ] && [ "$#" -le 3 ] || return 2; r13_template_apply "$@";;
        share-encode) [ "$#" = 2 ] || return 2; r13_share_encode "$1" "$2";;
        share-decode)
            [ "$#" = 1 ] || return 2
            if ! r13_share_parse "$1";then printf 'VALID=0\n'; return 2;fi
            r13_sd_rowb=$(printf '%s' "$r13_sh_row" | base64 2>/dev/null | tr -d '\r\n')
            printf 'VALID=1\nKIND=%s\nID=%s\nNAME=%s\nSUM=%s\nSPEC_B64=%s\n' "$r13_sh_kind" "$r13_sh_id" "$r13_sh_name" "$r13_sh_sum" "$r13_sd_rowb";;
        share-import) [ "$#" -ge 1 ] && [ "$#" -le 2 ] || return 2; r13_share_import "$@";;
        scene-center-get) r13_scene_center_get;;
        preset-set) r13_cmd_preset_set "$@";;
        preset-delete) [ "$#" = 1 ] || return 2; r13_delete_cmd preset "$1";;
        scene-default-set) [ "$#" = 1 ] || return 2; r13_scene_default_set "$1";;
        scene-default-get) r13_scene_cfg_read; printf 'DEFAULT=%s\n' "$r13_cfg_default";;
        scene-quick-set) r13_scene_quick_set "$@";;
        scene-quick-get) r13_scene_cfg_read; printf 'QUICK=%s\n' "$r13_cfg_quick";;
        scene-quick-apply) [ "$#" = 1 ] || return 2; r13_scene_quick_apply "$1";;
        scene-auto-mode) [ "$#" = 1 ] || return 2; r13_scene_auto_mode "$1";;
        scene-auto-set) [ "$#" = 2 ] || return 2; r13_scene_auto_set "$1" "$2";;
        scene-template-list) printf 'SCENES=daily,security,dev,maintenance,charging,transfer,wireless_dev,away,night,low_charge,compat,eco,manual,trouble\n';;
        scene-template-apply) [ "$#" -ge 1 ] && [ "$#" -le 3 ] || return 2; r13_preset_template_apply "$@";;
        scene-export-b64) r13_scene_export_b64;;
        scene-import-b64) [ "$#" -ge 1 ] && [ "$#" -le 2 ] || return 2; r13_scene_import_b64 "$@";;
        scene-duplicate-check) r13_scene_duplicate;;
        sandbox-run) [ "$#" -ge 1 ] || return 2; r13_sandbox13 "$@";;
        sandbox-compare) r13_sandbox_compare "$@";;
        *) return 2;;
    esac
}
