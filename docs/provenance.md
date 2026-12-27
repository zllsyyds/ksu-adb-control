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
| disable_adb_inte-v3.0.3.zip | b42ec38fc3868f6aeae91f6eb74db7161991b1299e3d94fb5fe66fde2aeb72fc |

## 3.0.3 归档说明

主分支已撤下 2.0.0、3.0.0、3.0.1、3.0.2 的 ZIP。该操作不会影响历史提交、标签和 Release 附件。旧包仍有历史译文来源未能完全确认的问题，未将新图形或词典的许可追溯至旧包。[历史摘要与旧文件名](../scripts/retired.json) 用于防止版本复用。此前引用 main/packages 的旧版本链接请改用对应 Release 页面。

3.0.3 使用仓库源码重新构建两份 DEX，并按五种架构核对原生程序及 JNI 文件。[构建清单](android-build.json) 记录输入及输出。当前可复核的构建不能证明历史二进制当初使用的工具链。语言质量检查包括全部词条的结构、数值和参数核对，以及[重点术语对照](../i18n/reviewed.json)，不代表母语审校。

## 本次替换范围（2026-12-27，主分支）

这次修改基于 60e2549，采用项目现有的 MIT 授权。没有重新发布 3.0.2。原包与历史提交的权利状态不因当前替换而改变。历史图标和翻译缺少可核实的授权材料，旧版再分发前须另核。未改写 Git 历史，也未将新声明追溯到旧文件。

### 图形

- [模块图标设计稿](../assets/icon.svg) 用插头、终端提示符和线缆状态点组合绘制，无字体、外链、嵌入图片或图标库。通过 Inkscape 导出 512 × 512 的 [icon.png](../assets/icon.png)，供 module.yaml 使用。仓库原图标首次出现在 9d11bb4，旧 SHA-256 为 134e6d5c70409fee93f29f4a630affdeff5e4dc3ca6d6ba76c664a03bb1a65e0。
- [界面图标路径](../assets/ui-icons.json) 使用 24 × 24 坐标，覆盖连接示意、底部导航、搜索、选择器、快捷操作和功能分类。在 index.html 和 preferences.js 内联同一组路径，以免 WebView 读取外部 SVG。系统应用图标由管理器按已安装包名返回，用户壁纸来自本机，均未随包分发。玻璃噪点为 CSS 内的程序纹理。
- 说明文档的六张图从本分支页面重新截取。使用离线模拟桥接，不涉及真实设备或账号。复拍命令见 [构建说明](build.md)。

### 界面语言

[简体中文清单](../i18n/zh-CN.json) 来自页面文本、属性、脚本提示和旧词典的中文键。保留动态消息分段所需的空格和换行。去除旧词典里的整段 HTML 和误收录的程序片段。旧外语值未作为新译文输入。早期致谢仍见 [第三方声明](../THIRD_PARTY_NOTICES.md)。

新词典按当前中文文本制作。繁体使用 OpenCC 转换并调整用词。其余语言重新制作了常用操作、状态、主题和配色术语。长尾文案经本次从中文生成的英文中间稿离线转译，部分结果用 M2M-100 复译。数字、技术名称与参数单独核对。产品名和少量不可靠结果使用英文。尚未完成全部语种的母语审校；CI 检查结构和运行行为，不判定翻译语义。原始日志、命令、应用名称和许可证正文不自动翻译。

可在 [来源清单](ui-sources.json) 查看工具版本、模型下载地址和文件摘要。制作工具均不进入模块。模型包的 README 和许可证以各自版本为准。

- [OpenCC](https://github.com/BYVoid/OpenCC) 和 [opencc-python-reimplemented](https://pypi.org/project/opencc-python-reimplemented/) 用于简繁转换。
- [Argos 模型索引](https://github.com/argosopentech/argospm-index) 中多组模型源自 [OPUS-MT](https://github.com/Helsinki-NLP/Opus-MT)，Jörg Tiedemann 和 Santhosh Thottingal，2020。标明 [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) 的上游模型仅用于本地推理。未修改或分发模型权重。
- [Meta M2M-100](https://huggingface.co/facebook/m2m100_418M) 采用 [jncraton 的量化转换](https://huggingface.co/jncraton/m2m100_418M-ct2-int8)。本地处理还用到 [CTranslate2](https://github.com/OpenNMT/CTranslate2)、[SentencePiece](https://github.com/google/sentencepiece)、[subword-nmt](https://github.com/rsennrich/subword-nmt) 和 [sacremoses](https://github.com/hplt-project/sacremoses)。

### 当前图片校验值

| assets 文件 | SHA-256 | 来源 |
| --- | --- | --- |
| appearance.png | b09f1d95de7bb5538dd8778edcaeb765fa292d541950d1190a61ce79ffb805d9 | tests/locales_web.py |
| functions.png | 40b238527a5d3fdf450f048f1cf1a83026c4d8e6321e6845a9a515d7bc0d7cf6 | tests/locales_web.py |
| general.png | 02c72ff69846d1047e23fa667a0ba28991d38a76ba7ba584e8de78806dc080b7 | tests/locales_web.py |
| home.png | 0fd27e5354ec05ef15b80011ce803587a85b4ef87a1a113549aeeefbf6f3ff1f | tests/locales_web.py |
| icon.png | bf797138db5100925b03aacdb7723102d878acc6b7261f91da522a9ee756038c | icon.svg |
| plug.png | 6320a75e48204b6ed05e2a8aea0e219afc6ddfa0e3e600477ad71f1c59b2f410 | tests/locales_web.py |
| records.png | d6ddc0dce87a40985603fbac2fa475141c221ec331d6dc1200f562b8a3abc648 | tests/locales_web.py |
