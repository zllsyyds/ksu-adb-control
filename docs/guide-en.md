# ADB Control 3.0.0 · User guide

[Overview](../README_zh_en.md) · [简体中文](description.md) · [Stable downloads](https://github.com/zllsyyds/ksu-adb-control/releases/latest) · [Preview and CI builds](https://t.me/ksuadb)

## Before installing

A fresh install enables USB debugging on cable connection and disables it immediately on disconnect. The USB mode stays unchanged. There is no session timeout by default. App protection starts in blocklist mode and applies to the apps you select.

**Boot actions run independently of the automatic switch.** By default the module tries to disable USB debugging and Developer options at boot and unload the kernel module named `inte`. If you rely on either, review the boot options in Features. Plugging in a cable does not automatically turn on the Developer options master switch.

Export your settings before upgrading. Install `disable_adb_inte-v3.0.0.zip` in KernelSU, Magisk or APatch over the existing version. Follow the manager’s reboot prompt. The installer blocks an in-place downgrade when it detects a higher installed version code.

## Check your first connection

1. Open the module WebUI. Check the main switch and listener on Home. If the page is unavailable, make sure your manager supports module WebUIs and provides a compatible command bridge.
2. Connect a trusted computer with a data cable. Check the cable and USB debugging indicators separately. Unlock your device and review the authorization prompt.
3. If you have Android platform tools installed, run `adb devices` on the computer. An `unauthorized` entry means the computer still needs approval on the phone.
4. Unplug, wait for your disconnect delay, then check the USB debugging switch in Android settings. Removing the cable disconnects the computer regardless of the switch state.

## Set up rules

Use the search field in Features. Switch to the full feature list if you only see pinned entries.

| Goal | Configuration |
| --- | --- |
| Debug briefly | With the listener active and cable connected, open the temporary session control on Home. Choose 5, 10, 15, 30 or 60 minutes, or end on unplug. You can extend or end a session early. Lock, app and schedule restrictions still apply. |
| Ignore chargers | Require a data connection in connection rules. An unknown connection type will also block automatic activation. |
| Swap cables | Set a disconnect delay. Reconnecting during that interval cancels the pending shutdown. |
| Restrict by app | Use a blocklist to pause debugging in selected apps or an allowlist to permit it only in selected apps. Other rules are checked again when the foreground app changes. |
| Set working hours | Choose weekdays and time windows, then enter holiday and make-up workday exceptions. Check the dates each year. |
| Restrict by environment | Verify that the ROM exposes the required Wi-Fi or Bluetooth information before relying on a condition. Screen off and device lock can occur at different times. |
| Change USB behavior | Keep the current USB mode when troubleshooting reconnects. The optional stay-awake setting restores the previous system value after unplugging. |
| Pair wirelessly | Follow the wireless debugging page to Android’s pairing controls. Available shortcuts and port information depend on the ROM. Confirm pairing on the device. |

Under Settings → Appearance, preview a theme, adjust text size and spacing, or reduce blur and transitions. A scrollbar drawn by the host app may remain visible even if WebUI scrollbars are hidden.

## When debugging appears to stay on

**The Android switch is on.** Check the disconnect delay, automatic shutdown setting and listener. Save the global log under Records before restarting the listener. A switch change alone does not identify the app that caused it.

**The switch is off but adbd is running.** Check wireless debugging first. It shares the daemon with USB debugging. If you have confirmed a residual process, the cable settings offer an optional force-stop switch. It is off by default. The module attempts normal shutdown first, checks the result and makes at most two stop attempts. It skips forced stops if wireless debugging is active or its state is unknown. Test reconnection and any wireless sessions after changing this option.

## Diagnostics

Under Records, open the 93-group on-device checks and run the initial check. Review execution privileges, listener status and file integrity. For intermittent issues, enable logging and the listener, start a ten-minute observation and reproduce the issue. An automated check cannot verify the physical cable or the computer’s authorization for you.

- **Controls do nothing.** Check your manager’s permissions and support for a compatible `ksu.exec` bridge. A regular web browser cannot execute module commands.
- **Slow updates.** If the device does not provide events, the listener falls back to periodic checks. Export logs before restarting it.
- **Missing statistics.** A dash indicates missing data. Connection counts use the latest 2,048 changes.
- **Foldable layouts.** Hinge avoidance requires WebView to expose display segments.

Include your device, Android version, manager version, approximate time and reproduction steps in an [issue](https://github.com/zllsyyds/ksu-adb-control/issues). Redact device identifiers, network names and app lists first.

## Backup and restore

Open Settings → General → Backup and restore. Preview changes before applying them.

- Basic JSON includes core settings, selected apps, appearance parameters and connection rules. Recheck network conditions, calendar exceptions and wallpapers separately.
- Encrypted backups include extended settings and local preferences. You may include other local profiles, logs and archived data. Reduce the selection if the backup exceeds 16 MB. Keep the password separately.
- A pre-upgrade backup restores module settings, selected apps and connection rules. Computer authorizations, appearance and network conditions are outside its scope.

Persistent module settings live in `/data/adb/disable_adb_inte/`. Some preferences are stored by the WebUI. Save a separate copy before clearing manager data or uninstalling. Keep raw backups private.
