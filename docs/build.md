# 构建与检查

主分支可以包含未发布的维护改动。需要已发布的源码时，请检出对应的 Git 标签。需要刷机时，请用 Release 附件。

## 修改脚本或 WebUI

使用 Linux、Python 3.10+、Node.js 20+、unzip 和 sha256sum。仓库已有五种架构的运行文件，日常打包不需要 Android SDK。

```sh
python3 scripts/build_zip.py --sync
python3 scripts/check_package.py
python3 tests/licenses.py
python3 tests/package.py
```

- 普通构建只写入 `dist/`。脚本按最终打包内容计算摘要，清单覆盖除自身外的全部模块文件。即使源码目录的清单过期，生成的 ZIP 仍会使用新摘要。
- `--sync` 还会将版本和校验清单写回工作区。提交时一并提交同步结果，CI 会检查遗漏。
- 修改版本只需编辑 `module.prop` 中的 `version` 与 `versionCode`。安装器直接读取，WebUI 版本常量由打包器同步。正式版使用 `vX.Y.Z`，预发布版加 `-beta.N` 或 `-rc.N`。版本码为递增正整数。
- 本地维护构建即使沿用当前版本号，内容也可能与已发布的包不同。仅在准备新正式版时加 `--archive`，将版本包写入 `packages/`。该操作拒绝预发布版、测试版、版本倒退及覆盖同名不同内容的包。不会推送或发布。
- WebUI 读取 GitHub 正式版附件的大小和 SHA-256，并从仓库或镜像下载同名文件。模块核对摘要、模块 ID 和版本后才替换下载文件。缺少摘要或系统校验工具时，改用 GitHub 发布页。归档后请直接使用对应文件作为 Release 附件。

## 重新编译 Android 组件

在 Linux x86_64 上准备 JDK 21、Android Platform 35、Build Tools 35.0.0、NDK r27c。设置 ANDROID_SDK_ROOT，另装的 NDK 可设置 ANDROID_NDK_HOME。

```sh
bash scripts/build_events.sh /tmp/adb-rebuild
python3 scripts/check_events.py /tmp/adb-rebuild
python3 scripts/build_zip.py --sync
python3 scripts/check_package.py
```

`build_bridge.sh` 将无线配对、取消配对、解除授权三个入口编译为 bridge.dex。源码按原 DEX 的调用行为重建，系统接口声明只供编译。可传入输出路径单独验证，不覆盖仓库内二进制。使用固定版本 JDK 和构建工具，任何字节差异均须复核。厂商系统不提供相关接口时仍需使用系统设置。

`build_events.sh` 调用 build_dex.sh 编译两份 DEX，再从 cable-event.c 生成五种架构的独立监听助手及 JNI 库。

## 回归检查

```sh
for test in tests/linux/*.py; do python3 "$test" || exit 1; done
python3 -m pip install playwright==1.55.0
CHROMIUM="$(command -v google-chrome)" python3 tests/webui.py
```

Linux 测试使用临时目录模拟 USB 插拔、无线调试、进程退出和配置迁移。浏览器测试使用模拟管理器。发版前仍需真机验证授权、重启、插拔、无线调试与不同管理器。检查工作流没有发布权限。


## 分发许可

构建器从仓库根目录读取 `LICENSE`、`THIRD_PARTY_NOTICES.md` 和 `licenses/Apache-2.0.txt`。每次构建会生成 WebUI 的离线许可区，并把三份文件及其校验值写入安装包。缺少正文或正文摘要不符时会停止构建。

更新依赖或版权信息时，先核对上游发布包与修改记录，再同步修改声明和 `scripts/build_zip.py` 内的校验基准。Apache-2.0 英文正文取自 [Apache Software Foundation](https://www.apache.org/licenses/LICENSE-2.0.txt)。本次变更不重写已发布的历史 ZIP。

## 更新界面图形和语言

- 用 Inkscape 从矢量稿导出模块图标。修改 WebUI 图标时，同时更新 assets/ui-icons.json 和页面内对应路径。
- 用简体中文维护 i18n/zh-CN.json，按相同顺序编辑 webroot/lang-*.js。保持数字、命令和参数不变。每种语言单独加载，不需要在手机安装翻译工具。翻译文件以 JSON 数据赋值，禁止加入可执行逻辑。
- 资源变更先核实来源并更新 docs/provenance.md。通过下列命令更新清单后检查 Git 差异。CI 仅读取清单，不自动批准变化。截图使用模拟数据。仅在确实需要时重新导出图片。

~~~sh
inkscape assets/icon.svg --export-filename=assets/icon.png --export-width=512 --export-height=512
python3 tests/locales_web.py --screenshots
python3 scripts/build_zip.py --sync
python3 tests/ui_sources.py --record
python3 tests/ui_sources.py
node tests/locales.js
python3 tests/locales_web.py
~~~

若仅检查 DEX，在准备好 JDK 21、SDK 35 和 Build Tools 35.0.0 后执行下列命令。

~~~sh
bash scripts/build_dex.sh /tmp/adb-dex
cmp bin/observer.dex /tmp/adb-dex/observer.dex
cmp bin/bridge.dex /tmp/adb-dex/bridge.dex
~~~

[Android 构建清单](android-build.json) 记录输入和产物。修改源码、脚本或编译器后，先在两个干净目录独立编译并核对产物，再根据实际改动复核并更新 SHA-256。CI 不自动改写清单。

ZIP 中各语言仅包含译文数组和索引摘要。共用中文索引由构建器写入包内的 locales.js。请用打包器输出安装，直接压缩开发目录会导致摘要与安装内容不一致。修改关键术语后同步复核 i18n/reviewed.json。脚本同时核对源码词典和打包后解码的全部词条。

scripts/retired.json 保留旧包的版本、版本码及摘要。正式版归档不得复用这些版本。发布前检查 packages 中的安装包、更新来源说明中的摘要并运行 tests/release.py。GitHub 附件直接取已核对的归档，避免不同 zlib 版本选择不同压缩方式而改变 ZIP 摘要。
