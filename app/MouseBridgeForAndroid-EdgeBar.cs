// Optionale Rand-Anzeige fuer Mouse Bridge for Android: "Verschmelzen" - die Bildschirmkante gibt nach wie Wackelpudding.
//
//  - Nur wenn die Geraeteseite offen ist (neue Verbindung oder Geraetedisplay war aus, siehe gestureFirst in der
//    Bridge). Danach und in Ruhe liegt nichts ueber dem Bildschirm.
//  - Druecken (ab ShowAt): von der Zeigerhoehe aus entsteht an der Kante eine schwarze Schicht, als gehoerte sie zum
//    Bildschirmrand. Der Zeiger drueckt eine Delle nach aussen hinein; das Bild daneben wird mitgezogen (Verzerrung).
//  - Wechsel: die Delle oeffnet sich nach oben und unten, bis die ganze Kante frei ist; hinter den Fronten laeuft die
//    Verzerrung als Welle aus, dann leuchtet die Kante einmal in Akzentfarbe. Abbruch: siehe ReleaseS.
//  - Farbe der Linie: Windows-Akzentfarbe in der Fluent-Stufe fuers aktuelle Design (hell: AccentDark1, dunkel:
//    AccentLight2); bei zu wenig Kontrast zum Hintergrund (< 3:1) die naechste passende Stufe.
//  - Verzerrung: ein eigener Thread liest den Bildschirmstreifen an der Kante laufend mit (~17 ms pro Lesen), damit Inhalte
//    darunter lebendig bleiben (Scrollleisten, Videos). Dafuer ist das Fenster von Bildschirmaufnahmen ausgenommen - auf
//    Screenshots fehlt es. Geht das nicht (oder laufen die Tests, log.on), wird nur einmal vor dem Anzeigen gelesen.
//    Das Bild bleibt im Arbeitsspeicher und wird danach verworfen.
//  - Sind die Windows-Animationseffekte aus: ruhige Delle ohne Verzerrung, beim Wechsel kurz die Akzentkante.
//
// ENTFERNEN: diese Datei loeschen (oder Enabled = false setzen) und die Bridge neu starten.
//
// Hinweis: keine using-Zeilen - die Datei wird an den Code in MouseBridgeForAndroid.ps1 angehaengt.

public static class EdgeBar {
  public static bool Enabled = true;          // Anzeige ganz aus
  public static bool Live = true;             // Bildschirm unter der Verzerrung laufend mitlesen

  // ---- Einstellen (Pixel bei 100 % Skalierung) ----
  const double Thick = 4.5;                   // Dicke der schwarzen Schicht
  const double Warp = 4;                      // Verzerrung des Bildes neben der Kante (0 = aus)
  const double Tempo = 1.0;                   // Tempo nach dem Wechsel und beim Loslassen (1 = 100 %)
  const double Line = 0.45;                   // Deckkraft der Akzentlinie (0..1)
  const double WarpDepth = 176;               // so weit ins Bild hinein reicht die Verzerrung
  // Erst ab diesem Druck (0..1) zeigen, damit blosses Beruehren des Rands nichts ausloest
  const double ShowAt = 0.35;
  const int IdleMs = 500;                     // so lange kein Druck -> zuruecknehmen (die Bridge zaehlt danach noch weiter: FirstPushPauseMs)
  const int WakeWaitMs = 1500;                // ... nach vollem Druck so lange auf den Wechsel warten (wie DarkEnterWaitMs der Bridge)
  // Abbruch: das Druecken laeuft in dieser Zeit (s) ruhig rueckwaerts - kein Nachfedern, kein Zittern, keine Welle, damit
  // es nie nach einer Verbindung aussieht
  const double ReleaseS = 0.45;
  const double FollowMs = 50;                 // wie weich die Delle dem Druck folgt (groesser = sanfter)
  // Letztes Stueck vor dem Wechsel: Schicht und Verzerrung nehmen exponentiell zu (Zuschlag beim vollen Druck, 0 = aus)
  const double PullFrom = 0.55, PullThick = 0.5, PullWarp = 0.7;

  // Laengen ENTLANG der Kante sind in 1/316 der Monitorhoehe angegeben (U = Pixel pro Einheit)
  const double Units = 316;
  const double Front = 430;                   // Tempo der Oeffnung nach oben/unten (Einheiten pro Sekunde)
  const double DentS = 14;                    // halbe Breite der Delle
  const double Local = 65;                    // so weit reicht die schwarze Schicht beim Druecken nach oben und unten

  // ---------- Win32 ----------
  [StructLayout(LayoutKind.Sequential)] struct PT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] struct SZ { public int W, H; }
  [StructLayout(LayoutKind.Sequential, Pack = 1)] struct BLEND { public byte Op, Flags, Alpha, Format; }
  [DllImport("user32.dll")] static extern bool UpdateLayeredWindow(IntPtr h, IntPtr dst, ref PT pos, ref SZ size, IntPtr src, ref PT srcPos, int key, ref BLEND b, int flags);
  [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
  [DllImport("user32.dll")] static extern bool SetWindowDisplayAffinity(IntPtr h, uint affinity);
  [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] static extern bool SystemParametersInfo(int action, int param, ref bool value, int ini);
  [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr dc);
  [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr dc);
  [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc, IntPtr o);
  [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr o);
  [StructLayout(LayoutKind.Sequential)] struct BMI { public int Size, W, H; public short Planes, Bits; public int Comp, ImgSize, Xp, Yp, Used, Imp, Colors; }
  [DllImport("gdi32.dll")] static extern IntPtr CreateDIBSection(IntPtr dc, ref BMI bi, int usage, out IntPtr bits, IntPtr sec, int off);
  [DllImport("gdi32.dll")] static extern bool BitBlt(IntPtr d, int x, int y, int w, int h, IntPtr s, int sx, int sy, int rop);
  [DllImport("user32.dll")] static extern IntPtr MonitorFromPoint(PT p, int flags);
  [DllImport("shcore.dll")] static extern int GetDpiForMonitor(IntPtr m, int type, out uint x, out uint y);
  // Masse oben gelten fuer 100 % Skalierung; auf skalierten Displays entsprechend vergroessern
  static double S = 1;
  static void ReadScale() {
    try { uint dx, dy; PT p = new PT { X = scr.Left + scr.Width / 2, Y = scr.Top + scr.Height / 2 };
      if (GetDpiForMonitor(MonitorFromPoint(p, 2), 0, out dx, out dy) == 0 && dx > 0) S = dx / 96.0; } catch { S = 1; }
  }

  // Klick-durchlaessiges, nie aktives, immer oberstes Fenster ohne Taskleisten-Eintrag
  class BarForm : Form {
    public BarForm() { FormBorderStyle = FormBorderStyle.None; ShowInTaskbar = false; StartPosition = FormStartPosition.Manual; }
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams {
      get { CreateParams cp = base.CreateParams; cp.ExStyle |= 0x80000 | 0x20 | 0x80 | 0x8000000 | 0x8; return cp; }  // LAYERED|TRANSPARENT|TOOLWINDOW|NOACTIVATE|TOPMOST
    }
  }

  // ---------- Zustand ----------
  enum Mode { Hidden, Pressing, Releasing, Merging }
  static BarForm form;
  static System.Windows.Forms.Timer timer;
  static readonly Stopwatch clock = Stopwatch.StartNew();
  static Mode mode = Mode.Hidden;
  static Rectangle scr; static bool leftEdge; static int cy;
  static bool owed;                           // erste Geste gesehen: der naechste Wechsel wird gezeigt (genau einmal)
  static double releaseFrom;                  // Druck beim Loslassen
  static bool burst;                          // Wechsel ist erfolgt: Delle erst voll aufbauen, dann laeuft die Welle los
  static double target, press;                // Druck 0..1: Ziel und angezeigter (weich nachgefuehrter) Wert
  static double time, phase;                  // Sekunden seit Beginn der Geste bzw. seit Wechsel/Loslassen
  static long lastProgressMs, lastTickMs;
  static Color fill;
  static bool animations = true, visible;
  static double[] th, vel;                    // Schicht: Dicke und Geschwindigkeit je Stuetzpunkt entlang der Kante
  static double U = 1, step = 1;              // Pixel pro Einheit, Pixel zwischen zwei Stuetzpunkten
  // Fensterstreifen bw x bh an der Kante: back = gelesener Bildschirm, pix = Ausgabe (vormultipliziert)
  static int bw, bh; static int[] pix, back, fall; static bool haveBack;
  const int Bands = 32;                       // Zeilenbloecke fuer das parallele Zeichnen
  static IntPtr dibDc, dib, dibBits, dibOld;

  // UI-Thread, einmal beim Start
  public static void Init() {
    if (!Enabled) return;
    form = new BarForm();
    IntPtr hdl = form.Handle;                 // Fenster-Handle anlegen (fuer BeginInvoke aus anderen Threads)
    timer = new System.Windows.Forms.Timer(); timer.Interval = 15;
    timer.Tick += delegate(object s, EventArgs e) { Tick(); };
  }

  // UI-Thread (aus Raw Input): Druck beim ersten Durchdruecken, f = 0..1. Hier nicht zeichnen (kommt pro Mausimpuls)
  public static void Progress(Rectangle screen, bool left, int y, double f) {
    if (form == null) return;
    if (burst) return;                                     // der Wechsel laeuft schon - nichts mehr zuruecknehmen
    if (f <= 0 && mode == Mode.Pressing) { Release(); return; }             // die Bridge hat die Geste abgebrochen
    if (f < ShowAt) return;
    owed = true;
    if (mode == Mode.Hidden || mode == Mode.Merging || screen != scr || left != leftEdge) Begin(screen, left, y);
    if (mode == Mode.Releasing) mode = Mode.Pressing;      // ab der sichtbaren Form weiter, ohne Sprung
    cy = y;
    target = Math.Max(0, Math.Min(1, (f - ShowAt) / (1 - ShowAt)));
    lastProgressMs = clock.ElapsedMilliseconds;
  }

  // beliebiger Thread: Maus ist gerade aufs Geraet gewechselt
  public static void Switched(Rectangle screen, bool left, int y) {
    if (form == null) return;
    form.BeginInvoke((MethodInvoker)delegate {
      // Ist noch etwas zu sehen (schnelles Hin und Her, ausklingende Welle), gehoert die Welle auch zu diesem Wechsel
      if (!owed && mode == Mode.Hidden) return;
      owed = false;
      // nach dem Aufwecken des Geraets kann die Schicht schon zurueckgefedert sein
      if (mode == Mode.Hidden || screen != scr || left != leftEdge) Begin(screen, left, y);
      if (mode == Mode.Hidden) return;
      if (mode == Mode.Merging) press = 0;                 // Welle laeuft noch: von vorn
      cy = y; mode = Mode.Pressing; target = 1; burst = true; lastProgressMs = clock.ElapsedMilliseconds;
    });
  }

  static void Begin(Rectangle screen, bool left, int y) {
    Hide();
    scr = screen; leftEdge = left; cy = y;
    ReadScale();
    U = scr.Height / Units; step = 8 * S;
    int n = (int)Math.Ceiling(scr.Height / step) + 2;
    th = new double[n]; vel = new double[n];
    if (!MakeDib()) return;
    ReadStrip(); ReadTheme();
    StartReader();
    target = press = time = phase = 0; burst = false;
    mode = Mode.Pressing; lastProgressMs = lastTickMs = clock.ElapsedMilliseconds;
    timer.Start();
  }

  static void Release() { mode = Mode.Releasing; phase = 0; releaseFrom = press; }

  static void Hide() {
    reader++;                                 // Lese-Thread beenden
    burst = false;
    mode = Mode.Hidden; timer.Stop(); visible = false; ShowWindow(form.Handle, 0);
    if (dib != IntPtr.Zero) { SelectObject(dibDc, dibOld); DeleteObject(dib); DeleteDC(dibDc); dib = IntPtr.Zero; }
    pix = back = null; haveBack = false;      // gelesenes Bild verwerfen
  }

  // ---------- Bewegung ----------
  static double Smooth(double x) { x = Math.Max(0, Math.Min(1, x)); return x * x * (3 - 2 * x); }
  static double Bell(double x, double s) { return Math.Exp(-x * x / (2 * s * s)); }
  static double Dist(double y) { return Math.Abs(y - (cy - scr.Top)) / U; }   // Abstand zur Druckstelle in Einheiten

  // Zug kurz vor dem Wechsel: 0 bis PullFrom, dann exponentiell auf 1 (kurz vor vollem Druck, weil die Delle nachlaeuft)
  static double Pull() { double x = Math.Max(0, Math.Min(1, (press - PullFrom) / (0.93 - PullFrom))); return (Math.Exp(3 * x) - 1) / (Math.Exp(3) - 1); }

  // 1 rund um die Druckstelle, laeuft bei der Entfernung r weich auf 0 aus
  static double Around(double d, double r) { return 1 - Smooth((d - r) / 45 + 0.5); }

  // Zielform beim Druecken: Schicht waechst von der Druckstelle aus, darin die Delle mit aufgequollenen Raendern
  static double PressShape(double d) {
    double layer = Smooth(press / 0.6) * Around(d, Local * Smooth(press / 0.6)), dent = Smooth(press * 1.15);
    double r = layer * (1 - dent * Bell(d, DentS) * 1.08) + 0.45 * dent * Bell(d - DentS * 2.6, DentS * 0.8) * Smooth(press / 0.5);
    if (animations && mode == Mode.Pressing && press > 0.75) r += Math.Sin(time * 70) * (press - 0.75) * 0.5 * Bell(d - DentS * 2, DentS);   // gespannt
    return r * Thick * (1 + PullThick * Pull() * Bell(d, 60));            // am staerksten rund um den Zeiger
  }
  // Zielform nach dem Wechsel: die Delle oeffnet sich; ausserhalb der Schicht laeuft nur ein flacher Wulst weiter
  static double OpenShape(double d) {
    double fr = phase * Front + 8;
    return Thick * (Smooth((d - fr) / 30 + 0.5) * Around(d, Local) + 0.5 * Bell(d - fr - 22, 14)) * (1 - Smooth((phase - 0.35) / 0.4));
  }
  // Verzerrung entlang der Kante (-1..1): > 0 zieht das Bild nach aussen
  static double DentWarp(double d) { return Smooth(press * 1.1) * (1 + PullWarp * Pull()) * (Bell(d, DentS * 1.4) - 0.45 * Bell(d - DentS * 2.8, DentS * 1.1)); }
  static double WarpShape(double d) {
    if (mode != Mode.Merging) return DentWarp(d);
    // die Verzerrung der Delle klingt aus, waehrend die Welle hinter den Fronten nach oben und unten laeuft
    double b = phase * Front - d, k = Smooth(phase / 0.12);
    double w = b < -30 ? 0 : Smooth((b + 30) / 40) * Math.Cos(b / 19) * Math.Exp(-Math.Max(0, b) / 85) * (1 - Smooth((phase - 0.6) / 0.5));
    return w * k + (1 - k) * DentWarp(d);
  }
  static double Fade() { return mode == Mode.Releasing ? 1 - Smooth((phase - ReleaseS) / 0.15) : 1; }
  static double Reach() { return Math.Max(Dist(0), Dist(scr.Height)) / Front; }   // Sekunden, bis beide Ecken erreicht sind
  static double LineAlpha(double d) {
    if (mode == Mode.Pressing) return press * Bell(d, DentS * 2.3);
    if (mode == Mode.Releasing) return press * Bell(d, DentS * 2.3) * (1 - Smooth(phase / 0.25));
    if (!animations) return 1;
    double fr = phase * Front, r = Reach();
    return Smooth((fr - d) / 40 + 0.5) * (1 - Smooth((phase - r - 0.3) / 0.4)) * (0.65 + 0.35 * Bell(d - fr, 28) + 0.35 * Bell(phase - r - 0.1, 0.09));
  }

  static void Tick() {
    if (mode == Mode.Hidden) { timer.Stop(); return; }
    long now = clock.ElapsedMilliseconds;
    double dt = Math.Min(50, now - lastTickMs) / 1000.0; lastTickMs = now;
    if (dt <= 0) return;
    time += dt;
    if (mode == Mode.Pressing) {
      if (burst && press >= 0.9) { burst = false; mode = Mode.Merging; phase = 0; }
      // voller Druck: der Wechsel kommt noch (das Geraet wacht auf) - so lange stehen lassen
      else if (now - lastProgressMs >= (target >= 1 ? WakeWaitMs : IdleMs)) Release();
      else press = animations ? press + (target - press) * (1 - Math.Exp(-dt * 1000 / FollowMs)) : target;
    } else phase += dt * Tempo;
    if (mode == Mode.Releasing) press = releaseFrom * (1 - Smooth(phase / ReleaseS));
    if (mode == Mode.Releasing && phase >= (animations ? ReleaseS + 0.15 : 0)) { Hide(); return; }
    if (mode == Mode.Merging && phase >= (animations ? Reach() + 0.72 : 0.6)) { Hide(); return; }
    Move(dt); Draw();
  }

  // Jeder Punkt folgt gefedert der Zielform (Teilschritte von hoechstens 2 ms)
  static void Move(double dt) {
    int n = Math.Max(1, (int)Math.Ceiling(dt / 0.002)); double h = dt / n;
    double k = 900, c = mode == Mode.Releasing ? 60 : 34;                    // beim Abbruch ohne Ueberschwingen
    for (int i = 0; i < th.Length; i++) {
      double d = Dist(i * step), goal = mode != Mode.Merging ? PressShape(d) : animations ? OpenShape(d) : 0;
      if (!animations) { th[i] = goal; continue; }
      for (int j = 0; j < n; j++) { vel[i] += (k * (goal - th[i]) - c * vel[i]) * h; th[i] += vel[i] * h; }
    }
  }

  // ---------- Design / Farben ----------
  const double MinContrast = 3.0;             // WCAG-Mindestkontrast fuer grafische Elemente

  // Liest Design und Akzentpalette, misst den Hintergrund an der Druckstelle und waehlt die Farbe der Linie.
  // Erst nach ReadStrip aufrufen.
  static void ReadTheme() {
    bool light = true;
    // Akzentpalette: Light3, Light2, Light1, Base, Dark1, Dark2, Dark3 (Standard: Windows-Blau)
    Color[] pal = { Color.FromArgb(0x99, 0xEB, 0xFF), Color.FromArgb(0x4C, 0xC2, 0xFF), Color.FromArgb(0x00, 0x91, 0xF8),
                    Color.FromArgb(0x00, 0x78, 0xD4), Color.FromArgb(0x00, 0x67, 0xC0), Color.FromArgb(0x00, 0x3E, 0x92),
                    Color.FromArgb(0x00, 0x1A, 0x68) };
    try {
      using (Microsoft.Win32.RegistryKey k = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Themes\Personalize")) {
        object v = k == null ? null : k.GetValue("SystemUsesLightTheme");
        if (v is int) light = (int)v != 0;
      }
      using (Microsoft.Win32.RegistryKey k = Microsoft.Win32.Registry.CurrentUser.OpenSubKey(@"Software\Microsoft\Windows\CurrentVersion\Explorer\Accent")) {
        byte[] p = k == null ? null : k.GetValue("AccentPalette") as byte[];
        if (p != null && p.Length >= 28) for (int i = 0; i < 7; i++) pal[i] = Color.FromArgb(p[i * 4], p[i * 4 + 1], p[i * 4 + 2]);
      }
    } catch { }
    // Fluent-Standard: hell = AccentDark1, dunkel = AccentLight2. Hebt sie sich vom tatsaechlichen
    // Hintergrund nicht genug ab, die Palettenstufe mit dem besten Kontrast nehmen.
    fill = light ? pal[4] : pal[1];
    Color bg;
    if (SampleBackground(out bg) && Contrast(fill, bg) < MinContrast) {
      // naechstliegende Fluent-Stufe, die genug Kontrast schafft: auf dunklem Grund Light2 > Light1 > Light3,
      // auf hellem Grund Dark1 > Dark2 > Dark3; schafft keine 3:1, die mit dem besten Kontrast
      int[] order = Luminance(bg) < 0.18 ? new int[] { 1, 2, 0 } : new int[] { 4, 5, 6 };
      double best = 0; Color bestC = fill; bool found = false;
      foreach (int i in order) {
        double cr = Contrast(pal[i], bg);
        if (cr >= MinContrast) { fill = pal[i]; found = true; break; }
        if (cr > best) { best = cr; bestC = pal[i]; }
      }
      if (!found) {
        // keine Akzentstufe schafft 3:1 (z. B. graue Akzentfarbe auf mittelgrauem Grund): neutrales Fast-Schwarz
        // oder Fast-Weiss, je nachdem was sich staerker abhebt - lieber neutral als schlecht sichtbar
        Color dark = Color.FromArgb(0x20, 0x20, 0x20), white = Color.FromArgb(0xF2, 0xF2, 0xF2);
        Color neutral = Contrast(dark, bg) >= Contrast(white, bg) ? dark : white;
        fill = Contrast(neutral, bg) > best ? neutral : bestC;
      }
    }
    bool anim = true;
    SystemParametersInfo(0x1042, 0, ref anim, 0);          // SPI_GETCLIENTAREAANIMATION
    animations = anim;
  }

  // Bildschirmstreifen an der Kante lesen (bevor das eigene Fenster sichtbar ist)
  static void ReadStrip() {
    haveBack = false;
    IntPtr dc = GetDC(IntPtr.Zero);
    try {
      if (BitBlt(dibDc, 0, 0, bw, bh, dc, leftEdge ? scr.Left : scr.Right - bw, scr.Top, 0x00CC0020)) {
        Marshal.Copy(dibBits, back, 0, back.Length); haveBack = true;
      }
    } catch { } finally { ReleaseDC(IntPtr.Zero, dc); }
  }

  // Streifen laufend nachlesen, solange die Anzeige sichtbar ist. Eigener Thread, weil jedes Lesen ein Bild lang dauert.
  static volatile int reader;
  static void StartReader() {
    bool test = System.IO.File.Exists(System.IO.Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"MouseBridgeForAndroid\log.on"));
    bool live = Live && !test && haveBack && animations && Warp > 0 && SetWindowDisplayAffinity(form.Handle, 0x11);   // WDA_EXCLUDEFROMCAPTURE
    if (!live) { SetWindowDisplayAffinity(form.Handle, 0); return; }
    int me = ++reader, w = bw, h = bh, x = leftEdge ? scr.Left : scr.Right - bw, y = scr.Top;
    System.Threading.Thread t = new System.Threading.Thread(delegate() {
      IntPtr dc = CreateCompatibleDC(IntPtr.Zero), bits, bmp, old, screenDc = GetDC(IntPtr.Zero);
      BMI bi = new BMI { Size = 40, W = w, H = -h, Planes = 1, Bits = 32 };
      bmp = CreateDIBSection(dc, ref bi, 0, out bits, IntPtr.Zero, 0); old = SelectObject(dc, bmp);
      int[][] buf = { new int[w * h], new int[w * h], new int[w * h] };      // reihum: gezeichnet wird aus einem aelteren
      try {
        for (int n = 0; bmp != IntPtr.Zero && reader == me; n = (n + 1) % 3) {
          if (!BitBlt(dc, 0, 0, w, h, screenDc, x, y, 0x00CC0020)) break;
          Marshal.Copy(bits, buf[n], 0, w * h);
          if (reader == me) back = buf[n];
          System.Threading.Thread.Sleep(5);
        }
      } catch { } finally { SelectObject(dc, old); DeleteObject(bmp); DeleteDC(dc); ReleaseDC(IntPtr.Zero, screenDc); }
    });
    t.IsBackground = true; t.Start();
  }

  // Mittlere Farbe rund um die Druckstelle
  static bool SampleBackground(out Color avg) {
    avg = Color.Gray;
    if (!haveBack) return false;
    int sw = Math.Min(bw, (int)(20 * S)), half = (int)(56 * S), mid = cy - scr.Top;
    long r = 0, g = 0, b = 0, n = 0;
    for (int y = Math.Max(0, mid - half); y < Math.Min(bh, mid + half); y += 3)
      for (int x = 0; x < sw; x += 3) { int c = back[y * bw + (leftEdge ? x : bw - 1 - x)]; r += (c >> 16) & 255; g += (c >> 8) & 255; b += c & 255; n++; }
    if (n == 0) return false;
    avg = Color.FromArgb((int)(r / n), (int)(g / n), (int)(b / n));
    return true;
  }

  static double Luminance(Color c) {
    Func<int, double> lin = v => { double s = v / 255.0; return s <= 0.03928 ? s / 12.92 : Math.Pow((s + 0.055) / 1.055, 2.4); };
    return 0.2126 * lin(c.R) + 0.7152 * lin(c.G) + 0.0722 * lin(c.B);
  }
  static double Contrast(Color a, Color b) {
    double l1 = Luminance(a), l2 = Luminance(b);
    return (Math.Max(l1, l2) + 0.05) / (Math.Min(l1, l2) + 0.05);
  }

  // ---------- Zeichnen ----------
  static bool MakeDib() {
    bw = Math.Min(scr.Width / 2, (int)Math.Ceiling(Math.Max(WarpDepth, Thick * 2 + 12) * S)); bh = scr.Height;
    BMI bi = new BMI { Size = 40, W = bw, H = -bh, Planes = 1, Bits = 32 };
    dibDc = CreateCompatibleDC(IntPtr.Zero);
    dib = CreateDIBSection(dibDc, ref bi, 0, out dibBits, IntPtr.Zero, 0);
    if (dib == IntPtr.Zero) { DeleteDC(dibDc); return false; }
    dibOld = SelectObject(dibDc, dib);
    pix = new int[bw * bh]; back = new int[bw * bh];
    // Verlauf der Verzerrung ins Bild hinein: an der Kante selbst 0 (sonst verschmieren Scrollleisten), dann voll, dann auslaufend
    fall = new int[bw]; for (int x = 0; x < bw; x++) { double f = 1 - x / (double)bw; fall[x] = (int)(f * f * Smooth(x / (36 * S)) * 4096); }
    return true;
  }

  static void Draw() {
    Array.Clear(pix, 0, pix.Length);
    int[] seen = back;                        // ein Bild lang derselbe Stand
    double fade = Fade(), amp = haveBack && animations && seen != null && seen.Length == pix.Length ? Warp * S : 0;
    int fr = fill.R, fg = fill.G, fb = fill.B;
    double line = 1.2 * S, glow = 4 * S;      // halbe Breite der Linie und ihres Scheins
    // Zeilen sind voneinander unabhaengig -> auf die Kerne verteilt (der UI-Thread verarbeitet auch die Mauseingaben)
    System.Threading.Tasks.Parallel.For(0, Bands, delegate(int band) {
      int[] px = pix, bk = seen, fl = fall; int W = bw;                      // lokal: deutlich schneller als statische Felder
      for (int y = bh * band / Bands; y < bh * (band + 1) / Bands; y++) {
        double pos = y / step; int i = (int)pos; double d = Dist(y);
        double t = Math.Max(0, (th[i] + (th[i + 1] - th[i]) * (pos - i)) * fade) * S;       // Dicke der Schicht in dieser Zeile
        double slope = (Math.Max(0, th[i + 1]) - Math.Max(0, th[i])) * fade * S / step, cos = 1 / Math.Sqrt(1 + slope * slope);
        double la = Line * Math.Max(0, Math.Min(1, LineAlpha(d))), sh = amp * WarpShape(d);
        int row = y * W, dir = leftEdge ? 1 : -1, at = leftEdge ? row : row + W - 1;      // x zaehlt von der Kante ins Bild
        // verzerrtes Bild (deckend); wo nichts verschoben ist, bleibt das Fenster durchsichtig
        if (Math.Abs(sh) > 0.05) {
          int sh8 = (int)(sh * 256), top = (W - 1) * 256 - 1;                 // Festkomma: 1/256 Pixel
          for (int x = Math.Min(W, (int)t); x < W; x++) {
            int src = x * 256 + (sh8 * fl[x] >> 12);
            if (src < 0) src = 0; if (src > top) src = top;
            int x0 = src >> 8, w = src & 255, c0 = bk[at + dir * x0], c1 = bk[at + dir * (x0 + 1)];
            int rb = (int)(((uint)(c0 & 0xFF00FF) * (uint)(256 - w) + (uint)(c1 & 0xFF00FF) * (uint)w) >> 8) & 0xFF00FF;
            int gg = (((c0 & 0xFF00) * (256 - w) + (c1 & 0xFF00) * w) >> 8) & 0xFF00;
            px[at + dir * x] = unchecked((int)0xFF000000) | rb | gg;
          }
        }
        // schwarze Schicht mit weichem Rand, darauf die Linie samt Schein
        int end = Math.Min(W, (int)Math.Ceiling(t + (la > 0.02 ? glow * 2 + 2 : 1)));
        for (int x = 0; x < end; x++) {
          double black = Math.Max(0, Math.Min(1, t - x)), a = 0;
          if (la > 0.02) {
            double e = Math.Abs(x + 0.5 - (t + 1.5 * S)) * cos;
            a = la * Math.Max(Math.Max(0, Math.Min(1, line - e + 0.5)), 0.3 * Smooth(1 - e / glow));
          }
          if (black <= 0 && a <= 0) continue;
          int p = at + dir * x, c = px[p]; double k = (1 - black) * (1 - a);
          int al = (int)(255 - (255 - ((c >> 24) & 255)) * k + 0.5);
          int r = (int)(((c >> 16) & 255) * k + fr * a), g = (int)(((c >> 8) & 255) * k + fg * a), b = (int)((c & 255) * k + fb * a);
          px[p] = (al << 24) | (Math.Min(r, al) << 16) | (Math.Min(g, al) << 8) | Math.Min(b, al);
        }
      }
    });
    Marshal.Copy(pix, 0, dibBits, pix.Length);
    PT dst = new PT { X = leftEdge ? scr.Left : scr.Right - bw, Y = scr.Top }, zero = new PT();
    SZ size = new SZ { W = bw, H = bh };
    BLEND bl = new BLEND { Op = 0, Flags = 0, Alpha = 255, Format = 1 };
    UpdateLayeredWindow(form.Handle, IntPtr.Zero, ref dst, ref size, dibDc, ref zero, 0, ref bl, 2);
    if (!visible) { visible = true; ShowWindow(form.Handle, 4); }               // SW_SHOWNOACTIVATE
  }
}
