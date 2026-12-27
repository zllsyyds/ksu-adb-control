#!/system/bin/sh
# SPDX-FileCopyrightText: 2026 zllsyyds
# 配置完整性
# 批量修改先写临时目录，校验后才替换现有文件。快照用于回退，摘要用来发现内容改变，不能证明发布者身份。
# SPDX-License-Identifier: MIT
# configuration integrity backend. Source only; no device probes on load.
# Public entry: integrity13_cmd integrity13 <subcommand> [arguments]
# Exit codes: 0 OK, 1 I/O or digest, 2 validation, 3 confirmation/conflict/
# incompatibility, 4 busy/active transaction, 5 partial batch, 6 encrypted/
# legacy JSON which must be decoded by the existing WebUI vault/profile code.
# A transaction is per-file atomic and journaled. It is NOT cross-store atomic:
# module files, other Android users and WebView storage commit separately.

I13_ROOT="${INTEGRITY13_ROOT:-${DATA_DIR:-/data/adb/disable_adb_inte}/integrity13}"
I13_STATE_DIR="${STATE_DIR:-${DATA_DIR:-/data/adb/disable_adb_inte}/state}"
I13_MODDIR="${MODDIR:-/data/adb/modules/disable_adb_inte}"
I13_MAX_BYTES=16777216
I13_CONFIG_FILES='config.prop applist.txt automation.v1 context.v1 calendar.v1 calendar13.v1 shortcut.v1 suite.v1 windows.v1 order.v1 groups.v1 scenes.v1 alerts.v1 nested.v1 limits.v1 chains.v1 monitor.v1 users.v1 timings.v1 sched13.v1 presets13.v1 scene13.v1 catchup.v1 mode.v1 features14 subscription.v1 learn.v1 trusted11'
# Authorization material, locks, sessions, logs and Android credentials stay out.
I13_BACKUP_FILES='config.prop applist.txt automation.v1 context.v1 calendar.v1 calendar13.v1 shortcut.v1 suite.v1 windows.v1 order.v1 groups.v1 scenes.v1 alerts.v1 nested.v1 limits.v1 chains.v1 monitor.v1 users.v1 timings.v1 sched13.v1 presets13.v1 scene13.v1 catchup.v1 mode.v1 features14 subscription.v1 learn.v1'
I13_MERGE_FILES='applist.txt automation.v1 context.v1 calendar.v1 calendar13.v1 windows.v1 groups.v1 scenes.v1 alerts.v1 limits.v1 chains.v1 users.v1 timings.v1 sched13.v1 presets13.v1'
I13_LOCAL_KINDS='preferences history appearance'

# _i13_now：处理时间。表示持续时长的数值与日历时间不能直接互相替代。
_i13_now(){ date +%s 2>/dev/null || echo 0; }
_i13_error(){ printf 'ERROR=%s\n' "$1" >&2; return "${2:-1}"; }
_i13_yes(){ [ "${1:-}" = YES ] || _i13_error confirmation_required 3; }
_i13_size(){ [ -f "$1" ] && [ ! -L "$1" ] || return 1; wc -c < "$1" 2>/dev/null | tr -d ' \r\n'; }
_i13_b64(){ base64 < "$1" 2>/dev/null | tr -d '\r\n'; }
# _i13_hash：计算或比较内容摘要，帮助发现文件改变或传输不完整。
_i13_hash(){ sha256sum "$1" 2>/dev/null | awk 'NR==1{print $1}'; }
_i13_id(){
    case "${1:-}" in ''|*[!0-9a-f]*)return 1;;esac
    [ "${#1}" = 16 ]
}
_i13_uid(){
    case "${1:-}" in ''|*[!0-9]*|0?*)return 1;;esac
    [ "${#1}" -le 6 ]
}
_i13_safe(){
    case "${1:-}" in ''|.*|*[!A-Za-z0-9_.-]*)return 1;;esac
    [ "${#1}" -le 80 ]
}
_i13_config_file(){
    for _i13_f in $I13_CONFIG_FILES;do [ "$1" = "$_i13_f" ] && return 0;done
    return 1
}
# _i13_backup_file：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
_i13_backup_file(){
    for _i13_f in $I13_BACKUP_FILES;do [ "$1" = "$_i13_f" ] && return 0;done
    return 1
}
_i13_kind(){ case "${1:-}" in preferences|history|appearance)return 0;;*)return 1;;esac; }
_i13_note(){
    [ "${#1}" -le 512 ] || return 2
    case "$1" in *'
'*|*'
'*)return 2;;esac
    printf '%s' "$1" | base64 2>/dev/null | tr -d '\r\n'
}
_i13_new_id(){ printf '%s' "$$|$(_i13_now)|${1:-}" | sha256sum | cut -c1-16; }
_i13_atomic(){ # destination, source
    (umask 077;cp "$2" "$1.i13.$$" && mv -f "$1.i13.$$" "$1")
}
_i13_lock(){
    _i13_lock_dir="$I13_ROOT/.lock"
    mkdir -p "$I13_ROOT" || return 1
    if mkdir "$_i13_lock_dir" 2>/dev/null;then
        (umask 077;printf '%s\n' "$$" > "$_i13_lock_dir/owner") || { rmdir "$_i13_lock_dir";return 1; }
        return 0
    fi
    _i13_owner=
    [ -r "$_i13_lock_dir/owner" ] && read -r _i13_owner < "$_i13_lock_dir/owner"
    case "$_i13_owner" in ''|*[!0-9]*)_i13_owner=;;esac
    if [ -n "$_i13_owner" ] && kill -0 "$_i13_owner" 2>/dev/null;then return 4;fi
    rm -f "$_i13_lock_dir/owner" && rmdir "$_i13_lock_dir" 2>/dev/null || return 4
    mkdir "$_i13_lock_dir" || return 4
    (umask 077;printf '%s\n' "$$" > "$_i13_lock_dir/owner") || return 1
}
# _i13_unlock：解除之前的限制或释放占用，后续操作才能继续。
_i13_unlock(){
    [ -n "${_i13_lock_dir:-}" ] || return 0
    _i13_owner=
    [ -r "$_i13_lock_dir/owner" ] && read -r _i13_owner < "$_i13_lock_dir/owner"
    if [ "$_i13_owner" = "$$" ];then rm -f "$_i13_lock_dir/owner";rmdir "$_i13_lock_dir" 2>/dev/null || :;fi
}

# Digest format intentionally matches history9: sha256sum ./* > .digest.
# _i13_snapshot_make：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
_i13_snapshot_make(){ # destination-parent slot reason files
    (
    set +f;umask 077
    _i13_parent=$1;_i13_slot=$2;_i13_reason=$3;_i13_files=$4
    mkdir -p "$_i13_parent" || exit 1
    _i13_tmp="$_i13_parent/.new.$$"
    rm -rf "$_i13_tmp";mkdir "$_i13_tmp" || exit 1
    trap 'rm -rf "$_i13_tmp"' EXIT
    : > "$_i13_tmp/absent.list"
    for _i13_f in $_i13_files;do
        if [ -f "$DATA_DIR/$_i13_f" ] && [ ! -L "$DATA_DIR/$_i13_f" ];then
            cp "$DATA_DIR/$_i13_f" "$_i13_tmp/$_i13_f" || exit 1
        else printf '%s\n' "$_i13_f" >> "$_i13_tmp/absent.list" || exit 1;fi
    done
    _i13_b64note=$(_i13_note "$_i13_reason") || exit 2
    printf 'CREATED=%s\nREASON=%s\n' "$(_i13_now)" "$_i13_b64note" > "$_i13_tmp/info" || exit 1
    (cd "$_i13_tmp" && sha256sum ./* > .digest) || exit 1
    rm -rf "$_i13_parent/$_i13_slot"
    mv "$_i13_tmp" "$_i13_parent/$_i13_slot" || exit 1
    trap - EXIT
    )
}
# _i13_snapshot_verify：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
_i13_snapshot_verify(){
    (
    _i13_dir=$1
    [ -d "$_i13_dir" ] && [ ! -L "$_i13_dir" ] && [ -f "$_i13_dir/.digest" ] || exit 1
    awk 'NF!=2||length($1)!=64||$1~/[^0-9a-f]/||$2!~/^\.\/[A-Za-z0-9._-]+$/{exit 1}' "$_i13_dir/.digest" || exit 1
    (cd "$_i13_dir" && sha256sum -c .digest >/dev/null 2>&1) || exit 1
    )
}
# _i13_snapshot_restore：从保存的状态尝试恢复。注意区分恢复文件与让系统重新读取文件。
_i13_snapshot_restore(){ # snapshot destination files
    (
    set +f;umask 077
    _i13_src=$1;_i13_dest=$2;_i13_files=$3
    _i13_snapshot_verify "$_i13_src" || exit 1
    for _i13_f in $_i13_files;do
        if [ -f "$_i13_src/$_i13_f" ];then
            _i13_atomic "$_i13_dest/$_i13_f" "$_i13_src/$_i13_f" || exit 1
        elif grep -Fxq "$_i13_f" "$_i13_src/absent.list" 2>/dev/null || [ -f "$_i13_src/absent.$_i13_f" ];then
            rm -f "$_i13_dest/$_i13_f" || exit 1
        # Missing newly introduced files in old snapshots mean "leave unchanged".
        fi
    done
    )
}
# _i13_snapshot_list：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
_i13_snapshot_list(){ # directory file-list
    [ -f "$1/absent.list" ] && cat "$1/absent.list" && return
    for _i13_f in $2;do [ -f "$1/absent.$_i13_f" ] && printf '%s\n' "$_i13_f";done
}

# ---------------- journaled module-file transactions ----------------
_i13_tx_dir(){ printf '%s/txn/%s' "$I13_ROOT" "$1"; }
_i13_tx_value(){ sed -n "s/^$2=//p" "$1/info" 2>/dev/null | head -n1; }
_i13_tx_state(){ # id new-state
    _i13_d=$(_i13_tx_dir "$1") || return 1
    [ -f "$_i13_d/info" ] || return 1
    _i13_tmp="$_i13_d/info.$$"
    { grep -v -e '^STATE=' -e '^UPDATED=' "$_i13_d/info";printf 'STATE=%s\nUPDATED=%s\n' "$2" "$(_i13_now)"; } > "$_i13_tmp" && mv -f "$_i13_tmp" "$_i13_d/info"
}
_i13_tx_row(){
    _i13_d=$(_i13_tx_dir "$1") || return 1
    [ -f "$_i13_d/info" ] || return 1
    printf 'TXN=%s STATE=%s OWNER=%s UPDATED=%s OPERATION=%s\n' "$1" "$(_i13_tx_value "$_i13_d" STATE)" "$(_i13_tx_value "$_i13_d" OWNER)" "$(_i13_tx_value "$_i13_d" UPDATED)" "$(_i13_tx_value "$_i13_d" OPERATION)"
}
integrity13_txn_begin(){ (
    umask 077
    _i13_id "${1:-}" || _i13_error invalid_transaction_id 2 || exit $?
    case "${2:-}" in ''|*[!A-Za-z0-9_.-]*)_i13_error invalid_operation 2;exit 2;;esac
    [ "${#2}" -le 64 ] || { _i13_error invalid_operation 2;exit 2; }
    _i13_txid=$1;_i13_operation=$2
    shift 2
    if [ "$#" -gt 0 ];then _i13_files="$*";else _i13_files=$I13_CONFIG_FILES;fi
    for _i13_f in $_i13_files;do _i13_config_file "$_i13_f" || { _i13_error invalid_file 2;exit 2; };done
    _i13_lock || exit $?
    trap '_i13_unlock' EXIT
    _i13_d=$(_i13_tx_dir "$_i13_txid")
    [ ! -e "$_i13_d" ] || { _i13_error transaction_exists 4;exit 4; }
    mkdir -p "$_i13_d/before" "$_i13_d/stage" || exit 1
    : > "$_i13_d/files"
    : > "$_i13_d/before/absent.list"
    for _i13_f in $_i13_files;do
        printf '%s\n' "$_i13_f" >> "$_i13_d/files" || exit 1
        if [ -f "$DATA_DIR/$_i13_f" ] && [ ! -L "$DATA_DIR/$_i13_f" ];then cp "$DATA_DIR/$_i13_f" "$_i13_d/before/$_i13_f" || exit 1
        else printf '%s\n' "$_i13_f" >> "$_i13_d/before/absent.list" || exit 1;fi
    done
    _i13_t=$(_i13_now)
    printf 'ID=%s\nSTATE=started\nOWNER=%s\nCREATED=%s\nUPDATED=%s\nOPERATION=%s\n' "$_i13_txid" "$$" "$_i13_t" "$_i13_t" "$_i13_operation" > "$_i13_d/info" || exit 1
    (cd "$_i13_d/before" && sha256sum ./* > .digest) || exit 1
    printf 'TXN=%s\n' "$_i13_txid"
); }
integrity13_txn_stage(){ (
    umask 077
    _i13_id "${1:-}" || { _i13_error invalid_transaction_id 2;exit 2; }
    _i13_config_file "${2:-}" || { _i13_error invalid_file 2;exit 2; }
    _i13_d=$(_i13_tx_dir "$1");[ -d "$_i13_d/stage" ] || { _i13_error missing_transaction 2;exit 2; }
    grep -Fxq "$2" "$_i13_d/files" || { _i13_error file_not_in_transaction 2;exit 2; }
    case "$(_i13_tx_value "$_i13_d" STATE)" in started|validated);;*)_i13_error invalid_state 3;exit 3;;esac
    _i13_tmp="$_i13_d/stage/$2.$$"
    cat > "$_i13_tmp" || exit 1
    _i13_n=$(_i13_size "$_i13_tmp") || exit 1
    [ "$_i13_n" -le "$I13_MAX_BYTES" ] || { rm -f "$_i13_tmp";_i13_error too_large 2;exit 2; }
    mv -f "$_i13_tmp" "$_i13_d/stage/$2" || exit 1
    rm -f "$_i13_d/stage/absent.$2"
    _i13_tx_state "$1" started || exit 1
    printf 'STAGED=%s BYTES=%s\n' "$2" "$_i13_n"
); }
integrity13_txn_stage_absent(){ (
    _i13_id "${1:-}" && _i13_config_file "${2:-}" || { _i13_error invalid_argument 2;exit 2; }
    _i13_d=$(_i13_tx_dir "$1");grep -Fxq "$2" "$_i13_d/files" 2>/dev/null || { _i13_error file_not_in_transaction 2;exit 2; }
    case "$(_i13_tx_value "$_i13_d" STATE)" in started|validated);;*)_i13_error invalid_state 3;exit 3;;esac
    (umask 077;: > "$_i13_d/stage/absent.$2" && rm -f "$_i13_d/stage/$2" && _i13_tx_state "$1" started) || exit 1
    printf 'STAGED=%s ABSENT=1\n' "$2"
); }
# _i13_validate_config：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
_i13_validate_config(){
    # Keep legacy keys readable, but reject unknown keys and invalid known values.
    awk -F= '
      BEGIN{ok=1}
      /^[[:space:]]*($|#)/{next}
      NF<2||$1!~/^[A-Z][A-Z0-9_]*$/{ok=0;next}
      {v=substr($0,index($0,"=")+1);sub(/\r$/,"",v);k=$1;total++;if(++seen[k]>1)ok=0;
       bool=(k~/^(AUTO_SWITCH|PLUG_ADB_ON|UNPLUG_ADB_OFF|APP_GUARD|RESTORE_USB_MODE|LOCK_CLOSE_ADB|STOP_ADBD|PLUG_KEEP_AWAKE|BOOT_UNLOAD_INTE|BOOT_CLOSE_ADB|BOOT_CLOSE_DEV|AUTO_MTP|AUTO_PTP|AUTO_RNDIS|AUTO_NCM|AUTO_MIDI|AUTO_AUDIO|AUTO_UVC)$/);
       mode=(k~/^(USB_MODE|APP_GUARD_USB_MODE)$/);
       if(bool&&v!~/^(开启|关闭)$/)ok=0;
       else if(mode&&v!~/^(keep|mtp|ptp|rndis|ncm|midi|audio_source|uvc)$/)ok=0;
       else if(k=="APP_GUARD_MODE"&&v!~/^(blacklist|whitelist)$/)ok=0;
       else if(k=="ADB_TIMEOUT"&&(v!~/^[0-9]+$/||v+0>1440))ok=0;
       else if(k=="UNPLUG_DELAY"&&(v!~/^[0-9]+$/||v+0>300))ok=0;
       else if(k=="UNLOAD_MODULES"&&v!~/^\"?[A-Za-z0-9_, -]+\"?$/)ok=0;
       else if(!bool&&!mode&&k!="APP_GUARD_MODE"&&k!="ADB_TIMEOUT"&&k!="UNPLUG_DELAY"&&k!="UNLOAD_MODULES")ok=0
      }
      END{exit (!ok || !total)}' "$1"
}
# _i13_validate_applist：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
_i13_validate_applist(){ awk 'NF&&$0!~/^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)+[[:space:]]*$/{exit 1}' "$1"; }
# _i13_validate_advanced：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
_i13_validate_advanced(){ (
    set +f
    _i13_name=$1;_i13_file=$2;[ -f "$_i13_file" ] || exit 0
    _i13_lines(){ awk 'NF{n++}END{print n+0}' "$_i13_file"; }
    case "$_i13_name" in
      suite.v1)
        command -v suite_valid >/dev/null 2>&1 || exit 0
        [ "$(_i13_lines)" -le 1 ] || exit 1
        IFS= read -r _i13_line < "$_i13_file" || exit 1;set -- $_i13_line;suite_valid "$@";;
      limits.v1)
        command -v limits_valid >/dev/null 2>&1 || exit 0
        [ "$(_i13_lines)" -le 1 ] || exit 1
        IFS= read -r _i13_line < "$_i13_file" || exit 1;set -- $_i13_line;limits_valid "$@";;
      monitor.v1)
        [ "$(_i13_lines)" -le 1 ] || exit 1
        IFS= read -r _i13_a _i13_b _i13_x < "$_i13_file" || exit 1
        [ -z "$_i13_x" ] || exit 1
        case "$_i13_a" in 0|1);;*)exit 1;;esac
        case "$_i13_b" in 0|1024|2048|4096|8192|16384)exit 0;;*)exit 1;;esac;;
      windows.v1)
        command -v window_valid >/dev/null 2>&1 || exit 0
        [ "$(_i13_lines)" -le 32 ] || exit 1
        while IFS= read -r _i13_line || [ -n "$_i13_line" ];do set -- $_i13_line;[ "$#" = 4 ] && window_valid "$@" || exit 1;done < "$_i13_file";;
      groups.v1)
        command -v group_valid >/dev/null 2>&1 || exit 0
        [ "$(_i13_lines)" -le 24 ] || exit 1
        while IFS= read -r _i13_line || [ -n "$_i13_line" ];do set -- $_i13_line;[ "$#" = 8 ] && group_valid "$@" || exit 1;done < "$_i13_file";;
      scenes.v1)
        command -v scene_valid >/dev/null 2>&1 || exit 0
        [ "$(_i13_lines)" -le 24 ] || exit 1
        while IFS= read -r _i13_line || [ -n "$_i13_line" ];do set -- $_i13_line;[ "$#" = 10 ] && scene_valid "$@" || exit 1;done < "$_i13_file";;
      chains.v1)
        command -v chain_valid >/dev/null 2>&1 || command -v r13_chain_row_valid >/dev/null 2>&1 || exit 0
        [ "$(_i13_lines)" -le 12 ] || exit 1
        while IFS= read -r _i13_line || [ -n "$_i13_line" ];do
            set -- $_i13_line
            if [ "$#" = 5 ];then chain_valid "$@" || exit 1
            elif [ "$#" = 14 ] && command -v r13_chain_row_valid >/dev/null 2>&1;then r13_chain_row_valid "$@" || exit 1
            else exit 1;fi
        done < "$_i13_file";;
      users.v1)
        command -v usercheck10 >/dev/null 2>&1 || exit 0
        [ "$(_i13_lines)" -le 16 ] || exit 1
        while IFS= read -r _i13_line || [ -n "$_i13_line" ];do set -- $_i13_line;[ "$#" = 3 ] && usercheck10 "$@" || exit 1;done < "$_i13_file";;
      timings.v1)
        command -v timing_valid11 >/dev/null 2>&1 || exit 0
        [ "$(_i13_lines)" -le 24 ] || exit 1
        while IFS= read -r _i13_line || [ -n "$_i13_line" ];do set -- $_i13_line;[ "$#" = 4 ] && timing_valid11 "$@" || exit 1;done < "$_i13_file";;
      alerts.v1)
        command -v alert_valid >/dev/null 2>&1 || exit 0
        [ "$(_i13_lines)" -le 1 ] || exit 1
        IFS= read -r _i13_line < "$_i13_file" || exit 1;set -- $_i13_line;[ "$#" = 4 ] && alert_valid "$@";;
      automation.v1)
        command -v valid_rules >/dev/null 2>&1 || exit 0
        [ "$(_i13_lines)" -le 1 ] || exit 1
        IFS= read -r _i13_line < "$_i13_file" || exit 1;set -- $_i13_line;valid_rules "$@";;
      context.v1)
        command -v env_valid >/dev/null 2>&1 || exit 0
        [ "$(_i13_lines)" -le 1 ] || exit 1
        IFS= read -r _i13_line < "$_i13_file" || exit 1;set -- $_i13_line;[ "$#" = 5 ] && env_valid "$@";;
      order.v1)
        command -v valid_priority >/dev/null 2>&1 || exit 0
        [ "$(_i13_lines)" -le 1 ] || exit 1
        IFS= read -r _i13_line < "$_i13_file" || exit 1;set -- $_i13_line;valid_priority "$@";;
      calendar.v1)
        awk 'NF&&($0!~/^20[0-9][0-9][01][0-9][0-3][0-9] (rest|work)[[:space:]]*$/){exit 1}END{if(NR>128)exit 1}' "$_i13_file";;
      calendar13.v1)
        awk 'NF&&($0!~/^20[0-9][0-9][01][0-9][0-3][0-9] (rest|work|skip)[[:space:]]*$/){exit 1}END{if(NR>128)exit 1}' "$_i13_file";;
      sched13.v1)
        command -v r13_sched_row_valid >/dev/null 2>&1 || exit 0
        while IFS= read -r _i13_line || [ -n "$_i13_line" ];do set -- $_i13_line;[ "$#" = 10 ] && r13_sched_row_valid "$@" || exit 1;done < "$_i13_file";;
      presets13.v1)
        command -v r13_preset_row_valid >/dev/null 2>&1 || exit 0
        while IFS= read -r _i13_line || [ -n "$_i13_line" ];do set -- $_i13_line;[ "$#" = 11 ] && r13_preset_row_valid "$@" || exit 1;done < "$_i13_file";;
      scene13.v1)
        awk 'NF==2&&$1=="mode"&&$2~/^(auto|manual)$/{next}NF==2&&$1=="default"&&$2~/^[a-z0-9-]+$/{next}NF==2&&$1=="quick"&&$2~/^[a-z0-9,.-]+$/{next}{exit 1}' "$_i13_file";;
      catchup.v1)
        [ "$(_i13_lines)" -le 1 ] || exit 1
        IFS= read -r _i13_a _i13_b _i13_x < "$_i13_file" || exit 1
        [ -z "$_i13_x" ] && case "$_i13_a" in 0|1);;*)exit 1;;esac
        case "$_i13_b" in ''|*[!0-9]*)exit 1;;*)[ "$_i13_b" -le 120 ];;esac;;
      shortcut.v1)
        [ "$(_i13_lines)" -le 1 ] || exit 1
        IFS= read -r _i13_line < "$_i13_file" || exit 1
        case "$_i13_line" in status|off|wifi-off|wireless|settings)exit 0;;*)exit 1;;esac;;
      mode.v1)
        [ "$(_i13_lines)" -le 1 ] || exit 1
        IFS= read -r _i13_line < "$_i13_file" || exit 1
        case "$_i13_line" in normal|readonly|observe|manual|safe|compat|diagnostic|eco|maintenance|demo)exit 0;;*)exit 1;;esac;;
      features14)
        IFS= read -r _i13_line < "$_i13_file" || exit 1;case "$_i13_line" in [01]\ [01])exit 0;;*)exit 1;;esac;;
      subscription.v1|learn.v1)
        IFS= read -r _i13_line < "$_i13_file" || exit 1;case "$_i13_line" in 1)exit 0;;*)exit 1;;esac;;
      trusted11)
        awk 'NF&&$0!~/^[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][[:space:]]*$/{exit 1}' "$_i13_file";;
      nested.v1)
        awk 'NF>63||$0~/[^A-Za-z0-9_ -]/{exit 1}' "$_i13_file";;
      *)exit 0;;
    esac
); }
_i13_tx_verify_stage(){
    _i13_d=$(_i13_tx_dir "$1") || return 1
    while IFS= read -r _i13_f;do
        if [ -f "$_i13_d/stage/$_i13_f" ];then
            case "$_i13_f" in config.prop)_i13_validate_config "$_i13_d/stage/$_i13_f" || return 2;;applist.txt)_i13_validate_applist "$_i13_d/stage/$_i13_f" || return 2;;esac
            _i13_validate_advanced "$_i13_f" "$_i13_d/stage/$_i13_f" || return 2
        elif [ ! -f "$_i13_d/stage/absent.$_i13_f" ];then return 2
        fi
    done < "$_i13_d/files"
    (cd "$_i13_d/stage" && sha256sum ./* > .digest) || return 1
}
# integrity13_txn_validate：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
integrity13_txn_validate(){ (
    _i13_id "${1:-}" || { _i13_error invalid_transaction_id 2;exit 2; }
    _i13_d=$(_i13_tx_dir "$1");[ -d "$_i13_d" ] || { _i13_error missing_transaction 2;exit 2; }
    case "$(_i13_tx_value "$_i13_d" STATE)" in started|validated);;*)_i13_error invalid_state 3;exit 3;;esac
    _i13_tx_verify_stage "$1" || { _i13_error validation_failed "$?";exit $?; }
    _i13_tx_state "$1" validated || exit 1
    _i13_sum=$(_i13_hash "$_i13_d/stage/.digest") || exit 1
    printf 'TXN=%s VALID=1 CHECKSUM=%s\n' "$1" "$_i13_sum"
); }
# integrity13_txn_checksum：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
integrity13_txn_checksum(){ (
    _i13_id "${1:-}" || exit 2
    _i13_d=$(_i13_tx_dir "$1");[ -f "$_i13_d/stage/.digest" ] || exit 1
    (cd "$_i13_d/stage" && sha256sum -c .digest >/dev/null 2>&1) || exit 1
    printf 'TXN=%s CHECKSUM=%s\n' "$1" "$(_i13_hash "$_i13_d/stage/.digest")"
); }
# _i13_tx_rollback_inner：从保存的状态尝试恢复。注意区分恢复文件与让系统重新读取文件。
_i13_tx_rollback_inner(){
    _i13_d=$(_i13_tx_dir "$1") || return 1
    _i13_snapshot_verify "$_i13_d/before" || return 1
    _i13_files=$(cat "$_i13_d/files") || return 1
    _i13_snapshot_restore "$_i13_d/before" "$DATA_DIR" "$_i13_files"
}
# integrity13_txn_commit：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
integrity13_txn_commit(){ (
    set +f;umask 077
    _i13_id "${1:-}" || exit 2
    _i13_yes "${2:-}" || exit $?
    _i13_lock || exit $?
    trap '_i13_unlock' EXIT
    _i13_d=$(_i13_tx_dir "$1")
    [ "$(_i13_tx_value "$_i13_d" STATE)" = validated ] || { _i13_error invalid_state 3;exit 3; }
    _i13_tx_verify_stage "$1" || exit $?
    while IFS= read -r _i13_f;do
        if [ -f "$_i13_d/before/$_i13_f" ];then cmp -s "$_i13_d/before/$_i13_f" "$DATA_DIR/$_i13_f" || { _i13_error concurrent_change 3;exit 3; }
        else [ ! -e "$DATA_DIR/$_i13_f" ] || { _i13_error concurrent_change 3;exit 3; };fi
    done < "$_i13_d/files"
    _i13_tx_state "$1" applying || exit 1
    while IFS= read -r _i13_f;do
        if [ -f "$_i13_d/stage/$_i13_f" ];then _i13_atomic "$DATA_DIR/$_i13_f" "$_i13_d/stage/$_i13_f"
        else rm -f "$DATA_DIR/$_i13_f";fi
        if [ "$?" != 0 ];then
            _i13_tx_state "$1" failed
            if _i13_tx_rollback_inner "$1";then _i13_tx_state "$1" rolled-back;printf 'PARTIAL=1 ROLLED_BACK=1\n';exit 5;fi
            printf 'PARTIAL=1 ROLLED_BACK=0\n';exit 1
        fi
    done < "$_i13_d/files"
    _i13_tx_state "$1" committed || exit 1
    printf 'COMMITTED=%s\n' "$1"
); }
# integrity13_txn_rollback：从保存的状态尝试恢复。注意区分恢复文件与让系统重新读取文件。
integrity13_txn_rollback(){ (
    _i13_id "${1:-}" || exit 2
    _i13_yes "${2:-}" || exit $?
    _i13_lock || exit $?
    trap '_i13_unlock' EXIT
    _i13_d=$(_i13_tx_dir "$1");[ -d "$_i13_d" ] || exit 2
    case "$(_i13_tx_value "$_i13_d" STATE)" in committed|rolled-back|kept)_i13_error invalid_state 3;exit 3;;esac
    _i13_tx_rollback_inner "$1" || exit 1
    _i13_tx_state "$1" rolled-back || exit 1
    printf 'ROLLED_BACK=%s\n' "$1"
); }
integrity13_txn_list(){
    for _i13_d in "$I13_ROOT/txn"/*;do
        [ -d "$_i13_d" ] || continue
        _i13_id=${_i13_d##*/};_i13_id "$_i13_id" || continue
        case "$(_i13_tx_value "$_i13_d" STATE)" in committed|rolled-back|kept)continue;;esac
        _i13_tx_row "$_i13_id"
    done
    return 0
}
integrity13_txn_status(){
    _i13_id "${1:-}" || return 2
    _i13_d=$(_i13_tx_dir "$1");[ -d "$_i13_d" ] || return 2
    _i13_tx_row "$1" || return 1
    printf 'FILES=%s\n' "$(awk '{printf "%s%s",s,$0;s=","}' "$_i13_d/files")"
}
# integrity13_txn_recover：从保存的状态尝试恢复。注意区分恢复文件与让系统重新读取文件。
integrity13_txn_recover(){
    if [ "$#" -eq 0 ];then
        _i13_n=0
        for _i13_d in "$I13_ROOT/txn"/*;do
            [ -d "$_i13_d" ] || continue
            _i13_id=${_i13_d##*/};_i13_id "$_i13_id" || continue
            case "$(_i13_tx_value "$_i13_d" STATE)" in committed|rolled-back|kept)continue;;esac
            _i13_n=$((_i13_n+1));_i13_tx_row "$_i13_id"
        done
        printf 'PENDING=%s\n' "$_i13_n";return 0
    fi
    _i13_id "${1:-}" || return 2
    case "${2:-status}" in
        status)_i13_tx_row "$1";;
        rollback)_i13_yes "${3:-}" || return $?;integrity13_txn_rollback "$1" YES >/dev/null || return $?;printf 'RECOVERED=%s ROLLED_BACK=1\n' "$1";;
        keep)_i13_yes "${3:-}" || return $?;_i13_tx_state "$1" kept || return 1;printf 'RECOVERED=%s KEPT=1\n' "$1";;
        *)return 2;;
    esac
}

# ---------------- unified configuration history ----------------
# integrity13_config_snapshot：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
integrity13_config_snapshot(){ (
    set +f;umask 077
    _i13_reason=${1:-manual}
    _i13_lock || exit $?
    trap '_i13_unlock' EXIT
    _i13_h="$I13_ROOT/history";mkdir -p "$_i13_h" || exit 1
    _i13_next=".next.$$"
    _i13_snapshot_make "$_i13_h" "$_i13_next" "$_i13_reason" "$I13_CONFIG_FILES" || exit $?
    rm -rf "$_i13_h"/redo[1-5] "$_i13_h/undo5"
    for _i13_n in 4 3 2 1;do [ ! -d "$_i13_h/undo$_i13_n" ] || mv "$_i13_h/undo$_i13_n" "$_i13_h/undo$((_i13_n+1))" || exit 1;done
    mv "$_i13_h/$_i13_next" "$_i13_h/undo1" || exit 1
    echo SNAPSHOT=undo1
); }
# _i13_snapshot_matches_current：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
_i13_snapshot_matches_current(){
    _i13_dir=$1;_i13_files=$2
    for _i13_f in $_i13_files;do
        if [ -f "$_i13_dir/$_i13_f" ];then cmp -s "$_i13_dir/$_i13_f" "$DATA_DIR/$_i13_f" || return 1
        elif grep -Fxq "$_i13_f" "$_i13_dir/absent.list" 2>/dev/null || [ -f "$_i13_dir/absent.$_i13_f" ];then [ ! -e "$DATA_DIR/$_i13_f" ] || return 1
        fi
    done
    return 0
}
_i13_config_step(){ (
    set +f;umask 077
    _i13_yes "$2" || exit $?
    case "$1" in undo)_i13_src=undo;_i13_dst=redo;;redo)_i13_src=redo;_i13_dst=undo;;*)exit 2;;esac
    _i13_lock || exit $?
    trap '_i13_unlock' EXIT
    _i13_h="$I13_ROOT/history";[ -d "$_i13_h/${_i13_src}1" ] || { _i13_error empty_history 2;exit 2; }
    _i13_next=".next.$$"
    _i13_snapshot_make "$_i13_h" "$_i13_next" "$1" "$I13_CONFIG_FILES" || exit $?
    # Manual points describe the current state. Undo skips a duplicate current
    # point first; ordinary pre-write points already differ and restore directly.
    if [ "$_i13_src" = undo ];then
        while [ -d "$_i13_h/undo2" ] && _i13_snapshot_matches_current "$_i13_h/undo1" "$I13_CONFIG_FILES";do
            rm -rf "$_i13_h/undo1" || exit 1
            for _i13_n in 2 3 4 5;do [ ! -d "$_i13_h/undo$_i13_n" ] || mv "$_i13_h/undo$_i13_n" "$_i13_h/undo$((_i13_n-1))" || exit 1;done
        done
    fi
    rm -rf "$_i13_h/${_i13_dst}5"
    for _i13_n in 4 3 2 1;do [ ! -d "$_i13_h/${_i13_dst}$_i13_n" ] || mv "$_i13_h/${_i13_dst}$_i13_n" "$_i13_h/${_i13_dst}$((_i13_n+1))" || exit 1;done
    mv "$_i13_h/$_i13_next" "$_i13_h/${_i13_dst}1" || exit 1
    if ! _i13_snapshot_restore "$_i13_h/${_i13_src}1" "$DATA_DIR" "$I13_CONFIG_FILES";then
        _i13_snapshot_restore "$_i13_h/${_i13_dst}1" "$DATA_DIR" "$I13_CONFIG_FILES" || :
        _i13_error restore_failed 1;exit 1
    fi
    rm -rf "$_i13_h/${_i13_src}1"
    for _i13_n in 2 3 4 5;do [ ! -d "$_i13_h/${_i13_src}$_i13_n" ] || mv "$_i13_h/${_i13_src}$_i13_n" "$_i13_h/${_i13_src}$((_i13_n-1))" || exit 1;done
    echo OK
); }
integrity13_config_undo(){ _i13_config_step undo "${1:-}"; }
integrity13_config_redo(){ _i13_config_step redo "${1:-}"; }
integrity13_config_list(){
    for _i13_kind in undo redo;do for _i13_n in 1 2 3 4 5;do
        _i13_d="$I13_ROOT/history/$_i13_kind$_i13_n";[ -f "$_i13_d/info" ] || continue
        _i13_snapshot_verify "$_i13_d" || continue
        printf 'SNAPSHOT=%s CREATED=%s REASON=%s\n' "$_i13_kind$_i13_n" "$(_i13_tx_value "$_i13_d" CREATED)" "$(_i13_tx_value "$_i13_d" REASON)"
    done;done
}
# integrity13_before_write：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
integrity13_before_write(){
    case "${1:-}" in
      timings-set|userguard-set|monitor-set|toggle|set-usb-mode|set-guard-mode|set-guard-usb-mode|set-timeout|set-unplug-delay|set-apps|set-modules|limits-set|suite-set|groups-set|windows-set|chains-set|scenes-set|nested-set|alerts-set|calendar-set|order-set|env-set|policy-set|shortcut-set|import-config|reset-config|config-repair|category27|recover27|reset-section|upgrade-restore|mode-set|features14-set|subscription-set|learn-set|trust-set|profile-apply|space-apply|joint-load|restore-apply|undo|redo)
        integrity13_config_snapshot "$1";;
      *)return 0;;
    esac
}
# integrity13_after_write：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
integrity13_after_write(){
    [ "${2:-1}" = 0 ] || return 0
    [ -f "$I13_ROOT/settings" ] || return 0
    [ "$(_i13_profile_value "$I13_ROOT/settings" AUTO)" = 1 ] || return 0
    integrity13_backup_create auto "after:$1" >/dev/null
}
# integrity13_config_before_write：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
integrity13_config_before_write(){ integrity13_before_write "$@"; }
# integrity13_config_after_write：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
integrity13_config_after_write(){ integrity13_after_write "$@"; }
# integrity13_rules13_before_write：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
integrity13_rules13_before_write(){
    case "${1:-}" in
      chain-set|chain-delete|sched-set|sched-delete|sched-skip|sched-postpone|sched-clear|calendar13-set|rule-enable|rule-disable|rule-batch|rule-rename|rule-note|rule-move|rule-copy|rule-delete|rule-undo|rule-redo|template-apply|share-import|scene-default-set|scene-quick-set|scene-quick-apply|scene-auto-mode|scene-auto-set|scene-template-apply|catchup-set)
        integrity13_config_snapshot "rules13:${1:-write}";;
      *)return 0;;
    esac
}

# ---------------- backup lifecycle ----------------
# _i13_backup_dir：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
_i13_backup_dir(){ printf '%s/backups/%s' "$I13_ROOT" "$1"; }
# _i13_backup_value：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
_i13_backup_value(){ sed -n "s/^$2=//p" "$1/info" 2>/dev/null | head -n1; }
# _i13_backup_history：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
_i13_backup_history(){ # action id result
    (
    umask 077;mkdir -p "$I13_ROOT" || exit 0
    _i13_log="$I13_ROOT/backup.history";_i13_tmp="$_i13_log.$$"
    { tail -n 199 "$_i13_log" 2>/dev/null;printf 'TIME=%s ACTION=%s BACKUP=%s RESULT=%s\n' "$(_i13_now)" "$1" "$2" "$3"; } > "$_i13_tmp" && mv -f "$_i13_tmp" "$_i13_log"
    )
}
# _i13_backup_row：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
_i13_backup_row(){
    _i13_d=$(_i13_backup_dir "$1") || return 1
    [ -f "$_i13_d/info" ] || return 1
    _i13_bytes=0
    for _i13_f in "$_i13_d"/*;do [ -f "$_i13_f" ] || continue;_i13_n=$(_i13_size "$_i13_f") || continue;_i13_bytes=$((_i13_bytes+_i13_n));done
    printf 'BACKUP=%s CREATED=%s KIND=%s LOCKED=%s BYTES=%s NOTE=%s SHA256=%s\n' "$1" "$(_i13_backup_value "$_i13_d" CREATED)" "$(_i13_backup_value "$_i13_d" KIND)" "$(_i13_backup_value "$_i13_d" LOCKED)" "$_i13_bytes" "$(_i13_backup_value "$_i13_d" NOTE)" "$(_i13_hash "$_i13_d/.digest")"
}
# integrity13_backup_create：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
integrity13_backup_create(){ (
    set +f;umask 077
    case "${1:-}" in auto|upgrade|pre-repair|manual);;*)_i13_error invalid_kind 2;exit 2;;esac
    _i13_kind=$1;_i13_noteval=$(_i13_note "${2:-}") || exit 2
    _i13_lock || exit $?
    trap '_i13_unlock' EXIT
    _i13_root="$I13_ROOT/backups";mkdir -p "$_i13_root" || exit 1
    _i13_id="b$(_i13_now).$$";_i13_n=0
    while [ -e "$_i13_root/$_i13_id" ];do _i13_n=$((_i13_n+1));_i13_id="b$(_i13_now).$${_i13_n}";done
    _i13_snapshot_make "$_i13_root" "$_i13_id" "$_i13_kind" "$I13_BACKUP_FILES" || { _i13_backup_history create "$_i13_id" failed;exit 1; }
    _i13_d=$(_i13_backup_dir "$_i13_id")
    # Replace the generic history metadata with lifecycle metadata and re-digest.
    printf 'CREATED=%s\nKIND=%s\nLOCKED=0\nNOTE=%s\n' "$(_i13_now)" "$_i13_kind" "$_i13_noteval" > "$_i13_d/info" || exit 1
    integrity13_device_detect > "$_i13_d/device" 2>/dev/null || :
    (cd "$_i13_d" && sha256sum ./* > .digest) || exit 1
    _i13_backup_history create "$_i13_id" ok
    [ "$_i13_kind" = manual ] || _i13_backup_prune_inner
    printf 'BACKUP=%s\n' "$_i13_id"
); }
# integrity13_backup_list：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
integrity13_backup_list(){
    for _i13_d in "$I13_ROOT/backups"/*;do [ -d "$_i13_d" ] || continue;_i13_safe "${_i13_d##*/}" || continue;_i13_backup_row "${_i13_d##*/}";done
}
# integrity13_backup_verify：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
integrity13_backup_verify(){
    _i13_safe "${1:-}" || return 2
    _i13_d=$(_i13_backup_dir "$1");_i13_snapshot_verify "$_i13_d" || { _i13_backup_history verify "$1" failed;_i13_error invalid_digest 1;return 1; }
    printf 'BACKUP=%s VALID=1\n' "$1";_i13_backup_history verify "$1" ok
}
# integrity13_backup_read：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
integrity13_backup_read(){
    _i13_safe "${1:-}" || return 2
    _i13_d=$(_i13_backup_dir "$1");_i13_snapshot_verify "$_i13_d" || return 1
    for _i13_f in info $I13_BACKUP_FILES absent.list device;do
        [ -f "$_i13_d/$_i13_f" ] || continue
        printf '%s ' "$_i13_f";_i13_b64 "$_i13_d/$_i13_f";printf '\n'
    done
}
# integrity13_backup_note：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
integrity13_backup_note(){
    _i13_safe "${1:-}" || return 2
    _i13_noteval=$(_i13_note "${2:-}") || return 2
    _i13_d=$(_i13_backup_dir "$1");[ -f "$_i13_d/info" ] || return 2
    _i13_tmp="$_i13_d/info.$$";{ grep -v '^NOTE=' "$_i13_d/info";printf 'NOTE=%s\n' "$_i13_noteval"; } > "$_i13_tmp" && mv -f "$_i13_tmp" "$_i13_d/info" || return 1
    (cd "$_i13_d" && sha256sum ./* > .digest) || return 1
    echo OK
}
# integrity13_backup_lock：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
integrity13_backup_lock(){
    _i13_safe "${1:-}" || return 2
    case "${2:-}" in on)_i13_v=1;;off)_i13_v=0;;*)return 2;;esac
    _i13_d=$(_i13_backup_dir "$1");[ -f "$_i13_d/info" ] || return 2
    _i13_tmp="$_i13_d/info.$$";sed "s/^LOCKED=.*/LOCKED=$_i13_v/" "$_i13_d/info" > "$_i13_tmp" && mv -f "$_i13_tmp" "$_i13_d/info" || return 1
    (cd "$_i13_d" && sha256sum ./* > .digest) || return 1
    _i13_backup_history lock "$1" "$_i13_v";echo OK
}
# integrity13_backup_restore：从保存的状态尝试恢复。注意区分恢复文件与让系统重新读取文件。
integrity13_backup_restore(){ (
    _i13_safe "${1:-}" || exit 2
    _i13_yes "${2:-}" || exit $?
    _i13_d=$(_i13_backup_dir "$1");_i13_snapshot_verify "$_i13_d" || exit 1
    _i13_pre=$(integrity13_backup_create pre-repair "restore:$1") || exit 1
    _i13_tx=$(_i13_new_id "$1")
    _i13_files=
    for _i13_f in $I13_BACKUP_FILES;do
        if [ -f "$_i13_d/$_i13_f" ] || grep -Fxq "$_i13_f" "$_i13_d/absent.list" 2>/dev/null || [ -f "$_i13_d/absent.$_i13_f" ];then _i13_files="$_i13_files $_i13_f";fi
    done
    [ -n "$_i13_files" ] || { _i13_error empty_backup 2;exit 2; }
    integrity13_txn_begin "$_i13_tx" backup-restore $_i13_files >/dev/null || exit $?
    for _i13_f in $I13_BACKUP_FILES;do
        if [ -f "$_i13_d/$_i13_f" ];then integrity13_txn_stage "$_i13_tx" "$_i13_f" < "$_i13_d/$_i13_f" >/dev/null || exit $?
        elif grep -Fxq "$_i13_f" "$_i13_d/absent.list" 2>/dev/null || [ -f "$_i13_d/absent.$_i13_f" ];then integrity13_txn_stage_absent "$_i13_tx" "$_i13_f" >/dev/null || exit $?;fi
    done
    integrity13_txn_validate "$_i13_tx" >/dev/null || exit $?
    integrity13_txn_commit "$_i13_tx" YES >/dev/null || { _i13_backup_history restore "$1" failed;exit $?; }
    _i13_backup_history restore "$1" ok;printf 'RESTORED=%s\n' "$1"
); }
# _i13_backup_prune_inner：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
_i13_backup_prune_inner(){
    _i13_count=10;_i13_days=30
    if [ -f "$I13_ROOT/settings" ];then
        _i13_v=$(_i13_profile_value "$I13_ROOT/settings" COUNT);case "$_i13_v" in ''|*[!0-9]*);;*)_i13_count=$_i13_v;;esac
        _i13_v=$(_i13_profile_value "$I13_ROOT/settings" DAYS);case "$_i13_v" in ''|*[!0-9]*);;*)_i13_days=$_i13_v;;esac
    fi
    _i13_nowv=$(_i13_now);_i13_index=0;_i13_pruned=0
    for _i13_row in $(for _i13_d in "$I13_ROOT/backups"/*;do [ -f "$_i13_d/info" ] || continue;printf '%s|%s\n' "$(_i13_backup_value "$_i13_d" CREATED)" "${_i13_d##*/}";done | sort -t'|' -k1,1nr);do
        _i13_id=${_i13_row#*|};_i13_created=${_i13_row%%|*};_i13_d=$(_i13_backup_dir "$_i13_id")
        [ "$(_i13_backup_value "$_i13_d" LOCKED)" = 1 ] && continue
        _i13_index=$((_i13_index+1));_i13_old=0
        [ "$_i13_days" -gt 0 ] && [ "$((_i13_nowv-_i13_created))" -gt $((_i13_days*86400)) ] && _i13_old=1
        if [ "$_i13_index" -gt "$_i13_count" ] || [ "$_i13_old" = 1 ];then rm -rf "$_i13_d" && _i13_pruned=$((_i13_pruned+1));fi
    done
    return "$_i13_pruned"
}
# integrity13_backup_prune：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
integrity13_backup_prune(){ _i13_backup_prune_inner;_i13_n=$?;printf 'PRUNED=%s\n' "$_i13_n";return 0; }
# integrity13_backup_retention：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
integrity13_backup_retention(){
    if [ "$#" -gt 0 ];then
        case "${1:-}" in ''|*[!0-9]*|0)return 2;;esac
        case "${2:-}" in ''|*[!0-9]*)return 2;;esac
        [ "$1" -le 100 ] && [ "$2" -le 3650 ] || return 2
        (umask 077;mkdir -p "$I13_ROOT";printf 'COUNT=%s\nDAYS=%s\nAUTO=%s\n' "$1" "$2" "$(_i13_profile_value "$I13_ROOT/settings" AUTO)" > "$I13_ROOT/settings.$$" && mv -f "$I13_ROOT/settings.$$" "$I13_ROOT/settings") || return 1
    fi
    _i13_count=$(_i13_profile_value "$I13_ROOT/settings" COUNT);_i13_days=$(_i13_profile_value "$I13_ROOT/settings" DAYS)
    [ -n "$_i13_count" ] || _i13_count=10;[ -n "$_i13_days" ] || _i13_days=30
    printf 'COUNT=%s DAYS=%s\n' "$_i13_count" "$_i13_days"
}
# integrity13_backup_auto：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
integrity13_backup_auto(){
    case "${1:-}" in on)_i13_v=1;;off)_i13_v=0;;*)return 2;;esac
    _i13_count=$(_i13_profile_value "$I13_ROOT/settings" COUNT);_i13_days=$(_i13_profile_value "$I13_ROOT/settings" DAYS)
    [ -n "$_i13_count" ] || _i13_count=10;[ -n "$_i13_days" ] || _i13_days=30
    (umask 077;mkdir -p "$I13_ROOT";printf 'COUNT=%s\nDAYS=%s\nAUTO=%s\n' "$_i13_count" "$_i13_days" "$_i13_v" > "$I13_ROOT/settings.$$" && mv -f "$I13_ROOT/settings.$$" "$I13_ROOT/settings") || return 1
    printf 'AUTO=%s\n' "$_i13_v"
}
# integrity13_backup_history：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
integrity13_backup_history(){ [ -f "$I13_ROOT/backup.history" ] && cat "$I13_ROOT/backup.history";return 0; }
# integrity13_backup_clear：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
integrity13_backup_clear(){
    case "${1:-unlocked}" in unlocked|all)_i13_mode=${1:-unlocked};_i13_confirm=$2;;*)_i13_error invalid_scope 2;return 2;;esac
    _i13_yes "$_i13_confirm" || return $?
    _i13_n=0
    for _i13_d in "$I13_ROOT/backups"/*;do
        [ -d "$_i13_d" ] || continue;_i13_safe "${_i13_d##*/}" || continue
        [ "$_i13_mode" = all ] || [ "$(_i13_backup_value "$_i13_d" LOCKED)" != 1 ] || continue
        rm -rf "$_i13_d" && _i13_n=$((_i13_n+1))
    done
    printf 'CLEARED=%s\n' "$_i13_n"
}
# integrity13_upgrade_backup：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
integrity13_upgrade_backup(){ integrity13_backup_create upgrade "${1:-upgrade}"; }
# integrity13_pre_repair_backup：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
integrity13_pre_repair_backup(){ integrity13_backup_create pre-repair "${1:-repair}"; }

# ---------------- strict, credential-free local JSON ----------------
_i13_json_normalize(){
    awk '
    function ws(){while(substr(s,p,1)~/[ \t\r\n]/)p++}
    function string(   c,e,k){if(substr(s,p,1)!="\"")return 0;p++;k=""
      while(p<=length(s)){c=substr(s,p,1);if(c=="\""){p++;return 1}
        if(c=="\\"){p++;e=substr(s,p,1);if(e!~/["\\\/bfnrtu]/){return 0}
          if(e=="u"){if(substr(s,p+1,4)!~/^[0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f]$/)return 0;p+=4}
          p++;continue}
        if(c~/[[:cntrl:]]/)return 0;p++}return 0}
    function number(   r){r=substr(s,p);if(!match(r,/^-?(0|[1-9][0-9]*)(\.[0-9]+)?([eE][+-]?[0-9]+)?/))return 0;p+=RLENGTH;return 1}
    function value(){ws();if(++nodes>8192||++depth>64)return 0
      c=substr(s,p,1);ok=0
      if(c=="{")ok=object();else if(c=="[")ok=array();else if(c=="\"")ok=string();
      else if(substr(s,p,4)=="true"){p+=4;ok=1}else if(substr(s,p,5)=="false"){p+=5;ok=1}
      else if(substr(s,p,4)=="null"){p+=4;ok=1}else ok=number();depth--;return ok}
    function object(   keystart,key){p++;ws();if(substr(s,p,1)=="}"){p++;return 1}
      while(p<=length(s)){ws();keystart=p;if(!string())return 0;
        key=substr(s,keystart,p-keystart);if(key~/\\/)return 0
        if(tolower(key)~/\"[^\"]*(password|passwd|token|secret|credential|private.?key|session|cookie|auth.?key|api.?hash|adb.?key)[^\"]*\"/)return 0
        ws();if(substr(s,p,1)!=":")return 0;p++;if(!value())return 0;ws();c=substr(s,p,1);p++;
        if(c=="}")return 1;if(c!=",")return 0}return 0}
    function array(){p++;ws();if(substr(s,p,1)=="]"){p++;return 1}
      while(p<=length(s)){if(!value())return 0;ws();c=substr(s,p,1);p++;if(c=="]")return 1;if(c!=",")return 0}return 0}
    {s=s $0 "\n"}END{p=1;nodes=0;depth=0;if(!value())exit 1;ws();if(p<=length(s))exit 1;
      ins=0;esc=0;out="";for(i=1;i<=length(s);i++){c=substr(s,i,1)
        if(ins){out=out c;if(esc)esc=0;else if(c=="\\")esc=1;else if(c=="\"")ins=0}
        else if(c=="\""){ins=1;out=out c}else if(c!~/[ \t\r\n]/)out=out c}
      printf "%s\n",out}'
}
_i13_json_items(){ # normalized object/array -> key<TAB>item (array key is item)
    awk '
    function emit(x,   key,c,j,colon){if(kind=="{"){ins=0;esc=0;colon=0;for(j=1;j<=length(x);j++){c=substr(x,j,1);if(ins){if(esc)esc=0;else if(c=="\\")esc=1;else if(c=="\"")ins=0}else if(c=="\"")ins=1;else if(c==":"){colon=j;break}}key=substr(x,1,colon-1)}else key=x;printf "%s\t%s\n",key,x}
    NR==1{ins=esc=depth=0;start=2;kind=substr($0,1,1);n=length($0)
    for(i=2;i<n;i++){c=substr($0,i,1)
      if(ins){if(esc)esc=0;else if(c=="\\")esc=1;else if(c=="\"")ins=0;continue}
      if(c=="\""){ins=1;continue}if(c=="{"||c=="[")depth++;if(c=="}"||c=="]")depth--;
      if(c==","&&depth==0){emit(substr($0,start,i-start));start=i+1}
    }
    if(n>2)emit(substr($0,start,n-start))}' "$1"
}
_i13_json_merge(){ # existing imported output; generic object/array union
    _i13_a=$1;_i13_b=$2;_i13_out=$3
    _i13_ca=$(head -c1 "$_i13_a");_i13_cb=$(head -c1 "$_i13_b")
    if [ "$_i13_ca" != "$_i13_cb" ] || { [ "$_i13_ca" != '{' ] && [ "$_i13_ca" != '['; };then cp "$_i13_a" "$_i13_out";return;fi
    _i13_ia="$_i13_out.a.items";_i13_ib="$_i13_out.b.items"
    _i13_json_items "$_i13_a" > "$_i13_ia" && _i13_json_items "$_i13_b" > "$_i13_ib" || return 1
    awk -F '\t' -v kind="$_i13_ca" 'NR==FNR{a[NR]=$0;seen[$1]=1;n=NR;next}!seen[$1]{a[++n]=$0;seen[$1]=1}
      END{printf "%s",kind=="{"?"{":"[";for(i=1;i<=n;i++){split(a[i],p,"\t");printf "%s%s",i==1?"":",",p[2]}printf "%s\n",kind=="{"?"}":"]"}' "$_i13_ia" "$_i13_ib" > "$_i13_out"
    rm -f "$_i13_ia" "$_i13_ib"
}

# ---------------- self-describing multi-user migration ----------------
_i13_migration_dir(){ printf '%s/migrations/%s' "$I13_ROOT" "$1"; }
# _i13_archive_path_ok：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
_i13_archive_path_ok(){
    case "$1" in
      device/profile)return 0;;
      module/*/*|local/*/*)
        case "$1" in *..*|*//*|*' '*|*[!A-Za-z0-9_./-]*)return 1;;esac
        _i13_rest=${1#*/};_i13_uid=${_i13_rest%%/*};_i13_file=${_i13_rest#*/}
        _i13_uid "$_i13_uid" || return 1
        case "$1" in module/*)_i13_backup_file "$_i13_file" || [ "$_i13_file" = __absent__ ];;local/*)_i13_kind "$_i13_file";;*)return 1;;esac
        return $?;;
      *)return 1;;
    esac
}
_i13_archive_add(){ # output logical-path source
    [ -f "$3" ] && [ ! -L "$3" ] || return 1
    _i13_data=$(_i13_b64 "$3") || return 1
    printf 'E %s %s\n' "$2" "$_i13_data" >> "$1" || return 1
    [ "$(_i13_size "$1")" -le "$I13_MAX_BYTES" ] || return 1
}
integrity13_migrate_open(){ (
    umask 077;_i13_id "${1:-}" || { _i13_error invalid_migration_id 2;exit 2; }
    _i13_d=$(_i13_migration_dir "$1");[ ! -e "$_i13_d" ] || { _i13_error migration_exists 4;exit 4; }
    mkdir -p "$_i13_d" || exit 1;: > "$_i13_d/data.b64" || exit 1
    printf 'MIGRATION=%s\n' "$1"
); }
integrity13_migrate_part(){ (
    umask 077
    _i13_id "${1:-}" || exit 2
    case "${2:-}" in ''|*[!0-9]*)exit 2;;esac
    case "${3:-}" in ''|*[!A-Za-z0-9+/=]*)exit 2;;esac
    [ "${#3}" -le 48000 ] || exit 2
    _i13_d=$(_i13_migration_dir "$1");[ -f "$_i13_d/data.b64" ] || exit 2
    [ "$(_i13_size "$_i13_d/data.b64")" = "$2" ] || { _i13_error offset_mismatch 3;exit 3; }
    [ "$2" -lt 24000000 ] || exit 2
    printf '%s' "$3" >> "$_i13_d/data.b64" || exit 1
    printf 'PART=%s\n' "$(_i13_size "$_i13_d/data.b64")"
); }
# _i13_archive_decode：把存储或传输用的文本还原成程序可以处理的值。遇到错误格式需要保留失败结果。
_i13_archive_decode(){ # id
    (
    set +f;umask 077
    _i13_d=$(_i13_migration_dir "$1");_i13_raw="$_i13_d/archive.i13"
    base64 -d < "$_i13_d/data.b64" > "$_i13_raw" || exit 2
    [ "$(_i13_size "$_i13_raw")" -le "$I13_MAX_BYTES" ] || exit 2
    IFS= read -r _i13_header < "$_i13_raw" || { _i13_error empty_archive 2;exit 2; }
    case "$_i13_header" in *adb-vault-1*)printf 'ENCRYPTED=1\n';exit 6;;'{'*)printf 'LEGACY_JSON=1\n';exit 6;;ADB-I13-1);;*)exit 2;;esac
    rm -rf "$_i13_d/payload";mkdir -p "$_i13_d/payload/module" "$_i13_d/payload/local" "$_i13_d/payload/device" || exit 1
    : > "$_i13_d/seen"
    while IFS=' ' read -r _i13_tag _i13_path _i13_data _i13_extra || [ -n "$_i13_tag" ];do
        if [ "$_i13_tag" = ADB-I13-1 ] && [ -z "$_i13_path" ];then continue;fi
        [ "$_i13_tag" = E ] && [ -n "$_i13_path" ] && [ -z "$_i13_extra" ] || { _i13_error invalid_archive_row 2;exit 2; }
        _i13_archive_path_ok "$_i13_path" || { _i13_error invalid_archive_path 2;exit 2; }
        if grep -Fxq "$_i13_path" "$_i13_d/seen";then _i13_error duplicate_archive_path 2;exit 2;fi
        printf '%s\n' "$_i13_path" >> "$_i13_d/seen"
        case "$_i13_data" in *[!A-Za-z0-9+/=]*)_i13_error invalid_archive_base64 2;exit 2;;esac
        _i13_out="$_i13_d/payload/$_i13_path";mkdir -p "${_i13_out%/*}" || exit 1
        if [ -n "$_i13_data" ];then printf '%s' "$_i13_data" | base64 -d > "$_i13_out" || { _i13_error decode_failed 2;exit 2; };else : > "$_i13_out";fi
        case "$_i13_path" in local/*)
            if ! _i13_json_normalize < "$_i13_out" > "$_i13_out.norm";then _i13_error invalid_local_json 2;exit 2;fi
            mv -f "$_i13_out.norm" "$_i13_out" || exit 1;;
        esac
    done < "$_i13_raw"
    [ -f "$_i13_d/payload/device/profile" ] || : > "$_i13_d/payload/device/profile"
    )
}
integrity13_migrate_end(){
    _i13_id "${1:-}" || return 2
    case "${2:-}" in ''|*[!0-9]*)return 2;;esac
    case "${3:-}" in ''|*[!0-9a-f]*)return 2;;esac;[ "${#3}" = 64 ] || return 2
    _i13_d=$(_i13_migration_dir "$1");[ -f "$_i13_d/data.b64" ] || return 2
    _i13_tmp="$_i13_d/end.$$";base64 -d < "$_i13_d/data.b64" > "$_i13_tmp" || return 2
    [ "$(_i13_size "$_i13_tmp")" = "$2" ] || { rm -f "$_i13_tmp";return 2; }
    [ "$(_i13_hash "$_i13_tmp")" = "$3" ] || { rm -f "$_i13_tmp";return 1; }
    [ "$(_i13_size "$_i13_tmp")" -le "$I13_MAX_BYTES" ] || { rm -f "$_i13_tmp";return 2; }
    _i13_head=$(head -c 4096 "$_i13_tmp" 2>/dev/null)
    case "$_i13_head" in
        *adb-vault-1*)rm -f "$_i13_tmp";printf 'ENCRYPTED=1\n';return 6;;
        \{*)rm -f "$_i13_tmp";printf 'LEGACY_JSON=1\n';return 6;;
    esac
    rm -f "$_i13_tmp"
    _i13_archive_decode "$1" || return $?
    printf 'MIGRATION=%s VALID=1\n' "$1"
}
# integrity13_migrate_cancel：结束当前工作或清理旧状态。检查操作针对的是页面、临时数据还是持久配置。
integrity13_migrate_cancel(){ _i13_id "${1:-}" || return 2;rm -rf "$(_i13_migration_dir "$1")" && echo OK; }
_i13_json_stdin(){
    _i13_out=$1;_i13_tmp="$_i13_out.in.$$"
    cat > "$_i13_tmp" || return 1
    _i13_n=$(_i13_size "$_i13_tmp") || { rm -f "$_i13_tmp";return 1; }
    if [ "$_i13_n" -gt "$I13_MAX_BYTES" ];then rm -f "$_i13_tmp";return 2;fi
    _i13_json_normalize < "$_i13_tmp" > "$_i13_out";_i13_rc=$?
    rm -f "$_i13_tmp";return "$_i13_rc"
}
integrity13_migrate_local(){
    _i13_id "${1:-}" && _i13_uid "${2:-}" && _i13_kind "${3:-}" || return 2
    _i13_d="$I13_ROOT/local-export/$1/$2";mkdir -p "$_i13_d" || return 1
    _i13_json_stdin "$_i13_d/$3.json" || return 2
    printf 'LOCAL=%s USER=%s KIND=%s\n' "$1" "$2" "$3"
}
integrity13_migrate_live(){
    _i13_uid "${1:-}" && _i13_kind "${2:-}" || return 2
    _i13_d="$I13_ROOT/local-live/$1";mkdir -p "$_i13_d" || return 1
    _i13_json_stdin "$_i13_d/$2.json" || return 2
    echo OK
}
# integrity13_migrate_export：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
integrity13_migrate_export(){ (
    set +f;umask 077
    _i13_id "${1:-}" || exit 2
    _i13_users=${2:-all}
    _i13_d="$I13_ROOT/exports";mkdir -p "$_i13_d" || exit 1
    _i13_out="$_i13_d/$1.i13";_i13_tmp="$_i13_out.$$"
    printf 'ADB-I13-1\n' > "$_i13_tmp" || exit 1
    integrity13_device_detect > "$_i13_d/device.$$" || exit 1
    _i13_archive_add "$_i13_tmp" device/profile "$_i13_d/device.$$" || exit 1;rm -f "$_i13_d/device.$$"
    if [ "$_i13_users" = all ];then
        _i13_users=0
        for _i13_p in "$DATA_DIR/history9"/space.* "$I13_ROOT/local-export/$1"/*;do
            [ -d "$_i13_p" ] || continue;_i13_u=${_i13_p##*.};_i13_uid "$_i13_u" || continue
            case ",$_i13_users," in *",$_i13_u,"*);;*)_i13_users="$_i13_users,$_i13_u";;esac
        done
    fi
    _i13_oldifs=$IFS;IFS=,
    for _i13_u in $_i13_users;do
        IFS=$_i13_oldifs;_i13_uid "$_i13_u" || { rm -f "$_i13_tmp";exit 2; }
        if [ "$_i13_u" = 0 ];then _i13_src=$DATA_DIR
        else _i13_src="$DATA_DIR/history9/space.$_i13_u";[ -d "$_i13_src" ] || continue;_i13_snapshot_verify "$_i13_src" || { rm -f "$_i13_tmp";exit 1; };fi
        : > "$_i13_d/absent.$$"
        for _i13_f in $I13_BACKUP_FILES;do
            if [ -f "$_i13_src/$_i13_f" ];then _i13_archive_add "$_i13_tmp" "module/$_i13_u/$_i13_f" "$_i13_src/$_i13_f" || { rm -f "$_i13_tmp";exit 1; }
            else printf '%s\n' "$_i13_f" >> "$_i13_d/absent.$$";fi
        done
        _i13_archive_add "$_i13_tmp" "module/$_i13_u/__absent__" "$_i13_d/absent.$$" || exit 1;rm -f "$_i13_d/absent.$$"
        for _i13_k in $I13_LOCAL_KINDS;do
            [ -f "$I13_ROOT/local-export/$1/$_i13_u/$_i13_k.json" ] || continue
            _i13_archive_add "$_i13_tmp" "local/$_i13_u/$_i13_k" "$I13_ROOT/local-export/$1/$_i13_u/$_i13_k.json" || { rm -f "$_i13_tmp";exit 1; }
        done
        IFS=,
    done
    IFS=$_i13_oldifs;mv -f "$_i13_tmp" "$_i13_out" || exit 1
    printf 'MIGRATION=%s BYTES=%s SHA256=%s\n' "$1" "$(_i13_size "$_i13_out")" "$(_i13_hash "$_i13_out")"
); }
integrity13_migrate_chunk(){
    _i13_id "${1:-}" || return 2
    case "${2:-0}" in *[!0-9]*)return 2;;esac
    case "${3:-}" in ''|*[!0-9]*|0)return 2;;esac;[ "$3" -le 48000 ] || return 2
    _i13_f="$I13_ROOT/exports/$1.i13";[ -f "$_i13_f" ] || return 2
    # OFFSET/NEXT count encoded bytes, exactly like migrate13-part data.b64.
    _i13_total=$(_i13_b64 "$_i13_f" | wc -c | tr -d ' \r\n');[ "$2" -le "$_i13_total" ] || return 2
    _i13_chunk=$(_i13_b64 "$_i13_f" | dd bs=1 skip="$2" count="$3" 2>/dev/null) || return 1
    _i13_next=$(($2+${#_i13_chunk}));[ "$_i13_next" -lt "$_i13_total" ] || _i13_next=-
    printf 'BASE64=%s NEXT=%s\n' "$_i13_chunk" "$_i13_next"
}

# ---------------- device profiles ----------------
_i13_device_clean(){
    _i13_compact=$(printf '%s' "$1" | tr -d ' ')
    case "$_i13_compact" in ''|*[!A-Za-z0-9_.+\(\)/-]*)printf unknown;;*)printf '%.80s' "$1";;esac
}
integrity13_device_detect(){
    if [ "${INTEGRITY13_DEVICE_PROBE:-1}" = 1 ] && command -v getprop >/dev/null 2>&1;then
        _i13_model=$(getprop ro.product.model 2>/dev/null);_i13_device=$(getprop ro.product.device 2>/dev/null);_i13_brand=$(getprop ro.product.brand 2>/dev/null);_i13_sdk=$(getprop ro.build.version.sdk 2>/dev/null)
    else _i13_model=;_i13_device=;_i13_brand=;_i13_sdk=;fi
    _i13_model=${INTEGRITY13_DEVICE_MODEL:-$_i13_model};_i13_device=${INTEGRITY13_DEVICE_NAME:-$_i13_device};_i13_brand=${INTEGRITY13_DEVICE_BRAND:-$_i13_brand};_i13_sdk=${INTEGRITY13_DEVICE_SDK:-$_i13_sdk}
    case "$_i13_sdk" in ''|*[!0-9]*)_i13_sdk=unknown;;esac
    printf 'MODEL=%s\nDEVICE=%s\nBRAND=%s\nSDK=%s\nABI=%s\n' "$(_i13_device_clean "${_i13_model:-unknown}")" "$(_i13_device_clean "${_i13_device:-unknown}")" "$(_i13_device_clean "${_i13_brand:-unknown}")" "$_i13_sdk" "$(_i13_device_clean "${INTEGRITY13_DEVICE_ABI:-$(uname -m 2>/dev/null)}")"
}
_i13_profile_value(){ sed -n "s/^$2=//p" "$1" 2>/dev/null | head -n1; }
_i13_device_compare_file(){
    _i13_file=$1;[ -f "$_i13_file" ] || return 2
    _i13_cur="$I13_ROOT/device.current.$$";mkdir -p "$I13_ROOT" || return 1;integrity13_device_detect > "$_i13_cur" || return 1
    _i13_bad=;_i13_warn=0
    for _i13_key in MODEL DEVICE ABI;do
        _i13_old=$(_i13_profile_value "$_i13_file" "$_i13_key");_i13_new=$(_i13_profile_value "$_i13_cur" "$_i13_key")
        [ -z "$_i13_old" ] || [ "$_i13_old" = unknown ] || [ "$_i13_new" = unknown ] || [ "$_i13_old" = "$_i13_new" ] || _i13_bad=$_i13_key
    done
    _i13_old=$(_i13_profile_value "$_i13_file" SDK);_i13_new=$(_i13_profile_value "$_i13_cur" SDK)
    case "$_i13_old:$_i13_new" in *[!0-9:]*);;*)[ "$_i13_new" -ge "$_i13_old" ] || _i13_bad=SDK;;esac
    _i13_old=$(_i13_profile_value "$_i13_file" BRAND);_i13_new=$(_i13_profile_value "$_i13_cur" BRAND)
    [ -z "$_i13_old" ] || [ "$_i13_old" = unknown ] || [ "$_i13_old" = "$_i13_new" ] || _i13_warn=1
    rm -f "$_i13_cur"
    if [ -n "$_i13_bad" ];then printf 'INCOMPATIBLE=%s\n' "$_i13_bad";return 3;fi
    printf 'COMPATIBLE=1 WARNINGS=%s\n' "$_i13_warn";return 0
}
# integrity13_device_store：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
integrity13_device_store(){
    _i13_safe "${1:-}" || return 2
    mkdir -p "$I13_ROOT/devices" || return 1
    integrity13_device_detect > "$I13_ROOT/devices/$1.profile.$$" && mv -f "$I13_ROOT/devices/$1.profile.$$" "$I13_ROOT/devices/$1.profile" || return 1
    printf 'DEVICE=%s\n' "$1"
}
integrity13_device_compare(){ _i13_safe "${1:-}" || return 2;_i13_device_compare_file "$I13_ROOT/devices/$1.profile"; }

# ---------------- migration diff and per-store application ----------------
_i13_selected(){ case ",$1," in *",$2,"*)return 0;;*)return 1;;esac; }
_i13_part_file(){
    case "$1" in
      applist.txt)printf applist;;scenes.v1|timings.v1|presets13.v1|scene13.v1)printf scenes;;automation.v1|context.v1|calendar.v1|calendar13.v1|windows.v1|groups.v1|alerts.v1|limits.v1|chains.v1|users.v1|sched13.v1|catchup.v1)printf rules;;*)printf module;;esac
}
# _i13_file_hash：计算或比较内容摘要，帮助发现文件改变或传输不完整。
_i13_file_hash(){ [ -f "$1" ] && _i13_hash "$1" || printf -- '-'; }
integrity13_migrate_diff(){
    _i13_id "${1:-}" || return 2
    _i13_d=$(_i13_migration_dir "$1");[ -d "$_i13_d/payload" ] || return 2
    _i13_users=${2:-all}
    if [ "$_i13_users" = all ];then _i13_users=$(sed -n -e 's#^module/\([0-9]*\)/.*#\1#p' -e 's#^local/\([0-9]*\)/.*#\1#p' "$_i13_d/seen" | sort -nu | awk '{printf "%s%s",s,$0;s=","}');fi
    _i13_oldifs=$IFS;IFS=,
    for _i13_u in $_i13_users;do
        IFS=$_i13_oldifs;_i13_uid "$_i13_u" || return 2
        for _i13_f in $I13_BACKUP_FILES;do
            if [ "$_i13_u" = 0 ];then _i13_old="$DATA_DIR/$_i13_f";else _i13_old="$DATA_DIR/history9/space.$_i13_u/$_i13_f";fi
            _i13_new="$_i13_d/payload/module/$_i13_u/$_i13_f"
            if grep -Fxq "$_i13_f" "$_i13_d/payload/module/$_i13_u/__absent__" 2>/dev/null;then _i13_new=;fi
            _i13_oh=$(_i13_file_hash "$_i13_old");_i13_nh=$(_i13_file_hash "$_i13_new")
            [ "$_i13_oh" = "$_i13_nh" ] || printf 'CHANGE=%s/module/%s OLD=%s NEW=%s\n' "$_i13_u" "$_i13_f" "$_i13_oh" "$_i13_nh"
        done
        for _i13_k in $I13_LOCAL_KINDS;do
            _i13_new="$_i13_d/payload/local/$_i13_u/$_i13_k";[ -f "$_i13_new" ] || continue
            _i13_old="$I13_ROOT/local-live/$_i13_u/$_i13_k.json";_i13_oh=$(_i13_file_hash "$_i13_old");_i13_nh=$(_i13_hash "$_i13_new")
            [ "$_i13_oh" = "$_i13_nh" ] || printf 'CHANGE=%s/%s OLD=%s NEW=%s\n' "$_i13_u" "$_i13_k" "$_i13_oh" "$_i13_nh"
        done
        IFS=,
    done
    IFS=$_i13_oldifs
}
_i13_merge_text(){ # old new output: existing first, exact-line dedupe
    if [ ! -f "$1" ];then cp "$2" "$3";return;fi
    awk 'NR==FNR{a[$0]=1;print;next}!a[$0]++{print}' "$1" "$2" > "$3"
}
_i13_apply_profile_user(){ # uid mode parts migration-payload
    (
    set +f;umask 077
    _i13_u=$1;_i13_mode=$2;_i13_parts=$3;_i13_payload=$4
    _i13_base="$DATA_DIR/history9";_i13_dest="$_i13_base/space.$_i13_u"
    mkdir -p "$_i13_base" || exit 1
    _i13_tmp="$_i13_base/.i13.$_i13_u.$$";rm -rf "$_i13_tmp";mkdir "$_i13_tmp" || exit 1
    trap 'rm -rf "$_i13_tmp"' EXIT
    if [ -d "$_i13_dest" ];then
        _i13_snapshot_verify "$_i13_dest" || exit 1
        for _i13_f in "$_i13_dest"/*;do [ -f "$_i13_f" ] && cp "$_i13_f" "$_i13_tmp/";done
        [ ! -f "$_i13_dest/absent.list" ] || cp "$_i13_dest/absent.list" "$_i13_tmp/"
    else : > "$_i13_tmp/absent.list";fi
    for _i13_f in $I13_BACKUP_FILES;do
        _i13_part=$(_i13_part_file "$_i13_f");_i13_selected "$_i13_parts" "$_i13_part" || continue
        _i13_new="$_i13_payload/module/$_i13_u/$_i13_f";_i13_absent=0
        grep -Fxq "$_i13_f" "$_i13_payload/module/$_i13_u/__absent__" 2>/dev/null && _i13_absent=1
        [ -f "$_i13_new" ] || [ "$_i13_absent" = 1 ] || continue
        if [ "$_i13_absent" = 1 ];then
            if [ "$_i13_mode" != incremental ];then
                rm -f "$_i13_tmp/$_i13_f" || exit 1
                (grep -Fxv "$_i13_f" "$_i13_tmp/absent.list" || :) > "$_i13_tmp/a" && mv "$_i13_tmp/a" "$_i13_tmp/absent.list" || exit 1
                printf '%s\n' "$_i13_f" >> "$_i13_tmp/absent.list" || exit 1
            fi
        elif [ "$_i13_mode" = incremental ];then
            case " $I13_MERGE_FILES " in *" $_i13_f "*)_i13_merge_text "$_i13_tmp/$_i13_f" "$_i13_new" "$_i13_tmp/m" && mv "$_i13_tmp/m" "$_i13_tmp/$_i13_f";;*)[ -f "$_i13_tmp/$_i13_f" ] || cp "$_i13_new" "$_i13_tmp/$_i13_f";;esac
            (grep -Fxv "$_i13_f" "$_i13_tmp/absent.list" || :) > "$_i13_tmp/a" && mv "$_i13_tmp/a" "$_i13_tmp/absent.list" || exit 1
        else cp "$_i13_new" "$_i13_tmp/$_i13_f" || exit 1;(grep -Fxv "$_i13_f" "$_i13_tmp/absent.list" || :) > "$_i13_tmp/a" && mv "$_i13_tmp/a" "$_i13_tmp/absent.list" || exit 1;fi
    done
    printf 'CREATED=%s\nREASON=%s\n' "$(_i13_now)" "$(_i13_note migrate13)" > "$_i13_tmp/info"
    (cd "$_i13_tmp" && sha256sum ./* > .digest) || exit 1
    _i13_old="$_i13_base/prev.$_i13_u";rm -rf "$_i13_old"
    if [ -d "$_i13_dest" ];then mv "$_i13_dest" "$_i13_old" || exit 1;fi
    if mv "$_i13_tmp" "$_i13_dest";then trap - EXIT;exit 0;fi
    [ ! -d "$_i13_old" ] || mv "$_i13_old" "$_i13_dest";exit 1
    )
}
_i13_apply_current(){ # txn-id uid mode parts payload
    _i13_tx=$1;_i13_u=$2;_i13_mode=$3;_i13_parts=$4;_i13_payload=$5
    _i13_selected=
    for _i13_f in $I13_BACKUP_FILES;do
        _i13_selected "$_i13_parts" "$(_i13_part_file "$_i13_f")" || continue
        if [ "$_i13_mode" = incremental ] && grep -Fxq "$_i13_f" "$_i13_payload/module/$_i13_u/__absent__" 2>/dev/null;then continue;fi
        [ -f "$_i13_payload/module/$_i13_u/$_i13_f" ] || grep -Fxq "$_i13_f" "$_i13_payload/module/$_i13_u/__absent__" 2>/dev/null || continue
        _i13_selected="$_i13_selected $_i13_f"
    done
    [ -n "$_i13_selected" ] || return 0
    integrity13_txn_begin "$_i13_tx" migrate13 $_i13_selected >/dev/null || return $?
    for _i13_f in $_i13_selected;do
        _i13_new="$_i13_payload/module/$_i13_u/$_i13_f"
        if grep -Fxq "$_i13_f" "$_i13_payload/module/$_i13_u/__absent__" 2>/dev/null;then
            [ "$_i13_mode" = incremental ] || integrity13_txn_stage_absent "$_i13_tx" "$_i13_f" >/dev/null || return $?
        elif [ "$_i13_mode" = incremental ];then
            case " $I13_MERGE_FILES " in *" $_i13_f "*)_i13_merge_text "$DATA_DIR/$_i13_f" "$_i13_new" "$_i13_payload/merge.$$" || return 1;;*)if [ -f "$DATA_DIR/$_i13_f" ];then cp "$DATA_DIR/$_i13_f" "$_i13_payload/merge.$$";else cp "$_i13_new" "$_i13_payload/merge.$$";fi;;esac
            integrity13_txn_stage "$_i13_tx" "$_i13_f" < "$_i13_payload/merge.$$" >/dev/null || return $?;rm -f "$_i13_payload/merge.$$"
        else integrity13_txn_stage "$_i13_tx" "$_i13_f" < "$_i13_new" >/dev/null || return $?;fi
    done
    integrity13_txn_validate "$_i13_tx" >/dev/null || return $?
    integrity13_txn_commit "$_i13_tx" YES >/dev/null
}
integrity13_migrate_import(){ (
    set +f;umask 077
    _i13_id "${1:-}" || exit 2
    case "${2:-}" in replace|incremental|batch|partial);;*)exit 2;;esac
    _i13_yes "${3:-}" || exit $?
    _i13_users=${4:-all};_i13_parts=${5:-module,applist,rules,scenes,preferences,history,appearance}
    _i13_d=$(_i13_migration_dir "$1");[ -d "$_i13_d/payload" ] || exit 2
    _i13_device_compare_file "$_i13_d/payload/device/profile" >/dev/null || { printf 'SKIPPED=device\n';exit 3; }
    if [ "$_i13_users" = all ];then _i13_users=$(sed -n 's#^module/\([0-9]*\)/.*#\1#p;s#^local/\([0-9]*\)/.*#\1#p' "$_i13_d/seen" | sort -nu | awk '{printf "%s%s",s,$0;s=","}');fi
    _i13_results="$I13_ROOT/results/$1";rm -rf "$_i13_results";mkdir -p "$_i13_results" || exit 1
    _i13_applied=0;_i13_skipped=0;_i13_oldifs=$IFS;IFS=,
    for _i13_u in $_i13_users;do
        IFS=$_i13_oldifs;_i13_uid "$_i13_u" || { _i13_skipped=$((_i13_skipped+1));continue; }
        if [ -d "$_i13_d/payload/module/$_i13_u" ];then
            if [ "$_i13_u" = 0 ];then _i13_tx=$(_i13_new_id "$1$_i13_u");_i13_apply_current "$_i13_tx" "$_i13_u" "$2" "$_i13_parts" "$_i13_d/payload"
            else _i13_apply_profile_user "$_i13_u" "$2" "$_i13_parts" "$_i13_d/payload";fi
            if [ "$?" = 0 ];then _i13_applied=$((_i13_applied+1));else _i13_skipped=$((_i13_skipped+1));fi
        fi
        for _i13_k in $I13_LOCAL_KINDS;do
            _i13_selected "$_i13_parts" "$_i13_k" || continue
            _i13_new="$_i13_d/payload/local/$_i13_u/$_i13_k";[ -f "$_i13_new" ] || continue
            mkdir -p "$_i13_results/$_i13_u" || exit 1
            if [ "$2" = incremental ] && [ -f "$I13_ROOT/local-live/$_i13_u/$_i13_k.json" ];then
                _i13_json_merge "$I13_ROOT/local-live/$_i13_u/$_i13_k.json" "$_i13_new" "$_i13_results/$_i13_u/$_i13_k.json" || { _i13_skipped=$((_i13_skipped+1));continue; }
            else cp "$_i13_new" "$_i13_results/$_i13_u/$_i13_k.json" || { _i13_skipped=$((_i13_skipped+1));continue; };fi
            _i13_json_normalize < "$_i13_results/$_i13_u/$_i13_k.json" > "$_i13_results/check.$$" && mv -f "$_i13_results/check.$$" "$_i13_results/$_i13_u/$_i13_k.json" || exit 2
            _i13_applied=$((_i13_applied+1))
        done
        IFS=,
    done
    IFS=$_i13_oldifs
    printf 'IMPORT=%s APPLIED=%s SKIPPED=%s LOCAL=%s\n' "$1" "$_i13_applied" "$_i13_skipped" "$1"
    [ "$_i13_skipped" = 0 ] || exit 5
); }
integrity13_migrate_result(){
    _i13_id "${1:-}" && _i13_uid "${2:-}" && _i13_kind "${3:-}" || return 2
    _i13_f="$I13_ROOT/results/$1/$2/$3.json";[ -f "$_i13_f" ] || return 2
    _i13_json_normalize < "$_i13_f" || return 1
}
integrity13_migrate_legacy(){ # Existing history9/archive14 formats remain readable.
    case "${1:-}" in undo[1-5]|redo[1-5]|space.[0-9]*|prev.[0-9]*|joint.*|import);;*)return 2;;esac
    case "$1" in *[!A-Za-z0-9._-]*)return 2;;esac
    _i13_src="$DATA_DIR/history9/$1";[ "$1" = import ] && _i13_src="$DATA_DIR/history9/pending"
    _i13_snapshot_verify "$_i13_src" || return 1
    _i13_yes "${2:-}" || return $?
    _i13_tx=$(_i13_new_id legacy);integrity13_txn_begin "$_i13_tx" legacy $I13_CONFIG_FILES >/dev/null || return $?
    for _i13_f in $I13_CONFIG_FILES;do
        if [ -f "$_i13_src/$_i13_f" ];then integrity13_txn_stage "$_i13_tx" "$_i13_f" < "$_i13_src/$_i13_f" >/dev/null || return $?
        elif [ -f "$_i13_src/absent.$_i13_f" ] || grep -Fxq "$_i13_f" "$_i13_src/absent.list" 2>/dev/null;then integrity13_txn_stage_absent "$_i13_tx" "$_i13_f" >/dev/null || return $?
        else integrity13_txn_stage "$_i13_tx" "$_i13_f" < "$DATA_DIR/$_i13_f" >/dev/null 2>&1 || integrity13_txn_stage_absent "$_i13_tx" "$_i13_f" >/dev/null || return $?;fi
    done
    integrity13_txn_validate "$_i13_tx" >/dev/null && integrity13_txn_commit "$_i13_tx" YES
}

# ---------------- owned Android settings and pending tasks ----------------
# _i13_setting_ok：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
_i13_setting_ok(){
    case "$1" in global|system|secure);;*)return 1;;esac
    case "$2" in adb_enabled|adb_wifi_enabled|development_settings_enabled|stay_on_while_plugged_in)return 0;;*)return 1;;esac
}
_i13_state_dir(){ printf '%s/states/%s' "$I13_ROOT" "$1"; }
_i13_state_value(){ sed -n "s/^$2=//p" "$1/info" 2>/dev/null | head -n1; }
# _i13_state_read：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
_i13_state_read(){
    _i13_raw="$3.read.$$"
    settings_cmd get "$1" "$2" > "$_i13_raw" 2>/dev/null || { rm -f "$_i13_raw";return 1; }
    tr -d '\r\n' < "$_i13_raw" > "$3" || { rm -f "$_i13_raw";return 1; }
    rm -f "$_i13_raw"
}
integrity13_state_capture(){ (
    set +f;umask 077
    _i13_safe "${1:-}" && _i13_setting_ok "${2:-}" "${3:-}" || exit 2
    case "${4:-}" in ''|*[!A-Za-z0-9_.:-]*)exit 2;;esac
    _i13_sid=$1;_i13_ns=$2;_i13_key=$3;_i13_origin=$4
    for _i13_p in "$I13_ROOT/states"/*;do
        [ -f "$_i13_p/info" ] || continue
        _i13_oldns=$(sed -n 's/^NAMESPACE=//p' "$_i13_p/info" | head -n1)
        _i13_oldkey=$(sed -n 's/^KEY=//p' "$_i13_p/info" | head -n1)
        _i13_oldstatus=$(sed -n 's/^STATUS=//p' "$_i13_p/info" | head -n1)
        [ "$_i13_oldns" = "$_i13_ns" ] && [ "$_i13_oldkey" = "$_i13_key" ] && [ "$_i13_oldstatus" = pending ] || continue
        printf 'DEDUP=%s\n' "${_i13_p##*/}";exit 0
    done
    _i13_d=$(_i13_state_dir "$_i13_sid");[ ! -e "$_i13_d" ] || exit 4;mkdir -p "$_i13_d" || exit 1
    if [ "$#" -ge 5 ];then printf '%s' "$5" > "$_i13_d/before"
    elif ! _i13_state_read "$_i13_ns" "$_i13_key" "$_i13_d/before";then rm -rf "$_i13_d";exit 1;fi
    _i13_t=$(_i13_now);printf 'NAMESPACE=%s\nKEY=%s\nORIGIN=%s\nCREATED=%s\nUPDATED=%s\nSTATUS=pending\nWRITTEN=0\nOWNER=%s\n' "$_i13_ns" "$_i13_key" "$_i13_origin" "$_i13_t" "$_i13_t" "$$" > "$_i13_d/info" || exit 1
    printf 'STATE=%s\n' "$_i13_sid"
); }
integrity13_state_written(){
    _i13_safe "${1:-}" || return 2
    _i13_d=$(_i13_state_dir "$1");[ -f "$_i13_d/info" ] || return 2
    [ "$(_i13_state_value "$_i13_d" STATUS)" = pending ] || { _i13_error invalid_state 3;return 3; }
    if [ "$#" -ge 2 ];then printf '%s' "$2" > "$_i13_d/written";else _i13_state_read "$(_i13_state_value "$_i13_d" NAMESPACE)" "$(_i13_state_value "$_i13_d" KEY)" "$_i13_d/written" || return 1;fi
    _i13_tmp="$_i13_d/info.$$";sed -e 's/^WRITTEN=.*/WRITTEN=1/' -e "s/^UPDATED=.*/UPDATED=$(_i13_now)/" "$_i13_d/info" > "$_i13_tmp" && mv -f "$_i13_tmp" "$_i13_d/info" || return 1
    echo OK
}
# integrity13_state_restore：从保存的状态尝试恢复。注意区分恢复文件与让系统重新读取文件。
integrity13_state_restore(){
    _i13_safe "${1:-}" || return 2
    _i13_yes "${2:-}" || return $?
    _i13_d=$(_i13_state_dir "$1");[ -f "$_i13_d/info" ] || return 2
    [ "$(_i13_state_value "$_i13_d" STATUS)" = pending ] || { _i13_error invalid_state 3;return 3; }
    [ "$(_i13_state_value "$_i13_d" WRITTEN)" = 1 ] || { _i13_error not_written 3;return 3; }
    _i13_ns=$(_i13_state_value "$_i13_d" NAMESPACE);_i13_key=$(_i13_state_value "$_i13_d" KEY);_i13_setting_ok "$_i13_ns" "$_i13_key" || return 2
    _i13_cur="$_i13_d/current.$$";_i13_state_read "$_i13_ns" "$_i13_key" "$_i13_cur" || { rm -f "$_i13_cur";return 1; }
    if ! cmp -s "$_i13_cur" "$_i13_d/written";then
        sed -i 's/^STATUS=.*/STATUS=skipped/' "$_i13_d/info";rm -f "$_i13_cur";printf 'SKIPPED=%s REASON=changed\n' "$1";return 0
    fi
    if [ "$(cat "$_i13_d/before")" = null ];then settings_cmd delete "$_i13_ns" "$_i13_key" >/dev/null 2>&1 || { rm -f "$_i13_cur";return 1; }
    else settings_cmd put "$_i13_ns" "$_i13_key" "$(cat "$_i13_d/before")" >/dev/null 2>&1 || { rm -f "$_i13_cur";return 1; };fi
    _i13_state_read "$_i13_ns" "$_i13_key" "$_i13_cur" || { rm -f "$_i13_cur";return 1; }
    cmp -s "$_i13_cur" "$_i13_d/before" || { rm -f "$_i13_cur";_i13_error restore_unconfirmed 1;return 1; }
    sed -i 's/^STATUS=.*/STATUS=restored/' "$_i13_d/info";rm -f "$_i13_cur";printf 'RESTORED=%s\n' "$1"
}
integrity13_state_list(){
    for _i13_d in "$I13_ROOT/states"/*;do [ -f "$_i13_d/info" ] || continue
        printf 'STATE=%s NAMESPACE=%s KEY=%s ORIGIN=%s CREATED=%s STATUS=%s\n' "${_i13_d##*/}" "$(_i13_state_value "$_i13_d" NAMESPACE)" "$(_i13_state_value "$_i13_d" KEY)" "$(_i13_state_value "$_i13_d" ORIGIN)" "$(_i13_state_value "$_i13_d" CREATED)" "$(_i13_state_value "$_i13_d" STATUS)";done
}
integrity13_state_clean(){
    case "${1:-86400}" in ''|*[!0-9]*)return 2;;esac
    _i13_n=0;_i13_nowv=$(_i13_now)
    for _i13_d in "$I13_ROOT/states"/*;do
        [ -f "$_i13_d/info" ] || continue;_i13_status=$(_i13_state_value "$_i13_d" STATUS);_i13_old=$(_i13_state_value "$_i13_d" UPDATED);_i13_owner=$(_i13_state_value "$_i13_d" OWNER)
        case "$_i13_old" in ''|*[!0-9]*)_i13_old=0;;esac
        if [ "$_i13_status" != pending ] || { [ "$((_i13_nowv-_i13_old))" -ge "${1:-86400}" ] && ! kill -0 "$_i13_owner" 2>/dev/null; };then rm -rf "$_i13_d" && _i13_n=$((_i13_n+1));fi
    done
    printf 'CLEARED=%s\n' "$_i13_n"
}
integrity13_task_begin(){ (
    umask 077;_i13_safe "${1:-}" || exit 2
    case "${2:-}" in ''|*[!A-Za-z0-9_.:-]*)exit 2;;esac
    for _i13_f in "$I13_ROOT/tasks"/*.info;do [ -f "$_i13_f" ] || continue
        if [ "$(sed -n 's/^ORIGIN=//p' "$_i13_f" | head -n1)" = "$2" ];then printf 'DEDUP=%s\n' "$(basename "${_i13_f%.info}")";exit 0;fi
    done
    mkdir -p "$I13_ROOT/tasks" || exit 1;_i13_d="$I13_ROOT/tasks/$1";[ ! -e "$_i13_d.info" ] || { printf 'TASK=%s DEDUP=1\n' "$1";exit 0; }
    printf 'ORIGIN=%s\nCREATED=%s\nOWNER=%s\n' "$2" "$(_i13_now)" "$$" > "$_i13_d.info" || exit 1
    printf 'TASK=%s\n' "$1"
); }
integrity13_task_done(){ _i13_safe "${1:-}" || return 2;rm -f "$I13_ROOT/tasks/$1.info" && echo OK; }
integrity13_task_clean(){
    case "${1:-86400}" in ''|*[!0-9]*)return 2;;esac
    _i13_n=0;_i13_nowv=$(_i13_now)
    for _i13_f in "$I13_ROOT/tasks"/*.info;do [ -f "$_i13_f" ] || continue
        _i13_old=$(sed -n 's/^CREATED=//p' "$_i13_f" | head -n1);_i13_owner=$(sed -n 's/^OWNER=//p' "$_i13_f" | head -n1)
        case "$_i13_old" in ''|*[!0-9]*)_i13_old=0;;esac
        if [ "$((_i13_nowv-_i13_old))" -ge "$1" ] && ! kill -0 "$_i13_owner" 2>/dev/null;then rm -f "$_i13_f" && _i13_n=$((_i13_n+1));fi
    done;printf 'CLEARED=%s\n' "$_i13_n"
}

# ---------------- module inventory, safe caches, reload/rebuild facts ----------------
_i13_module_walk(){
    for _i13_f in "$1"/* "$1"/.[!.]* "$1"/..?*;do
        [ -e "$_i13_f" ] || continue;[ -L "$_i13_f" ] && continue
        if [ -d "$_i13_f" ];then _i13_module_walk "$_i13_f" "$2"
        elif [ -f "$_i13_f" ];then _i13_rel=${_i13_f#"$I13_MODDIR"/};printf 'FILE=%s BYTES=%s\n' "$_i13_rel" "$(_i13_size "$_i13_f")";fi
    done
}
integrity13_module_files(){ [ -d "$I13_MODDIR" ] || return 1;_i13_module_walk "$I13_MODDIR"; }
integrity13_module_info(){
    _i13_stats=$(integrity13_module_files | awk '{n++;split($2,a,"=");b+=a[2]}END{print n+0,b+0}') || return 1
    _i13_version=$(sed -n 's/^version=//p' "$I13_MODDIR/module.prop" 2>/dev/null | head -n1)
    _i13_code=$(sed -n 's/^versionCode=//p' "$I13_MODDIR/module.prop" 2>/dev/null | head -n1)
    _i13_data=$(du -sk "$DATA_DIR" 2>/dev/null | awk '{print $1}')
    printf 'MODULE=disable_adb_inte\nVERSION=%s\nVERSION_CODE=%s\nFILES=%s\nBYTES=%s\nDATA_KB=%s\n' "${_i13_version:-unknown}" "${_i13_code:-unknown}" "${_i13_stats%% *}" "${_i13_stats#* }" "${_i13_data:-0}"
}
# integrity13_module_cache_clear：结束当前工作或清理旧状态。检查操作针对的是页面、临时数据还是持久配置。
integrity13_module_cache_clear(){
    _i13_n=0
    for _i13_f in "$I13_STATE_DIR/usb_functions.cache" "$I13_STATE_DIR"/download-*.part "$I13_STATE_DIR"/download-*.tmp "$I13_STATE_DIR"/download-*.b64 "$I13_STATE_DIR"/backup11.* "$I13_MODDIR"/bin/*.pyc;do
        [ -e "$_i13_f" ] || continue;_i13_n=$((_i13_n+1))
    done
    if [ "${1:-}" != YES ];then printf 'DRY_RUN=%s\n' "$_i13_n";return 0;fi
    _i13_cleared=0
    for _i13_f in "$I13_STATE_DIR/usb_functions.cache" "$I13_STATE_DIR"/download-*.part "$I13_STATE_DIR"/download-*.tmp "$I13_STATE_DIR"/download-*.b64 "$I13_STATE_DIR"/backup11.* "$I13_MODDIR"/bin/*.pyc;do
        [ -e "$_i13_f" ] || continue
        case "${_i13_f##*/}" in *.pyc|usb_functions.cache|download-*.part|download-*.tmp|download-*.b64|backup11.*)rm -rf "$_i13_f" && _i13_cleared=$((_i13_cleared+1));;esac
    done
    printf 'CLEARED=%s\n' "$_i13_cleared"
}
# integrity13_module_reload_info：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
integrity13_module_reload_info(){ printf 'RELOAD=sync_watcher\nCTL_RESTART_REQUIRED=0\nWEBUI_REFRESH=1\nDEVICE_REBOOT_REQUIRED=0\n'; }
integrity13_module_rebuild_info(){ printf 'REBUILD=scripts/build_zip.py\nNATIVE_INPUTS=bin/cable-event.c,bin/AdbObserver.java\nNATIVE_OUTPUTS=bin/cable-event-*,bin/events-*.so,bin/observer.dex\nRELOAD_AFTER_BUILD=sync_watcher\n'; }

# Function aliases used by ctl.sh/common.sh integration, without editing old save9.
integrity13_tx_begin(){ integrity13_txn_begin "$@"; }
integrity13_tx_stage(){ integrity13_txn_stage "$@"; }
# integrity13_tx_validate：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
integrity13_tx_validate(){ integrity13_txn_validate "$@"; }
# integrity13_tx_checksum：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
integrity13_tx_checksum(){ integrity13_txn_checksum "$@"; }
# integrity13_tx_commit：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
integrity13_tx_commit(){ integrity13_txn_commit "$@"; }
# integrity13_tx_rollback：从保存的状态尝试恢复。注意区分恢复文件与让系统重新读取文件。
integrity13_tx_rollback(){ integrity13_txn_rollback "$@"; }
# integrity13_tx_recover：从保存的状态尝试恢复。注意区分恢复文件与让系统重新读取文件。
integrity13_tx_recover(){ integrity13_txn_recover "$@"; }
# integrity13_state_snapshot：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
integrity13_state_snapshot(){ integrity13_state_capture "$@"; }
integrity13_state_mark_written(){ integrity13_state_written "$@"; }

_i13_mode_guard(){
    command -v mode_passive >/dev/null 2>&1 && mode_passive || return 0
    case "$_i13_cmd" in
        txn13-list|txn13-status|config13-list|backup13-list|backup13-history|backup13-read|backup13-verify|migrate13-diff|migrate13-result|migrate13-chunk|device13-detect|device13-compare|module13-info|module13-files|module13-reload-info|module13-rebuild-info|state13-list)
            return 0;;
        txn13-recover|backup13-retention)
            [ "$#" -eq 0 ] && return 0;;
    esac
    echo '当前模式禁止控制与配置写入' >&2
    return 3
}
integrity13_cmd(){
    [ "${1:-}" = integrity13 ] && shift
    _i13_cmd=${1:-};[ "$#" -gt 0 ] && shift
    _i13_mode_guard "$@" || return $?
    case "$_i13_cmd" in
      txn13-begin)integrity13_txn_begin "$@";;
      txn13-stage)integrity13_txn_stage "$@";;
      txn13-stage-absent)integrity13_txn_stage_absent "$@";;
      txn13-validate)integrity13_txn_validate "$@";;
      txn13-checksum)integrity13_txn_checksum "$@";;
      txn13-commit)integrity13_txn_commit "$@";;
      txn13-rollback)integrity13_txn_rollback "$@";;
      txn13-list)integrity13_txn_list "$@";;
      txn13-status)integrity13_txn_status "$@";;
      txn13-recover)integrity13_txn_recover "$@";;
      config13-snapshot)integrity13_config_snapshot "$@";;
      config13-list)integrity13_config_list "$@";;
      config13-undo)integrity13_config_undo "$@";;
      config13-redo)integrity13_config_redo "$@";;
      config13-before-write)integrity13_before_write "$@";;
      config13-after-write)integrity13_after_write "$@";;
      backup13-create)integrity13_backup_create "$@";;
      backup13-list)integrity13_backup_list "$@";;
      backup13-read)integrity13_backup_read "$@";;
      backup13-verify)integrity13_backup_verify "$@";;
      backup13-note)integrity13_backup_note "$@";;
      backup13-lock)integrity13_backup_lock "$@";;
      backup13-restore)integrity13_backup_restore "$@";;
      backup13-retention)integrity13_backup_retention "$@";;
      backup13-auto)integrity13_backup_auto "$@";;
      backup13-prune)integrity13_backup_prune "$@";;
      backup13-history)integrity13_backup_history "$@";;
      backup13-clear)integrity13_backup_clear "$@";;
      migrate13-open)integrity13_migrate_open "$@";;
      migrate13-part)integrity13_migrate_part "$@";;
      migrate13-end)integrity13_migrate_end "$@";;
      migrate13-cancel)integrity13_migrate_cancel "$@";;
      migrate13-local)integrity13_migrate_local "$@";;
      migrate13-live)integrity13_migrate_live "$@";;
      migrate13-export)integrity13_migrate_export "$@";;
      migrate13-chunk)integrity13_migrate_chunk "$@";;
      migrate13-diff)integrity13_migrate_diff "$@";;
      migrate13-import)integrity13_migrate_import "$@";;
      migrate13-result)integrity13_migrate_result "$@";;
      migrate13-legacy)integrity13_migrate_legacy "$@";;
      device13-detect)integrity13_device_detect "$@";;
      device13-store)integrity13_device_store "$@";;
      device13-compare)integrity13_device_compare "$@";;
      state13-capture)integrity13_state_capture "$@";;
      state13-written)integrity13_state_written "$@";;
      state13-restore)integrity13_state_restore "$@";;
      state13-list)integrity13_state_list "$@";;
      state13-clean)integrity13_state_clean "$@";;
      state13-task-begin)integrity13_task_begin "$@";;
      state13-task-done)integrity13_task_done "$@";;
      state13-task-clean)integrity13_task_clean "$@";;
      module13-info)integrity13_module_info "$@";;
      module13-files)integrity13_module_files "$@";;
      module13-cache-clear)integrity13_module_cache_clear "$@";;
      module13-reload-info)integrity13_module_reload_info "$@";;
      module13-rebuild-info)integrity13_module_rebuild_info "$@";;
      *)_i13_error unknown_subcommand 2;;
    esac
}
