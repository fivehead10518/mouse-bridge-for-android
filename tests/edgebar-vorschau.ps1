# Vorschau der Rand-Anzeige am echten Bildschirm, ohne Geraet und ohne Bridge.
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File edgebar-vorschau.ps1 [-Seite links|rechts] [-Hoehe 0.5]
#       [-Ablauf wechsel|abbruch] [-Hintergrund keiner|hell|dunkel] [-Frames <Ordner>]
# -Hintergrund legt eine Testseite unter die Anzeige; -Frames speichert Einzelbilder der Kante (bremst die Anzeige).
param([ValidateSet('links','rechts')][string]$Seite = 'rechts', [double]$Hoehe = 0.5,
      [ValidateSet('wechsel','abbruch')][string]$Ablauf = 'wechsel',
      [ValidateSet('keiner','hell','dunkel')][string]$Hintergrund = 'keiner', [string]$Frames = '')
$using = 'using System; using System.Diagnostics; using System.Drawing; using System.Runtime.InteropServices; using System.Windows.Forms;'
$driver = @'
public static class EdgeBarPreview {
  [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr v);
  [DllImport("winmm.dll")] static extern int timeBeginPeriod(int ms);
  // wie die Bridge: keine Drosselung als Hintergrundprozess (sonst misst die Vorschau zu lange Zeiten)
  [StructLayout(LayoutKind.Sequential)] struct Throttling { public uint Version, ControlMask, StateMask; }
  [DllImport("kernel32.dll")] static extern bool SetProcessInformation(IntPtr h, int cls, ref Throttling info, int size);
  [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
  static object Get(string n) { return typeof(EdgeBar).GetField(n, System.Reflection.BindingFlags.NonPublic | System.Reflection.BindingFlags.Static).GetValue(null); }
  public static string Run(bool left, double height, bool abort, string bg, string frames) {
    SetProcessDpiAwarenessContext((IntPtr)(-4)); timeBeginPeriod(1);
    Throttling p = new Throttling { Version = 1, ControlMask = 0x1 | 0x4 }; SetProcessInformation(GetCurrentProcess(), 4, ref p, Marshal.SizeOf(typeof(Throttling)));
    Rectangle s = Screen.PrimaryScreen.Bounds; int y = s.Top + (int)((s.Height - 1) * height);
    Form page = null;
    if (bg != "keiner") {
      bool dark = bg == "dunkel";
      page = new Form { FormBorderStyle = FormBorderStyle.None, StartPosition = FormStartPosition.Manual, Bounds = s, TopMost = true, ShowInTaskbar = false, BackColor = dark ? Color.FromArgb(28, 30, 34) : Color.White };
      page.Paint += delegate(object o, PaintEventArgs e) {
        using (Font f = new Font("Segoe UI", 11)) using (Brush b = new SolidBrush(dark ? Color.Gainsboro : Color.FromArgb(40, 40, 40)))
          for (int i = 0; i * 44 < s.Height; i++) for (int k = 0; k * 520 < s.Width; k++) e.Graphics.DrawString("Zeile " + i + ": Der Rand gibt nach wie Wackelpudding", f, b, k * 520 + 14, i * 44);
      };
      page.Show(); Application.DoEvents(); System.Threading.Thread.Sleep(300);
    }
    EdgeBar.Live = frames == "";                                            // sonst fehlt die Anzeige auf den Einzelbildern
    EdgeBar.Init();
    System.Reflection.MethodInfo draw = typeof(EdgeBar).GetMethod("Tick", System.Reflection.BindingFlags.NonPublic | System.Reflection.BindingFlags.Static);
    ((System.Windows.Forms.Timer)Get("timer")).Interval = 100000;            // die Vorschau taktet selbst, um messen zu koennen
    Stopwatch w = Stopwatch.StartNew(); bool switched = false, seen = false; int n = 0; double sum = 0, max = 0, begin = 0;
    while (w.ElapsedMilliseconds < 6000) {
      double t = w.ElapsedMilliseconds / 900.0;
      if (!switched && t <= (abort ? 0.95 : 1)) { double b0 = w.Elapsed.TotalMilliseconds; EdgeBar.Progress(s, left, y, t); begin = Math.Max(begin, w.Elapsed.TotalMilliseconds - b0); }
      if (!abort && !switched && t > 1) { switched = true; EdgeBar.Switched(s, left, y); }
      Application.DoEvents();
      bool on = Get("mode").ToString() != "Hidden";
      if (on) {
        seen = true; double t0 = w.Elapsed.TotalMilliseconds; draw.Invoke(null, null); double ms = w.Elapsed.TotalMilliseconds - t0; sum += ms; max = Math.Max(max, ms); n++;
        if (frames != "" && n % 2 == 0) {
          int gw = (int)(200 * (double)Get("S"));
          using (Bitmap b = new Bitmap(gw, s.Height)) { using (Graphics g = Graphics.FromImage(b)) g.CopyFromScreen(left ? s.Left : s.Right - gw, s.Top, 0, 0, b.Size, CopyPixelOperation.SourceCopy); b.Save(System.IO.Path.Combine(frames, w.ElapsedMilliseconds.ToString("0000") + ".png")); }
        }
      } else if (seen) break;
      System.Threading.Thread.Sleep(on ? 10 : 1);
    }
    string r = string.Format("Bilder {0}, pro Bild im Mittel {1:F1} ms, max {2:F1} ms; Beginn (Bildschirm lesen) {3:F0} ms; Ende nach {4} ms, ausgeblendet={5}, Timer aus={6}",
      n, sum / Math.Max(1, n), max, begin, w.ElapsedMilliseconds, !(bool)Get("visible"), !((System.Windows.Forms.Timer)Get("timer")).Enabled);
    if (page != null) page.Close();
    return r;
  }
}
'@
Add-Type -ReferencedAssemblies System.Windows.Forms, System.Drawing, System.Core -Language CSharp -TypeDefinition ($using + "`n" + (Get-Content -Raw (Join-Path $PSScriptRoot '..\app\MouseBridgeForAndroid-EdgeBar.cs')) + "`n" + $driver)
if ($Frames) { New-Item -ItemType Directory -Force $Frames | Out-Null; $Frames = (Resolve-Path $Frames).Path }
[EdgeBarPreview]::Run($Seite -eq 'links', $Hoehe, $Ablauf -eq 'abbruch', $Hintergrund, $Frames)
