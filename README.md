# ksu-adb-control

<p align="right">
  介绍语言：<strong>简体中文</strong>（默认） · <a href="#english">English</a>
</p>

**ADB 智能控制** —— 一个按 [KernelSU 官方文档](https://kernelsu.org/) 规范开发的 KernelSU 模块，让 USB 调试只在需要时开启。

- 插上数据线自动开启 USB 调试，拔下自动关闭
- 所选应用在前台运行时自动关闭 USB 调试，离开后按插线规则恢复
- 开机卸载 `inte` 内核模块（系统反作弊检测，卸载模块名可在 WebUI 配置）
- 开发者选项独立开启/关闭，WebUI 实时配置状态
- KernelSU 官方热安装，安装后立即生效，无需重启
- 已加入多品牌手机 / 平板兼容回退

> **版本状态：正式版（Stable）**：`v1.0.1` 是当前正式版；`v1.0.0` 是首个正式版；此前的 `v0.1.0`–`v0.12.0` 均为测试/预发布版本。

## 基本信息

| 项目 | 内容 |
| --- | --- |
| 模块 ID | `disable_adb_inte` |
| 当前版本 | `v1.0.1`（versionCode 36，正式版） |
| 开发者 | `zllsyyds` |
| 贡献者 | `deepseekv4.1Flash` |
| 许可 | [MIT](LICENSE) |
| 实机测试 | OnePlus（一加）手机；其他品牌与平板未逐型号验证 |
| 下载 | [Releases](https://github.com/zllsyyds/ksu-adb-control/releases) |
| 更新记录 | [CHANGELOG.md](CHANGELOG.md) |
| 问题反馈 | [Issues](https://github.com/zllsyyds/ksu-adb-control/issues) |

## 功能特性

- **自动开关 USB 调试**：`AUTO_SWITCH` 是自动开关总开关，只控制 USB 调试的自动切换；关闭后折叠下方设置并停止监听服务，仅保留 WebUI 状态查看（数据线连接、USB 调试、开发者选项）。手动按钮与开机行为仍独立生效。
- **插线自动开启 USB 调试**：检测到数据线连接后，自动执行 `settings put global adb_enabled 1`，仅开启 USB 调试，不再连带开启开发者选项。
- **拔线自动关闭 USB 调试**：数据线断开后自动关闭 USB 调试，不自动修改开发者选项。
- **应用保护（已合并到自动开关）**：在 WebUI 自动开关卡片中勾选应用；当该应用在前台运行时自动关闭 USB 调试，离开后按插线规则自动恢复。
- **开发者选项独立按钮**：WebUI 快捷操作区提供「开启开发者选项」「关闭开发者选项」两个独立按钮，与插线自动开关互不干扰。
- **开机清理 `inte`（系统反作弊检测）**：系统启动后尝试 `rmmod inte`；`inte` 是系统反作弊检测相关内核模块，模块不存在或被占用时静默忽略，不影响后续逻辑。可通过 `UNLOAD_MODULES`（WebUI 输入框或配置）配置要卸载的内核模块名列表，默认 `inte`。**目前仅在 OnePlus（一加）手机上实机测试过，其他机型兼容性未验证。**
- **多品牌 / 平板兼容**：扩大 USB 状态节点与 `android_usb`/`dumpsys usb` 回退；前台应用解析兼容更多 `dumpsys` 输出格式；`ps` 增加旧版回退；`settings`/`rmmod` 兼容系统路径、busybox 与 KernelSU busybox；开机等待启动完成超时延长到 240 秒；WebUI 在宽屏/平板上自动加宽并改为四列状态卡片。
- **WebUI 实时控制**：状态卡片、自动开关（含应用选择器）、开机行为、快捷操作全部在 KernelSU 管理器的 WebUI 中完成。自动开关关闭后折叠下方选项；开机卸载开关关闭后折叠模块名输入区；切换开关时先立即更新界面，再在后台同步配置，减少卡顿。
- **底部导航与设置**：WebUI 底部导航包含「主页」「功能」「设置」；所有功能开关集中在「功能」页，主页保留状态与快捷功能；设置页提供「通用」「外观」分类，其中通用包含语言选择（完整 23 种语言分类）、更新检测、导出日志与关于；外观包含模式（跟随系统/浅色/深色/纯黑）、Monet 颜色、强调色、色彩风格、色彩标准，以及「界面」「导航」设置；日志保存到 Download 下载目录。
- **界面与导航设置**：支持底栏背景模糊与强度调节、界面缩放 80%–110%、界面风格（默认/Material/Miuix）、全局液态玻璃效果、底栏样式（默认/新视图/紧凑/贴底）、渲染模式（标准/液态玻璃）、底栏位置（靠上/适中/靠下）、悬浮底栏缩放（80%–120%）、平滑切页、导航栏角标（已选应用数与已启用功能数）、预测性返回手势（屏幕边缘拖动预览并返回）、屏幕边缘横移返回手势、页面切换手势（跨轴拦截/仅边缘/关闭）。
- **自定义主题壁纸**：可选择本地图片作为界面背景，自动压缩后保存到本机；支持调整壁纸暗度与清除壁纸。
- **连续返回退出**：在主页连续返回三次可退出 WebUI，前两次提示剩余次数；1.8 秒内未继续返回则重新计数，兼容系统返回与边缘返回手势。
- **更新检测与内置下载**：检测到新版本后提供「内置下载」和「前往仓库下载」两个选项；内置下载通过仓库 `packages/` 中的当前版本安装包（raw/jsDelivr 回退）获取并保存到系统 Download 下载目录，然后提示保存路径。
- **热安装即生效**：`customize.sh` 按 KernelSU 官方热安装机制导出 `MODULE_HOT_INSTALL_REQUEST=true` 和 `MODULE_HOT_RUN_SCRIPT=hotinstall.sh`；安装成功后 KernelSU 会立即替换模块目录并执行 `hotinstall.sh`，无需重启。老版本 KernelSU 不支持热安装时会回退为重启后生效。
- **安全模式跳过**：检测 `ro.boot.safeboot`、`persist.sys.safemode`、`ro.bootmode`，任一命中即退出，避免安全模式下误操作。
- **一次退出、独立监听**：`service.sh` 执行完即退出；插拔与应用状态由独立的 `bin/usb_watch.sh` 后台进程每 2 秒检测一次，不在 `service.sh` 中死循环。自动开关关闭或没有任何自动项目时监听进程自动退出，重新开启任一功能时自动恢复。
- **不修改系统分区**：只使用 `settings`、`rmmod` 与 root 进程查询，不挂载 `/system`，不需要 metamodule。

## 模块结构

```text
ksu-adb-control/
├── module.prop                 # 模块元数据（KernelSU 官方格式）
├── module.yaml                 # KernelSU Modules 官方模块目录展示元数据
├── config.prop                 # 模块配置文件（开关项）
├── customize.sh                # 安装脚本（sourced），设置权限、迁移配置、请求热安装
├── hotinstall.sh               # KernelSU 热安装完成后执行：卸载 inte、应用规则、启动监听
├── service.sh                  # 开机 late_start service 阶段执行，完成后退出
├── bin/
│   ├── common.sh               # 公共函数：配置读取、USB/前台检测、ADB 设置
│   ├── usb_watch.sh            # 后台监听：每 2 秒检测插拔与所选应用前台
│   ├── ctl.sh                  # WebUI 调用的控制脚本（status/toggle/set-apps 等）
│   └── apply.sh                # 安装后立即加载：卸载 inte、应用规则、启动监听
├── webroot/
│   ├── index.html              # KernelSU WebUI 页面（内联官方 kernelsu JS 库）
│   └── locales.js              # 多语言词典（界面翻译与语言列表）
├── scripts/
│   └── build_zip.py            # 本地/CI 打包脚本
├── docs/
│   └── description.md          # KernelSU Modules 模块详情页文档
├── assets/
│   └── icon.png                # KernelSU Modules 模块图标
├── packages/
│   └── disable_adb_inte-vX.Y.Z.zip  # 内置下载源（当前版本安装包副本）
├── .gitignore
├── CHANGELOG.md
├── CONTRIBUTING.md               # 贡献指南与代码/注释/发布规范
├── LICENSE
└── README.md
```

> 说明：`module.prop` 与 `webroot/index.html` 的位置符合 KernelSU 官方模块规范；`webroot` 的权限与 SELinux 上下文由 KernelSU 安装器自动设置，模块安装脚本不会手动修改它。`module.yaml`、`docs/description.md` 与 `assets/icon.png` 用于 [KernelSU 官方模块目录](https://developers.kernelsu.org/) 展示，不会被打包进安装 ZIP。

## 工作原理

1. **开机 / 安装立即加载**
   - 开机时 KernelSU 在 `late_start service` 阶段执行 `service.sh`：安全模式检查 → 按配置卸载内核模块（默认 `inte`）→ 等待 `sys.boot_completed=1`（最多 240 秒，兼容较慢的平板设备）→ 按配置关闭 ADB / 开发者选项 → 启动 `usb_watch.sh` → 退出。
   - 安装模块时 `customize.sh` 在 `KSU_HAS_HOT_INSTALL=true` 的情况下导出 `MODULE_HOT_INSTALL_REQUEST=true` 与 `MODULE_HOT_RUN_SCRIPT=hotinstall.sh`。安装成功后 KernelSU 立即替换模块目录并执行 `hotinstall.sh`：安全模式检查 → 按配置卸载内核模块 → 按当前状态应用一次规则 → 启动 `usb_watch.sh`，因此**安装后即生效，无需重启**。老版本 KernelSU 不支持热安装时，只能在安装阶段尽力应用一次，WebUI 仍需重启后可用。
2. **USB 插拔检测**
   - 优先读取 `/sys/class/power_supply/usb/connected`、`pc_port/connected`、`usb/typec_connected`、`pc_port/typec_connected` 等 sysfs 节点，并扫描名称包含 `usb`/`pc_port`/`typec`/`otg` 的其它 `power_supply` 子目录。
   - 兼容旧版/部分厂商的 `/sys/class/android_usb/android0/state` 等节点；没有 `connected` 节点时退回 `usb/online`、`pc_port/online`、`usb/typec_online`，最后用 `dumpsys usb` 的多种输出格式兜底。
3. **应用前台检测**
   - 先用 `ps -A -o NAME`（不支持时依次退回 `ps -o NAME`、`ps -A`、`ps`）判断是否有已选应用的进程在运行；
   - 再用 `dumpsys activity activities`（兼容 `topResumedActivity`、`mResumedActivity`、`ResumedActivity` 等行，退回 `dumpsys window` / `dumpsys activity top`）解析当前前台包名，兼容带/不带 `u0` 的格式；
   - 只有前台包名在应用列表中才触发关闭 ADB，避免仅后台缓存进程导致误关闭。
4. **ADB / 开发者选项设置**
    - 使用 `settings put global adb_enabled` 与 `settings put global development_settings_enabled` 控制开关。
    - 所选应用在前台时优先关闭 ADB；离开后若数据线仍连接且「插线自动开启」为开启，则仅恢复 USB 调试，开发者选项需通过快捷按钮手动开启。
    - 全局开关 `AUTO_SWITCH` 关闭时，插拔线与应用保护的自动设置均不执行，监听进程自动退出，仅保留状态查询（数据线是否连接、USB 调试与开发者选项是否开启）；重新开启自动开关或任一自动项目后自动恢复监听。
    - 自动开关不修改开发者选项；开发者选项只通过快捷操作按钮或开机行为控制。
5. **WebUI 控制**
   - WebUI 通过 KernelSU 官方 WebUI API（内置 `kernelsu@3.3.0` 库）调用 `exec` 执行 `ctl.sh`，读取状态、切换配置、保存应用列表与自定义卸载模块列表。
   - 用户配置与应用列表保存在持久化目录 `/data/adb/disable_adb_inte/`（`config.prop`、`applist.txt`），热安装或模块升级替换模块目录时不会丢失。运行状态与日志保存在 `/data/adb/disable_adb_inte/state/`。

## WebUI 配置项

`config.prop` 中的开关只接受 `开启` / `关闭`；`UNLOAD_MODULES` 为空格或逗号分隔的内核模块名列表：

| 配置项 | 默认值 | 说明 |
| --- | --- | --- |
| `AUTO_SWITCH` | `开启` | 自动开关总开关：关闭后折叠 WebUI 选项、停止监听，插拔线与应用保护的自动切换均不执行 |
| `PLUG_ADB_ON` | `开启` | 插上数据线后自动开启 USB 调试（仅开启 USB 调试，不连带开启开发者选项） |
| `UNPLUG_ADB_OFF` | `开启` | 拔掉数据线后自动关闭 USB 调试 |
| `APP_GUARD` | `开启` | 所选应用在前台运行时关闭 USB 调试（受 `AUTO_SWITCH` 总开关控制） |
| `BOOT_UNLOAD_INTE` | `开启` | 开机卸载 `inte` 内核模块（系统反作弊检测；目前仅测试过一加手机） |
| `UNLOAD_MODULES` | `inte` | 开机卸载的内核模块名列表（空格/逗号分隔；默认 `inte`，可按机型修改） |
| `BOOT_CLOSE_ADB` | `开启` | 系统启动完成后关闭 ADB（启动时执行一次） |
| `BOOT_CLOSE_DEV` | `开启` | 系统启动完成后关闭开发者选项（启动时执行一次） |

运行时配置文件：`/data/adb/disable_adb_inte/config.prop`（首次安装时从模块内置默认配置复制）。

应用列表：`/data/adb/disable_adb_inte/applist.txt`（由 WebUI 应用选择器维护，每行一个包名）。

## 安装

1. 从 [Releases](../../releases) 下载 `disable_adb_inte-vX.Y.zip`，或自行执行 `python3 scripts/build_zip.py` 生成 ZIP。
2. 打开 **KernelSU 管理器 → 模块 → 从本地安装**，选择 ZIP。
3. 安装完成后，支持热安装的 KernelSU 会立即应用新版本，**无需重启**，管理器也不会提示重启；在模块卡片上打开 **WebUI** 即可调整开关和选择应用。
4. 如果 KernelSU 管理器版本较旧、不支持热安装，会提示重启；重启一次后模块生效。
5. 首次连接电脑时，请在手机上确认「允许 USB 调试」。
> ZIP 内根目录直接是 `module.prop`、`service.sh` 等文件，不会多套一层文件夹。

## 验证

```sh
su -c "getprop sys.boot_completed; settings get global adb_enabled; settings get global development_settings_enabled; lsmod | grep inte; cat /data/adb/disable_adb_inte/state/watcher.pid"
```

- 插线后 `adb_enabled` 应为 `1`；拔线后为 `0`（在对应开关开启时）。
- `lsmod | grep inte` 无输出表示 `inte` 已卸载。
- 监听日志：`/data/adb/disable_adb_inte/state/watcher.log`
- 监听进程 PID：`/data/adb/disable_adb_inte/state/watcher.pid`

## 常见问题

**Q：安装后需要重启吗？**
不需要，但需要 KernelSU 支持官方热安装机制（安装脚本中 `KSU_HAS_HOT_INSTALL=true`）。`customize.sh` 会请求热安装，KernelSU 在安装成功后立即执行 `hotinstall.sh` 完成加载并启动监听；如果管理器版本过旧、不支持热安装，WebUI 和模块脚本需要重启一次才能生效。

**Q：为什么插上线后没有立刻开启 USB 调试？**
请先在 WebUI 确认「自动开关 USB 调试」总开关和「插线自动开启 USB 调试」均为开启；首次连接电脑还需要在手机上点击「允许 USB 调试」。部分机型需要 1–2 秒完成 USB 状态上报。

**Q：选了应用但打开时 USB 调试没有关闭？**
请确认「自动开关 USB 调试」总开关和「启用应用保护」均为开启，并且系统允许读取进程/窗口信息；不同 ROM 的 `dumpsys` 输出格式可能略有差异，可在日志中查看 `guard=1/0` 与 `front=` 字段。

**Q：`rmmod inte` 报错？**
脚本已用 `2>/dev/null || true` 忽略失败；模块不存在、已卸载或被占用时都不会影响后续 ADB 控制逻辑。`inte` 是系统反作弊检测相关内核模块；目前仅在一加手机上测试过，其他品牌机型可能不存在该模块或行为不同。

**Q：安全模式下会执行吗？**
不会。脚本会检测 `ro.boot.safeboot=1`、`persist.sys.safemode=1` 或 `ro.bootmode=safemode`，命中即退出。同时 KernelSU 安全模式本身也会禁用模块。

## 构建发布

本地打包：

```sh
python3 scripts/build_zip.py
```

打包脚本会生成 `dist/disable_adb_inte-vX.Y.Z.zip` 与 `dist/disable_adb_inte.zip`；Release 页面提供已打包好的安装 ZIP。

实际输出三个文件：

- `dist/disable_adb_inte-vX.Y.Z.zip`：带版本号的安装包；
- `dist/disable_adb_inte.zip`：内容相同、文件名固定的安装包；
- `packages/disable_adb_inte-vX.Y.Z.zip`：WebUI 内置更新下载使用的副本，打包时会自动删除旧版本副本。

## 代码与注释规范

- 所有脚本与 WebUI 代码使用中文注释；文件开头说明“这个文件做什么、由谁调用、什么时候执行、输入输出、依赖和注意事项”。
- 函数、命令分支和关键变量需要写清用途、参数、返回值与修改时要注意的地方；面向没有编程基础的新手时，要解释 shell/JS 基础语法和 Android 系统命令的作用。
- WebUI 保持单文件内联 CSS/JS，不引用外部网络资源；新增界面文案时同步更新 `webroot/locales.js` 的 `translations.en`（英文作为其它语言的回退），需要繁体时同步 `zh-TW`。
- 新增或修改功能开关时，要同步检查 `config.prop`（默认值）、`bin/common.sh`（读取与规则）、`bin/ctl.sh`（控制命令）、`webroot/index.html`（界面与配置解析）四处。
- 修改版本号时，要同步 `module.prop`、`customize.sh` 安装提示、WebUI 页脚/关于弹窗/`CURRENT_VERSION`、`README.md` 与 `CHANGELOG.md`。
- 提交前至少运行：`sh -n` 检查全部 shell 脚本、`node --check` 检查 WebUI 脚本与 `webroot/locales.js`、`python3 -m py_compile scripts/build_zip.py`，并重新执行 `python3 scripts/build_zip.py` 校验 ZIP。
- Release 规则：正式版不加 `--prerelease` 并设置为 Latest；预发布版使用 `--prerelease` 且不设为 Latest。发布说明由 `CHANGELOG.md` 对应版本整理。

## KernelSU 官方模块目录

仓库已按 [KernelSU Modules 开发者文档](https://developers.kernelsu.org/docs/) 准备目录展示所需文件：

- `module.yaml`：模块展示名称、简介、许可证、作者、标签、兼容性与 `release.assetPattern`；
- `docs/description.md`：模块详情页文档；
- `assets/icon.png`：模块图标。

提交到官方目录需要在 [KernelSU Developer Portal](https://developers.kernelsu.org/) 使用 GitHub 登录并安装 KernelSU Modules GitHub App，同时在仓库设置中开启 **Settings → General → Releases → Enable release immutability**。开启不可变 Release 后发布带 `disable_adb_inte-v*.zip` 的新版本 Release，再在 Portal 中执行 Precheck 并 Submit。

## 已知说明

- **兼容范围**：模块文件遵循 KernelSU 与 Magisk 通用模块规范，可用于 KernelSU、KernelSU 分支、Magisk、APatch 等支持 Magisk 模块格式的管理器；脚本对 `/data/adb/ksu/bin/busybox`、`/data/adb/magisk/busybox`、`/data/adb/ap/bin/busybox` 等 busybox 路径做了回退，并兼容多种 `settings`/`rmmod`/`ps`/`dumpsys`/sysfs 输出格式。
- **WebUI 兼容性**：WebUI 通过 KernelSU WebUI API（`ksu.exec`）执行控制脚本，支持 KernelSU、KernelSU 分支及 MMRL（需用户授予高级 KernelSU API 权限）等环境。没有 root 执行桥接的管理器仍会正常运行模块后台逻辑（插拔监听、应用保护、开机卸载），WebUI 会显示兼容提示并把状态改为只读。
- **开源规范**：项目使用 MIT License，所有源码文件带有 SPDX 许可证标识；贡献流程、注释要求与发布规则见 [CONTRIBUTING.md](CONTRIBUTING.md)。
- 本模块需要 root 权限并安装到支持 Magisk 模块格式的管理器中；KernelSU 上的安装即生效依赖热安装支持（`KSU_HAS_HOT_INSTALL=true`），其它管理器会尽量即时应用或在下次开机生效。
- 运行时配置与状态路径：`/data/adb/disable_adb_inte/config.prop`、`/data/adb/disable_adb_inte/applist.txt`、`/data/adb/disable_adb_inte/state/`。
- `inte` 是系统反作弊检测相关内核模块名，是模块默认卸载目标；若你的设备没有该模块，脚本会静默跳过。可通过 WebUI「开机卸载的内核模块名」或 `UNLOAD_MODULES` 修改列表。**已加入多品牌/平板兼容回退，但当前仅实机测试过 OnePlus（一加）手机，其他机型请自行测试。**
- 应用选择器展示用户安装的应用（`pm.listPackages('user')`）；系统应用如需纳入可手动向 `applist.txt` 添加包名。
- 修改 `/data/adb/disable_adb_inte/config.prop` 或 `applist.txt` 后，后台监听会在下一轮（约 2 秒）自动读到新值，无需重启；若自动开关关闭导致监听已停止，重新开启自动开关即可恢复。
- 语言选择包含 23 种语言分类；英文与繁体中文为完整翻译，其余语言提供设置/外观术语翻译，模块特有文案无对应翻译时回退英文。

## 历史版本

> `v0.1.0`–`v0.12.0` 为预发布版本（Pre-release）；`v1.0.0` 是首个正式版，`v1.0.1` 是当前正式版（Stable）。

| 版本 | 主要变化 | 下载 |
| --- | --- | --- |
| v1.0.1 | 当前正式版：新增 KernelSU Modules 官方目录元数据（module.yaml、详情文档、图标），准备不可变 Release 与官方提交 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v1.0.1) |
| v1.0.0 | 首个正式版：严格遵循 KernelSU 与开源规范，完善多管理器/多设备兼容、WebUI 桥接回退与 bug 修复 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v1.0.0) |
| v0.12.0 | 预发布：按仓库规则完善全部代码注释与维护文档：统一文件头说明、函数参数/返回值、初学者语法解释、注释规范与发布检查清单 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.12.0) |
| v0.11.5 | 预发布：完整检查与修复已知 bug，补充面向初学者的详细注释，优化首屏加载、页面切换与底栏交互 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.11.5) |
| v0.11.2 | 优化打开时 UI 首屏加载（延后 shell 查询、缓存状态、按需加载应用列表）；为模块脚本与 WebUI 补充详细注释；修复安全模式复核、监听清理与重启反馈等 bug | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.11.2) |
| v0.11.1 | 新增主页连续返回三次退出，前两次提示剩余次数，兼容系统返回与边缘返回手势 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.11.1) |
| v0.11.0 | 优化页面切换流畅度：移除平滑滚动与固定背景卡顿源，改用固定背景层，拆分液态玻璃模糊层，优化切页与设置面板过渡 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.11.0) |
| v0.10.7 | 底部导航新增按住缩放反馈与触感，按住滑动改为实时跟随手指的丝滑连续定位 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.10.7) |
| v0.10.6 | 底部导航支持按住横向滑动选择页面；选择器浮层锚定触发按钮并自动上下展开，修复错位 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.10.6) |
| v0.10.5 | 重写导航栏滑动动画为轻量 transform 过渡并修复卡顿；恢复简单切页过渡；优化液态玻璃性能 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.10.5) |
| v0.10.4 | 导航栏新增收缩-滑动-展开的选择胶囊动画与页面横向滑动过渡；修复导航栏角标位置 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.10.4) |
| v0.10.3 | 修复底部导航指示器错位；所有下拉选择框改为圆角浮层菜单并带选中勾选 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.10.3) |
| v0.10.2 | 外观界面新增 UI 模糊程度 0–100 滑条，可调节液态玻璃与底栏玻璃渲染的模糊强度 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.10.2) |
| v0.10.1 | 优化整体 UI 圆角与过渡效果，重点重做顶部标题卡片、卡片、按钮、输入框与开关样式 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.10.1) |
| v0.10.0 | 模糊仅作用于底栏；新增底栏样式/渲染模式/位置/缩放/背景模糊/平滑切页与滑动指示器；新增全局液态玻璃效果开关 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.10.0) |
| v0.9.0 | 修复预测性返回手势并增加拖动预览；新增 Material/Miuix 界面风格与自定义主题壁纸 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.9.0) |
| v0.8.0 | 设置外观新增界面与导航分区：模糊、界面缩放、悬浮底栏样式、导航栏角标、预测性返回手势、横移返回手势与页面切换手势 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.8.0) |
| v0.7.0 | 设置通用新增语言选择（完整语言分类），外观补齐全部外观选项，移除右上角颜色按钮，README 增加英文介绍 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.7.0) |
| v0.6.0 | 设置页新增通用/外观分类与外观主题选择；更新检测新增内置下载并保存到 Download，同时保留仓库下载入口 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.6.0) |
| v0.5.2 | 导出日志改为直接保存到 Download 下载目录 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.5.2) |
| v0.5.1 | 底部导航新增「功能」页并迁移全部功能开关；主页保留快捷功能；设置页新增导出日志 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.5.1) |
| v0.5.0 | 新增底部导航（主页/设置）；关于移入设置；设置新增检测更新，支持正式版与预发布版检测 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.5.0) |
| v0.4.1 | 开机卸载内核模块开关关闭后折叠模块名输入区 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.4.1) |
| v0.4.0 | 多品牌/平板兼容增强：扩展 USB 检测节点与回退、前台应用解析与 ps 回退、命令路径与 rmmod busybox 回退、可配置卸载模块列表、开机等待 240 秒、平板宽屏布局 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.4.0) |
| v0.3.5 | 明确 `inte` 为系统反作弊检测内核模块，并标注目前仅在一加手机上测试过 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.3.5) |
| v0.3.4 | 右上角新增「关于」入口，可查看开发者信息、贡献者信息与仓库地址 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.3.4) |
| v0.3.3 | 修复开关切换卡顿：移除切换路径中的 /proc 全量扫描，改为乐观更新界面后后台同步 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.3.3) |
| v0.3.2 | 优化 WebUI 开关响应；自动开关仅针对 USB 调试；应用保护合并到自动开关；移除无数据线时关闭开发者选项；关闭自动开关后折叠界面 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.3.2) |
| v0.3.1 | 自动开关与应用保护都关闭时监听服务自动停止，仅保留状态查看；重新开启自动恢复监听 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.3.1) |
| v0.3.0 | 新增自动开关全局开关；插线仅开启 USB 调试；开发者选项独立开启/关闭按钮 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.3.0) |
| v0.2.4 | 使用 KernelSU 官方热安装机制，无需重启；用户配置/应用列表迁移到持久化目录并自动清理旧监听 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.2.4) |
| v0.2.3 | 安装后立即加载，无需重启；新增应用保护与完整 WebUI | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.2.3) |
| v0.2.2 | 按 KernelSU 官方规范改造：官方 WebUI 库、webroot、customize.sh 规范 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.2.2) |
| v0.2.1 | 新增应用选择器，所选应用在前台时关闭 USB 调试 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.2.1) |
| v0.2.0 | 新增插线自动开启 ADB、拔线关闭、WebUI 与后台 USB 监听 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.2.0) |
| v0.1.0 | 初始版本：开机卸载 inte，系统启动完成后关闭 ADB 与开发者选项 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.1.0) |

## English

<p align="right">
  Language: <a href="#ksu-adb-control">简体中文</a> · <strong>English</strong>
</p>

**ADB Smart Control** is a KernelSU module that automatically manages USB debugging, Developer options and the `inte` system anti-cheat kernel module only when needed.

- Automatically turns on USB debugging when a USB cable is connected (USB debugging only, without enabling Developer options) and turns it off when unplugged.
- App protection: turns off USB debugging while selected apps are in the foreground, then restores it by the cable rule after leaving.
- Unloads `inte` at boot (system anti-cheat kernel module); the list of kernel modules to unload is configurable in the WebUI.
- Independent buttons for enabling/disabling Developer options and quick USB debugging actions.
- KernelSU WebUI with Home / Functions / Settings pages, a General/Appearance settings layout, language selection (23 languages plus follow system), update checks for stable and pre-release channels, built-in update download to the Download folder, and log export.
- Interface and navigation settings: bottom-bar-only blur, interface scale (80%–110%), bottom bar style (default / new view / compact / docked), navigation badges (selected apps and enabled features), predictive back gesture, edge swipe-back gesture, and page switch gesture (cross-axis intercept / edge only / off).
- Interface styles: Default, Material, and Miuix; custom theme wallpaper with local image picker, dimming slider, and clear option.
- Bottom bar options: bottom-bar-only blur, blur strength, bottom bar style (default / new view / compact / docked), render mode (standard / liquid glass), position (high / middle / low), scale (80%–120%), smooth page transitions, and global liquid glass effect switch.
- KernelSU official hot-install support (takes effect immediately without reboot), safe-mode skip, and cross-brand / tablet compatibility fallbacks.
- Compatibility: follows the KernelSU/Magisk module format and works with KernelSU, KernelSU forks, Magisk, and APatch; scripts fall back across busybox paths, `settings`/`rmmod` paths, and `ps`/`dumpsys`/sysfs output formats.
- WebUI bridge: the WebUI uses the KernelSU WebUI API (`ksu.exec`), supported by KernelSU, KSU forks, and MMRL (with advanced KernelSU API permission). Background module features still work without a WebUI bridge.
- Open source: MIT licensed, SPDX identifiers in source files; contribution and comment rules are in [CONTRIBUTING.md](CONTRIBUTING.md).

> **Stable release status**: `v1.0.1` is the current stable release; `v1.0.0` was the first stable release; versions `v0.1.0`–`v0.12.0` are pre-release builds.
> **Testing**: physically verified on OnePlus phones only; other brands and tablets use compatibility fallbacks and are not verified per model.

## 贡献者

- **zllsyyds**：项目作者，模块开发与维护
- **deepseekv4.1Flash**：AI 协作贡献，参与模块开发、文档编写、测试与发布

## License

[MIT](LICENSE)
