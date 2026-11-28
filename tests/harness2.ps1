# Ergaenzungen: Bildschirmaufnahme (inkl. Ebenen-Fenster), Tasten per Scancode, Fensterpruefungen
if (-not ('TH2' -as [type])) {
Add-Type -Language CSharp -ReferencedAssemblies System.Drawing, System.Drawing.Primitives, System.Windows.Forms @"
using System; using System.Drawing; using System.Drawing.Imaging; using System.Runtime.InteropServices; using System.Text; using System.Threading;
public static class TH2 {
  [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
  [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
  [DllImport("gdi32.dll")] static extern bool BitBlt(IntPtr d, int x, int y, int w, int h, IntPtr s, int sx, int sy, uint rop);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [DllImport("user32.dll")] static extern IntPtr WindowFromPoint(POINT p);
  [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, uint f);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, string l, uint f, uint t, out IntPtr r);
  [StructLayout(LayoutKind.Sequential)] struct KI { public ushort vk, scan; public uint flags, time; public IntPtr extra; public int p1, p2; }
  [StructLayout(LayoutKind.Explicit)] struct IN { [FieldOffset(0)] public uint type; [FieldOffset(8)] public KI ki; }
  [DllImport("user32.dll")] static extern uint SendInput(uint n, IN[] i, int size);
  public static void Scan(ushort sc, bool ext, bool up) { IN[] a = new IN[1]; a[0].type = 1; a[0].ki.scan = sc; a[0].ki.flags = 0x8u | (ext ? 1u : 0u) | (up ? 2u : 0u); SendInput(1, a, Marshal.SizeOf(typeof(IN))); }
  public static void ScanTap(ushort sc) { Scan(sc, false, false); Thread.Sleep(15); Scan(sc, false, true); Thread.Sleep(15); }
  public static string ClassAt(int x, int y) { POINT p; p.X = x; p.Y = y; IntPtr h = GetAncestor(WindowFromPoint(p), 2); StringBuilder s = new StringBuilder(256); GetClassName(h, s, 256); return s.ToString(); }
  public static string FgClass() { StringBuilder s = new StringBuilder(256); GetClassName(GetForegroundWindow(), s, 256); return s.ToString(); }
  // Bildschirmausschnitt inkl. Ebenen-Fenstern (CAPTUREBLT)
  public static Bitmap Grab(int x, int y, int w, int h) {
    Bitmap b = new Bitmap(w, h, PixelFormat.Format32bppArgb);
    using (Graphics g = Graphics.FromImage(b)) { IntPtr dc = g.GetHdc(), sdc = GetDC(IntPtr.Zero); BitBlt(dc, 0, 0, w, h, sdc, x, y, 0x00CC0020 | 0x40000000); ReleaseDC(IntPtr.Zero, sdc); g.ReleaseHdc(dc); }
    return b;
  }
  // Pixel, die sich von einem Vergleichsbild unterscheiden: Anzahl und Begrenzungsrechteck
  public static int DiffCount, DiffL, DiffT, DiffR, DiffB; public static Color DiffAvg;
  public static void Diff(Bitmap a, Bitmap b, int tol) {
    DiffCount = 0; DiffL = int.MaxValue; DiffT = int.MaxValue; DiffR = -1; DiffB = -1; long r = 0, g = 0, bl = 0;
    for (int y = 0; y < a.Height; y++) for (int x = 0; x < a.Width; x++) {
      Color p = a.GetPixel(x, y), q = b.GetPixel(x, y);
      if (Math.Abs(p.R - q.R) + Math.Abs(p.G - q.G) + Math.Abs(p.B - q.B) > tol) { DiffCount++; if (x < DiffL) DiffL = x; if (x > DiffR) DiffR = x; if (y < DiffT) DiffT = y; if (y > DiffB) DiffB = y; r += q.R; g += q.G; bl += q.B; }
    }
    DiffAvg = DiffCount > 0 ? Color.FromArgb((int)(r / DiffCount), (int)(g / DiffCount), (int)(bl / DiffCount)) : Color.Empty;
  }
  public static double Lum(Color c) { Func<int, double> f = v => { double s = v / 255.0; return s <= 0.03928 ? s / 12.92 : Math.Pow((s + 0.055) / 1.055, 2.4); }; return 0.2126 * f(c.R) + 0.7152 * f(c.G) + 0.0722 * f(c.B); }
  public static double Contrast(Color a, Color b) { double l1 = Lum(a), l2 = Lum(b); return (Math.Max(l1, l2) + 0.05) / (Math.Min(l1, l2) + 0.05); }
  public static Color Avg(Bitmap a) { long r = 0, g = 0, b = 0; int n = 0; for (int y = 0; y < a.Height; y += 2) for (int x = 0; x < a.Width; x += 2) { Color p = a.GetPixel(x, y); r += p.R; g += p.G; b += p.B; n++; } return Color.FromArgb((int)(r / n), (int)(g / n), (int)(b / n)); }
}
"@
}
function Set-Theme([int]$light) {
  $k = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
  Set-ItemProperty $k AppsUseLightTheme $light; Set-ItemProperty $k SystemUsesLightTheme $light
  $r = [IntPtr]::Zero; [TH2]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [IntPtr]::Zero, 'ImmersiveColorSet', 2, 3000, [ref]$r) | Out-Null
  Start-Sleep 2
}
# Testfenster "immer oben" an einer Stelle (fuer F-10); liefert die Form
function New-TopWindow($x, $y, $w, $h) {
  $f = New-Object System.Windows.Forms.Form
  $f.FormBorderStyle = 'None'; $f.StartPosition = 'Manual'; $f.TopMost = $true; $f.ShowInTaskbar = $false
  $f.Bounds = New-Object System.Drawing.Rectangle($x, $y, $w, $h); $f.BackColor = [System.Drawing.Color]::Orange
  $Global:TopClicks = 0; $f.Add_MouseDown({ $Global:TopClicks++ })
  $f.Show(); [System.Windows.Forms.Application]::DoEvents(); $f
}
