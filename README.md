# T950S projector optimizer

Makes Android projectors built on the **Amlogic T950S** (model `t950s_be311`, Android 13) faster over ADB,
without flashing anything. Every change is reversible.

The idea comes from [projetor-hy320-mini-otimizador](https://github.com/cavaleiro-ai/projetor-hy320-mini-otimizador),
rewritten for this board after confirming that neither that project nor
[projetor-hy300-otimizador](https://github.com/willianbrescovit/projetor-hy300-otimizador) runs on it.

> **Use at your own risk.** This is an unofficial community project, tested on one projector. It changes system
> settings over ADB, and the firmware gives ADB root access. Read [Security](#security) before you start.

## Contents

- [Is this my projector?](#is-this-my-projector)
- [Quick start](#quick-start)
- [What the optimizer does](#what-the-optimizer-does)
- [Result on the reference unit](#result-on-the-reference-unit)
- [Options](#options)
- [How to undo](#how-to-undo)
- [Ad blocking](#ad-blocking)
- [Home screen (Android TV look)](#home-screen-android-tv-look)
- [Netflix](#netflix)
- [Home Assistant and Google Home](#home-assistant-and-google-home)
- [Security](#security)
- [Not possible](#not-possible)
- [Other projectors](#other-projectors)
- [Files](#files)
- [Credits and license](#credits-and-license)

## Is this my projector?

Projectors sold under names like "HY300" or "HY320" use several unrelated boards. Check yours first (see
[Quick start](#quick-start) to install ADB and connect):

```powershell
adb shell getprop ro.hardware         # must be: amlogic
adb shell getprop ro.board.platform   # must be: txhd2
adb shell getprop ro.product.model    # must be: t950s_be311
```

The scripts check these three values and **stop without changing anything** if one does not match. The build
fingerprint cannot be used to identify this firmware: it is spoofed and claims to be a Pixel 5.

Details of the reference unit:

| Property | Value |
|---|---|
| Chip | Amlogic T950S (`ro.hardware=amlogic`, `ro.board.platform=txhd2`) |
| Android | 13, build `be311-userdebug 13 TQ2A.230405.003.E1`, signed with **test keys** |
| CPU | 4 cores, 32-bit userspace (`armeabi-v7a`) |
| RAM | about 1 GB, roughly 300 MB available after boot |
| Storage | 4.5 GB data partition |
| Original home screen | `com.htc.htclauncherhighenglishd08` (HTC launcher) |
| On USB | shows up as `t950s_be311` (USB ID `18D1:4EE7`) |

## Quick start

Requirements: Windows with PowerShell 5.1 or newer.

1. Install ADB:

   ```powershell
   winget install Google.PlatformTools
   ```

2. On the projector, turn on developer options (usually **Settings > Device Preferences > About**, press
   **Build** 7 times), then **Developer options > USB debugging**.
3. Connect the projector to the PC with a USB data cable. This firmware does not ask to authorize the computer,
   so it connects immediately.
4. Download this repository, open PowerShell in its folder and run:

   ```powershell
   .\optimize-t950s.ps1 -BlockAds
   ```

   If PowerShell refuses to run scripts, use
   `powershell -ExecutionPolicy Bypass -File .\optimize-t950s.ps1 -BlockAds`.
   The projector must be on Wi-Fi for the ad-blocking step. Compilation takes 10 to 20 minutes.
5. Restart the projector, then **turn off USB debugging** (see [Security](#security)).

WSL does not see USB devices without `usbipd`, so run the scripts from Windows.

## What the optimizer does

| Step | Detail |
|---|---|
| Hardware check | Stops unless `ro.hardware`, `ro.board.platform` and `ro.product.model` match the values above |
| Backup | First run only: global, secure and system settings, enabled and disabled packages, and compile state, saved in `backup/` |
| Animations | Window, transition and animator scales at 0.5x (default 1.0x) |
| Disabled packages | `com.android.printspooler` (print stack), `com.droidlogic.exoplayer2.demo` (vendor demo player), `com.google.android.syncadapters.calendar` and `...contacts` (start on every boot), `com.koushikdutta.superuser` (root manager left by the vendor) |
| Native compilation | Apps compiled ahead of time instead of running interpreted/JIT: `speed` for most, `speed-profile` for large apps (Google services, Play Store, WebView, YouTube, voice search, streaming apps) to save storage. Skipped if less than 500 MB is free. |
| Ad blocking (`-BlockAds`) | System-wide Private DNS, see [Ad blocking](#ad-blocking) |

Kept on purpose, after checking what each one does on this firmware:

| Package | Why it stays |
|---|---|
| `com.droidlogic.tvinput`, LiveTv and its settings | They run the **HDMI 1 and HDMI 2 inputs** |
| `com.android.toofifi` (TranScreen, also runs `com.huawei.connection`) | Screen mirroring from phones |
| `com.softwinner.tcorrection` | Keystone correction |
| `com.google.android.katniss` | Voice search on the remote (uses about 250 MB; disable with `-Disable com.google.android.katniss` if you never use it) |
| `com.droidlogic.inputmethod.remote`, `com.google.android.leanback.ime` | Remote and on-screen keyboards |
| `com.fb` (JMFactory) | Vendor app with an LED receiver; unclear side effects, tiny gain |

Most other memory shown after boot belongs to cached processes, which Android frees by itself, so disabling more
apps brings little gain. Compilation is the biggest speed improvement.

## Result on the reference unit

| | Before | After |
|---|---|---|
| Code files (dex) compiled to native code with `speed` | 2 | 83 |
| Code files still at `verify` (not compiled ahead of time) | 97 | 15, see below |
| Animations | 1.0x | 0.5x |
| Disabled apps | 0 | 5 |
| Free storage | 2.8 GB | 2.5 GB (compilation used about 320 MB) |
| Ads (`doubleclick.net`) | resolved | blocked (`127.0.0.1`) |

All 112 compile commands reported `Success`. Counts come from `dumpsys package dexopt` and are per code file
(dex), not per app. The 15 entries still at `verify`:

- 4 disabled apps (print spooler, superuser, calendar and contacts sync): disabled apps are not compiled.
- 8 secondary modules of Google Play services, which Google updates and compiles on its own schedule.
- 2 large apps compiled with `speed-profile`: they reach native code after Android records usage profiles and
  runs its idle compilation.
- 1 small third-party app that reported `Success` but kept a `verify` entry.

## Options

```powershell
.\optimize-t950s.ps1                        # USB, only device attached: backup, animations, apps, compilation
.\optimize-t950s.ps1 -BlockAds              # also ad blocking (projector must be on Wi-Fi)
.\optimize-t950s.ps1 -BlockAds -SkipCompile # only the quick steps
.\optimize-t950s.ps1 -Ip 192.168.0.15       # over the network instead of USB
.\optimize-t950s.ps1 -Disable pkg1,pkg2     # disable extra packages too
```

| Option | Effect |
|---|---|
| `-Serial` / `-Ip` | Choose the device. Without them, the single attached device is used. |
| `-BlockAds` | Turn on ad-blocking Private DNS |
| `-AdBlockLevel` | `strong` (default), `maximum` or `standard`, see [Ad blocking](#ad-blocking) |
| `-Disable` | Extra packages to disable (comma separated) |
| `-SkipCompile` | Skip compilation, the slow step (10 to 20 minutes) |

The script is safe to run again: the backup is only taken the first time, already disabled apps are skipped,
and an active ad-blocking DNS is not rewritten.

## How to undo

```powershell
.\restore-t950s.ps1                 # animations, DNS, disabled apps and home screen back to the original
.\restore-t950s.ps1 -ResetCompile   # also discard the native compilation (slow)
```

Keep the `backup/` folder: the restore script reads the original values from it. It is created on the first run,
holds your projector's settings and is excluded from git.

## Ad blocking

Android's Private DNS (DNS over TLS, port 853) sends every lookup to a filtering provider. Nothing is installed
on the projector.

| Level | Provider | Notes |
|---|---|---|
| `strong` (default) | Control D with the HaGeZi Pro++ list | Used on the reference unit |
| `maximum` | Control D with the HaGeZi Ultimate list | Blocks a little more; may break "Sign in with Facebook" or some sites |
| `standard` | AdGuard DNS | Most conservative; also the automatic fallback |

- The script also sets the time server by IP (`216.239.35.0`, time1.google.com). Private DNS checks
  certificates, so the clock must be right even when DNS is not working yet.
- If no provider validates (some networks block port 853), the original DNS is restored and the projector keeps
  its internet.
- It does **not** remove ads inside the YouTube app: they come from the same servers as the videos.
- Your DNS lookups go through the provider you choose.
- If you take the projector to a network that blocks port 853, it can lose internet: run `.\restore-t950s.ps1`.

## Home screen (Android TV look)

| Option | Status |
|---|---|
| Built-in `com.google.android.leanbacklauncher` | Installed, but this build has **no home activity**: it cannot be the home screen |
| Google "Android TV Home" (`tvlauncher`) or Google TV (Mi Box, Chromecast) | Only on Google-certified devices; sideloaded copies usually crash and come from untrusted sites |
| **Projectivy Launcher** (Play Store, free) | Works (version 4.74 on the reference unit). Android TV-style layout and themes; uses more RAM than the HTC launcher. |

The HTC launcher's big Netflix, YouTube and Google Play tiles are hard-coded in the app and cannot be removed.

To switch to Projectivy (done by hand; the scripts do not install it):

1. Install **Projectivy Launcher** from the Play Store on the projector.
2. Compile it:

   ```powershell
   adb shell cmd package compile -m speed com.spocky.projengmenu
   ```

3. Make it the home screen:

   ```powershell
   adb shell cmd package set-home-activity com.spocky.projengmenu/.ui.home.MainActivity
   ```

4. Disable the HTC launcher. It is a system app, so it is disabled, not uninstalled. Adding it to the backup log
   lets `restore-t950s.ps1` bring it back:

   ```powershell
   adb shell pm disable-user --user 0 com.htc.htclauncherhighenglishd08
   Add-Content backup\disabled-by-optimizer.txt com.htc.htclauncherhighenglishd08
   ```

5. Finish Projectivy's welcome screens on the projector.

Everything the HTC tiles opened is still available as an app in Projectivy: projector settings
(`com.htc.htcsettings`, which also has keystone correction), HDMI input (`com.droidlogic.android.tv`), Android
settings and the file browser.

`restore-t950s.ps1` re-enables the HTC launcher and makes it the home screen again. By hand:

```powershell
adb shell pm enable com.htc.htclauncherhighenglishd08
adb shell cmd package set-home-activity com.htc.htclauncherhighenglishd08/com.htc.activity.HomeActivity
```

## Netflix

Not possible on this projector, because Netflix requires a certified device:

- The Play Store shows "your device isn't compatible" for both the TV app (`com.netflix.ninja`) and the phone app
  (`com.netflix.mediaclient`).
- The TV app installed by hand (version 13.2.4, `armeabi-v7a`, signed by Netflix, Inc.) opens and then stops with
  **error -13**: "this version of the Netflix app is not compatible with your device". Other versions run the
  same check.
- Netflix blocks screen mirroring.

The working option is a certified streaming stick (Chromecast with Google TV, Fire TV Stick, Mi TV Stick) in one
of the projector's HDMI inputs.

## Home Assistant and Google Home

| Option | Status |
|---|---|
| Google Home or Chromecast directly | No: no Google Cast receiver and no Android TV Remote service (not a certified device) |
| Home Assistant "Android TV Remote" integration | No: needs Google's Android TV Remote service, which is not installed |
| Home Assistant "Android Debug Bridge" integration | Works, but needs ADB permanently open on port 5555, which here means **root access for the whole network**. Not recommended. |
| HDMI-CEC | Not practical: the projector is the display |
| Power on over the network | No: when off, the projector leaves the network and has no Wake-on-LAN |
| **Infrared blaster** (Broadlink RM4 mini, or ESP32 with ESPHome) | Works: learns the physical remote's buttons, including power, with no risk on the projector |

Google Home can control it through Home Assistant (Home Assistant Cloud or the manual Google Assistant
integration) once Home Assistant controls it.

## Security

- The firmware is a `userdebug` build signed with test keys, and **ADB runs as root**.
- ADB **does not ask for authorization**: `ro.adb.secure` is not set, so no "Allow USB debugging?" prompt
  appears and any computer is accepted.
- The firmware itself sets `service.adb.tcp.port=5555` and `persist.sys.usb.config=adb`, so while USB debugging
  is on, ADB also listens on the network: anyone on your Wi-Fi can take full control of the projector, without
  any prompt.
- **Turn off USB debugging when you finish.** The optimizer reminds you at the end.
- Turning it off should stop ADB, but this was **not verified** on this firmware, and the properties above could
  bring it back at boot. Check from Windows after turning it off **and again after a restart**:

  ```powershell
  Test-NetConnection <projector-ip> -Port 5555   # TcpTestSucceeded must be False
  ```

  If the port stays open, keep the projector on an isolated (guest) Wi-Fi network.
- `/system/xbin/su` can only be run by the `shell` group (ADB), so apps cannot use it. The vendor's root manager
  app is disabled by the optimizer.

## Not possible

A newer Android. The projector already runs Android 13, no custom ROM exists for this board, and flashing images
from other projectors risks bricking it (they lack its video, keystone, Wi-Fi and remote drivers).

## Other projectors

Only the board above is supported. If yours is different, do not edit the hardware check to force it: package
names and services differ between boards, and the HDMI inputs, keystone or remote can depend on apps that look
unnecessary. The projects linked at the top cover an Allwinner H713 (HY320 Mini) and a Rockchip RK3326 (HY300).

To help add another board, open an issue with the output of:

```powershell
adb shell getprop ro.hardware
adb shell getprop ro.board.platform
adb shell getprop ro.product.model
adb shell getprop ro.build.version.release
adb shell pm list packages
```

Remove anything personal from the package list before posting it.

## Files

| File | Purpose |
|---|---|
| `optimize-t950s.ps1` | Optimizer |
| `restore-t950s.ps1` | Undo, from the backup |
| `lib/Projector.psm1` | Shared code: find ADB, pick and confirm the device, read and write settings |
| `backup/` | Created on the first run; private, not committed |

## Credits and license

- Idea, DNS validation sequence and time-server-by-IP approach adapted from
  [projetor-hy320-mini-otimizador](https://github.com/cavaleiro-ai/projetor-hy320-mini-otimizador) (MIT).
- Ad-blocking lists by [HaGeZi](https://github.com/hagezi/dns-blocklists), served by Control D; fallback by
  AdGuard DNS.
- [Projectivy Launcher](https://play.google.com/store/apps/details?id=com.spocky.projengmenu) by Spocky.

Released under the [MIT License](LICENSE). Not affiliated with Amlogic, HTC, Google, Netflix or any projector
vendor.
