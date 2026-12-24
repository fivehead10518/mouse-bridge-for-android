# Test-Werkzeug fuer Mouse Bridge for Android (installierte Fassung; wird von schnelltest.ps1 per Punkt eingebunden)
$Global:BD   = Join-Path $env:LOCALAPPDATA 'Programs\MouseBridgeForAndroid'       # Programmordner (adb, scrcpy)
$Global:DD   = Join-Path $env:LOCALAPPDATA 'MouseBridgeForAndroid'                # Protokoll, letzte Adresse
$Global:ADB  = "$BD\adb.exe"
$Global:LOGF = "$DD\MouseBridgeForAndroid.log"
$Global:CSV  = "$PSScriptRoot\ergebnisse.csv"
if (-not ('TH' -as [type])) {
Add-Type -Language CSharp @"
using System; using System.Runtime.InteropServices; using System.Threading; using System.Diagnostics; using System.Collections.Generic; using System.Text;
public static class TH {
  [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr v);
  [DllImport("winmm.dll")] public static extern uint timeBeginPeriod(uint p);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] struct MI { public int dx, dy; public uint data, flags, time; public IntPtr extra; }
  [StructLayout(LayoutKind.Sequential)] struct KI { public ushort vk, scan; public uint flags, time; public IntPtr extra; public int p1, p2; }
  [StructLayout(LayoutKind.Explicit)] struct IN { [FieldOffset(0)] public uint type; [FieldOffset(8)] public MI mi; [FieldOffset(8)] public KI ki; }
  [DllImport("user32.dll")] static extern uint SendInput(uint n, IN[] i, int size);
  [DllImport("user32.dll")] public static extern bool GetCursorPos(out POINT p);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern bool GetClipCursor(out RECT r);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string c, string t);
  [StructLayout(LayoutKind.Sequential)] struct CINFO { public int cb, flags; public IntPtr h; public POINT p; }
  [DllImport("user32.dll")] static extern bool GetCursorInfo(ref CINFO c);
  [StructLayout(LayoutKind.Sequential)] struct ICONINFO { public bool fIcon; public int x, y; public IntPtr mask, color; }
  [StructLayout(LayoutKind.Sequential)] struct BITMAP { public int type, w, h, wb; public ushort planes, bpp; public IntPtr bits; }
  [DllImport("user32.dll")] static extern bool GetIconInfo(IntPtr h, out ICONINFO i);
  [DllImport("gdi32.dll")] static extern int GetObject(IntPtr h, int n, out BITMAP b);
  [DllImport("gdi32.dll")] static extern int GetBitmapBits(IntPtr h, int n, byte[] b);
  [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr o);
  static int SZ = Marshal.SizeOf(typeof(IN));
  public const int Magic = 0x54425247;

  public static void Move(int dx, int dy) { IN[] a = new IN[1]; a[0].type = 0; a[0].mi.dx = dx; a[0].mi.dy = dy; a[0].mi.flags = 1; SendInput(1, a, SZ); }
  public static void MoveMagic(int dx, int dy) { IN[] a = new IN[1]; a[0].type = 0; a[0].mi.dx = dx; a[0].mi.dy = dy; a[0].mi.flags = 1; a[0].mi.extra = (IntPtr)Magic; SendInput(1, a, SZ); }
  public static void Button(bool down) { IN[] a = new IN[1]; a[0].type = 0; a[0].mi.flags = down ? 2u : 4u; SendInput(1, a, SZ); }
  public static void Key(ushort vk, bool down) { IN[] a = new IN[1]; a[0].type = 1; a[0].ki.vk = vk; a[0].ki.flags = down ? 0u : 2u; if (vk >= 0xA6 && vk <= 0xB7 || vk == 0x2C || vk == 0x5B) a[0].ki.flags |= 1; SendInput(1, a, SZ); }
  public static void Tap(ushort vk) { Key(vk, true); Thread.Sleep(15); Key(vk, false); }
  public static bool Captured() { RECT r; return GetClipCursor(out r) && (r.R - r.L) <= 2 && (r.B - r.T) <= 2; }
  public static POINT Pos() { POINT p; GetCursorPos(out p); return p; }
  public static IntPtr Scrcpy() { return FindWindow(null, "MouseBridgeForAndroid"); }
  // Bewegung im Hintergrund (fuer "aufwecken und sofort weiterbewegen"): n Schritte (dx,dy) alle ms Millisekunden.
  // SentX/SentY zaehlen die bereits gesendeten Counts, damit die Messung weiss, wie weit der Zeiger sein muss.
  public static volatile int SentX, SentY; public static volatile bool Moving;
  public static void MoveAsync(int dx, int dy, int n, int ms) {
    SentX = 0; SentY = 0; Moving = true;
    Thread t = new Thread(delegate() { for (int i = 0; i < n; i++) { Move(dx, dy); SentX += dx; SentY += dy; Thread.Sleep(ms); } Moving = false; });
    t.IsBackground = true; t.Start();
  }
  // sichtbare Pixel des aktuellen Cursors (-1 = Cursor ausgeblendet)
  public static int CursorPixels() {
    CINFO c = new CINFO(); c.cb = Marshal.SizeOf(typeof(CINFO)); GetCursorInfo(ref c);
    if ((c.flags & 1) == 0 || c.h == IntPtr.Zero) return -1;
    ICONINFO ii; if (!GetIconInfo(c.h, out ii)) return 999;
    int n = 0;
    try {
      if (ii.color != IntPtr.Zero) {   // Farbcursor: Alpha-Kanal oder Maske
        BITMAP bc; GetObject(ii.color, Marshal.SizeOf(typeof(BITMAP)), out bc);
        byte[] px = new byte[bc.wb * bc.h]; GetBitmapBits(ii.color, px.Length, px);
        bool anyAlpha = false; if (bc.bpp == 32) for (int i = 3; i < px.Length; i += 4) if (px[i] != 0) { anyAlpha = true; break; }
        if (bc.bpp == 32 && anyAlpha) { for (int i = 3; i < px.Length; i += 4) if (px[i] > 16) n++; }
        else { BITMAP bm; GetObject(ii.mask, Marshal.SizeOf(typeof(BITMAP)), out bm); byte[] m = new byte[bm.wb * bm.h]; GetBitmapBits(ii.mask, m.Length, m);
               foreach (byte b in m) for (int k = 0; k < 8; k++) if ((b & (1 << k)) == 0) n++; }
      } else {
        BITMAP bm; GetObject(ii.mask, Marshal.SizeOf(typeof(BITMAP)), out bm); byte[] m = new byte[bm.wb * bm.h]; GetBitmapBits(ii.mask, m.Length, m);
        int half = m.Length / 2; for (int i = 0; i < half; i++) for (int k = 0; k < 8; k++) if ((m[i] & (1 << k)) == 0 || (m[i + half] & (1 << k)) != 0) n++;
      }
    } finally { if (ii.mask != IntPtr.Zero) DeleteObject(ii.mask); if (ii.color != IntPtr.Zero) DeleteObject(ii.color); }
    return n;
  }

  // ---- Zeitkritische Ablaeufe ----
  static readonly Stopwatch sw = Stopwatch.StartNew();
  public static double Now() { return sw.Elapsed.TotalMilliseconds; }
  public static int MovesAfter, PushCounts; public static double CaptureAt;
  public static int MaxEdgeDev;   // groesste Abweichung des Windows-Zeigers vom Startpunkt waehrend des Drueckens (vor dem Einfangen)
  // Mit v Counts/ms in (dx,dy)-Richtung druecken, bis eingefangen oder maxMs. Liefert ms bis Einfangen oder -1.
  public static double Push(int dx, int dy, int v, int maxMs) {
    POINT start = Pos(); MaxEdgeDev = 0; MovesAfter = 0; PushCounts = 0; CaptureAt = -1;
    double t0 = Now();
    while (Now() - t0 < maxMs) {
      if (Captured()) { CaptureAt = Now(); return CaptureAt - t0; }
      Move(dx * v, dy * v); PushCounts += v;
      POINT p = Pos(); int d = Math.Max(Math.Abs(p.X - start.X), Math.Abs(p.Y - start.Y)); if (d > MaxEdgeDev) MaxEdgeDev = d;
      Thread.Sleep(1);
    }
    Thread.Sleep(60); if (Captured()) { CaptureAt = Now(); return CaptureAt - t0; }
    return -1;
  }
  // Wurf: aus Abstand mit v Counts/ms ohne Halt durch den Rand
  public static double Throw(int dx, int dy, int v, int maxMs) {
    MaxEdgeDev = 0; MovesAfter = 0; PushCounts = 0; CaptureAt = -1; double t0 = Now();
    while (Now() - t0 < maxMs) { if (Captured()) { CaptureAt = Now(); return CaptureAt - t0; } Move(dx * v, dy * v); PushCounts += v; Thread.Sleep(1); }
    Thread.Sleep(60); if (Captured()) { CaptureAt = Now(); return CaptureAt - t0; }
    return -1;
  }
  // Auf dem Tablet in (dx,dy) fahren, bis Windows die Maus zurueck hat. Liefert Counts oder -1.
  public static int Return(int dx, int dy, int v, int maxCounts) {
    int n = 0;
    while (Captured() && n < maxCounts) { Move(dx * v, dy * v); n += v; Thread.Sleep(1); }
    return Captured() ? -1 : n;
  }
  // Nach der Rueckkehr beobachten: Zeigerpositionen, erneutes Einfangen, Fokus
  public static int ObsDistinct; public static bool ObsReentry; public static POINT ObsFirst, ObsLast;
  public static void Observe(int ms) {
    ObsReentry = false; ObsDistinct = 0; POINT last = Pos(); ObsFirst = last; double t0 = Now();
    while (Now() - t0 < ms) { if (Captured()) ObsReentry = true; POINT p = Pos(); if (p.X != last.X || p.Y != last.Y) { ObsDistinct++; last = p; } Thread.Sleep(1); }
    ObsLast = last;
  }

  // ---- Anzeige-Einstellungen ----
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  public struct DEVMODE {
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
    public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra; public int dmFields;
    public int dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
    public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
    [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
    public short dmLogPixels; public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency,
      dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
  }
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern bool EnumDisplaySettings(string dev, int mode, ref DEVMODE dm);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ChangeDisplaySettingsEx(string dev, ref DEVMODE dm, IntPtr hwnd, uint flags, IntPtr p);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ChangeDisplaySettingsEx(string dev, IntPtr dm, IntPtr hwnd, uint flags, IntPtr p);
  // Position eines Monitors setzen (vorgemerkt); Apply() wendet alle an
  public static int SetPos(string dev, int x, int y, bool primary) {
    DEVMODE dm = new DEVMODE(); dm.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
    if (!EnumDisplaySettings(dev, -1, ref dm)) return -99;
    dm.dmFields = 0x20; dm.dmPositionX = x; dm.dmPositionY = y;
    return ChangeDisplaySettingsEx(dev, ref dm, IntPtr.Zero, 0x10000000u | 1u | (primary ? 0x10u : 0u), IntPtr.Zero);
  }
  public static int Apply() { return ChangeDisplaySettingsEx(null, IntPtr.Zero, IntPtr.Zero, 0, IntPtr.Zero); }
}
"@
}
[TH]::SetProcessDpiAwarenessContext([IntPtr](-4)) | Out-Null
[TH]::timeBeginPeriod(1) | Out-Null
Add-Type -AssemblyName System.Windows.Forms

# Ziel der Bridge: seit 1.1.0 der verschluesselte Tunnel (127.0.0.1:<Port>), sonst die zuletzt benutzte Adresse
function Ser {
  if ($Global:SerNow -and ((& $ADB -s $Global:SerNow get-state 2>$null) -eq 'device')) { return $Global:SerNow }
  $want = (Select-String "$env:APPDATA\MouseBridgeForAndroid\settings.ini" -Pattern '^Serial=(.+)$').Matches[0].Groups[1].Value.Trim()
  foreach ($l in (& $ADB devices)) { if ($l -match '^(127\.0\.0\.1:\d+)\s+device' ) { $t = $Matches[1]; if ("$(& $ADB -s $t shell getprop ro.serialno 2>$null)".Trim() -eq $want) { return ($Global:SerNow = $t) } } }
  (Get-Content "$DD\last-address.txt").Trim()
}
function Adb([string]$cmd, [int]$t = 8000) {
  $psi = New-Object Diagnostics.ProcessStartInfo $ADB, ("-s " + (Ser) + " " + $cmd)
  $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.CreateNoWindow = $true
  $p = [Diagnostics.Process]::Start($psi); $o = $p.StandardOutput.ReadToEndAsync()
  if (-not $p.WaitForExit($t)) { try { $p.Kill() } catch {}; return '' }; return $o.Result
}
# "Aktiv lassen" (stay_on_while_plugged_in) fuer die Testdauer einschalten; gibt den vorherigen Wert zurueck ('' = nicht lesbar,
# dann bleibt die Option unberuehrt)
function Start-StayOn {
  $v = (Adb 'shell settings get global stay_on_while_plugged_in' | Out-String).Trim()
  if ($v -eq 'null') { $v = '0' }
  if ($v -notmatch '^\d+$') { return '' }
  Adb 'shell svc power stayon true' | Out-Null
  $v
}
# Zuruecksetzen und zuruecklesen; ohne Verbindung bis zu $sec Sekunden neu versuchen. Am 28.11.2026 war das Tablet am Testende
# nicht erreichbar: die Option blieb an, und das Tablet schlief im Dock wochenlang nicht mehr ein. Gibt den Text fuers Protokoll zurueck.
function Restore-StayOn([string]$v, [int]$sec = 60) {
  if ($v -eq '') { return 'stay_on nicht veraendert (war beim Start nicht lesbar)' }
  $sw = [Diagnostics.Stopwatch]::StartNew()
  while ($true) {
    try {
      Adb "shell settings put global stay_on_while_plugged_in $v" | Out-Null
      if ((Adb 'shell settings get global stay_on_while_plugged_in' | Out-String).Trim() -eq $v) { return "stay_on zurueck auf $v (geprueft)" }
    } catch { }
    if ($sw.Elapsed.TotalSeconds -ge $sec) { break }
    Start-Sleep 2
    try { Adb "connect $(Ser)" | Out-Null } catch { }
  }
  "FEHLER: stay_on NICHT auf $v zurueckgesetzt - Tablet nicht erreichbar. Von Hand: Entwickleroptionen > Aktiv lassen aus"
}
function Screens {
  # Forms cached die Monitorliste bis WM_DISPLAYCHANGE - ohne Message-Pump bleibt sie sonst alt
  $fld = [System.Windows.Forms.Screen].GetField('screens', [Reflection.BindingFlags]'NonPublic,Static'); if ($fld) { $fld.SetValue($null, $null) }
  [System.Windows.Forms.Screen]::AllScreens | % { [pscustomobject]@{ Dev = $_.DeviceName; X = $_.Bounds.X; Y = $_.Bounds.Y; W = $_.Bounds.Width; H = $_.Bounds.Height; R = $_.Bounds.Right; B = $_.Bounds.Bottom; Primary = $_.Primary } } }
function OnAnyScreen($x, $y) { foreach ($s in Screens) { if ($x -ge $s.X -and $x -lt $s.R -and $y -ge $s.Y -and $y -lt $s.B) { return $true } }; $false }
function TabletSize($r) { if ($r % 2) { ,@(2560, 1600) } else { ,@(1600, 2560) } }
# Drehung und Tablet-Zeiger in einem Aufruf
function Snap {
  # nur der Zeiger-Eintrag des aktuell vorhandenen scrcpy-Mausgeraets zaehlt (Android behaelt Eintraege frueherer Sitzungen).
  # Android fasst virtuelle Geraete teils zusammen ("Device 6: uinput-folio" mit "EventHub Devices: [ 1 914 915 ]"):
  # gesucht wird das Android-Geraet, das ein vorhandenes scrcpy-Geraet ("914: scrcpy") enthaelt - wie in der Bridge.
  $o = (Adb "shell `"echo ROT `$(dumpsys window displays 2>/dev/null | grep -m1 -oE 'mCurrentRotation=ROTATION_[0-9]+' | grep -oE '[0-9]+`$'); dumpsys input 2>/dev/null | grep -oE '^ *[0-9]+: scrcpy|^ *Device [0-9]+: .*|EventHub Devices: \[[ 0-9]*\]|DeviceId\([0-9]+\):[^D]*MOUSE\) at \([0-9.-]+, [0-9.-]+\)'`"" | Out-String)
  if ($o -notmatch 'ROT (\d+)') { return $null }; $rot = [int]$Matches[1]
  $hub = @([regex]::Matches($o, '(?m)^\s*(\d+): scrcpy\s*$') | % { $_.Groups[1].Value })
  $live = @(); foreach ($d in [regex]::Matches($o, 'Device (\d+):[^\r\n]*\r?\n\s*EventHub Devices: \[([ 0-9]*)\]')) { foreach ($id in ($d.Groups[2].Value -split ' ' | ? { $_ })) { if ($hub -contains $id) { $live += $d.Groups[1].Value } } }
  $live += @([regex]::Matches($o, 'Device (\d+): scrcpy') | % { $_.Groups[1].Value })
  $best = $null; $bid = -1
  foreach ($h in [regex]::Matches($o, 'DeviceId\((\d+)\):[^D]*?MOUSE\) at \(([0-9.-]+), ([0-9.-]+)\)')) { $id = [int]$h.Groups[1].Value; if ($live -contains $h.Groups[1].Value -and $id -gt $bid) { $bid = $id; $best = $h } }
  if (-not $best) { return $null }
  $r = $rot / 90; $rx = [double]$best.Groups[2].Value; $ry = [double]$best.Groups[3].Value
  switch ($r) { 1 { $lx = $ry; $ly = 1600 - $rx } 2 { $lx = 1600 - $rx; $ly = 2560 - $ry } 3 { $lx = 2560 - $ry; $ly = $rx } default { $lx = $rx; $ly = $ry } }
  [pscustomobject]@{ R = $r; X = [math]::Round($lx); Y = [math]::Round($ly) }
}
function ScreenState { (Adb 'shell getprop debug.tracing.screen_state').Trim() }
function Wake { Adb 'shell input keyevent KEYCODE_WAKEUP' | Out-Null }
function Sleep-Tablet { Adb 'shell input keyevent KEYCODE_SLEEP' | Out-Null }
function Set-Rotation($r) { Adb "shell `"settings put system accelerometer_rotation 0; settings put system user_rotation $r`"" | Out-Null }
function Rotation { $s = Snap; if ($s) { $s.R } else { -1 } }
# Bridge-Log ab Markierung
# Die Bridge schreibt ihr Protokoll nur, solange log.on existiert - fuer die Testdauer ein-, danach wieder ausschalten
function Start-BridgeLog { New-Item -ItemType File -Force "$DD\log.on" | Out-Null; if (-not (Test-Path $LOGF)) { New-Item -ItemType File $LOGF | Out-Null } }
function Stop-BridgeLog { Remove-Item "$DD\log.on" -Force -ErrorAction SilentlyContinue }
function LogMark { (Get-Item $LOGF).Length }
function LogSince($mark) {
  $fs = [IO.File]::Open($LOGF, 'Open', 'Read', 'ReadWrite'); try { if ($fs.Length -lt $mark) { $mark = 0 }; $fs.Seek($mark, 'Begin') | Out-Null; $sr = New-Object IO.StreamReader($fs); $t = $sr.ReadToEnd() } finally { $fs.Close() }
  $t -split "`r?`n" | ? { $_ }
}
function ParseLog($lines) {
  $e = $lines | Select-String '-> Geraet \((\w+), (\d+) % Hoehe, Drehung (\d), (\d+)x(\d+)\) in (\d+) ms \(eingefangen nach (\d+) ms\)' | Select-Object -Last 1
  $r = $lines | Select-String '<- Windows in (\d+) ms' | Select-Object -Last 1
  [pscustomobject]@{
    ELat = if ($e) { [int]$e.Matches[0].Groups[6].Value } else { $null }
    Cap  = if ($e) { [int]$e.Matches[0].Groups[7].Value } else { $null }
    ERot = if ($e) { [int]$e.Matches[0].Groups[3].Value } else { $null }
    RLat = if ($r) { [int]$r.Matches[0].Groups[1].Value } else { $null }
    Err  = @($lines | ? { $_ -match 'fehlgeschlagen|Fehler|Verbindung verloren' }) -join ' / '
    Entries = @($lines | ? { $_ -match '-> Geraet' }).Count
    Fixes = @($lines | ? { $_ -match 'nachgeschoben|laesst sich nicht nachschieben' }).Count
  }
}
function Out-Result($row) {
  $row | Export-Csv -WarningAction SilentlyContinue -Path $CSV -Append -Encoding UTF8 -Delimiter ';'
}
# Kante -> Richtungen. s: L/R (Kante des PC-Monitors); Push-Richtung am PC, Rueckweg-Richtung auf dem Tablet
function PushDir($s) { if ($s -eq 'L') { -1 } else { 1 } }
function EdgeX($m, $s) { if ($s -eq 'L') { $m.X } else { $m.R - 1 } }
function MonByDev($dev) { Screens | ? { $_.Dev -eq $dev } | Select-Object -First 1 }
function IsOuter($m, $s, $y) { $x = if ($s -eq 'L') { $m.X - 1 } else { $m.R }; -not (OnAnyScreen $x $y) }
function OuterMidY($m, $s) { # Mitte des freien Teils der Kante
  $ys = @(); for ($y = $m.Y; $y -lt $m.B; $y += 4) { if (IsOuter $m $s $y) { $ys += $y } }
  if ($ys.Count -eq 0) { return $null }; $ys[[int]($ys.Count / 2)] }

# Seite an Kante s von Monitor m festlegen: Display aus -> bewusste Geste (zaehlt als C-Lauf, wird mitprotokolliert)
function Lock-Side($m, $s, [string]$tag = 'lock') {
  $y = OuterMidY $m $s; if ($null -eq $y) { return $false }
  for ($try = 0; $try -lt 2; $try++) {
    Sleep-Tablet; Start-Sleep 5
    $ex = EdgeX $m $s; $dir = PushDir $s
    [TH]::SetCursorPos($ex - 3 * $dir, $y) | Out-Null; Start-Sleep -m 60
    $mk = LogMark; $t = [TH]::Push($dir, 0, 2, 3000)
    if ($t -ge 0) { Start-Sleep -m 400; [TH]::Return(-$dir, 0, 6, 6000) | Out-Null; Start-Sleep -m 300
      $want = if ($s -eq 'L') { 'links' } else { 'rechts' }; if ((LogSince $mk) -match ('-> Geraet \(' + $want)) { return $true } }
  }
  $false
}
