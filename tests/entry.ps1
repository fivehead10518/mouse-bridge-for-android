# Gemeinsamer Lauf: an Kante s von Monitor m auf Hoehe frac eintreten, messen, zurueck.
# Mode: normal (Seite fest, Display an) | dark (Display aus, bewusste Geste) | first (Seite offen, bewusste Geste)
$Global:BATT = (Get-CimInstance Win32_Battery).BatteryStatus
$Global:CSV = "$PSScriptRoot\ergebnisse.csv"
function Reset-Side {   # Neuverbindung erzwingen -> Seite offen
  Sleep-Tablet; Start-Sleep -m 1500; Wake; Start-Sleep -m 800   # Display aus loest die Seite; ein kurzer Abbruch allein nicht mehr
  $mk = LogMark; & $ADB disconnect (Ser) | Out-Null
  $sw = [Diagnostics.Stopwatch]::StartNew()
  # auf Neuverbindung UND gestartetes scrcpy warten (die Zeile "Vordergrund ... zurueckgegeben" kommt nicht immer -
  # dann wartete der Test frueher volle 30 s, und ohne Netzteil war das Display danach wieder aus)
  while ($sw.ElapsedMilliseconds -lt 30000) { Start-Sleep -m 300; $l = LogSince $mk; if (($l -match 'noch offen') -and ($l -match 'scrcpy: .*pushed|scrcpy-Fenster')) { break } }
  Start-Sleep 2; [pscustomobject]@{ Ms = $sw.ElapsedMilliseconds; Open = [bool]((LogSince $mk) -match 'noch offen') }
}
function Run-Entry([string]$Block, [string]$Case, $K, $m, $s, $R, [string]$P, [double]$frac, [string]$V, [int]$vc, [string]$Mode, [string]$Extra = '') {
  $y = $m.Y + [int][math]::Round($frac * ($m.H - 1)); $ex = EdgeX $m $s; $dir = PushDir $s; $s2 = $null
  $row = [ordered]@{ Zeit = (Get-Date -f 'HH:mm:ss'); Block = $Block; Fall = $Case; K = $K; Monitor = $m.Dev; Kante = $s; P = $P; V = $V; R = $R; Modus = $Mode; Netz = $BATT
    Gewechselt = $false; tGeste = $null; ELat = $null; Cap = $null; RLat = $null; Wach = $null; TabX = $null; TabY = $null; SollTabX = $null; SollTabY = $null; Spaeter = ''
    PcX = $null; PcY = $null; SollPcX = $null; SollPcY = $null; CursorAufTablet = $null; CursorDanach = $null; Doppelwechsel = $null; FokusOk = $null; LogFehler = ''; Urteil = ''; Hinweis = $Extra }
  if ($Mode -eq 'dark') { Sleep-Tablet; Start-Sleep -m 4500; if ((ScreenState) -ne '1') { $row.Hinweis += 'Display war nicht aus; ' } }
  $mk = LogMark
  if ($V -eq 'V4') { [TH]::SetCursorPos($ex - 400 * $dir, $y) | Out-Null; Start-Sleep -m 50; $t = [TH]::Throw($dir, 0, $vc, 3000) }
  else { [TH]::SetCursorPos($ex, $y) | Out-Null; Start-Sleep -m 50; $t = [TH]::Push($dir, 0, $vc, 3000) }
  $fails = @(); $row.Gewechselt = $t -ge 0; if ($t -ge 0) { $row.tGeste = [math]::Round($t) }
  $ts = TabletSize $R
  if ($t -lt 0) { $fails += 'kein Wechsel' }
  else {
    if ($Mode -in 'dark','first') { if ($t -lt 690) { $fails += "Geste zu kurz ($([math]::Round($t)) ms)" }; if ($t -gt $(if ($Mode -eq 'dark') { 1000 } else { 900 })) { $fails += "Wechsel erst nach $([math]::Round($t)) ms" } }
    Start-Sleep -m 50; $row.CursorAufTablet = [TH]::CursorPixels()   # direkt beim Einfangen ist der Pfeil 0-3 ms noch da (scrcpy schaltet um) - wie Block A erst danach messen
    $sn = Snap; $sx = if ($s -eq 'L') { $ts[0] - 1 - 20.4 } else { 20.4 }; $sy = $frac * ($ts[1] - 1)
    $row.SollTabX = [math]::Round($sx); $row.SollTabY = [math]::Round($sy)
    $xtol = 4 + $(if ($V -in 'V3','V4') { $vc * 2.04 } else { 0 }); $ytol = [math]::Max(8, 0.005 * $ts[1])
    if ($sn) { $row.TabX = $sn.X; $row.TabY = $sn.Y
      if ($sn.R -ne $R) { $fails += "Drehung $($sn.R) statt $R" }
      $offNow = [math]::Abs($sn.X - $sx) -gt $xtol -or [math]::Abs($sn.Y - $sy) -gt $ytol
      # Auch nach dem Aufwecken zaehlt die SOFORT-Position (gemessen, bevor die Bridge nachschieben koennte: das braucht
      # >= 100 ms Ruhe und zwei gleiche Abfragen). Frueher wurde hier nur die Position nach dem Einpendeln bewertet -
      # dadurch blieb der Fehler "Zeiger nach dem Aufwecken in der Mitte / auf der falschen Seite" unentdeckt.
      if ($offNow) { $fails += "Tablet sofort $($sn.X),$($sn.Y) (Soll $([math]::Round($sx)),$([math]::Round($sy)))" } }
    else { $fails += 'keine Tablet-Position' }
    if ($Mode -eq 'dark') {   # Nachziehen: spaeter nochmal pruefen
      foreach ($w in 400, 800) { Start-Sleep -m $w; $s2 = Snap; if ($s2) { $row.Spaeter += "$($s2.X),$($s2.Y) " } }
      # eingependelt (~1,2 s nach dem Eintritt) muss der Zeiger stimmen
      if ($s2 -and ([math]::Abs($s2.X - $sx) -gt $xtol -or [math]::Abs($s2.Y - $sy) -gt $ytol)) { $fails += "Tablet eingependelt $($s2.X),$($s2.Y) (Soll $([math]::Round($sx)),$([math]::Round($sy)))" }
    } else { Start-Sleep -m 200 }
    if ($row.CursorAufTablet -gt 0) { $fails += "Windows-Zeiger sichtbar ($($row.CursorAufTablet) px)" }
    $n = [TH]::Return(-$dir, 0, 6, 8000)
    if ($n -lt 0) { $fails += 'keine Rueckkehr'; [TH]::SetCursorPos($m.X + [int]($m.W/2), $m.Y + [int]($m.H/2)) | Out-Null }
    [TH]::Observe(600); $pc = [TH]::ObsLast; $row.PcX = $pc.X; $row.PcY = $pc.Y
    $row.SollPcX = if ($s -eq 'L') { $m.X + 8 } else { $m.R - 9 }
    $snLast = if ($s2) { $s2 } else { $sn }   # Rueckkehrhoehe gegen die letzte gesehene Tablet-Position pruefen (nach dem Nachziehen)
    $tf = if ($snLast) { [double]$snLast.Y / ($ts[1] - 1) } else { $frac }
    $row.SollPcY = $m.Y + [int][math]::Round([math]::Min(1.0, [math]::Max(0.0, $tf)) * ($m.H - 1))
    if ([math]::Abs($pc.X - $row.SollPcX) -gt 1) { $fails += "PC-x $($pc.X) (Soll $($row.SollPcX))" }
    if ([math]::Abs($pc.Y - $row.SollPcY) -gt [math]::Max(4, 0.006 * $m.H)) { $fails += "PC-y $($pc.Y) (Soll $($row.SollPcY))" }
    $row.Doppelwechsel = [TH]::ObsReentry; if ([TH]::ObsReentry) { $fails += 'Doppelwechsel' }
    $row.CursorDanach = [TH]::CursorPixels(); if ($row.CursorDanach -le 0) { $fails += 'Windows-Zeiger danach unsichtbar' }
    $row.FokusOk = [TH]::GetForegroundWindow() -ne [TH]::Scrcpy(); if (-not $row.FokusOk) { $fails += 'scrcpy im Vordergrund' }
  }
  Start-Sleep -m 50
  $ll = LogSince $mk; $lg = ParseLog $ll
  $row.ELat = $lg.ELat; $row.Cap = $lg.Cap; $row.RLat = $lg.RLat; $row.LogFehler = $lg.Err
  $wk = $ll | Select-String 'Display an nach (\d+) ms' | Select-Object -Last 1; if ($wk) { $row.Wach = [int]$wk.Matches[0].Groups[1].Value }
  if ($t -ge 0) {
    if ($null -eq $lg.ELat) { $fails += 'kein Eintritt im Log' } elseif ($lg.ELat -gt 30) { $fails += "Eintritt $($lg.ELat) ms" }
    # Nachschieben nach dem Aufwecken heisst: die Positionierung war falsch (nur die Korrektur hat es gerettet)
    if ($lg.Fixes -gt 0) { if ($Mode -eq 'dark') { $fails += "Bridge musste $($lg.Fixes)x nachschieben" } else { $row.Hinweis += "nachgeschoben $($lg.Fixes)x; " } }
    if ($lg.Cap -gt 25) { $fails += "Einfangen $($lg.Cap) ms" }
    if ($lg.RLat -gt 30) { $fails += "Rueckkehr $($lg.RLat) ms" }
    if ($lg.Entries -gt 1) { $fails += "$($lg.Entries) Eintritte" }
    if ($Mode -eq 'dark' -and $null -eq $row.Wach) { $fails += 'kein Aufwecken im Log' }
  }
  if ($lg.Err) { $fails += 'Log: ' + $lg.Err }
  $row.Urteil = if ($fails.Count) { 'FEHLER: ' + ($fails -join '; ') } else { 'OK' }
  Out-Result ([pscustomobject]$row)
  $row.Urteil
}
# Aufwecken und SOFORT weiterbewegen (wie ein Mensch, ohne Pause): Display aus -> bewusste Geste -> direkt danach
# gleichmaessig ins Tablet hinein und nach unten bewegen. Waehrend der Bewegung kann die Bridge nicht nachschieben -
# gemessen wird also, ob der Zeiger von Anfang an stimmt. Jede Messung muss dort liegen, wo Eintrittspunkt plus die bis
# dahin gesendete Bewegung hinfuehren (Spanne zwischen Beginn und Ende der Abfrage + Toleranz).
function Run-WakeMove($m, $s, [double]$frac, [string]$Case = 'Q-3b') {
  $hint = ''; Sleep-Tablet; Start-Sleep -m 4500; if ((ScreenState) -ne '1') { $hint += 'Display war nicht aus; ' }
  $gain = 490.0 / 240; $ini = Join-Path $env:APPDATA 'MouseBridgeForAndroid\settings.ini'
  $gl = (Get-Content $ini -ErrorAction SilentlyContinue | ? { $_ -match '^Gain=([0-9.]+)$' }); if ($gl -match '=([0-9.]+)') { $gain = [double]$Matches[1] }
  $y = $m.Y + [int][math]::Round($frac * ($m.H - 1)); $ex = EdgeX $m $s; $dir = PushDir $s; $ts = TabletSize 3
  $sx0 = if ($s -eq 'L') { $ts[0] - 1 - 20.4 } else { 20.4 }; $sy0 = $frac * ($ts[1] - 1)
  $mk = LogMark; [TH]::SetCursorPos($ex, $y) | Out-Null; Start-Sleep -m 50
  $t = [TH]::Push($dir, 0, 2, 3000)
  if ($t -lt 0) { return , @($false, 'kein Wechsel', $hint) }
  [TH]::MoveAsync(3 * $dir, 2, 110, 10)              # ~1,5 s, insgesamt 330 x 220 Counts ins Tablet hinein / nach unten
  function ExpX($c) { [math]::Min($ts[0] - 1, [math]::Max(0, $sx0 + $c * $gain)) }
  function ExpY($c) { [math]::Min($ts[1] - 1, [math]::Max(0, $sy0 + $c * $gain)) }
  # Toleranz: 25 px plus 5 % des zurueckgelegten Wegs - viele kleine Schritte (3/2 Counts) bewegen den Zeiger gemessen
  # ~4 % weniger weit als die grossen Schritte, mit denen der Faktor eingemessen wurde. Der gesuchte Fehler (Zeiger nach
  # dem Aufwecken gedreht positioniert) liegt dagegen 900+ px daneben.
  $bad = @(); $n = 0; $last = $null
  function Tol($cx, $cy) { 25 + 0.05 * $gain * [math]::Sqrt($cx * $cx + $cy * $cy) }
  while ([TH]::Moving) {
    $c0x = [TH]::SentX; $c0y = [TH]::SentY; $sn = Snap; $c1x = [TH]::SentX; $c1y = [TH]::SentY
    if (-not $sn -or -not [TH]::Moving) { continue }
    $n++; $last = $sn; $tol = Tol $c1x $c1y
    $loX = [math]::Min((ExpX $c0x), (ExpX $c1x)) - $tol; $hiX = [math]::Max((ExpX $c0x), (ExpX $c1x)) + $tol
    $loY = [math]::Min((ExpY $c0y), (ExpY $c1y)) - $tol; $hiY = [math]::Max((ExpY $c0y), (ExpY $c1y)) + $tol
    if ($sn.X -lt $loX -or $sn.X -gt $hiX -or $sn.Y -lt $loY -or $sn.Y -gt $hiY) { $bad += "$($sn.X),$($sn.Y) statt $([math]::Round(($loX+$hiX)/2)),$([math]::Round(($loY+$hiY)/2))" }
  }
  Start-Sleep -m 40; $end = Snap                      # direkt nach dem Ende der Bewegung, bevor nachgeschoben werden koennte
  $eX = ExpX ([TH]::SentX); $eY = ExpY ([TH]::SentY)
  $tEnd = Tol ([TH]::SentX) ([TH]::SentY)
  $endOk = $end -and [math]::Abs($end.X - $eX) -le $tEnd -and [math]::Abs($end.Y - $eY) -le $tEnd
  $r = [TH]::Return(-$dir, 0, 6, 9000); [TH]::Observe(500); $pc = [TH]::ObsLast
  $sollY = $m.Y + [int][math]::Round([math]::Min(1.0, [math]::Max(0.0, $(if ($end) { $end.Y } else { $eY }) / ($ts[1] - 1.0))) * ($m.H - 1))
  $pcOk = $r -ge 0 -and [math]::Abs($pc.Y - $sollY) -le [math]::Max(4, 0.006 * $m.H)
  $lg = ParseLog (LogSince $mk)
  $fails = @()
  if ($n -lt 3) { $fails += "nur $n Messungen waehrend der Bewegung" }
  if ($bad.Count) { $fails += "Zeiger falsch waehrend der Bewegung: $($bad -join ' | ')" }
  if (-not $endOk) { $fails += "am Ende $(if ($end) { "$($end.X),$($end.Y)" } else { '?' }) statt $([math]::Round($eX)),$([math]::Round($eY))" }
  if (-not $pcOk) { $fails += "Rueckkehr PC-y $($pc.Y) (Soll $sollY)" }
  if ($lg.Fixes -gt 0) { $fails += "Bridge musste $($lg.Fixes)x nachschieben" }
  $txt = if ($fails.Count) { $fails -join '; ' } else { "$n Messungen waehrend der Bewegung alle richtig, Ende $($end.X),$($end.Y) (Soll $([math]::Round($eX)),$([math]::Round($eY))), PC-y $($pc.Y) (Soll $sollY)" }
  , @(($fails.Count -eq 0), $txt, $hint)
}
# Einzelergebnis fuer Sonderfaelle (B, D, E, F ...)
function Out-Case([string]$Block, [string]$Case, [string]$What, [bool]$Ok, [string]$Measured, [string]$Note = '') {
  $row = [ordered]@{ Zeit = (Get-Date -f 'HH:mm:ss'); Block = $Block; Fall = $Case; K = ''; Monitor = ''; Kante = ''; P = ''; V = ''; R = ''; Modus = $What; Netz = $BATT
    Gewechselt = ''; tGeste = ''; ELat = ''; Cap = ''; RLat = ''; Wach = ''; TabX = ''; TabY = ''; SollTabX = ''; SollTabY = ''; Spaeter = ''
    PcX = ''; PcY = ''; SollPcX = ''; SollPcY = ''; CursorAufTablet = ''; CursorDanach = ''; Doppelwechsel = ''; FokusOk = ''; LogFehler = ''; Urteil = $(if ($Ok) { 'OK' } else { 'FEHLER' }); Hinweis = "$Measured $Note".Trim() }
  Out-Result ([pscustomobject]$row)
  "  $Case $What : $(if ($Ok) { 'OK' } else { 'FEHLER' }) - $Measured $Note"
}

function TabMove($dx, $dy) {   # echte Bewegung auf dem Tablet in Paketen <= 40 Counts
  $dx = [double]"$dx"; $dy = [double]"$dy"   # "-1100" kommt im Befehlsmodus als Text an
  $n = [math]::Max([math]::Ceiling([math]::Abs($dx) / 40), [math]::Ceiling([math]::Abs($dy) / 40)); if ($n -lt 1) { return }
  $sx = 0; $sy = 0
  for ($i = 1; $i -le $n; $i++) { $tx = [int][math]::Round($dx * $i / $n); $ty = [int][math]::Round($dy * $i / $n); [TH]::Move($tx - $sx, $ty - $sy); $sx = $tx; $sy = $ty; Start-Sleep -m 1 }
}function Enter($m, $s, $frac, $v = 6, $ms = 1500) { $y = $m.Y + [int][math]::Round($frac * ($m.H - 1)); [TH]::SetCursorPos((EdgeX $m $s), $y) | Out-Null; Start-Sleep -m 50; [TH]::Push((PushDir $s), 0, $v, $ms) }
function Back($s, $v = 6) { $n = [TH]::Return(-(PushDir $s), 0, $v, 9000); [TH]::Observe(400); $n }