param([int]$OffSec = 10, [int]$MaxWaitSec = 300)
# Messung (aendert nichts an der Bridge, schaltet "Debugging ueber WLAN" NICHT von sich aus wieder ein):
# Tablet-WLAN OffSec Sekunden aus, danach protokolliert ein Skript auf dem Tablet jede Sekunde IP, Debugging-Schalter
# und -Port; parallel wird das Bridge-Protokoll ausgewertet. Zeiten relativ zum Ausschalten.
$BD = Join-Path $env:LOCALAPPDATA 'Programs\MouseBridgeForAndroid'; $DD = Join-Path $env:LOCALAPPDATA 'MouseBridgeForAndroid'
$adb = "$BD\adb.exe"; $log = "$DD\MouseBridgeForAndroid.log"; $ser = (Get-Content "$DD\last-address.txt").Trim()
$sh = @"
up() { cut -d' ' -f1 /proc/uptime; }
echo "OFF `$(up)" > /data/local/tmp/amb_net.log
cmd wifi set-wifi-enabled disabled
sleep $OffSec
cmd wifi set-wifi-enabled enabled
echo "ON `$(up)" >> /data/local/tmp/amb_net.log
i=0; while [ `$i -lt $MaxWaitSec ]; do
  echo "S `$(up) ip=`$(ip -4 addr show wlan0 2>/dev/null | grep -oE 'inet [0-9.]+' | cut -d' ' -f2) adbwifi=`$(settings get global adb_wifi_enabled) port=`$(getprop service.adb.tls.port)" >> /data/local/tmp/amb_net.log
  sleep 1; i=`$((i+1))
done
"@
$f = Join-Path $env:TEMP 'amb_net.sh'; [IO.File]::WriteAllText($f, ($sh -replace "`r`n", "`n"))
& $adb -s $ser push $f /data/local/tmp/amb_net.sh | Out-Null
$before = (& $adb -s $ser shell "echo ip=`$(ip -4 addr show wlan0 | grep -oE 'inet [0-9.]+' | cut -d' ' -f2) adbwifi=`$(settings get global adb_wifi_enabled) port=`$(getprop service.adb.tls.port)") -join ''
"Vorher: Adresse der Bridge $($ser -replace '\d+\.\d+\.\d+\.(\d+)', 'x.x.x.$1'), Tablet $($before -replace '\d+\.\d+\.\d+\.(\d+)', 'x.x.x.$1')"
New-Item -ItemType File -Force "$DD\log.on" | Out-Null; if (-not (Test-Path $log)) { New-Item -ItemType File $log | Out-Null }   # Bridge-Protokoll nur fuer die Messung
$n0 = (Get-Content $log).Count
& $adb -s $ser shell "setsid nohup sh /data/local/tmp/amb_net.sh > /dev/null 2>&1 < /dev/null &" | Out-Null
$t0 = Get-Date
# warten, bis die Bridge wieder verbunden ist (oder MaxWaitSec)
$back = $null; $sw = [Diagnostics.Stopwatch]::StartNew()
while ($sw.Elapsed.TotalSeconds -lt ($OffSec + $MaxWaitSec)) {
  $back = Get-Content $log | Select-Object -Skip $n0 | Where-Object { $_ -match 'Verbunden mit' } | Select-Object -First 1
  if ($back) { break }; Start-Sleep 1
}
function Rel($line) { if ($line -match '^(\d\d:\d\d:\d\d\.\d+)') { $t = [datetime]::ParseExact($Matches[1], 'HH:mm:ss.fff', $null); $d = $t - $t0.Date.Add($t0.TimeOfDay); "{0,6:F1} s" -f (($t.TimeOfDay - $t0.TimeOfDay).TotalSeconds) } }
"--- Bridge (Zeit ab Ausschalten):"
Get-Content $log | Select-Object -Skip $n0 | Where-Object { $_ -match 'Verbindung verloren|nicht gefunden|Verbunden mit' } | ForEach-Object { "  $(Rel $_)  " + (($_ -replace '^\S+\s+', '') -replace '\d+\.\d+\.\d+\.(\d+):(\d+)', 'x.x.x.$1:$2') }
Remove-Item "$DD\log.on" -Force -ErrorAction SilentlyContinue
if (-not $back) { "  NICHT wieder verbunden innerhalb von $($OffSec + $MaxWaitSec) s" }
Start-Sleep 2
$dev = & $adb -s ((Get-Content "$DD\last-address.txt").Trim()) shell "cat /data/local/tmp/amb_net.log; rm -f /data/local/tmp/amb_net.log /data/local/tmp/amb_net.sh; pkill -f amb_net.sh" 2>&1
if (-not ($dev -match '^OFF')) { "--- Tablet-Protokoll nicht lesbar (keine Verbindung): $($dev | Select-Object -First 2)"; return }
$off = [double](($dev | Where-Object { $_ -like 'OFF *' }) -split ' ')[1]
"--- Tablet (Zeit ab Ausschalten, nur Aenderungen):"
$last = ''
foreach ($l in $dev) {
  $p = $l -split ' ', 3; $rel = "{0,6:F1} s" -f ([double]$p[1] - $off)
  if ($p[0] -eq 'ON') { "  $rel  WLAN wieder eingeschaltet" }
  elseif ($p[0] -eq 'S') { $st = $p[2] -replace '\d+\.\d+\.\d+\.(\d+)', 'x.x.x.$1'; if ($st -ne $last) { "  $rel  $st"; $last = $st } }
}
