# ADB Smart Control

<p align="right">
  Language: <a href="README.md">简体中文</a> · <strong>English</strong>
</p>

---

![Version](https://img.shields.io/badge/version-v1.0.1-2f6fed?style=flat-square)
![Android](https://img.shields.io/badge/Android-6.0%2B-3ddc84?style=flat-square&logo=android&logoColor=white)
![Root](https://img.shields.io/badge/Root-KernelSU%20%7C%20Magisk%20%7C%20APatch-ff7a45?style=flat-square)
![License](https://img.shields.io/badge/license-MIT-blue?style=flat-square)
![Release](https://img.shields.io/github/v/release/zllsyyds/ksu-adb-control?style=flat-square&label=release)
[![Telegram](https://img.shields.io/badge/Telegram-@ksuadb-26A5E4?style=flat-square&logo=telegram&logoColor=white)](https://t.me/ksuadb)

**ADB Smart Control** is a root module following the KernelSU / Magisk universal module format. It turns USB debugging on only when needed.

It enables USB debugging automatically when a USB cable is connected and turns it off when unplugged. It also turns off USB debugging while selected apps are in the foreground and restores it by the cable rule after leaving them. At boot, it can unload the `inte` kernel module used by system anti-cheat checks.

> **Current stable release: `v1.0.1`** (versionCode 36). The repository source version is also `v1.0.1`. Stable releases are downloaded from GitHub Releases; CI builds and historical pre-release versions can be downloaded from the [Telegram channel @ksuadb](https://t.me/ksuadb).

## Compatibility

| Item | Support |
| --- | --- |
| Android | Android 6.0+ (API 23+) |
| Root | KernelSU, KernelSU forks, Magisk, APatch (universal module format) |
| CPU architectures | arm64-v8a, armeabi-v7a, x86, x86_64, riscv64 |
| WebUI | KernelSU WebUI API; MMRL requires advanced KernelSU API permission |
| Physical testing | OnePlus phones; other brands and tablets are not verified per model |

## Download

Stable packages are distributed through GitHub Releases and automatically synced to the Telegram channel; CI and pre-release builds are also available in the channel:

- Current stable release: [v1.0.1](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v1.0.1)
- Versioned package: `disable_adb_inte-v1.0.1.zip`
- Fixed-name package: `disable_adb_inte.zip`
- All stable releases: [Releases](https://github.com/zllsyyds/ksu-adb-control/releases)
- **CI / pre-release builds**: [Telegram channel @ksuadb](https://t.me/ksuadb)

Historical pre-release releases have been removed from GitHub Releases and Git tags and archived in the [Telegram channel @ksuadb](https://t.me/ksuadb), where CI builds can be downloaded directly. No pre-release or stable release is created automatically; a release is created only when the maintainer explicitly requests it. After a release is published, GitHub Actions automatically posts the package and concise release notes to the Telegram channel for both pre-releases and stable releases.

## Installation

1. Install KernelSU, a KernelSU fork, Magisk, or APatch and make sure module support is available.
2. Download `disable_adb_inte-v1.0.1.zip` from Releases.
3. Install the ZIP locally from your module manager.
4. KernelSU hot-install support applies the module immediately without a reboot; older managers may ask you to reboot.
5. When connecting to a PC for the first time, confirm “Allow USB debugging” on the phone.

> The ZIP contains `module.prop`, `service.sh`, and the other files directly at its root; there is no extra nested folder.

## Features

- **Automatic USB debugging switch**: `AUTO_SWITCH` is the master switch. When off, the options below collapse, the watcher stops, and automatic cable/app-protection switching is disabled; status viewing and manual buttons remain available.
- **Turn on USB debugging on plug**: after a cable is connected, runs `settings put global adb_enabled 1`. It enables USB debugging only and does not turn on Developer options.
- **Turn off USB debugging on unplug**: turns off USB debugging after the cable is disconnected without changing Developer options.
- **App protection**: select apps in the WebUI; while those apps are in the foreground, USB debugging is turned off, and the plug rule restores it after leaving.
- **Independent Developer options controls**: separate “Turn on Developer options” and “Turn off Developer options” buttons in the WebUI quick actions, independent of the automatic switch.
- **Unload `inte` at boot**: tries to unload `inte` (the system anti-cheat kernel module) after boot. Missing or busy modules are ignored silently. The module list is configurable through `UNLOAD_MODULES`.
- **Boot behavior**: optionally turn off ADB debugging and Developer options after boot.
- **Modern WebUI**: Home status cards, Functions switches, and Settings appearance; supports multiple languages, Material / Miuix interface styles, global liquid glass, custom wallpaper, bottom-bar blur / liquid glass / position / scale, smooth page transitions, hold-and-slide bottom navigation, and press Back three times to exit.
- **Update checks and built-in download**: when a new version is found, offers “Built-in download” and “Open repository download”; built-in download saves the package to the system Download folder.
- **Hot install**: supports the official KernelSU hot-install mechanism, so the module takes effect immediately without a reboot.
- **Safe-mode skip**: exits automatically in safe mode to avoid unintended changes.
- **Multi-brand / tablet compatibility**: fallbacks for USB sysfs, `dumpsys`, `ps`, `settings`, `rmmod`, and busybox paths; the WebUI widens on large screens and adjusts status-card columns.
- **Exit once, independent watcher**: `service.sh` exits after startup; `bin/usb_watch.sh` checks cable and app state every 2 seconds.
- **No system partition changes**: uses only `settings`, `rmmod`, and root process queries; no `/system` mounting and no metamodule required.

## WebUI

Open the module WebUI in a manager that supports the KernelSU WebUI API:

- **Home**: view cable, USB debugging, Developer options, watcher, and kernel module status; run quick actions.
- **Functions**: configure the automatic switch, app protection, boot behavior, and module list.
- **Settings**: language, update checks, log export, about, appearance, bottom bar, and navigation gestures.

The WebUI runs control scripts through the `ksu.exec` bridge. Without a root execution bridge, background module logic still works and settings can be changed in the config file.

## Configuration

Switches in `config.prop` accept only `开启` / `关闭` (on / off); `UNLOAD_MODULES` is a space- or comma-separated list of kernel module names:

| Key | Default | Description |
| --- | --- | --- |
| `AUTO_SWITCH` | `开启` | Master switch: when off, options collapse, the watcher stops, and automatic cable/app-protection switching is disabled |
| `PLUG_ADB_ON` | `开启` | Turn on USB debugging after a cable is connected |
| `UNPLUG_ADB_OFF` | `开启` | Turn off USB debugging after unplugging |
| `APP_GUARD` | `开启` | Turn off USB debugging while selected apps are in the foreground |
| `BOOT_UNLOAD_INTE` | `开启` | Unload the `inte` kernel module at boot |
| `UNLOAD_MODULES` | `inte` | Kernel modules to unload at boot |
| `BOOT_CLOSE_ADB` | `开启` | Turn off ADB after boot (once at startup) |
| `BOOT_CLOSE_DEV` | `开启` | Turn off Developer options after boot (once at startup) |

Runtime paths:

- Config: `/data/adb/disable_adb_inte/config.prop`
- App list: `/data/adb/disable_adb_inte/applist.txt`
- Watcher state and logs: `/data/adb/disable_adb_inte/state/`

## Command Line

The control script is `bin/ctl.sh` in the module directory and requires root:

```sh
CTL=/data/adb/modules/disable_adb_inte/bin/ctl.sh

sh "$CTL" status
sh "$CTL" adb-on
sh "$CTL" adb-off
sh "$CTL" dev-on
sh "$CTL" dev-off
sh "$CTL" toggle AUTO_SWITCH
sh "$CTL" set-modules "inte"
sh "$CTL" apply
sh "$CTL" restart-watcher
sh "$CTL" export-logs
```

`set-apps` reads package names from standard input, one per line:

```sh
printf 'com.example.app\n' | sh "$CTL" set-apps
```

## Verification

```sh
su -c "getprop sys.boot_completed; settings get global adb_enabled; settings get global development_settings_enabled; lsmod | grep inte; cat /data/adb/disable_adb_inte/state/watcher.pid"
```

- After plugging in, `adb_enabled` should be `1`; after unplugging, it should be `0` when the corresponding switches are enabled.
- No output from `lsmod | grep inte` means `inte` has been unloaded.
- Watcher log: `/data/adb/disable_adb_inte/state/watcher.log`
- Watcher PID: `/data/adb/disable_adb_inte/state/watcher.pid`

## FAQ

**Q: Is a reboot required after installation?**

No, provided KernelSU supports the official hot-install mechanism (`KSU_HAS_HOT_INSTALL=true`). The installer requests hot install, and `hotinstall.sh` runs after installation to apply the module and start the watcher. On older KernelSU versions without hot install, the WebUI and module scripts require one reboot.

**Q: Why doesn't USB debugging turn on immediately after plugging in?**

Check in the WebUI that both “Automatic USB debugging switch” and “Turn on USB debugging on plug” are enabled. When connecting to a PC for the first time, confirm “Allow USB debugging” on the phone. Some devices need 1–2 seconds to report the USB state.

**Q: I selected an app, but USB debugging is not turned off when it opens.**

Check that both “Automatic USB debugging switch” and “Enable app protection” are on, and that the system allows process/window inspection. `dumpsys` output can differ between ROMs; check `guard=1/0` and `front=` in the log.

**Q: `rmmod inte` reports an error.**

The script ignores failures with `2>/dev/null || true`; a missing, already-unloaded, or busy module does not affect later ADB control logic. `inte` is a system anti-cheat kernel module; it has only been tested on OnePlus phones so far, and other brands may not have it or may behave differently.

**Q: Does it run in safe mode?**

No. The scripts check `ro.boot.safeboot=1`, `persist.sys.safemode=1`, or `ro.bootmode=safemode` and exit when any match. KernelSU safe mode also disables modules.

## Development and Build

Build locally:

```sh
python3 scripts/build_zip.py
```

Outputs:

- `dist/disable_adb_inte-v1.0.1.zip`: versioned package
- `dist/disable_adb_inte.zip`: same content with a fixed filename
- `packages/disable_adb_inte-v1.0.1.zip`: copy used by WebUI built-in update download

See [CONTRIBUTING.md](CONTRIBUTING.md) for contribution and comment rules, [docs/description.md](docs/description.md) for module details, and [CHANGELOG.md](CHANGELOG.md) for version history.

## About This Repository

- Current stable release: `v1.0.1` (`v1.0.0` was the first stable release)
- Repository source version: `v1.0.1`
- Release policy: no pre-release or stable release is created automatically; a release is created only when the maintainer explicitly requests it; published releases are synced to the Telegram channel automatically
- Historical pre-release releases have been removed from Releases and Git tags

## Credits

- **zllsyyds**: project author, module development and maintenance
- **deepseekv4.1Flash**: AI collaboration for development, documentation, testing and release

## License

[MIT License](LICENSE)
