# ADB 智能控制

[![CI](https://github.com/zllsyyds/ksu-adb-control/actions/workflows/check.yml/badge.svg?branch=main)](https://github.com/zllsyyds/ksu-adb-control/actions/workflows/check.yml) [![Release](https://img.shields.io/github/v/release/zllsyyds/ksu-adb-control)](https://github.com/zllsyyds/ksu-adb-control/releases/latest) [![Downloads](https://img.shields.io/github/downloads/zllsyyds/ksu-adb-control/total)](https://github.com/zllsyyds/ksu-adb-control/releases) [![License](https://img.shields.io/github/license/zllsyyds/ksu-adb-control)](https://github.com/zllsyyds/ksu-adb-control/blob/main/LICENSE)

[兼容性与测试范围](docs/compatibility.md)

[下载 v3.0.3 正式版](https://github.com/zllsyyds/ksu-adb-control/releases/download/v3.0.3/disable_adb_inte-v3.0.3.zip) · [本次更新](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v3.0.3) · [使用说明与排查](docs/description.md) · [反馈问题](https://github.com/zllsyyds/ksu-adb-control/issues) · [English](README_zh_en.md)

插上电脑时打开 USB 调试，拔掉线就关。换线时想让调试开关保持开启，可以留几秒宽限时间。只想临时用一次，在主页选「10 分钟」或「直到拔线」就行。

这是给已 Root 的 Android 设备用的模块。用 KernelSU、Magisk 或 APatch 安装一个 ZIP，平时在管理器的 WebUI 里调整规则。关掉页面后，后台监听仍然工作，无需额外安装 APK。

> [!IMPORTANT]
> **第一次安装前请看这里。** 默认开启插线自动开、拔线自动关。系统启动后，模块还会尝试关闭 USB 调试和开发者选项，并尝试卸载名为 `inte` 的内核模块。请在「功能」里搜索「开机行为」逐项核对。关闭自动监听不会一并关闭这些设置。

## 先看界面

<p align="center">
  <img src="assets/home.png" width="31%" alt="主页">
  <img src="assets/functions.png" width="31%" alt="功能分类">
  <img src="assets/plug.png" width="31%" alt="插拔动作">
</p>

<p align="center">
  <img src="assets/records.png" width="31%" alt="记录">
  <img src="assets/general.png" width="31%" alt="通用设置">
  <img src="assets/appearance.png" width="31%" alt="深色外观">
</p>

<p align="center"><sub>3.0.3 界面示例，连接状态使用模拟数据。</sub></p>

## 常用场景

| 想怎么用 | 在哪里设置 |
| --- | --- |
| 只在接电脑时打开，接充电器时保持关闭 | 在「功能」搜索「连接规则」，打开「仅数据连接允许自动开启」。无法确认连接类型时也会保持关闭 |
| 拔线后等几秒再关 | 「功能 → 连接与调试 → 插拔动作」设置延迟。倒计时内插回会取消这次关闭 |
| 在指定应用里关闭调试 | 在「应用保护」用黑名单选择应用。离开应用后会重新判断是否允许开启 |
| 限制调试时间 | 在「锁屏与超时」限制单次时长，或在「连接规则」设置允许的日期和时段。补班可单独调整 |
| 插线时保持常亮 | 在「插拔动作」打开常亮选项，拔线后恢复原来的系统设置 |
| 查清某次自动关闭的原因 | 到「记录」查看操作时间线，对照全局日志和当时的连接状态 |
| 调整字号、导航和玻璃效果 | 「设置 → 外观」可预览主题、调整布局和动效，也可重新排列主页快捷操作 |

找不到某项时，先把功能页的筛选切到「专家 · 全部功能」，再搜关键词。常用项目可以置顶。

## 3.0.3 更新

重绘模块和界面图标，更新 22 种语言包。修正线缆、监听和磁贴的误译，优化语言包加载。修复跨用户恢复中途失败时偏好可能只写入一部分、验收页误判系统版本和引用旧监听结果的问题。

升级前请导出配置。已做 Linux 模拟和浏览器回归，本版未接入 Android 真机。真机检查见[验收说明](docs/acceptance-303.md)。历史安装包保留在原 Release，主分支的 packages 只保留当前包。

## 3.0.2 修复

修复重启监听后 USB 调试意外开启、进阶时段未限制无线调试、常亮设置残留、延迟拔线漏关开发者选项及 USB 模式误报成功。已有配置可保留。

## 3.0.1 维护更新

补齐离线许可和译文来源说明，修复更新包校验与版本检查。已有配置可保留，升级前建议导出备份。

## 3.0.0 改了什么

- **插拔和调试开关一起监听。** 拔线后如果别的应用又把 USB 调试打开，模块会重新判断当前规则。系统不提供事件时，改用定时复查。关闭自动监听后，主页仍可查看线缆状态。
- **分开检查 USB 开关与服务进程。** 无线调试也会用到 `adbd`。进程还在，不能单凭这一点断定有线调试没关。可选的强停功能默认关闭，检测到无线调试或无法确认其状态时会跳过。
- **排查问题更方便。** 「记录」增加全局日志和真机验收。可以先运行一键检查，再观察一段时间，复现插拔、锁屏或应用切换时的问题。
- **重新整理 WebUI。** 功能按用途分类，外观支持全屏预览。改进长列表滚动、窄屏文字换行、横屏与分屏布局。详见[更新记录](CHANGELOG.md)。

## 安装和升级

1. 升级前到「设置 → 通用 → 备份与恢复」导出配置。需要保存附加空间、壁纸等内容时，先查看整合加密备份的范围。
2. 从 [GitHub Releases](https://github.com/zllsyyds/ksu-adb-control/releases/latest) 下载模块 ZIP。带版本号和固定名称的两个安装包内容相同。请勿刷入 GitHub 自动生成的 Source code 压缩包。
3. 在 Root 管理器里选择本地安装。升级可直接覆盖，按提示重启。打开 WebUI 核对「开机行为」和插拔规则。
4. 接入一台可信电脑，在手机上确认系统授权，拔线后检查开关是否按预期关闭。[首次验证和常见问题](docs/description.md)

## 兼容性与下载渠道

主要面向 Android 13 及以上手机、平板和折叠屏。支持 ARM64、ARMv7、x86、x86_64 和 RISC-V 64 的监听组件。不同 ROM 对 USB 状态、前台应用和网络信息的开放程度不同。管理器还需提供兼容的 WebUI 执行接口，才能从页面操作系统。折痕避让取决于 WebView 能否报告屏幕分区。

GitHub 和 WebUI 更新检查只提供正式版。预发布版和 CI 版请到 [Telegram 频道 @ksuadb](https://t.me/ksuadb) 下载。

## 从源码打包

在仓库根目录运行以下命令。安装包生成在 `dist/`，只有显式指定 `--archive` 才会归档新正式包到 `packages/`。

```sh
python3 scripts/build_zip.py --sync
python3 scripts/check_package.py
```

[构建说明](docs/build.md) · [贡献指南](CONTRIBUTING.md) · [MIT 许可证](LICENSE)

## 开源许可

项目自有代码采用 [MIT 许可证](LICENSE)，版权归 zllsyyds 所有。WebUI 内联了 weishu 的 [kernelsu 3.3.0](https://www.npmjs.com/package/kernelsu/v/3.3.0)，该部分采用 [Apache-2.0](licenses/Apache-2.0.txt)。来源和改动见[第三方开源声明](THIRD_PARTY_NOTICES.md)。

从 3.0.1 起可在「设置 → 通用 → 关于模块 → 关于 ADB 智能控制」离线查看协议。已发布的 1.0.0、1.0.1、2.0.0 和 3.0.0 安装包没有附带这些文件，转发前请另核旧素材和译文授权，并随包提供上面三份文件。

[图标源文件](assets/icon.svg) · [中文词条](i18n/zh-CN.json) · [历史来源与旧版校验值](docs/provenance.md)
