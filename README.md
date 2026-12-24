# Mouse Bridge for Android

Use your PC's mouse and keyboard on your Android tablet or phone, as if it were another screen.

<p align="center">
  <img src="docs/how-it-works.svg" width="800" alt="A Windows PC next to an Android tablet: the mouse pointer glides past the edge of the PC screen and continues on the tablet at the same height.">
</p>

[![Latest release](https://img.shields.io/github/v/release/fivehead10518/mouse-bridge-for-android?label=latest%20release)](https://github.com/fivehead10518/mouse-bridge-for-android/releases/latest)

## Features

- **One mouse, all screens:** push past the screen edge and you are on the device; move back and you are on Windows, at the same height.
- **One keyboard:** type on the device with your PC keyboard. The on-screen keyboard stays out of the way.
- **Always ready:** it starts with Windows, reconnects by itself and wakes the device when you move over.

## Install

1. Download `MouseBridgeForAndroid-<version>.zip` from the [latest release](https://github.com/fivehead10518/mouse-bridge-for-android/releases/latest).
2. Unzip it and run `Setup.exe`.

## Requirements

- Windows 10 or 11
- Android 11 or later
- PC and device on the same Wi-Fi, or the PC on the phone's hotspot

## Connect your device

1. *Settings → About tablet* (or *About phone*): tap *Build number* 7 times.
2. *Settings → System → Developer options*: turn on **USB debugging** and **Wireless debugging**.
3. Tap *Wireless debugging → Pair device with pairing code*, enter the code on the PC and click **Pair**.
4. Select your device and click **Use this device**.

The pairing window opens on first start. Later, find it under *Pair new device…* in the menu of the Mouse Bridge icon next to the Windows clock.

## Move over

- **First time:** push the mouse well past the screen edge next to your device. Mouse Bridge remembers that side.
- **After that:** a short push at that edge is enough.
- **Device was off, disconnected for more than 5 minutes or Windows was locked:** push well past the edge once more.
- **Wrong side?** Click the Mouse Bridge icon, choose *Disconnect pointer* and push past the correct edge.

<details>
<summary>Tip: keep the device unlocked near your PC</summary>

Pair the device with your PC over Bluetooth, then add the PC on the device under *Settings → Security & privacy → More security & privacy → Extend Unlock → Trusted devices*.

</details>

<details>
<summary>Pointer stutters or device not found?</summary>

- **Pointer stutters:** close the Wi-Fi or hotspot page in the device's settings. While it is open, Android keeps scanning for networks.
- **Device not found:** check that *Wireless debugging* is still on. Android sometimes turns it off when the Wi-Fi changes.

</details>

## Privacy and security

- Everything stays between PC and device
- Network connections are encrypted
- No app is installed on the device

<details>
<summary>What Mouse Bridge changes, opens and stores</summary>

- **Settings on the device:** it turns off mouse acceleration and *Show on-screen keyboard while physical keyboard is active*.
- **Port on the device:** a small helper provides the encrypted connection and opens adb's port 5555 until the device restarts. Only PCs you have allowed get in.
- **Screen edge on the PC:** while the edge animation is visible, it reads the strip of the screen next to it. The picture stays in memory and is then discarded.
- **Files on the PC:** the paired device and one measured value in `%APPDATA%\MouseBridgeForAndroid`, the last address in `%LOCALAPPDATA%\MouseBridgeForAndroid`, the connection keys in `%LOCALAPPDATA%\AdbTunnel`. No log.

</details>

**Disclaimer:** Debugging gives a paired PC far-reaching access: pair only your own PC, and turn debugging off when you stop using Mouse Bridge.

## More

- [What's new and older versions](https://github.com/fivehead10518/mouse-bridge-for-android/releases)
- [Build from source](https://github.com/fivehead10518/mouse-bridge-for-android/blob/main/BUILD.md)
- Built on [scrcpy](https://github.com/Genymobile/scrcpy) and adb. [MIT License](LICENSE), [third-party licenses](THIRD-PARTY-NOTICES.txt).
- "Android" is a trademark of Google LLC. Not affiliated with Google or Microsoft.
