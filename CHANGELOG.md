# 更新记录

[下载最新正式版](https://github.com/zllsyyds/ksu-adb-control/releases/latest) · [使用说明](docs/description.md)

## v3.0.3

- 重绘模块与 WebUI 图标，使用新界面截图。根据简体中文重新整理 22 种语言，修正监听、插拔、磁贴等误译。
- 语言包共用中文词条索引。按需读取当前语言，读取失败时依次尝试英文和简体中文。保留原来的语言偏好。
- 修复多用户恢复时存储空间不足导致的部分写入。保留原有配置格式。
- 修复真机验收把 API 等级当作开关、关闭监听后引用旧结果、读取异常仍计作有效值的问题。
- 从源码重建两个 DEX，CI 逐字节比对 DEX 和五种架构的原生程序与 JNI 库。历史包从主分支移除，原始摘要、标签及 Release 保留。
- 本次使用 Linux 模拟环境和 Chromium 验证，未连接 Android 真机。详见[验收范围](docs/acceptance-303.md)。

## v3.0.2

- 本次连接点「结束并关闭」后重启监听，USB 调试保持关闭，重新插线后按原规则处理。
- 进阶时段和场景的「限制无线」现在同时约束后台监听和手动开启。只限制 USB 时保留无线调试。
- 关闭自动控制后恢复开启插线常亮前的设置。
- 延迟拔线后等待 USB 调试实际关闭，再按配置尝试关闭开发者选项。重新插线取消待处理操作，无线调试启用时跳过。
- 不再凭请求值判定 USB 模式切换成功。无法确认恢复时保留原始快照。
- 将上述行为及重新连接、无线调试保护纳入 CI。

## v3.0.1

- 重新整理外观译文和历史来源记录，补齐离线许可文件。
- 修复频道同步可能选错附件的问题，发送前校验下载内容。
- 完善版本、打包及下载校验，增加词典与历史包回归测试。

## v3.0.0

- 合并 USB 插拔与调试开关事件监听，拔线后按规则复查调试状态。
- 新增全局日志和真机验收，强停 adbd 默认关闭，保留无线调试保护。
- 优化平板、折叠屏和分屏布局，增加管理器桥接能力检测。

## 版本记录

### v2.1.0-beta.2（versionCode 68）· [Telegram 预发布版](https://t.me/ksuadb)

- WebUI 只检查 GitHub 正式版，预发布版和 CI 版改从频道下载。
- 补齐监听器打包清单，保留历史正式版下载。

### v2.1.0-beta.1（versionCode 67）· 预发布版

- 合并 USB 插拔和调试开关监听，修复拔线后调试重新开启、监听退出和状态不同步的问题。
- 增加全局日志、可选的 adbd 强停和重新插线恢复，保留无线调试保护。
- 优化后台读取、页面切换和滑动。

### v2.0.0（versionCode 62）— 2026-12-23 · 正式版

与 v1.0.1 相比，本版把连接规则、状态诊断与外观设置集中到模块 WebUI。无需安装配套应用。

- 功能与外观改为二级菜单，支持搜索、置顶常用功能和查看规则摘要。
- 优化页面切换、滚动和玻璃模糊的渲染时机，应用列表按需加载。
- 增加限时调试、直到拔线、临时暂停与恢复规则，允许按数据连接、时段、电量、日期和环境决定是否开启。
- 增加节假日与调休、熄屏限制、连接事件、可选使用统计和电脑授权变更提示。
- 增加本机配置快照、导入差异预览、升级备份和管理器操作按钮。
- 调整配置读写与监听进程检查，避免读取失败时用空数据覆盖原有选择。
- 补齐打包脚本中的规则、诊断、操作按钮与 WebUI 文件，保留版本化和固定名称两种下载方式。

[查看本版安装说明](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v2.0.0)

### v1.0.1（versionCode 36）— 2026-12-22 · 正式版

**KernelSU 官方模块目录准备**
- 新增 `module.yaml`：按 KernelSU Modules 官方 schema 填写 `id`、名称、简介、详情文档、许可证、作者、标签、图标、兼容性与 `release.assetPattern`。
- 新增 `docs/description.md`：单语言模块详情文档，说明功能、安装、WebUI、兼容性与链接。
- 新增 `assets/icon.png`：512×512 模块图标。
- 新增 `release.assetPattern: "disable_adb_inte-v*.zip"`，使同时附带通用文件名 ZIP 的 Release 仍只匹配一个模块包。
- README 增加 KernelSU 官方模块目录说明与提交步骤；模块结构补充 `module.yaml`、`docs/description.md`、`assets/icon.png`。
- 版本号提升为 `v1.0.1` / `versionCode 36`，用于开启 Release 不可变性后的新正式版发布。

### v1.0.0（versionCode 35）— 2026-12-22 · 首个正式版

**KernelSU 与开源规范**
- 按 KernelSU 官方模块规范复核：`module.prop` 字段与 `id` 规则、`LF` 换行、`MODDIR=${0%/*}` 路径推导、`customize.sh` sourced 脚本不 `exit`、热安装环境变量与 `hotinstall.sh` 行为。
- 修复 `customize.sh` 使用 `set_perm_recursive "$MODPATH"` 递归覆盖 `webroot` 权限/SELinux 上下文的问题：现在只给需要执行的脚本设置 `0755`，不触碰 `webroot`，符合 KernelSU 官方警告。
- 按 GitHub 开源规范为全部源码与配置文件添加 `SPDX-License-Identifier: MIT` 许可证标识。
- 新增 `CONTRIBUTING.md`：贡献流程、许可证、注释规则、功能同步检查点、兼容性要求、提交前检查与 Release 规则。
- README 增加兼容性、WebUI 桥接与开源规范说明，并补充 `CONTRIBUTING.md` 与 `webroot/locales.js` 结构条目。

**多手机/平板与管理器兼容**
- 扩展 `PATH`：兼容 `/data/adb/ksu/bin`、`/data/adb/magisk`、`/data/adb/ap/bin`、`/data/adb/apd/bin` 等管理器目录。
- `unload_modules` 增加 Magisk / APatch busybox 的 `rmmod` 回退。
- 新增 `decode_base64_file`：系统 `base64` 缺失时自动回退 KernelSU / Magisk / APatch 自带 busybox。
- `usb_state` 新增扫描所有名称含 `usb/pc_port/typec/otg` 的 `power_supply` 子目录中的 `online` 节点，提升平板/折叠屏/自定义节点机型兼容性。
- WebUI 支持将 `window.kernelsu` / `window.KernelSU` 别名到官方 `ksu` 桥接；`moduleInfo()` 增加异常保护；无桥接时显示多管理器兼容提示，不再误覆盖应用列表提示。

**Bug 修复**
- 修复在无 WebUI 桥接环境下进入“功能”页时，应用列表原有兼容提示被“正在加载应用列表…”覆盖的问题。
- `loadUserApps` 仅在存在 root 执行桥接时触发，避免无桥接环境产生无效查询与错误提示。
- 复核并保持：安全模式检测、监听进程清理、CRLF 配置读取、连续返回三次退出、底栏滑动、选择器定位与页面切换逻辑。

**文档**
- 版本号提升为 `v1.0.0` / `versionCode 35`。
- README 与 CHANGELOG 更新为首个正式版状态。

### v0.12.0（versionCode 34）— 2026-12-22 · 预发布

**按仓库规则完善注释与详细说明**
- 统一所有代码文件的文件头说明：作用、调用关系、执行时机、输入输出、依赖、注意事项。
- `bin/common.sh` 增加函数速查表；`bin/usb_watch.sh`、`bin/ctl.sh`、`service.sh`、`hotinstall.sh`、`bin/apply.sh`、`customize.sh` 增加初学者语法解释与系统命令说明。
- `webroot/index.html` 为主要 JS 函数补充用途、参数与执行流程注释（工具函数、国际化、配置、状态、事件绑定、更新检测等）。
- `webroot/locales.js` 增加词典结构、字段说明与新增文案步骤注释。
- `config.prop` 增加配置格式与手动编辑说明。
- `README.md` 增加“代码与注释规范”章节，说明注释要求、功能开关同步点、版本号同步点、提交前检查与 Release 规则。

**文档修正**
- 修正 README 打包文件名说明为 `disable_adb_inte-vX.Y.Z.zip`，并补充 `packages/` 内置下载副本说明。

**版本**
- 版本号提升为 `v0.12.0` / `versionCode 34`，Release 标记为预发布版本（Pre-release）。
- 按维护者要求，将 `v0.11.5` 与 `v0.12.0` 两个 Release 均调整为预发布（Pre-release），并取消 Latest 标记。

### v0.11.5（versionCode 33）— 2026-12-22 · 预发布

**预发布说明**
- 完成全部功能检查与已知 bug 修复，标记为预发布版本。
- 保持与 `v0.11.2` 相同的安装方式、配置格式和热安装机制，可直接覆盖升级。

**面向初学者的详细注释**
- 为 `service.sh`、`hotinstall.sh`、`bin/apply.sh`、`bin/common.sh`、`bin/ctl.sh`、`bin/usb_watch.sh`、`customize.sh`、`scripts/build_zip.py` 增加“给第一次看代码的人”说明块。
- 对 shell 语法、变量、函数、参数、返回值、Android 系统命令（settings/getprop/rmmod/dumpsys/sysfs）和 KernelSU 安装器变量（MODPATH/ui_print/set_perm/KSU_HAS_HOT_INSTALL）逐项解释。
- WebUI 文件顶部增加 HTML/CSS/JS 结构说明与阅读路线；核心函数补充用途、参数、执行顺序和注意事项注释。

**最终检查与修复**
- `bin/common.sh` 的 `load_config` 统一去除配置值末尾的 `\r`，修复 `apply.sh`、`hotinstall.sh`、`usb_watch.sh` 读取 Windows CRLF 配置时开关判断失效的问题。
- 复核安全模式检测、模块目录推导、监听进程清理、监听重启反馈、WebUI 首屏加载与返回退出逻辑。
- 复核模块 ZIP 文件清单、权限位、`packages/` 内置下载副本与版本号一致性。

**文档**
- 版本号提升为 `v0.11.5` / `versionCode 33`。
- README 更新版本说明，并保留历史预发布版本记录。

### v0.11.2（versionCode 32）— 2026-12-22

**首屏加载优化**
- 首屏关键路径只保留外观、语言、事件绑定与页面结构初始化；配置读取、状态查询、系统取色延后到首屏绘制后的空闲时间执行。
- 首页状态卡片新增本地缓存：打开 WebUI 时先显示上次状态，shell 状态返回后再静默刷新，无需等待。
- 应用列表改为首次进入“功能”页时按需加载，避免启动时枚举全部用户应用和渲染隐藏列表。
- 中文界面首次加载跳过整棵 DOM 的翻译遍历；翻译函数对纯英文/数字文本提前返回，减少词典扫描。
- 进入功能页时先显示“正在加载应用列表…”，数据返回后原地刷新，避免空白占位。

**代码注释**
- 为 `service.sh`、`hotinstall.sh`、`bin/common.sh`、`bin/ctl.sh`、`bin/usb_watch.sh`、`bin/apply.sh`、`scripts/build_zip.py` 补充函数说明、执行流程与注意事项注释。
- 为 WebUI 的国际化、配置、状态缓存、自定义选择器、底栏滑动、外观应用、返回退出与首屏初始化补充维护注释。

**Bug 修复**
- 修复 `service.sh` 第二次安全模式检测缺少 `ro.bootmode=safemode` 判断的问题。
- 修复 `cleanup_stray_watchers` 可能误杀其它模块同名 `usb_watch.sh` 进程的问题，限定只清理本模块监听进程。
- 修复 `ctl.sh restart-watcher` 在监听未启用时仍返回 `WATCHER=started` 的问题，WebUI 同步给出准确提示。
- 加固 `service.sh` / `hotinstall.sh` 的模块目录推导，兼容在模块目录内手动执行。

**文档**
- 版本号提升为 `v0.11.2` / `versionCode 32`。

### v0.11.1（versionCode 31）— 2026-12-21

**新增连续返回三次退出**
- 在主页连续返回三次可退出 WebUI，前两次提示「再返回 2 次退出」「再返回 1 次退出」。
- 连续返回时间窗口为 1.8 秒，超时后计数重置；切换页面也会重置计数。
- 兼容系统返回（popstate）与边缘返回手势（预测性返回 / 横移返回）。
- 在主页增加历史保护状态，避免未满三次时直接离开 WebUI；第三次调用 KernelSU WebUI 的退出接口 `ksu.exit()`。
- 新增提示文案补充英文与繁体中文翻译。

**文档**
- 版本号提升为 `v0.11.1` / `versionCode 31`。

### v0.11.0（versionCode 30）— 2026-12-21

**页面切换与整体 UI 优化**
- 移除全局 `scroll-behavior: smooth`，并在切页时临时强制即时滚动，解决切换页面时页面从原位置缓慢滚回顶部造成的卡顿与跳动。
- 移除 `body` 上的 `background-attachment: fixed`，改为独立固定背景层 `body::before`，减少滚动与切页时的背景重绘。
- 拆分全局液态玻璃的 `backdrop-filter`：仅顶栏、底栏与弹窗保留背景模糊；卡片改为半透明玻璃底色、边框、高光与阴影，显著降低合成层开销。
- 优化切页过渡：使用更短的 `transform + opacity` 动画与更顺滑的缓动曲线；设置分类切换也加入轻量过渡。
- 加入 `prefers-reduced-motion` 适配，系统减少动态效果时自动关闭过渡动画。
- 页面切换逻辑保持即时刻切换，不在切页时额外执行状态刷新。

**文档**
- 版本号提升为 `v0.11.0` / `versionCode 30`。

### v0.10.7（versionCode 29）— 2026-12-21

**导航栏按住效果与丝滑滑动**
- 新增按住反馈：手指按住底栏时，按下的标签轻微放大并变为主题色，选中胶囊同步轻微放大。
- 拖动经过不同标签时目标标签放大高亮，并触发轻微触感反馈（设备支持时）。
- 按住滑动改为连续跟随手指：选中胶囊按手指位置实时移动，不再按标签离散跳动。
- 拖动更新使用 `requestAnimationFrame` 合并处理，避免一帧多次写入样式。
- 松手后选中胶囊平滑回弹到目标标签位置，并切换到对应页面。
- 拖拽过程中根据底栏缩放比例换算局部坐标，保证缩放后的定位准确。

**文档**
- 版本号提升为 `v0.10.7` / `versionCode 29`。

### v0.10.6（versionCode 28）— 2026-12-21

**底部导航按住滑动与选择器修复**
- 底部导航新增按住横向滑动选择：手指按住底栏并左右拖动时，选中胶囊跟随最近标签移动并高亮目标；松手自动切换到对应页面。
- 滑动过程中临时关闭位移动画并跟随手指实时定位；松手后恢复过渡动画。
- 防止导航拖拽与页面切换手势、预测性返回手势冲突；拖拽结束后抑制误触点击。
- 修复自定义选择器 UI 错位：
  - 选择器触发按钮包裹在相对定位容器中，菜单改为锚定触发按钮的绝对定位浮层。
  - 菜单默认向下展开，按钮位于屏幕下半部时自动向上展开，并与触发按钮右边缘对齐。
  - 根据上下可用空间自动限制菜单最大高度。
- 保留轻量 transform 滑动动画与角标位置修复。

**文档**
- 版本号提升为 `v0.10.6` / `versionCode 28`。

### v0.10.5（versionCode 27）— 2026-12-21

**修复导航滑动与卡顿**
- 修复导航栏选中胶囊滑动不生效：不再使用 Web Animations API 动画 `width/height/top` 等布局属性，改为 CSS `transform` 位移过渡，兼容性更好且由合成器处理。
- 胶囊收缩效果改由 `::before` 伪元素的 `transform: scaleX()` 实现，不再触发布局重排。
- 移除整页横向位移动画，恢复轻量透明度切页过渡，避免大范围重绘导致卡顿。
- 合并导航指示器更新调用：使用单个 `requestAnimationFrame` 调度并取消重复帧，减少强制重排。
- 优化全局液态玻璃：小型控件（统计块、按钮、输入框、选择器、搜索框等）不再各自应用 `backdrop-filter`，仅保留半透明玻璃底色，显著减少 GPU 合成层数量。
- 保留导航栏角标锚定修复与轻量滑动效果。

**文档**
- 版本号提升为 `v0.10.5` / `versionCode 27`。

### v0.10.4（versionCode 26）— 2026-12-21

**导航栏滑动效果与角标修复**
- 导航栏选中指示器新增「收缩为圆形 → 滑动到目标标签 → 展开为胶囊」的动画（约 420ms），更接近系统底栏的液态滑动效果。
- 平滑切页改为方向感知的横向滑动：切换到右侧标签时从右侧滑入，切回左侧标签时从左侧滑入。
- 修复导航栏角标位置错误：角标现在锚定在图标容器右上角，随图标尺寸和底栏样式自适应，不再偏离图标。
- 角标在底栏缩放、紧凑/新视图/贴底样式下保持相对图标的一致定位。

**文档**
- 版本号提升为 `v0.10.4` / `versionCode 26`。

### v0.10.3（versionCode 25）— 2026-12-21

**修复与界面调整**
- 修复底部导航栏选中指示器错位：改用按钮实际布局尺寸与偏移定位，避免界面缩放、底栏缩放和屏幕尺寸变化导致的高亮胶囊错位。
- 底部导航指示器增加位置、尺寸过渡，并支持窗口尺寸变化与页面切换后自动重新定位。
- 所有下拉选择框改为自定义浮层选择器：
  - 触发按钮为圆角胶囊样式，带下拉箭头。
  - 点击后弹出圆角悬浮菜单，选项居中排列。
  - 当前选项以主题色高亮并显示勾选标记。
  - 支持点击外部、按 Esc、滚动或切页时自动关闭。
  - 原生 select 保留在 DOM 中，值与 change 事件保持同步。
- 修复多语言切换后自定义选择器按钮文字与菜单选项翻译不同步的问题。

**文档**
- 版本号提升为 `v0.10.3` / `versionCode 25`。

### v0.10.2（versionCode 24）— 2026-12-21

**新增**
- 设置「外观 → 界面」新增「UI 模糊程度」滑条（0%–100%），用于调节外观 UI 与液态玻璃效果的模糊强度。
- 该滑条同时作用于全局液态玻璃（卡片、顶栏、底栏、弹窗、按钮、输入框等）与底栏液态玻璃渲染模式。
- 新增文案补充英文与繁体中文翻译。

**文档**
- 版本号提升为 `v0.10.2` / `versionCode 24`。

### v0.10.1（versionCode 23）— 2026-12-21

**UI 圆滑度优化**
- 顶部标题区改为圆角卡片（26px 圆角、内边距、阴影与渐光装饰），标题字号与副标题行距优化。
- 全局卡片圆角从 18px 提升到 22px，间距与阴影更柔和。
- 按钮、小按钮、输入框、下拉框、搜索框与列表改为更圆润的圆角或胶囊样式，并增加平滑过渡。
- 开关增大并优化滑块动画曲线；设置分类标签增加过渡；滚动条改为圆角细条。
- Material / Miuix 界面风格与不同屏幕宽度下的顶栏圆角同步适配。

**文档**
- 版本号提升为 `v0.10.1` / `versionCode 23`。

### v0.10.0（versionCode 22）— 2026-12-21

**底栏与液态玻璃**
- 模糊仅作用于底栏：移除顶栏模糊与吸顶效果，底栏模糊强度可通过「背景模糊」滑块（0%–100%）调节。
- 新增底栏样式「新视图」，底栏样式支持默认 / 新视图 / 紧凑 / 贴底。
- 新增底栏「渲染模式」：标准 / 液态玻璃。
- 新增底栏位置：靠上 / 适中 / 靠下。
- 新增「悬浮底栏缩放」80%–120%。
- 新增「平滑切页」开关与底栏滑动选择指示器，切页时指示器平滑滑动并播放页面过渡动画。
- 新增「全局液态玻璃」开关：为整个界面（卡片、顶栏、底栏、弹窗、按钮、输入框、统计块等）启用液态玻璃效果。
- 新增文案补充英文与繁体中文翻译。

**文档**
- 版本号提升为 `v0.10.0` / `versionCode 22`。

### v0.9.0（versionCode 21）— 2026-12-21

**修复与新增**
- 修复预测性返回手势：启用后从屏幕左边缘拖动可实时预览返回动画，松手达到阈值即返回上一页；同时保留历史记录支持系统返回键。
- 新增界面风格设置：默认 / Material / Miuix，切换后整体卡片圆角、阴影、按钮和控件风格随之变化。
- 新增自定义主题壁纸：
  - 支持选择本地图片作为界面背景，自动压缩为最大 1280px 的 JPEG 后保存到本机。
  - 支持壁纸暗度调节（0%–80%）与清除壁纸。
  - 设置页显示壁纸预览。
- 新增文案补充英文与繁体中文翻译。

**文档**
- 版本号提升为 `v0.9.0` / `versionCode 21`。

### v0.8.0（versionCode 20）— 2026-12-21

**界面与导航设置**
- 设置「外观」新增「界面」分区：
  - 模糊：启用顶栏和底栏的背景模糊效果。
  - 界面缩放：80%–110%，5% 步进。
- 设置「外观」新增「导航」分区：
  - 悬浮底栏样式：默认 / 紧凑 / 贴底。
  - 导航栏角标：在主页与功能页显示已启用功能数量、已选应用数量。
  - 预测性返回手势：启用后页面切换写入浏览历史，系统返回键可按历史回退。
  - 横移返回手势：从屏幕左边缘向右滑动返回上一页。
  - 页面切换手势：跨轴拦截（内容区域左右滑动切换页面）、仅边缘、关闭。
- 所有界面/导航设置保存在本机 `localStorage` 的 `adb_control_appearance` 中。
- 多语言词典补充以上新增文案的英文与繁体中文翻译。

**文档**
- 版本号提升为 `v0.8.0` / `versionCode 20`。

### v0.7.0（versionCode 19）— 2026-12-20

**多语言与外观**
- 设置「通用」新增语言选择，包含跟随系统与全部 23 种语言分类：العربية、Azərbaycanca、বাংলা、Deutsch、Ελληνικά、English、Español、فارسی、Français、Bahasa Indonesia、Italiano、日本語、한국어、Português、Polski、Русский、ไทย、Filipino、Türkçe、Українська、Tiếng Việt、简体中文、繁體中文。
- 语言选择与界面翻译即时生效并保存；支持完整英文、繁体中文界面，其余语言提供设置/外观术语翻译，模块特有文案无翻译时回退英文。
- 设置「外观」新增以下外观项：
  - 模式：跟随系统 / 浅色 / 深色 / 纯黑（AMOLED）。
  - 启用 Monet 颜色（支持读取系统主题色，失败时回退默认色；关闭后折叠配色选项）。
  - 强调色 16 色、色彩风格 6 种、色彩标准 2 种（持久化并应用）。
  - 界面缩放 80%–110%（5% 步进）。
- 移除 WebUI 右上角界面颜色按钮，主题切换统一放到设置 → 外观。
- README 增加英文介绍与预发布/测试范围说明。

**文档**
- 版本号提升为 `v0.7.0` / `versionCode 19`。

### v0.6.0（versionCode 18）— 2026-12-20

**设置与更新**
- 设置页增加「通用」「外观」分类切换：
  - 通用：更新检测、导出日志、关于。
  - 外观：界面主题选择（跟随系统 / 日间 / 夜间），与右上角主题按钮保持同步。
- 检测到新版本后提供两个下载入口：
  - 「内置下载」：从仓库 `packages/` 中的当前版本安装包副本（raw.githubusercontent 优先、jsDelivr 回退）获取，通过 `ctl.sh save-base64` 分块写入并用 `finish-download` 落盘到系统 Download 目录，显示成功路径或失败原因。
  - 「前往仓库下载」：打开 GitHub Release 页面手动下载。
- `ctl.sh` 新增 `save-base64`、`finish-download` 命令，支持分块 base64 写入与文件大小校验，保存目录优先 `/storage/emulated/0/Download`，回退 `/sdcard/Download`、`/data/local/tmp`。
- `scripts/build_zip.py` 构建时同步生成 `packages/disable_adb_inte-vX.Y.Z.zip` 作为内置下载源（只保留当前版本）。
- `.gitignore` 放行 `packages/` 下的版本包。

**文档**
- 版本号提升为 `v0.6.0` / `versionCode 18`。

### v0.5.2（versionCode 17）— 2026-12-20

**调整**
- 导出日志默认保存目录改为下载目录：优先 `/storage/emulated/0/Download`，回退 `/sdcard/Download`，都不可用时回退 `/data/local/tmp`。
- WebUI 导出日志说明同步更新为“保存到 Download 下载目录”。

**文档**
- 版本号提升为 `v0.5.2` / `versionCode 17`。

### v0.5.1（versionCode 16）— 2026-12-20

**界面调整**
- 底部导航增加中间「功能」页，导航顺序为：主页 / 功能 / 设置。
- 将所有功能开关移至「功能」页：自动开关 USB 调试（含应用保护与应用选择器）、开机行为（卸载模块开关与模块名、开机 ADB/开发者选项开关）。
- 主页保留当前状态卡片与「快捷功能」按钮（USB 调试开关、开发者选项开关、重启监听、刷新状态）。
- 设置页新增「导出日志」：调用 `ctl.sh export-logs` 生成 `disable_adb_inte-log-时间戳.txt`，包含模块信息、状态、配置、应用列表、监听日志与配置内核模块加载情况；优先保存到 `/storage/emulated/0/Download/DSH-Go`，依次回退到 `/sdcard/Download/DSH-Go`、`/sdcard/Download`、`/data/local/tmp`。

**文档**
- 版本号提升为 `v0.5.1` / `versionCode 16`。

### v0.5.0（versionCode 15）— 2026-12-20

**新增界面功能**
- WebUI 新增底部导航栏，包含「主页」「设置」两个页面。
- 「关于」从右上角移入设置页，通过「关于 ADB 智能控制」入口打开弹窗，保留开发者信息、贡献者信息与仓库地址。
- 设置页新增「更新」区块：
  - 检测方式可选择「正式版」或「预发布版」（偏好保存到 localStorage）。
  - 「立即检测」通过 GitHub Releases API 查询对应通道最新版本，与当前版本比较，显示检测时间、最新版本、更新提示与 Release 链接。
  - 检测失败时显示错误原因与网络提示。
- 切换页面时顶部标题/副标题同步变化；设置页期间暂停状态轮询，主页恢复轮询。
- 底部导航与弹窗、Toast 层级适配，内容底部留出导航空间。

**文档**
- 版本号提升为 `v0.5.0` / `versionCode 15`。

### v0.4.1（versionCode 14）— 2026-12-20

**界面调整**
- 开机卸载内核模块开关（`BOOT_UNLOAD_INTE`）关闭后，自动折叠「开机卸载的内核模块名」输入区及保存按钮。
- 重新开启该开关后恢复显示；切换失败回滚时折叠状态同步恢复。

**文档**
- 版本号提升为 `v0.4.1` / `versionCode 14`。

### v0.4.0（versionCode 13）— 2026-12-20

**多品牌与平板兼容**
- USB 检测扩展：支持 `pc_port/typec_connected`、`usb/connected_to_source`、`usb/otg_online`、`usb/typec_online` 等节点；扫描名称含 `usb`/`pc_port`/`typec`/`otg` 的 `power_supply` 子目录；兼容 `/sys/class/android_usb/android0/state` 等旧版/厂商节点；`dumpsys usb` 兜底兼容大小写与 `state=CONNECTED/CONFIGURED` 格式。
- 前台应用解析兼容更多 `dumpsys activity activities`/`dumpsys window` 输出（`topResumedActivity`、`mResumedActivity`、`ResumedActivity`、`mFocusedActivity`、`mFocusedWindow` 等，带/不带 `u0` 均可解析）。
- 应用进程检测增加 `ps -o NAME` 与旧版 `ps` 回退。
- `settings` 命令增加 `/system/bin/settings` 回退；公共脚本补充 `/system/bin`、`/system/xbin`、`/vendor/bin`、`/data/adb/ksu/bin` 到 `PATH`。
- 卸载内核模块改用通用 `unload_modules`：依次尝试 `rmmod`、`/system/bin/rmmod`、`/system/xbin/rmmod`、`busybox`、KernelSU busybox。
- 新增 `UNLOAD_MODULES` 配置（默认 `inte`）与 WebUI「开机卸载的内核模块名」输入框，可按品牌/机型填写模块名列表；`ctl.sh set-modules` 负责校验并保存。
- 开机等待 `sys.boot_completed` 超时由 120 秒延长到 240 秒，兼容启动较慢的平板设备。
- WebUI 增加宽屏适配：屏幕宽度 ≥720px 时页面最大宽度 720px，状态卡片改为四列。

**文档**
- README 增加多品牌/平板兼容说明、`UNLOAD_MODULES` 配置项，并明确目前仍仅在一加手机实机测试过。
- 版本号提升为 `v0.4.0` / `versionCode 13`。

### v0.3.5（versionCode 12）— 2026-12-20

**说明更新**
- 明确 `inte` 内核模块是系统反作弊检测相关模块，模块在开机时尝试 `rmmod inte` 以卸载该系统反作弊检测。
- 标注当前仅测试过 OnePlus（一加）手机；其他品牌/机型的模块名、存在情况与可卸载性可能不同，未验证。
- README、WebUI 状态与开机行为说明、「关于」弹窗、配置注释、安装提示同步补充以上说明。

**文档**
- 版本号提升为 `v0.3.5` / `versionCode 12`。

### v0.3.4（versionCode 11）— 2026-12-20

**新增**
- WebUI 右上角新增「关于」入口按钮，与主题切换按钮并排。
- 「关于」弹窗展示开发者信息（zllsyyds）和仓库地址（https://github.com/zllsyyds/ksu-adb-control）。
- 弹窗支持点击关闭按钮、点击遮罩、按 Esc 关闭，并锁定背景滚动。

**文档**
- 版本号提升为 `v0.3.4` / `versionCode 11`。

### v0.3.3（versionCode 10）— 2026-12-20

**修复卡顿**
- 修复功能开关切换严重卡顿：`stop_watcher` 不再每次遍历 `/proc/[0-9]*` 扫描旧监听进程，切换开关时只按 PID 文件结束当前监听进程，耗时从可能数百毫秒/秒级降到极低。
- `/proc` 残留旧监听清理拆分为独立函数 `cleanup_stray_watchers`，只在开机、安装/热安装和手动「重启监听」时执行，不参与日常开关切换。
- WebUI 开关改为乐观更新：点击后立即切换开关并折叠/展开界面，再在后台调用 `ctl.sh toggle` 同步；失败时自动回滚并提示错误。
- 监听进程启动时重定向标准输入，避免后台进程继承调用方输入描述符。

**文档**
- 版本号提升为 `v0.3.3` / `versionCode 10`。

### v0.3.2（versionCode 9）— 2026-12-20

**界面与交互优化**
- 优化 WebUI 开关响应：切换配置后直接使用 `ctl.sh toggle` 返回值更新本地状态，不再额外读取一次配置文件；状态刷新在交互期间暂停，避免并发请求造成卡顿。
- 移除「无数据线时关闭开发者选项」配置项 `NOUSB_DEV_OFF`，自动开关不再修改开发者选项。
- 自动开关卡片合并「启用应用保护」及应用选择器，自动开关只针对 USB 调试。
- 自动开关 USB 调试总开关关闭后，下方设置折叠隐藏；监听服务停止，仅保留状态卡片查看数据线、USB 调试与开发者选项。
- 快捷操作按钮改为「立即开启 USB 调试」「立即关闭 USB 调试」，只操作 `adb_enabled`，不再连带开启开发者选项；开发者选项继续由「开启开发者选项」「关闭开发者选项」按钮单独控制。
- 优化监听进程停止逻辑：去除同步等待，避免开关切换卡顿；清理旧监听时只匹配 `sh .../usb_watch.sh` 进程，避免误杀其他 shell。

**文档**
- 版本号提升为 `v0.3.2` / `versionCode 9`。

### v0.3.1（versionCode 8）— 2026-12-20

**新增 / 调整**
- 监听服务生命周期优化：当自动开关全局开关（`AUTO_SWITCH`）关闭且应用保护（`APP_GUARD`）关闭时，`bin/usb_watch.sh` 自动退出，不再每 2 秒轮询。
- 监听停止后，WebUI 仍可查看数据线是否连接、USB 调试是否开启、开发者选项是否开启等状态，不再执行自动切换。
- 重新开启自动开关或应用保护时，`ctl.sh toggle` 会自动恢复监听。
- 应用保护不再受 `AUTO_SWITCH` 影响：全局开关只控制插拔线与无数据线时的自动切换，应用保护独立运行。
- `apply.sh` 安装后立即应用时会同时检测所选应用是否在前台。

**文档**
- 版本号提升为 `v0.3.1` / `versionCode 8`。

### v0.3.0（versionCode 7）— 2026-12-20

**新增**
- 新增配置项 `AUTO_SWITCH=开启`：**自动开关全局开关**。关闭后，插拔数据线、无数据线、所选应用前台的所有自动切换均不执行，手动按钮与开机行为仍按各自开关独立生效。
- `ctl.sh` 新增 `dev-on`、`dev-off` 命令，WebUI 快捷操作新增「开启开发者选项」「关闭开发者选项」两个独立按钮。

**调整**
- **插线自动开启 USB 调试只开启 USB 调试**：修复原来插线时同时打开开发者选项的行为，现在 `PLUG_ADB_ON` 仅执行 `adb_enabled=1`，不再连带设置 `development_settings_enabled`。
- **拔线自动关闭 USB 调试**：保留拔线后自动关闭 USB 调试的逻辑，无数据线时仍可按 `NOUSB_DEV_OFF` 关闭开发者选项。
- 开发者选项的开启/关闭改为独立手动操作，避免与插线自动开关相互干扰。

**文档**
- 版本号提升为 `v0.3.0` / `versionCode 7`。

### v0.2.4（versionCode 6）— 2026-12-19

**修复**
- 修复“安装后仍需重启才能使用”的问题：`customize.sh` 不再只在安装阶段直接调用 `apply.sh`，而是按 KernelSU 官方「热安装」机制请求立即应用。
  - 当 `KSU_HAS_HOT_INSTALL=true` 时导出 `MODULE_HOT_INSTALL_REQUEST=true` 与 `MODULE_HOT_RUN_SCRIPT=hotinstall.sh`。
  - KernelSU 在安装成功后会立即替换模块目录并执行 `hotinstall.sh`，不再留下 update 标记，管理器不会提示重启。
- 新增 `hotinstall.sh`：安全模式检测 → 卸载 `inte` → 按当前数据线与前台应用状态应用规则 → 启动监听。
- 将用户配置和应用列表迁移到持久化目录 `/data/adb/disable_adb_inte/`，热安装或升级替换模块目录时不会丢失配置与已选应用。
- 监听日志与 PID 文件迁移到 `/data/adb/disable_adb_inte/state/`。
- `stop_watcher` 增加按 `/proc` 清理旧监听实例的逻辑，避免热更新后新旧监听同时运行。
- 老版本 KernelSU 不支持热安装时回退为安装阶段尽力应用，WebUI 仍需重启后可用。

### v0.2.3（versionCode 5）— 2026-12-19

**新增**
- 新增 `bin/apply.sh`：安装完成后立即执行一次加载逻辑。
- `customize.sh` 在设置权限、清理旧状态后自动调用 `apply.sh`，实现**安装即加载，无需重启**。
- `apply.sh` 会：安全模式检测 → 按配置卸载 `inte` → 按当前数据线状态立即应用自动规则 → 启动后台监听。

**其他**
- 仓库中 `module.prop` 的作者更新为 `zllsyyds`。
- README 增加历史版本表格与更完整的使用说明。

### v0.2.2（versionCode 4）— 2026-12-19

**按 KernelSU 官方规范改造**
- 使用官方 [kernelsu](https://www.npmjs.com/package/kernelsu) WebUI 库（`3.3.0`，Apache-2.0）并内联打包进 `webroot/index.html`。
- WebUI 改用官方 `exec`、`toast`、`pm`、`moduleInfo` API，不再手写 `ksu.exec` 回调。
- 应用选择器优先使用官方 `pm.listPackages('user')` 与 `pm.getPackagesInfo()`。
- 修正 `webroot` 权限处理：不再由 `customize.sh` 手动设置，交由 KernelSU 安装器自动设置权限与 SELinux 上下文。
- `service.sh` 使用官方推荐的 `MODDIR=${0%/*}` 写法。
- 修复 WebUI 初始化时 `window` 暂时性死区问题（延迟初始化）。
- 版本号提升为 `v0.2.2` / `versionCode 4`。

### v0.2.1（versionCode 3）— 2026-12-19

**新增**
- WebUI 新增「应用打开时关闭 ADB」卡片与应用选择器，支持搜索与刷新。
- 新增配置项 `APP_GUARD=开启`；应用列表保存在 `applist.txt`，每行一个包名。
- `ctl.sh` 新增 `set-apps` 命令，用于校验、去重并保存应用列表。
- 监听脚本新增前台应用检测：
  - 先用 `ps -A -o NAME`（失败时回退 `ps -A`）判断所选应用进程是否在运行；
  - 再用 `dumpsys activity activities`（回退 `dumpsys window`、`dumpsys activity top`）解析前台包名；
  - 所选应用在前台时优先关闭 ADB，离开后按插线规则恢复。
- 版本号提升为 `v0.2.1` / `versionCode 3`。

### v0.2.0（versionCode 2）— 2026-12-19

**新增**
- 新增配置文件 `config.prop`，提供以下开关：
  - `PLUG_ADB_ON`：插线自动开启 USB 调试与开发者选项
  - `UNPLUG_ADB_OFF`：拔线自动关闭 USB 调试
  - `NOUSB_DEV_OFF`：无数据线时关闭开发者选项
  - `BOOT_UNLOAD_INTE`：开机卸载 `inte`
  - `BOOT_CLOSE_ADB`：开机关闭 ADB
  - `BOOT_CLOSE_DEV`：开机关闭开发者选项
- 新增 `bin/common.sh`、`bin/usb_watch.sh`、`bin/ctl.sh`：
  - 后台监听每 2 秒检测一次 USB 插拔状态；
  - USB 检测优先读取 sysfs 的 `connected` 节点，回退 `online`，最后使用 `dumpsys usb`；
  - `ctl.sh` 提供 `status`、`toggle`、`adb-on`、`adb-off`、`apply`、`restart-watcher`。
- 新增 KernelSU WebUI（`webroot/index.html`）：
  - 状态卡片：数据线、USB 调试、开发者选项、监听服务、`inte` 模块状态；
  - 自动开关、开机行为、快捷操作区块；
  - 支持日夜主题切换与 2 秒自动刷新。
- 新增 `customize.sh` 安装脚本，负责设置脚本权限与清理旧状态。
- 版本号提升为 `v0.2.0` / `versionCode 2`。

### v0.1.0（versionCode 1）— 2026-12-19

**初始版本**
- 仅包含 `module.prop` 与 `service.sh`。
- 开机在 `late_start service` 阶段执行：
  - 安全模式检测（`ro.boot.safeboot`、`persist.sys.safemode`、`ro.bootmode`）；
  - 卸载 `inte` 内核模块，失败忽略；
  - 等待 `sys.boot_completed=1`，最多 120 秒；
  - 关闭 ADB 调试（`adb_enabled=0`）与开发者选项（`development_settings_enabled=0`）；
  - 执行完毕立即退出，不常驻后台。

## 仓库与发布记录

均发生在 2026-12-19：

1. 创建仓库并初始化 `main` 分支，提交模块源码、README、MIT LICENSE、`.gitignore` 与 `scripts/build_zip.py`。
2. 创建公开仓库 `zllsyyds/ksu-adb-control`，添加 topics：`adb`、`android`、`kernelsu`、`module`、`root`、`webui`。
3. 发布 `v0.2.3` Release，附带 `disable_adb_inte-v0.2.3.zip` 与 `disable_adb_inte.zip`。
4. 清理账号下无关 fork 仓库：删除 `zllsyyds/MyClash`、`zllsyyds/Bettbox`，仅保留 `ksu-adb-control`。
5. 整理历史版本：按 `v0.1.0 → v0.2.0 → v0.2.1 → v0.2.2 → v0.2.3` 重建 Git 提交历史与标签，并创建对应 Release：
   - `v0.1.0`：`disable_adb_inte-v0.1.0.zip`
   - `v0.2.0`：`disable_adb_inte-v0.2.0.zip`
   - `v0.2.1`：`disable_adb_inte-v0.2.1.zip`
   - `v0.2.2`：`disable_adb_inte-v0.2.2.zip`
   - `v0.2.3`：`disable_adb_inte-v0.2.3.zip`、`disable_adb_inte.zip`
6. README 增加“历史版本”表格，链接到各版本 Release。
7. README 增加“贡献者”区块。
8. 用户反馈安装后仍需重启；按 KernelSU 官方热安装文档修复，发布 v0.2.4。
9. 将 `v0.1.0`–`v0.2.4` 全部 Release 标记为 Pre-release，并取消 Latest 标记，明确当前均非正式版。
10. 按用户要求，将所有版本统一改为 `0.x.y` 形式：`v0.1.0`、`v0.2.0`、`v0.2.1`、`v0.2.2`、`v0.2.3`、`v0.2.4`；同步更新标签、Release、安装包文件名与文档。
