# Monitor-Konfigurationen K1-K6 (Laptop = \\.\DISPLAY2, extern = \\.\DISPLAY1)
$Global:LastTopo = 'start'; $Global:NoScrcpyRestart = $true   # Befund 3 behebt jetzt die Bridge selbst
# Windows vergibt die DISPLAY-Nummern nach einem Neustart evtl. neu -> Laptop an seiner Aufloesung erkennen
$dn = "$PSScriptRoot\devnames.txt"; $sc = @(Screens)
if ($sc.Count -ge 2) { $Global:LAP = ($sc | ? { $_.W -eq 2304 } | Select -First 1).Dev; $Global:EXT = ($sc | ? { $_.W -ne 2304 } | Select -First 1).Dev; "$LAP;$EXT" | Set-Content $dn }
elseif (Test-Path $dn) { $Global:LAP, $Global:EXT = (Get-Content $dn) -split ';' }
else { $Global:LAP = '\\.\DISPLAY1'; $Global:EXT = '\\.\DISPLAY2' }
# Anordnung beim Teststart merken (externer Monitor relativ zum Laptop als Hauptmonitor bei 0,0)
$e0 = $sc | ? { $_.Dev -eq $EXT } | Select -First 1; $l0 = $sc | ? { $_.Dev -eq $LAP } | Select -First 1
if ($e0 -and $l0) { $Global:EXT0X = $e0.X - $l0.X; $Global:EXT0Y = $e0.Y - $l0.Y; $Global:EXTW = $e0.W; $Global:LAPW = $l0.W; $Global:LAPH = $l0.H }
else { $Global:EXT0X = -116; $Global:EXT0Y = -1440; $Global:EXTW = 2560; $Global:LAPW = 2304; $Global:LAPH = 1536 }
function Wait-Screens($n, $ms = 8000) { $sw = [Diagnostics.Stopwatch]::StartNew(); while ($sw.ElapsedMilliseconds -lt $ms) { if (@(Screens).Count -eq $n) { Start-Sleep 2; return $true }; Start-Sleep -m 300 }; $false }
function Set-Config($K) {
  $ds = "$env:windir\System32\DisplaySwitch.exe"
  if ($K -in 'K1','K2') {
    & $ds $(if ($K -eq 'K1') { '/internal' } else { '/external' }); Wait-Screens 1 | Out-Null; Start-Sleep 2
  } else {
    if (@(Screens).Count -lt 2) { & $ds '/extend'; Wait-Screens 2 | Out-Null }
    # Lagen aus der tatsaechlichen Groesse: K3 = Anordnung beim Teststart (wird am Ende wiederhergestellt), K4 links,
    # K5 rechts, K6 unter dem Laptop (frueher fest fuer einen 2560x1440-Monitor eingetragen)
    $pos = @{ K3 = @($Global:EXT0X, $Global:EXT0Y); K4 = @(-$Global:EXTW, 0); K5 = @($Global:LAPW, 0); K6 = @($Global:EXT0X, $Global:LAPH) }[$K]
    [TH]::SetPos($LAP, 0, 0, $true) | Out-Null
    [TH]::SetPos($EXT, $pos[0], $pos[1], $false) | Out-Null
    [TH]::Apply() | Out-Null; Start-Sleep 3
  }
  # Bridge braucht einen Moment fuer die neue Monitorliste
  Start-Sleep 1
  $now = (Screens | % { "$($_.Dev) $($_.X),$($_.Y) $($_.W)x$($_.H)" }) -join ' | '
  # Befund 3: nach Topologiewechsel verliert scrcpy/SDL den unsichtbaren Zeiger -> scrcpy neu starten,
  # damit Folgetests nicht verfaelscht werden (wird im Ergebnis vermerkt)
  if ($Global:LastTopo -and $Global:LastTopo -ne $now -and -not $Global:NoScrcpyRestart) { Restart-Scrcpy; $now += '  [scrcpy neu gestartet, Befund 3]' }
  $Global:LastTopo = ($now -split '  \[')[0]
  $now
}
function Restart-Scrcpy {
  Get-Process scrcpy -ErrorAction SilentlyContinue | Stop-Process -Force; Start-Sleep 2
  $sw = [Diagnostics.Stopwatch]::StartNew()
  while ($sw.ElapsedMilliseconds -lt 20000) { Start-Sleep -m 500; if ([TH]::Scrcpy() -ne [IntPtr]::Zero -and (Get-Process scrcpy -ErrorAction SilentlyContinue)) { Start-Sleep 3; return } }
}

