# 第三方开源声明 / Third-party notices

ADB 智能控制的自有代码采用 [MIT](LICENSE) 许可证。下列组件保留原许可证。
The project's own code is licensed under MIT. The component below retains its original license.

## KernelSU WebUI · kernelsu@3.3.0

- npm 作者 / Package author: weishu
- 许可证 / License: [Apache-2.0](licenses/Apache-2.0.txt)
- 发布包 / Package: https://www.npmjs.com/package/kernelsu/v/3.3.0
- 上游源码 / Source: https://github.com/tiann/KernelSU/tree/7bab12df939668a4406cec4c07f4e2b3c555e6b7/js
- 使用位置 / Location: webroot/index.html (__ksuLib)

本项目将上游 JavaScript 库压缩并内联到 WebUI。我们修改了命令执行和回调处理，增加了不同管理器的接口适配、超时处理和隔离演示。上述改动由本项目维护，上游项目不负责这些改动。

We minified and embedded the JavaScript library in the WebUI. We adapted command execution and callback handling for different managers, added timeout handling and integrated a local demo mode. These changes are maintained by this project.

分发模块时，请保留适用的版权和许可声明，并随包提供 LICENSE、本文件及 licenses/Apache-2.0.txt。
When redistributing the module, retain applicable copyright and attribution notices and include LICENSE, this file and licenses/Apache-2.0.txt.

## 图标与语言 / Artwork and localization

本次源码更新重新绘制模块图标及 WebUI 矢量图形，按简体中文文案重新制作语言包。图标源文件、翻译方法与工具清单见 https://github.com/zllsyyds/ksu-adb-control/blob/main/docs/provenance.md

离线制作译文使用 OpenCC、Argos Translate 模型包（含 Jörg Tiedemann 与 Santhosh Thottingal 的 OPUS-MT 系列）、M2M-100 和 CTranslate2。安装包不含模型、翻译引擎或外部图标库。模型生成的初稿经过术语调整和结构检查，未逐条完成母语审校。

The module icon and WebUI paths were drawn anew. The new dictionaries start from Simplified Chinese UI text. OpenCC, Argos model packages including OPUS-MT, M2M-100 and CTranslate2 were used offline. No translation engines or model weights are distributed. See the source inventory above for credits and revisions.

## 历史翻译 / Historical translations

v0.7.0 曾注明复用 CustomMyKeymint 设置译文，具体版本、适用条款与范围未能确认。此前已重写 22 份词典的 31 个设置词条。本次将旧词典整体替换，保留这段来源记录。旧版本的权利状态未改变。

The v0.7.0 notes credited CustomMyKeymint. The revision and scope are unknown. Earlier work replaced 31 settings entries. The current source replaces the dictionaries in full and does not change the rights in earlier builds.

## 自有代码与构建来源 / Source and build information

Copyright (c) 2026 zllsyyds · SPDX-License-Identifier: MIT（仅限自有代码 / original code only）

- bin/AdbObserver.java → bin/observer.dex
- scripts/bridge/Bridge.java → bin/bridge.dex
- bin/cable-event.c → bin/cable-event-*、bin/events-*.so

构建入口为 scripts/build_bridge.sh 与 scripts/build_events.sh。scripts/bridge/android 下的声明只用于编译，未作为系统实现打包。Android 系统、SDK、NDK 和 Root 管理器分别由各自项目提供。此清单对应当前源码，不为历史二进制作可复现性保证。
The Android interface stubs are compile-time only. The SDK, NDK and root managers are external tools. The source mapping describes current builds.

历史版本和素材来源 / History and assets: https://github.com/zllsyyds/ksu-adb-control/blob/main/docs/provenance.md

## 3.0.3 分发范围 / Distribution scope

3.0.3 从当前源码重建 bridge.dex 和 observer.dex，五种架构的原生文件由 CI 重建核对。源码与构建摘要见 docs/android-build.json。旧安装包已从主分支撤下，原标签和 Release 保留。当前声明不追溯变更历史文件授权。

Version 3.0.3 rebuilds both DEX files from the current sources. CI compares native files for five architectures against fresh builds. See docs/android-build.json. Historical releases and tags are unchanged.
