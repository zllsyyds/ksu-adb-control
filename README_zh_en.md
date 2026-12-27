# ADB Control

[![CI](https://github.com/zllsyyds/ksu-adb-control/actions/workflows/check.yml/badge.svg?branch=main)](https://github.com/zllsyyds/ksu-adb-control/actions/workflows/check.yml) [![Release](https://img.shields.io/github/v/release/zllsyyds/ksu-adb-control)](https://github.com/zllsyyds/ksu-adb-control/releases/latest) [![Downloads](https://img.shields.io/github/downloads/zllsyyds/ksu-adb-control/total)](https://github.com/zllsyyds/ksu-adb-control/releases) [![License](https://img.shields.io/github/license/zllsyyds/ksu-adb-control)](https://github.com/zllsyyds/ksu-adb-control/blob/main/LICENSE)

[Compatibility and test coverage](docs/compatibility.md)

[Download v3.0.3](https://github.com/zllsyyds/ksu-adb-control/releases/download/v3.0.3/disable_adb_inte-v3.0.3.zip) · [Release notes](https://github.com/zllsyyds/ksu-adb-control/releases/tag/v3.0.3) · [User guide](docs/guide-en.md) · [Report an issue](https://github.com/zllsyyds/ksu-adb-control/issues) · [简体中文](README.md)

Turn USB debugging on when you connect a cable and off when you unplug it. Set a short delay if you often swap cables. For a one-off session, choose 10 minutes or keep debugging on until you unplug.

Install the ZIP on a rooted Android device with KernelSU, Magisk or APatch. Configure the module in your manager’s WebUI. The listener keeps running after you close the page. No companion APK is required.

> [!IMPORTANT]
> **Check the defaults before installing.** Fresh installs enable automatic switching on connect and disconnect. At boot, the module also tries to turn off USB debugging and Developer options and unload the kernel module named `inte`. Review the boot settings under Features. Turning off the listener leaves the boot settings in place.

## A look at the WebUI

<p align="center">
  <img src="assets/home.png" width="31%" alt="Home">
  <img src="assets/functions.png" width="31%" alt="Features">
  <img src="assets/plug.png" width="31%" alt="Cable settings">
</p>

<p align="center">
  <img src="assets/records.png" width="31%" alt="Records">
  <img src="assets/general.png" width="31%" alt="General settings">
  <img src="assets/appearance.png" width="31%" alt="Appearance in dark mode">
</p>

<p align="center"><sub>3.0.3 WebUI with simulated connection data.</sub></p>

## Common setups

| What you want | Where to start |
| --- | --- |
| Keep debugging off on a wall charger | In connection rules, require a data connection. Debugging stays off if the module cannot identify the connection. |
| Swap cables without toggling debugging | Set a disconnect delay in the plug and unplug settings. Reconnecting before the timer expires cancels the pending shutdown. |
| Pause debugging while using certain apps | Add them to the app protection blocklist. When you leave an app, the listener checks the other rules again. |
| Limit a session | Set a timeout or turn debugging off on lock. Use connection rules for schedules and calendar exceptions. |
| Keep the display on while connected | Enable the stay-awake option. Unplugging restores your previous setting. |
| Find out why debugging turned off | Compare the event timeline with the global log under Records. |
| Make the interface easier to read | Open Settings → Appearance to preview themes, change text size, adjust blur or rearrange home shortcuts. |

If a setting is missing, switch the feature filter to show all features and search again. Pin frequently used settings for faster access.

## 3.0.3 changes

Redrawn icons, 22 revised language packs and a shared string index. This update fixes incorrect cable and monitoring labels, partial preference writes across user spaces, and misleading device checks after the monitor stops.

Export settings before upgrading. Tests used a simulated Android environment and desktop Chromium. No physical Android device was attached for this release. Older packages remain in their original GitHub Releases.

## 3.0.2 fixes

Restarting the listener now respects a stopped session. This update also fixes scheduled wireless debugging restrictions, restores the previous stay-awake setting, handles delayed disconnects and verifies USB mode changes against the actual state. Existing settings are preserved.

## 3.0.1 maintenance update

Includes offline licenses, revised translations and improved package and version checks. Back up your settings before updating in place.

## Changes since 2.0.0

- A single listener watches cable events and changes to the USB debugging switch. If an app turns debugging back on after you unplug, the module checks your rules again. It falls back to periodic checks when events are unavailable. You can still check cable status on the home page with automatic switching off.
- The module checks the USB switch separately from the `adbd` process. Wireless debugging can keep that process alive. The optional force-stop setting is off by default and is skipped if wireless debugging is active or its status is unknown.
- Records now includes a global log and on-device checks. Run a check, then observe what happens as you unplug, lock the screen or switch apps.
- The WebUI groups features by task and offers full-screen theme previews. This release also improves long lists, text wrapping, landscape layouts and split-screen use.

## Installation and upgrades

1. Before upgrading, export your settings from Settings → General → Backup and restore. Check the encrypted backup options if you need local profiles or wallpapers.
2. Download either module ZIP from [Releases](https://github.com/zllsyyds/ksu-adb-control/releases/latest). Both filenames contain the same build. GitHub’s Source code archives cannot be installed as modules.
3. Install the ZIP over your existing version in your root manager. Reboot if prompted. Check the boot actions and cable rules.
4. Connect a trusted computer and approve the Android authorization prompt. Unplug and check the system switch after any configured delay. See the [setup and troubleshooting guide](docs/guide-en.md).

## Compatibility and distribution

Development focuses on phones, tablets and foldables running Android 13 or later. The ZIP ships listener binaries for ARM64, ARMv7, x86, x86_64 and RISC-V 64. USB state, foreground app detection and network details depend on the ROM. System controls require a compatible WebUI command bridge. Hinge avoidance depends on WebView reporting viewport segments.

GitHub and the built-in updater carry stable releases only. [Telegram @ksuadb](https://t.me/ksuadb) hosts preview and CI builds.

## Build locally

Run these commands from the repository root. Builds go to `dist/`. Use `--archive` only to store a new stable build under `packages/`.

```sh
python3 scripts/build_zip.py --sync
python3 scripts/check_package.py
```

[Build notes](docs/build.md) · [Contributing](CONTRIBUTING.md) · [MIT license](LICENSE)

## Licensing

The project's own code is copyright zllsyyds and licensed under [MIT](LICENSE). The WebUI embeds a modified copy of [kernelsu 3.3.0](https://www.npmjs.com/package/kernelsu/v/3.3.0) by weishu under [Apache-2.0](licenses/Apache-2.0.txt). See [third-party notices](THIRD_PARTY_NOTICES.md) for the source and modifications.

Starting with 3.0.1, builds include offline license texts in Settings → General → About. The original 1.0.0, 1.0.1, 2.0.0 and 3.0.0 ZIPs did not include these files. Check the historical permissions for artwork and translations before redistribution and include all three documents.

[Module icon](assets/icon.svg) · [Chinese text catalog](i18n/zh-CN.json) · [Source history and archive checksums (Chinese)](docs/provenance.md)
