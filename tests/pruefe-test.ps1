# Prueft die neuen Testfaelle selbst gegen die gerade laufende Bridge: je Runde einmal Q3b (aufwecken + sofort
# weiterbewegen) und einmal Q3 (aufwecken, Maus ruhig). -Label nennt die Fassung, -Runs die Anzahl Runden.
param([string]$Label, [int]$Runs = 3)
. "$PSScriptRoot\harness.ps1"; . "$PSScriptRoot\harness2.ps1"; . "$PSScriptRoot\config.ps1"; . "$PSScriptRoot\entry.ps1"
$Global:CSV = "$PSScriptRoot\pruefung.csv"
$LAPm = MonByDev $LAP
Set-Rotation 3; Wake; Start-Sleep 2
$p3b = 0; $p3 = 0
foreach ($k in 1..$Runs) {
  $w = Run-WakeMove $LAPm 'R' 0.5; if ($w[0]) { $p3b++ }
  "[$Label] Runde $k Q3b aufwecken + sofort weiterbewegen: $(if ($w[0]) { 'bestanden' } else { 'DURCHGEFALLEN' }) - $($w[1]) $($w[2])"
  $u = Run-Entry 'P' 'Q-3' 'K3' $LAPm 'R' 3 'P3' 0.5 'V1' 2 'dark' 'Pruefung'; if ($u -eq 'OK') { $p3++ }
  "[$Label] Runde $k Q3  aufwecken, Maus ruhig:           $(if ($u -eq 'OK') { 'bestanden' } else { 'DURCHGEFALLEN - ' + $u })"
}
"[$Label] Ergebnis: Q3b $p3b/$Runs bestanden, Q3 $p3/$Runs bestanden"
Adb 'shell "settings put system accelerometer_rotation 1"' | Out-Null
