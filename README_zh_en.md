# ADB Control

[Download v2.0.0](https://github.com/zllsyyds/ksu-adb-control/releases/download/v2.0.0/disable_adb_inte-v2.0.0.zip) · [Release notes](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v2.0.0) · [Report an issue](https://github.com/zllsyyds/ksu-adb-control/issues) · [简体中文](README.md)

GitHub hosts stable releases only. Get preview and CI builds from [@ksuadb on Telegram](https://t.me/ksuadb).

**2.1 preview** · The module listens for cable and USB debugging changes. If debugging turns back on after you unplug, it checks your rules again. Export the module log to troubleshoot. Force-stopping adbd is off by default and is skipped when wireless debugging is active or its state is unknown.

Turn USB debugging on when you plug in your phone and off when you disconnect it. For a quick debugging session, choose a time limit or keep ADB on until you unplug. The module runs in the background on rooted Android devices. All controls live in the manager’s WebUI. No companion APK is required.

<p align="center">
  <img src="assets/functions.png" width="30%" alt="Automation settings">
  <img src="assets/plug.png" width="30%" alt="Cable actions">
  <img src="assets/appearance.png" width="30%" alt="Appearance settings in dark mode">
</p>

<p align="center"><sub>WebUI previews with sample data, shown in Simplified Chinese</sub></p>

## Install or upgrade

1. Download the versioned module ZIP from [Releases](https://github.com/zllsyyds/ksu-adb-control/releases/latest). The GitHub source archives cannot be installed directly.
2. Install the ZIP in KernelSU, Magisk or APatch. Reboot if prompted.
3. Check the watcher status on the home screen and review the cable and boot settings. Only authorize computers you trust.

> [!IMPORTANT]
> A fresh install enables automatic switching on cable events. At boot, the module also attempts to turn off USB debugging and developer options and unload the `inte` kernel module. Review the boot settings on your device.

You can install over an older release. Export your settings first. Check the app list and boot actions after upgrading. The JSON export excludes environment conditions and calendar overrides.

## Set up a rule

- **Charge without debugging.** Require a data connection. If the system cannot identify the cable type, debugging stays off.
- **Switch cables.** Set a disconnect delay. Reconnecting during the countdown cancels the pending shutdown.
- **Limit access.** Set up foreground app lists, a lock-screen rule, a timeout or a daily schedule. Temporary sessions still respect these restrictions and require a running watcher and a connected cable.
- **Check a decision.** Review the current connection and recent events before changing rules. You can also check saved computer authorizations and preview a local configuration snapshot before restoring it.

## Compatibility and builds

Development focuses on Android 13 and later. The WebUI requires a manager with a working `ksu.exec` bridge. USB modes, network details, Bluetooth and foreground app detection depend on your ROM.

Run `python3 scripts/build_zip.py` from the repository root. Installable ZIPs go to `dist/`. Only stable builds are copied to `packages/` for the WebUI updater. [Rebuild the listeners](docs/build.md)

[Contributing](CONTRIBUTING.md) · [MIT License](LICENSE)
