# Mouse Bridge for Android 1.0.5

Use the mouse and keyboard of your Windows PC seamlessly on an Android device – tablet or phone – as if it were
another screen next to your monitor. Push the mouse past the screen edge and it is on the Android device. Move
back to the edge and it is on Windows again, at the same height.

<p align="center">
  <img src="docs/how-it-works.svg" width="860" alt="A Windows PC monitor with an Android tablet next to it: the mouse pointer is pushed past the monitor edge, continues on the tablet at the same height, and comes back the same way.">
</p>

## Download

[![Latest release](https://img.shields.io/github/v/release/fivehead10518/mouse-bridge-for-android?label=latest%20release)](https://github.com/fivehead10518/mouse-bridge-for-android/releases/latest)

**[Download the latest version](https://github.com/fivehead10518/mouse-bridge-for-android/releases/latest)** –
under *Assets*, click `MouseBridgeForAndroid-<version>.zip`. One package for all Windows PCs (x64 and ARM64).
What changed in each version: see [Release history](#release-history) and the
[Releases page](https://github.com/fivehead10518/mouse-bridge-for-android/releases).

## Requirements

- Windows 10 or 11 (64-bit; on Windows on ARM such as Snapdragon X, the native ARM64 build of scrcpy is installed)
- Android device with Android 11 or later (for "Wireless debugging"), on the same Wi-Fi network as the PC – or
  connected by USB cable
- No administrator rights needed, no app on the Android device

Developed and tested with an Android tablet. Phones work the same way technically; the bridge reads the screen
size and rotation from the device and calibrates the pointer speed by itself on the first switch.

Language: chosen automatically from the Windows display language – German if Windows is set to German,
otherwise English. This applies to the program, the wizard, the installer and the log; there is nothing to set.

## Installation

1. Download `MouseBridgeForAndroid-<version>.zip` from the
   [latest release](https://github.com/fivehead10518/mouse-bridge-for-android/releases/latest) and unzip it.
2. Double-click `Setup.exe`. Windows may ask for confirmation ("Windows protected your PC" → *More info* →
   *Run anyway*) because the program is not signed.
3. Choose whether the bridge should start with Windows (recommended) and click **Install**.

It is installed to `%LOCALAPPDATA%\Programs\MouseBridgeForAndroid`, with an entry in the Start menu and under
*Settings → Apps* (for uninstalling). Upgrading from the earlier name *Android Mouse Bridge*: the installer takes
over the existing installation, including the pairing and settings, and removes the old entries.

## First pairing (one time only)

On first start, the pairing wizard opens:

1. On the Android device, turn on **developer options**: *Settings → About tablet* (or *About phone*)
   *→ tap "Build number" 7 times*.
2. *Settings → System → Developer options →* turn on ***Wireless debugging***.
3. There, tap **"Pair device with pairing code"** – the device shows a 6-digit code.
4. In the wizard, enter the code and click **Pair** (the wizard finds the address by itself).
5. Select the device in the list and click **Use this device**.

Alternatively via USB cable: turn on *USB debugging*, plug in the cable, allow the prompt on the device and
select the device in the wizard.

Later you can open the wizard from the icon in the notification area of the taskbar (right-click →
*Pair / change device*).

## Usage

- **Set the side:** After each connection, push the mouse well past the screen edge where the device is placed,
  once (an edge indicator shows the progress). From then on, the mouse switches immediately at that edge; all
  other edges behave normally. Works at any left or right outer edge, also with several monitors.
- **Back:** On the device, move to the edge facing the PC.
- **Display off:** The same deliberate gesture wakes the device and then switches over (and sets the side
  again).
- **Emergency release:** left **Alt** key – the mouse is back on Windows immediately.
- **Keyboard:** types on the device while the mouse is there. The Windows key and combinations (e.g. Win+Tab)
  go to the device; Win+A opens the notifications, Win+D the home screen; volume, media and Print Screen keys
  act on the device.
- **On the first switch**, the bridge measures once how far the pointer on the device moves per mouse movement
  (the pointer briefly jumps up and down once).
- Locking Windows, screen off, sleep, plugging monitors in or out and Wi-Fi dropouts are handled by the bridge
  itself; it reconnects automatically.

## Good to know

- The bridge turns off **mouse acceleration** on the Android device (needed for an exact return).
- It also turns off *Show on-screen keyboard while physical keyboard is active* on the device, so the on-screen
  keyboard stays hidden while you type with the PC keyboard (when no hardware keyboard is connected, the
  on-screen keyboard works as usual). After connecting it restarts the keyboard app once, which Android does
  in the background.
- If one monitor is only partly next to another, Windows moves the pointer to the neighbouring monitor along
  the free part of the edge. To switch there: turn off *Settings → System → Display → Multiple displays →
  "Ease cursor movement between displays"*.
- If the device is locked, Android turns off the lock screen after about 10 seconds even while the mouse moves
  on it – simply type the PIN on the PC keyboard.
- When the PC runs on battery, switching can be a little slower (Windows throttles the processor then).
- **No PIN while the device is near the PC (optional):** Android's *Extend Unlock* keeps a device unlocked while
  a trusted Bluetooth device is connected. Set it up once: pair the device with the PC via Bluetooth, then on the
  device add the PC under *Settings → Security & privacy → More security & privacy → Extend Unlock → Trusted
  devices*. The bridge then keeps the Bluetooth link to the device in use (it holds the device's file-transfer
  channel open without sending anything), so Android does not drop it after a few seconds. After a restart of
  the device, and after 4 hours, Android asks for the PIN again. Off: delete
  `MouseBridgeForAndroid-KeepUnlocked.ps1` in the program folder. Anyone who picks up the device while it is
  near the PC can use it – only use this where that is fine for you.

## Security and privacy

- "Wireless debugging" gives paired PCs far-reaching access to the Android device. Pair only with your own PC;
  if you no longer use the bridge, turn off Wireless debugging and the developer options again.
- No data is sent to the internet. Everything runs locally between the PC and the Android device.
- Only this is stored: the paired device (serial number, model name) and one measured value in
  `%APPDATA%\MouseBridgeForAndroid\settings.ini`, the last address and a log in `%LOCALAPPDATA%\MouseBridgeForAndroid\`
  (`keep-unlocked.log`: when the Bluetooth link to the device was held or lost).

## Troubleshooting

- Right-click the icon → *Show log*.
- Device not found: is "Wireless debugging" still on? (Android sometimes turns it off by itself after a Wi-Fi
  change.) Are the PC and the device on the same network?
- Side set wrong: right-click → *Reset device side*.

## Release history

Full notes and downloads: [Releases page](https://github.com/fivehead10518/mouse-bridge-for-android/releases).

| Version | Date | Highlights |
|---|---|---|
| [1.0.5](https://github.com/fivehead10518/mouse-bridge-for-android/releases/tag/v1.0.5) | 2026-12-09 | scrcpy 5.0.1; native ARM64 on Windows on ARM; pointer speed re-measured automatically after a scrcpy update; fast switching (28 ms in, 9 ms back) |
| [1.0.4](https://github.com/fivehead10518/mouse-bridge-for-android/releases/tag/v1.0.4) | 2026-12-08 | Optional: device stays unlocked near the PC (Extend Unlock); no on-screen keyboard while typing from the PC |
| 1.0.3 | 2026-11-28 | First public version (source only); faster reconnect after Wi-Fi loss, pointer exact right after waking the device |

## Uninstall

*Settings → Apps → Installed apps → Mouse Bridge for Android → Uninstall*. If you want, the pairing and settings are
removed as well.

## Technology and licenses

The bridge uses [scrcpy](https://github.com/Genymobile/scrcpy) (without video) as a virtual USB mouse and
keyboard on the Android device, and the Android Debug Bridge (adb).

Mouse Bridge for Android is licensed under the MIT License (`LICENSE`). Licenses of the included components: see
`THIRD-PARTY-NOTICES.txt` and the `licenses` folder. "Android" is a trademark of Google LLC; this program is not
affiliated with or endorsed by Google or Microsoft.

## Building from source

See [BUILD.md](BUILD.md). In short: `powershell -ExecutionPolicy Bypass -File build.ps1` downloads the official
scrcpy 5.0.1 packages for x64 and ARM64 (checksum-verified), compiles `Setup.exe` and writes the distribution ZIP. Releases on GitHub are
built the same way by GitHub Actions.
