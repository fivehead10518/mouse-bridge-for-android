# Mouse Bridge for Android - builds the distribution ZIP from source.
#   powershell -ExecutionPolicy Bypass -File build.ps1 [-ScrcpyDir <unpacked scrcpy-win64-v3.3.4>] [-OutDir <folder>]
# Without -ScrcpyDir the official scrcpy 3.3.4 release is downloaded from GitHub and its SHA-256 is verified.
# Output: <OutDir>\MouseBridgeForAndroid-<version>.zip (default OutDir: ..\publish; version from app\VERSION.txt)
# Needs only Windows with .NET Framework 4.8 (includes csc.exe) - no Visual Studio, no .NET SDK.
param(
  [string]$ScrcpyDir,
  [string]$OutDir = (Join-Path $PSScriptRoot '..\publish')
)
$ErrorActionPreference = 'Stop'
$src = $PSScriptRoot
$version = (Get-Content (Join-Path $src 'app\VERSION.txt') -Raw).Trim()
$work = Join-Path $env:TEMP "mbfa-build-$version"; if (Test-Path $work) { Remove-Item -Recurse -Force $work }
New-Item -ItemType Directory -Force $work | Out-Null

# Unmodified files from the official scrcpy package (licenses: THIRD-PARTY-NOTICES.txt, licenses\)
$scrcpyUrl = 'https://github.com/Genymobile/scrcpy/releases/download/v3.3.4/scrcpy-win64-v3.3.4.zip'
$scrcpySha = 'D8A155B7C180B7CA4CDADD40712B8750B63F3AAB48CB5B8A2A39AC2D0D4C5D38'
if (-not $ScrcpyDir) {
  $zipIn = Join-Path $work 'scrcpy.zip'
  Write-Host "Downloading $scrcpyUrl"
  $ProgressPreference = 'SilentlyContinue'
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  Invoke-WebRequest $scrcpyUrl -OutFile $zipIn -UseBasicParsing
  $sha = (Get-FileHash $zipIn -Algorithm SHA256).Hash
  if ($sha -ne $scrcpySha) { throw "scrcpy download has an unexpected SHA-256 ($sha)" }
  Expand-Archive $zipIn (Join-Path $work 'scrcpy')
  $ScrcpyDir = Join-Path $work 'scrcpy\scrcpy-win64-v3.3.4'
}
$thirdParty = 'scrcpy.exe', 'scrcpy-server', 'icon.png', 'adb.exe', 'AdbWinApi.dll', 'AdbWinUsbApi.dll', 'SDL2.dll',
              'avcodec-61.dll', 'avformat-61.dll', 'avutil-59.dll', 'swresample-5.dll', 'libusb-1.0.dll'
foreach ($f in $thirdParty) { if (-not (Test-Path (Join-Path $ScrcpyDir $f))) { throw "Missing $f in $ScrcpyDir" } }

# Assemble the package
$stageRoot = Join-Path $work 'stage'; $stage = Join-Path $stageRoot "MouseBridgeForAndroid-$version"; $app = Join-Path $stage 'app'
New-Item -ItemType Directory -Force $app | Out-Null
Copy-Item (Join-Path $src 'app\*') $app -Recurse
foreach ($f in $thirdParty) { Copy-Item (Join-Path $ScrcpyDir $f) $app }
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
