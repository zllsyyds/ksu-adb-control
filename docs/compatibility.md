# 兼容性与测试范围

模块面向已取得 Root 权限的 Android 13 及以上设备。管理器需支持模块脚本，打开图形界面还需 WebUI 宿主及可用的命令桥。不同 ROM 的 USB 属性、后台限制、无线配对接口可能不同。

| 范围 | 自动检查 | 仍需实机核对 |
| --- | --- | --- |
| Android 13、14、15、16 及更新版本 | SDK 35 编译、安装脚本和模拟系统返回值 | 每个系统上的授权、开机启动和后台保活 |
| KernelSU / Next、Magisk 及分支、APatch | 包结构、旧配置迁移、管理器桥接模拟 | 各管理器实际安装、更新、卸载和独立 WebUI 宿主 |
| 手机、分屏、平板、折叠屏 | Chromium 视口 320、360、393、600、720、844、1024，含横屏和 130% 字号 | 铰链遮挡、系统字体、手势区、厂商 WebView |
| ARM64、ARMv7、x86、x86_64、RISC-V 64 | Java 观察器、JNI 库和辅助程序编译，检查架构、入口和文件摘要，DEX 字节有差异时再比对声明和指令 | 各 ABI 的动态加载及系统事件，RISC-V 构建目标为 API 35 |
| 插拔和无线保护 | Linux 模拟插拔、延迟、监听退出、强停限次与无线保护 | 真实数据线、充电线、锁屏、省电和无线连接并存 |

## 复测方法

1. 记录模块版本或提交号、Android 和 ROM 版本、管理器及 WebView 版本、芯片架构。先备份配置并准备独立的恢复途径。
2. 安装或从旧版升级，核对原配置。重启后检查监听状态、开机行为和日志。手动关闭自动监听后再插拔一次，核对状态显示与规则执行。
3. 在无线调试关闭和开启时分别测试插线、拔线、宽限期内重插及熄屏唤醒。记录系统开关、USB 模式、无线连接和实际时间。确保测试期间仍有本机操作途径。
4. 分屏、旋转或展开设备，调大字号，打开功能搜索、外观、日志、关于页面。检查文字、按钮和返回操作是否可用。
5. 反馈时按场景填写通过、失败或未测，附复现步骤和脱敏日志。仅编译通过或模拟成功不能作为真机通过记录。

## Build verification

Run `python3 scripts/build_zip.py --sync` and then `(cd dist && sha256sum -c *.zip.sha256)`. The checksum applies to that local build. For a published ZIP, use the digest of the matching release asset. Branch changes do not replace existing release assets.

CI covers simulated screen sizes and system responses. Physical-device behavior, including OEM USB stacks and hinge placement, still requires hands-on testing.
