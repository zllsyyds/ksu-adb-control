# ADB 智能控制 · 历史来源核对

范围截至 [8f6d6d9](https://github.com/zllsyyds/ksu-adb-control/commit/8f6d6d9)，覆盖 main 可达的 56 次提交、105 个路径及 22 种 ZIP 内容。逐份重建的 Git 文件树与提交记录一致。核对范围不含未提交的本地文件、已失联的提交或单独发到 TG 的构建。

[逐次变更及 SHA-256 清单](history.json) 按时间排列。history.changed 中的 null 表示删除，archives 记录首次出现的压缩包，downloads 记录 GitHub 附件。v1.0.0、v1.0.1 各有两份不同内容的同名历史包，应以摘要区分。四个正式版的八份附件解压后均与各自标签的模块文件一致。所有 22 种旧包都缺少独立许可文件，历史附件保持原样。旧包再分发时请一并提供 [MIT](../LICENSE)、[第三方说明](../THIRD_PARTY_NOTICES.md) 和 [Apache-2.0](../licenses/Apache-2.0.txt)，并另核历史翻译授权。

## 可追溯的部分

- a6e73aa 首次提交启动脚本，署名字段为占位符。dcab6fc 首次包含 MIT 文本。Git 记录可以确定文件出现的时间，不能单独证明著作权归属。
- b90a859 已内联 kernelsu@3.3.0。对照 npm 发布包、完整性摘要及 gitHead，作者 weishu，Apache-2.0，发布包没有单独的 NOTICE。具体改动和上游链接见第三方说明。
- [09affee](https://github.com/zllsyyds/ksu-adb-control/tree/09affee) 的更新说明记载复用 CustomMyKeymint 设置译文。[cb16dc5](https://github.com/zllsyyds/ksu-adb-control/commit/cb16dc5) 删除说明时词典未变。无法从记录锁定当时采用的上游文件和授权范围。此次重写通用设置词条，不追溯改变旧包的许可。
- Android 系统接口、管理器和设备命令属于运行环境。Actions、Playwright、requests 和 Android 构建工具用于测试、同步或编译，未作为独立依赖装入模块。

- 维护者确认，署名为 deepseekv4.1Flash 的 42 次提交由本人使用工具完成，GitHub 未关联账号。其余 14 次提交关联 zllsyyds。该确认说明提交者身份，外部素材来源仍需单独核查。

## 仍需原始材料确认

- 早期 README 图标、9d11bb4 引入的 icon.png 和内联图形缺少逐项创作记录。没有据此给第三方素材重新指定许可。
- aa995d8 引入的二进制随后回退，1be3847 再次包含 DEX 和原生程序。仓库有构建源文件，但缺少每个历史产物的完整工具链、构建记录与可复现证明。文件哈希一致只能说明文件内容相同。

## 许可证与分发记录（2026-12-27）

自有代码 Copyright (c) 2026 zllsyyds。[MIT 正文](../LICENSE) 自 dcab6fc 起有记录。早期提交没有许可文件，不能仅凭后来添加的文件推定当时授权。内联库自 b90a859 可追溯到 kernelsu@3.3.0，适用 [Apache-2.0](../licenses/Apache-2.0.txt)。包含两部分的网页标记为 MIT AND Apache-2.0。此次补录没有变更项目许可证。

| 原始安装包 | 随包声明 |
| --- | --- |
| 2.0.0、3.0.0 | 页面可见 kernelsu@3.3.0，ZIP 中缺独立许可文件。查阅上列两份正文和[补充说明](../THIRD_PARTY_NOTICES.md)。 |
| 3.0.1、3.0.2 | 已包含 MIT、Apache-2.0 和第三方声明，可从 WebUI 离线阅读。 |

原始包没有重打。重新分发请使用含完整声明的构建，并保留对应版本的修改说明。下表记录本次复核的原包字节，新增版本仍须检查三个文件与内联文本。

| packages 文件 | SHA-256 |
| --- | --- |
| disable_adb_inte-v2.0.0.zip | 0f4c549f8d37d0d3f16ff0c102e75b6d39718f42bd177f522acd53304e5d9e19 |
| disable_adb_inte-v3.0.0.zip | 34590da64aa213a0bbe9831a40c72ffff7e8e6ec54dd7b9b6f50a21a5ce40dd7 |
| disable_adb_inte-v3.0.1.zip | dc1276067a92d5b0dcf8ec3eb134d07029663378460a1e3ff52c6404c07a98a5 |
| disable_adb_inte-v3.0.2.zip | 790f61725b8cf09d7f0da249672b774b339c5b8dd73ee943eb4d8eabe905f784 |

## 图片来源

assets/icon.png 由 module.yaml 引用，9d11bb4 首次收录，缺少原始设计文件或授权凭据，暂不对其单独授予 MIT 许可。其余 PNG 为模块界面截图。表中的提交指向可查到的同内容快照，不代表素材最早创作时间。截图所示第三方标识归各自权利人。这些文件不进入模块安装包。

| assets 文件 | SHA-256 | 内容来源 |
| --- | --- | --- |
| appearance.png | 7d9c2398c88627d0175a24bf5227f5f0997eec3ef68b4c4eb3a8b6b611f5bcd3 | [07c74c1](https://github.com/zllsyyds/ksu-adb-control/blob/07c74c10456b36c7aad0ed6e4bc8876baada2c81/assets/appearance.png) |
| functions.png | 56ef7f96b1e45f85b296370b41224ff247634f1eecfaf9705fd516a7d7cff0c0 | [07c74c1](https://github.com/zllsyyds/ksu-adb-control/blob/07c74c10456b36c7aad0ed6e4bc8876baada2c81/assets/functions.png) |
| general.png | c3783bc8b0e9871337b9eac0333e5b2ab14db81e7d4b52f5bd75d655ee5f8c9d | [07c74c1](https://github.com/zllsyyds/ksu-adb-control/blob/07c74c10456b36c7aad0ed6e4bc8876baada2c81/assets/general.png) |
| home.png | ca7d75e06c54c7881aa8bd56429fcc7a1d79b4f9ce8fc0e13f883fcc3c1577dd | [07c74c1](https://github.com/zllsyyds/ksu-adb-control/blob/07c74c10456b36c7aad0ed6e4bc8876baada2c81/assets/home.png) |
| icon.png | 134e6d5c70409fee93f29f4a630affdeff5e4dc3ca6d6ba76c664a03bb1a65e0 | [9d11bb4](https://github.com/zllsyyds/ksu-adb-control/blob/9d11bb413a4e5210e3b6c7fe709f442d76dde511/assets/icon.png) |
| plug.png | 476323054386f7c4c0eb4578b28c312a1851331891bb59d835516e85d125d987 | [07c74c1](https://github.com/zllsyyds/ksu-adb-control/blob/07c74c10456b36c7aad0ed6e4bc8876baada2c81/assets/plug.png) |
| records.png | 1b2e6e57defa40fc5ed1ca0306a41505c06636a2c09fc1c4b98a1649fbd591f3 | [07c74c1](https://github.com/zllsyyds/ksu-adb-control/blob/07c74c10456b36c7aad0ed6e4bc8876baada2c81/assets/records.png) |
