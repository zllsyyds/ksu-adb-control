# ADB 智能控制

[下载 v2.0.0](https://github.com/zllsyyds/ksu-adb-control/releases/download/v2.0.0/disable_adb_inte-v2.0.0.zip) · [更新记录](CHANGELOG.md) · [使用说明](docs/description.md) · [反馈问题](https://github.com/zllsyyds/ksu-adb-control/issues) · [English](README_zh_en.md)

GitHub 只发布正式版。想试新功能，请到 [Telegram 频道 @ksuadb](https://t.me/ksuadb) 下载预发布版和 CI 版。

**2.1 预发布版** · 新增 USB 插拔和调试开关事件监听。拔线后如果调试又被打开，模块会按当前规则重新检查。遇到关不掉的情况，可以先导出全局日志。强停 adbd 默认关闭，无线调试开启或状态无法确认时会跳过强停。

插上数据线开始调试，拔掉就关。如果只是偶尔用 ADB，可以在主页选「10 分钟」或「直到拔线」，不用每次跑到系统设置里找开关。

这是一个运行在已 Root 安卓设备上的模块。规则由后台脚本执行，设置都在管理器的 WebUI 里，关掉页面也能继续工作。**只需安装一个 ZIP，无需额外 APK。**

<p align="center">
  <img src="assets/functions.png" width="30%" alt="功能页与规则摘要">
  <img src="assets/plug.png" width="30%" alt="插拔动作设置">
  <img src="assets/appearance.png" width="30%" alt="深色模式下的外观分类">
</p>

<p align="center"><sub>WebUI 预览 · 功能分类、插拔动作与深色外观，状态使用示例数据</sub></p>

## 安装与升级

1. 在 [Releases](https://github.com/zllsyyds/ksu-adb-control/releases/latest) 下载以 `disable_adb_inte-v` 开头的 ZIP。GitHub 自动生成的 Source code 压缩包不能直接刷入。
2. 打开 KernelSU、Magisk 或 APatch，从本地安装 ZIP。按管理器提示完成热安装或重启。
3. 进入模块的 WebUI，先看「主页」上的监听状态，再到「功能」检查插拔动作和开机行为。首次连接电脑时，只给信任的电脑授权。

> [!IMPORTANT]
> 全新安装默认开启插线开、拔线关。开机时还会尝试关闭 USB 调试和开发者选项，并卸载名为 `inte` 的内核模块。请先确认这些行为适合你的设备，相关开关在「功能 → 开机行为」。

从旧版升级可直接覆盖安装。建议先导出配置，升级后核对应用列表和开机设置。环境条件、节假日与调休需另行核对，JSON 备份不包含这些项目。

## 按使用习惯设置

| 想做什么 | 在哪里设置 |
| --- | --- |
| 接充电头时保持调试关闭 | 功能 → 连接规则 → 仅数据连接允许自动开启。无法辨认连接类型时也会关闭 |
| 换线时给自己留几秒钟 | 功能 → 插拔动作 → 拔线延迟关闭 ADB。倒计时内重新插线会取消关闭 |
| 只在工作日使用 | 功能 → 连接规则 → 允许调试的日期。遇到补班可在「节假日与调休」单独指定 |
| 打开指定应用时暂停调试 | 功能 → 应用保护，选择黑名单模式并勾选应用。离开后重新判断当前规则 |
| 锁屏后关掉 ADB | 功能 → 锁屏与超时，也可限制单次调试时长 |
| 找出调试被关闭的原因 | 在主页查看当前状态和事件记录，核对锁屏、应用保护、定时和电量条件 |
| 调整滚动和玻璃效果 | 设置 → 外观 → 性能与动画，按设备表现调整模糊和动画 |

临时开启需要已插线且监听正在运行。锁屏、应用保护、定时等限制仍然生效，拔线或到期就结束。更多细节见[使用说明](docs/description.md)。

## 兼容性

本版主要针对 Android 13 及以上系统优化。管理器需要支持 `ksu.exec` 才能在 WebUI 内执行操作。没有内置 WebUI 时，可通过具备相应权限的兼容管理器打开。

不同系统对 USB 模式、Wi-Fi、蓝牙和前台应用的读取限制不同。建议先验证一次插拔，再逐项开启需要的条件。遇到问题时，请附上机型、系统版本、管理器版本和复现步骤，贴日志前请遮掉个人信息。

## 从源码打包

在项目根目录运行 `python3 scripts/build_zip.py`。安装包位于 `dist/`。只有正式版会写进 `packages/`，供 WebUI 下载。[重新编译监听器](docs/build.md)

[贡献指南](CONTRIBUTING.md) · [MIT 许可证](LICENSE) · [历史版本](https://github.com/zllsyyds/ksu-adb-control/releases)
