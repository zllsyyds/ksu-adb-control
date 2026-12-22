# ADB 智能控制

**ADB 智能控制** 是一个遵循 KernelSU / Magisk 通用模块格式的 root 模块，让 USB 调试只在需要时开启。

> 当前正式版：`v1.0.1`；仓库源码版本同为 `v1.0.1`。项目不会自动发布预发布版或正式版，仅在维护者明确要求时发布。

## 主要功能

- **插线自动开启 USB 调试**：检测到数据线连接后自动开启 USB 调试，不连带开启开发者选项。
- **拔线自动关闭 USB 调试**：数据线断开后自动关闭 USB 调试。
- **应用保护**：在 WebUI 中选择应用；当这些应用处于前台时自动关闭 USB 调试，离开后按插线规则恢复。
- **开机卸载内核模块**：默认尝试卸载 `inte`（系统反作弊检测相关模块），支持在配置中自定义模块名列表；模块不存在时静默跳过。
- **开发者选项独立控制**：WebUI 提供独立的开启/关闭按钮，不干扰自动开关逻辑。
- **开机行为**：可分别设置开机后关闭 ADB 调试、关闭开发者选项。
- **安全模式跳过**：检测到安全模式时自动退出，避免误操作。
- **热安装支持**：KernelSU 支持热安装时安装完成即生效，无需重启；其它管理器会在下次开机生效。
- **现代 WebUI**：主页状态卡片、功能页开关、设置页外观，支持多语言、Material/Miuix 界面风格、全局液态玻璃、自定义壁纸、底栏模糊/液态玻璃/位置/缩放、平滑切页、底栏按住滑动与连续返回三次退出。
- **更新检测与内置下载**：可在 WebUI 中检测正式版/预发布版更新并下载安装包到下载目录。

## 安装

1. 从 GitHub Releases 下载最新的 `disable_adb_inte-v*.zip`。
2. 在 KernelSU、KernelSU 分支、Magisk 或 APatch 管理器中刷入。
3. 安装完成后模块默认生效；根据配置，插线/拔线会自动切换 USB 调试。

模块 ID：`disable_adb_inte`

## WebUI

在支持 KernelSU WebUI API 的管理器中打开模块 WebUI：
- **主页**：查看 USB、ADB、开发者选项、监听服务与内核模块状态，执行快捷操作。
- **功能**：设置自动开关、应用保护、开机行为与关机/卸载模块名。
- **设置**：语言、更新检测、日志导出、外观主题、底栏与导航手势。

WebUI 的 root 执行需要 `ksu.exec` 桥接。KernelSU、KernelSU 分支以及授予高级 KernelSU API 权限的 MMRL 可以直接使用；没有该桥接的管理器中，模块后台逻辑仍会正常运行，可在配置文件中修改设置。

## 兼容性

- 遵循 KernelSU 与 Magisk 通用模块规范（`module.prop`、`service.sh`、`customize.sh`、`webroot/index.html`）。
- 支持 KernelSU、KernelSU 分支、Magisk、APatch 等使用通用模块格式的管理器。
- 脚本兼容 KernelSU / Magisk / APatch 的 busybox 路径，并对 `settings`、`rmmod`、`ps`、`dumpsys` 与 USB sysfs 节点做多品牌回退。
- 已在一加（OnePlus）手机实机测试；其他品牌、平板与折叠屏使用兼容回退，未逐型号验证。

## 链接

- 源码与问题反馈：https://github.com/zllsyyds/ksu-adb-control
- 发布版本：https://github.com/zllsyyds/ksu-adb-control/releases
- 更新记录：https://github.com/zllsyyds/ksu-adb-control/blob/main/CHANGELOG.md
- CI 版 / Telegram 频道：https://t.me/ksuadb

## 许可证

[MIT License](https://github.com/zllsyyds/ksu-adb-control/blob/main/LICENSE)
