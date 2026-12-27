# SPDX-FileCopyrightText: 2026 zllsyyds
# 安装入口
# 管理器解压后运行。先核对文件与版本，再设置权限并保留旧配置。看到 abort 表示安装必须停止，避免新旧文件混用。
# SPDX-License-Identifier: MIT
# KernelSU / Magisk / APatch 模块安装脚本（由安装器 sourced 执行）
# 注意：本文件不是独立运行的 sh 脚本，而是由安装器加载；
# 因此不要使用 exit，也不要在顶层覆盖安装器变量。
# 调用关系：KernelSU、Magisk、APatch 及其兼容分支安装模块时自动加载；不直接运行。
# 输入：安装器提供 MODPATH、KSU_HAS_HOT_INSTALL 等变量；
#       Magisk 提供 MAGISK_VER_CODE；APatch 可能提供 APATCH_*。
# 输出：通过 ui_print 打印安装提示；副作用是设置权限、迁移持久化配置、
#       请求 KernelSU 热安装；仅当模块已位于最终目录时才调用 bin/apply.sh。
# 依赖：安装器的 set_perm/ui_print/abort 函数、模块文件清单。
# 修改注意：安装脚本里不能 exit；webroot 权限交给管理器自动设置，不要 chmod。
#
# 【给第一次看代码的人】
# 安装模块时，安装器会读取本文件并执行里面的命令。
# 下面几个名字是安装器提前准备好的变量/函数，不是我们自己定义的：
#   MODPATH       本次安装包被解压到的临时目录（里面就是模块文件）
#   ui_print      在安装界面打印一行文字的函数
#   abort         中止安装的函数（部分安装器提供）
#   set_perm       设置单个文件的权限（数字 0755 表示可执行，0644 表示只读）
#   KSU_HAS_HOT_INSTALL  KernelSU 是否支持“不重启直接替换模块”的热安装
# 安装器不同（KernelSU / Magisk / APatch），可用变量和函数会略有差异；
# 下面全部使用“有就用、没有就回退”的写法，避免依赖某一个管理器。
# SKIPUNZIP=0 表示让安装器正常解压模块文件（不要跳过解压）。
SKIPUNZIP=0

# 如果安装器没有提供 ui_print，就用 echo 代替，保证脚本仍能运行。
command -v ui_print >/dev/null 2>&1 || ui_print() { echo "$1"; }

# ---------------------------------------------------------
# 1. 确认模块目录和安装包完整性
# 正常安装时安装器会传入 MODPATH；个别旧安装器或手动测试可能没传，
# 此时尝试使用当前目录。找不到就中止，避免把权限/配置写到错误路径。
# ---------------------------------------------------------
if [ -z "${MODPATH:-}" ] || [ ! -f "$MODPATH/module.prop" ]; then
    if [ -f "$PWD/module.prop" ] && [ -f "$PWD/service.sh" ]; then
        MODPATH="$PWD"
    fi
fi
if [ -z "${MODPATH:-}" ] || [ ! -f "$MODPATH/module.prop" ]; then
    ui_print "! 未找到模块目录（MODPATH），无法继续安装"
    if command -v abort >/dev/null 2>&1; then
        abort "安装中止：MODPATH 无效"
    else
        return 1
    fi
fi

# 安装包必须包含运行所需文件；缺少关键文件时尽早中止，避免装出一个不能启动的模块。
for _adb_file in LICENSE THIRD_PARTY_NOTICES.md licenses/Apache-2.0.txt action.sh module.prop config.prop service.sh hotinstall.sh \
    uninstall.sh \
    bin/plus.sh bin/limits.sh bin/modes.sh bin/suite.sh bin/rules13.sh bin/runtime13.sh bin/integrity13.sh files.sha256 webroot/suite.js webroot/suite.css bin/bridge.dex bin/observer.dex bin/events-aarch64.so bin/events-armv7a.so bin/events-x86_64.so bin/events-i686.so bin/events-riscv64.so bin/common.sh bin/usb_watch.sh bin/ctl.sh bin/apply.sh bin/health.sh bin/policy.sh \
    webroot/index.html webroot/locales.js webroot/lang-ar.js webroot/lang-az.js webroot/lang-bn.js webroot/lang-de.js webroot/lang-el.js webroot/lang-en.js webroot/lang-es-ES.js webroot/lang-fa.js webroot/lang-fr.js webroot/lang-id.js webroot/lang-it.js webroot/lang-ja.js webroot/lang-ko.js webroot/lang-pt-BR.js webroot/lang-pl.js webroot/lang-ru.js webroot/lang-th.js webroot/lang-tl.js webroot/lang-tr.js webroot/lang-uk.js webroot/lang-vi.js webroot/lang-zh-TW.js webroot/controls.css webroot/controls.js \
    webroot/preferences.js webroot/preferences.css webroot/preferences13.js webroot/features13.js webroot/features13.css; do
    if [ ! -f "$MODPATH/$_adb_file" ]; then
        ui_print "! 安装包缺少文件：$_adb_file"
        if command -v abort >/dev/null 2>&1; then
            abort "安装中止：安装包不完整"
        else
            return 1
        fi
    fi
done

# 核对包内文件摘要，尽早发现解压损坏或下载不完整；安装器没有 sha256sum 时跳过。
if [ -f "$MODPATH/files.sha256" ] && command -v sha256sum >/dev/null 2>&1; then
    if ! (cd "$MODPATH" 2>/dev/null && sha256sum -c files.sha256 >/dev/null 2>&1); then
        ui_print "! 安装包文件校验失败"
        if command -v abort >/dev/null 2>&1; then
            abort "安装中止：文件校验失败"
        else
            return 1
        fi
    fi
fi

# ---------------------------------------------------------
# 2. 设置脚本权限
# KernelSU/Magisk 安装器在运行 customize.sh 前已经按默认规则设置了所有文件的
# 权限与 SELinux 上下文；webroot 目录的上下文由 KernelSU 自动处理，绝不能递归
# 覆盖（否则可能导致 WebUI 无法加载）。
# 这里优先使用 set_perm（会同时处理属主和 SELinux 上下文），不可用或失败时
# 退回 chmod；只处理脚本文件，不触碰 webroot。
# 0755 = 所有者可读可写可执行，其他人可读可执行；0644 = 普通文件权限。
# ---------------------------------------------------------
for _adb_file in action.sh service.sh customize.sh hotinstall.sh uninstall.sh bin/usb_watch.sh bin/ctl.sh bin/apply.sh bin/cable-event-aarch64 bin/cable-event-armv7a bin/cable-event-i686 bin/cable-event-x86_64 bin/cable-event-riscv64; do
    [ -f "$MODPATH/$_adb_file" ] || continue
    if command -v set_perm >/dev/null 2>&1; then
        set_perm "$MODPATH/$_adb_file" 0 0 0755 2>/dev/null || chmod 0755 "$MODPATH/$_adb_file" 2>/dev/null || true
    else
        chmod 0755 "$MODPATH/$_adb_file" 2>/dev/null || true
    fi
done
chmod 0444 "$MODPATH/bin/bridge.dex" "$MODPATH/bin/observer.dex" "$MODPATH"/bin/events-*.so || abort "observer.dex missing"
if [ -f "$MODPATH/bin/common.sh" ]; then
    if command -v set_perm >/dev/null 2>&1; then
        set_perm "$MODPATH/bin/common.sh" 0 0 0644 2>/dev/null || chmod 0644 "$MODPATH/bin/common.sh" 2>/dev/null || true
    else
        chmod 0644 "$MODPATH/bin/common.sh" 2>/dev/null || true
    fi
fi

# 注意：webroot 目录的权限与 SELinux 上下文由 KernelSU 安装器自动设置，
# 官方文档要求不要自行修改该目录权限。

# 清理安装目录内的旧状态文件（真正的持久状态在 /data/adb/disable_adb_inte/state）
rm -rf "$MODPATH/state" 2>/dev/null

# ---------------------------------------------------------
# 3. 持久化数据目录与配置迁移
# 持久化数据目录位于模块目录之外，热安装/升级替换模块目录时不丢配置。
# DATA_DIR 必须与 bin/common.sh 中的默认路径保持一致。
# ---------------------------------------------------------
DATA_DIR=/data/adb/disable_adb_inte
OLD_MOD=/data/adb/modules/disable_adb_inte
# 从当前安装包读取版本，避免预发布包显示正式版或错误拦截升级。
_adb_version=$(sed -n 's/^version=//p' "$MODPATH/module.prop")
_adb_code=$(sed -n 's/^versionCode=//p' "$MODPATH/module.prop")
case "$_adb_code" in
    ""|0*|*[!0-9]*) ui_print "! 版本码无效"; if command -v abort >/dev/null; then abort "版本码无效"; fi; return 1;;
esac
case "$_adb_version" in
    v0.*) _adb_kind=测试版;;
    *-*) _adb_kind=预发布版;;
    *) _adb_kind=正式版;;
esac
if [ -r "$OLD_MOD/module.prop" ];then
    prev27=$(sed -n "s/^versionCode=//p" "$OLD_MOD/module.prop" | head -n 1)
    case "$prev27" in ""|*[!0-9]*) ui_print "- 无法确认原版本，请保留外部备份";; *) if [ "$prev27" -gt "$_adb_code" ];then ui_print "! 检测到降级，已停止覆盖。请先导出设置"; if command -v abort >/dev/null; then abort "检测到降级"; fi; return 1;fi;;esac
fi
if mkdir -p "$DATA_DIR/state" 2>/dev/null; then
    # 只保存已存在的本机配置，完整写出后再轮换。
    if [ -s "$DATA_DIR/config.prop" ]; then
        (umask 077
        snap="$DATA_DIR/upgrade.$$"
        mkdir "$snap" || exit 1
        for file in config.prop applist.txt automation.v1 context.v1 calendar.v1 calendar13.v1 shortcut.v1 suite.v1 windows.v1 order.v1 groups.v1 scenes.v1 alerts.v1 nested.v1 limits.v1 chains.v1 monitor.v1 users.v1 timings.v1 sched13.v1 presets13.v1 scene13.v1 catchup.v1 mode.v1 features14 subscription.v1 learn.v1; do
            [ ! -L "$DATA_DIR/$file" ] || exit 1
            if [ -f "$DATA_DIR/$file" ]; then cp "$DATA_DIR/$file" "$snap/$file" || exit 1; fi
        done
        (cd "$snap" && set +f && sha256sum ./* > .digest) || exit 1
        [ ! -L "$DATA_DIR/upgrade.prev" ] && [ ! -L "$DATA_DIR/upgrade.last" ] || exit 1
        if [ -d "$DATA_DIR/upgrade.prev" ];then
            for file in config.prop applist.txt automation.v1 context.v1 calendar.v1 calendar13.v1 shortcut.v1 suite.v1 windows.v1 order.v1 groups.v1 scenes.v1 alerts.v1 nested.v1 limits.v1 chains.v1 monitor.v1 users.v1 timings.v1 sched13.v1 presets13.v1 scene13.v1 catchup.v1 mode.v1 features14 subscription.v1 learn.v1 .digest; do rm -f "$DATA_DIR/upgrade.prev/$file"; done
            rmdir "$DATA_DIR/upgrade.prev" || exit 1
        fi
        if [ -d "$DATA_DIR/upgrade.last" ];then mv "$DATA_DIR/upgrade.last" "$DATA_DIR/upgrade.prev" || exit 1;fi
        if ! mv "$snap" "$DATA_DIR/upgrade.last";then
            if [ ! -e "$DATA_DIR/upgrade.last" ] && [ -d "$DATA_DIR/upgrade.prev" ];then
                mv "$DATA_DIR/upgrade.prev" "$DATA_DIR/upgrade.last" || exit 1
            fi
            exit 1
        fi
        ) || ui_print "- 升级前备份未完成，请检查存储空间"
    fi
    # 首次安装迁移：旧版模块可能把配置/应用列表放在模块目录内，优先迁移过来；
    # 已存在持久化配置时不覆盖，保护用户设置。
    if [ ! -f "$DATA_DIR/config.prop" ]; then
        if [ -f "$OLD_MOD/config.prop" ]; then
            cp "$OLD_MOD/config.prop" "$DATA_DIR/config.prop" 2>/dev/null || true
        elif [ -f "$MODPATH/config.prop" ]; then
            cp "$MODPATH/config.prop" "$DATA_DIR/config.prop" 2>/dev/null || true
        fi
    fi
    if [ ! -f "$DATA_DIR/applist.txt" ]; then
        if [ -f "$OLD_MOD/applist.txt" ]; then
            cp "$OLD_MOD/applist.txt" "$DATA_DIR/applist.txt" 2>/dev/null || true
        elif [ -f "$MODPATH/applist.txt" ]; then
            cp "$MODPATH/applist.txt" "$DATA_DIR/applist.txt" 2>/dev/null || true
        fi
    fi
    chmod 600 "$DATA_DIR/config.prop" "$DATA_DIR/applist.txt" 2>/dev/null || true
else
    ui_print "! 无法创建持久化目录 $DATA_DIR，配置将使用模块内置默认值"
fi

# ---------------------------------------------------------
# 4. 安装环境提示（仅用于排障，不改变安装行为）
# 管理器变量并非所有版本都会提供，因此只做尽力识别；识别不出时显示“未知管理器”。
# ---------------------------------------------------------
_adb_mgr="未知管理器"
# 安装器可能是兼容分支，优先识别当前安装进程提供的标志，再查看旧目录。
if [ -n "${KSU_VER_CODE:-}${KSU_VER:-}${KSU:-}" ];then _adb_mgr=KernelSU
elif [ -n "${APATCH_VER_CODE:-}${APATCH_VER:-}${APATCH:-}" ];then _adb_mgr=APatch
elif [ -n "${MAGISK_VER_CODE:-}${MAGISK_VER:-}" ];then _adb_mgr=Magisk
elif [ -d /data/adb/ksu ];then _adb_mgr=KernelSU
elif [ -d /data/adb/ap ] || [ -d /data/adb/apd ];then _adb_mgr=APatch
elif [ -d /data/adb/magisk ];then _adb_mgr=Magisk
fi
_adb_sdk=$(getprop ro.build.version.sdk 2>/dev/null)
ui_print "- 管理器：$_adb_mgr；Android API ${_adb_sdk:-未知}"
if [ -n "$_adb_sdk" ] && [ "$_adb_sdk" -lt 33 ] 2>/dev/null; then
    ui_print "- 提示：当前系统低于 Android 13，本版本主要针对 Android 13+ 优化"
fi

ui_print "- ADB 智能控制 $_adb_version（versionCode $_adb_code，$_adb_kind）已安装"
ui_print "- 插线自动开启 USB 调试，拔线自动关闭"
ui_print "- 提供自动开关 USB 调试总开关，关闭后停止监听，仍可编辑规则"
ui_print "- 提供开发者选项独立开启/关闭按钮"
ui_print "- WebUI 可选择应用，所选应用前台运行时自动关闭 USB 调试"
ui_print "- 开机卸载 inte（系统反作弊检测；仅测试过一加手机）"
ui_print "- 支持自定义卸载内核模块列表；已加入多品牌/平板兼容回退"
ui_print "- 开机时可分别关闭 USB 调试/开发者选项"

# ---------------------------------------------------------
# 5. 安全模式与热安装
# 安全模式（或管理器已标记 disable/remove）下不请求热安装、不立即应用；
# 重启退出安全模式后由 service.sh 接管，避免在排障环境里改动系统设置。
# ---------------------------------------------------------
_adb_safe=0
for _adb_prop in ro.boot.safeboot persist.sys.safemode ro.sys.safemode; do
    case "$(getprop "$_adb_prop" 2>/dev/null)" in
        1|true|TRUE|True|yes|YES|Yes|on|ON|On) _adb_safe=1 ;;
    esac
done
case "$(getprop ro.bootmode 2>/dev/null)" in
    safemode|safe_mode|reboot,safemode) _adb_safe=1 ;;
esac
case "$(getprop ro.boot.bootmode 2>/dev/null)" in
    safemode|safe_mode|reboot,safemode) _adb_safe=1 ;;
esac
# 同时检查安装目录和旧模块目录的禁用/待删除标记；升级已禁用模块时不请求热安装。
if [ -f "$MODPATH/disable" ] || [ -f "$MODPATH/remove" ] || [ -f "$OLD_MOD/disable" ] || [ -f "$OLD_MOD/remove" ]; then
    _adb_safe=1
fi

_adb_hot=0
# KSU_HAS_HOT_INSTALL 不同版本可能为 true/TRUE/True/1，统一接受。
case "${KSU_HAS_HOT_INSTALL:-}" in
    true|TRUE|True|1) _adb_hot=1 ;;
esac

if [ "$_adb_safe" = "1" ]; then
    ui_print "- 检测到安全模式或模块禁用标记：不请求热安装/不立即应用；重启退出安全模式后生效"
elif [ "$_adb_hot" = "1" ] && [ -f "$MODPATH/hotinstall.sh" ]; then
    # 按 KernelSU 官方“热安装”机制请求立即应用：
    # customize.sh 成功结束后，KernelSU 会用新版本替换模块目录并执行 hotinstall.sh，
    # 不留下 update 标记，管理器不会提示重启。
    export MODULE_HOT_INSTALL_REQUEST=true
    export MODULE_HOT_RUN_SCRIPT=hotinstall.sh
    ui_print "- 已请求 KernelSU 热安装：安装完成即生效，无需重启"
else
    # Magisk、APatch 以及旧版 KernelSU 没有官方热安装协议。
    # 安装阶段模块通常还在临时目录（MODPATH），安装结束后才会被移动到
    # /data/adb/modules/disable_adb_inte；此时如果从临时目录启动监听，
    # 监听进程会指向即将被清理的路径。因此默认不在安装阶段应用，等重启后
    # 由 service.sh 接管。
    # 仅当管理器直接把文件放进最终模块目录（且模块未被禁用）时才调用 apply.sh。
    _adb_final=/data/adb/modules/disable_adb_inte
    _adb_cur=$(cd "$MODPATH" 2>/dev/null && pwd)
    if [ "$_adb_cur" = "$_adb_final" ] && [ ! -f "$MODPATH/disable" ] && [ ! -f "$MODPATH/remove" ] && [ -f "$MODPATH/bin/apply.sh" ]; then
        sh "$MODPATH/bin/apply.sh" "$MODPATH" >/dev/null 2>&1 || true
        ui_print "- 已在最终模块目录立即应用；WebUI 可能需重启后可用"
    else
        ui_print "- 当前管理器未提供 KernelSU 官方热安装：安装后重启，由 service.sh 自动生效"
    fi
fi
