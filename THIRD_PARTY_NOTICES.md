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

## 历史翻译 / Historical translations

v0.7.0 的更新记录提到复用了 CustomMyKeymint 的设置译文。原始版本、具体词条和适用许可缺少记录。本次重新编写了 22 份词典中的 31 个通用设置词条，常用词可能相同。历史记录见 https://github.com/zllsyyds/ksu-adb-control/blob/main/docs/provenance.md

The v0.7.0 changelog credited CustomMyKeymint for settings translations. The revision, exact scope and license were not recorded. We rewrote 31 settings entries across 22 dictionaries. Common terms may coincide.

## 自有代码与构建来源 / Source and build information

Copyright (c) 2026 zllsyyds · SPDX-License-Identifier: MIT（仅限自有代码 / original code only）

- bin/AdbObserver.java → bin/observer.dex
- scripts/bridge/Bridge.java → bin/bridge.dex
- bin/cable-event.c → bin/cable-event-*、bin/events-*.so

构建入口为 scripts/build_bridge.sh 与 scripts/build_events.sh。scripts/bridge/android 下的声明只用于编译，未作为系统实现打包。Android 系统、SDK、NDK 和 Root 管理器分别由各自项目提供。此清单对应当前源码，不为历史二进制作可复现性保证。
The Android interface stubs are compile-time only. The SDK, NDK and root managers are external tools. The source mapping describes current builds.

历史版本和素材来源 / History and assets: https://github.com/zllsyyds/ksu-adb-control/blob/main/docs/provenance.md
