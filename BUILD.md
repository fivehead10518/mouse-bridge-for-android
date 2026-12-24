# Mouse Bridge for Android – source and build

| Path | Content |
|---|---|
| `app/MouseBridgeForAndroid.ps1` | the program (PowerShell with embedded C#, compiled at start) |
| `app/MouseBridgeForAndroid-EdgeBar.cs` | optional edge indicator while setting the side |
| `app/MouseBridgeForAndroid.vbs` | launcher without a console window |
| `app/icon.ico`, `app/VERSION.txt` | program icon, version number |
| `setup/Setup.cs`, `setup/Setup.manifest` | installer (Windows task dialog); also installed as `Uninstall.exe` |
| `tests/` | automated quick test against the installed version (German), plan in `tests/schnelltest.md` |
| `README.md`, `LICENSE`, `THIRD-PARTY-NOTICES.txt`, `licenses/` | go into the package unchanged |
| `build.ps1` | builds the distribution ZIP |
| `.github/workflows/release.yml` | builds and publishes a GitHub release for every `v*` tag |

## Build

```powershell
powershell -ExecutionPolicy Bypass -File build.ps1
```

This downloads the official **scrcpy-win64-v5.0.1** and **scrcpy-winarm64-v5.0.1** releases from GitHub and the
official **Android SDK Platform-Tools 37.0.3** from Google for a newer adb (all SHA-256 verified; scrcpy, adb and
their libraries are shipped unmodified), compiles `Setup.exe` and writes
`..\publish\MouseBridgeForAndroid-<version>.zip`. The package holds the x64 files in `app\` and the ARM64 builds of
the files that differ in `app\arm64\`; `Setup.exe` installs those on Windows on ARM (native instead of emulated).
With `-ScrcpyDir <folder>` / `-ScrcpyArm64Dir <folder>` already unpacked scrcpy packages are used instead;
`-OutDir <folder>` changes the output folder. Requires only Windows with .NET Framework 4.8 (includes `csc.exe`) –
no Visual Studio, no .NET SDK.

## New version

Raise the version in `app/VERSION.txt`, the header line of `app/MouseBridgeForAndroid.ps1`, `setup/Setup.cs`
(assembly attributes and the fallback in `Version()`) and `setup/Setup.manifest`. What's new goes into the notes of
the GitHub release; `README.md` carries no version.
Then commit, tag `vX.Y.Z` and push the tag – GitHub Actions builds the ZIP and attaches it to the release.

## Tests

`tests/schnelltest.ps1` checks the installed version with a paired tablet (moves the mouse, changes monitor
arrangement, briefly switches Wi-Fi off; ~7 min). It is written for the original test setup (laptop 2304×1536 with
an external monitor above) and is documented in German in `tests/schnelltest.md`.
