# ksu-adb-control

一个按 [KernelSU 官方文档](https://kernelsu.org/) 规范开发的 KernelSU 模块：**插线自动开启 USB 调试，拔线自动关闭；所选应用在前台运行时自动关闭 ADB；开机卸载 `inte` 内核模块；安装后立即生效，无需重启。**

- 模块 ID：`disable_adb_inte`
- 当前版本：`v0.2.3`（versionCode 5）
- 作者：`zllsyyds`
- 许可：MIT

## 功能特性

- **插线自动开启 USB 调试**：检测到数据线连接后，自动执行 `settings put global adb_enabled 1`，并同步开启开发者选项，避免部分机型 ADB 开关不生效。
- **拔线自动关闭 USB 调试**：数据线断开后自动关闭 ADB，并可按配置关闭开发者选项。
- **无数据线时关闭开发者选项**：开机或拔线后自动关闭开发者选项开关。
- **所选应用前台时关闭 ADB**：在 WebUI 中勾选应用；当该应用在前台运行时自动关闭 USB 调试，离开后按插线规则自动恢复。
- **开机清理 `inte`**：系统启动后尝试 `rmmod inte`，模块不存在或被占用时静默忽略，不影响后续逻辑。
- **WebUI 实时控制**：状态卡片、自动开关、开机行为、应用选择器、快捷操作全部在 KernelSU 管理器的 WebUI 中完成，配置修改后由监听脚本即时读取。
- **安装即加载**：`customize.sh` 安装完成后立即调用 `bin/apply.sh`，卸载 `inte`、按当前数据线状态应用一次规则并启动后台监听，无需重启手机。
- **安全模式跳过**：检测 `ro.boot.safeboot`、`persist.sys.safemode`、`ro.bootmode`，任一命中即退出，避免安全模式下误操作。
- **一次退出、独立监听**：`service.sh` 执行完即退出；插拔与应用状态由独立的 `bin/usb_watch.sh` 后台进程每 2 秒检测一次，不在 `service.sh` 中死循环。
- **不修改系统分区**：只使用 `settings`、`rmmod` 与 root 进程查询，不挂载 `/system`，不需要 metamodule。

## 模块结构

```text
ksu-adb-control/
├── module.prop                 # 模块元数据（KernelSU 官方格式）
├── config.prop                 # 模块配置文件（开关项）
├── customize.sh                # 安装脚本（sourced），设置权限、立即加载
├── service.sh                  # 开机 late_start service 阶段执行，完成后退出
├── bin/
│   ├── common.sh               # 公共函数：配置读取、USB/前台检测、ADB 设置
│   ├── usb_watch.sh            # 后台监听：每 2 秒检测插拔与所选应用前台
│   ├── ctl.sh                  # WebUI 调用的控制脚本（status/toggle/set-apps 等）
│   └── apply.sh                # 安装后立即加载：卸载 inte、应用规则、启动监听
├── webroot/
│   └── index.html              # KernelSU WebUI 页面（内联官方 kernelsu JS 库）
├── scripts/
│   └── build_zip.py            # 本地/CI 打包脚本
├── .gitignore
├── LICENSE
└── README.md
```

> 说明：`module.prop` 与 `webroot/index.html` 的位置符合 KernelSU 官方模块规范；`webroot` 的权限与 SELinux 上下文由 KernelSU 安装器自动设置，模块安装脚本不会手动修改它。

## 工作原理

1. **开机 / 安装立即加载**
   - 开机时 KernelSU 在 `late_start service` 阶段执行 `service.sh`：安全模式检查 → 按配置 `rmmod inte` → 等待 `sys.boot_completed=1`（最多 120 秒）→ 按配置关闭 ADB / 开发者选项 → 启动 `usb_watch.sh` → 退出。
   - 安装模块时 `customize.sh` 在被 sourced 后立即调用 `bin/apply.sh`：安全模式检查 → `rmmod inte` → 按当前数据线状态应用一次规则 → 启动 `usb_watch.sh`，因此**安装后即生效，无需重启**。
2. **USB 插拔检测**
   - 优先读取 `/sys/class/power_supply/usb/connected`、`pc_port/connected`、`usb/typec_connected` 等 sysfs 节点。
   - 没有 `connected` 节点时退回 `usb/online`、`pc_port/online`，最后用 `dumpsys usb` 兜底。
3. **应用前台检测**
   - 先用 `ps -A -o NAME`（不支持时退回 `ps -A` 最后一列）判断是否有已选应用的进程在运行；
   - 再用 `dumpsys activity activities`（退回 `dumpsys window` / `dumpsys activity top`）解析当前前台包名；
   - 只有前台包名在应用列表中才触发关闭 ADB，避免仅后台缓存进程导致误关闭。
4. **ADB / 开发者选项设置**
   - 使用 `settings put global adb_enabled` 与 `settings put global development_settings_enabled` 控制开关。
   - 所选应用在前台时优先关闭 ADB；离开后若数据线仍连接且「插线自动开启」为开启，则恢复 ADB 与开发者选项。
5. **WebUI 控制**
   - WebUI 通过 KernelSU 官方 WebUI API（内置 `kernelsu@3.3.0` 库）调用 `exec` 执行 `ctl.sh`，读取状态、切换配置、保存应用列表。
   - 应用列表保存在模块目录 `applist.txt`，每行一个包名；安装与监听均不硬编码系统应用路径。

## WebUI 配置项

`config.prop` 中的开关只接受 `开启` / `关闭`：

| 配置项 | 默认值 | 说明 |
| --- | --- | --- |
| `PLUG_ADB_ON` | `开启` | 插上数据线后自动开启 USB 调试与开发者选项 |
| `UNPLUG_ADB_OFF` | `开启` | 拔掉数据线后自动关闭 USB 调试 |
| `NOUSB_DEV_OFF` | `开启` | 没有数据线时关闭开发者选项（开机、拔线时） |
| `APP_GUARD` | `开启` | 所选应用在前台运行时关闭 USB 调试 |
| `BOOT_UNLOAD_INTE` | `开启` | 开机卸载 `inte` 内核模块 |
| `BOOT_CLOSE_ADB` | `开启` | 系统启动完成后关闭 ADB（启动时执行一次） |
| `BOOT_CLOSE_DEV` | `开启` | 系统启动完成后关闭开发者选项（启动时执行一次） |

应用列表：`/data/adb/modules/disable_adb_inte/applist.txt`（由 WebUI 应用选择器维护，每行一个包名）。

## 安装

1. 从 [Releases](../../releases) 下载 `disable_adb_inte-vX.Y.zip`，或自行执行 `python3 scripts/build_zip.py` 生成 ZIP。
2. 打开 **KernelSU 管理器 → 模块 → 从本地安装**，选择 ZIP。
3. 安装完成后模块会立即加载，**无需重启**；在模块卡片上打开 **WebUI** 即可调整开关和选择应用。
4. 首次连接电脑时，请在手机上确认「允许 USB 调试」。

> ZIP 内根目录直接是 `module.prop`、`service.sh` 等文件，不会多套一层文件夹。

## 验证

```sh
su -c "getprop sys.boot_completed; settings get global adb_enabled; settings get global development_settings_enabled; lsmod | grep inte; cat /data/adb/modules/disable_adb_inte/state/watcher.pid"
```

- 插线后 `adb_enabled` 应为 `1`；拔线后为 `0`（在对应开关开启时）。
- `lsmod | grep inte` 无输出表示 `inte` 已卸载。
- 监听日志：`/data/adb/modules/disable_adb_inte/state/watcher.log`
- 监听进程 PID：`/data/adb/modules/disable_adb_inte/state/watcher.pid`

## 常见问题

**Q：安装后需要重启吗？**
不需要。`customize.sh` 安装结束时会立即调用 `bin/apply.sh` 完成加载并启动监听；重启只是在下次开机时由 `service.sh` 自动执行同样的逻辑。

**Q：为什么插上线后没有立刻开启 ADB？**
请先在 WebUI 确认「插线自动开启 USB 调试」为开启；首次连接电脑还需要在手机上点击「允许 USB 调试」。部分机型需要 1–2 秒完成 USB 状态上报。

**Q：选了应用但打开时 ADB 没有关闭？**
请确认「应用打开时关闭 ADB」总开关开启，并且系统允许读取进程/窗口信息；不同 ROM 的 `dumpsys` 输出格式可能略有差异，可在日志中查看 `guard=1/0` 与 `front=` 字段。

**Q：`rmmod inte` 报错？**
脚本已用 `2>/dev/null || true` 忽略失败；模块不存在、已卸载或被占用时都不会影响后续 ADB 控制逻辑。

**Q：安全模式下会执行吗？**
不会。脚本会检测 `ro.boot.safeboot=1`、`persist.sys.safemode=1` 或 `ro.bootmode=safemode`，命中即退出。同时 KernelSU 安全模式本身也会禁用模块。

## 构建发布

本地打包：

```sh
python3 scripts/build_zip.py
```

打包脚本会生成 `dist/disable_adb_inte-vX.Y.zip` 与 `dist/disable_adb_inte.zip`；Release 页面提供已打包好的安装 ZIP。

## 已知说明

- 本模块仅适用于 KernelSU（或兼容 Magisk 模块格式的环境），需要 root 权限。
- `inte` 是模块卸载的目标内核模块名，若你的设备没有该模块，脚本会静默跳过。
- 应用选择器展示用户安装的应用（`pm.listPackages('user')`）；系统应用如需纳入可手动向 `applist.txt` 添加包名。
- 修改 `config.prop` 或 `applist.txt` 后，后台监听会在下一轮（约 2 秒）自动读到新值，无需重启。

## 历史版本

| 版本 | 主要变化 | 下载 |
| --- | --- | --- |
| v0.2.3 | 安装后立即加载，无需重启；新增应用保护与完整 WebUI | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.2.3) |
| v0.2.2 | 按 KernelSU 官方规范改造：官方 WebUI 库、webroot、customize.sh 规范 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.2.2) |
| v0.2.1 | 新增应用选择器，所选应用在前台时关闭 USB 调试 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.2.1) |
| v0.2.0 | 新增插线自动开启 ADB、拔线关闭、WebUI 与后台 USB 监听 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.2.0) |
| v0.1.0 | 初始版本：开机卸载 inte，系统启动完成后关闭 ADB 与开发者选项 | [Release](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v0.1.0) |

## License

[MIT](LICENSE)
