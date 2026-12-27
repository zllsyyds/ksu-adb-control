# 贡献指南（Contributing）

感谢你愿意改进 **ADB 智能控制**。提交代码、文档或问题反馈前，请先阅读本指南。

## 许可证

本项目使用 [MIT License](LICENSE)。提交贡献即表示你同意你的贡献同样以 MIT License 发布。
自有源码使用 `SPDX-License-Identifier: MIT`。第三方代码保留原许可与署名。混合文件按实际组成标识，例如 `webroot/index.html` 使用 `MIT AND Apache-2.0`。

引入或修改外部组件时，核对上游许可证、版权及 NOTICE 文件，在 [第三方开源声明](THIRD_PARTY_NOTICES.md) 记录来源、版本、使用位置和修改内容。同步更新打包清单和许可测试，运行 `python3 scripts/build_zip.py --sync` 更新离线正文与摘要，再运行 `python3 tests/licenses.py`。不要手工编辑生成区。

## 代码与注释规则

- 所有脚本与 WebUI 代码使用中文注释，面向没有编程基础的新手也能读懂。
- 每个源码文件开头必须说明：文件作用、调用关系、执行时机、输入输出、依赖、修改注意事项。
- 每个函数/命令分支应说明用途、参数、返回值或副作用；关键变量要有解释。
- 禁止在注释或文档中写入与项目无关的第三方项目名称、广告或误导性说明。
- WebUI 脚本与样式放在 webroot 内，新增文件同步加入 scripts/build_zip.py，不引用外部 CDN 资源，确保离线可用。

## 修改功能的同步检查点

新增或修改功能开关时，请同时检查：

1. `config.prop`：默认配置与注释。
2. `bin/common.sh`：配置读取、校验与自动规则。
3. `bin/ctl.sh`：WebUI 调用的控制命令。
4. `webroot/index.html`：界面、事件绑定与配置解析。
5. `webroot/locales.js`：新增界面文案的英文翻译（`translations.en`），必要时补繁体中文（`translations['zh-TW']`）。

## 兼容性要求

- 模块格式遵循 KernelSU 与 Magisk 通用模块规范：`/data/adb/modules/<id>`、`module.prop`、`service.sh`、`customize.sh`、`webroot/index.html`。
- 不要手动修改 `webroot` 的权限与 SELinux 上下文，交给管理器安装器处理。
- 兼容 KernelSU、KernelSU 分支、Magisk、APatch 等管理器：脚本优先使用标准命令，并对不同 busybox 路径、`settings`/`rmmod` 路径、`ps` 输出格式做回退。
- WebUI 的 root 执行依赖 KernelSU WebUI API（`ksu.exec`）；其它管理器需通过支持该 API 的 WebUI 环境（如 MMRL 并授予高级 API 权限）打开。没有桥接时模块后台功能仍应正常工作。
- 所有文本文件保持 LF 换行；`module.prop` 的 `id` 与 `versionCode` 必须符合 KernelSU 规范。

## 提交前检查

本地必须执行并通过：

```sh
# 检查所有 shell 脚本语法
for f in service.sh customize.sh hotinstall.sh action.sh bin/*.sh; do sh -n "$f"; done
# 检查 Python 打包脚本
python3 -m py_compile scripts/build_zip.py
# 打包并检查 ZIP
python3 scripts/build_zip.py --sync
python3 scripts/check_package.py
python3 tests/package.py
python3 tests/linux/regression302.py
```

WebUI 修改还需检查 `webroot/index.html` 中脚本语法与 `webroot/locales.js` 语法，并至少验证：页面切换、设置保存、状态刷新、自定义选择器、底栏滑动、连续返回退出。

## 版本与发布规则

- 版本以 `module.prop` 为准。运行 `python3 scripts/build_zip.py --sync` 后提交同步结果，发布时更新中英文 README 和 CHANGELOG。
- 提交信息使用 `<type>: <说明>`，例如 `fix: 修复...`、`feat: 新增...`、`docs: 更新...`。
- main 可以包含尚未发布的维护改动。历史版本以对应标签和 Release 附件为准。
- GitHub 只发布正式版。预发布版与 CI 版由维护者手动发到 [@ksuadb](https://t.me/ksuadb)，不创建 GitHub 标签、Release 或公开构建附件。正式版需维护者明确确认后再发布。详见[构建说明](docs/build.md)。
- 每个 Release 必须附带 `dist/disable_adb_inte-vX.Y.Z.zip` 与 `dist/disable_adb_inte.zip`。
- GitHub Release 发布后不会自动发往 Telegram。如需同步已发布的正式版，打开 Actions → Telegram Release Publisher → Run workflow，选择 `main`，填写完整标签（如 `v3.0.3`）。默认只预览，先核对文件名、摘要和文案。
- 确认频道中没有这条公告后，重新点 Run workflow，填写同一标签并勾选「确认发送到 Telegram 频道」。不要使用 Re-run jobs 重发，发送结果不明时先检查频道。
- 发送使用仓库 Secrets 中的 `TELEGRAM_BOT_TOKEN` 和 `TELEGRAM_CHAT_ID`，后者留空时默认 `@ksuadb`。预览步骤不传频道凭据。不得把令牌写入仓库或日志。

感谢你的贡献！
