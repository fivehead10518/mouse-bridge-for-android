# Mouse Bridge for Android 1.2.2 - PC-Maus und -Tastatur nahtlos auf ein Android-Geraet (Tablet oder Smartphone) schieben.
#
#  - Beim ersten Start: Assistent zum Koppeln mit dem Geraet ("Debugging ueber WLAN" oder USB). Die Kopplung
#    und alle Einstellungen liegen pro Benutzer in %APPDATA%\MouseBridgeForAndroid. Ein Protokoll schreibt sie nicht (nur fuer Tests, siehe Log).
#  - Erstes Mal nach dem Verbinden: Maus am linken oder rechten Rand eines beliebigen Monitors (dort, wo kein
#    anderer Monitor anschliesst) deutlich "durchdruecken"
#    -> diese Kante an diesem Monitor ist ab jetzt die Geraeteseite.
#  - Danach: Maus an diese Kante -> sofort aufs Geraet. Alle anderen Raender bleiben normal.
#  - Geraetedisplay aus: wie eine neue Kopplung - an einem freien Rand bewusst durchdruecken
#    (legt die Seite neu fest); bei 60 % wird das Geraet geweckt, bei 100 % wechselt die Maus. Ein gesperrtes Geraet zeigt den Sperrbildschirm (PIN per PC-Tastatur).
#  - Auf dem Geraet zur Kante Richtung PC fahren -> zurueck auf Windows, auf derselben Hoehe.
#  - Seite neu festlegen: Tray-Symbol -> Rechtsklick -> Mauszeiger trennen, Geraet ueber 5 min getrennt oder Monitor-Anordnung aendern.
#  - Notbremse: linke Alt-Taste gibt die Maus sofort an Windows zurueck (scrcpy-Funktion).
#  - Windows-Taste und Kombinationen damit (z. B. Win+Tab) gehen als Meta-Kombination ans Geraet;
#    Win+A -> Benachrichtigungen, Win+D -> Startbildschirm. Medien-, Lautstaerke-, Rechner- und
#    Druck-Taste wirken ebenfalls auf dem Geraet. (Helligkeitstasten sind fuer Programme nicht sichtbar.)
#  - Optional: Rand-Anzeige in MouseBridgeForAndroid-EdgeBar.cs (Datei loeschen = Anzeige aus).
#  - Optional: Geraet entsperrt halten, solange es in Bluetooth-Reichweite des PCs ist, in
#    MouseBridgeForAndroid-KeepUnlocked.ps1 (Datei loeschen = aus).
#
# Technik:
#  - scrcpy (ohne Video) simuliert eine echte HID-Maus/Tastatur (UHID) auf dem Geraet.
#  - Die Zeigerposition auf dem Geraet wird lokal aus den rohen Mausbewegungen (Raw Input) mitgerechnet
#    (Android bewegt linear, wenn die Mausbeschleunigung auf dem Geraet aus ist) -> Rueckweg in wenigen ms.
#  - Die aktuelle Drehung des Tablets (quer/hochkant) meldet der Herzschlag; Eintritt immer an der Kante
#    zur PC-Seite: linke PC-Kante -> rechte Geraetekante, rechte PC-Kante -> linke Geraetekante.
#  - Ohne Geraet im Netz wartet die Bridge still und verbindet sich selbst, sobald es wieder da ist.
#  - Beim ersten Wechsel misst die Bridge einmalig, wie weit sich der Geraetezeiger pro Maus-Count bewegt
#    (je nach Geraet verschieden), und merkt sich den Wert.
#
# Auf dem Geraet schaltet die Bridge die Mausbeschleunigung aus (mouse_pointer_acceleration_enabled = 0),
# sonst waere die mitgerechnete Zeigerposition ungenau. Ausserdem "Bildschirmtastatur bei physischer Tastatur
# anzeigen" aus (show_ime_with_hard_keyboard = 0), damit beim Tippen per PC-Tastatur keine Bildschirmtastatur aufgeht.

$dir     = Split-Path -Parent $MyInvocation.MyCommand.Path
$dataDir = Join-Path $env:LOCALAPPDATA 'MouseBridgeForAndroid'          # zuletzt bekannte Adresse
$cfgDir  = Join-Path $env:APPDATA 'MouseBridgeForAndroid'               # gekoppeltes Geraet, eingemessener Faktor
New-Item -ItemType Directory -Force $dataDir, $cfgDir | Out-Null

Add-Type -AssemblyName System.Windows.Forms
[System.Windows.Forms.Application]::EnableVisualStyles()     # Meldungen und Fenster im aktuellen Windows-Stil

# Nur eine Instanz
$mutex = New-Object System.Threading.Mutex($false, 'Local\MouseBridgeForAndroid')
if (-not $mutex.WaitOne(0)) {
    $msg = if ([System.Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'de') { 'Mouse Bridge for Android läuft bereits (siehe Symbol im Infobereich der Taskleiste).' }
           else { 'Mouse Bridge for Android is already running (see the icon in the notification area of the taskbar).' }
    [System.Windows.Forms.MessageBox]::Show($msg, 'Mouse Bridge for Android') | Out-Null
    exit
}

# Herzschlag fuers Geraet: alle 250 ms eine Zeile "Display-Zustand Drehung" (Zustand 2 = an; Drehung 0-3,
# bei eingeschaltetem Display einmal pro Sekunde neu gelesen). Beendet beim Start gezielt seinen Vorgaenger
# (nur wenn hinter der gemerkten Prozess-ID wirklich tb_beat steckt) und sich selbst, sobald niemand mehr liest.
$beatScript = @'
f=/data/local/tmp/tb_beat.pid
if [ -f $f ]; then o=$(cat $f); tr '\0' ' ' < /proc/$o/cmdline 2>/dev/null | grep -q tb_beat && kill -9 $o; fi
echo $$ > $f
i=0; p=""; fast=0; r=$(dumpsys window displays 2>/dev/null | grep -m1 -oE 'mCurrentRotation=ROTATION_[0-9]+' | grep -oE '[0-9]+$')
while true; do
  s=$(getprop debug.tracing.screen_state)
  # Drehung neu lesen: nach dem Einschalten 3 s lang bei jedem Schlag (der Sperrbildschirm dreht sich oft
  # erst kurz nach dem Aufwachen in die richtige Lage), sonst bei eingeschaltetem Display einmal pro Sekunde
  [ "$s" = "2" ] && [ "$p" != "2" ] && fast=12
  # Drehung nur mitschicken, wenn sie in DIESEM Schlag frisch gelesen wurde - sonst ueberschriebe ein bis zu 1 s
  # alter Wert eine inzwischen frischer abgefragte Drehung (die Drehung sprang dann hin und her)
  n=""
  if [ "$s" = "2" ] && { [ $fast -gt 0 ] || [ $((i % 4)) -eq 0 ]; }; then r=$(dumpsys window displays 2>/dev/null | grep -m1 -oE 'mCurrentRotation=ROTATION_[0-9]+' | grep -oE '[0-9]+$'); n=$r; fi
  [ $fast -gt 0 ] && fast=$((fast-1))
  echo "$s $n" || exit
  p=$s; i=$((i+1)); sleep 0.25
done
'@
# Aufwecken: Display einschalten, warten bis es "an" meldet (max. 2 s); gibt "Zustand Drehung" aus
$wakeScript = @'
cmd input keyevent KEYCODE_WAKEUP
i=0; while [ "$(getprop debug.tracing.screen_state)" != "2" ] && [ $i -lt 100 ]; do sleep 0.02; i=$((i+1)); done
echo "$(getprop debug.tracing.screen_state) $(dumpsys window displays 2>/dev/null | grep -m1 -oE 'mCurrentRotation=ROTATION_[0-9]+' | grep -oE '[0-9]+$')"
'@
$beatFile = Join-Path $env:TEMP 'amb_beat.sh'; [System.IO.File]::WriteAllText($beatFile, ($beatScript -replace "`r`n", "`n"))
$wakeFile = Join-Path $env:TEMP 'amb_wake.sh'; [System.IO.File]::WriteAllText($wakeFile, ($wakeScript -replace "`r`n", "`n"))

# Skript fuers Geraet: Systembenachrichtigung "Debugging ueber WLAN verbunden" zurueckstellen, falls sie
# gerade sichtbar ist. Erkannt am Systemkanal DEVELOPER_IMPORTANT (unabhaengig von der Sprache). Aufruf: <ms>
$notifScript = @'
key=$(dumpsys notification --noredact 2>/dev/null | sed -n '/Notification List:/,/Snoozed notifications/p' | awk '/NotificationRecord\(.*pkg=android .*channel=DEVELOPER_IMPORTANT/ { k=$0; sub(/.*key=/,"",k); sub(/:.*/,"",k); print k; exit }')
[ -n "$key" ] && cmd notification snooze --for "$1" "$key"
'@
$notifFile = Join-Path $env:TEMP 'amb_notif.sh'
[System.IO.File]::WriteAllText($notifFile, ($notifScript -replace "`r`n", "`n"))

$code = @"
using System; using System.Collections.Generic; using System.Diagnostics; using System.Drawing;
using System.Globalization; using System.IO; using System.Net.Sockets; using System.Runtime.InteropServices;
using System.Text.RegularExpressions; using System.Threading; using System.Threading.Tasks; using System.Windows.Forms;

public static class MouseBridgeForAndroid {
  // ================= Einstellungen =================
  // Geraetegeschwindigkeit: scrcpy skaliert relative Mausbewegungen mit der Fenstergroesse beim Start
  // (Geraetepixel pro Maus-Count = 482 / WinSize, in jeder Drehung gleich). 240 -> ca. 2 px pro Count.
  const int WinSize = 240;
  // Startwert (an einem Testgeraet gemessen: 2,04 px pro Count, bei 100 % und 150 % Skalierung gleich). Je nach
  // Geraet verschieden - beim ersten Wechsel misst die Bridge den Wert selbst ein und speichert ihn (siehe Einmessen).
  const double DefaultGain = 490.0 / WinSize;
  static double Gain = DefaultGain;
  // Counts pro Positionier-Schritt: Android begrenzt eine einzelne Mausbewegung auf ~243 px - groessere werden
  // abgeschnitten. Darum hoechstens ~200 px pro Schritt, passend zum (eingemessenen) Faktor des Geraets.
  const int MaxPosStep = 100;
  static int PosStep { get { return Math.Max(10, Math.Min(MaxPosStep, (int)(200 / Gain))); } }
  const int FirstPushCounts = 300;          // erstes Festlegen: so weit ueber den Rand hinaus schieben ...
  const int FirstPushMinMs = 900;           // ... und mindestens so lange (bewusste Geste, kein Zufall)
  const int FirstPushPauseMs = 1200;        // so lange darf man pausieren: mehrere Wischer auf dem Touchpad zaehlen zusammen (Zurueckziehen beginnt von vorn)
  const int FirstPushSlackPx = 3;           // Fingerzittern: so weit darf der Zeiger dabei vom Rand zurueckrutschen
  const int FirstPushIdleMs = 500;          // nach dieser Pause geht die Rand-Anzeige zurueck (IdleMs dort) - dann zaehlt hoechstens noch
  const double FirstPushKeep = 0.75;        // dieser Anteil: ein winziger Schubs nach dem Loslassen verbindet nicht, ein echter Wischer schon
  const int PushCounts = 6;                 // danach: minimales Weiterschieben am Rand genuegt
  const int Inset = 10;                     // Counts Abstand vom Geraeterand beim Eintritt (~20 px)
  const int ReturnInsetPx = 8;              // Abstand vom PC-Rand nach der Rueckkehr
  const int RetryMs = 10000;                // ohne Geraet: so oft erneut suchen ...
  const int FastRetryMs = 2000;             // ... in der ersten Minute nach einem Ausfall aber so oft
  const int FastRetryWindowMs = 300000;     // 5 min schnell suchen (vorher 1 min: nach 2 min "Debugging ueber WLAN" aus dauerte das Wiederfinden ~1 min)
  const int BeatTimeoutMs = 1000;           // so lange kein Lebenszeichen -> Geraet gilt als weg ...
  const int BeatTimeoutDarkMs = 3000;       // ... bei ausgeschaltetem Display toleranter (WLAN-Stromsparen)
  const int BeatGateMs = 600;               // Lebenszeichen aelter -> Maus wechselt gar nicht erst aufs Geraet
  // Display aus: bewusste Geste wie beim ersten Mal; bei 60 % wird das Geraet geweckt, bei 100 % gewechselt,
  // sobald es als "an" gemeldet ist und Android die Mausbewegungen richtig ausrichtet (siehe InputSettleMs;
  // hoechstens so lange warten)
  const double DarkWakeAt = 0.6;
  const int DarkEnterWaitMs = 1500;
  const string Title = "MouseBridgeForAndroid";
  // Sprache der Oberflaeche und des Protokolls: automatisch aus der Windows-Anzeigesprache - Deutsch, wenn Windows
  // auf Deutsch eingestellt ist (de-DE, de-AT, de-CH ...), sonst Englisch. Kein Schalter, keine Einstellung.
  static readonly bool De = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "de";
  static string L(string de, string en) { return De ? de : en; }

  // Systembenachrichtigung "Debugging ueber WLAN verbunden" auf dem Geraet ausblenden. Android erlaubt kein
  // Abschalten dieses Kanals; sie wird daher zurueckgestellt (SnoozeMs) und jede Minute im Hintergrund
  // erneut zurueckgestellt, falls Android sie nach Ablauf wieder zeigt. Beim Beenden ueber das Tray-Menue
  // trennt die Bridge die Debugging-Verbindung (dann gibt es nichts mehr zu warnen).
  const bool HideDebugNotification = true;
  const int SnoozeMs = 4 * 3600 * 1000, SnoozeCheckMs = 60000;

  public static string Dir, DataDir, CfgDir, NotifFile, BeatFile, WakeFile;
  static string TabletSerial = "", TabletModel = "";     // gekoppeltes Geraet (aus den Einstellungen)
  static string Adb { get { return Path.Combine(Dir, "adb.exe"); } }
  static string Scrcpy { get { return Path.Combine(Dir, "scrcpy.exe"); } }
  static string LastFile { get { return Path.Combine(DataDir, "last-address.txt"); } }
  static string SettingsFile { get { return Path.Combine(CfgDir, "settings.ini"); } }

  // ================= Einstellungen pro Benutzer (settings.ini) =================
  // Serial = gekoppeltes Geraet (ro.serialno), Model = Anzeigename, Gain = eingemessene Geraetepixel pro Maus-Count,
  // GainScrcpy = scrcpy-Version, GainDpi = Skalierung des Hauptmonitors (DPI), mit der eingemessen wurde
  static bool gainCalibrated;
  static string gainScrcpy = "", scrcpyVersion = "";
  static int gainDpi;
  static void LoadSettings() {
    Dictionary<string, string> d = new Dictionary<string, string>();
    try { foreach (string l in File.ReadAllLines(SettingsFile)) { int i = l.IndexOf('='); if (i > 0 && !l.StartsWith(";")) d[l.Substring(0, i).Trim()] = l.Substring(i + 1).Trim(); } } catch { }
    string v; double g;
    TabletSerial = d.TryGetValue("Serial", out v) ? v : "";
    TabletModel = d.TryGetValue("Model", out v) ? v : "";
    gainCalibrated = d.TryGetValue("Gain", out v) && double.TryParse(v, NumberStyles.Float, CultureInfo.InvariantCulture, out g) && g > 0.5 && g < 10;
    Gain = gainCalibrated ? double.Parse(v, CultureInfo.InvariantCulture) : DefaultGain;
    gainScrcpy = d.TryGetValue("GainScrcpy", out v) ? v : "";
    int dpi; gainDpi = d.TryGetValue("GainDpi", out v) && int.TryParse(v, out dpi) ? dpi : 0;
  }
  static void SaveSettings() {
    try {
      File.WriteAllLines(SettingsFile, new string[] {
        L("; Mouse Bridge for Android - wird vom Programm geschrieben", "; Mouse Bridge for Android - written by the program"),
        "Serial=" + TabletSerial, "Model=" + TabletModel,
        "Gain=" + (gainCalibrated ? Gain.ToString("0.0000", CultureInfo.InvariantCulture) : ""),
        "GainScrcpy=" + (gainCalibrated ? gainScrcpy : ""),
        "GainDpi=" + (gainCalibrated && gainDpi > 0 ? gainDpi.ToString(CultureInfo.InvariantCulture) : "") });
    } catch (Exception ex) { Log(L("Einstellungen nicht gespeichert: ", "Settings not saved: ") + ex.Message); }
  }
  // scrcpy meldet beim Start seine Version ("scrcpy 5.0.1 <https://...>"). Der eingemessene Faktor gilt nur fuer die
  // scrcpy-Version, mit der er gemessen wurde: scrcpy 5 (SDL3) uebertraegt relative Mausbewegungen etwas anders als
  // scrcpy 3 (gemessen ~5 % kuerzer) - mit dem alten Wert stand der Zeiger nach jedem Wechsel daneben und musste
  // nachgeschoben werden. Nach einem scrcpy-Update daher beim naechsten Wechsel neu einmessen.
  static void NoteScrcpyVersion(string line) {
    Match m = Regex.Match(line, @"^scrcpy (\d+(?:\.\d+)+)\b");
    if (!m.Success) return;
    scrcpyVersion = m.Groups[1].Value;
    lock (lk) {
      if (!gainCalibrated || gainScrcpy == scrcpyVersion) return;
      gainCalibrated = false; Gain = DefaultGain; calStep = 0;
    }
    SaveSettings();
    Log(L("Neue scrcpy-Version ", "New scrcpy version ") + scrcpyVersion + (gainScrcpy.Length > 0 ? L(" (eingemessen mit ", " (calibrated with ") + gainScrcpy + ")" : "") +
        L(" - Geraet wird beim naechsten Wechsel neu eingemessen", " - the device will be calibrated again on the next switch"));
  }
  // Der Faktor haengt auch von der Skalierung des Hauptmonitors beim scrcpy-Start ab (gemessen: 1,914 bei 125 %,
  // 1,800 bei 150 % - mit dem alten Wert landete der Zeiger beim Eintritt ~6 % des Weges daneben und wurde sichtbar
  // nachgeschoben). Bei jedem scrcpy-Start pruefen; ohne gespeicherte Skalierung (aeltere Version) einmal neu einmessen.
  static void CheckGainDpi() {
    lock (lk) {
      if (!gainCalibrated || scrcpyDpi == 0 || gainDpi == scrcpyDpi) return;
      gainCalibrated = false; Gain = DefaultGain; calStep = 0;
    }
    SaveSettings();
    Log(L("Skalierung ", "Scaling ") + scrcpyDpi * 100 / 96 + L(" % (eingemessen bei ", " % (calibrated at ") + (gainDpi > 0 ? gainDpi * 100 / 96 + " %" : "?") +
        L(") - Geraet wird beim naechsten Wechsel neu eingemessen", ") - the device will be calibrated again on the next switch"));
  }

  // ================= Win32 =================
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] struct MOUSEINPUT { public int dx, dy; public uint data, flags, time; public IntPtr extra; }
  [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public MOUSEINPUT mi; }
  [StructLayout(LayoutKind.Sequential)] struct RAWINPUTDEVICE { public ushort usUsagePage, usUsage; public uint dwFlags; public IntPtr hwndTarget; }
  [DllImport("user32.dll")] static extern uint SendInput(uint n, INPUT[] i, int size);
  [DllImport("user32.dll")] static extern bool GetCursorPos(out POINT p);
  [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] static extern bool GetClipCursor(out RECT r);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr h);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetShellWindow();
  [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(POINT p);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, uint flags);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindow(string cls, string title);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr p);
  [DllImport("user32.dll")] static extern bool AttachThreadInput(uint a, uint b, bool f);
  [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] static extern short GetAsyncKeyState(int vk);
  [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int cx, int cy, uint f);
  [DllImport("user32.dll")] static extern int GetWindowLong(IntPtr h, int i);
  [DllImport("user32.dll")] static extern int SetWindowLong(IntPtr h, int i, int v);
  [DllImport("user32.dll")] static extern bool SetLayeredWindowAttributes(IntPtr h, uint key, byte alpha, uint flags);
  [DllImport("user32.dll")] static extern bool RegisterRawInputDevices(RAWINPUTDEVICE[] d, uint n, uint size);
  [DllImport("user32.dll")] static extern uint GetRawInputData(IntPtr h, uint cmd, IntPtr data, ref uint size, uint hdr);
  [DllImport("winmm.dll")] static extern uint timeBeginPeriod(uint p);

  const int Magic = 0x54425247;             // markiert eigene Eingaben, damit die Rechnung sie ignoriert
  static void Send(int dx, int dy, uint flags) {
    INPUT[] a = new INPUT[1]; a[0].type = 0; a[0].mi.dx = dx; a[0].mi.dy = dy; a[0].mi.flags = flags; a[0].mi.extra = (IntPtr)Magic;
    SendInput(1, a, Marshal.SizeOf(typeof(INPUT)));
  }
  static void Move(int dx, int dy) { Interlocked.Increment(ref ownSeq); Send(dx, dy, 0x0001); }   // eigene Bewegung (zaehlt fuer "Pruefen")
  static void Click() { Send(0, 0, 0x0002); Send(0, 0, 0x0004); }
  [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  // Gboard blendet die Bildschirmtastatur erst aus, wenn von einer Hardware-Tastatur eine Taste kommt. Darum beim
  // Wechsel aufs Geraet einmal Umschalt antippen (geht ueber scrcpy als UHID-Taste ans Geraet, bewirkt dort nichts) -
  // aber nur, wenn scrcpy vorne ist und gerade keine Umschalt-/Strg-/Alt-Taste gehalten wird.
  static void AnnounceKeyboard() {
    if (GetForegroundWindow() != hwnd) return;
    foreach (int vk in new int[] { 0x10, 0x11, 0x12, 0x5B, 0x5C }) if ((GetAsyncKeyState(vk) & 0x8000) != 0) return;
    keybd_event(0xA0, 0x2A, 0, (UIntPtr)Magic);
    keybd_event(0xA0, 0x2A, 0x0002, (UIntPtr)Magic);
  }
  // scrcpy (SDL) haelt die Maus im Einfang-Modus auf einem 1x1-Pixel-Bereich fest
  static bool Captured() { RECT r; return GetClipCursor(out r) && (r.R - r.L) <= 2 && (r.B - r.T) <= 2; }
  static bool ButtonsDown() { return (GetAsyncKeyState(0x01) & 0x8000) != 0 || (GetAsyncKeyState(0x02) & 0x8000) != 0; }
  static bool Focus(IntPtr h) {
    IntPtr fg = GetForegroundWindow(); if (fg == h) return true;
    uint me = GetCurrentThreadId(), other = GetWindowThreadProcessId(fg, IntPtr.Zero);
    AttachThreadInput(me, other, true);
    if (h == hwnd) BringWindowToTop(h);       // nur fuer scrcpy noetig; bei anderen Fenstern kostet es Zeit
    SetForegroundWindow(h);
    AttachThreadInput(me, other, false);
    return GetForegroundWindow() == h;
  }
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
  static string ClassOf(IntPtr h) { System.Text.StringBuilder s = new System.Text.StringBuilder(128); GetClassName(h, s, s.Capacity); return s.ToString(); }
  // Vordergrund von scrcpy an ein anderes Fenster zurueckgeben. Nimmt Windows das Wunschfenster nicht an (z. B. weil
  // es inzwischen unsichtbar ist), geht der Vordergrund an den Desktop - scrcpy darf ihn nie behalten, sonst
  // bekaeme es alle Mausbewegungen und schickte sie ans Geraet.
  static bool GiveBackFocus(IntPtr preferred) {
    bool usable = preferred != IntPtr.Zero && preferred != hwnd && IsWindow(preferred) && IsWindowVisible(preferred);
    if (usable && Focus(preferred)) return true;
    IntPtr shell = GetShellWindow();
    if (Focus(shell)) {
      if (preferred != IntPtr.Zero) Log(L("Vordergrund an den Desktop statt an ", "Foreground given to the desktop instead of ") + ClassOf(preferred) + L(" (nicht angenommen)", " (not accepted)"));
      return true;
    }
    return false;
  }
  // Immer ganz oben (HWND_TOPMOST): sonst laege das unsichtbare Fenster auf Hoehe der Taskleiste unter ihr,
  // der Einfang-Klick ginge an die Taskleiste (ganz rechts sogar an "Desktop anzeigen") und der Wechsel scheiterte
  // Groesse nie selbst setzen: scrcpy legt das Fenster in skalierten Punkten an (240 Punkte = 360 Pixel bei 150 %)
  // und setzt den Zeiger beim Freigeben in die Mitte, wie es sie selbst kennt. Darum mit der tatsaechlichen
  // Groesse zentrieren - auch wenn Windows es beim Wechsel auf ein Display mit anderer Skalierung neu skaliert.
  static void PlaceWindow(int cx, int cy) {
    for (int i = 0; i < 3; i++) {
      RECT r; GetWindowRect(hwnd, out r);
      int w = Math.Max(1, r.R - r.L), h = Math.Max(1, r.B - r.T);
      SetWindowPos(hwnd, (IntPtr)(-1), cx - w / 2, cy - h / 2, 0, 0, 0x0011);   // NOSIZE | NOACTIVATE
      RECT r2; GetWindowRect(hwnd, out r2);
      if (r2.R - r2.L == w && r2.B - r2.T == h) return;   // Groesse unveraendert -> Mitte stimmt
    }
  }
  static void Park() { PlaceWindow(SystemInformation.VirtualScreen.Left - 3000, SystemInformation.VirtualScreen.Top); }

  // ================= Zustand =================
  // Kante eines PC-Monitors, an der das Geraet "steht" (Left = Geraet links davon)
  const int Unknown = 0, Left = 1, Right = 2;
  static volatile int side = Unknown;       // wo das Geraet steht; nach einer neuen Verbindung neu festzulegen (Ausnahme: SideKeepMs)
  static Rectangle sideScreen;              // ... und an welchem Monitor (Bildschirmbereich in echten Pixeln)
  // Kurzer Abbruch (WLAN weg, Standby): kommt dasselbe Geraet innerhalb von SideKeepMs zurueck, gilt die Seite weiter
  const int SideKeepMs = 300000;
  static long sideLostMs = -1; static string sideSerial = "";   // -1 = nicht behalten
  static int entrySide = Left;              // Kante des laufenden Geraetebesuchs (bleibt, auch wenn side sich aendert)
  static volatile bool running = true, connected = false, onTablet = false;
  static string Serial;                     // aktuelle adb-Adresse des Tablets (ip:port)
  static Process scr, beat;
  static long lastBeatMs, fastRetryUntil = -1;
  static volatile bool displayOn = true;    // Display des Tablets an (aus dem Herzschlag)
  static bool wakeSent, gestureFirst, gestureDark, gestureSlow; static long darkPendingUntil = -1; static int darkSide; static POINT darkP; static Rectangle darkB;
  static Rectangle pushScreen;
  static IntPtr hwnd = IntPtr.Zero, prevFg = IntPtr.Zero;
  static int lastStart = -100000, failedStarts = 0;
  static Rectangle enterBounds;
  static NotifyIcon tray;
  static readonly object lk = new object();
  static readonly AutoResetEvent wake = new AutoResetEvent(false);
  static readonly Stopwatch clock = Stopwatch.StartNew();
  // Windows-Seite: Durchdruecken am Rand
  static int pushCount, pushSide; static long lastPushMs, pushStartMs;
  static bool enterReq; static int reqSide; static POINT reqP; static Rectangle reqB;
  // Geraeteseite: lokal mitgerechnete Zeigerposition (logische Pixel) und Geraeterueckmeldung
  static bool tracking, armedTab, returnReq;
  // Lokal mitgerechnete Zeigerposition in Geraetepixeln der aktuellen Drehung (lw x lh)
  static double predX, predY, lw = 2560, lh = 1600, returnFrac;
  static volatile int rotation = 3;         // aktuelle Drehung des Tablets (0/2 hochkant, 1/3 quer), aus dem Herzschlag
  static int entryRotation;
  static long returnTicks;
  static int W0 = 1600, H0 = 2560;          // physisches Panel (Rohkoordinaten von dumpsys)

  // Protokoll nur fuer die Testskripte: geschrieben wird ausschliesslich, solange die Datei log.on in DataDir liegt
  static void Log(string s) {
    try {
      if (!File.Exists(Path.Combine(DataDir, "log.on"))) return;
      string f = Path.Combine(DataDir, "MouseBridgeForAndroid.log");
      if (File.Exists(f) && new FileInfo(f).Length > 512 * 1024) {   // nicht loeschen, sondern eine Generation aufheben
        string old = Path.Combine(DataDir, "MouseBridgeForAndroid.old.log");
        if (File.Exists(old)) File.Delete(old);
        File.Move(f, old);
      }
      File.AppendAllText(f, DateTime.Now.ToString("HH:mm:ss.fff") + "  " + s + Environment.NewLine);
    } catch { }
  }
  static double Ms(long ticks) { return (clock.ElapsedTicks - ticks) * 1000.0 / Stopwatch.Frequency; }
  static string SideName(int s) { return s == Left ? L("links", "left") : s == Right ? L("rechts", "right") : L("noch offen", "not set"); }
  static string SideText() {
    if (side == Unknown) return L("noch offen", "not set");
    Rectangle b = sideScreen;
    return SideName(side) + L(" am Monitor ", " of monitor ") + b.Width + "x" + b.Height + (b.X == 0 && b.Y == 0 ? L(" (Hauptmonitor)", " (main monitor)") : "");
  }

  static void SetSide(int s, Rectangle b, string why) {
    sideScreen = b; sideDevice = DeviceOf(b); side = s;
    Log(L("Geraeteseite: ", "Device side: ") + SideText() + " (" + why + ")");
    UpdateStatus();
  }
  // QuickInfo am Symbol im Infobereich wie bei Windows-eigenen Symbolen: erste Zeile Programmname, zweite Zeile
  // der Zustand (Satzanfang gross, ohne Schlusspunkt). NotifyIcon.Text erlaubt hoechstens 63 Zeichen.
  static string StatusText() {
    string t = TabletSerial == "" ? L("Kein Gerät gekoppelt", "No device paired")
             : !connected ? L("Nicht verbunden – Gerät wird gesucht", "Not connected – looking for device")
             : side == Unknown ? L("Verbunden – Seite noch nicht festgelegt", "Connected – side not set yet")
             : side == Left ? L("Verbunden – Gerät links", "Connected – device on the left")
             : L("Verbunden – Gerät rechts", "Connected – device on the right");
    string s = "Mouse Bridge for Android\n" + t;
    return s.Length <= 63 ? s : s.Substring(0, 62) + "…";
  }
  static void UpdateStatus() {
    try { if (tray != null) tray.Text = StatusText(); } catch { }
    UpdateTrayIcon();
  }

  // ================= Symbol im Infobereich =================
  // Einfarbiger Umriss wie die Windows-eigenen Symbole (WLAN, Mikrofon): Tablet mit Mauszeiger davor. Der Zeiger ist immer
  // kraeftig, der Zustand steckt im Tablet: kraeftig = Geraet angekoppelt, d. h. verbunden und durch Hinueberfahren an einer
  // Seite festgelegt; sonst blass (auch wenn es nur im Hintergrund verbunden ist).
  // Schwarz auf heller, weiss auf dunkler Taskleiste. Als Vektor gezeichnet, daher bei jeder Skalierung scharf.
  // Raster 16 x 16 mit Linienstaerke 1 - dieselbe wie in der Windows-Symbolschrift "Segoe Fluent Icons".
  static readonly object trayIconLk = new object();   // Status kommt aus der Hauptschleife, hell/dunkel aus dem UI-Thread
  static Icon trayIcon; static string trayIconKey = "";
  static Bitmap DrawTrayIcon(int size, Color color, bool coupled) {
    const int S = 8;                                   // 8-fach groesser zeichnen, dann mitteln: exakte Linienstaerke bei jeder Groesse
    Bitmap b = new Bitmap(size, size, System.Drawing.Imaging.PixelFormat.Format32bppArgb);
    using (Bitmap big = new Bitmap(size * S, size * S, System.Drawing.Imaging.PixelFormat.Format32bppArgb)) {
      using (Graphics g = Graphics.FromImage(big))
      using (System.Drawing.Drawing2D.GraphicsPath tablet = new System.Drawing.Drawing2D.GraphicsPath())
      using (Pen line = new Pen(Color.FromArgb(coupled ? 255 : 102, Color.White), 1f), gap = new Pen(Color.Transparent, 2.6f), edge = new Pen(Color.White, 0.4f)) {
        g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
        g.PixelOffsetMode = System.Drawing.Drawing2D.PixelOffsetMode.Half;   // Koordinate 0 = Pixelrand
        g.ScaleTransform(size * S / 16f, size * S / 16f);
        gap.LineJoin = edge.LineJoin = System.Drawing.Drawing2D.LineJoin.Round;
        tablet.AddArc(0.5f, 1.5f, 3, 3, 180, 90); tablet.AddArc(11.5f, 1.5f, 3, 3, 270, 90);
        tablet.AddArc(11.5f, 8.5f, 3, 3, 0, 90); tablet.AddArc(0.5f, 8.5f, 3, 3, 90, 90); tablet.CloseFigure();
        g.DrawPath(line, tablet);
        PointF[] arrow = { new PointF(8.2f, 6.5f), new PointF(8.2f, 14.42f), new PointF(10.14f, 12.69f), new PointF(11.37f, 15.5f),
                           new PointF(12.74f, 14.92f), new PointF(11.51f, 12.19f), new PointF(14.1f, 12.04f) };
        g.CompositingMode = System.Drawing.Drawing2D.CompositingMode.SourceCopy;    // freier Rand um den Zeiger
        g.FillPolygon(Brushes.Transparent, arrow); g.DrawPolygon(gap, arrow);
        g.CompositingMode = System.Drawing.Drawing2D.CompositingMode.SourceOver;
        g.FillPolygon(Brushes.White, arrow); g.DrawPolygon(edge, arrow);
      }
      for (int y = 0; y < size; y++) for (int x = 0; x < size; x++) {
        int sum = 0; for (int j = 0; j < S; j++) for (int i = 0; i < S; i++) sum += big.GetPixel(x * S + i, y * S + j).A;
        b.SetPixel(x, y, Color.FromArgb((sum + S * S / 2) / (S * S), color));
      }
    }
    return b;
  }
  // Bitmap -> Icon ueber eine ICO-Datei im Speicher. Nicht Bitmap.GetHicon: das liefert die Farben schon mit der
  // Deckkraft verrechnet, die Taskleiste verrechnet sie nochmals - weisse Kanten wuerden zu dunkel und zu duenn.
  static Icon ToIcon(Bitmap b) {
    int n = b.Width, maskLen = (n + 31) / 32 * 4 * n, len = 40 + n * n * 4 + maskLen;
    using (MemoryStream ms = new MemoryStream())
    using (BinaryWriter w = new BinaryWriter(ms)) {
      w.Write((short)0); w.Write((short)1); w.Write((short)1);                                      // ICONDIR
      w.Write((byte)(n < 256 ? n : 0)); w.Write((byte)(n < 256 ? n : 0)); w.Write((short)0);        // ICONDIRENTRY
      w.Write((short)1); w.Write((short)32); w.Write(len); w.Write(22);
      w.Write(40); w.Write(n); w.Write(n * 2); w.Write((short)1); w.Write((short)32);               // BITMAPINFOHEADER
      w.Write(0); w.Write(n * n * 4 + maskLen); w.Write(0); w.Write(0); w.Write(0); w.Write(0);
      for (int y = n - 1; y >= 0; y--) for (int x = 0; x < n; x++) w.Write(b.GetPixel(x, y).ToArgb());   // BGRA, von unten nach oben
      w.Write(new byte[maskLen]);
      w.Flush(); ms.Position = 0;
      return new Icon(ms, n, n);
    }
  }
  static bool TaskbarDark() {
    object v = Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize", "SystemUsesLightTheme", 1);
    return v is int && (int)v == 0;
  }
  static void UpdateTrayIcon() {
    lock (trayIconLk) {
      if (tray == null) return;
      try {
        int dpi = PrimaryDpi(), size = Math.Max(16, (int)Math.Round(16 * (dpi > 0 ? dpi : 96) / 96.0));
        bool coupled = connected && side != Unknown;
        // Kontrastdesign: Textfarbe des Designs statt schwarz/weiss
        Color color = SystemInformation.HighContrast ? SystemColors.WindowText : TaskbarDark() ? Color.White : Color.Black;
        string key = size + "|" + color.ToArgb() + "|" + coupled;
        if (key == trayIconKey) return;
        Icon neu, old = trayIcon;
        using (Bitmap b = DrawTrayIcon(size, color, coupled)) neu = ToIcon(b);
        tray.Icon = neu;
        trayIcon = neu; trayIconKey = key;
        if (old != null) old.Dispose();                // erst freigeben, wenn das neue gesetzt ist
      } catch (Exception e) { Log(L("Symbol im Infobereich: ", "Tray icon: ") + e.Message); }
    }
  }

  // ================= Monitore und Raender =================
  // Alle Monitore in echten Pixeln; frisch nach Aenderungen der Anordnung (Anstecken, Abstecken, Verschieben).
  static volatile Rectangle[] screens = new Rectangle[0];
  static volatile bool screensChanged;
  static string[] screenNames = new string[0];
  static string sideDevice = "", enterDevice = "";
  static string DeviceOf(Rectangle b) { Rectangle[] r = screens; for (int i = 0; i < r.Length && i < screenNames.Length; i++) if (r[i] == b) return screenNames[i]; return ""; }
  static bool FindDevice(string name, out Rectangle b) {
    b = Rectangle.Empty; Rectangle[] r = screens;
    for (int i = 0; i < r.Length && i < screenNames.Length; i++) if (name != "" && screenNames[i] == name) { b = r[i]; return true; }
    return false;
  }
  // Monitore werden am Geraetenamen erkannt: Aendert sich nur die Lage (z. B. neuer Hauptmonitor beim Zuklappen),
  // bleibt die festgelegte Kante erhalten. Ist ihr Monitor weg oder ihre Kante nicht mehr frei -> Seite offen.
  static void RefreshScreens() {
    Screen[] all = Screen.AllScreens; Rectangle[] r = new Rectangle[all.Length]; string[] n = new string[all.Length];
    for (int i = 0; i < all.Length; i++) { r[i] = all[i].Bounds; n[i] = all[i].DeviceName; }
    lock (lk) { screenNames = n; screens = r; }
    string d = ""; for (int i = 0; i < r.Length; i++) d += " [" + n[i] + " " + r[i].X + "," + r[i].Y + " " + r[i].Width + "x" + r[i].Height + "]";
    Log(L("Monitore:", "Monitors:") + d);
    UpdateTrayIcon();                         // Skalierung kann sich geaendert haben
    int pd = PrimaryDpi();
    if (scrcpyDpi != 0 && pd != 0 && pd != scrcpyDpi && !scrcpyRestartPending) { scrcpyRestartWhy = L("Skalierung des Hauptmonitors geaendert - sonst bliebe der Windows-Zeiger auf dem Geraet sichtbar", "main monitor scaling changed - otherwise the Windows pointer would stay visible on the device"); scrcpyRestartPending = true; Log(L("Skalierung Hauptmonitor ", "Main monitor scaling ") + scrcpyDpi * 100 / 96 + " % -> " + pd * 100 / 96 + " %"); }
    if (side != Unknown) {
      Rectangle nb;
      if (FindDevice(sideDevice, out nb) && EdgeIsOuter(side, nb)) {
        if (nb != sideScreen) { sideScreen = nb; Log(L("Geraeteseite bleibt: ", "Device side kept: ") + SideText() + L(" (Monitor hat sich nur verschoben)", " (monitor only moved)")); UpdateStatus(); }
      } else SetSide(Unknown, Rectangle.Empty, L("Monitor der Geraeteseite weg oder Kante nicht mehr frei - erstes Durchdruecken legt sie neu fest", "monitor of the device side gone or edge no longer free - the next deliberate push sets it again"));
    }
    // Maus gerade auf dem Geraet: Rueckkehr-Monitor nachfuehren; ist er weg, auf den verbleibenden Monitor,
    // der an dieser Seite am weitesten aussen liegt (gleiche Seite, gleiche relative Hoehe)
    if (onTablet) {
      Rectangle eb;
      if (FindDevice(enterDevice, out eb)) enterBounds = eb;
      else if (r.Length > 0) {
        Rectangle best = r[0];
        foreach (Rectangle x in r) if (entrySide == Left ? x.Left < best.Left : x.Right > best.Right) best = x;
        enterBounds = best; enterDevice = DeviceOf(best);
        Log(L("Monitor des Eintritts ist weg - Rueckkehr auf ", "Entry monitor is gone - returning to ") + enterDevice);
      }
    }
  }
  static bool OnAnyScreen(int x, int y) { foreach (Rectangle b in screens) if (b.Contains(x, y)) return true; return false; }
  static bool EdgeIsOuter(int s, Rectangle b) {
    bool found = false; foreach (Rectangle r in screens) if (r == b) found = true;
    if (!found) return false;
    // mindestens ein Stueck der Kante grenzt an keinen anderen Monitor
    int x = s == Left ? b.Left - 1 : b.Right;
    for (int y = b.Top; y < b.Bottom; y += 8) if (!OnAnyScreen(x, y)) return true;
    return false;
  }
  // Wird gerade am linken/rechten Rand eines Monitors weitergeschoben, hinter dem kein anderer Monitor liegt?
  static int EdgeAt(POINT p, int dx, out Rectangle b) {
    b = Rectangle.Empty;
    foreach (Rectangle r in screens) if (r.Contains(p.X, p.Y)) { b = r; break; }
    if (b.IsEmpty) return Unknown;
    return dx < 0 && p.X == b.Left && !OnAnyScreen(p.X - 1, p.Y) ? Left
         : dx > 0 && p.X == b.Right - 1 && !OnAnyScreen(p.X + 1, p.Y) ? Right : Unknown;
  }
  // relative Hoehe auf dem Monitor (0 = oben, 1 = unten)
  static double ScreenFrac(Rectangle b, POINT p) { return (p.Y - b.Top) / (double)Math.Max(1, b.Height - 1); }
  // Punkt auf dem PC-Monitor b, inset Pixel innen vor der Kante s, auf relativer Hoehe frac
  static POINT PcPoint(int s, Rectangle b, double frac, int inset) {
    POINT p;
    p.X = s == Left ? b.Left + inset : b.Right - 1 - inset;
    p.Y = b.Top + (int)Math.Round(Math.Max(0, Math.Min(1, frac)) * (b.Height - 1));
    return p;
  }

  // ================= Tastatur: Windows-Tasten-Kombinationen aufs Geraet =================
  // Die Windows-Taste gibt in scrcpy die Maus frei, und Kombinationen wie Win+Tab faengt Windows selbst ab.
  // Solange die Maus auf dem Geraet ist, faengt ein Tastatur-Hook die Windows-Taste samt allem, was mit ihr
  // gedrueckt wird, ab und schickt es als Meta-Kombination ans Geraet (Win+Tab -> App-Uebersicht).
  [StructLayout(LayoutKind.Sequential)] struct KBDLL { public uint vk, scan, flags, time; public IntPtr extra; }
  delegate IntPtr HookProc(int code, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] static extern IntPtr SetWindowsHookEx(int id, HookProc p, IntPtr mod, uint tid);
  [DllImport("user32.dll")] static extern IntPtr CallNextHookEx(IntPtr h, int code, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] static extern bool UnhookWindowsHookEx(IntPtr h);
  [DllImport("kernel32.dll")] static extern IntPtr GetModuleHandle(string n);
  static readonly HookProc kbProc = KbHook; static IntPtr kbHook;
  static bool winHeld, winUsed; static uint winVk;
  static readonly HashSet<uint> comboDown = new HashSet<uint>(), specialDown = new HashSet<uint>();

  // Sondertasten (Medien, Lautstaerke, Rechner, Druck) -> Android-Taste; Lautstaerke wiederholt beim Halten
  static string SpecialKey(uint vk) {
    switch (vk) {
      case 0xB0: return "KEYCODE_MEDIA_NEXT";       case 0xB1: return "KEYCODE_MEDIA_PREVIOUS";
      case 0xB2: return "KEYCODE_MEDIA_STOP";       case 0xB3: return "KEYCODE_MEDIA_PLAY_PAUSE";
      case 0xAD: return "KEYCODE_VOLUME_MUTE";      case 0xAE: return "KEYCODE_VOLUME_DOWN";
      case 0xAF: return "KEYCODE_VOLUME_UP";        case 0xB7: return "KEYCODE_CALCULATOR";
      case 0x2C: return "KEYCODE_SYSRQ";            // Druck -> Screenshot auf dem Geraet
    }
    return null;
  }
  // Windows-Kombinationen mit eigener Bedeutung auf dem Geraet (statt reiner Meta-Kombination)
  static string WinOverride(uint vk) {
    switch (vk) {
      case 0x41: return "keyevent KEYCODE_NOTIFICATION";   // Win+A (Uebersicht/Schnelleinstellungen) -> Benachrichtigungen
      case 0x44: return "keyevent KEYCODE_HOME";           // Win+D (Fenster minimieren) -> Startbildschirm
      case 0x4C: return "";                                // Win+L sperrt Windows (nicht abfangbar) -> nichts ans Geraet
    }
    return null;
  }

  static IntPtr KbHook(int code, IntPtr w, IntPtr l) {
    if (code >= 0) {
      KBDLL k = (KBDLL)Marshal.PtrToStructure(l, typeof(KBDLL));
      int m = (int)w; bool down = m == 0x100 || m == 0x104, up = m == 0x101 || m == 0x105;
      if (down && (k.vk == 0xA4 || k.vk == 0xA5 || k.vk == 0x12)) lastAltMs = clock.ElapsedMilliseconds;   // Alt = gewollte Freigabe
      bool isWin = k.vk == 0x5B || k.vk == 0x5C;
      if (isWin && down && !winHeld && onTablet) { winHeld = true; winUsed = false; winVk = k.vk; comboDown.Clear(); return (IntPtr)1; }
      if (winHeld) {
        if (isWin) {                                   // Wiederholung oder Loslassen der Windows-Taste
          if (up && k.vk == winVk) { winHeld = false; if (!winUsed) SendKeysToTablet("keyevent KEYCODE_META_LEFT"); }
          return (IntPtr)1;
        }
        if (down && comboDown.Add(k.vk)) {             // nur beim ersten Druck, nicht bei Tastenwiederholung
          string ov = WinOverride(k.vk), kc = AndroidKey(k.vk);
          if (ov != null) { winUsed = true; if (ov.Length > 0) SendKeysToTablet(ov); }
          else if (kc != null) { winUsed = true; SendKeysToTablet("keycombination KEYCODE_META_LEFT " + kc); }
        }
        if (up) comboDown.Remove(k.vk);
        return (IntPtr)1;                              // weder Windows noch scrcpy sehen die Kombination
      }
      string sk = SpecialKey(k.vk);
      if (sk != null && (onTablet || specialDown.Contains(k.vk))) {
        bool repeatable = k.vk >= 0xAE && k.vk <= 0xAF;
        if (down && (specialDown.Add(k.vk) || repeatable)) SendKeysToTablet("keyevent " + sk);
        if (up) specialDown.Remove(k.vk);
        return (IntPtr)1;                              // Windows regelt dann nicht die PC-Lautstaerke usw.
      }
    }
    return CallNextHookEx(kbHook, code, w, l);
  }

  static void SendKeysToTablet(string args) {
    string s = Serial;
    if (s == null) return;
    ThreadPool.QueueUserWorkItem(delegate { RunAdb("-s " + s + " shell cmd input " + args, 3000); });
    Log(L("Taste ans Geraet: ", "Key to device: ") + args.Replace("keycombination ", "").Replace("keyevent ", ""));
  }

  // Windows-Tastencode -> Android-Tastencode (fuer Kombinationen mit der Windows-/Meta-Taste)
  static string AndroidKey(uint vk) {
    if (vk >= 0x41 && vk <= 0x5A) return "KEYCODE_" + (char)vk;                 // A-Z
    if (vk >= 0x30 && vk <= 0x39) return "KEYCODE_" + (char)vk;                 // 0-9
    if (vk >= 0x70 && vk <= 0x7B) return "KEYCODE_F" + (vk - 0x6F);            // F1-F12
    switch (vk) {
      case 0x09: return "KEYCODE_TAB";        case 0x0D: return "KEYCODE_ENTER";
      case 0x1B: return "KEYCODE_ESCAPE";     case 0x20: return "KEYCODE_SPACE";
      case 0x08: return "KEYCODE_DEL";        case 0x2E: return "KEYCODE_FORWARD_DEL";
      case 0x25: return "KEYCODE_DPAD_LEFT";  case 0x27: return "KEYCODE_DPAD_RIGHT";
      case 0x26: return "KEYCODE_DPAD_UP";    case 0x28: return "KEYCODE_DPAD_DOWN";
      case 0xBC: return "KEYCODE_COMMA";      case 0xBE: return "KEYCODE_PERIOD";
      case 0xBD: return "KEYCODE_MINUS";      case 0x24: return "KEYCODE_MOVE_HOME";
      case 0x23: return "KEYCODE_MOVE_END";
    }
    return null;                                   // unbekannte Taste: verschlucken, nichts senden
  }

  // ================= Raw Input =================
  class RawSink : NativeWindow {
    public RawSink() {
      CreateHandle(new CreateParams());
      RAWINPUTDEVICE[] d = new RAWINPUTDEVICE[1];
      d[0].usUsagePage = 1; d[0].usUsage = 2; d[0].dwFlags = 0x100; d[0].hwndTarget = Handle;   // Maus, auch im Hintergrund
      if (!RegisterRawInputDevices(d, 1, (uint)Marshal.SizeOf(typeof(RAWINPUTDEVICE)))) Log(L("Raw Input konnte nicht registriert werden", "Raw Input could not be registered"));
    }
    protected override void WndProc(ref Message m) { if (m.Msg == 0x00FF) OnRaw(m.LParam); base.WndProc(ref m); }
  }
  static readonly IntPtr rawBuf = Marshal.AllocHGlobal(256);
  static readonly uint HDR = (uint)(8 + 2 * IntPtr.Size);

  // Windows fasst Raw Input fuer Hintergrundfenster zusammen - die Summe der Bewegungen bleibt aber exakt.
  static void OnRaw(IntPtr h) {
    uint size = 256;
    if (GetRawInputData(h, 0x10000003, rawBuf, ref size, HDR) == unchecked((uint)-1)) return;
    if (Marshal.ReadInt32(rawBuf, 0) != 0) return;                       // nur Maus
    int off = (int)HDR;
    if ((Marshal.ReadInt16(rawBuf, off) & 1) != 0) return;               // absolute Geraete (Stift, RDP)
    if (Marshal.ReadInt32(rawBuf, off + 20) == Magic) return;            // eigene Positionier-Bewegung
    int dx = Marshal.ReadInt32(rawBuf, off + 12), dy = Marshal.ReadInt32(rawBuf, off + 16);
    if (dx == 0 && dy == 0) return;
    lock (lk) {
      if (tracking) TrackTablet(dx, dy);
      else if (!onTablet && connected) TrackEdgePush(dx);
    }
    if (barPending) { barPending = false; EdgeBar.Progress(barScreen, barLeft, barY, barFrac); }   // optionale Anzeige
  }
  static bool barPending, barLeft; static int barY; static Rectangle barScreen; static double barFrac;

  // ---- Geraetegeometrie zur Kante s (Kante des PC-Monitors, an der das Geraet steht) ----
  // Das Geraet zeigt dem PC die gegenueberliegende Kante: PC links -> rechte Geraetekante, PC rechts -> linke.
  static int PcDir(int s) { return s == Left ? 1 : -1; }                   // Richtung zur PC-Kante (Geraet-x)
  static double FromEdge(int s) { return s == Left ? lw - 1 - predX : predX; }   // Abstand zur PC-Kante
  static double HeightFrac() { return predY / Math.Max(1, lh - 1); }

  // Auf dem Geraet: Position mitrechnen; an der Kante zur PC-Seite sofort zurueck.
  // ---- Echte Zeigerposition lesen und auswerten ----
  // moveSeq zaehlt Bewegungen des Nutzers, ownSeq die eigenen (markierten) Positionier-Bewegungen der Bridge.
  // Eine Messung ist nur gueltig, wenn sich waehrend der Abfrage keiner von beiden geaendert hat; "stabil" ist sie,
  // wenn zwei gueltige Messungen hintereinander dieselbe Stelle zeigen. Erst dann wird sie verwendet:
  //  - settling (nach dem Positionieren): Zeiger um die Differenz dorthin schieben, wo er laut Rechnung sein muss
  //  - sonst (Maus ruht seit PosIdleMs): Rechnung auf die echte Position setzen
  class Reading { public double X, Y; public long UserSeq, OwnSeq; public int Rot; }
  static long moveSeq, ownSeq, lastRawMoveMs, lastPosQueryMs; static int posQueryBusy;
  static Reading stableCandidate;     // letzte gueltige Messung (wartet auf eine zweite gleiche)
  // Abgefragt wird nur, wenn die Maus gerade ruht (waehrend der Bewegung waere jede Messung ohnehin ungueltig):
  // beim Nachschieben schon nach SettleIdleMs, sonst nach PosIdleMs und hoechstens 1x pro PosQueryEveryMs.
  // Nachschieben endet spaetestens SettleMaxMs nach dem Positionieren; danach gilt die echte Position.
  const int PosQueryEveryMs = 1000, PosIdleMs = 300, SettleIdleMs = 100, SettleMaxMs = 3000, SameReadingPx = 2, OnTargetPx = 4;
  // Zeiger-Eintrag des aktuell vorhandenen scrcpy-Mausgeraets (bei mehreren: das neueste); null, wenn es noch keinen gibt.
  // Die vorhandenen scrcpy-Geraete stehen im Event-Hub-Teil ("914: scrcpy"). Android fasst virtuelle Eingabegeraete
  // teils zu einem Geraet zusammen, das dann anders heisst (z. B. "Device 6: uinput-folio" mit "EventHub Devices:
  // [ 1 914 915 ]"). Gesucht wird darum das Android-Geraet, das ein scrcpy-Geraet enthaelt - nicht der Name.
  static Match CurrentMousePointer(string dump) {
    HashSet<string> hub = new HashSet<string>(), live = new HashSet<string>();
    foreach (Match e in Regex.Matches(dump, @"(?m)^\s*(\d+): scrcpy\s*$")) hub.Add(e.Groups[1].Value);
    foreach (Match d in Regex.Matches(dump, @"Device (\d+):[^\r\n]*\r?\n\s*EventHub Devices: \[([ 0-9]*)\]"))
      foreach (string id in d.Groups[2].Value.Split(new char[] { ' ' }, StringSplitOptions.RemoveEmptyEntries))
        if (hub.Contains(id)) live.Add(d.Groups[1].Value);
    foreach (Match d in Regex.Matches(dump, @"Device (\d+): scrcpy")) live.Add(d.Groups[1].Value);   // aeltere Android-Ausgaben
    Match best = null; int bestId = -1;
    foreach (Match h in Regex.Matches(dump, @"DeviceId\((\d+)\):[^D]*?MOUSE\) at \(([0-9.-]+), ([0-9.-]+)\)")) {
      int id = int.Parse(h.Groups[1].Value);
      if (live.Contains(h.Groups[1].Value) && id > bestId) { bestId = id; best = h; }
    }
    return best;
  }
  // Einmessen: Zustand 0 = nichts laeuft, 1 = Zeiger um calD verschoben (Messung hin steht aus),
  // 2 = Zeiger um -calD zurueckgeschoben (Messung zurueck steht aus)
  const int CalCounts = 150; const double CalMaxGain = 4.0, CalAgree = 0.03;
  // Direkt nach dem Einschalten des Displays verwirft Android einzelne Bewegungen - eine Messung dann faellt zu klein aus
  const int CalAfterDisplayOnMs = 5000;
  static int calStep, calD; static double calX0, calY0, calX1, calY1, calG1; static long calUserSeq;
  static void AbortCalibration() {                     // Nutzer bewegt die Maus oder verlaesst das Geraet: Verschiebung zuruecknehmen
    lock (lk) { if (calStep == 1 && onTablet && Captured()) MoveV(-calD); calStep = 0; }
  }
  // Senkrecht in kleinen Stuecken verschieben: hoechstens 200 px pro Ereignis, auch beim groessten zugelassenen Faktor -
  // sonst schneidet Android die Bewegung ab (~243 px) und die Messung faellt zu klein aus
  const int CalChunk = 50;
  static void MoveV(int counts) { int dir = Math.Sign(counts); for (int n = Math.Abs(counts); n > 0; n -= CalChunk) Move(0, dir * Math.Min(CalChunk, n)); }
  static void CheckPointer() {
    long now = clock.ElapsedMilliseconds;
    if (calStep != 0 && Interlocked.Read(ref moveSeq) != calUserSeq) AbortCalibration();
    if (settling && now - settleStartMs > SettleMaxMs) lock (lk) { settling = false; }
    long idle = now - lastRawMoveMs;
    bool due = ((settling || stableCandidate != null || calStep != 0) && idle >= SettleIdleMs) || (now - lastPosQueryMs >= PosQueryEveryMs && idle >= PosIdleMs);
    if (!due || Interlocked.CompareExchange(ref posQueryBusy, 1, 0) != 0) return;
    lastPosQueryMs = now;
    long user0 = Interlocked.Read(ref moveSeq), own0 = Interlocked.Read(ref ownSeq); string ser = Serial; int rotWas = rotation;
    ThreadPool.QueueUserWorkItem(delegate {
      try {
        // Drehung und Zeigerposition in EINER Abfrage: die Rohkoordinaten gehoeren zu genau dieser Drehung
        // Android behaelt fuer jede fruehere scrcpy-Sitzung einen Zeiger-Eintrag mit dessen letzter Position. Gezaehlt wird
        // nur der Eintrag des Mausgeraets, das es gerade gibt (siehe CurrentMousePointer).
        // Die Ausgabe endet bei "Input Dispatcher State at time of last ANR" (sed ...q; kein Dollarzeichen - dieser Code
        // steht in einem PowerShell-String, der es ersetzen wuerde): dieser Abschnitt ist ein alter Schnappschuss
        // mit veralteten Zeigerpositionen. Fehlte der aktuelle Eintrag kurz (z. B. nach dem Aufwecken), galt sonst die alte
        // Stelle als echt (gemessen: "steht bei 0,1599" - die Bridge schob den Zeiger dann falsch nach).
        string r = RunAdb("-s " + ser + " shell \"dumpsys window displays | grep -m1 -oE 'mCurrentRotation=ROTATION_[0-9]+'; dumpsys input 2>/dev/null | sed '/at time of last ANR/q' | grep -oE '^ *[0-9]+: scrcpy|^ *Device [0-9]+: .*|EventHub Devices: \\[[ 0-9]*\\]|DeviceId\\([0-9]+\\):[^D]*MOUSE\\) at \\([0-9.-]+, [0-9.-]+\\)'\"", 3000);
        Match mr = Regex.Match(r, @"ROTATION_(\d+)"), mt = CurrentMousePointer(r);
        if (!mr.Success || mt == null) return;
        int rot = (int.Parse(mr.Groups[1].Value) / 90) % 4;
        // gerade gedreht: Messung verwerfen. Die Drehung selbst meldet nur der Herzschlag (eine Quelle - sonst springt sie
        // zwischen dessen bis zu 1 s altem Wert und diesem hin und her)
        if (rot != rotWas) { lock (lk) { stableCandidate = null; } return; }
        double rx = double.Parse(mt.Groups[2].Value, CultureInfo.InvariantCulture), ry = double.Parse(mt.Groups[3].Value, CultureInfo.InvariantCulture);
        int nw = Math.Min(W0, H0), nh = Math.Max(W0, H0); double lx, ly;
        switch (rot) { case 1: lx = ry; ly = nw - rx; break; case 2: lx = nw - rx; ly = nh - ry; break; case 3: lx = nh - ry; ly = rx; break; default: lx = rx; ly = ry; break; }
        Reading m = new Reading { X = lx, Y = ly, UserSeq = user0, OwnSeq = own0, Rot = rot };
        lock (lk) {
          bool valid = onTablet && tracking && rot == rotation && Interlocked.Read(ref moveSeq) == user0 && Interlocked.Read(ref ownSeq) == own0;
          if (!valid) { stableCandidate = null; return; }                 // waehrend der Abfrage bewegt -> verwerfen
          Reading prev = stableCandidate;
          bool stable = prev != null && prev.UserSeq == user0 && prev.OwnSeq == own0 && prev.Rot == rot &&
                        Math.Abs(prev.X - lx) <= SameReadingPx && Math.Abs(prev.Y - ly) <= SameReadingPx;
          if (!stable) { stableCandidate = m; return; }                    // auf die zweite gleiche Messung warten
          stableCandidate = null;
          // ---- Einmessen (einmal pro Geraet): wie weit bewegt sich der Zeiger pro Maus-Count? ----
          // Zeiger ruht an einer bekannten Stelle -> um CalCounts senkrecht verschieben -> messen -> zurueckschieben ->
          // nochmals messen. Gespeichert wird nur, wenn Hin- und Rueckweg dasselbe ergeben (sonst hat Android Bewegungen
          // verworfen) - und nie kurz nach dem Einschalten des Displays.
          if (!settling && !gainCalibrated && clock.ElapsedMilliseconds - Interlocked.Read(ref displayOnSinceMs) >= CalAfterDisplayOnMs) {
            if (calStep == 0) {
              int d = ly > lh / 2 ? -CalCounts : CalCounts;
              if (CalCounts * CalMaxGain < (d < 0 ? ly : lh - 1 - ly)) {   // genug Platz, auch bei grossem Faktor
                calX0 = lx; calY0 = ly; calD = d; calUserSeq = Interlocked.Read(ref moveSeq); calStep = 1;
                predX = lx; predY = ly; MoveV(d); return;
              }
            } else if (calStep == 1) {
              calG1 = Math.Abs(ly - calY0) / Math.Abs(calD); calX1 = lx; calY1 = ly; calStep = 2;
              predX = lx; predY = ly; MoveV(-calD); return;
            } else {
              double g2 = Math.Abs(ly - calY1) / Math.Abs(calD), g = (calG1 + g2) / 2;
              calStep = 0; predX = lx; predY = ly;
              bool ok = calG1 > 0.5 && calG1 < CalMaxGain && g2 > 0.5 && g2 < CalMaxGain && Math.Abs(calG1 - g2) <= CalAgree * g
                        && Math.Abs(calX1 - calX0) <= 3 && Math.Abs(lx - calX0) <= 3;
              if (ok) {
                Gain = g; gainCalibrated = true; gainScrcpy = scrcpyVersion; gainDpi = scrcpyDpi; SaveSettings();
                Log(string.Format(CultureInfo.InvariantCulture, L("Geraet eingemessen: {0:F3} Pixel pro Maus-Count (hin {1:F3}, zurueck {2:F3}; Startwert war {3:F3})", "Device calibrated: {0:F3} pixels per mouse count (forth {1:F3}, back {2:F3}; default was {3:F3})"), g, calG1, g2, DefaultGain));
              } else Log(string.Format(CultureInfo.InvariantCulture, L("Einmessen verworfen (hin {0:F3}, zurueck {1:F3}) - neuer Versuch beim naechsten Ruhen", "Calibration discarded (forth {0:F3}, back {1:F3}) - retrying the next time the mouse rests"), calG1, g2));
              return;
            }
          }
          double ex = predX - lx, ey = predY - ly;
          if (settling) {
            if (Math.Abs(ex) <= OnTargetPx && Math.Abs(ey) <= OnTargetPx) { settling = false; predX = lx; predY = ly; return; }
            if (settleFixes >= MaxSettleFixes) {
              settling = false; Log(string.Format(CultureInfo.InvariantCulture, L("Geraetezeiger laesst sich nicht nachschieben - echte Position {0:F0},{1:F0} uebernommen", "Device pointer cannot be corrected - using real position {0:F0},{1:F0}"), lx, ly));
              predX = lx; predY = ly; return;
            }
            settleFixes++;
            Log(string.Format(CultureInfo.InvariantCulture, L("Geraetezeiger nachgeschoben: steht bei {0:F0},{1:F0}, Ziel {2:F0},{3:F0}", "Device pointer corrected: was at {0:F0},{1:F0}, target {2:F0},{3:F0}"), lx, ly, predX, predY));
            int cx = (int)Math.Round(ex / Gain), cy = (int)Math.Round(ey / Gain);
            while (cx != 0 || cy != 0) {                                    // in Schritten <= PosStep (Grenze pro Meldung)
              int sx = Math.Max(-PosStep, Math.Min(PosStep, cx)), sy = Math.Max(-PosStep, Math.Min(PosStep, cy));
              Move(sx, sy); cx -= sx; cy -= sy;
            }
          } else if (Math.Abs(ex) > 6 || Math.Abs(ey) > 6) {
            Log(string.Format(CultureInfo.InvariantCulture, L("Geraetezeiger abgeglichen: gerechnet {0:F0},{1:F0} -> echt {2:F0},{3:F0}", "Device pointer synced: computed {0:F0},{1:F0} -> real {2:F0},{3:F0}"), predX, predY, lx, ly));
            predX = Math.Max(0, Math.Min(lw - 1, lx)); predY = Math.Max(0, Math.Min(lh - 1, ly));
          }
        }
      } catch { } finally { Interlocked.Exchange(ref posQueryBusy, 0); wake.Set(); }
    });
  }

  static void TrackTablet(int dx, int dy) {
    Interlocked.Increment(ref moveSeq); lastRawMoveMs = clock.ElapsedMilliseconds;
    int s = entrySide;
    // "Scharf" wird die Rueckkehr nach dem Abstand VOR dieser Bewegung: ein schneller Rueckzug springt sonst in einem
    // einzigen Ereignis von 20 px auf 0 px, war nie "weiter als 8 px weg" und die Maus hing auf dem Geraet fest
    if (!armedTab) armedTab = FromEdge(s) > 8;
    predX = Math.Max(0, Math.Min(lw - 1, predX + dx * Gain));
    predY = Math.Max(0, Math.Min(lh - 1, predY + dy * Gain));
    double d = FromEdge(s);
    if (armedTab && dx * PcDir(s) > 0 && d <= 0) {
      tracking = false; returnReq = true; returnFrac = HeightFrac(); returnTicks = clock.ElapsedTicks;
      wake.Set();
    }
  }

  // Auf Windows: Weiterschieben an einem freien Monitorrand zaehlen (Zeiger steht still, Rohdaten laufen weiter)
  // Geste abgebrochen: Weg und Zeit beginnen von vorn, und die Rand-Anzeige geht im selben Moment zurueck (Druck 0)
  static void AbortPush() {
    if (pushCount > 0 && gestureFirst) {
      barPending = true; barFrac = 0;
      if (pushCount > FirstPushCounts / 3) Log(L("Geste abgebrochen nach ", "Gesture aborted after ") + pushCount + L(" Einheiten, ", " counts, ") + (lastPushMs - pushStartMs) + " ms");
    }
    pushCount = 0;
  }
  static void TrackEdgePush(int dx) {
    POINT p; GetCursorPos(out p);
    Rectangle b; int s = EdgeAt(p, dx, out b);
    long now = clock.ElapsedMilliseconds;
    // Zurueckgezogen, waehrend der Wechsel aufs dunkle Geraet schon vorgemerkt ist (es wacht noch auf): Vormerkung verwerfen
    if (darkPendingUntil >= 0 && (!darkB.Contains(p.X, p.Y) || (darkSide == Left ? p.X - darkB.Left : darkB.Right - 1 - p.X) > FirstPushSlackPx)) {
      darkPendingUntil = -1; pushCount = 0; barPending = true; barFrac = 0;
      Log(L("Zurueckgezogen - vorgemerkter Wechsel abgebrochen", "Pulled back - pending switch cancelled")); return;
    }
    // Bewusste Geste laeuft und der Zeiger ist noch (fast) am Rand: senkrechte Bewegung und kleines Zurueckrutschen des
    // Fingers zaehlen nicht mit, setzen den Fortschritt aber auch nicht auf null
    if (s == Unknown && pushCount > 0 && gestureSlow && now - lastPushMs <= FirstPushPauseMs && pushScreen.Contains(p.X, p.Y) &&
        (pushSide == Left ? p.X - pushScreen.Left : pushScreen.Right - 1 - p.X) <= FirstPushSlackPx && !ButtonsDown() && !Captured() && !sessionLocked) return;
    if (s == Unknown || ButtonsDown() || Captured() || sessionLocked || now < captureBlockedUntil) { AbortPush(); return; }
    // Art der Geste wird beim Start festgehalten: geht das Display mittendrin an (Aufwecken bei 60 %),
    // bleibt es eine bewusste Geste - inklusive der Erlaubnis fuer die anderen Raender
    bool newGesture = s != pushSide || b != pushScreen || now - lastPushMs > (gestureSlow ? FirstPushPauseMs : 300) || pushCount == 0;
    if (newGesture) { pushCount = 0; pushStartMs = now; wakeSent = false; gestureDark = !displayOn; gestureFirst = side == Unknown || gestureDark; gestureSlow = gestureFirst; }
    else if (gestureSlow && darkPendingUntil < 0 && now - lastPushMs > FirstPushIdleMs) {
      pushCount = Math.Min(pushCount, (int)(FirstPushCounts * FirstPushKeep)); pushStartMs = Math.Max(pushStartMs, now - (long)(FirstPushMinMs * FirstPushKeep));
    }
    // Festgelegt: nur genau diese Kante an genau diesem Monitor. Display aus = Seite offen (siehe Hauptschleife): jeder
    // freie Rand erlaubt, die bewusste Geste legt ihn neu fest
    bool isSide = s == side && b == sideScreen;
    if (side != Unknown && !isSide && !gestureDark) { AbortPush(); return; }
    bool dark = gestureDark, slow = gestureSlow;   // bewusste Geste mit Rand-Anzeige: Seite noch offen (auch: Display aus)
    long beatAge = now - Interlocked.Read(ref lastBeatMs);
    if (beatAge > (dark ? BeatTimeoutDarkMs : BeatGateMs)) { AbortPush(); return; }   // Geraet antwortet nicht -> nicht wechseln
    pushSide = s; pushScreen = b; lastPushMs = now; pushCount += Math.Abs(dx);
    // Bewusste Geste: Strecke UND Mindestdauer; der Fortschritt ist der kleinere der beiden Anteile
    double frac = slow ? Math.Min(pushCount / (double)FirstPushCounts, (now - pushStartMs) / (double)FirstPushMinMs)
                       : pushCount / (double)PushCounts;
    if (gestureFirst) { barPending = true; barScreen = b; barLeft = s == Left; barY = p.Y; barFrac = frac; }
    if (dark && !wakeSent && frac >= DarkWakeAt) {
      wakeSent = true; WakeTablet();           // die Seite wird erst beim Wechsel festgelegt - nach einem Abbruch bleibt sie offen
    }
    if (frac < 1 || enterReq) return;
    if (!DisplayReady()) {                     // Display noch nicht (lange genug) an
      if (dark && darkPendingUntil < 0) {      // nach dem Aufwecken: Wechsel vormerken, die Hauptschleife wechselt dann
        darkPendingUntil = now + DarkEnterWaitMs; darkSide = s; darkP = p; darkB = b;
        if (!wakeSent) { wakeSent = true; WakeTablet(); }
      }
      return;                                  // sonst: wer weiterdrueckt, wechselt, sobald es soweit ist
    }
    if (gestureFirst) Log(L("Geste vollstaendig: ", "Gesture complete: ") + pushCount + L(" Einheiten in ", " counts in ") + (now - pushStartMs) + " ms");
    pushCount = 0;
    enterReq = true; reqSide = s; reqP = p; reqB = b;
    wake.Set();
  }

  // ================= Verbindung =================
  static string RunAdb(string args, int timeoutMs) {
    try {
      ProcessStartInfo psi = new ProcessStartInfo(Adb, args);
      psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.RedirectStandardOutput = true; psi.RedirectStandardError = true;
      Process p = Process.Start(psi);
      Task<string> o = p.StandardOutput.ReadToEndAsync(), e = p.StandardError.ReadToEndAsync();
      if (!p.WaitForExit(timeoutMs)) { try { p.Kill(); } catch { } return ""; }
      return o.Result + e.Result;
    } catch { return ""; }
  }

  static bool PortOpen(string ip, int port, int timeoutMs) {
    using (TcpClient c = new TcpClient()) { try { return c.ConnectAsync(ip, port).Wait(timeoutMs) && c.Connected; } catch { return false; } }
  }

  static bool TryAdbConnect(string target) {
    string[] hp = target.Split(':');
    if (hp.Length != 2 || !AdbTunnel.Secure(target) || !AdbTunnel.Local(target) && !PortOpen(hp[0], int.Parse(hp[1]), 700)) return false;
    if (RunAdb("connect " + target, 8000).IndexOf("connected to", StringComparison.Ordinal) < 0) return false;
    Thread.Sleep(300);
    if (RunAdb("-s " + target + " shell getprop ro.serialno", 5000).Trim() == TabletSerial) return true;
    RunAdb("disconnect " + target, 5000);
    return false;
  }

  // Android waehlt den Port fuer kabelloses Debugging nach jedem Neustart von WLAN/Debugging zufaellig (30000-50000);
  // per mDNS wird der neue Port gemessen nicht gemeldet - die Portsuche (~3 s) findet ihn. Sie laeuft in den ersten
  // Minuten nach einem Ausfall alle 10 s, danach hoechstens 1x pro Minute (Netz nicht dauernd belasten). Ist das Geraet
  // gar nicht erreichbar (WLAN aus, schlaeft), zaehlt das nicht als Suchlauf - sonst wartete die Bridge nach dem
  // Wiederkommen bis zu einer Minute (gemessen 41-71 s statt ~3 s).
  const int ScanEveryFastMs = 10000, ScanEverySlowMs = 60000;
  // Ping wirft eine Ausnahme statt "nicht erreichbar", wenn der PC selbst kein Netz hat (WLAN getrennt) - dann ist das
  // Geraet eben nicht erreichbar (sonst lief die Suche ohne Pause in einer Schleife: gemessen 72 Fehlerzeilen in 8 s)
  static bool Reachable(string ip) {
    try { return new System.Net.NetworkInformation.Ping().Send(ip, 800).Status == System.Net.NetworkInformation.IPStatus.Success; }
    catch { return false; }
  }
  static long lastScanMs = -1000000;
  static string ScanForPort(string ip) {
    long now = clock.ElapsedMilliseconds;
    if (now - lastScanMs < (now < fastRetryUntil ? ScanEveryFastMs : ScanEverySlowMs)) return null;
    if (!PortOpen(ip, 5555, 300) && !Reachable(ip)) return null;
    lastScanMs = now;
    for (int start = 30000; start < 50000 && running; start += 2500) {
      List<TcpClient> cs = new List<TcpClient>(); List<Task> ts = new List<Task>();
      for (int port = start; port < start + 2500; port++) {
        TcpClient c = new TcpClient(); cs.Add(c);
        try { ts.Add(c.ConnectAsync(ip, port)); } catch { ts.Add(null); }
      }
      Thread.Sleep(600);
      List<int> open = new List<int>();
      for (int i = 0; i < cs.Count; i++) {
        if (ts[i] != null && ts[i].Status == TaskStatus.RanToCompletion) open.Add(start + i);
        try { cs[i].Close(); } catch { }
      }
      foreach (int port in open) if (TryAdbConnect(ip + ":" + port)) return ip + ":" + port;
    }
    return null;
  }

  // "_adb-tls-connect" = Debugging ueber WLAN. "_adb._tcp" = fester Port 5555: unverschluesselt, darum nur die Adresse
  // daraus nehmen (Suche nach dem Tunnel) - so bleibt das Geraet auch nach einem Wechsel der IP-Adresse auffindbar.
  static bool IsConnectService(string line) { return line.IndexOf("_adb-tls-connect", StringComparison.Ordinal) >= 0; }

  // Einmalige Umstellung aelterer Einrichtungen vom unverschluesselten Port 5555: darueber wird nur "Debugging ueber WLAN"
  // eingeschaltet, alles Weitere (auch die Schluessel des Tunnels) laeuft dann ueber dessen verschluesselte Verbindung.
  static string UpgradeFrom5555(string ip) {
    string raw = ip + ":5555"; int port = 0;
    if (!PortOpen(ip, 5555, 700) || RunAdb("connect " + raw, 8000).IndexOf("connected to", StringComparison.Ordinal) < 0) return null;
    Thread.Sleep(300);
    if (RunAdb("-s " + raw + " shell getprop ro.serialno", 5000).Trim() == TabletSerial) {
      RunAdb("-s " + raw + " shell settings put global adb_wifi_enabled 1", 5000);
      for (int i = 0; i < 8 && port == 0; i++) {
        Thread.Sleep(500); Match m = Regex.Match(RunAdb("-s " + raw + " shell dumpsys adb", 5000), @"tls_port=(\d+)"); if (m.Success) port = int.Parse(m.Groups[1].Value);
      }
    }
    RunAdb("disconnect " + raw, 5000);
    Log(L("Umstellung auf verschluesselte Verbindung: Port ", "Switching to an encrypted connection: port ") + port);
    return port > 0 && TryAdbConnect(ip + ":" + port) ? ip + ":" + port : null;
  }

  // Suche: verschluesselter Tunnel (fester Port, auch im Hotspot) -> schon verbunden -> letzte Adresse -> mDNS -> USB -> Portsuche
  static string FindTablet() {
    if (TabletSerial == "") return null;                 // noch nicht gekoppelt (Assistent im Tray-Menue)
    AdbTunnel.FastMode();
    List<string> hosts = new List<string>(), told = new List<string>();
    string last = File.Exists(LastFile) ? File.ReadAllText(LastFile).Trim() : "";
    foreach (string line in RunAdb("mdns services", 5000).Split('\n')) {
      if (line.IndexOf("adb-" + TabletSerial, StringComparison.Ordinal) < 0 || line.IndexOf("pairing", StringComparison.Ordinal) >= 0) continue;
      Match m = Regex.Match(line, @"\d+\.\d+\.\d+\.\d+:\d+");
      if (!m.Success || m.Value.StartsWith("0.0.0.0")) continue;
      hosts.Add(m.Value.Split(':')[0]); if (IsConnectService(line)) told.Add(m.Value);
    }
    if (last.Contains(":")) hosts.Add(last.Split(':')[0]);
    // Das ganze (private) Netz nur in der ersten Zeit nach einem Ausfall oft absuchen, danach hoechstens einmal pro Minute
    bool sweep = clock.ElapsedMilliseconds < fastRetryUntil || clock.ElapsedMilliseconds - lastSweepMs > ScanEverySlowMs; if (sweep) lastSweepMs = clock.ElapsedMilliseconds;
    string tunnel = AdbTunnel.Open(TabletSerial, hosts, sweep);
    if (tunnel != null && TryAdbConnect(tunnel)) return tunnel;
    // Sonst schon verbunden: WLAN-Verbindung (ip:port) vor USB bevorzugen; faellt WLAN aus, bleibt USB als Ersatz. Eine abgerissene
    // Verbindung fuehrt adb noch eine Weile als "device", jede Frage daran haengt 5 s: erst den Port pruefen.
    string usb = null;
    foreach (string line in RunAdb("devices", 5000).Split('\n')) {
      string[] t = line.Trim().Split(new char[] { '\t', ' ' }, StringSplitOptions.RemoveEmptyEntries);
      if (t.Length != 2 || t[1] != "device" || AdbTunnel.Local(t[0]) || !AdbTunnel.Secure(t[0])) continue;
      string[] hp = t[0].Split(':'); if (hp.Length == 2 && !PortOpen(hp[0], int.Parse(hp[1]), 700)) continue;
      if (RunAdb("-s " + t[0] + " shell getprop ro.serialno", 5000).Trim() != TabletSerial) continue;
      if (hp.Length == 2) return t[0];
      usb = t[0];
    }
    if (last.Contains(":") && TryAdbConnect(last)) return last;
    foreach (string t in told) if (TryAdbConnect(t)) return t;
    if (usb != null) return usb;                // WLAN nicht erreichbar, aber per USB angesteckt
    if (!AdbTunnel.Known(TabletSerial)) foreach (string h in new HashSet<string>(hosts)) { string t = UpgradeFrom5555(h); if (t != null) return t; }
    string seen = AdbTunnel.LastHost(TabletSerial); if (seen == "" && last.Contains(":")) seen = last.Split(':')[0];
    return seen != "" ? ScanForPort(seen) : null;
  }

  // Steht der Tunnel noch nicht, ihn ueber die gerade gefundene sichere Verbindung einrichten und gleich benutzen.
  // null: adb am Geraet startet dafuer neu, der naechste Versuch (in 2 s) macht weiter.
  static long setupAfterMs = -1, lastSweepMs = -1000000;
  static string UseTunnel(string t) {
    if (AdbTunnel.Local(t) || clock.ElapsedMilliseconds < setupAfterMs) return t;
    string r = AdbTunnel.Setup(TabletSerial, t);
    if (r == "neu") { fastRetryUntil = clock.ElapsedMilliseconds + FastRetryWindowMs; return null; }
    if (r != "bereit") { Log("Tunnel: " + r); setupAfterMs = clock.ElapsedMilliseconds + 600000; return t; }
    string tunnel = AdbTunnel.Open(TabletSerial, new string[0], false);
    return tunnel != null && TryAdbConnect(tunnel) ? tunnel : t;
  }

  // Seriennummer des Geraets, mit dem die aktuelle Verbindung besteht. Weicht sie vom gekoppelten Geraet ab
  // (im Assistenten ein anderes gewaehlt), trennt die Hauptschleife und verbindet mit dem neuen.
  static volatile string connectedSerial = "";
  static bool TryConnect() {
    string want = TabletSerial;                          // gilt fuer diesen Versuch, auch wenn waehrenddessen neu gekoppelt wird
    string t = FindTablet();
    if (t != null) t = UseTunnel(t);
    if (t == null) return false;
    Serial = t; connectedSerial = want;
    if (t.Contains(":") && !AdbTunnel.Local(t)) try { File.WriteAllText(LastFile, t); } catch { }   // nur WLAN-Adressen merken (fuer die Portsuche)
    if (TabletModel == "") { TabletModel = RunAdb("-s " + t + " shell getprop ro.product.model", 5000).Trim(); SaveSettings(); }
    Match m = Regex.Match(RunAdb("-s " + t + " shell wm size", 5000), @"Physical size: (\d+)x(\d+)");
    if (m.Success) { W0 = int.Parse(m.Groups[1].Value); H0 = int.Parse(m.Groups[2].Value); }
    RunAdb("-s " + t + " push \"" + NotifFile + "\" /data/local/tmp/tb_notif.sh", 10000);
    RunAdb("-s " + t + " push \"" + BeatFile + "\" /data/local/tmp/tb_beat.sh", 10000);
    RunAdb("-s " + t + " push \"" + WakeFile + "\" /data/local/tmp/tb_wake.sh", 10000);
    // Mausbeschleunigung auf dem Geraet aus: nur so bewegt sich der Zeiger linear und die mitgerechnete Position stimmt
    string accel = RunAdb("-s " + t + " shell settings get system mouse_pointer_acceleration_enabled", 5000).Trim();
    if (accel != "0") RunAdb("-s " + t + " shell settings put system mouse_pointer_acceleration_enabled 0", 5000);
    Log(L("Verbunden mit ", "Connected to ") + (TabletModel != "" ? TabletModel + " " : L("Geraet ", "device ")) + t + (accel == "0" ? "" : L(" (Mausbeschleunigung auf dem Geraet ausgeschaltet)", " (mouse acceleration on the device turned off)")) + (gainCalibrated ? "" : L(" - wird beim ersten Wechsel eingemessen", " - will be calibrated on the first switch")));
    failedStarts = 0; lastStart = -100000;
    StartHeartbeat();
    connected = true;
    ThreadPool.QueueUserWorkItem(delegate { Thread.Sleep(1500); HideDebugNote(); });   // Android postet sie kurz nach dem Verbinden
    SetSideAfterConnect(want);
    return true;
  }
  static void SetSideAfterConnect(string serial) {
    Rectangle b; long lost = Interlocked.Exchange(ref sideLostMs, -1);
    if (side != Unknown && lost >= 0 && clock.ElapsedMilliseconds - lost <= SideKeepMs && sideSerial == serial && !sessionLocked &&
        FindDevice(sideDevice, out b) && EdgeIsOuter(side, b))
      SetSide(side, b, L("nach kurzem Verbindungsabbruch beibehalten", "kept after a short connection loss"));
    else SetSide(Unknown, Rectangle.Empty, L("neue Verbindung - erstes Durchdruecken legt sie fest", "new connection - the first deliberate push sets it"));
  }

  static void Disconnect(string why) {
    Log(L("Verbindung verloren (", "Connection lost (") + why + L(") - warte auf das Geraet", ") - waiting for the device"));
    lock (lk) { tracking = false; enterReq = false; }
    onTablet = false;
    StopHeartbeat();
    try { if (scr != null && !scr.HasExited) scr.Kill(); } catch { }
    scr = null; hwnd = IntPtr.Zero;
    if (Serial != null) RunAdb("disconnect " + Serial, 5000);
    sideSerial = connectedSerial; Interlocked.Exchange(ref sideLostMs, clock.ElapsedMilliseconds);   // siehe SideKeepMs
    connected = false;
    fastRetryUntil = clock.ElapsedMilliseconds + FastRetryWindowMs;
    UpdateStatus();
  }

  static System.Threading.Timer snoozeTimer;
  static void HideDebugNote() {
    string s = Serial;
    if (!HideDebugNotification || !connected || s == null) return;
    RunAdb("-s " + s + " shell sh /data/local/tmp/tb_notif.sh " + SnoozeMs, 8000);
  }

  // Lebenszeichen: das Geraet schickt alle 250 ms eine Zeile. Bleibt sie aus (WLAN aus, Standby, weg),
  // merkt die Bridge das in ~1 s statt erst nach dem TCP-Timeout von adb/scrcpy.
  static void StartHeartbeat() {
    StopHeartbeat();
    // tb_beat.sh raeumt seinen Vorgaenger selbst ab (siehe Skript in der PowerShell-Kopfzeile)
    Interlocked.Exchange(ref lastBeatMs, clock.ElapsedMilliseconds + 2000);   // Anlaufzeit fuer adb
    displayOn = true;
    ProcessStartInfo psi = new ProcessStartInfo(Adb, "-s " + Serial + " shell sh /data/local/tmp/tb_beat.sh");
    psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.RedirectStandardOutput = true; psi.RedirectStandardError = true;
    Process p = Process.Start(psi);
    p.OutputDataReceived += delegate(object s, DataReceivedEventArgs e) {
      if (e.Data == null) return;
      // kurz nach einer Aufweck-Bestaetigung koennen noch aeltere "Display aus"-Zeilen eintreffen -> ignorieren
      bool staleOff = !e.Data.Trim().StartsWith("2") && clock.ElapsedMilliseconds - Interlocked.Read(ref wakeConfirmedMs) < 600;
      if (!staleOff) ParseState(e.Data);
      Interlocked.Exchange(ref lastBeatMs, clock.ElapsedMilliseconds);
    };
    p.ErrorDataReceived += delegate(object s, DataReceivedEventArgs e) { };
    p.BeginOutputReadLine(); p.BeginErrorReadLine();
    beat = p;
  }
  static void StopHeartbeat() { try { if (beat != null && !beat.HasExited) beat.Kill(); } catch { } beat = null; }

  // Zeile "Display-Zustand Drehung" vom Geraet auswerten (Zustand 2 = an; Drehung in Grad 0/90/180/270)
  static long wakeConfirmedMs = -100000, displayOnSinceMs = 0;   // seit wann das Display an ist (fuer das Einmessen)
  // Direkt nach dem Einschalten des Displays verarbeitet Android Mausbewegungen noch kurz mit der alten Display-
  // Ausrichtung: Positionier-Bewegungen landeten gemessen um 90 Grad gedreht (Zeiger in der Mitte oder auf der falschen
  // Seite), wenn sie weniger als ~105 ms nach der "an"-Meldung kamen; ab ~110 ms immer richtig. Darum wechselt die Maus
  // erst, wenn das Display seit InputSettleMs an ist - bis dahin bleibt sie am Rand (die Hand drueckt ohnehin weiter).
  const int InputSettleMs = 250;
  static bool DisplayReady() { return displayOn && clock.ElapsedMilliseconds - Interlocked.Read(ref displayOnSinceMs) >= InputSettleMs; }
  static void ParseState(string line) {
    string[] t = line.Trim().Split(new char[] { ' ' }, StringSplitOptions.RemoveEmptyEntries);
    bool on = t.Length == 0 || t[0] == "2";        // ohne Angabe wie "an" behandeln
    if (on && !displayOn) Interlocked.Exchange(ref displayOnSinceMs, clock.ElapsedMilliseconds);
    displayOn = on;
    int deg;                                       // Drehung nur bei eingeschaltetem Display uebernehmen
    if (displayOn && t.Length > 1 && int.TryParse(t[1], out deg) && deg >= 0 && deg % 90 == 0) rotation = (deg / 90) % 4;
  }

  // Geraetedisplay einschalten (im Hintergrund); meldet das Skript "an", gilt das zugleich als frisches Lebenszeichen
  static void WakeTablet() {
    string s = Serial; long t0 = clock.ElapsedMilliseconds;
    ThreadPool.QueueUserWorkItem(delegate {
      string r = RunAdb("-s " + s + " shell sh /data/local/tmp/tb_wake.sh", 4000).Trim();
      bool on = r.StartsWith("2");
      if (on) { ParseState(r); Interlocked.Exchange(ref lastBeatMs, clock.ElapsedMilliseconds); Interlocked.Exchange(ref wakeConfirmedMs, clock.ElapsedMilliseconds); wake.Set(); }
      Log(L("Geraet aufgeweckt: ", "Device woken: ") + (on ? L("Display an nach ", "display on after ") + (clock.ElapsedMilliseconds - t0) + L(" ms, Drehung ", " ms, rotation ") + rotation : L("keine Bestaetigung (", "no confirmation (") + r + ")"));
    });
  }

  // true = Geraet antwortet nicht mehr; ist die Maus gerade dort, kommt sie sofort zurueck
  static bool CheckHeartbeat() {
    long since = clock.ElapsedMilliseconds - Interlocked.Read(ref lastBeatMs);
    if (since <= (displayOn ? BeatTimeoutMs : BeatTimeoutDarkMs) && beat != null && !beat.HasExited) return false;
    if (onTablet) {
      double f; lock (lk) { f = HeightFrac(); returnTicks = clock.ElapsedTicks; }
      ReturnToPc(f, true);
    }
    Disconnect(beat == null || beat.HasExited ? L("Lebenszeichen-Verbindung beendet", "heartbeat connection ended") : L("seit ", "no heartbeat for ") + since + L(" ms kein Lebenszeichen", " ms"));
    return true;
  }

  // ================= scrcpy =================
  // scrcpy (SDL) legt seinen unsichtbaren Zeiger in der Skalierung des Hauptmonitors beim Start an. Wird diese
  // danach kleiner (z. B. Deckel zu: nur noch der 100-%-Monitor statt 150 %), zeigt Windows den "unsichtbaren"
  // Zeiger mit sichtbaren Pixeln an (gemessen: 231 Pixel). Darum scrcpy bei geaenderter Skalierung einmal neu starten.
  static int scrcpyDpi; static volatile bool scrcpyRestartPending; static string scrcpyRestartWhy = "";
  [DllImport("user32.dll")] static extern IntPtr MonitorFromPoint(POINT p, uint flags);
  [DllImport("shcore.dll")] static extern int GetDpiForMonitor(IntPtr m, int type, out uint x, out uint y);
  static int PrimaryDpi() {
    try { POINT o; o.X = 0; o.Y = 0; uint x, y; return GetDpiForMonitor(MonitorFromPoint(o, 1), 0, out x, out y) == 0 ? (int)x : 0; }
    catch { return 0; }
  }
  static void RestartScrcpyIfDpiChanged() {
    if (!scrcpyRestartPending || onTablet || scr == null) return;
    scrcpyRestartPending = false;
    Log(L("scrcpy wird neu gestartet (", "Restarting scrcpy (") + scrcpyRestartWhy + ")");
    try { if (!scr.HasExited) scr.Kill(); } catch { }
    lastStart = Environment.TickCount - 3000; failedStarts = 0;
  }
  static bool EnsureScrcpy() {
    if (scr != null && !scr.HasExited && hwnd != IntPtr.Zero && IsWindow(hwnd)) {
      if (Environment.TickCount - lastStart > 30000) failedStarts = 0;
      return true;
    }
    if (Environment.TickCount - lastStart < 3000) return false;
    if ((scr != null || failedStarts > 0) && (++failedStarts >= 3 || RunAdb("-s " + Serial + " get-state", 5000).Trim() != "device")) {
      Disconnect(L("scrcpy beendet", "scrcpy exited")); return false;
    }
    lastStart = Environment.TickCount;
    try { if (scr != null && !scr.HasExited) scr.Kill(); } catch { }
    hwnd = IntPtr.Zero;
    IntPtr fgBefore = GetForegroundWindow();
    ProcessStartInfo psi = new ProcessStartInfo(Scrcpy,
      "--serial=" + Serial + " --no-video --no-audio --keyboard=uhid --mouse=uhid --no-clipboard-autosync --window-borderless" +
      " --window-title=" + Title + " --window-x=-3000 --window-y=0 --window-width=" + WinSize + " --window-height=" + WinSize);
    psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.WorkingDirectory = Dir;
    psi.RedirectStandardOutput = true; psi.RedirectStandardError = true;
    // SDL3 aktiviert ein neues Fenster beim Anzeigen. Das unsichtbare scrcpy-Fenster nahm sich so bei jedem Start
    // (auch nach jedem Wiederverbinden) den Vordergrund, fing die Maus ein und zog den Zeiger nach links oben.
    // Mit diesem SDL-Hinweis (wird aus der Umgebung gelesen) bleibt der Vordergrund beim Nutzer.
    psi.EnvironmentVariables["SDL_WINDOW_ACTIVATE_WHEN_SHOWN"] = "0";
    scr = Process.Start(psi);
    NoThrottling(scr.Handle);                    // scrcpy faengt die Maus ein - auch im Akkubetrieb ohne Drosselung
    DataReceivedEventHandler h = delegate(object s, DataReceivedEventArgs e) {
      if (e.Data == null) return;
      NoteScrcpyVersion(e.Data);
      if (e.Data.IndexOf("INFO", StringComparison.Ordinal) < 0) Log("scrcpy: " + e.Data);
    };
    scr.OutputDataReceived += h; scr.ErrorDataReceived += h;
    scr.BeginOutputReadLine(); scr.BeginErrorReadLine();
    // Im 1-ms-Takt suchen (timeBeginPeriod(1) gilt fuer die ganze Bridge): SDL legt das Fenster unsichtbar an und
    // zeigt es erst 25-65 ms spaeter - so wird es meist schon vorher zum Werkzeugfenster (siehe HideFromTaskbar)
    long until = clock.ElapsedMilliseconds + 15000;
    while (!scr.HasExited && (hwnd = FindWindow(null, Title)) == IntPtr.Zero && clock.ElapsedMilliseconds < until) Thread.Sleep(1);
    if (hwnd == IntPtr.Zero) { Log(L("scrcpy-Fenster nicht gefunden", "scrcpy window not found")); return false; }
    HideFromTaskbar(hwnd);
    scrcpyDpi = PrimaryDpi(); scrcpyRestartPending = false; scrcpyFresh = true;
    CheckGainDpi();
    Park();
    HideOnScreenKeyboard(Serial);
    // Ein neu gestartetes scrcpy-Fenster nimmt sich gern den Vordergrund - dann bekaeme es alle Mausbewegungen
    // und schickte sie parallel ans Geraet. Vordergrund sofort zurueckgeben.
    if (fgBefore != IntPtr.Zero && fgBefore != hwnd && IsWindow(fgBefore)) lastOtherFg = fgBefore;
    KeepScrcpyInBackground();
    return true;
  }

  // Das unsichtbare scrcpy-Fenster darf nie in der Taskleiste erscheinen. Windows meldet ein normales Fenster der
  // Taskleiste, sobald es sichtbar wird; wird es erst danach zum Werkzeugfenster, meldet es beim Schliessen nichts
  // mehr - der Knopf "scrcpy" blieb dann als leeres Fenster stehen (gemessen: bei etwa jedem zweiten Start, also auch
  // nach jedem Wiederverbinden, z. B. nach dem Standby). Darum: noch unsichtbar -> sofort Werkzeugfenster; schon
  // sichtbar -> verstecken, umstellen, zeigen. Danach einen trotzdem angelegten Knopf ausdruecklich entfernen - sofort
  // und nach 2 s, weil die Taskleiste ihre Meldungen verzoegert abarbeitet.
  [ComImport, Guid("56FDF342-FD6D-11d0-958A-006097C9A090"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  interface ITaskbarList { void HrInit(); void AddTab(IntPtr h); void DeleteTab(IntPtr h); void ActivateTab(IntPtr h); void SetActiveAlt(IntPtr h); }
  [ComImport, Guid("56FDF344-FD6D-11d0-958A-006097C9A090")] class TaskbarListObject { }
  static void HideFromTaskbar(IntPtr h) {
    if (IsWindowVisible(h)) ShowWindow(h, 0);
    SetWindowLong(h, -20, (GetWindowLong(h, -20) | 0x80 | 0x80000) & ~0x40000);   // Werkzeugfenster, geschichtet, kein App-Fenster
    SetLayeredWindowAttributes(h, 0, 1, 2);                                          // Alpha 1: unsichtbar, nimmt aber Eingaben an
    ShowWindow(h, 4);
    Thread t = new Thread(delegate() {
      try {
        ITaskbarList tl = (ITaskbarList)new TaskbarListObject(); tl.HrInit();
        tl.DeleteTab(h); Thread.Sleep(2000); tl.DeleteTab(h);
        Marshal.ReleaseComObject(tl);
      } catch { }
    });
    t.IsBackground = true; t.SetApartmentState(ApartmentState.STA); t.Start();
  }

  // Die PC-Tastatur ist fuer das Geraet eine echte Hardware-Tastatur (UHID). Damit beim Tippen nicht zusaetzlich
  // die Bildschirmtastatur aufgeht: "Bildschirmtastatur bei physischer Tastatur anzeigen" aus (wirkt nur, solange
  // eine Hardware-Tastatur verbunden ist) und die Tastatur-App einmal neu starten - Gboard merkt sich sonst den
  // Zustand von vor dem Verbinden und zeigt weiter die volle Tastatur. Android startet sie beim naechsten Textfeld neu.
  static void HideOnScreenKeyboard(string t) {
    ThreadPool.QueueUserWorkItem(delegate {
      Thread.Sleep(500);                            // UHID-Tastatur ist kurz nach dem Fenster angemeldet
      string v = RunAdb("-s " + t + " shell settings get secure show_ime_with_hard_keyboard", 5000).Trim();
      if (v != "0") {
        RunAdb("-s " + t + " shell settings put secure show_ime_with_hard_keyboard 0", 5000);
        Log(L("Bildschirmtastatur bei Hardware-Tastatur auf dem Geraet ausgeschaltet", "On-screen keyboard while a hardware keyboard is connected turned off on the device"));
      }
      Match ime = Regex.Match(RunAdb("-s " + t + " shell settings get secure default_input_method", 5000), @"^\s*([\w.]+)/");
      if (ime.Success) RunAdb("-s " + t + " shell am force-stop " + ime.Groups[1].Value, 5000);
    });
  }

  // Solange die Maus auf Windows ist, darf das scrcpy-Fenster nie im Vordergrund sein
  static IntPtr lastOtherFg = IntPtr.Zero;
  static void KeepScrcpyInBackground() {
    IntPtr fg = GetForegroundWindow();
    if (fg != IntPtr.Zero && fg != hwnd) { lastOtherFg = fg; return; }
    if (fg != hwnd || hwnd == IntPtr.Zero) { giveBackLogged = false; return; }
    bool ok = GiveBackFocus(lastOtherFg);
    // eine Zeile pro Vorfall (frueher bis zu 170 Zeilen, wenn die Rueckgabe hing)
    if (!giveBackLogged) Log(ok ? L("scrcpy hatte den Vordergrund ohne Wechsel aufs Geraet - zurueckgegeben", "scrcpy took the foreground without a switch to the device - given back")
                                : L("scrcpy hat den Vordergrund - Rueckgabe abgelehnt, versuche weiter", "scrcpy has the foreground - give-back refused, retrying"));
    giveBackLogged = !ok;
  }
  static bool giveBackLogged = false;


  // ================= Wechsel =================
  // Geraetezeiger an die Kante zur PC-Seite setzen, auf relativer Hoehe frac (0 = oben, 1 = unten), passend
  // zur aktuellen Drehung.
  static void PositionPointer(double frac) {
    int rot = rotation;
    lock (lk) { tracking = false; entryRotation = rot; lw = rot % 2 == 1 ? Math.Max(W0, H0) : Math.Min(W0, H0); lh = rot % 2 == 1 ? Math.Min(W0, H0) : Math.Max(W0, H0); }
    double x, y; PlaceAt(entrySide, Inset * Gain, Math.Max(0, Math.Min(1, frac)) * (lh - 1), out x, out y);
    lock (lk) { predX = x; predY = y; }
    BeginSettling();
  }

  // Die eine Positionier-Logik fuer alle Faelle. Bezugspunkt ist die UNTERE Ecke auf der PC-Seite: Android stoppt
  // den Zeiger am Rand, dort steht er also immer exakt - und genau dort parkt er auch beim Verlassen (der Pfeil
  // ragt nach unten aus dem Bild). Von dort ZUERST senkrecht am Rand hinauf auf die Hoehe y, DANN waagerecht auf
  // den Abstand fromEdge: Steht das Geraet links vom PC, ragt der Pfeil am rechten Rand aus dem Bild - der Weg nach
  // oben ist dann praktisch unsichtbar, man sieht nur, wie der Zeiger auf der Eintrittshoehe vom Rand hereinkommt.
  // (Vorher erst waagerecht: der Pfeil war schon im Bild und fuhr sichtbar aus der Ecke nach oben.)
  // Alle Wege laufen an den Kanten entlang, nie quer ueber den Bildschirm. Ob Android jede Bewegung umgesetzt hat,
  // wird danach geprueft (siehe "Pruefen statt annehmen") - kein blindes Wiederholen nach festen Zeiten mehr.
  static int CornerSteps() { return (int)Math.Ceiling(Math.Max(lw, lh) / (PosStep * Gain)) + 1; }   // reicht fuer jede Seite
  static void ToCorner(int s) { int dir = PcDir(s), n = CornerSteps(); for (int i = 0; i < n; i++) Move(PosStep * dir, PosStep); }
  static void PlaceAt(int s, double fromEdge, double y, out double ax, out double ay) {
    int dir = PcDir(s);
    ToCorner(s);
    int cx = (int)Math.Round(Math.Max(0, fromEdge) / Gain), cy = (int)Math.Round(Math.Max(0, lh - 1 - y) / Gain), sx = cx, sy = cy;
    while (cy > 0) { int step = Math.Min(PosStep, cy); Move(0, -step); cy -= step; }
    while (cx > 0) { int step = Math.Min(PosStep, cx); Move(-step * dir, 0); cx -= step; }
    ax = s == Left ? Math.Max(0, lw - 1 - sx * Gain) : Math.Min(lw - 1, sx * Gain);
    ay = Math.Max(0, lh - 1 - sy * Gain);
  }

  // ---- Pruefen statt annehmen ----
  // Direkt nach dem Aufwecken verarbeitet Android nicht jede Bewegung (Positionier-Bewegungen gehen verloren). Darum
  // liest die Bridge nach jedem Positionieren die echte Position (dumpsys input, ~0,1 s pro Abfrage). Eine Messung zaehlt
  // nur, wenn sich waehrend der Abfrage nichts bewegt hat und zwei Abfragen hintereinander dasselbe zeigen - dann hat
  // Android alles verarbeitet. Solange "settling" laeuft, wird der Zeiger dorthin geschoben, wo er laut Rechnung sein
  // muss (inklusive der Bewegungen des Nutzers seit dem Eintritt); danach gilt umgekehrt die echte Position.
  static bool settling;               // nach dem Positionieren: noch nicht bestaetigt
  static int settleFixes;             // Korrekturen in diesem Durchgang
  const int MaxSettleFixes = 4;
  static long settleStartMs;
  static void BeginSettling() { lock (lk) { settling = true; settleFixes = 0; stableCandidate = null; calStep = 0; settleStartMs = clock.ElapsedMilliseconds; } }

  // Einfangen: scrcpy 5 (SDL3) faengt die Maus durch blosses Aktivieren nur beim ersten Mal nach seinem Start ein; danach
  // braucht es einen Klick ins Fenster. Diesen Klick verbraucht scrcpy selbst zum Einfangen - er kommt nicht am Geraet an
  // (gemessen: 0 Klick-Ereignisse in 8 Wechseln; eingefangen 15-29 ms nach dem Klick). Ein Klick bei SCHON eingefangener
  // Maus ginge dagegen ans Geraet. Darum: beim ersten Wechsel nach dem scrcpy-Start FocusCaptureMs auf das Einfangen
  // durch Aktivieren warten, danach nur kurz (FocusCheckMs) nachsehen und dann klicken. (Mit scrcpy 3.3.4/SDL2 fing
  // schon das Aktivieren ein; das Warten von 40 ms bei jedem Wechsel kostete mit scrcpy 5 rund 100 ms pro Eintritt.)
  const int FocusCaptureMs = 40, FocusCheckMs = 2;
  static bool scrcpyFresh = true;     // seit dem scrcpy-Start noch nicht eingefangen
  static bool clickedToCapture;
  static void EnterTablet(int s, POINT p, Rectangle b) {
    long t0 = clock.ElapsedTicks;
    entrySide = s;
    double frac = ScreenFrac(b, p);
    prevFg = GetForegroundWindow();
    enterBounds = b; enterDevice = DeviceOf(b);
    // unsichtbares scrcpy-Fenster um den Zeiger zentrieren, aktivieren und - wenn das allein nicht einfaengt - dort
    // anklicken (siehe FocusCaptureMs). Der Zeiger bleibt dabei stehen (kein sichtbarer Ruecksprung vom Rand).
    // Geklickt wird nur auf das scrcpy-Fenster und nur, solange die Maus noch nicht eingefangen ist.
    int cx = p.X;
    PlaceWindow(cx, p.Y);
    bool ok = false; clickedToCapture = false;
    for (int attempt = 0; attempt < 2 && !ok; attempt++) {
      Focus(hwnd); SetCursorPos(cx, p.Y);
      // nur klicken, wenn wirklich das scrcpy-Fenster unter dem Zeiger liegt - nie ein fremdes Fenster anklicken
      POINT cp; cp.X = cx; cp.Y = p.Y;
      if (GetAncestor(WindowFromPoint(cp), 2) != hwnd) { PlaceWindow(cx, p.Y); Thread.Sleep(2); continue; }
      int wait = scrcpyFresh ? FocusCaptureMs : FocusCheckMs;
      for (int i = 0; i < wait && !(ok = Captured() && GetForegroundWindow() == hwnd); i++) Thread.Sleep(1);
      if (ok) break;
      Click(); clickedToCapture = true;
      for (int i = 0; i < 150 && !(ok = Captured() && GetForegroundWindow() == hwnd); i++) Thread.Sleep(1);
    }
    if (ok) scrcpyFresh = false;
    if (!ok) {
      POINT cp; cp.X = cx; cp.Y = p.Y; IntPtr under = GetAncestor(WindowFromPoint(cp), 2);
      // nach einem Fehlversuch 1 s Pause (sonst Versuch alle 10 ms: Zeiger flackert, Log laeuft voll); pro Serie eine Zeile
      long nf = clock.ElapsedMilliseconds; captureBlockedUntil = nf + CaptureRetryMs;
      if (nf - lastCaptureFailMs > 5000) { Log(L("Einfangen fehlgeschlagen", "Capture failed") + (under != hwnd ? L(" (anderes Fenster liegt darueber: ", " (another window is on top: ") + under + ")" : "") + (captureFails > 1 ? " - " + captureFails + L(" Versuche in der letzten Serie", " attempts in the last series") : "") + L(" - naechster Versuch fruehestens in 1 s", " - next attempt in 1 s at the earliest")); captureFails = 0; }
      captureFails++; lastCaptureFailMs = nf;
      Park(); if (prevFg != IntPtr.Zero) Focus(prevFg);
      POINT back = PcPoint(s, b, frac, ReturnInsetPx); SetCursorPos(back.X, back.Y);
      return;
    }
    double capMs = Ms(t0);
    EdgeBar.Switched(b, s == Left, p.Y);      // optionale Anzeige (asynchron, verzoegert nichts)
    PositionPointer(frac);
    lock (lk) { armedTab = false; returnReq = false; tracking = true; }
    onTablet = true;
    AnnounceKeyboard();
    Log(string.Format(CultureInfo.InvariantCulture, L("-> Geraet ({6}, {0:P0} Hoehe, Drehung {3}, {4}x{5}) in {1:F0} ms (eingefangen nach {2:F0} ms){7}", "-> device ({6}, {0:P0} height, rotation {3}, {4}x{5}) in {1:F0} ms (captured after {2:F0} ms){7}"), frac, Ms(t0), capMs, entryRotation, lw, lh, SideName(s), clickedToCapture ? L(" - per Klick", " - by click") : ""));
    // Der Herzschlag liest die Drehung nur 1x pro Sekunde. Wurde das Geraet kurz vorher gedreht, waere sie hier
    // noch alt -> sofort frisch nachfragen; weicht sie ab, setzt die Hauptschleife den Zeiger neu (~0,1 s).
    string ser = Serial;
    ThreadPool.QueueUserWorkItem(delegate {
      string r = RunAdb("-s " + ser + " shell \"dumpsys window displays | grep -m1 -oE 'mCurrentRotation=ROTATION_[0-9]+' | grep -oE '[0-9]+$'\"", 3000).Trim();
      if (displayOn && r.Length > 0) { ParseState("2 " + r); wake.Set(); }
    });
  }

  // ---- Einfangen endete, ohne dass die Maus am Rand zurueckgeschoben wurde ----
  // Alt (scrcpy-Notbremse) = gewollt -> Maus bleibt, wo SDL sie freigibt. Sonst hat Windows freigegeben:
  // Monitorwechsel (meldet sich ~20 ms NACH der Freigabe), fremdes Fenster nimmt den Fokus, Sperren/Strg+Alt+Entf/
  // Standby. Dann: sofort wieder einfangen (Maus bleibt auf dem Geraet, Zeiger dort unveraendert); geht das nicht,
  // Maus am festgelegten Rand absetzen statt dort, wo Windows sie hinsetzt (Bildschirmmitte). Laeuft gerade ein
  // Sperr-/Sicherheitsbildschirm, warten, bis wieder der normale Desktop aktiv ist, und dann an den Rand.
  static long releasePendingSince = -1, lastAltMs = -100000;
  static volatile bool sessionLocked, lockPending;
  static long captureBlockedUntil = -1, lastCaptureFailMs = -100000; static int captureFails; const int CaptureRetryMs = 1000;
  const int ReleaseSettleMs = 150, ReleaseGiveUpMs = 1500;
  static void HandleRelease() {
    long now = clock.ElapsedMilliseconds;
    if (releasePendingSince < 0) {
      if (now - lastAltMs < 600) {
        ReturnToPc(0, false);
        // Nach der Alt-Notbremse faengt scrcpy beim naechsten Aktivieren nicht mehr von selbst ein, die Bridge muesste
        // klicken - und der Klick landete auf dem Geraet. Darum scrcpy gleich im Hintergrund frisch starten.
        scrcpyRestartWhy = L("nach Alt-Notbremse, damit der naechste Wechsel ohne Klick einfaengt", "after the Alt emergency release, so the next switch captures without a click"); scrcpyRestartPending = true;
        return;
      }
      releasePendingSince = now; lock (lk) { tracking = false; }
      Log(L("Einfangen von aussen beendet - pruefe Ursache", "Capture ended externally - checking cause"));
      return;
    }
    if (!InputDesktopIsDefault()) return;                     // Sperr-/Sicherheitsbildschirm: abwarten
    if (now - releasePendingSince < ReleaseSettleMs) return;  // Monitorwechsel-Meldung abwarten
    bool locked = lastDesktopSecure; lastDesktopSecure = false;
    if (!locked && now - releasePendingSince <= ReleaseGiveUpMs && connected && displayOn &&
        now - Interlocked.Read(ref lastBeatMs) <= BeatGateMs && Recapture()) {
      releasePendingSince = -1;
      Log(L("Maus bleibt auf dem Geraet (nach Freigabe durch Windows wieder eingefangen)", "Mouse stays on the device (recaptured after Windows released it)"));
      return;
    }
    if (!locked && now - releasePendingSince <= ReleaseGiveUpMs) return;   // naechster Versuch im naechsten Durchlauf
    double f; lock (lk) { f = HeightFrac(); returnTicks = clock.ElapsedTicks; }
    releasePendingSince = -1;
    Log(locked ? L("Nach Sperr-/Sicherheitsbildschirm - Maus an den Rand zurueck", "After lock/security screen - mouse back to the edge") : L("Wiedereinfangen nicht moeglich - Maus an den Rand zurueck", "Recapture not possible - mouse back to the edge"));
    ReturnToPc(f, true);
  }
  static bool lastDesktopSecure;
  static bool InputDesktopIsDefault() {
    IntPtr d = OpenInputDesktop(0, false, 0x0001);
    if (d == IntPtr.Zero) { lastDesktopSecure = true; return false; }
    try {
      byte[] buf = new byte[256]; uint need;
      if (!GetUserObjectInformation(d, 2, buf, (uint)buf.Length, out need)) return true;
      string name = System.Text.Encoding.Unicode.GetString(buf, 0, (int)Math.Max(0, need - 2)).TrimEnd('\0');
      bool def = string.Equals(name, "Default", StringComparison.OrdinalIgnoreCase);
      if (!def) lastDesktopSecure = true;
      return def;
    } finally { CloseDesktop(d); }
  }
  [DllImport("user32.dll")] static extern IntPtr OpenInputDesktop(uint flags, bool inherit, uint access);
  [DllImport("user32.dll")] static extern bool CloseDesktop(IntPtr d);
  [DllImport("user32.dll", EntryPoint = "GetUserObjectInformationW")] static extern bool GetUserObjectInformation(IntPtr h, int index, byte[] buf, uint len, out uint need);
  // scrcpy wieder einfangen lassen, ohne den Geraetezeiger zu bewegen: Fenster an den festgelegten Rand, anklicken
  static bool Recapture() {
    double f; lock (lk) { f = HeightFrac(); }
    POINT p = PcPoint(entrySide, enterBounds, f, 0);
    PlaceWindow(p.X, p.Y);
    for (int attempt = 0; attempt < 2; attempt++) {
      Focus(hwnd); SetCursorPos(p.X, p.Y);
      POINT cp; cp.X = p.X; cp.Y = p.Y;
      if (GetAncestor(WindowFromPoint(cp), 2) != hwnd) { PlaceWindow(p.X, p.Y); Thread.Sleep(2); continue; }
      int wait = scrcpyFresh ? FocusCaptureMs : FocusCheckMs;  // wie beim Eintritt (siehe FocusCaptureMs)
      for (int i = 0; i < wait; i++) {
        if (Captured() && GetForegroundWindow() == hwnd) { scrcpyFresh = false; lock (lk) { tracking = true; } return true; }
        Thread.Sleep(1);
      }
      Click();
      for (int i = 0; i < 150; i++) {
        if (Captured() && GetForegroundWindow() == hwnd) { scrcpyFresh = false; lock (lk) { tracking = true; } return true; }
        Thread.Sleep(1);
      }
    }
    return false;
  }

  // Geraetezeiger beim Verlassen in den Bezugspunkt schieben (untere Ecke auf der PC-Seite): der Pfeil ragt dort nach
  // unten aus dem Bild; die weiterlaufende Handbewegung Richtung PC haelt ihn am Rand, statt ihn ins Bild zu ziehen.
  // An der Kante zur PC-Seite blieb sonst ein halber Pfeil stehen. Der Weg dorthin fuehrt an der PC-Kante entlang
  // nach unten. Eigene (markierte) Bewegungen, solange scrcpy noch eingefangen hat.
  static void ParkTabletPointer() {
    if (!displayOn || !Captured()) return;
    ToCorner(entrySide);
    lock (lk) { settling = false; stableCandidate = null; calStep = 0; predX = entrySide == Left ? lw - 1 : 0; predY = lh - 1; }
  }

  static void ReturnToPc(double frac, bool moveCursor) {
    if (moveCursor) ParkTabletPointer();
    onTablet = false; releasePendingSince = -1;
    lock (lk) { tracking = false; returnReq = false; enterReq = false; pushCount = 0; darkPendingUntil = -1; }
    POINT rp = PcPoint(entrySide, enterBounds, frac, ReturnInsetPx);
    int x = rp.X, y = rp.Y;
    // SDL setzt den Zeiger beim Freigeben in die Fenstermitte -> Fenster vorher auf das Ziel zentrieren
    if (moveCursor) PlaceWindow(x, y);
    // unmittelbar vor der Freigabe noch einmal in die Ecke: Bewegungen, die seit dem ersten Mal noch aufs Geraet
    // gingen (die Hand schiebt ja weiter Richtung PC), ziehen den Zeiger sonst ein Stueck zurueck ins Bild
    if (moveCursor && displayOn && Captured()) { int dir = PcDir(entrySide); for (int i = 0; i < 3; i++) Move(PosStep * dir, PosStep); }
    if (GetForegroundWindow() == hwnd) GiveBackFocus(prevFg);   // Fokusverlust beendet das Einfangen
    if (moveCursor) {
      SetCursorPos(x, y);
      for (int i = 0; i < 40 && Captured(); i++) Thread.Sleep(1);
      SetCursorPos(x, y);
      Log(string.Format(CultureInfo.InvariantCulture, "<- Windows in {0:F0} ms", Ms(returnTicks)));
    } else Log(L("<- Windows (mit Alt/Win freigegeben)", "<- Windows (released with Alt/Win)"));
    Park();
    // Testmodus (Datei testanimation.on in DataDir): jeder Wechsel zaehlt wieder als erster, also mit Geste und Rand-Anzeige
    if (File.Exists(Path.Combine(DataDir, "testanimation.on"))) SetSide(Unknown, Rectangle.Empty, L("Testmodus fuer die Rand-Anzeige", "test mode for the edge indicator"));
  }

  // ================= Hauptschleife =================
  static void Loop() {
    bool waitLogged = false;
    while (running) {
      try {
        if (!connected) {
          if (TryConnect()) waitLogged = false;
          else {
            bool fast = clock.ElapsedMilliseconds < fastRetryUntil;
            if (!waitLogged && TabletSerial == "") { Log(L("Noch kein Geraet gekoppelt - Rechtsklick auf das Symbol -> Neues Geraet koppeln", "No device paired yet - right-click the icon -> Pair new device")); waitLogged = true; UpdateStatus(); }
            if (!waitLogged) { Log(fast ? string.Format(L("Geraet nicht gefunden - suche in den ersten {0} Minuten alle {1} s, dann alle {2} s erneut", "Device not found - searching every {1} s for the first {0} minutes, then every {2} s"), FastRetryWindowMs / 60000, FastRetryMs / 1000, RetryMs / 1000) : string.Format(L("Geraet nicht gefunden - suche alle {0} s erneut", "Device not found - searching every {0} s"), RetryMs / 1000)); waitLogged = true; UpdateStatus(); }
            wake.WaitOne(fast ? FastRetryMs : RetryMs);
            continue;
          }
        }
        if (connectedSerial != TabletSerial) { Disconnect(L("anderes Geraet gekoppelt", "another device paired")); continue; }
        if (CheckHeartbeat()) continue;
        if (screensChanged) { screensChanged = false; RefreshScreens(); }   // auch waehrend die Maus auf dem Geraet ist
        RestartScrcpyIfDpiChanged();                                        // erst wenn die Maus auf Windows ist
        if (lockPending) {
          lockPending = false;
          if (sessionLocked) { Log(L("Windows gesperrt", "Windows locked")); if (side != Unknown) SetSide(Unknown, Rectangle.Empty, L("Windows gesperrt - nach dem Entsperren legt das erste Durchdruecken sie neu fest", "Windows locked - after unlocking, the first deliberate push sets it again")); }
          else Log(L("Windows entsperrt", "Windows unlocked"));
        }
        if (!EnsureScrcpy()) { onTablet = false; lock (lk) { tracking = false; } }
        else if (onTablet) {
          bool req; double frac;
          lock (lk) { req = returnReq; frac = returnFrac; }
          if (req) { releasePendingSince = -1; ReturnToPc(frac, true); }
          else if (releasePendingSince >= 0 || GetForegroundWindow() != hwnd || !Captured()) HandleRelease();
          else if (!displayOn) {
            // Geraetedisplay ging aus, waehrend die Maus dort war: Android verwirft dann Mausbewegungen, der
            // Zeiger "haengt" an der alten Stelle. Maus an den PC-Rand zurueckholen; beim naechsten Mal kommt
            // die Geste mit Aufwecken, und der Zeiger wird frisch an den Rand gesetzt.
            double f; lock (lk) { f = HeightFrac(); returnTicks = clock.ElapsedTicks; }
            Log(L("Geraetedisplay aus - Maus zurueck auf Windows", "Device display off - mouse back on Windows"));
            ReturnToPc(f, true);
          } else if (rotation != entryRotation) {
            // Geraet wurde gedreht, waehrend die Maus dort war: Zeiger an der Kante zur PC-Seite neu setzen
            double f; lock (lk) { f = HeightFrac(); }
            Log(L("Geraet gedreht (", "Device rotated (") + entryRotation + " -> " + rotation + L(") - Zeiger neu gesetzt", ") - pointer repositioned"));
            PositionPointer(f);
            lock (lk) { armedTab = false; tracking = true; }
          } else CheckPointer();                        // Position pruefen: nachschieben bzw. echte Position uebernehmen
        } else {
          KeepScrcpyInBackground();
          // Display aus = keine festgelegte Seite: der naechste Wechsel ist wieder eine bewusste Geste mit Rand-Anzeige
          if (!displayOn && side != Unknown) SetSide(Unknown, Rectangle.Empty, L("Geraetedisplay aus - naechstes Durchdruecken legt sie neu fest", "device display off - the next deliberate push sets it again"));
          // vorgemerkter Wechsel aufs dunkle Geraet: sobald es bereit ist (an und InputSettleMs vergangen), wechseln
          lock (lk) {
            if (darkPendingUntil >= 0) {
              long now = clock.ElapsedMilliseconds;
              if (DisplayReady() && now - Interlocked.Read(ref lastBeatMs) <= BeatGateMs) {
                darkPendingUntil = -1; pushCount = 0;
                enterReq = true; reqSide = darkSide; reqP = darkP; reqB = darkB;
              } else if (now > darkPendingUntil) {
                darkPendingUntil = -1; pushCount = 0;
                Log(L("Geraet ist nicht rechtzeitig aufgewacht - Maus bleibt auf Windows", "Device did not wake up in time - mouse stays on Windows"));
              }
            }
          }
          bool req; int rs; POINT rp; Rectangle rb;
          lock (lk) { req = enterReq; enterReq = false; rs = reqSide; rp = reqP; rb = reqB; }
          if (req) {
            if (side != rs || sideScreen != rb) SetSide(rs, rb, side == Unknown ? L("erstes Durchdruecken", "first deliberate push") : L("neu gekoppelt, Geraetedisplay war aus", "set again, device display was off"));
            EnterTablet(rs, rp, rb);
          }        }
      } catch (Exception ex) {
        Log(L("Fehler: ", "Error: ") + ex.Message);
        if (!connected) wake.WaitOne(FastRetryMs);   // ohne Verbindung nie in einer Fehlerschleife ohne Pause suchen
      }
      wake.WaitOne(4);
    }
  }

  [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr v);
  [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] static extern IntPtr GetThreadDpiAwarenessContext();
  [DllImport("user32.dll")] static extern int GetAwarenessFromDpiAwarenessContext(IntPtr c);

  // Windows drosselt unsichtbare Prozesse im Akkubetrieb (EcoQoS) und ignoriert dann deren timeBeginPeriod(1):
  // Wartezeiten springen auf 15,6 ms, ein Wechsel dauerte ~36 statt ~20 ms. Fuer Bridge und scrcpy abschalten.
  [StructLayout(LayoutKind.Sequential)] struct PowerThrottling { public uint Version, ControlMask, StateMask; }
  [DllImport("kernel32.dll")] static extern bool SetProcessInformation(IntPtr h, int cls, ref PowerThrottling info, int size);
  [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
  static void NoThrottling(IntPtr process) {
    try { PowerThrottling p; p.Version = 1; p.ControlMask = 0x1 | 0x4; p.StateMask = 0;   // EXECUTION_SPEED + IGNORE_TIMER_RESOLUTION aus
          SetProcessInformation(process, 4, ref p, Marshal.SizeOf(typeof(PowerThrottling))); } catch { }
  }
  // ================= Kopplungs-Assistent =================
  // Findet Tablets im WLAN (mDNS) oder am USB-Kabel, koppelt per 6-stelligem Code ("Debugging ueber WLAN" ->
  // "Geraet ueber Kopplungscode koppeln") und speichert das gewaehlte Geraet in den Einstellungen.
  class Candidate { public string Address, Label; public override string ToString() { return Label; } }
  static Form pairForm;
  static void ShowPairing() {
    if (pairForm != null && !pairForm.IsDisposed) { pairForm.Activate(); return; }
    Form f = new Form(); pairForm = f; f.SuspendLayout();
    f.Text = L("Gerät koppeln - Mouse Bridge for Android", "Pair device - Mouse Bridge for Android"); f.FormBorderStyle = FormBorderStyle.FixedDialog; f.MaximizeBox = false; f.MinimizeBox = false;
    f.StartPosition = FormStartPosition.CenterScreen; f.ClientSize = new Size(560, 520); f.Font = SystemFonts.MessageBoxFont;   // Windows-Dialogschrift (Segoe UI 9)
    try { f.Icon = new Icon(Path.Combine(Dir, "icon.ico")); } catch { }
    Label intro = new Label { Left = 16, Top = 12, Width = 528, Height = 150 };
    intro.Text = De ? "So verbindest du dein Android-Gerät - Tablet oder Smartphone (einmalig):\r\n" +
      "1.  Gerät und PC im selben WLAN.\r\n" +
      "2.  Am Gerät Entwickleroptionen einschalten: Einstellungen > „Über das Tablet“ bzw. „Über das Telefon“ > 7-mal auf „Build-Nummer“ tippen.\r\n" +
      "3.  Einstellungen > System > Entwickleroptionen > „Debugging über WLAN“ einschalten.\r\n" +
      "4.  Dort „Gerät über Kopplungscode koppeln“ antippen. Das Gerät zeigt einen 6-stelligen Code.\r\n" +
      "5.  Code unten eingeben und „Koppeln“ klicken, danach das Gerät auswählen.\r\n" +
      "Alternativ per USB-Kabel: „USB-Debugging“ einschalten und die Anfrage am Gerät zulassen." :
      "How to connect your Android device - tablet or phone (one time only):\r\n" +
      "1.  Device and PC on the same Wi-Fi network.\r\n" +
      "2.  Turn on developer options on the device: Settings > \"About tablet\" or \"About phone\" > tap \"Build number\" 7 times.\r\n" +
      "3.  Settings > System > Developer options > turn on \"Wireless debugging\".\r\n" +
      "4.  There, tap \"Pair device with pairing code\". The device shows a 6-digit code.\r\n" +
      "5.  Enter the code below and click \"Pair\", then select the device.\r\n" +
      "Alternatively via USB cable: turn on \"USB debugging\" and allow the prompt on the device.";
    GroupBox g1 = new GroupBox { Text = L("Koppeln (WLAN)", "Pair (Wi-Fi)"), Left = 12, Top = 166, Width = 536, Height = 110 };
    Label lAddr = new Label { Text = L("Kopplungsadresse:", "Pairing address:"), Left = 12, Top = 28, Width = 120 };
    TextBox tAddr = new TextBox { Left = 136, Top = 25, Width = 180 };
    Label lCode = new Label { Text = "Code:", Left = 330, Top = 28, Width = 42 };
    TextBox tCode = new TextBox { Left = 374, Top = 25, Width = 70, MaxLength = 6 };
    Button bPair = new Button { Text = L("Koppeln", "Pair"), Left = 452, Top = 23, Width = 72 };
    Label lPair = new Label { Left = 12, Top = 60, Width = 512, Height = 40, Text = L("Suche Gerät im Kopplungsmodus ...", "Looking for a device in pairing mode ...") };
    g1.Controls.AddRange(new Control[] { lAddr, tAddr, lCode, tCode, bPair, lPair });
    GroupBox g2 = new GroupBox { Text = L("Gerät auswählen", "Select device"), Left = 12, Top = 284, Width = 536, Height = 188 };
    ListBox list = new ListBox { Left = 12, Top = 24, Width = 512, Height = 120 };
    Label lUse = new Label { Left = 12, Top = 150, Width = 512, Height = 30, Text = "" };
    g2.Controls.AddRange(new Control[] { list, lUse });
    Button bUse = new Button { Text = L("Dieses Gerät verwenden", "Use this device"), Left = 248, Top = 480, Width = 180, Enabled = false };
    Button bCancel = new Button { Text = L("Schließen", "Close"), Left = 436, Top = 480, Width = 112, DialogResult = DialogResult.Cancel };
    f.Controls.AddRange(new Control[] { intro, g1, g2, bUse, bCancel }); f.CancelButton = bCancel; f.AcceptButton = bPair;
    // Masse oben gelten fuer 100 %; bei 125/150 % Skalierung vergroessert WinForms Fenster und Steuerelemente passend zur Schrift
    f.AutoScaleDimensions = new SizeF(96F, 96F); f.AutoScaleMode = AutoScaleMode.Dpi; f.ResumeLayout(false);
    bool addrTyped = false, busy = false;
    tAddr.KeyPress += delegate { addrTyped = true; };
    list.SelectedIndexChanged += delegate { bUse.Enabled = list.SelectedItem != null && !busy; };

    System.Windows.Forms.Timer poll = new System.Windows.Forms.Timer { Interval = 2000 };
    int refreshing = 0;
    Action refresh = delegate {
      if (Interlocked.CompareExchange(ref refreshing, 1, 0) != 0) return;
      ThreadPool.QueueUserWorkItem(delegate {
        try {
          RunAdb("start-server", 15000);
          string mdns = RunAdb("mdns services", 5000), devs = RunAdb("devices -l", 5000);
          string pairAddr = null; List<Candidate> found = new List<Candidate>(); HashSet<string> seen = new HashSet<string>();
          foreach (string line in devs.Split('\n')) {
            string[] t = line.Trim().Split(new char[] { ' ', '\t' }, StringSplitOptions.RemoveEmptyEntries);
            if (t.Length < 2 || t[1] != "device") continue;
            Match mm = Regex.Match(line, @"model:(\S+)");
            string model = mm.Success ? mm.Groups[1].Value.Replace('_', ' ') : L("Android-Gerät", "Android device");
            found.Add(new Candidate { Address = t[0], Label = model + "   (" + (t[0].Contains(":") ? L("WLAN ", "Wi-Fi ") : "USB ") + t[0] + ")" }); seen.Add(t[0]);
          }
          foreach (string line in mdns.Split('\n')) {
            Match ma = Regex.Match(line, @"\d+\.\d+\.\d+\.\d+:\d+"); if (!ma.Success || ma.Value.StartsWith("0.0.0.0")) continue;
            if (line.Contains("_adb-tls-pairing")) pairAddr = ma.Value;
            else if (IsConnectService(line) && !seen.Contains(ma.Value)) { found.Add(new Candidate { Address = ma.Value, Label = L("Gekoppeltes Gerät im WLAN", "Paired device on Wi-Fi") + "   (" + ma.Value + ")" }); seen.Add(ma.Value); }
          }
          if (f.IsDisposed) return;
          f.BeginInvoke((MethodInvoker)delegate {
            if (pairAddr != null && !addrTyped && tAddr.Text != pairAddr) tAddr.Text = pairAddr;
            if (!busy) lPair.Text = pairAddr != null ? L("Gerät im Kopplungsmodus gefunden - Code eingeben und „Koppeln“ klicken.", "Device in pairing mode found - enter the code and click \"Pair\".")
                                                     : L("Kein Gerät im Kopplungsmodus gefunden (Schritt 4) - oder Adresse von Hand eingeben.", "No device in pairing mode found (step 4) - or enter the address manually.");
            string sel = list.SelectedItem is Candidate ? ((Candidate)list.SelectedItem).Address : null;
            list.BeginUpdate(); list.Items.Clear();
            foreach (Candidate c in found) { list.Items.Add(c); if (c.Address == sel) list.SelectedItem = c; }
            list.EndUpdate();
            if (!busy) lUse.Text = found.Count == 0 ? L("Noch kein Gerät gefunden.", "No device found yet.") : L("Gerät markieren und „Dieses Gerät verwenden“ klicken.", "Select the device and click \"Use this device\".");
          });
        } catch { } finally { Interlocked.Exchange(ref refreshing, 0); }
      });
    };
    poll.Tick += delegate { refresh(); };

    bPair.Click += delegate {
      string addr = tAddr.Text.Trim(), code = tCode.Text.Trim();
      if (!Regex.IsMatch(addr, @"^\d+\.\d+\.\d+\.\d+:\d+$") || !Regex.IsMatch(code, @"^\d{6}$")) { lPair.Text = L("Bitte Kopplungsadresse (z. B. 192.168.1.20:37123) und den 6-stelligen Code eingeben.", "Please enter the pairing address (e.g. 192.168.1.20:37123) and the 6-digit code."); return; }
      busy = true; bPair.Enabled = false; lPair.Text = L("Kopple ...", "Pairing ...");
      ThreadPool.QueueUserWorkItem(delegate {
        string r = RunAdb("pair " + addr + " " + code, 20000);
        bool ok = r.IndexOf("Successfully paired", StringComparison.OrdinalIgnoreCase) >= 0;
        try { if (!f.IsDisposed) f.BeginInvoke((MethodInvoker)delegate {
          busy = false; bPair.Enabled = true; tCode.Text = "";
          lPair.Text = ok ? L("Gekoppelt. Das Gerät erscheint gleich unten in der Liste.", "Paired. The device will appear in the list below in a moment.") : L("Koppeln fehlgeschlagen: ", "Pairing failed: ") + (r.Trim().Length > 0 ? r.Trim() : L("keine Antwort", "no response")) + L(" - Code abgelaufen? Neuen Code am Gerät anzeigen lassen.", " - code expired? Show a new code on the device.");
          refresh();
        }); } catch { }
      });
    };

    bUse.Click += delegate {
      Candidate c = list.SelectedItem as Candidate; if (c == null) return;
      busy = true; bUse.Enabled = false; lUse.Text = L("Verbinde ...", "Connecting ...");
      ThreadPool.QueueUserWorkItem(delegate {
        string err = null, serial = "", model = "";
        if (c.Address.Contains(":") && RunAdb("connect " + c.Address, 8000).IndexOf("connected to", StringComparison.Ordinal) < 0) err = L("Verbinden fehlgeschlagen.", "Connection failed.");
        if (err == null) {
          serial = RunAdb("-s " + c.Address + " shell getprop ro.serialno", 5000).Trim();
          model = RunAdb("-s " + c.Address + " shell getprop ro.product.model", 5000).Trim();
          if (serial.Length == 0 || serial.Contains(" ")) err = L("Das Gerät antwortet nicht. Ist der Zugriff am Gerät zugelassen?", "The device does not respond. Did you allow access on the device?");
        }
        try { if (!f.IsDisposed) f.BeginInvoke((MethodInvoker)delegate {
          busy = false;
          if (err != null) { lUse.Text = err; bUse.Enabled = true; return; }
          bool otherDevice = serial != TabletSerial;
          TabletSerial = serial; TabletModel = model;
          if (otherDevice) { gainCalibrated = false; Gain = DefaultGain; }   // neues Geraet: neu einmessen
          SaveSettings();
          Log(L("Geraet gekoppelt: ", "Device paired: ") + model + (otherDevice ? "" : L(" (bereits bekannt)", " (already known)")));
          if (c.Address.Contains(":")) try { File.WriteAllText(LastFile, c.Address); } catch { }
          wake.Set(); UpdateStatus();
          f.Close();
          ShowBalloon(L("Gerät gekoppelt: ", "Device paired: ") + model, L("Zum Wechseln die Maus an einem freien Bildschirmrand deutlich über den Rand hinaus schieben - diese Kante ist dann die Seite des Geräts.", "To switch, push the mouse well past a free screen edge - that edge then becomes the device's side."));
        }); } catch { }
      });
    };
    f.FormClosed += delegate { poll.Stop(); poll.Dispose(); pairForm = null; };
    f.Shown += delegate { refresh(); poll.Start(); };
    f.Show(); f.Activate();
  }
  static void ShowBalloon(string title, string text) {
    try { if (tray != null) { tray.BalloonTipTitle = title; tray.BalloonTipText = text; tray.ShowBalloonTip(8000); } } catch { }
  }

  // ================= Menue am Symbol im Infobereich =================
  // Echtes Windows-Menue (Win32, ueber ContextMenu) statt eines nachgezeichneten .NET-Menues: Windows zeichnet es
  // selbst im aktuellen Stil (Windows 11: abgerundete Ecken, Abstaende, Hervorhebung). Nur Befehle, Satzanfang gross,
  // "…" bei Befehlen, die ein Fenster oeffnen; Trennlinien ueber Mauszeiger trennen und ueber Beenden (zuletzt).
  // Erste Zeile: Zustand der Verbindung (ausgegraut, nur Anzeige), wie im Menue von Phonecast
  static string MenuState() {
    if (TabletSerial == "") return L("Kein Gerät gekoppelt", "No device paired");
    if (!connected) return L("Gerät nicht verbunden", "Device not connected");
    return (TabletModel != "" ? TabletModel : L("Gerät", "Device")) + L(" verbunden", " connected");
  }
  static ContextMenu BuildMenu() {
    MenuItem miState = new MenuItem(MenuState()) { Enabled = false };
    MenuItem miPair = new MenuItem(L("Neues Gerät koppeln…", "Pair new device…"), delegate { ShowPairing(); });
    // Mauszeiger trennen: loest die Geraeteseite; danach legt das naechste bewusste Durchdruecken an einem freien Monitorrand sie fest
    MenuItem miReset = new MenuItem(L("Mauszeiger trennen", "Disconnect pointer"), delegate {
      SetSide(Unknown, Rectangle.Empty, L("Tray-Menue - erstes Durchdruecken legt sie neu fest", "tray menu - the next deliberate push sets it again")); });
    MenuItem miExit = new MenuItem(L("Beenden", "Exit"), delegate { Application.Exit(); });
    ContextMenu m = new ContextMenu(new MenuItem[] { miState, miPair, new MenuItem("-"), miReset, new MenuItem("-"), miExit });
    m.Popup += delegate { miState.Text = MenuState(); miReset.Enabled = connected && side != Unknown; };
    return m;
  }
  // Menues hell oder dunkel wie die Windows-eigenen Menues im Infobereich (Einstellung "Windows-Modus").
  // Win32-Menues folgen dem dunklen Modus nur, wenn das Programm es erlaubt (uxtheme, ab Windows 10 1903).
  [DllImport("uxtheme.dll", EntryPoint = "#135")] static extern int SetPreferredAppMode(int mode);
  [DllImport("uxtheme.dll", EntryPoint = "#136")] static extern void FlushMenuThemes();
  static void ApplyMenuTheme() {
    try {
      int build; object b = Microsoft.Win32.Registry.GetValue(@"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\Windows NT\CurrentVersion", "CurrentBuildNumber", "0");
      if (!int.TryParse(b as string, out build) || build < 18362) return;
      SetPreferredAppMode(TaskbarDark() ? 2 : 0);        // 2 = dunkel, 0 = Standard (hell)
      FlushMenuThemes();
    } catch { }
  }
  [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern int SetCurrentProcessExplicitAppUserModelID(string id);

  public static void Run() {
    // Steuerelemente im aktuellen Windows-Stil (Common Controls 6) - wie jedes Windows-Forms-Programm
    Application.EnableVisualStyles();
    // Eigene App-Kennung (wie die Startmenue-Verknuepfung): Taskleiste und Benachrichtigungen zeigen
    // "Mouse Bridge for Android" mit eigenem Symbol statt "Windows PowerShell"
    try { SetCurrentProcessExplicitAppUserModelID("MouseBridgeForAndroid"); } catch { }
    Environment.SetEnvironmentVariable("ADB_BURST_MODE", "1");      // siehe AdbTunnel.FastMode
    AdbTunnel.Adb = RunAdb; AdbTunnel.Log = Log; AdbTunnel.Dex = Path.Combine(Dir, "tunnel.dex");
    LoadSettings();
    NoThrottling(GetCurrentProcess());
    timeBeginPeriod(1);
    // Echte Bildschirmpixel statt von Windows hochgerechneter Koordinaten: scrcpy arbeitet DPI-bewusst. Ohne das
    // passen Zeiger-, Fenster- und Einfang-Koordinaten auf Displays mit Skalierung (z. B. 150 %) nicht zusammen.
    if (!SetProcessDpiAwarenessContext((IntPtr)(-4))) SetProcessDPIAware();
    int aw = GetAwarenessFromDpiAwarenessContext(GetThreadDpiAwarenessContext());
    Log(L("Start (DPI-Modus ", "Start (DPI mode ") + aw + (aw == 0 ? L(" - WARNUNG: Koordinaten auf skalierten Displays ungenau", " - WARNING: coordinates inaccurate on scaled displays") : "") + L(", Sprache ", ", language ") + CultureInfo.CurrentUICulture.Name + ")");
    RefreshScreens();
    // Monitor an-/abgesteckt oder verschoben: Liste neu lesen (in der Hauptschleife, wenn die Maus auf Windows ist)
    Microsoft.Win32.SystemEvents.DisplaySettingsChanged += delegate { screensChanged = true; wake.Set(); };
    // Windows gesperrt: nicht einfangen (sonst flackert der Zeiger am Sperrbildschirm), Seite loesen; nach dem
    // Entsperren legt das erste bewusste Durchdruecken sie neu fest
    Microsoft.Win32.SystemEvents.SessionSwitch += delegate(object o, Microsoft.Win32.SessionSwitchEventArgs e) {
      if (e.Reason == Microsoft.Win32.SessionSwitchReason.SessionLock) { sessionLocked = true; Interlocked.Exchange(ref sideLostMs, -1); lockPending = true; wake.Set(); }
      else if (e.Reason == Microsoft.Win32.SessionSwitchReason.SessionUnlock) { sessionLocked = false; lockPending = true; wake.Set(); }
    };
    RawSink sink = new RawSink();
    kbHook = SetWindowsHookEx(13, kbProc, GetModuleHandle(null), 0);   // WH_KEYBOARD_LL (siehe KbHook)
    EdgeBar.Init();                           // optionale Anzeige (MouseBridgeForAndroid-EdgeBar.cs)
    snoozeTimer = new System.Threading.Timer(delegate { HideDebugNote(); }, null, SnoozeCheckMs, SnoozeCheckMs);
    Thread t = new Thread(Loop); t.IsBackground = true; t.Priority = ThreadPriority.AboveNormal; t.Start();
    tray = new NotifyIcon();
    // Farbiges Programmsymbol nur als Rueckfall; UpdateStatus setzt gleich das einfarbige (siehe UpdateTrayIcon).
    // Symbol in der Groesse fuer kleine Symbole bei der aktuellen Skalierung laden (scharf statt herunterskaliert)
    try { tray.Icon = new Icon(Path.Combine(Dir, "icon.ico"), SystemInformation.SmallIconSize); } catch { tray.Icon = SystemIcons.Application; }
    tray.ContextMenu = BuildMenu();
    // Linksklick zeigt dasselbe Menue (das Programm hat kein eigenes Fenster), Rechtsklick wie ueblich
    tray.MouseUp += delegate(object s, MouseEventArgs e) {
      if (e.Button != MouseButtons.Left) return;
      try { typeof(NotifyIcon).GetMethod("ShowContextMenu", System.Reflection.BindingFlags.Instance | System.Reflection.BindingFlags.NonPublic).Invoke(tray, null); } catch { }
    };
    ApplyMenuTheme(); UpdateTrayIcon();
    Microsoft.Win32.SystemEvents.UserPreferenceChanged += delegate { ApplyMenuTheme(); UpdateTrayIcon(); };   // hell/dunkel umgeschaltet
    tray.Visible = true;
    UpdateStatus();
    if (TabletSerial == "") {                   // erster Start: Assistent gleich oeffnen
      System.Windows.Forms.Timer first = new System.Windows.Forms.Timer { Interval = 600 };
      first.Tick += delegate { first.Stop(); first.Dispose(); ShowPairing(); };
      first.Start();
    }
    Application.Run();
    running = false; wake.Set(); t.Join(1000);
    if (onTablet) ReturnToPc(0.5, false);
    StopHeartbeat();
    if (snoozeTimer != null) snoozeTimer.Dispose();
    if (connected && Serial != null) RunAdb("disconnect " + Serial, 5000);   // Debugging-Verbindung trennen
    try { if (scr != null && !scr.HasExited) scr.Kill(); } catch { }
    sink.DestroyHandle();
    if (kbHook != IntPtr.Zero) UnhookWindowsHookEx(kbHook);
    tray.Visible = false; tray.Dispose();
    Log(L("Beendet", "Exited"));
  }
}
"@

# Optionale Rand-Anzeige: liegt MouseBridgeForAndroid-EdgeBar.cs daneben, wird sie mitkompiliert.
# Fehlt die Datei, ersetzt ein leerer Platzhalter sie (keine Anzeige, sonst alles gleich).
$edgeBarFile = Join-Path $dir 'MouseBridgeForAndroid-EdgeBar.cs'
$tunnel = Get-Content -Raw -Encoding UTF8 (Join-Path $dir 'Tunnel.cs')      # verschluesselter Tunnel zu adb (derselbe Baustein wie in Phonecast)
$edgeBar = if (Test-Path $edgeBarFile) { Get-Content -Raw $edgeBarFile } else { @'
public static class EdgeBar {
  public static void Init() { }
  public static void Progress(Rectangle screen, bool left, int y, double f) { }
  public static void Switched(Rectangle screen, bool left, int y) { }
}
'@ }
Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing, System.Core, System.Security -Language CSharp -TypeDefinition ($code + "`n" + $edgeBar + "`n" + $tunnel)

[MouseBridgeForAndroid]::Dir       = $dir
[MouseBridgeForAndroid]::DataDir   = $dataDir
[MouseBridgeForAndroid]::CfgDir    = $cfgDir
[MouseBridgeForAndroid]::NotifFile = $notifFile
[MouseBridgeForAndroid]::BeatFile  = $beatFile
[MouseBridgeForAndroid]::WakeFile  = $wakeFile
# Optional: Geraet entsperrt halten, solange es in Bluetooth-Reichweite ist ("Erweitertes Entsperren" mit dem PC als
# vertrauenswuerdigem Geraet). Liegt MouseBridgeForAndroid-KeepUnlocked.ps1 daneben, laeuft es im Hintergrund mit
# und endet mit der Bridge (Datei loeschen = aus). Details in der Datei.
$keepUnlocked = $null
$keepFile = Join-Path $dir 'MouseBridgeForAndroid-KeepUnlocked.ps1'
if (Test-Path $keepFile) {
    try {
        $keepUnlocked = Start-Process -FilePath (Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe') -WindowStyle Hidden -PassThru `
            -ArgumentList "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$keepFile`" -ParentPid $PID"
    } catch { }
}

[System.Threading.Thread]::CurrentThread.Priority = 'AboveNormal'
[MouseBridgeForAndroid]::Run()
if ($keepUnlocked -and -not $keepUnlocked.HasExited) { try { $keepUnlocked.Kill() } catch { } }
$mutex.ReleaseMutex()
