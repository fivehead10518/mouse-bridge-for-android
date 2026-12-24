# Schnelltest Mouse Bridge for Android (80/20, ~15 min) - siehe schnelltest.md. Prueft die installierte Fassung, aendert nichts an ihr.
. "$PSScriptRoot\harness.ps1"; . "$PSScriptRoot\harness2.ps1"; . "$PSScriptRoot\config.ps1"; . "$PSScriptRoot\entry.ps1"
$PROG = "$PSScriptRoot\progress.txt"
function P($t) { $t | Tee-Object -FilePath $PROG -Append }
function Phase($n, $what) { "#### $n $what $(Get-Date -f HH:mm:ss)" | Add-Content $PROG }
function Free { if ([TH]::Captured()) { [TH2]::ScanTap(0x38); Start-Sleep -m 300 } }
# Latenz-Ausreisser zaehlen nicht als Fehler (Entscheidung 27.11.2026), werden aber genannt
function Judge([string]$u) {
  if ($u -eq 'OK') { return , @($true, '') }
  $items = @(($u -replace '^FEHLER: ', '') -split '; ')
  $rest = @($items | ? { $_ -notmatch '^(Eintritt|Einfangen|Rueckkehr) \d+ ms$' })
  if ($rest.Count -eq 0) { return , @($true, "Latenz: $($items -join ', ')") }
  , @($false, ($rest -join '; '))
}
function WaitLog($mk, $pat, $ms) { $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.ElapsedMilliseconds -lt $ms) { $hit = (LogSince $mk) | ? { $_ -match $pat } | Select -First 1; if ($hit) { return $hit }; Start-Sleep -m 200 }; $null }
function LogTime($line) { if ($line -match '^(\d\d:\d\d:\d\d\.\d+)') { [datetime]::ParseExact($Matches[1], 'HH:mm:ss.fff', $null) } }
function PcYOf($m, $ty, $th) { $m.Y + [int][math]::Round([math]::Min(1.0, [math]::Max(0.0, $ty / ($th - 1.0))) * ($m.H - 1)) }   # 0.0/1.0: sonst rundet [math]::Max auf ganze Zahl
function MouseDev { $o = (Adb 'shell "getevent -pl 2>/dev/null"' | Out-String); foreach ($b in ($o -split 'add device \d+: ')) { if ($b -match 'name:\s+"scrcpy"' -and $b -match 'REL_X') { return ($b -split "`n")[0].Trim() } }; $null }
function PtrState { $o = (Adb 'shell "dumpsys SurfaceFlinger 2>/dev/null | grep -m1 -oE ''Sprite#[0-9]+ alpha=[0-9.e-]+''"' | Out-String); $sn = Snap
  [pscustomobject]@{ A = $(if ($o -match 'alpha=([0-9.e-]+)') { [double]$Matches[1] } else { -1 }); P = $(if ($sn) { "$($sn.X),$($sn.Y)" } else { '?' }) } }

"#### SCHNELLTEST $(Get-Date -f 'dd.MM. HH:mm:ss')" | Add-Content $PROG
Start-BridgeLog; $tStart = Get-Date; $mk0 = LogMark
$stay0 = ''; $stayErg = $null
try {   # finally am Dateiende setzt "Aktiv lassen" auch nach einem Abbruch zurueck
$stay0 = Start-StayOn
if ($stay0 -ne '0') { P "   ACHTUNG: stay_on beim Start '$stay0' statt 0 - evtl. Rest eines frueheren Laufs; das Tablet schlaeft damit im Dock nicht ein" }
$vol0 = $null; $o = Adb 'shell cmd media_session volume --stream 3 --get'; if ($o -match 'volume is (\d+)') { $vol0 = [int]$Matches[1] }   # am Ende wiederherstellen
$pw = (Adb 'shell "dumpsys battery | grep -cE ''(AC|USB|Wireless|Dock) powered: true''"' | Out-String).Trim()
P "== Schnelltest $(Set-Config 'K3')  (vorher stay_on=$stay0; Tablet am Netzteil: $(if ($pw -ne '0') { 'ja, wird wach gehalten' } else { 'NEIN - wach halten wirkt nicht, der Sperrbildschirm geht nach ~10 s aus; der Test weckt vor displayabhaengigen Schritten selbst' }))"
Set-Rotation 3; Wake; Start-Sleep 1
$LAPm = MonByDev $LAP; $EXTm = MonByDev $EXT

# ---------- Q1 Kern ----------
Phase 'Q1: Kern Eintritt und Rueckkehr' 'startet'
$dev = MouseDev
if ($dev) { Adb "shell `"rm -f /data/local/tmp/q_ge.txt; setsid nohup timeout 170 getevent -lt $dev > /data/local/tmp/q_ge.txt 2>&1 < /dev/null &`"" | Out-Null }
$n = 0; $bad = 0; $lat = @()
foreach ($c in @(@($LAPm, 'R', @(3, 0)), @($EXTm, 'L', @(3)))) {
  $m = $c[0]; $s = $c[1]; Lock-Side $m $s | Out-Null
  foreach ($R in $c[2]) {
    Set-Rotation $R; Wake; Start-Sleep -m 1500
    foreach ($Pp in @(@('P1', 0.0), @('P3', 0.5), @('P6', 1.0))) { foreach ($Vv in @(@('V2', 6), @('V4', 40))) {
      $u = Run-Entry 'Q' 'Q-1' 'K3' $m $s $R $Pp[0] $Pp[1] $Vv[0] $Vv[1] 'normal' 'Schnelltest'
      $j = Judge $u; $n++; if (-not $j[0]) { $bad++; P "      Q-1 $($m.Dev) $s R$R $($Pp[0]) $($Vv[0]): $($j[1])" } elseif ($j[1]) { $lat += $j[1] }
    } }
  }
}
Start-Sleep -m 300; $sn = Snap; $parked = $sn -and $sn.Y -ge 1595 -and $sn.X -ge 2550   # letzter Rand: extern links -> PC-Seite = rechte Tablet-Kante
$clicks = if ($dev) { [int](((Adb 'shell "grep -c BTN_MOUSE /data/local/tmp/q_ge.txt; pkill getevent"' | Out-String).Trim() -split '\s+')[0]) } else { -1 }
P (Out-Case 'Q' 'Q-1' "Kern: $n Eintritte (2 Raender, quer/hoch, oben/Mitte/unten, normal/Wurf)" ($bad -eq 0) "$($n - $bad)/$n richtig" $(if ($lat.Count) { "($($lat.Count)x Latenz-Hinweis)" }))
P (Out-Case 'Q' 'Q-1' 'keine Klicks aufs Tablet' ($clicks -eq 0) "$clicks Klick-Ereignisse in $n Eintritten")
P (Out-Case 'Q' 'Q-1' 'Tablet-Zeiger danach in der Ecke geparkt' $parked "$($sn.X),$($sn.Y)")
Phase 'Q1: Kern Eintritt und Rueckkehr' 'beendet'

# ---------- Q2 Erstes Festlegen, Sperre, Rand-Anzeige ----------
Phase 'Q2: Erstes Festlegen, Sperre, Rand-Anzeige' 'startet'
Set-Rotation 3; Wake; Start-Sleep 1
$rs = Reset-Side
Sleep-Tablet; Start-Sleep -m 1500; Wake; Start-Sleep -m 800   # frisches ~10-s-Fenster mit eingeschaltetem Display (ohne Netzteil)
$y = $LAPm.Y + [int]($LAPm.H * 0.5); $gx = $LAPm.R - 40; $gy = $y - 160
[TH]::SetCursorPos($LAPm.X + [int]($LAPm.W / 2), $y) | Out-Null; Start-Sleep -m 300
$base = [TH2]::Grab($gx, $gy, 40, 320)
[TH]::SetCursorPos($LAPm.R - 1, $y) | Out-Null; Start-Sleep -m 50; $t1 = [TH]::Push(1, 0, 2, 750); Start-Sleep -m 60
$mid = [TH2]::Grab($gx, $gy, 40, 320); [TH2]::Diff($base, $mid, 60); $pill = [TH2]::DiffCount; $capMid = [TH]::Captured()
Start-Sleep -m 900
P (Out-Case 'Q' 'Q-2' 'Rand-Anzeige beim ersten Festlegen' ($rs.Open -and $pill -gt 50 -and -not $capMid) "Seite nach Neuverbindung offen=$($rs.Open), $pill Pixel kurz vor dem Wechsel, eingefangen=$capMid")
$u = Run-Entry 'Q' 'Q-2' 'K3' $LAPm 'R' 3 'P3' 0.5 'V1' 2 'first' 'erstes Festlegen'; $j = Judge $u
P (Out-Case 'Q' 'Q-2' 'erstes Festlegen mit bewusster Geste' $j[0] $(if ($j[0]) { 'Wechsel nach Geste, Rueckkehr richtig' } else { $j[1] }) $j[1])
# Display aus = Seite offen: nach dem Einschalten darf ein kurzer Schubs nicht mehr wechseln. Danach Seite festlegen, die anderen
# Raender sind dann gesperrt. Ohne Netzteil geht
# der Sperrbildschirm ~10 s nach dem EINSCHALTEN aus (erneutes Wecken verlaengert nicht) -> frisches Fenster: aus und an.
Sleep-Tablet; Start-Sleep -m 1500; Wake; Start-Sleep -m 800
$t = Enter $LAPm 'R' 0.5 6 300; if ($t -ge 0) { Back 'R' | Out-Null }
P (Out-Case 'Q' 'Q-2' 'Display aus und wieder an: Seite ist offen' ($t -lt 0) "kurzer Schubs wechselt=$($t -ge 0) (Soll nein)")
Start-Sleep -m 1300; $tl = Enter $LAPm 'R' 0.5 6 2000; if ($tl -ge 0) { Back 'R' | Out-Null }
$blocked = @(); foreach ($c in @(@($LAPm, 'L'), @($EXTm, 'R'))) { $t = Enter $c[0] $c[1] 0.5 6 800; if ($t -ge 0) { $blocked += "$($c[0].Dev) $($c[1]) wechselte"; Back $c[1] | Out-Null } }
P (Out-Case 'Q' 'Q-2' 'andere Raender gesperrt' ($tl -ge 0 -and $blocked.Count -eq 0) $(if ($blocked) { $blocked -join ', ' } else { '2/2 gesperrt' }))
Phase 'Q2: Erstes Festlegen, Sperre, Rand-Anzeige' 'beendet'

# ---------- Q3 Display aus und Aufwecken ----------
Phase 'Q3: Display aus und Aufwecken' 'startet'
foreach ($c in @(@($LAPm, 'R', 'P2', 0.1, 'V1', 2), @($LAPm, 'R', 'P6', 1.0, 'V3', 15), @($EXTm, 'L', 'P3', 0.5, 'V1', 2))) {
  $u = Run-Entry 'Q' 'Q-3' 'K3' $c[0] $c[1] 3 $c[2] $c[3] $c[4] $c[5] 'dark' 'Aufwecken'; $j = Judge $u
  P (Out-Case 'Q' 'Q-3' "Aufwecken $($c[0].Dev) $($c[1]) $($c[2]) $($c[4]), Maus ruhig" $j[0] $(if ($j[0]) { 'Zeiger sofort richtig, ohne Nachschieben, Rueckkehr richtig' } else { $j[1] }) $j[1])
}
# Q3b: aufwecken und SOFORT weiterbewegen - der Fall, der frueher durchrutschte (Bewertung erst nach dem Einpendeln)
foreach ($c in @(@($LAPm, 'R', 0.5), @($LAPm, 'R', 0.15), @($EXTm, 'L', 0.5))) {
  $w = Run-WakeMove $c[0] $c[1] $c[2]
  P (Out-Case 'Q' 'Q-3b' "Aufwecken $($c[0].Dev) $($c[1]) $([int]($c[2]*100)) %, sofort weiterbewegt" $w[0] $w[1] $w[2])
}
$ok1 = Lock-Side $LAPm 'R'; Wake; Start-Sleep 1
$tOld = Enter $EXTm 'L' 0.5 6 800; if ($tOld -ge 0) { Back 'L' | Out-Null }
$tNew = Enter $LAPm 'R' 0.5 6 1500; if ($tNew -ge 0) { Back 'R' | Out-Null }
P (Out-Case 'Q' 'Q-3' 'neu festlegen an anderer Kante (Display aus)' ($ok1 -and $tOld -lt 0 -and $tNew -ge 0) "Geste an neuer Kante=$ok1, alte Kante wechselt=$($tOld -ge 0) (Soll nein), neue Kante wechselt=$($tNew -ge 0)")
Phase 'Q3: Display aus und Aufwecken' 'beendet'

# ---------- Q4 Tempo und Stress ----------
Phase 'Q4: Tempo und Stress' 'startet'
Wake; Start-Sleep 1; $hang = 0
foreach ($k in 1..5) { $e = Enter $LAPm 'R' (0.15 + 0.12 * $k); Start-Sleep -m 120; $r = [TH]::Return(-1, 0, 20, 3000); if ($r -lt 0) { $hang++; Free }; Start-Sleep -m 250 }
P (Out-Case 'Q' 'Q-4' 'schneller Rueckzug (20 Counts pro Ereignis)' ($hang -eq 0) "$(5 - $hang)/5 zurueck")
Wake; Start-Sleep -m 600   # 20 Runden bei eingeschaltetem Display (ohne Netzteil geht es sonst nach ~10 s aus)
$okc = 0; $sw = [Diagnostics.Stopwatch]::StartNew()
# 1,5 s pro Runde: geht das Display (ohne Netzteil nach ~10 s) aus, wird die Runde zur Aufweck-Geste (~0,9 s, bewusst)
for ($k = 0; $k -lt 20; $k++) { $t = Enter $LAPm 'R' (0.2 + 0.03 * $k) 10 1500; $r = [TH]::Return(-1, 0, 10, 4000); if ($t -ge 0 -and $r -ge 0) { $okc++ } else { Free }; Start-Sleep -m 150 }
P (Out-Case 'Q' 'Q-4' '20x hin und her' ($okc -eq 20) "$okc/20 in $([math]::Round($sw.Elapsed.TotalSeconds, 1)) s")
Phase 'Q4: Tempo und Stress' 'beendet'

# ---------- Q5 Drehung ----------
Phase 'Q5: Drehung' 'startet'
Set-Rotation 3; Wake; Start-Sleep -m 1500
$t = Enter $LAPm 'R' 0.3; Start-Sleep -m 300; Set-Rotation 0; Start-Sleep -m 1800; $sn = Snap
$okT = $t -ge 0 -and $sn -and $sn.R -eq 0 -and [math]::Abs($sn.X - 20) -le 6 -and [math]::Abs($sn.Y - 0.3 * 2559) -le 13
$r = Back 'R'; $pc = [TH]::ObsLast; $sy = if ($sn) { PcYOf $LAPm $sn.Y 2560 } else { -1 }
P (Out-Case 'Q' 'Q-5' 'Drehung quer->hoch waehrend des Besuchs' ($okT -and $r -ge 0 -and [math]::Abs($pc.Y - $sy) -le 9) "Tablet $($sn.X),$($sn.Y) R$($sn.R) (Soll 20,768 R0), PC-y $($pc.Y) (Soll $sy)")
Set-Rotation 1; Start-Sleep -m 300; $t = Enter $LAPm 'R' 0.3; Start-Sleep -m 1200; $sn = Snap
$okT = $t -ge 0 -and $sn -and $sn.R -eq 1 -and [math]::Abs($sn.X - 20) -le 6 -and [math]::Abs($sn.Y - 0.3 * 1599) -le 12
$r = Back 'R'; $pc = [TH]::ObsLast; $sy = if ($sn) { PcYOf $LAPm $sn.Y 1600 } else { -1 }
P (Out-Case 'Q' 'Q-5' 'Drehung kurz vor dem Rueberfahren' ($okT -and $r -ge 0 -and [math]::Abs($pc.Y - $sy) -le 9) "Tablet $($sn.X),$($sn.Y) R$($sn.R) (Soll 20,480 R1), PC-y $($pc.Y) (Soll $sy)")
Set-Rotation 3; Start-Sleep 1
Phase 'Q5: Drehung' 'beendet'

# ---------- Q6 Monitore ----------
Phase 'Q6: Monitore' 'startet'
$ds = "$env:windir\System32\DisplaySwitch.exe"
# externer Monitor faellt weg, waehrend die Maus (vom externen Rand aus) auf dem Tablet ist
Lock-Side $EXTm 'R' | Out-Null; Wake; Start-Sleep 1
$y = $EXTm.Y + [int](0.4 * ($EXTm.H - 1)); [TH]::SetCursorPos((EdgeX $EXTm 'R'), $y) | Out-Null; Start-Sleep -m 50; $t = [TH]::Push(1, 0, 6, 1500); Start-Sleep -m 300
& $ds '/internal'; Wait-Screens 1 | Out-Null; Start-Sleep 3
$still = [TH]::Captured(); $r = [TH]::Return(-1, 0, 6, 9000); [TH]::Observe(500); $pc = [TH]::ObsLast; $L2 = MonByDev $LAP
$sx = $L2.R - 9; $sy = $L2.Y + [int][math]::Round(0.4 * ($L2.H - 1))
P (Out-Case 'Q' 'Q-6' 'externer Monitor weg waehrend Besuch' ($t -ge 0 -and $still -and $r -ge 0 -and [math]::Abs($pc.X - $sx) -le 1 -and [math]::Abs($pc.Y - $sy) -le 12) "Maus blieb auf Tablet=$still, zurueck bei $($pc.X),$($pc.Y) (Soll $sx,$sy auf dem Laptop)")
Free
# Monitor kommt zurueck, waehrend die Maus (vom Laptop aus) auf dem Tablet ist
Lock-Side (MonByDev $LAP) 'R' | Out-Null; Wake; Start-Sleep 1; $m = MonByDev $LAP
[TH]::SetCursorPos((EdgeX $m 'R'), $m.Y + [int](0.6 * ($m.H - 1))) | Out-Null; Start-Sleep -m 50; $t = [TH]::Push(1, 0, 6, 1500); Start-Sleep -m 300
& $ds '/extend'; Wait-Screens 2 | Out-Null; Start-Sleep 3
$still = [TH]::Captured(); $r = [TH]::Return(-1, 0, 6, 9000); [TH]::Observe(500); $pc = [TH]::ObsLast; $L2 = MonByDev $LAP
$sx = $L2.R - 9; $sy = $L2.Y + [int][math]::Round(0.6 * ($L2.H - 1))
P (Out-Case 'Q' 'Q-6' 'externer Monitor kommt dazu waehrend Besuch' ($t -ge 0 -and $still -and $r -ge 0 -and [math]::Abs($pc.X - $sx) -le 1 -and [math]::Abs($pc.Y - $sy) -le 12) "Maus blieb auf Tablet=$still, zurueck bei $($pc.X),$($pc.Y) (Soll $sx,$sy)")
Free; $cfg = Set-Config 'K3'
# Anordnung aendern: Seite bleibt
Lock-Side $LAPm 'R' | Out-Null; $mk = LogMark; $cfg = Set-Config 'K4'; Start-Sleep 2; Wake; Start-Sleep 1
$opened = [bool]((LogSince $mk) -match 'noch offen'); $t = Enter (MonByDev $LAP) 'R' 0.5 6 1500; if ($t -ge 0) { Back 'R' | Out-Null }
P (Out-Case 'Q' 'Q-6' 'Anordnung geaendert (Monitor links)' (-not $opened -and $t -ge 0) "Seite offen geworden=$opened (Soll nein), Wechsel=$($t -ge 0)")
Free; $cfg = Set-Config 'K3'
# nur externer Monitor (Skalierung 150 % -> 100 %): Windows-Zeiger auf dem Tablet unsichtbar
$mk = LogMark; $cfg = Set-Config 'K2'; $rst = WaitLog $mk 'scrcpy wird neu gestartet' 8000; Start-Sleep 5
$E2 = @(Screens)[0]; Lock-Side $E2 'R' | Out-Null; Wake; Start-Sleep 1
$t = Enter $E2 'R' 0.5 6 1500; Start-Sleep -m 400; $px = [TH]::CursorPixels(); if ($t -ge 0) { Back 'R' | Out-Null }
P (Out-Case 'Q' 'Q-6' 'nur externer Monitor: Windows-Zeiger auf dem Tablet unsichtbar' ($t -ge 0 -and $px -le 0) "scrcpy-Neustart wegen Skalierung=$([bool]$rst), Zeigerpixel $px (Soll 0)")
Free; $cfg = Set-Config 'K3'; Start-Sleep 5
$LAPm = MonByDev $LAP; $EXTm = MonByDev $EXT
Phase 'Q6: Monitore' 'beendet'

# ---------- Q7 Netz ----------
Phase 'Q7: Netz' 'startet'
$sh = @'
cmd wifi set-wifi-enabled disabled
sleep $1
cmd wifi set-wifi-enabled enabled
i=0; while [ $i -lt 60 ]; do sleep 1; i=$((i+1)); ip -4 addr show wlan0 2>/dev/null | grep -q inet && break; done
sleep 3
settings put global adb_wifi_enabled 1
'@
$f = Join-Path $env:TEMP 'q_wifi.sh'; [IO.File]::WriteAllText($f, ($sh -replace "`r`n", "`n")); & $ADB -s (Ser) push $f /data/local/tmp/q_wifi.sh | Out-Null
Set-Rotation 3; Wake; Start-Sleep 1; Lock-Side $LAPm 'R' | Out-Null; Wake; Start-Sleep 1
$e = Enter $LAPm 'R' 0.5; Start-Sleep -m 300; $mk = LogMark; $t0 = Get-Date; $sw = [Diagnostics.Stopwatch]::StartNew()
# 6 s: das gesperrte Tablet bleibt ohne Netzteil nur ~10 s wach; schlaeft es, laeuft sein Zeitgeber nicht weiter und das
# WLAN kaeme erst Minuten spaeter zurueck (gemessen: 363 s statt 10 s) - das waere ein Messfehler, kein Bridge-Fehler
Adb "shell `"setsid nohup sh /data/local/tmp/q_wifi.sh 6 > /dev/null 2>&1 < /dev/null &`"" 3000 | Out-Null
while ([TH]::Captured() -and $sw.ElapsedMilliseconds -lt 6000) { Start-Sleep -m 5 }; $ms = $sw.ElapsedMilliseconds; [TH]::Observe(300); $pc = [TH]::ObsLast
$back = WaitLog $mk 'Verbunden mit' 60000; $tb = if ($back) { [int]((LogTime $back) - $t0).TotalSeconds } else { -1 }
Start-Sleep 3; Lock-Side $LAPm 'R' | Out-Null; Wake; Start-Sleep 1; $t = Enter $LAPm 'R' 0.5; if ($t -ge 0) { Back 'R' | Out-Null }
P (Out-Case 'Q' 'Q-7' 'Tablet-WLAN 6 s aus, Maus auf dem Tablet' ($e -ge 0 -and $ms -le 1600 -and [math]::Abs($pc.Y - 768) -le 12 -and $back -and $tb -le 30 -and $t -ge 0) "Maus frei nach $ms ms bei $($pc.X),$($pc.Y), wieder verbunden nach $tb s, Wechsel danach=$($t -ge 0)")
# Q7b: neuer Debugging-Port (wie nach jedem WLAN-Ausfall) zweimal kurz hintereinander - der zweite Fall traf frueher die
# "hoechstens 1x pro Minute"-Sperre der Portsuche (41 s). mDNS meldet den neuen Port nicht, gefunden wird er per Portsuche.
$res = @()
foreach ($k in 1..2) {
  Wake; Start-Sleep -m 300; $mk = LogMark
  Adb "shell `"setsid nohup sh -c 'settings put global adb_wifi_enabled 0; sleep 3; settings put global adb_wifi_enabled 1' > /dev/null 2>&1 < /dev/null &`"" 3000 | Out-Null
  $tOn = (Get-Date).AddSeconds(3)
  $bk = WaitLog $mk 'Verbunden mit' 90000
  $res += $(if ($bk) { [math]::Round(((LogTime $bk) - $tOn).TotalSeconds, 1) } else { -1 })
  Start-Sleep 3
}
P (Out-Case 'Q' 'Q-7b' 'neuer Debugging-Port, 2x kurz hintereinander' (@($res | ? { $_ -lt 0 -or $_ -gt 15 }).Count -eq 0) "wieder verbunden nach $($res -join ' s und ') s ab Wiedereinschalten (Soll je <= 15 s, -1 = gar nicht)")
# Q7c: Portsuche der installierten Fassung deterministisch (ohne Tablet): ob sie live langsam ist, haengt davon ab, ob mDNS
# den neuen Port gerade meldet - das schwankt mit dem WLAN. Hier wird die Logik direkt geprueft (siehe pruefe-portsuche.ps1).
$pc = powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$PSScriptRoot\pruefe-portsuche.ps1" -Script "$BD\MouseBridgeForAndroid.ps1" -Label 'installiert' 2>&1 | ? { $_ -is [string] -and $_ -match '^\[installiert\]' }
P (Out-Case 'Q' 'Q-7c' 'Portsuche: unerreichbares Tablet verbraucht keinen Suchlauf, schnelle Phase alle 10 s' ([bool]($pc -match 'Ergebnis: bestanden')) (($pc | ? { $_ -notmatch 'Ergebnis' }) -replace '^\[installiert\] ', ''))
$ssid = (netsh wlan show interfaces | Select-String '^\s+SSID\s+:\s+(.+)$' | Select-Object -First 1); $ssid = if ($ssid) { $ssid.Matches[0].Groups[1].Value.Trim() } else { $null }
if ($ssid) {
  $mk = LogMark; $t0 = Get-Date; netsh wlan disconnect | Out-Null
  $lost = WaitLog $mk 'Verbindung verloren' 4000; Start-Sleep 10; netsh wlan connect name="$ssid" | Out-Null
  $back = WaitLog $mk 'Verbunden mit' 60000; $tb = if ($back) { [int]((LogTime $back) - $t0).TotalSeconds } else { -1 }
  Start-Sleep 3; Lock-Side $LAPm 'R' | Out-Null; Wake; Start-Sleep 1; $t = Enter $LAPm 'R' 0.5; if ($t -ge 0) { Back 'R' | Out-Null }
  P (Out-Case 'Q' 'Q-7' 'PC-WLAN 10 s getrennt' ([bool]$lost -and $back -and $tb -le 35 -and $t -ge 0) "Ausfall erkannt=$([bool]$lost), wieder verbunden nach $tb s ab Trennen, Wechsel danach=$($t -ge 0)")
} else { P '  Q-7 PC-WLAN 10 s getrennt : UEBERSPRUNGEN - PC ist nicht per WLAN verbunden' }
Phase 'Q7: Netz' 'beendet'

# ---------- Q8 Robustheit und Tasten ----------
Phase 'Q8: Robustheit und Tasten' 'startet'
Wake; Start-Sleep 1; Lock-Side $LAPm 'R' | Out-Null; Wake; Start-Sleep 1
# adb-Server im Hintergrund beenden und SOFORT messen (der Befehl selbst kann einige Sekunden brauchen)
$e = Enter $LAPm 'R' 0.5; Start-Sleep -m 300; $mk = LogMark; $kp = Start-Process $ADB -ArgumentList 'kill-server' -NoNewWindow -PassThru; $sw = [Diagnostics.Stopwatch]::StartNew()
while ([TH]::Captured() -and $sw.ElapsedMilliseconds -lt 6000) { Start-Sleep -m 5 }; $ms = $sw.ElapsedMilliseconds
$back = WaitLog $mk 'Verbunden mit' 60000
P (Out-Case 'Q' 'Q-8' 'adb-Server beendet, Maus auf dem Tablet' ($e -ge 0 -and $ms -le 2000 -and $back) "Maus frei nach $ms ms, wieder verbunden=$([bool]$back)")
Free; Start-Sleep 3; Wake; Start-Sleep 1; Lock-Side $LAPm 'R' | Out-Null; Wake; Start-Sleep 1   # Seite festlegen (nach der Neuverbindung offen)
$s0 = PtrState; Get-Process scrcpy -ErrorAction SilentlyContinue | Stop-Process -Force
$amax = $s0.A; $moved = $false; $sw = [Diagnostics.Stopwatch]::StartNew()
while ($sw.ElapsedMilliseconds -lt 6000) { $s1 = PtrState; if ($s1.A -gt $amax) { $amax = $s1.A }; if ($s1.P -ne '?' -and $s1.P -ne $s0.P) { $moved = $true }; Start-Sleep -m 300 }
# erster Wechsel nach dem scrcpy-Neustart bei EINGESCHALTETEM Display (neues Mausgeraet): Zeiger sofort richtig?
$sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.ElapsedMilliseconds -lt 15000 -and [TH]::Scrcpy() -eq [IntPtr]::Zero) { Start-Sleep -m 300 }; Start-Sleep 2; Wake; Start-Sleep 1
$mk = LogMark; $t = Enter $LAPm 'R' 0.5; Start-Sleep -m 50; $sn = Snap; Start-Sleep -m 600; $l = LogSince $mk; if ($t -ge 0) { Back 'R' | Out-Null }
$posOk = $sn -and [math]::Abs($sn.X - 20) -le 4 -and [math]::Abs($sn.Y - 800) -le 8; $fx = @($l | ? { $_ -match 'nachgeschoben' }).Count
P (Out-Case 'Q' 'Q-8' 'scrcpy-Neustart: Tablet-Zeiger bleibt unsichtbar und still' (-not $moved -and $amax -le [math]::Max(0.1, $s0.A) -and $t -ge 0) "Deckkraft vorher $([math]::Round($s0.A,3)), hoechstens $([math]::Round($amax,3)); bewegt=$moved; Wechsel danach=$($t -ge 0)")
P (Out-Case 'Q' 'Q-8' 'erster Wechsel nach scrcpy-Neustart (Display an)' ($t -ge 0 -and $posOk -and $fx -eq 0) "Tablet sofort $(if ($sn) { "$($sn.X),$($sn.Y)" } else { '?' }) (Soll 20,800), nachgeschoben $fx")
Wake; Start-Sleep 1
$e = Enter $LAPm 'R' 0.5; Start-Sleep -m 300; [TH]::Move(60, 0); Start-Sleep -m 100; [TH2]::ScanTap(0x38); Start-Sleep -m 400
$free = -not [TH]::Captured(); $px = [TH]::CursorPixels()
P (Out-Case 'Q' 'Q-8' 'Alt-Notbremse' ($e -ge 0 -and $free -and $px -gt 0) "frei=$free, Windows-Zeiger sichtbar=$($px -gt 0)")
Free; Start-Sleep -m 300
$mk = LogMark; $e = Enter $LAPm 'R' 0.5; Start-Sleep -m 300; [TH]::Tap(0x5B); Start-Sleep -m 400; $stay = [TH]::Captured()
[TH]::Tap(0xAE); Start-Sleep -m 400; [TH]::Tap(0xAF); Start-Sleep -m 600; $l = LogSince $mk
if ([TH]::Captured()) { Back 'R' | Out-Null }
P (Out-Case 'Q' 'Q-8' 'Win-Taste und Lautstaerke aufs Tablet' ($e -ge 0 -and $stay -and ($l -match 'META_LEFT') -and ($l -match 'VOLUME_DOWN') -and ($l -match 'VOLUME_UP')) "Maus blieb nach Win auf dem Tablet=$stay, Log Meta=$([bool]($l -match 'META_LEFT')) leiser=$([bool]($l -match 'VOLUME_DOWN')) lauter=$([bool]($l -match 'VOLUME_UP'))")
Free
Phase 'Q8: Robustheit und Tasten' 'beendet'

# ---------- Q9 Zustand ----------
Phase 'Q9: Zustand' 'startet'
Start-Sleep 5
$bp = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | ? { $_.CommandLine -match 'MouseBridgeForAndroid\.ps1' }).Count
$sc = @(Get-Process scrcpy -ErrorAction SilentlyContinue).Count
$beat = (Adb 'shell "ps -A -o ARGS | grep -c [t]b_beat"' | Out-String).Trim()
$nd = (Adb 'shell "dumpsys notification --noredact 2>/dev/null | sed -n ''/Notification List:/,/Notification attention state:/p'' | grep -c ''pkg=android .*channel=DEVELOPER_IMPORTANT''"' | Out-String).Trim()
$all = @(LogSince $mk0); $errs = @($all | ? { $_ -match 'Fehler:|laesst sich nicht' })
P (Out-Case 'Q' 'Q-9' 'Zustand' ($bp -eq 1 -and $sc -eq 1 -and $beat -eq '1' -and $nd -eq '0' -and $errs.Count -eq 0) "Bridge $bp, scrcpy $sc, Herzschlag $beat, Debugging-Benachrichtigung sichtbar $nd (Soll 0), Fehlerzeilen im Log $($errs.Count)")
$el = @($all | % { if ($_ -match '-> Geraet .* in (\d+) ms \(eingefangen nach (\d+) ms\)') { [int]$Matches[1] } }) | Sort-Object
$rl = @($all | % { if ($_ -match '<- Windows in (\d+) ms') { [int]$Matches[1] } }) | Sort-Object
$kl = @($all | ? { $_ -match 'per Klick' }).Count; $ns = @($all | ? { $_ -match 'nachgeschoben' }).Count
if ($el.Count) { P "   Latenz: Eintritt Median $($el[[int]($el.Count/2)]) ms / max $($el[-1]) ms ($($el.Count) Eintritte), Rueckkehr Median $($rl[[int]($rl.Count/2)]) ms / max $($rl[-1]) ms; Einfangen per Klick: $kl; nachgeschoben: $ns" }
Phase 'Q9: Zustand' 'beendet'

# ---------- Ausgangszustand ----------
Phase 'Wiederherstellen' 'startet'
$stayErg = Restore-StayOn $stay0
Adb 'shell "settings put system user_rotation 3; settings put system accelerometer_rotation 1"' | Out-Null
$v = -1; if ($null -ne $vol0) { Adb "shell cmd media_session volume --stream 3 --set $vol0" | Out-Null; $o = Adb 'shell cmd media_session volume --stream 3 --get'; if ($o -match 'volume is (\d+)') { $v = [int]$Matches[1] } }
[TH]::SetCursorPos(1152, 768) | Out-Null
P "== Schnelltest fertig nach $([int]((Get-Date) - $tStart).TotalMinutes) min | $stayErg, Drehung automatisch, Lautstaerke $v (vorher $vol0)"
Phase 'Wiederherstellen' 'beendet'
"#### ALLES FERTIG $(Get-Date -f HH:mm:ss)" | Add-Content $PROG
} finally {
  if (-not $stayErg) { $stayErg = Restore-StayOn $stay0; P "== Schnelltest ABGEBROCHEN | $stayErg" }
  Stop-BridgeLog
}
