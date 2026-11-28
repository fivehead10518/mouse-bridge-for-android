# Prueft den neuen Fall Q7b allein gegen die gerade laufende Bridge (-Label nennt die Fassung)
param([string]$Label)
. "$PSScriptRoot\harness.ps1"; . "$PSScriptRoot\harness2.ps1"; . "$PSScriptRoot\config.ps1"; . "$PSScriptRoot\entry.ps1"
$Global:CSV = "$PSScriptRoot\pruefung.csv"
function WaitLog($mk, $pat, $ms) { $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.ElapsedMilliseconds -lt $ms) { $hit = (LogSince $mk) | ? { $_ -match $pat } | Select -First 1; if ($hit) { return $hit }; Start-Sleep -m 200 }; $null }
function LogTime($line) { if ($line -match '^(\d\d:\d\d:\d\d\.\d+)') { [datetime]::ParseExact($Matches[1], 'HH:mm:ss.fff', $null) } }
$res = @()
foreach ($k in 1..2) {
  Wake; Start-Sleep -m 300; $mk = LogMark
  Adb "shell `"setsid nohup sh -c 'settings put global adb_wifi_enabled 0; sleep 3; settings put global adb_wifi_enabled 1' > /dev/null 2>&1 < /dev/null &`"" 3000 | Out-Null
  $tOn = (Get-Date).AddSeconds(3)
  $bk = WaitLog $mk 'Verbunden mit' 90000
  $res += $(if ($bk) { [math]::Round(((LogTime $bk) - $tOn).TotalSeconds, 1) } else { -1 })
  Start-Sleep 3
}
$ok = @($res | ? { $_ -lt 0 -or $_ -gt 15 }).Count -eq 0
"[$Label] Q7b neuer Debugging-Port 2x: $(if ($ok) { 'bestanden' } else { 'DURCHGEFALLEN' }) - wieder verbunden nach $($res -join ' s und ') s"
