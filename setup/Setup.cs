// Mouse Bridge for Android - Setup und Deinstallation (Setup.exe; im Programmordner als Uninstall.exe)
//
// Oberflaeche: der Windows-Aufgabendialog (TaskDialog aus den Windows Common Controls 6) - derselbe Baustein, mit dem
// Windows selbst nachfragt. Windows zeichnet ihn im aktuellen Stil und beschriftet die Standard-Schaltflaechen
// ("Abbrechen", "Schliessen") selbst. Ablauf wie in den Windows-Richtlinien fuer Aufgabendialoge: Frage als
// Hauptanweisung, Befehls-Schaltflaeche mit Verb ("Installieren"), Fortschritt, Ergebnis - alles in einem Fenster.
// Eigene Texte: Deutsch bei deutscher Windows-Anzeigesprache, sonst Englisch (kein Schalter).
//
// Aufruf: Setup.exe [/quiet] [/noautostart] [/nostart]      Uninstall.exe [/quiet] [/keepsettings]
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Management;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;
using System.Threading;
using Microsoft.Win32;

[assembly: AssemblyTitle("Mouse Bridge for Android Setup")]
[assembly: AssemblyProduct("Mouse Bridge for Android")]
[assembly: AssemblyVersion("1.0.13.0")]
[assembly: AssemblyFileVersion("1.0.13.0")]
[assembly: AssemblyInformationalVersion("1.0.13")]

static class Setup {
  internal const string Name = "Mouse Bridge for Android", AppId = "MouseBridgeForAndroid";
  internal static readonly bool De = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "de";
  internal static string L(string de, string en) { return De ? de : en; }

  internal static string SetupDir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
  internal static string InstallDir = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", AppId);
  internal static string SrcDir { get { return Path.Combine(SetupDir, "app"); } }
  const string UninstallKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\" + AppId;
  static string StartMenuLink { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), Name + ".lnk"); } }
  static string StartupLink { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Startup), Name + ".lnk"); } }
  static string SystemDir { get { return Environment.GetFolderPath(Environment.SpecialFolder.System); } }
  const int Cancelled = 1602;   // wie Windows Installer: vom Benutzer abgebrochen

  [STAThread]
  static int Main(string[] args) {
    bool uninstall = false, quiet = false, noAutostart = false, noStart = false, keepSettings = false;
    foreach (string a in args) {
      string x = a.TrimStart('/', '-').ToLowerInvariant();
      if (x == "uninstall") uninstall = true; else if (x == "quiet") quiet = true; else if (x == "noautostart") noAutostart = true;
      else if (x == "nostart") noStart = true; else if (x == "keepsettings") keepSettings = true;
    }
    string self = Assembly.GetEntryAssembly().Location;
    if (string.Equals(Path.GetFileNameWithoutExtension(self), "Uninstall", StringComparison.OrdinalIgnoreCase)) uninstall = true;
    try {
      if (uninstall) {
        FindInstallDir();
        if (quiet) { string e = DoUninstall(!keepSettings); if (e == null) ScheduleFolderRemoval(); return e == null ? 0 : 1; }
        return UninstallUi(DoUninstall);
      }
      string srcError = CheckSource();
      bool newInstalled = File.Exists(Path.Combine(InstallDir, "MouseBridgeForAndroid.ps1"));
      bool oldInstalled = File.Exists(Path.Combine(OldInstallDir, OldScript));        // Vorgaenger "Android Mouse Bridge"
      bool wasInstalled = newInstalled || oldInstalled;
      bool autostart = !noAutostart && (newInstalled ? File.Exists(StartupLink) : oldInstalled ? File.Exists(OldStartupLink) : true);
      if (quiet) {
        if (srcError != null) return 1;
        string e = DoInstall(autostart);
        if (e == null && !noStart) StartBridge();
        return e == null ? 0 : 1;
      }
      return InstallUi(srcError, wasInstalled, autostart, !noStart, DoInstall);
    } catch (Exception ex) {
      MessageBoxW(IntPtr.Zero, ex.Message, Name, 0x10);
      return 1;
    }
  }
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int MessageBoxW(IntPtr h, string text, string caption, uint type);

  // ================= Oberflaeche =================
  const int IdGo = 100;

  internal static int InstallUi(string srcError, bool wasInstalled, bool autostart, bool startNow, Func<bool, string> work) {
    TaskDialog d = new TaskDialog(Name, LoadAppIcon(Path.Combine(SrcDir, "icon.ico")));
    Func<string, TaskDialog.Page> failed = delegate(string err) {
      return new TaskDialog.Page { ErrorIcon = true, Instruction = L("Die Installation ist fehlgeschlagen", "Installation failed"), Content = err,
                                   CommonButtons = TaskDialog.Close, AllowCancel = true };
    };
    if (srcError != null) { bool v; d.Show(failed(srcError), out v); return 1; }
    TaskDialog.Page confirm = new TaskDialog.Page {
      Instruction = wasInstalled ? L("Mouse Bridge for Android neu installieren?", "Reinstall Mouse Bridge for Android?")
                                 : L("Mouse Bridge for Android installieren?", "Install Mouse Bridge for Android?"),
      Content = L("Nutze Maus und Tastatur dieses PCs auf deinem Android-Tablet oder -Smartphone. Installiert wird nur für dein Benutzerkonto, Administratorrechte sind nicht nötig.",
                  "Use the mouse and keyboard of this PC on your Android tablet or phone. It's installed for your user account only and doesn't need administrator rights.")
              + (wasInstalled ? "\n\n" + L("Die vorhandene Installation wird ersetzt. Kopplung und Einstellungen bleiben erhalten.",
                                           "The existing installation will be replaced. Your pairing and settings are kept.") : ""),
      Verification = L("Mit Windows starten (empfohlen)", "Start with Windows (recommended)"), VerificationChecked = autostart,
      Footer = L("Speicherort: ", "Location: ") + InstallDir,
      Buttons = new int[] { IdGo }, ButtonTexts = new string[] { wasInstalled ? L("Neu installieren", "Reinstall") : L("Installieren", "Install") },
      DefaultButton = IdGo, CommonButtons = TaskDialog.Cancel };
    TaskDialog.Page progress = new TaskDialog.Page {
      Instruction = L("Mouse Bridge for Android wird installiert…", "Installing Mouse Bridge for Android…"), Marquee = true, CommonButtons = TaskDialog.Cancel };
    TaskDialog.Page done = new TaskDialog.Page {
      Instruction = L("Mouse Bridge for Android ist installiert", "Mouse Bridge for Android is installed"),
      Content = wasInstalled ? L("Kopplung und Einstellungen sind erhalten geblieben.", "Your pairing and settings have been kept.")
                             : L("Beim ersten Start führt dich ein Assistent durch das Koppeln mit deinem Android-Gerät. Danach erreichst du die Bridge über ihr Symbol im Infobereich der Taskleiste.",
                                 "On first start, a wizard guides you through pairing your Android device. After that, you can reach the bridge through its icon in the notification area of the taskbar."),
      Verification = L("Mouse Bridge for Android jetzt starten", "Start Mouse Bridge for Android now"), VerificationChecked = startNow,
      CommonButtons = TaskDialog.Close, AllowCancel = true };
    bool ok, launch;
    int r = RunFlow(d, confirm, progress, done, failed, work, out ok, out launch);
    if (ok && launch) StartBridge();
    return r;
  }

  internal static int UninstallUi(Func<bool, string> work) {
    TaskDialog d = new TaskDialog(Name, LoadAppIcon(Path.Combine(InstallDir, "icon.ico")));
    TaskDialog.Page confirm = new TaskDialog.Page {
      Instruction = L("Mouse Bridge for Android deinstallieren?", "Uninstall Mouse Bridge for Android?"),
      Content = L("Das Programm, sein Eintrag im Startmenü und der automatische Start mit Windows werden entfernt.",
                  "This removes the program, its Start menu entry and its automatic start with Windows."),
      Verification = L("Auch Kopplung und Einstellungen löschen", "Also delete pairing and settings"),
      Buttons = new int[] { IdGo }, ButtonTexts = new string[] { L("Deinstallieren", "Uninstall") }, DefaultButton = IdGo,
      CommonButtons = TaskDialog.Cancel };
    TaskDialog.Page progress = new TaskDialog.Page {
      Instruction = L("Mouse Bridge for Android wird deinstalliert…", "Uninstalling Mouse Bridge for Android…"), Marquee = true, CommonButtons = TaskDialog.Cancel };
    TaskDialog.Page done = new TaskDialog.Page {
      Instruction = L("Mouse Bridge for Android wurde deinstalliert", "Mouse Bridge for Android has been uninstalled"),
      Content = L("Wenn du die Bridge nicht mehr nutzt, kannst du am Android-Gerät „Debugging über WLAN“ und die Entwickleroptionen wieder ausschalten.",
                  "If you no longer use the bridge, you can turn off \"Wireless debugging\" and the developer options on your Android device."),
      CommonButtons = TaskDialog.Close, AllowCancel = true };
    Func<string, TaskDialog.Page> failed = delegate(string err) {
      return new TaskDialog.Page { ErrorIcon = true, Instruction = L("Die Deinstallation ist fehlgeschlagen", "Uninstall failed"), Content = err,
                                   CommonButtons = TaskDialog.Close, AllowCancel = true };
    };
    bool ok, unused;
    int r = RunFlow(d, confirm, progress, done, failed, work, out ok, out unused);
    if (ok) ScheduleFolderRemoval();
    return r;
  }

  // Ein Fenster, drei Seiten: Rueckfrage -> Fortschritt (Arbeit laeuft im Hintergrund) -> Ergebnis.
  // work bekommt den Haken der Rueckfrage und liefert null (gelungen) oder eine Fehlermeldung.
  static int RunFlow(TaskDialog d, TaskDialog.Page confirm, TaskDialog.Page progress, TaskDialog.Page done,
                     Func<string, TaskDialog.Page> failed, Func<bool, string> work, out bool ok, out bool finalCheck) {
    int stage = 0; bool check = confirm.VerificationChecked; string error = null;
    ManualResetEvent finished = new ManualResetEvent(false);
    d.Handler = delegate(IntPtr hwnd, int msg, IntPtr w, IntPtr l) {
      if (msg == TaskDialog.TDN_VERIFICATION_CLICKED && stage == 0) check = w != IntPtr.Zero;
      else if ((msg == TaskDialog.TDN_CREATED || msg == TaskDialog.TDN_NAVIGATED) && stage == 1) {
        TaskDialog.SendMessage(hwnd, TaskDialog.TDM_SET_PROGRESS_BAR_MARQUEE, (IntPtr)1, IntPtr.Zero);
        TaskDialog.SendMessage(hwnd, TaskDialog.TDM_ENABLE_BUTTON, (IntPtr)TaskDialog.IDCANCEL, IntPtr.Zero);
      } else if (msg == TaskDialog.TDN_BUTTON_CLICKED) {
        if (stage == 0 && w.ToInt32() == IdGo) {
          stage = 1; bool c = check;
          d.Navigate(hwnd, progress);
          Thread t = new Thread(delegate() { try { error = work(c); } catch (Exception ex) { error = ex.Message; } finished.Set(); });
          t.IsBackground = true; t.Start();
          return 1;                                   // S_FALSE: Dialog bleibt offen
        }
        if (stage == 1) return 1;                     // waehrend der Arbeit nicht schliessen
      } else if (msg == TaskDialog.TDN_TIMER && stage == 1 && finished.WaitOne(0)) {
        stage = 2; d.Navigate(hwnd, error == null ? done : failed(error));
      }
      return 0;
    };
    bool v; d.Show(confirm, out v);
    ok = stage == 2 && error == null; finalCheck = ok && v;
    return stage == 0 ? Cancelled : ok ? 0 : 1;
  }

  [DllImport("user32.dll")] static extern uint GetDpiForSystem();
  static Icon LoadAppIcon(string path) {
    try { int dpi = 96; try { dpi = (int)GetDpiForSystem(); } catch { } int s = 32 * dpi / 96; return new Icon(path, s, s); }
    catch { return null; }
  }

  // ================= Installieren / Entfernen =================
  internal static string CheckSource() {
    if (!File.Exists(Path.Combine(SrcDir, "MouseBridgeForAndroid.ps1")))
      return L("Die Programmdateien wurden nicht gefunden. Entpacke zuerst das ganze ZIP-Archiv und starte Setup.exe dann aus dem entpackten Ordner.",
               "The program files were not found. First extract the entire ZIP archive, then run Setup.exe from the extracted folder.");
    if (!Environment.Is64BitOperatingSystem) return L("Mouse Bridge for Android benötigt Windows 10 oder 11 in der 64-Bit-Version.", "Mouse Bridge for Android requires 64-bit Windows 10 or 11.");
    return null;
  }

  static string Version(string dir) { try { return File.ReadAllText(Path.Combine(dir, "VERSION.txt")).Trim(); } catch { return "1.0.13"; } }

  // ---- Vorgaenger: bis 1.0.3 hiess das Programm "Android Mouse Bridge" (Ordner/Kennung AndroidMouseBridge) ----
  const string OldName = "Android" + " Mouse Bridge", OldId = "Android" + "MouseBridge", OldScript = OldId + ".ps1";
  static string OldInstallDir { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", OldId); } }
  static string OldStartupLink { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Startup), OldName + ".lnk"); } }
  // Alte Installation uebernehmen: beenden, Kopplung/Einstellungen und Protokoll in die neuen Ordner verschieben (sofern
  // dort noch nichts liegt), alte Verknuepfungen, den alten Eintrag unter Einstellungen > Apps und den alten Programmordner entfernen
  static void MigrateOld() {
    string oldKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\" + OldId;
    bool hasKey; using (RegistryKey k = Registry.CurrentUser.OpenSubKey(oldKey)) hasKey = k != null;
    if (!Directory.Exists(OldInstallDir) && !hasKey) return;
    StopBridge(OldScript, OldInstallDir, true);
    TryDelete(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), OldName + ".lnk"));
    TryDelete(OldStartupLink);
    Registry.CurrentUser.DeleteSubKeyTree(oldKey, false);
    foreach (Environment.SpecialFolder sf in new Environment.SpecialFolder[] { Environment.SpecialFolder.ApplicationData, Environment.SpecialFolder.LocalApplicationData }) {
      string from = Path.Combine(Environment.GetFolderPath(sf), OldId), to = Path.Combine(Environment.GetFolderPath(sf), AppId);
      try { if (Directory.Exists(from) && !Directory.Exists(to)) Directory.Move(from, to); } catch { }
    }
    // Direkt nach dem Beenden haelt der adb-Hintergrunddienst adb.exe noch kurz fest -> bis zu 5 s erneut versuchen
    if (File.Exists(Path.Combine(OldInstallDir, OldScript)) || Directory.Exists(OldInstallDir)) {
      for (int i = 0; i < 20 && Directory.Exists(OldInstallDir); i++) {
        try { Directory.Delete(OldInstallDir, true); } catch { if (i % 5 == 4) StopBridge(OldScript, OldInstallDir, true); Thread.Sleep(250); }
      }
    }
  }

  internal static string DoInstall(bool autostart) {
    try {
      MigrateOld();
      StopBridge();
      using (RegistryKey ro = Registry.CurrentUser.OpenSubKey(RunOnceKey, true)) if (ro != null) ro.DeleteValue(AppId + "Cleanup", false);
      Directory.CreateDirectory(InstallDir);
      InstallProgramFiles();
      foreach (string doc in new string[] { "README.md", "THIRD-PARTY-NOTICES.txt" }) {
        string p = Path.Combine(SetupDir, doc); if (File.Exists(p)) CopyFile(p, Path.Combine(InstallDir, doc));
      }
      CopyFile(Assembly.GetEntryAssembly().Location, Path.Combine(InstallDir, "Uninstall.exe"));
      foreach (string f in Directory.GetFiles(InstallDir, "*", SearchOption.AllDirectories)) DeleteFileW(f + ":Zone.Identifier");   // Herkunft "Internet"
      string wscript = Path.Combine(SystemDir, "wscript.exe"), args = "\"" + Path.Combine(InstallDir, "MouseBridgeForAndroid.vbs") + "\"";
      string icon = Path.Combine(InstallDir, "icon.ico");
      string desc = L("Maus und Tastatur des PCs auf dem Android-Gerät nutzen", "Use the mouse and keyboard of your PC on an Android device");
      CreateLink(StartMenuLink, wscript, args, InstallDir, icon, desc);
      if (autostart) CreateLink(StartupLink, wscript, args, InstallDir, icon, desc); else TryDelete(StartupLink);
      using (RegistryKey k = Registry.CurrentUser.CreateSubKey(UninstallKey)) {      // Einstellungen > Apps
        string un = "\"" + Path.Combine(InstallDir, "Uninstall.exe") + "\"";
        long size = 0; foreach (string f in Directory.GetFiles(InstallDir, "*", SearchOption.AllDirectories)) size += new FileInfo(f).Length;
        k.SetValue("DisplayName", Name); k.SetValue("DisplayVersion", Version(InstallDir)); k.SetValue("Publisher", Name);
        k.SetValue("DisplayIcon", icon); k.SetValue("InstallLocation", InstallDir); k.SetValue("InstallDate", DateTime.Now.ToString("yyyyMMdd"));
        k.SetValue("UninstallString", un); k.SetValue("QuietUninstallString", un + " /quiet");
        k.SetValue("NoModify", 1, RegistryValueKind.DWord); k.SetValue("NoRepair", 1, RegistryValueKind.DWord);
        k.SetValue("EstimatedSize", (int)(size / 1024), RegistryValueKind.DWord);
      }
      return null;
    } catch (Exception ex) { return ex.Message; }
  }

  internal static string DoUninstall(bool removeData) {
    try {
      StopBridge();
      TryDelete(StartMenuLink); TryDelete(StartupLink);
      Registry.CurrentUser.DeleteSubKeyTree(UninstallKey, false);
      if (removeData) {
        TryDeleteDir(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), AppId));
        TryDeleteDir(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), AppId));
      }
      return null;
    } catch (Exception ex) { return ex.Message; }
  }

  // Uninstall.exe liegt im Programmordner; sonst den Ordner aus dem Eintrag unter Einstellungen > Apps nehmen
  static void FindInstallDir() {
    if (File.Exists(Path.Combine(SetupDir, "MouseBridgeForAndroid.ps1"))) { InstallDir = SetupDir; return; }
    using (RegistryKey k = Registry.CurrentUser.OpenSubKey(UninstallKey)) {
      string loc = k == null ? null : k.GetValue("InstallLocation") as string;
      if (loc != null && File.Exists(Path.Combine(loc, "MouseBridgeForAndroid.ps1"))) InstallDir = loc;
    }
  }

  // Programmordner erst nach dem Ende dieses Prozesses loeschen (Uninstall.exe liegt darin) - unsichtbar, ohne Konsolenfenster.
  // Nur ein Ordner namens MouseBridgeForAndroid, in dem das Programm liegt.
  static void ScheduleFolderRemoval() {
    if (!string.Equals(Path.GetFileName(InstallDir), AppId, StringComparison.OrdinalIgnoreCase) ||
        !File.Exists(Path.Combine(InstallDir, "MouseBridgeForAndroid.ps1"))) return;
    string rmdir = "rmdir /s /q \"" + InstallDir + "\"";
    // Bleibt eine Datei gesperrt (der adb-Server laeuft aus diesem Ordner und wird von anderen Programmen weiter genutzt):
    // Rest bei der naechsten Anmeldung entfernen
    using (RegistryKey k = Registry.CurrentUser.CreateSubKey(RunOnceKey))
      k.SetValue(AppId + "Cleanup", "\"" + Path.Combine(SystemDir, "cmd.exe") + "\" /d /c " + rmdir);
    ProcessStartInfo psi = new ProcessStartInfo(Path.Combine(SystemDir, "cmd.exe"), "/d /c ping -n 3 127.0.0.1 >nul & " + rmdir +
      " & if not exist \"" + InstallDir + "\" reg delete HKCU\\" + RunOnceKey + " /v " + AppId + "Cleanup /f");
    psi.UseShellExecute = false; psi.CreateNoWindow = true; psi.WorkingDirectory = Path.GetTempPath();
    Process.Start(psi);
  }

  // Laufende Bridge beenden (Update/Deinstallation): PowerShell-Prozess des Programms, dann scrcpy/adb aus dem Programmordner.
  // Den adb-Server ("fork-server") nur mit stopAdbServer: Er ist ein gemeinsamer Hintergrunddienst. Laeuft er zufaellig
  // aus diesem Ordner, haengen auch andere Programme daran (z. B. Android Screen Mirror - dessen Bild riss beim Update ab).
  const string RunOnceKey = @"Software\Microsoft\Windows\CurrentVersion\RunOnce";
  static void StopBridge() { StopBridge("MouseBridgeForAndroid.ps1", InstallDir, false); }
  static void StopBridge(string script, string dir, bool stopAdbServer) {
    bool any = false;
    try {
      using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT ProcessId, CommandLine FROM Win32_Process WHERE Name='powershell.exe'"))
        foreach (ManagementBaseObject o in s.Get()) {
          string cl = o["CommandLine"] as string;
          if (cl == null || cl.IndexOf("\\" + script, StringComparison.OrdinalIgnoreCase) < 0) continue;
          try { Process.GetProcessById((int)(uint)o["ProcessId"]).Kill(); any = true; } catch { }
        }
    } catch { }
    if (any) Thread.Sleep(800);
    try {
      using (ManagementObjectSearcher s = new ManagementObjectSearcher("SELECT ProcessId, ExecutablePath, CommandLine FROM Win32_Process WHERE Name='scrcpy.exe' OR Name='adb.exe'"))
        foreach (ManagementBaseObject o in s.Get()) {
          string exe = o["ExecutablePath"] as string, cl = (o["CommandLine"] as string) ?? "";
          if (exe == null || !exe.StartsWith(dir + "\\", StringComparison.OrdinalIgnoreCase)) continue;
          if (!stopAdbServer && cl.IndexOf("fork-server", StringComparison.OrdinalIgnoreCase) >= 0) continue;
          try { Process p = Process.GetProcessById((int)(uint)o["ProcessId"]); p.Kill(); p.WaitForExit(3000); } catch { }
        }
    } catch { }
  }

  static void StartBridge() {
    try { Process.Start(new ProcessStartInfo(Path.Combine(SystemDir, "wscript.exe"), "\"" + Path.Combine(InstallDir, "MouseBridgeForAndroid.vbs") + "\"") { UseShellExecute = false }); } catch { }
  }

  // Programmdateien: app\ (x64-Ausgabe von scrcpy) in den Programmordner; auf Windows on ARM (z. B. Snapdragon X)
  // danach die ARM64-Ausgabe aus app\arm64\ darueber - nativ statt emuliert. Der Programmordner bleibt flach
  // (kein arm64-Unterordner). Dateien frueherer scrcpy-Versionen (bis 1.0.4: scrcpy 3.3.4 mit SDL2) werden entfernt.
  static readonly string[] ObsoleteFiles = { "SDL2.dll", "avcodec-61.dll", "avformat-61.dll", "avutil-59.dll", "swresample-5.dll", "icon.png" };
  static void InstallProgramFiles() {
    foreach (string f in Directory.GetFiles(SrcDir)) CopyFile(f, Path.Combine(InstallDir, Path.GetFileName(f)));
    foreach (string d in Directory.GetDirectories(SrcDir))
      if (!string.Equals(Path.GetFileName(d), "arm64", StringComparison.OrdinalIgnoreCase)) CopyDir(d, Path.Combine(InstallDir, Path.GetFileName(d)));
    string arm = Path.Combine(SrcDir, "arm64");
    if (IsArm64() && Directory.Exists(arm))
      foreach (string f in Directory.GetFiles(arm)) CopyFile(f, Path.Combine(InstallDir, Path.GetFileName(f)));
    foreach (string f in ObsoleteFiles) TryDelete(Path.Combine(InstallDir, f));
  }
  [DllImport("kernel32.dll")] static extern bool IsWow64Process2(IntPtr process, out ushort processMachine, out ushort nativeMachine);
  // Windows on ARM? IsWow64Process2 meldet die echte Prozessorarchitektur, auch wenn Setup selbst emuliert laeuft
  // (ab Windows 10 1709; sonst Umgebungsvariable). Im Zweifel x64 - das laeuft auch auf ARM (emuliert).
  internal static bool IsArm64() {
    try { ushort pm, nm; if (IsWow64Process2(Process.GetCurrentProcess().Handle, out pm, out nm)) return nm == 0xAA64; } catch { }
    string a = Environment.GetEnvironmentVariable("PROCESSOR_ARCHITEW6432") ?? Environment.GetEnvironmentVariable("PROCESSOR_ARCHITECTURE");
    return string.Equals(a, "ARM64", StringComparison.OrdinalIgnoreCase);
  }

  static void CopyDir(string src, string dst) {
    Directory.CreateDirectory(dst);
    foreach (string f in Directory.GetFiles(src)) CopyFile(f, Path.Combine(dst, Path.GetFileName(f)));
    foreach (string d in Directory.GetDirectories(src)) CopyDir(d, Path.Combine(dst, Path.GetFileName(d)));
  }
  // Direkt nach dem Beenden der Bridge kann eine Datei im Programmordner noch kurz belegt sein (ein Prozess endet
  // gerade erst, oder Windows liest das Symbol). Darum bis zu 10 s erneut versuchen, statt beim ersten Mal aufzugeben.
  // Unveraenderte Dateien bleiben unberuehrt - so auch adb.exe und ihre DLLs, die ein laufender adb-Server belegt. Nur wenn
  // sich eine adb-Datei geaendert hat und nicht ersetzt werden kann, wird der adb-Server beendet (er startet von selbst neu).
  static void CopyFile(string src, string dst) {
    if (File.Exists(dst) && SameContent(src, dst)) return;
    bool adbFile = Path.GetFileName(dst).StartsWith("adb", StringComparison.OrdinalIgnoreCase);
    for (int i = 0; ; i++) {
      try { File.Copy(src, dst, true); return; }
      catch (IOException) { if (i >= 40) throw; }
      catch (UnauthorizedAccessException) { if (i >= 40) throw; }
      if (i % 8 == 7) StopBridge("MouseBridgeForAndroid.ps1", InstallDir, adbFile);   // falls doch noch etwas aus dem Programmordner laeuft
      Thread.Sleep(250);
    }
  }
  static bool SameContent(string a, string b) {
    try {
      if (new FileInfo(a).Length != new FileInfo(b).Length) return false;
      using (System.Security.Cryptography.SHA256 h = System.Security.Cryptography.SHA256.Create())
      using (FileStream sa = File.OpenRead(a))
      using (FileStream sb = File.Open(b, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete)) {
        byte[] x = h.ComputeHash(sa), y = h.ComputeHash(sb);
        for (int i = 0; i < x.Length; i++) if (x[i] != y[i]) return false;
        return true;
      }
    } catch { return false; }
  }
  static void TryDelete(string f) { try { if (File.Exists(f)) File.Delete(f); } catch { } }
  static void TryDeleteDir(string d) { try { if (Directory.Exists(d)) Directory.Delete(d, true); } catch { } }
  [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern bool DeleteFileW(string path);

  // ---- Verknuepfung mit App-Kennung (System.AppUserModel.ID): Taskleiste und Benachrichtigungen ordnen das
  //      laufende Programm damit "Mouse Bridge for Android" zu (Name und Symbol aus dieser Verknuepfung) ----
  [ComImport, Guid("00021401-0000-0000-C000-000000000046")] class CShellLink { }
  [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("000214F9-0000-0000-C000-000000000046")]
  interface IShellLinkW {
    void GetPath(IntPtr pszFile, int cch, IntPtr pfd, uint fFlags);
    void GetIDList(out IntPtr ppidl);
    void SetIDList(IntPtr pidl);
    void GetDescription(IntPtr pszName, int cch);
    void SetDescription([MarshalAs(UnmanagedType.LPWStr)] string pszName);
    void GetWorkingDirectory(IntPtr pszDir, int cch);
    void SetWorkingDirectory([MarshalAs(UnmanagedType.LPWStr)] string pszDir);
    void GetArguments(IntPtr pszArgs, int cch);
    void SetArguments([MarshalAs(UnmanagedType.LPWStr)] string pszArgs);
    void GetHotkey(out short pwHotkey);
    void SetHotkey(short wHotkey);
    void GetShowCmd(out int piShowCmd);
    void SetShowCmd(int iShowCmd);
    void GetIconLocation(IntPtr pszIconPath, int cch, out int piIcon);
    void SetIconLocation([MarshalAs(UnmanagedType.LPWStr)] string pszIconPath, int iIcon);
    void SetRelativePath([MarshalAs(UnmanagedType.LPWStr)] string pszPathRel, uint dwReserved);
    void Resolve(IntPtr hwnd, uint fFlags);
    void SetPath([MarshalAs(UnmanagedType.LPWStr)] string pszFile);
  }
  [ComImport, InterfaceType(ComInterfaceType.InterfaceIsIUnknown), Guid("886D8EEB-8CF2-4446-8D02-CDBA1DBDCF99")]
  interface IPropertyStore {
    void GetCount(out uint c);
    void GetAt(uint i, out PropertyKey k);
    void GetValue(ref PropertyKey k, IntPtr pv);
    void SetValue(ref PropertyKey k, ref PropVariant pv);
    void Commit();
  }
  [StructLayout(LayoutKind.Sequential)] struct PropertyKey { public Guid fmtid; public uint pid; }
  [StructLayout(LayoutKind.Explicit)] struct PropVariant { [FieldOffset(0)] public ushort vt; [FieldOffset(8)] public IntPtr p; [FieldOffset(16)] public long pad; }

  static void CreateLink(string path, string target, string args, string workDir, string icon, string desc) {
    IShellLinkW l = (IShellLinkW)new CShellLink();
    try {
      l.SetPath(target); l.SetArguments(args); l.SetWorkingDirectory(workDir); l.SetIconLocation(icon, 0); l.SetDescription(desc);
      IPropertyStore ps = (IPropertyStore)l;
      PropertyKey key = new PropertyKey { fmtid = new Guid("9F4C2855-9F79-4B39-A8D0-E1D42DE1D5F3"), pid = 5 };   // PKEY_AppUserModel_ID
      PropVariant pv = new PropVariant { vt = 31, p = Marshal.StringToCoTaskMemUni(AppId) };                       // VT_LPWSTR
      try { ps.SetValue(ref key, ref pv); ps.Commit(); } finally { Marshal.FreeCoTaskMem(pv.p); }
      ((IPersistFile)l).Save(path, true);
    } finally { Marshal.ReleaseComObject(l); }
  }
}

// ================= Windows-Aufgabendialog (comctl32 v6, TaskDialogIndirect) =================
// Duenne Huelle um die Windows-Funktion: baut die Seitenbeschreibung (TASKDIALOGCONFIG) und leitet die
// Benachrichtigungen weiter. Aussehen, Abstaende und Schrift kommen vollstaendig von Windows.
class TaskDialog {
  public const int TDN_CREATED = 0, TDN_NAVIGATED = 1, TDN_BUTTON_CLICKED = 2, TDN_TIMER = 4, TDN_VERIFICATION_CLICKED = 8;
  public const uint TDM_NAVIGATE_PAGE = 0x0400 + 101, TDM_SET_PROGRESS_BAR_MARQUEE = 0x0400 + 107, TDM_ENABLE_BUTTON = 0x0400 + 111;
  public const int Cancel = 0x0008, Close = 0x0020;     // TDCBF_CANCEL_BUTTON, TDCBF_CLOSE_BUTTON
  public const int IDCANCEL = 2, IDCLOSE = 8;
  const int TDF_USE_HICON_MAIN = 0x0002, TDF_ALLOW_DIALOG_CANCELLATION = 0x0008, TDF_VERIFICATION_FLAG_CHECKED = 0x0100,
            TDF_SHOW_MARQUEE_PROGRESS_BAR = 0x0400, TDF_CALLBACK_TIMER = 0x0800;
  static readonly IntPtr TD_ERROR_ICON = (IntPtr)0xFFFE;

  public class Page {
    public string Instruction, Content, Verification, Footer;
    public bool VerificationChecked, Marquee, ErrorIcon, AllowCancel;
    public int CommonButtons, DefaultButton;
    public int[] Buttons = new int[0]; public string[] ButtonTexts = new string[0];
  }
  public delegate int NotifyHandler(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam);
  public NotifyHandler Handler;

  [StructLayout(LayoutKind.Sequential, Pack = 1)]
  struct Config {
    public uint cbSize; public IntPtr hwndParent, hInstance; public int dwFlags, dwCommonButtons;
    public IntPtr pszWindowTitle, hMainIcon, pszMainInstruction, pszContent;
    public uint cButtons; public IntPtr pButtons; public int nDefaultButton;
    public uint cRadioButtons; public IntPtr pRadioButtons; public int nDefaultRadioButton;
    public IntPtr pszVerificationText, pszExpandedInformation, pszExpandedControlText, pszCollapsedControlText, hFooterIcon, pszFooter;
    public IntPtr pfCallback, lpCallbackData; public uint cxWidth;
  }
  delegate int Callback(IntPtr hwnd, int msg, IntPtr wParam, IntPtr lParam, IntPtr refData);
  [DllImport("comctl32.dll")] static extern int TaskDialogIndirect(IntPtr config, out int button, out int radio, [MarshalAs(UnmanagedType.Bool)] out bool verification);
  [DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);

  // Alle Seiten gleich breit (in Dialogeinheiten), damit das Fenster beim Weiterschalten nicht springt
  public const int WidthDlu = 250;
  readonly string title; readonly Icon icon;
  readonly List<IntPtr> allocs = new List<IntPtr>();
  readonly Callback callback;                         // Feld haelt den Delegaten am Leben, solange Windows ihn aufruft
  public TaskDialog(string title, Icon icon) {
    this.title = title; this.icon = icon;
    callback = delegate(IntPtr h, int m, IntPtr w, IntPtr l, IntPtr r) { return Handler != null ? Handler(h, m, w, l) : 0; };
  }

  IntPtr Str(string s) { if (s == null) return IntPtr.Zero; IntPtr p = Marshal.StringToHGlobalUni(s); allocs.Add(p); return p; }
  IntPtr Build(Page p) {
    Config c = new Config();
    c.cbSize = (uint)Marshal.SizeOf(typeof(Config));
    c.dwFlags = TDF_CALLBACK_TIMER | (p.Marquee ? TDF_SHOW_MARQUEE_PROGRESS_BAR : 0) | (p.VerificationChecked ? TDF_VERIFICATION_FLAG_CHECKED : 0)
              | (p.AllowCancel ? TDF_ALLOW_DIALOG_CANCELLATION : 0);
    if (p.ErrorIcon) c.hMainIcon = TD_ERROR_ICON;
    else if (icon != null) { c.dwFlags |= TDF_USE_HICON_MAIN; c.hMainIcon = icon.Handle; }
    c.dwCommonButtons = p.CommonButtons;
    c.pszWindowTitle = Str(title); c.pszMainInstruction = Str(p.Instruction); c.pszContent = Str(p.Content);
    c.pszVerificationText = Str(p.Verification); c.pszFooter = Str(p.Footer);
    if (p.Buttons.Length > 0) {
      int size = 4 + IntPtr.Size;                     // TASKDIALOG_BUTTON (gepackt): int nButtonID, PCWSTR pszButtonText
      IntPtr a = Marshal.AllocHGlobal(size * p.Buttons.Length); allocs.Add(a);
      for (int i = 0; i < p.Buttons.Length; i++) { Marshal.WriteInt32(a, i * size, p.Buttons[i]); Marshal.WriteIntPtr(a, i * size + 4, Str(p.ButtonTexts[i])); }
      c.cButtons = (uint)p.Buttons.Length; c.pButtons = a;
    }
    c.nDefaultButton = p.DefaultButton;
    c.cxWidth = WidthDlu;
    c.pfCallback = Marshal.GetFunctionPointerForDelegate(callback);
    IntPtr mem = Marshal.AllocHGlobal(Marshal.SizeOf(typeof(Config))); allocs.Add(mem);
    Marshal.StructureToPtr(c, mem, false);
    return mem;
  }

  public int Show(Page first, out bool verification) {
    int button, radio;
    try {
      int hr = TaskDialogIndirect(Build(first), out button, out radio, out verification);
      if (hr != 0) Marshal.ThrowExceptionForHR(hr);
      return button;
    } finally { foreach (IntPtr a in allocs) Marshal.FreeHGlobal(a); allocs.Clear(); }
  }
  public void Navigate(IntPtr hwnd, Page p) { SendMessage(hwnd, TDM_NAVIGATE_PAGE, IntPtr.Zero, Build(p)); }
}
