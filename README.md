# Mouse Bridge for Android 1.2.1

Use the mouse and keyboard of your Windows PC seamlessly on an Android device – tablet or phone – as if it were
another screen next to your monitor. Push the mouse past the screen edge and it is on the Android device. Move
back to the edge and it is on Windows again, at the same height.

<p align="center">
  <img src="docs/how-it-works.svg" width="860" alt="A Windows PC monitor with an Android tablet next to it: the mouse pointer is pushed past the monitor edge, continues on the tablet at the same height, and comes back the same way.">
</p>

## Download

[![Latest release](https://img.shields.io/github/v/release/fivehead10518/mouse-bridge-for-android?label=latest%20release)](https://github.com/fivehead10518/mouse-bridge-for-android/releases/latest)

**[Download the latest version](https://github.com/fivehead10518/mouse-bridge-for-android/releases/latest)**
(`MouseBridgeForAndroid-<version>.zip` under *Assets*), unzip it and run `Setup.exe`. Older versions: see the
[Release history](#release-history) and the [Releases page](https://github.com/fivehead10518/mouse-bridge-for-android/releases).

## Requirements

- Windows 10 or 11
- Android device with Android 11 or later (for *Wireless debugging*)
- PC and device on the same Wi-Fi network or phone hotspot (*USB debugging* turned on as well)

## First pairing (one time only)

On first start, the pairing wizard opens:

1. On the device, turn on the developer options: *Settings → About tablet* (or *About phone*) → tap
   *Build number* 7 times.
2. *Settings → System → Developer options* → turn on **Wireless debugging**.
3. There, tap **Pair device with pairing code** – the device shows a 6-digit code.
4. In the wizard, enter the code and click **Pair** (the wizard finds the address by itself).
5. Select the device in the list and click **Use this device**.

Alternatively via USB cable: turn on *USB debugging*, plug in the cable, allow the prompt on the device and select
the device in the wizard. Later you can open the wizard from the tray icon (right-click → *Pair new device…*).

## Usage

- **Set the side:** after each connection, or when the device display was off, push the mouse well past the screen
  edge where the device is placed, once. From then on, the mouse switches at that edge right away; all other edges
  behave normally. Several swipes on a touchpad add up; pulling back starts over.
- **Back:** on the device, move to the edge facing the PC.
- **Display off:** the side is open again; the same deliberate gesture wakes the device, sets the side and switches over.

## Good to know

- The bridge turns off mouse acceleration on the device (needed for an exact return).
- It also turns off *Show on-screen keyboard while physical keyboard is active*, so the on-screen keyboard stays
  hidden while you type with the PC keyboard.

**Tip:** Android's *Extend Unlock* keeps the device unlocked while a trusted Bluetooth device is connected – Mouse
Bridge keeps the link to the PC active. Set it up once: pair the device with the PC via Bluetooth, then add the PC
on the device under *Settings → Security & privacy → More security & privacy → Extend Unlock → Trusted devices*.

## Security and privacy

- *Wireless debugging* gives paired PCs far-reaching access to the device. Pair only with your own PC; if you no
  longer use the bridge, turn off Wireless debugging and the developer options again.
- The connection over the network is always encrypted: either Android's *Wireless debugging* (TLS) or Mouse Bridge's own tunnel
  (TLS 1.2, both sides check each other's certificate). For the tunnel, Mouse Bridge starts a small helper on the device – no app is
  installed – and opens adb's port 5555 there. That port stays open until the device restarts and only lets in PCs you
  have allowed; Mouse Bridge itself does not use it over the network, except once to switch over devices set up on port 5555. The keys are in `%LOCALAPPDATA%\AdbTunnel`.
- For the edge animation, Mouse Bridge reads the strip of the screen next to the edge while the animation is visible. The picture stays
  in memory and is discarded afterwards. The animation itself does not appear in screenshots or screen recordings.
- No data is sent to the internet – everything runs locally between the PC and the device.
- Stored: the paired device (serial number, model name) and one measured value in
  `%APPDATA%\MouseBridgeForAndroid\settings.ini`, the last address in `%LOCALAPPDATA%\MouseBridgeForAndroid\`. No log is written.

## Troubleshooting

- **Pointer stutters:** leave the Wi-Fi page of the device's settings (and the hotspot page of the phone); while it is open, Android keeps
  scanning for networks and pauses the connection each time.
- Device not found: is *Wireless debugging* still on? (Android sometimes turns it off after a Wi-Fi change.) Are the
  PC and the device on the same network?
- Side set wrong: right-click → *Disconnect pointer*.

## Release history

Full notes and downloads: [Releases page](https://github.com/fivehead10518/mouse-bridge-for-android/releases).

| Version | Date | Highlights |
|---|---|---|
| [1.2.1](https://github.com/fivehead10518/mouse-bridge-for-android/releases/tag/v1.2.1) | 2026-12-24 | Clearer tray menu: *Pair new device…* and *Disconnect pointer* (previously *Reset device side*), regrouped separators |
| [1.2.0](https://github.com/fivehead10518/mouse-bridge-for-android/releases/tag/v1.2.0) | 2026-12-24 | New edge animation when the side is set: the screen edge gives way under the pointer and opens in a wave once the mouse is on the device; setting the side works better on touchpads; the side is open again whenever the device display was off |
| [1.1.0](https://github.com/fivehead10518/mouse-bridge-for-android/releases/tag/v1.1.0) | 2026-12-24 | Every network connection is encrypted, on a fixed port that is found again after an address change; devices set up on port 5555 are switched over automatically; smoother pointer over Wi-Fi |
| [1.0.13](https://github.com/fivehead10518/mouse-bridge-for-android/releases/tag/v1.0.13) | 2026-12-23 | Notification-area icon always shows the pointer; the tablet behind it is faint until you have moved the mouse over to the device |
| [1.0.12](https://github.com/fivehead10518/mouse-bridge-for-android/releases/tag/v1.0.12) | 2026-12-23 | Tray menu shows the paired device and whether it is connected; the bridge no longer writes a log |
| 1.0.11 | 2026-12-23 | New notification-area icon in the style of the Windows icons: a tablet outline, with a pointer in front of it once you have moved the mouse over to the device; black or white to match the taskbar, sharp at every display scale |
| [1.0.10](https://github.com/fivehead10518/mouse-bridge-for-android/releases/tag/v1.0.10) | 2026-12-22 | Edge indicator appears only after a deliberate push and grows smoothly instead of jumping to full length; setting the side takes a longer push, so brushing the screen edge no longer triggers it |
| [1.0.9](https://github.com/fivehead10518/mouse-bridge-for-android/releases/tag/v1.0.9) | 2026-12-20 | Finds the device again after its IP address changed while adb runs on the fixed port 5555 |
| [1.0.8](https://github.com/fivehead10518/mouse-bridge-for-android/releases/tag/v1.0.8) | 2026-12-10 | No more empty "scrcpy" button in the taskbar (it could appear whenever the bridge connected, e.g. after standby); an update no longer cuts off other programs that use adb, such as Android Screen Mirror |
| [1.0.7](https://github.com/fivehead10518/mouse-bridge-for-android/releases/tag/v1.0.7) | 2026-12-09 | Pointer enters the device at your height without a visible trip from the corner and no correction afterwards (speed measured again after a change of the Windows display scaling); fixes a wrong pointer position read after waking the device |
| [1.0.6](https://github.com/fivehead10518/mouse-bridge-for-android/releases/tag/v1.0.6) | 2026-12-09 | adb 37.0.3 (newest Android Platform-Tools) |
| [1.0.5](https://github.com/fivehead10518/mouse-bridge-for-android/releases/tag/v1.0.5) | 2026-12-09 | scrcpy 5.0.1; native ARM64 on Windows on ARM; pointer speed re-measured automatically after a scrcpy update; fast switching (28 ms in, 9 ms back) |
| [1.0.4](https://github.com/fivehead10518/mouse-bridge-for-android/releases/tag/v1.0.4) | 2026-12-08 | Optional: device stays unlocked near the PC (Extend Unlock); no on-screen keyboard while typing from the PC |
| 1.0.3 | 2026-11-28 | First public version (source only); faster reconnect after Wi-Fi loss, pointer exact right after waking the device |

## Uninstall

*Settings → Apps → Installed apps → Mouse Bridge for Android → Uninstall*. If you want, the pairing and settings are
removed as well.

## Technology and licenses

The bridge uses [scrcpy](https://github.com/Genymobile/scrcpy) (without video) as a virtual USB mouse and keyboard on
the device, and the Android Debug Bridge (adb). Mouse Bridge for Android is licensed under the MIT License
(`LICENSE`); licenses of the included components: `THIRD-PARTY-NOTICES.txt` and `licenses/`. "Android" is a
trademark of Google LLC; this program is not affiliated with or endorsed by Google or Microsoft.

## Building from source

See [BUILD.md](BUILD.md). In short: `powershell -ExecutionPolicy Bypass -File build.ps1` downloads the official
scrcpy 5.0.1 packages for x64 and ARM64 (checksum-verified), compiles `Setup.exe` and writes the distribution ZIP.
Releases on GitHub are built the same way by GitHub Actions.
