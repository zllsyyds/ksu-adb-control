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
