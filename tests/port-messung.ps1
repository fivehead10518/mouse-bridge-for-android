param([int]$OffSec = 3, [int]$MaxWaitSec = 120)
# Messung (aendert nichts an der Bridge): Tablet wecken, "Debugging ueber WLAN" OffSec Sekunden aus und wieder an
# (neuer Port wie nach einem WLAN-Ausfall). Gemessen ab dem Wiedereinschalten: wann zeigt mDNS den neuen Port, wann ist
# die Bridge wieder verbunden. Alles innerhalb der ~10 s, die das gesperrte Tablet ohne Netzteil wach bleibt.
$BD = Join-Path $env:LOCALAPPDATA 'Programs\MouseBridgeForAndroid'; $DD = Join-Path $env:LOCALAPPDATA 'MouseBridgeForAndroid'
$adb = "$BD\adb.exe"; $log = "$DD\MouseBridgeForAndroid.log"; $ser = (Get-Content "$DD\last-address.txt").Trim()
$serial = (& $adb -s $ser shell getprop ro.serialno).Trim()
$oldPort = ($ser -split ':')[1]
& $adb -s $ser shell "input keyevent KEYCODE_WAKEUP" | Out-Null; Start-Sleep -Milliseconds 300
New-Item -ItemType File -Force "$DD\log.on" | Out-Null; if (-not (Test-Path $log)) { New-Item -ItemType File $log | Out-Null }   # Bridge-Protokoll nur fuer die Messung
$n0 = (Get-Content $log).Count
& $adb -s $ser shell "setsid nohup sh -c 'settings put global adb_wifi_enabled 0; sleep $OffSec; settings put global adb_wifi_enabled 1' > /dev/null 2>&1 < /dev/null &" | Out-Null
$t0 = Get-Date; $tOn = $t0.AddSeconds($OffSec)
$mdnsAt = $null; $newPort = $null; $back = $null
while (((Get-Date) - $t0).TotalSeconds -lt ($OffSec + $MaxWaitSec)) {
  if (-not $mdnsAt) {
    $m = (& $adb mdns services 2>&1) -join "`n"
    foreach ($l in ($m -split "`n")) { if ($l -match "adb-$serial" -and $l -match '_adb-tls-connect' -and $l -match ':(\d+)') { if ($Matches[1] -ne $oldPort) { $mdnsAt = Get-Date; $newPort = $Matches[1] } } }
  }
  $back = Get-Content $log | Select-Object -Skip $n0 | Where-Object { $_ -match 'Verbunden mit' } | Select-Object -First 1
  if ($back -and $mdnsAt) { break }
  if ($back -and ((Get-Date) - $t0).TotalSeconds -gt $OffSec + 20) { break }
  Start-Sleep -Milliseconds 500
}
function Rel($line) { if ($line -match '^(\d\d:\d\d:\d\d\.\d+)') { "{0,6:F1} s" -f (([datetime]::ParseExact($Matches[1], 'HH:mm:ss.fff', $null)).TimeOfDay - $tOn.TimeOfDay).TotalSeconds } }
"Debugging aus $OffSec s, alter Port $oldPort (Zeiten ab Wiedereinschalten):"
Get-Content $log | Select-Object -Skip $n0 | Where-Object { $_ -match 'Verbindung verloren|nicht gefunden|Verbunden mit' } | ForEach-Object { "  $(Rel $_)  " + (($_ -replace '^\S+\s+', '') -replace '\d+\.\d+\.\d+\.(\d+):(\d+)', 'x.x.x.$1:$2') }
if ($mdnsAt) { "  {0,6:F1} s  mDNS zeigt den neuen Port {1}" -f ($mdnsAt - $tOn).TotalSeconds, $newPort } else { "  mDNS zeigte keinen neuen Port" }
Remove-Item "$DD\log.on" -Force -ErrorAction SilentlyContinue
if (-not $back) { "  NICHT wieder verbunden innerhalb von $($OffSec + $MaxWaitSec) s" }
