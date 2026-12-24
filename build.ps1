# Mouse Bridge for Android - builds the distribution ZIP from source.
#   powershell -ExecutionPolicy Bypass -File build.ps1 [-ScrcpyDir <unpacked scrcpy-win64-v5.0.1>]
#                                                     [-ScrcpyArm64Dir <unpacked scrcpy-winarm64-v5.0.1>]
#                                                     [-PlatformToolsDir <unpacked platform-tools 37.0.3>] [-OutDir <folder>]
# Without -ScrcpyDir / -ScrcpyArm64Dir the official scrcpy 5.0.1 releases (win64 and winarm64) are downloaded from
# GitHub, without -PlatformToolsDir the official Android SDK Platform-Tools 37.0.3 (adb) from Google; the SHA-256 of
# each download is verified.
# Output: <OutDir>\MouseBridgeForAndroid-<version>.zip (default OutDir: ..\publish; version from app\VERSION.txt)
# The package holds the x64 files in app\ and the ARM64 builds of the files that differ in app\arm64\; Setup.exe
# installs the ARM64 ones on Windows on ARM (native instead of emulated).
# Needs only Windows with .NET Framework 4.8 (includes csc.exe) - no Visual Studio, no .NET SDK.
param(
  [string]$ScrcpyDir,
  [string]$ScrcpyArm64Dir,
  [string]$PlatformToolsDir,
  [string]$OutDir = (Join-Path $PSScriptRoot '..\publish')
)
$ErrorActionPreference = 'Stop'
$src = $PSScriptRoot
$version = (Get-Content (Join-Path $src 'app\VERSION.txt') -Raw).Trim()
$work = Join-Path $env:TEMP "mbfa-build-$version"; if (Test-Path $work) { Remove-Item -Recurse -Force $work }
New-Item -ItemType Directory -Force $work | Out-Null

# Unmodified files from the official scrcpy packages (licenses: THIRD-PARTY-NOTICES.txt, licenses\)
$scrcpyVersion = '5.0.1'
$scrcpyPackages = @{
  win64    = 'B12A2C4EE8BE317422451FC7DCF8EE20A71B5EA7EF9AD73DDD825A25316227A5'
  winarm64 = '16C3FC2068DF64946F670E3504B4752073EBAE47A416A45B46E79A5AB19C689B'
}
function Get-Scrcpy([string]$flavor) {
  $name = "scrcpy-$flavor-v$scrcpyVersion"
  $url = "https://github.com/Genymobile/scrcpy/releases/download/v$scrcpyVersion/$name.zip"
  $zipIn = Join-Path $work "$name.zip"
  Write-Host "Downloading $url"
  $ProgressPreference = 'SilentlyContinue'
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  Invoke-WebRequest $url -OutFile $zipIn -UseBasicParsing
  $sha = (Get-FileHash $zipIn -Algorithm SHA256).Hash
  if ($sha -ne $scrcpyPackages[$flavor]) { throw "$name.zip has an unexpected SHA-256 ($sha)" }
  Expand-Archive $zipIn (Join-Path $work $flavor)
  return (Join-Path $work "$flavor\$name")
}
if (-not $ScrcpyDir) { $ScrcpyDir = Get-Scrcpy 'win64' }
if (-not $ScrcpyArm64Dir) { $ScrcpyArm64Dir = Get-Scrcpy 'winarm64' }

# adb: newer than the one in the scrcpy package - official Android SDK Platform-Tools from Google (SHA-256 verified)
$platformToolsVersion = '37.0.3'
$platformToolsSha = '89D108360A3BF2924D3BEA837239EDACCC22FD6FF5BEFD3787C4348A9FE4F09D'
function Get-PlatformTools {
  $url = "https://dl.google.com/android/repository/platform-tools_r$platformToolsVersion-win.zip"
  $zipIn = Join-Path $work "platform-tools_r$platformToolsVersion-win.zip"
  Write-Host "Downloading $url"
  $ProgressPreference = 'SilentlyContinue'
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  Invoke-WebRequest $url -OutFile $zipIn -UseBasicParsing
  $sha = (Get-FileHash $zipIn -Algorithm SHA256).Hash
  if ($sha -ne $platformToolsSha) { throw "platform-tools_r$platformToolsVersion-win.zip has an unexpected SHA-256 ($sha)" }
  Expand-Archive $zipIn (Join-Path $work 'platform-tools-zip')
  return (Join-Path $work 'platform-tools-zip\platform-tools')
}
if (-not $PlatformToolsDir) { $PlatformToolsDir = Get-PlatformTools }
$adbFiles = 'adb.exe', 'AdbWinApi.dll', 'AdbWinUsbApi.dll'
foreach ($f in $adbFiles) { if (-not (Test-Path (Join-Path $PlatformToolsDir $f))) { throw "Missing $f in $PlatformToolsDir" } }
# scrcpy.png: scrcpy loads it as window icon; disconnected.png: shown briefly when the connection is lost
$thirdParty = 'scrcpy.exe', 'scrcpy-server', 'scrcpy.png', 'disconnected.png',
              'SDL3.dll', 'avcodec-63.dll', 'avformat-63.dll', 'avutil-61.dll', 'swresample-7.dll', 'libusb-1.0.dll'
# Files that have a native ARM64 build (adb and the rest are identical in both packages)
$arm64Files = 'scrcpy.exe', 'SDL3.dll', 'avcodec-63.dll', 'avformat-63.dll', 'avutil-61.dll', 'swresample-7.dll', 'libusb-1.0.dll'
foreach ($f in $thirdParty) { if (-not (Test-Path (Join-Path $ScrcpyDir $f))) { throw "Missing $f in $ScrcpyDir" } }
foreach ($f in $arm64Files) { if (-not (Test-Path (Join-Path $ScrcpyArm64Dir $f))) { throw "Missing $f in $ScrcpyArm64Dir" } }

# Assemble the package
$stageRoot = Join-Path $work 'stage'; $stage = Join-Path $stageRoot "MouseBridgeForAndroid-$version"; $app = Join-Path $stage 'app'
New-Item -ItemType Directory -Force $app | Out-Null
Copy-Item (Join-Path $src 'app\*') $app -Recurse
Copy-Item (Join-Path $src 'shared\tunnel\Tunnel.cs'), (Join-Path $src 'shared\tunnel\tunnel.dex') $app
foreach ($f in $thirdParty) { Copy-Item (Join-Path $ScrcpyDir $f) $app }
foreach ($f in $adbFiles) { Copy-Item (Join-Path $PlatformToolsDir $f) $app }
New-Item -ItemType Directory -Force (Join-Path $app 'arm64') | Out-Null
foreach ($f in $arm64Files) { Copy-Item (Join-Path $ScrcpyArm64Dir $f) (Join-Path $app 'arm64') }
Copy-Item (Join-Path $src 'README.md'), (Join-Path $src 'THIRD-PARTY-NOTICES.txt'), (Join-Path $src 'LICENSE') $stage
Copy-Item (Join-Path $src 'licenses') $stage -Recurse
Copy-Item (Join-Path $src 'docs') $stage -Recurse            # pictures used by README.md

# Compile Setup.exe (also installed as Uninstall.exe)
$csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
& $csc /nologo /target:winexe /optimize+ "/out:$(Join-Path $stage 'Setup.exe')" "/win32icon:$(Join-Path $src 'app\icon.ico')" `
  "/win32manifest:$(Join-Path $src 'setup\Setup.manifest')" /r:System.Management.dll /r:System.Drawing.dll (Join-Path $src 'setup\Setup.cs')
if ($LASTEXITCODE -ne 0) { throw 'Setup.exe failed to compile' }

# ZIP with "/" separators (Compress-Archive in Windows PowerShell 5.1 writes "\" - not standard)
New-Item -ItemType Directory -Force $OutDir | Out-Null
$zip = Join-Path (Resolve-Path $OutDir) "MouseBridgeForAndroid-$version.zip"
if (Test-Path $zip) { Remove-Item $zip }
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$za = [IO.Compression.ZipFile]::Open($zip, [IO.Compression.ZipArchiveMode]::Create)
# Entry names are built from the folder names, not by cutting the temp path: on GitHub runners TEMP is a short
# 8.3 path (RUNNER~1) while listings return the long path, which shifted the names ("ge/MouseBridgeForAndroid-...").
function Add-Folder([string]$dir, [string]$prefix) {
  foreach ($f in Get-ChildItem -LiteralPath $dir -File) {
    [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($za, $f.FullName, $prefix + $f.Name, [IO.Compression.CompressionLevel]::Optimal)
  }
  foreach ($d in Get-ChildItem -LiteralPath $dir -Directory) { Add-Folder $d.FullName ($prefix + $d.Name + '/') }
}
try { Add-Folder $stageRoot '' } finally { $za.Dispose() }
Remove-Item -Recurse -Force $work
Write-Host "Done: $zip"
