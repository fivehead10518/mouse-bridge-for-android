// Optionale Rand-Anzeige fuer Mouse Bridge for Android: "Pille" im Stil des Windows-11-Auswahlindikators.
//
//  - Seite noch offen: erst nach deutlichem Druecken (ShowAt) erscheint knapp neben der Bildschirmkante eine Pille in
//    Akzentfarbe, die sich mit dem Druck deutlich in die Laenge dehnt (mind. 0,9 s, siehe Bridge).
//    Voll = Wechsel: die Pille bleibt kurz voll stehen (Bestaetigung) und rutscht dann mit
//    Beschleunigung durch die Kante hinaus. Loslassen vor dem Ziel: sie schrumpft und blendet aus.
//  - Farbe: Windows-Akzentfarbe in der Fluent-Stufe fuers aktuelle Design (hell: AccentDark1,
//    dunkel: AccentLight2). Hebt sie sich vom tatsaechlichen Hintergrund unter der Pille nicht genug
//    ab (Kontrast < 3:1), wird die Stufe der Akzentpalette mit dem besten Kontrast genommen.
//    Feine Haarlinie im Gegenton zur Pille. Wird bei jeder Geste neu gemessen.
//  - Bewegung: weich eingeblendet und dem Druck nachgefuehrt, sanft auslaufend (350 ms), Fluent accelerate raus (250 ms).
//    Sind die Windows-Animationseffekte aus, erscheint/verschwindet sie ohne Animation.
//
// ENTFERNEN: diese Datei loeschen (oder Enabled = false setzen) und die Bridge neu starten.
//
// Hinweis: keine using-Zeilen - die Datei wird an den Code in MouseBridgeForAndroid.ps1 angehaengt.

public static class EdgeBar {
  public static bool Enabled = true;          // Anzeige ganz aus
  public static bool FlashOnSwitch = false;   // Pille auch bei jedem normalen Wechsel kurz zeigen

  // Form (Pixel): startet wie der Windows-11-Indikator (4 x 16 px) und dehnt sich mit dem Druck deutlich
  const double W0 = 4, W1 = 8, H0 = 16, H1 = 112, HSwitch = 120;
  // Deckkraft: blendet beim Erscheinen kurz ein und ist dann deckend - dauerhaft halbdurchsichtig mischte sich die
  // Pille mit dem Hintergrund und fiel vor mittelgrauem Grund unter 3:1 Kontrast (Befund 6)
  const double A1 = 1.0;
  const double FadeInMs = 70;                 // Zeitkonstante des Einblendens
  const int Gap = 3;                          // Abstand der Pille zur Bildschirmkante
  const double SlideOut = 14;                 // so weit rutscht sie beim Wechsel durch die Kante
  const int Pad = 2;
  // Erst ab diesem Druck (0..1) zeigen, damit blosses Beruehren des Rands nichts ausloest. Der Druck ist der
  // kleinere Anteil aus Strecke und Dauer der Bridge: 0.55 = 330 Mauszaehler UND ca. 0,5 s Druecken
  const double ShowAt = 0.55;
  const int IdleMs = 400;                     // so lange kein Druck -> zurueckziehen (wie FirstPushPauseMs der Bridge)
  const double FollowMs = 120;                // wie weich die Pille dem Druck folgt (groesser = sanfter)
  const int HoldMs = 600;                     // ab dem Festlegen: sanft auf volle Laenge auslaufen, kurz stehen bleiben
  const int SettleMs = 350, SlideMs = 250, ReleaseMs = 250;

  // ---------- Win32 ----------
  [StructLayout(LayoutKind.Sequential)] struct PT { public int X, Y; }
  [StructLayout(LayoutKind.Sequential)] struct SZ { public int W, H; }
  [StructLayout(LayoutKind.Sequential, Pack = 1)] struct BLEND { public byte Op, Flags, Alpha, Format; }
  [DllImport("user32.dll")] static extern bool UpdateLayeredWindow(IntPtr h, IntPtr dst, ref PT pos, ref SZ size, IntPtr src, ref PT srcPos, int key, ref BLEND b, int flags);
  [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr h);
  [DllImport("user32.dll")] static extern int ReleaseDC(IntPtr h, IntPtr dc);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int c);
  [DllImport("user32.dll")] static extern bool SystemParametersInfo(int action, int param, ref bool value, int ini);
  [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr dc);
  [DllImport("gdi32.dll")] static extern bool DeleteDC(IntPtr dc);
  [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc, IntPtr o);
  [DllImport("gdi32.dll")] static extern bool DeleteObject(IntPtr o);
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
  enum Mode { Hidden, Pressing, Releasing, Holding, SlidingOut }
  static BarForm form;
  static System.Windows.Forms.Timer timer;
  static readonly Stopwatch clock = Stopwatch.StartNew();
  static Mode mode = Mode.Hidden;
  static Rectangle scr; static bool leftEdge; static int cy;
  // Streifen (Breite x Hoehe) am linken/rechten Rand, um cy zentriert und im Monitor gehalten
  static Rectangle Strip(int sw, int sh) {
    return new Rectangle(leftEdge ? scr.Left : scr.Right - sw, Math.Max(scr.Top, Math.Min(scr.Bottom - sh, cy - sh / 2)), sw, sh);
  }
  static double target, shown;                // Druck 0..1: Ziel und angezeigter (weich nachgefuehrter) Wert
  static double w, h, a, slide;               // aktuelle Form, Deckkraft, Verschiebung Richtung Kante
  static double fromW, fromH, fromA, fromS, toW, toH, toA, toS; static long animStart; static int animMs;
  static long lastProgressMs, lastTickMs;
  static Color fill, stroke;
  static bool animations = true;

  // UI-Thread, einmal beim Start
  public static void Init() {
    if (!Enabled) return;
    form = new BarForm();
    IntPtr hdl = form.Handle;                 // Fenster-Handle anlegen (fuer BeginInvoke aus anderen Threads)
    timer = new System.Windows.Forms.Timer(); timer.Interval = 15;
    timer.Tick += delegate(object s, EventArgs e) { Tick(); };
  }

  // UI-Thread (aus Raw Input): Druck beim ersten Durchdruecken, f = 0..1
  public static void Progress(Rectangle screen, bool left, int y, double f) {
    if (form == null || f < ShowAt) return;   // eine noch sichtbare Pille zieht sich nach IdleMs zurueck
    scr = screen; leftEdge = left; cy = y;
    if (mode != Mode.Pressing) {              // neue Geste: Design, Akzent und Hintergrund frisch lesen
      ReadScale(); ReadTheme();
      if (mode == Mode.Hidden) { shown = 0; w = W0; h = H0; a = 0; }
      else shown = Math.Max(0, Math.Min(1, (h - H0) / (H1 - H0)));   // ab der sichtbaren Laenge weiter, ohne Sprung
      slide = 0;
      mode = Mode.Pressing;
    }
    target = Math.Max(0, Math.Min(1, (f - ShowAt) / (1 - ShowAt)));   // ab der Schwelle klein starten, voll = Wechsel
    lastProgressMs = clock.ElapsedMilliseconds;
    if (!animations) { shown = target; a = A1; }
    Start();
  }

  // beliebiger Thread: Maus ist gerade aufs Geraet gewechselt
  public static void Switched(Rectangle screen, bool left, int y) {
    if (form == null) return;
    form.BeginInvoke((MethodInvoker)delegate {
      if (mode != Mode.Pressing && mode != Mode.Releasing) {
        if (!FlashOnSwitch) return;
        scr = screen; leftEdge = left; cy = y; ReadScale(); ReadTheme(); w = W1; h = H1; a = A1; slide = 0;
      }
      // erst kurz voll stehen bleiben (Bestaetigung), dann durch die Kante hinausrutschen
      if (!animations) { w = W1; h = HSwitch; a = A1; slide = 0; mode = Mode.Holding; animStart = clock.ElapsedMilliseconds; animMs = 0; Start(); return; }
      Animate(Mode.Holding, W1, HSwitch, A1, 0, SettleMs);
      Start();
    });
  }

  // ---------- Animation ----------
  // Uhr nur beim Anlaufen stellen: jeder Mausimpuls ruft Start auf - sonst kaeme die Pille beim Druecken kaum voran
  // und schoesse erst beim Wechsel auf volle Laenge
  static void Start() { if (!timer.Enabled) { lastTickMs = clock.ElapsedMilliseconds; timer.Start(); } Draw(); }

  static void Animate(Mode m, double tw, double th, double ta, double ts, int ms) {
    mode = m; fromW = w; fromH = h; fromA = a; fromS = slide; toW = tw; toH = th; toA = ta; toS = ts;
    animStart = clock.ElapsedMilliseconds; animMs = ms;
  }

  static void Tick() {
    long now = clock.ElapsedMilliseconds;
    double dt = Math.Max(1, now - lastTickMs); lastTickMs = now;
    switch (mode) {
      case Mode.Pressing:
        if (now - lastProgressMs >= IdleMs) {       // losgelassen -> schrumpfen und ausblenden
          if (!animations) { Hide(); return; }
          Animate(Mode.Releasing, W0, H0, 0, 0, ReleaseMs);
          break;
        }
        shown += (target - shown) * (1 - Math.Exp(-dt / FollowMs));   // exponentiell = Fluent "decelerate"
        w = W0 + (W1 - W0) * shown; h = H0 + (H1 - H0) * shown; a += (A1 - a) * (1 - Math.Exp(-dt / FadeInMs));
        break;
      case Mode.Holding: {
        long t = now - animStart;
        if (animMs > 0) {                           // sanft auf volle Groesse auslaufen
          double e = Bezier(0.3, 0.6, 0.3, 1.0, Math.Min(1, t / (double)animMs));
          w = fromW + (toW - fromW) * e; h = fromH + (toH - fromH) * e; a = fromA + (toA - fromA) * e;
        }
        if (t >= HoldMs) {
          if (!animations) { Hide(); return; }
          Animate(Mode.SlidingOut, W1, HSwitch, 0, Gap + W1 + SlideOut, SlideMs);
        }
        break;
      }
      case Mode.Releasing: case Mode.SlidingOut: {
        double k = Math.Min(1, (now - animStart) / (double)animMs);
        double e = Bezier(0.7, 0.0, 1.0, 0.5, k);                     // Fluent accelerate
        double ea = mode == Mode.SlidingOut ? Bezier(0.7, 0.0, 1.0, 0.5, Math.Max(0, k * 1.6 - 0.6)) : e;  // erst rutschen, dann ausblenden
        w = fromW + (toW - fromW) * e; h = fromH + (toH - fromH) * e; slide = fromS + (toS - fromS) * e;
        a = fromA + (toA - fromA) * ea;
        if (k >= 1) { Hide(); return; }
        break;
      }
      default: timer.Stop(); return;
    }
    Draw();
  }

  static void Hide() { mode = Mode.Hidden; timer.Stop(); ShowWindow(form.Handle, 0); }

  // CSS-artige cubic-bezier(x1,y1,x2,y2): y fuer gegebenes x (Zeitanteil)
  static double Bezier(double x1, double y1, double x2, double y2, double x) {
    if (x <= 0) return 0; if (x >= 1) return 1;
    double t = x;
    for (int i = 0; i < 8; i++) {
      double cx = 3 * x1 * t * (1 - t) * (1 - t) + 3 * x2 * t * t * (1 - t) + t * t * t - x;
      double dx = 3 * x1 * (1 - t) * (1 - t) + 6 * (x2 - x1) * t * (1 - t) + 3 * (1 - x2) * t * t;
      if (Math.Abs(cx) < 1e-5 || Math.Abs(dx) < 1e-6) break;
      t = Math.Max(0, Math.Min(1, t - cx / dx));
    }
    return 3 * y1 * t * (1 - t) * (1 - t) + 3 * y2 * t * t * (1 - t) + t * t * t;
  }

  // ---------- Design / Farben ----------
  const double MinContrast = 3.0;             // WCAG-Mindestkontrast fuer grafische Elemente

  // Liest Design und Akzentpalette, misst den Hintergrund unter der Pille und waehlt die Farbe.
  // Erst nach dem Setzen von scr/leftEdge/cy aufrufen.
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
    // Haarlinie im Gegenton zur Pille
    stroke = Luminance(fill) > 0.3 ? Color.FromArgb(110, 0, 0, 0) : Color.FromArgb(150, 255, 255, 255);
    bool anim = true;
    SystemParametersInfo(0x1042, 0, ref anim, 0);          // SPI_GETCLIENTAREAANIMATION
    animations = anim;
  }

  // Mittlere Farbe des Bildschirmstreifens, auf dem die Pille erscheint (Overlay selbst wird nicht mit erfasst)
  static bool SampleBackground(out Color avg) {
    avg = Color.Gray;
    try {
      Rectangle st = Strip((int)(20 * S), (int)(H1 * S));
      int sw = st.Width, sh = st.Height;
      using (Bitmap b = new Bitmap(sw, sh))
      using (Graphics g = Graphics.FromImage(b)) {
        g.CopyFromScreen(st.X, st.Y, 0, 0, b.Size);
        long r = 0, gr = 0, bl = 0, n = 0;
        for (int yy = 0; yy < sh; yy += 3) for (int xx = 0; xx < sw; xx += 3) { Color c = b.GetPixel(xx, yy); r += c.R; gr += c.G; bl += c.B; n++; }
        if (n == 0) return false;
        avg = Color.FromArgb((int)(r / n), (int)(gr / n), (int)(bl / n));
        return true;
      }
    } catch { return false; }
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
  static void Draw() {
    if (a <= 0.01 || w < 0.5 || h < 1) { ShowWindow(form.Handle, 0); return; }
    // Fenster = Streifen von der Kante bis hinter die Pille; was beim Hinausrutschen ueber die Kante
    // ragt, wird abgeschnitten -> sieht aus, als verschwinde die Pille durch die Kante
    double gap = Gap * S, pad = Pad * S, ws = w * S, hs = h * S, sl = slide * S;
    Rectangle st = Strip((int)Math.Ceiling(gap + W1 * S + pad * 2), (int)Math.Ceiling(Math.Max(hs, HSwitch * S) + pad * 2));
    int bw = st.Width, bh = st.Height, x = st.X, y = st.Y;
    using (Bitmap bmp = new Bitmap(bw, bh, System.Drawing.Imaging.PixelFormat.Format32bppArgb))
    using (Graphics g = Graphics.FromImage(bmp)) {
      g.SmoothingMode = System.Drawing.Drawing2D.SmoothingMode.AntiAlias;
      g.Clear(Color.Transparent);
      float px = leftEdge ? (float)(gap - sl) : (float)(bw - gap - ws + sl);
      RectangleF r = new RectangleF(px, (float)((bh - hs) / 2), (float)ws, (float)hs);
      using (System.Drawing.Drawing2D.GraphicsPath path = Pill(r)) {
        using (SolidBrush b = new SolidBrush(fill)) g.FillPath(b, path);
        using (Pen p = new Pen(stroke, (float)S)) g.DrawPath(p, path);
      }
      IntPtr screenDc = GetDC(IntPtr.Zero), memDc = CreateCompatibleDC(screenDc);
      IntPtr hBmp = bmp.GetHbitmap(Color.FromArgb(0)), oldBmp = SelectObject(memDc, hBmp);
      PT pos = new PT { X = x, Y = y }, src = new PT();
      SZ size = new SZ { W = bw, H = bh };
      BLEND bl = new BLEND { Op = 0, Flags = 0, Alpha = (byte)Math.Max(0, Math.Min(255, a * 255)), Format = 1 };
      UpdateLayeredWindow(form.Handle, screenDc, ref pos, ref size, memDc, ref src, 0, ref bl, 2);
      SelectObject(memDc, oldBmp); DeleteObject(hBmp); DeleteDC(memDc); ReleaseDC(IntPtr.Zero, screenDc);
    }
    ShowWindow(form.Handle, 4);               // SW_SHOWNOACTIVATE
  }

  // Abgerundetes Rechteck mit vollem Radius (Pillenform)
  static System.Drawing.Drawing2D.GraphicsPath Pill(RectangleF r) {
    System.Drawing.Drawing2D.GraphicsPath p = new System.Drawing.Drawing2D.GraphicsPath();
    float d = Math.Min(r.Width, r.Height);
    p.AddArc(r.X, r.Y, d, d, 180, 180);
    p.AddArc(r.X, r.Bottom - d, d, d, 0, 180);
    p.CloseFigure();
    return p;
  }
}
