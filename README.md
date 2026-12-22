# ADB 智能控制

<p align="right">
  介绍语言：<strong>简体中文</strong>（默认） · <a href="README_zh_en.md">English</a>
</p>

---

![Version](https://img.shields.io/badge/version-v1.0.1-2f6fed?style=flat-square)
![Android](https://img.shields.io/badge/Android-6.0%2B-3ddc84?style=flat-square&logo=android&logoColor=white)
![Root](https://img.shields.io/badge/Root-KernelSU%20%7C%20Magisk%20%7C%20APatch-ff7a45?style=flat-square)
![License](https://img.shields.io/badge/license-MIT-blue?style=flat-square)
![Release](https://img.shields.io/github/v/release/zllsyyds/ksu-adb-control?style=flat-square&label=release)
[![Telegram](https://img.shields.io/badge/Telegram-@ksuadb-26A5E4?style=flat-square&logo=telegram&logoColor=white)](https://t.me/ksuadb)

**ADB 智能控制** 是一个遵循 KernelSU / Magisk 通用模块格式的 root 模块，让 USB 调试只在需要时开启。

它会在插入数据线时自动开启 USB 调试，拔线时自动关闭；当指定应用进入前台时关闭 USB 调试，离开后按插线规则恢复；并可在开机时清理 `inte` 内核模块（系统反作弊检测）。

> **当前正式版：`v1.0.1`**（versionCode 36）。仓库源码版本同为 `v1.0.1`。正式版从 GitHub Releases 下载；CI 版与历史预发布版本可在 [Telegram 频道 @ksuadb](https://t.me/ksuadb) 下载。

## 兼容性

| 项目 | 支持范围 |
| --- | --- |
| Android | Android 6.0+（API 23+） |
| Root | KernelSU、KernelSU 分支、Magisk、APatch（通用模块格式） |
| CPU 架构 | arm64-v8a、armeabi-v7a、x86、x86_64、riscv64 |
| WebUI | KernelSU WebUI API；MMRL 需授予高级 KernelSU API 权限 |
| 实机测试 | OnePlus（一加）手机；其他品牌与平板未逐型号验证 |

## 下载

正式版安装包通过 GitHub Releases 发布，并自动同步到 Telegram 频道；CI 版与历史预发布版本也可在频道下载：

- 当前正式版：[v1.0.1](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v1.0.1)
- 版本化安装包：`disable_adb_inte-v1.0.1.zip`
- 固定文件名安装包：`disable_adb_inte.zip`
- 全部正式版：[Releases](https://github.com/zllsyyds/ksu-adb-control/releases)
- **CI / 预发布版本**：[Telegram 频道 @ksuadb](https://t.me/ksuadb)

历史预发布版本已从 GitHub Releases 和 Git 标签中清理，并归档到 [Telegram 频道 @ksuadb](https://t.me/ksuadb)，可在频道内直接下载 CI 版。项目不再自动创建预发布版或正式版；只有维护者明确要求时才创建 Release。创建 Release 后，GitHub Actions 会自动把安装包与精简更新说明发送到 Telegram 频道（预发布和正式版均支持）。

## 安装

1. 安装 KernelSU、KernelSU 分支、Magisk 或 APatch，并确认模块功能可用。
2. 从上方 Releases 下载 `disable_adb_inte-v1.0.1.zip`。
3. 在模块管理器中从本地安装该 ZIP。
4. KernelSU 支持热安装时会立即应用新版本，无需重启；旧版管理器会提示重启。
5. 首次连接电脑时，请在手机上确认“允许 USB 调试”。

> ZIP 根目录直接包含 `module.prop`、`service.sh` 等文件，不会多套一层文件夹。

## 功能特性

- **自动开关 USB 调试**：`AUTO_SWITCH` 是自动开关总开关；关闭后折叠下方选项、停止监听服务，插拔线与应用保护的自动切换均不执行，仅保留 WebUI 状态查看与手动按钮。
- **插线自动开启 USB 调试**：检测到数据线连接后，自动执行 `settings put global adb_enabled 1`，仅开启 USB 调试，不连带开启开发者选项。
- **拔线自动关闭 USB 调试**：数据线断开后自动关闭 USB 调试，不自动修改开发者选项。
- **应用保护**：在 WebUI 中选择应用；当这些应用处于前台时自动关闭 USB 调试，离开后按插线规则恢复。
- **开发者选项独立控制**：WebUI 快捷操作区提供“开启开发者选项”和“关闭开发者选项”两个独立按钮，与插线自动开关互不干扰。
- **开机清理 `inte`**：系统启动后尝试卸载 `inte`（系统反作弊检测相关内核模块）；模块不存在或被占用时静默忽略。卸载列表可通过 `UNLOAD_MODULES` 自定义。
- **开机行为**：可分别设置开机后关闭 ADB 调试、关闭开发者选项。
- **现代 WebUI**：主页状态卡片、功能页开关、设置页外观；支持多语言、Material / Miuix 界面风格、全局液态玻璃、自定义壁纸、底栏模糊 / 液态玻璃 / 位置 / 缩放、平滑切页、底栏按住滑动与连续返回三次退出。
- **更新检测与内置下载**：检测到新版本后提供“内置下载”和“前往仓库下载”；内置下载会保存安装包到系统 Download 下载目录。
- **热安装即生效**：支持 KernelSU 官方热安装机制，安装后立即生效，无需重启。
- **安全模式跳过**：检测到安全模式时自动退出，避免误操作。
- **多品牌 / 平板兼容**：对 USB sysfs、`dumpsys`、`ps`、`settings`、`rmmod` 与 busybox 路径提供兼容回退；宽屏下 WebUI 自动加宽并调整状态卡片列数。
- **一次退出、独立监听**：`service.sh` 执行完即退出；插拔与应用状态由 `bin/usb_watch.sh` 后台进程每 2 秒检测一次。
- **不修改系统分区**：只使用 `settings`、`rmmod` 与 root 进程查询，不挂载 `/system`，不需要 metamodule。

## WebUI

在支持 KernelSU WebUI API 的管理器中打开模块 WebUI：

- **主页**：查看数据线、USB 调试、开发者选项、监听服务与内核模块状态，执行快捷操作。
- **功能**：设置自动开关、应用保护、开机行为与卸载模块名。
- **设置**：语言、更新检测、导出日志、关于、外观主题、底栏与导航手势。

WebUI 通过 `ksu.exec` 桥接执行控制脚本。没有 root 执行桥接的管理器中，模块后台逻辑仍会正常运行，可在配置文件中修改设置。

## 配置

`config.prop` 中的开关只接受 `开启` / `关闭`；`UNLOAD_MODULES` 为空格或逗号分隔的内核模块名列表：

| 配置项 | 默认值 | 说明 |
| --- | --- | --- |
| `AUTO_SWITCH` | `开启` | 自动开关总开关：关闭后折叠选项、停止监听，插拔线与应用保护的自动切换均不执行 |
| `PLUG_ADB_ON` | `开启` | 插上数据线后自动开启 USB 调试 |
| `UNPLUG_ADB_OFF` | `开启` | 拔掉数据线后自动关闭 USB 调试 |
| `APP_GUARD` | `开启` | 所选应用在前台运行时关闭 USB 调试 |
| `BOOT_UNLOAD_INTE` | `开启` | 开机卸载 `inte` 内核模块 |
| `UNLOAD_MODULES` | `inte` | 开机卸载的内核模块名列表 |
| `BOOT_CLOSE_ADB` | `开启` | 系统启动完成后关闭 ADB（启动时执行一次） |
| `BOOT_CLOSE_DEV` | `开启` | 系统启动完成后关闭开发者选项（启动时执行一次） |

运行时配置与状态路径：

- 配置：`/data/adb/disable_adb_inte/config.prop`
- 应用列表：`/data/adb/disable_adb_inte/applist.txt`
- 监听状态与日志：`/data/adb/disable_adb_inte/state/`

## 命令行

控制脚本位于模块目录的 `bin/ctl.sh`，需要 root 权限：

```sh
CTL=/data/adb/modules/disable_adb_inte/bin/ctl.sh

sh "$CTL" status
sh "$CTL" adb-on
sh "$CTL" adb-off
sh "$CTL" dev-on
sh "$CTL" dev-off
sh "$CTL" toggle AUTO_SWITCH
sh "$CTL" set-modules "inte"
sh "$CTL" apply
sh "$CTL" restart-watcher
sh "$CTL" export-logs
```

`set-apps` 从标准输入读取包名，每行一个：

```sh
printf 'com.example.app\n' | sh "$CTL" set-apps
```

## 验证

```sh
su -c "getprop sys.boot_completed; settings get global adb_enabled; settings get global development_settings_enabled; lsmod | grep inte; cat /data/adb/disable_adb_inte/state/watcher.pid"
```

- 插线后 `adb_enabled` 应为 `1`；拔线后为 `0`（在对应开关开启时）。
- `lsmod | grep inte` 无输出表示 `inte` 已卸载。
- 监听日志：`/data/adb/disable_adb_inte/state/watcher.log`
- 监听进程 PID：`/data/adb/disable_adb_inte/state/watcher.pid`

## 常见问题

**Q：安装后需要重启吗？**

不需要，但需要 KernelSU 支持官方热安装机制（`KSU_HAS_HOT_INSTALL=true`）。安装脚本会请求热安装，安装成功后立即执行 `hotinstall.sh` 完成加载并启动监听。旧版 KernelSU 不支持热安装时，WebUI 和模块脚本需要重启一次才能生效。

**Q：为什么插上线后没有立刻开启 USB 调试？**

请先在 WebUI 确认“自动开关 USB 调试”总开关和“插线自动开启 USB 调试”均为开启；首次连接电脑还需要在手机上点击“允许 USB 调试”。部分机型需要 1–2 秒完成 USB 状态上报。

**Q：选了应用但打开时 USB 调试没有关闭？**

请确认“自动开关 USB 调试”总开关和“启用应用保护”均为开启，并且系统允许读取进程 / 窗口信息。不同 ROM 的 `dumpsys` 输出格式可能略有差异，可在日志中查看 `guard=1/0` 与 `front=` 字段。

**Q：`rmmod inte` 报错？**

脚本已用 `2>/dev/null || true` 忽略失败；模块不存在、已卸载或被占用时都不会影响后续 ADB 控制逻辑。`inte` 是系统反作弊检测相关内核模块；目前仅在一加手机上测试过，其他品牌机型可能不存在该模块或行为不同。

**Q：安全模式下会执行吗？**

不会。脚本会检测 `ro.boot.safeboot=1`、`persist.sys.safemode=1` 或 `ro.bootmode=safemode`，命中即退出。同时 KernelSU 安全模式本身也会禁用模块。

## 开发与构建

本地打包：

```sh
python3 scripts/build_zip.py
```

输出：

- `dist/disable_adb_inte-v1.0.1.zip`：带版本号的安装包
- `dist/disable_adb_inte.zip`：内容相同、文件名固定的安装包
- `packages/disable_adb_inte-v1.0.1.zip`：WebUI 内置更新下载使用的副本

贡献与注释规范见 [CONTRIBUTING.md](CONTRIBUTING.md)，详细模块说明见 [docs/description.md](docs/description.md)，版本记录见 [CHANGELOG.md](CHANGELOG.md)。

## 关于仓库

- 当前正式版：`v1.0.1`（`v1.0.0` 为首个正式版）
- 仓库源码版本：`v1.0.1`
- 发布策略：不自动创建预发布版或正式版 Release；只有维护者明确要求时才发布；Release 发布后自动同步到 Telegram 频道
- 历史预发布版本已从 Releases 和 Git 标签中清理

## 贡献者

- **zllsyyds**：项目作者，模块开发与维护
- **deepseekv4.1Flash**：AI 协作贡献，参与模块开发、文档编写、测试与发布

## 许可证

[MIT License](LICENSE)
