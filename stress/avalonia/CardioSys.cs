// CardioSys — Avalonia 12 build of the synthetic cardiology-information-system test target.
// Same workflow, data and event log as the other builds (see ../DESIGN.md); a port of ../wpf/App.cs.
// Avalonia draws every window itself with Skia, so each top-level window is one HWND and all the
// controls in it exist only as automation peers. What that gives winrpa:
//   - Message boxes are Avalonia windows titled "CardioSys" (no #32770, no Win32 buttons).
//   - "Record not filled" is an in-window overlay, as in the WPF build.
//   - Export PDF is only on the Actions menu, whose items open in a popup window.
//   - Home is an icon-only button with a tooltip and no name.
//   - The results are in an Avalonia DataGrid, which has no automation peers of its own.
//   - The Save As dialog is the shell's IFileSaveDialog (#32770), through Avalonia's StorageProvider.
// Switches:
//   --no-ids     no AutomationProperties.AutomationId on any control (on by default)
//   --rows N     worklist mode: N procedures in one virtualizing list; search reports the row
//   --ecg        a custom-drawn ECG strip on the Reports tab, with no automation peer; export is
//                refused until the strip has been clicked ("reviewed")
// All data is synthetic. This is a test target, not medical software.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading.Tasks;
using Avalonia;
using Avalonia.Automation;
using Avalonia.Automation.Peers;
using Avalonia.Controls;
using Avalonia.Controls.ApplicationLifetimes;
using Avalonia.Controls.Primitives;

using Avalonia.Controls.Templates;
using Avalonia.Data;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Avalonia.Platform.Storage;
using Avalonia.Threading;

namespace CardioSys.Avalonia;

public class ProcRow
{
    public string ProcNo { get; set; }
    public string Mrn { get; set; }
    public string PatientName { get; set; }
    public string Dob { get; set; }
    public string Sex { get; set; }
    public string Procedure { get; set; }
    public string ProcDate { get; set; }
    public string Cardiologist { get; set; }
    public string Lvef { get; set; }
    public string AoPressure { get; set; }
    public string LvEdp { get; set; }
    public string CardiacOutput { get; set; }
    public string Medications { get; set; }
    public string MissingField { get; set; }
    public string Signed { get; set; }
    public override string ToString() => ProcNo;
}

static class Opt
{
    public static double Chaos = 0.2;
    public static int Seed = Environment.TickCount & 0x7FFFFFFF;
    public static bool Fast, NoIds, Ecg;
    public static string Data = "";
    public static Random Rng;
    public static int Rows;

    public static void Parse(string[] args)
    {
        Data = FindData();
        for (int i = 0; i < args.Length; i++)
        {
            string a = args[i];
            if (a == "--chaos" && i + 1 < args.Length)
                double.TryParse(args[++i], NumberStyles.Float, CultureInfo.InvariantCulture, out Chaos);
            else if (a == "--seed" && i + 1 < args.Length)
                int.TryParse(args[++i], out Seed);
            else if (a == "--data" && i + 1 < args.Length)
                Data = args[++i];
            else if (a == "--rows" && i + 1 < args.Length)
                int.TryParse(args[++i], out Rows);
            else if (a == "--fast") Fast = true;
            else if (a == "--no-ids") NoIds = true;
            else if (a == "--ecg") Ecg = true;
        }
        Chaos = Math.Max(0, Math.Min(1, Chaos));
        Rng = new Random(Seed);
    }

    static string FindData()
    {
        string dir = AppContext.BaseDirectory;
        for (int i = 0; i < 7 && dir != null; i++)
        {
            foreach (var cand in new[] { System.IO.Path.Combine(dir, "data", "procedures.csv"),
                                         System.IO.Path.Combine(dir, "stress", "data", "procedures.csv") })
                if (File.Exists(cand)) return cand;
            dir = System.IO.Path.GetDirectoryName(dir.TrimEnd('\\', '/'));
        }
        return "";
    }
}

static class Log
{
    const string Kind = "avalonia";

    static string Esc(string s)
    {
        var sb = new StringBuilder();
        foreach (char c in s ?? "")
        {
            if (c == '"' || c == '\\') sb.Append('\\').Append(c);
            else if (c < 32) sb.AppendFormat("\\u{0:x4}", (int)c);
            else sb.Append(c);
        }
        return sb.ToString();
    }

    public static void Event(string ev, params string[] kv)
    {
        try
        {
            string dir = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "cardiosys");
            Directory.CreateDirectory(dir);
            var sb = new StringBuilder();
            sb.Append("{\"ts\":\"").Append(DateTime.UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture))
              .Append("\",\"app\":\"").Append(Kind).Append("\",\"event\":\"").Append(Esc(ev)).Append('"');
            for (int i = 0; i + 1 < kv.Length; i += 2)
                sb.Append(",\"").Append(Esc(kv[i])).Append("\":\"").Append(Esc(kv[i + 1])).Append('"');
            sb.Append("}\n");
            File.AppendAllText(System.IO.Path.Combine(dir, Kind + "-events.jsonl"), sb.ToString(), new UTF8Encoding(false));
        }
        catch
        {
            // the log is best-effort; never stop the app over it
        }
    }
}

static class Store
{
    public static List<ProcRow> Procs = new List<ProcRow>();
    public static List<ProcRow> Worklist = new List<ProcRow>();

    public static bool Load(string file)
    {
        if (string.IsNullOrEmpty(file) || !File.Exists(file)) return false;
        var lines = File.ReadAllLines(file, Encoding.UTF8);
        if (lines.Length < 2) return false;
        var head = lines[0].Split(',');
        int Col(string n) => Array.IndexOf(head, n);
        foreach (var line in lines.Skip(1))
        {
            if (string.IsNullOrWhiteSpace(line)) continue;
            var f = line.Split(',');
            string G(string n) { int i = Col(n); return i >= 0 && i < f.Length ? f[i] : ""; }
            Procs.Add(new ProcRow
            {
                ProcNo = G("proc_no"), Mrn = G("mrn"), PatientName = G("patient_name"), Dob = G("dob"),
                Sex = G("sex"), Procedure = G("procedure"), ProcDate = G("proc_date"),
                Cardiologist = G("cardiologist"), Lvef = G("lvef"), AoPressure = G("ao_pressure"),
                LvEdp = G("lv_edp"), CardiacOutput = G("cardiac_output"), Medications = G("medications"),
                MissingField = G("missing_field"), Signed = G("signed")
            });
        }
        if (Opt.Rows > 0) BuildWorklist(Opt.Rows);
        return Procs.Count > 0;
    }

    // N rows: synthetic older procedures (CP-2025-xxxxx), with the real ones placed from row
    // 7,342 on, every 450 rows (or at the end when the list is too short for that). As in WPF.
    static void BuildWorklist(int n)
    {
        var rng = new Random(7);
        string[] who = { "Dr A. Tan", "Dr B. Lim", "Dr C. Ng", "Dr D. Wong" };
        string[] what = { "Coronary angiogram", "PCI", "Right heart catheterisation" };
        int filler = Math.Max(0, n - Procs.Count);
        for (int i = 0; i < filler; i++)
            Worklist.Add(new ProcRow
            {
                ProcNo = "CP-2025-" + (i + 1).ToString("D5", CultureInfo.InvariantCulture),
                Mrn = "S" + rng.Next(1000000, 9999999).ToString(CultureInfo.InvariantCulture) + "X",
                PatientName = "Synthetic Patient " + (i + 1).ToString(CultureInfo.InvariantCulture),
                Procedure = what[rng.Next(what.Length)],
                ProcDate = "2025-" + rng.Next(1, 13).ToString("D2") + "-" + rng.Next(1, 29).ToString("D2"),
                Cardiologist = who[rng.Next(who.Length)]
            });
        for (int k = 0; k < Procs.Count; k++)
        {
            int at = 7341 + k * 450;
            Worklist.Insert(Math.Min(at, Worklist.Count), Procs[k]);
        }
    }

    public static ProcRow Find(string procNo) =>
        Procs.FirstOrDefault(p => string.Equals(p.ProcNo, procNo.Trim(), StringComparison.OrdinalIgnoreCase));

    // One page, Helvetica, ASCII only: the same small valid PDF the other builds write.
    public static byte[] MakePdf(ProcRow r)
    {
        string Esc(string s)
        {
            var sb = new StringBuilder();
            foreach (char c in s ?? "")
            {
                if (c < 32 || c > 126) sb.Append('?');
                else if (c == '(' || c == ')' || c == '\\') sb.Append('\\').Append(c);
                else sb.Append(c);
            }
            return sb.ToString();
        }
        var lines = new[]
        {
            "CardioSys - Cardiac Catheterisation Report",
            "SYNTHETIC TEST DATA - NOT A REAL PATIENT",
            "",
            "Procedure no: " + r.ProcNo,
            "Patient: " + r.PatientName + "   MRN: " + r.Mrn + "   DOB: " + r.Dob + "   Sex: " + r.Sex,
            "Procedure: " + r.Procedure + "   Date: " + r.ProcDate,
            "Cardiologist: " + r.Cardiologist,
            "",
            "LVEF: " + r.Lvef + "%   Aortic pressure: " + r.AoPressure + " mmHg",
            "LVEDP: " + r.LvEdp + " mmHg   Cardiac output: " + r.CardiacOutput + " L/min",
            "Medications: " + (r.Medications ?? "").Replace(";", ", "),
            "",
            r.Signed == "Y" ? "Report status: signed" : "Report status: DRAFT (unsigned)"
        };
        var content = new StringBuilder("BT /F1 11 Tf 50 790 Td 16 TL\n");
        foreach (var l in lines) content.Append('(').Append(Esc(l)).Append(") Tj T*\n");
        content.Append("ET\n");
        var objs = new[]
        {
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
            "<< /Length " + content.Length + " >>\nstream\n" + content + "endstream"
        };
        var pdf = new StringBuilder("%PDF-1.4\n");
        var offs = new int[objs.Length];
        for (int i = 0; i < objs.Length; i++)
        {
            offs[i] = pdf.Length;
            pdf.Append(i + 1).Append(" 0 obj\n").Append(objs[i]).Append("\nendobj\n");
        }
        int xref = pdf.Length;
        pdf.Append("xref\n0 ").Append(objs.Length + 1).Append("\n0000000000 65535 f \n");
        foreach (var o in offs) pdf.Append(o.ToString("D10")).Append(" 00000 n \n");
        pdf.Append("trailer\n<< /Size ").Append(objs.Length + 1).Append(" /Root 1 0 R >>\nstartxref\n")
           .Append(xref).Append("\n%%EOF\n");
        return Encoding.ASCII.GetBytes(pdf.ToString());
    }
}

static class Ui
{
    public const string Title = "CardioSys — Avalonia";
    public const string SignIn = "CardioSys — Sign in";
    public const string Caption = "CardioSys";

    // AutomationId, unless --no-ids.
    public static T Id<T>(this T c, string id) where T : Control
    {
        if (!Opt.NoIds) AutomationProperties.SetAutomationId(c, id);
        return c;
    }

    public static TextBlock Label(string text, double size = 13, FontWeight weight = FontWeight.Normal) =>
        new TextBlock { Text = text, FontSize = size, FontWeight = weight,
                        VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 8, 0) };

    public static Button Btn(string text, double width = 90) =>
        new Button { Content = text, Width = width, HorizontalContentAlignment = HorizontalAlignment.Center };

    // The app's message box: an Avalonia window of its own (one HWND, Skia-drawn), owned by
    // the window that asks, logged like the native message boxes of the other builds.
    public static async Task<string> Ask(Window owner, string text, params string[] buttons)
    {
        Log.Event("dialog", "text", text, "kind", "messagebox");
        var dlg = new Window
        {
            Title = Caption, SizeToContent = SizeToContent.WidthAndHeight, CanResize = false,
            WindowStartupLocation = owner != null ? WindowStartupLocation.CenterOwner : WindowStartupLocation.CenterScreen,
            ShowInTaskbar = false, MinWidth = 320
        };
        var row = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right,
                                   Spacing = 8, Margin = new Thickness(0, 18, 0, 0) };
        string result = null;
        foreach (var b in buttons)
        {
            var btn = Btn(b, 80).Id("Dialog" + b);
            btn.Click += (s, e) => { result = b; dlg.Close(); };
            if (b == buttons[0]) btn.IsDefault = true;
            row.Children.Add(btn);
        }
        var sp = new StackPanel { Margin = new Thickness(22) };
        sp.Children.Add(new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap, MaxWidth = 380 }.Id("DialogText"));
        sp.Children.Add(row);
        dlg.Content = sp;
        if (owner != null && owner.IsVisible)
            await dlg.ShowDialog(owner);
        else
        {
            var closed = new TaskCompletionSource<bool>();
            dlg.Closed += (s, e) => closed.TrySetResult(true);
            dlg.Show();
            await closed.Task;
        }
        string answer = result ?? (buttons.Contains("Cancel") ? "Cancel" : buttons.Last());
        Log.Event("dialog_answer", "text", text, "answer", answer);
        return answer;
    }

    public static async Task MaybeSessionWarning(Window owner)
    {
        if (Opt.Chaos > 0 && Opt.Rng.NextDouble() < Opt.Chaos)
            await Ask(owner, "Session will expire in 5 minutes.", "OK");
    }
}

// The custom-rendered ECG strip: drawn with DrawingContext, no automation peer, so UIA sees
// nothing where it is. A click on it marks it reviewed.
class EcgStrip : Control
{
    public bool Reviewed;
    public event Action ReviewedChanged;

    public EcgStrip()
    {
        Height = 96;
        Cursor = new Cursor(StandardCursorType.Hand);
    }

    protected override AutomationPeer OnCreateAutomationPeer() => new NoneAutomationPeer(this);

    protected override void OnPointerPressed(PointerPressedEventArgs e)
    {
        base.OnPointerPressed(e);
        if (Reviewed) return;
        Reviewed = true;
        InvalidateVisual();
        ReviewedChanged?.Invoke();
    }

    public override void Render(DrawingContext ctx)
    {
        var b = new Rect(Bounds.Size);
        ctx.FillRectangle(new SolidColorBrush(Color.FromRgb(0xFF, 0xF4, 0xF4)), b);
        var minor = new Pen(new SolidColorBrush(Color.FromRgb(0xF6, 0xC8, 0xC8)), 0.5);
        var major = new Pen(new SolidColorBrush(Color.FromRgb(0xEE, 0x99, 0x99)), 1);
        for (double x = 0; x < b.Width; x += 5) ctx.DrawLine(((int)x % 25 == 0) ? major : minor, new Point(x, 0), new Point(x, b.Height));
        for (double y = 0; y < b.Height; y += 5) ctx.DrawLine(((int)y % 25 == 0) ? major : minor, new Point(0, y), new Point(b.Width, y));
        // A synthetic lead II: P, QRS, T every 80 px.
        var geo = new StreamGeometry();
        using (var g = geo.Open())
        {
            double mid = b.Height * 0.6;
            g.BeginFigure(new Point(0, mid), false);
            for (double x0 = 0; x0 < b.Width; x0 += 80)
            {
                g.LineTo(new Point(x0 + 10, mid));
                g.LineTo(new Point(x0 + 14, mid - 6));
                g.LineTo(new Point(x0 + 18, mid));
                g.LineTo(new Point(x0 + 26, mid));
                g.LineTo(new Point(x0 + 28, mid + 6));
                g.LineTo(new Point(x0 + 31, mid - 44));
                g.LineTo(new Point(x0 + 34, mid + 12));
                g.LineTo(new Point(x0 + 37, mid));
                g.LineTo(new Point(x0 + 48, mid));
                g.LineTo(new Point(x0 + 54, mid - 10));
                g.LineTo(new Point(x0 + 60, mid));
                g.LineTo(new Point(Math.Min(x0 + 80, b.Width), mid));
            }
            g.EndFigure(false);
        }
        ctx.DrawGeometry(null, new Pen(Brushes.Black, 1.4), geo);
        var label = Reviewed ? "Lead II  25 mm/s   REVIEWED" : "Lead II  25 mm/s   click to mark reviewed";
        var ft = new FormattedText(label, CultureInfo.InvariantCulture, FlowDirection.LeftToRight, Typeface.Default, 11,
                                   Reviewed ? Brushes.DarkGreen : Brushes.DarkRed);
        ctx.DrawText(ft, new Point(6, 4));
        ctx.DrawRectangle(null, new Pen(Reviewed ? Brushes.DarkGreen : Brushes.IndianRed, Reviewed ? 2 : 1), b);
    }
}

class LoginWindow : Window
{
    readonly TextBox user = new TextBox { Width = 220, Margin = new Thickness(0, 4, 0, 8) };
    readonly TextBox pass = new TextBox { Width = 220, Margin = new Thickness(0, 4, 0, 12), PasswordChar = '•' };
    public bool Ok;

    public LoginWindow()
    {
        Title = Ui.SignIn;
        SizeToContent = SizeToContent.WidthAndHeight;
        CanResize = false;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        user.Id("UserId");
        pass.Id("Password");
        var login = Ui.Btn("Log in").Id("LoginButton");
        login.IsDefault = true;
        login.HorizontalAlignment = HorizontalAlignment.Right;
        login.Click += async (s, e) => await TryLogin();
        var sp = new StackPanel { Margin = new Thickness(24) };
        sp.Children.Add(Ui.Label("CardioSys", 20, FontWeight.SemiBold));
        sp.Children.Add(new TextBlock { Text = "Cardiology Information System (synthetic test build)",
                                        Foreground = Brushes.Gray, Margin = new Thickness(0, 0, 0, 16) });
        sp.Children.Add(Ui.Label("User ID"));
        sp.Children.Add(user);
        sp.Children.Add(Ui.Label("Password"));
        sp.Children.Add(pass);
        sp.Children.Add(login);
        Content = sp;
        Opened += (s, e) => user.Focus();
    }

    async Task TryLogin()
    {
        string u = (user.Text ?? "").Trim();
        if (u == "cardio1" && pass.Text == "Test-1234") // synthetic test account
        {
            Log.Event("login_ok", "user", u);
            Ok = true;
            Close();
        }
        else
        {
            Log.Event("login_fail", "user", u);
            await Ui.Ask(this, "Wrong user ID or password.", "OK");
            pass.Text = "";
            pass.Focus();
        }
    }
}

class SplashWindow : Window
{
    public SplashWindow()
    {
        Title = "CardioSys — Loading";
        WindowDecorations = WindowDecorations.None;
        CanResize = false;
        Width = 420; Height = 160;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        var bar = new ProgressBar { Height = 16, Maximum = 100, Margin = new Thickness(0, 16, 0, 0) };
        var sp = new StackPanel { Margin = new Thickness(28) };
        sp.Children.Add(Ui.Label("CardioSys", 20, FontWeight.SemiBold));
        sp.Children.Add(new TextBlock { Text = "Loading worklists and reference data..." });
        sp.Children.Add(bar);
        Content = new Border { BorderBrush = Brushes.SteelBlue, BorderThickness = new Thickness(2), Child = sp };
        double total = Opt.Fast ? 300 : 2000 + Opt.Rng.NextDouble() * 4000;
        var sw = Stopwatch.StartNew();
        var t = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(50) };
        t.Tick += (s, e) =>
        {
            bar.Value = Math.Min(100, sw.ElapsedMilliseconds * 100.0 / total);
            if (sw.ElapsedMilliseconds >= total) { t.Stop(); Close(); }
        };
        Opened += (s, e) => t.Start();
    }
}

class MainWindow : Window
{
    static readonly string[] TabNames = { "Summary", "Procedure", "Haemodynamics", "Medications", "Reports" };
    const int MedsTab = 3, ReportsTab = 4;

    readonly TextBox procBox = new TextBox { Width = 200, Margin = new Thickness(0, 0, 8, 0) };
    readonly Button searchBtn = Ui.Btn("Search");
    readonly Button openBtn = Ui.Btn("Open");
    readonly DataGrid grid = new DataGrid();
    readonly TabControl tabs = new TabControl();
    readonly TextBlock status = new TextBlock { Margin = new Thickness(8, 3, 8, 3) };
    readonly TextBlock header = new TextBlock { FontSize = 15, FontWeight = FontWeight.SemiBold, Margin = new Thickness(0, 0, 0, 10) };
    readonly Control homeView, recordView;
    readonly Grid overlay = new Grid { IsVisible = false };
    readonly TextBlock overlayText = new TextBlock { TextWrapping = TextWrapping.Wrap, FontSize = 13, Margin = new Thickness(0, 0, 0, 18) };
    readonly DispatcherTimer searchTimer = new DispatcherTimer();
    readonly List<TabItem> tabItems = new List<TabItem>();
    Action<string> overlayAnswer;
    string pendingQuery = "";
    ProcRow current;
    EcgStrip ecg;
    int prevTab;
    bool reverting;

    public MainWindow()
    {
        Title = Ui.Title;
        Width = 1000; Height = 680;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;

        procBox.Id("ProcNoBox");
        searchBtn.Id("SearchButton");
        openBtn.Id("OpenButton");
        openBtn.IsEnabled = false;
        openBtn.Margin = new Thickness(0, 8, 0, 0);
        grid.Id("ResultsGrid");
        tabs.Id("RecordTabs");
        status.Id("StatusText");
        overlayText.Id("OverlayText");

        // ---- menu: Export PDF lives only here, inside the Actions popup
        var menu = new Menu();
        var file = new MenuItem { Header = "_File" }.Id("FileMenu");
        var exit = new MenuItem { Header = "E_xit" }.Id("ExitMenuItem");
        exit.Click += (s, e) => Close();
        file.Items.Add(exit);
        var actions = new MenuItem { Header = "_Actions" }.Id("ActionsMenu");
        var export = new MenuItem { Header = "Export PDF..." }.Id("ExportPdfMenuItem");
        export.Click += async (s, e) => await TryExport();
        actions.Items.Add(new MenuItem { Header = "Print...", IsEnabled = false }.Id("PrintMenuItem"));
        actions.Items.Add(export);
        actions.Items.Add(new Separator());
        actions.Items.Add(new MenuItem { Header = "Sign report", IsEnabled = false }.Id("SignMenuItem"));
        menu.Items.Add(file);
        menu.Items.Add(actions);

        // ---- toolbar: icon-only buttons, tooltips only (no name)
        var bar = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(4, 2, 4, 2), Spacing = 2 };
        var home = IconButton("M 2,10 L 10,2 L 18,10 M 4,9 L 4,18 L 16,18 L 16,9", "Home").Id("HomeButton");
        home.Click += (s, e) => HomeClick();
        bar.Children.Add(home);
        bar.Children.Add(IconButton("M 3,10 A 7,7 0 1 1 10,17 M 3,10 L 3,5 M 3,10 L 8,10", "Refresh", false).Id("RefreshButton"));
        bar.Children.Add(IconButton("M 4,2 L 13,2 L 16,5 L 16,18 L 4,18 Z", "Print", false).Id("PrintButton"));

        var sb = new Border { Background = new SolidColorBrush(Color.FromRgb(0xEE, 0xEE, 0xF2)), Child = status };

        homeView = BuildHome();
        recordView = BuildRecord();
        recordView.IsVisible = false;
        var body = new Grid { Margin = new Thickness(16) };
        body.Children.Add(homeView);
        body.Children.Add(recordView);

        var dock = new DockPanel();
        DockPanel.SetDock(menu, Dock.Top);
        DockPanel.SetDock(bar, Dock.Top);
        DockPanel.SetDock(sb, Dock.Bottom);
        dock.Children.Add(menu);
        dock.Children.Add(bar);
        dock.Children.Add(sb);
        dock.Children.Add(body);

        BuildOverlay();
        var root = new Grid();
        root.Children.Add(dock);
        root.Children.Add(overlay);
        Content = root;

        searchTimer.Tick += async (s, e) => await FinishSearch();
        SetStatus("Ready. Enter a procedure number.");
    }

    static Button IconButton(string geometry, string tip, bool enabled = true)
    {
        var path = new global::Avalonia.Controls.Shapes.Path { Data = Geometry.Parse(geometry), Stroke = Brushes.DarkSlateBlue, StrokeThickness = 2,
                              Width = 20, Height = 20, Stretch = Stretch.None };
        var b = new Button { Content = path, IsEnabled = enabled, Padding = new Thickness(4), Margin = new Thickness(2) };
        ToolTip.SetTip(b, tip);
        return b;
    }

    Control BuildHome()
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 0, 0, 12) };
        row.Children.Add(Ui.Label("Procedure no."));
        row.Children.Add(procBox);
        row.Children.Add(searchBtn);
        searchBtn.Click += (s, e) => StartSearch();
        procBox.KeyDown += (s, e) => { if (e.Key == Key.Enter) { e.Handled = true; StartSearch(); } };

        grid.AutoGenerateColumns = false;
        grid.IsReadOnly = true;
        grid.SelectionMode = DataGridSelectionMode.Single;
        grid.HeadersVisibility = DataGridHeadersVisibility.Column;
        grid.GridLinesVisibility = DataGridGridLinesVisibility.Horizontal;
        grid.Height = Opt.Rows > 0 ? 360 : 300;
        foreach (var (h, p) in new[] { ("Procedure no.", "ProcNo"), ("MRN", "Mrn"), ("Patient", "PatientName"),
                                       ("Procedure", "Procedure"), ("Date", "ProcDate"), ("Cardiologist", "Cardiologist") })
            grid.Columns.Add(new DataGridTextColumn { Header = h, Binding = new Binding(p), Width = DataGridLength.Auto });
        if (Opt.Rows > 0)
        {
            grid.ItemsSource = Store.Worklist;
            Log.Event("worklist", "rows", Store.Worklist.Count.ToString(CultureInfo.InvariantCulture));
        }
        grid.SelectionChanged += (s, e) =>
        {
            openBtn.IsEnabled = grid.SelectedItem != null;
            // Worklist mode: say which row is selected, so a robot can read its click back.
            if (Opt.Rows > 0 && grid.SelectedItem is ProcRow sel) SetStatus("Selected " + sel.ProcNo + ".");
        };
        grid.DoubleTapped += (s, e) => { if (grid.SelectedItem != null) OpenRecord(); };
        grid.KeyDown += (s, e) => { if (e.Key == Key.Enter && grid.SelectedItem != null) { e.Handled = true; OpenRecord(); } };
        openBtn.Click += (s, e) => OpenRecord();

        var sp = new StackPanel();
        sp.Children.Add(Ui.Label("Procedure search", 16, FontWeight.SemiBold));
        sp.Children.Add(new TextBlock { Text = "Find a catheterisation procedure by its number, e.g. CP-2026-0001.",
                                        Foreground = Brushes.Gray, Margin = new Thickness(0, 4, 0, 12) });
        sp.Children.Add(row);
        sp.Children.Add(grid);
        sp.Children.Add(openBtn);
        return sp;
    }

    Control BuildRecord()
    {
        var items = new List<TabItem>();
        foreach (var n in TabNames)
        {
            var ti = new TabItem { Header = n, Content = new ContentControl() }.Id("Tab" + n);
            tabItems.Add(ti);
        }
        tabs.ItemsSource = tabItems;
        tabs.SelectionChanged += TabsChanged;
        var dp = new DockPanel();
        DockPanel.SetDock(header, Dock.Top);
        dp.Children.Add(header);
        dp.Children.Add(tabs);
        return dp;
    }

    void BuildOverlay()
    {
        var yes = Ui.Btn("Yes", 80).Id("OverlayYes");
        var no = Ui.Btn("No", 80).Id("OverlayNo");
        yes.Click += (s, e) => CloseOverlay("Yes");
        no.Click += (s, e) => CloseOverlay("No");
        var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right, Spacing = 8 };
        buttons.Children.Add(yes);
        buttons.Children.Add(no);
        var card = new StackPanel { Margin = new Thickness(24) };
        card.Children.Add(Ui.Label("Incomplete record", 15, FontWeight.SemiBold));
        card.Children.Add(new Border { Height = 10 });
        card.Children.Add(overlayText);
        card.Children.Add(buttons);
        overlay.Background = new SolidColorBrush(Color.FromArgb(0x88, 0x20, 0x20, 0x30));
        overlay.Children.Add(new Border
        {
            Background = Brushes.White, Width = 420, CornerRadius = new CornerRadius(6),
            HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center,
            BorderBrush = Brushes.Goldenrod, BorderThickness = new Thickness(0, 4, 0, 0), Child = card
        });
    }

    // In-window "dialog": blocks the window's own input, but is not a window of its own.
    void ShowOverlay(string text, Action<string> onAnswer)
    {
        Log.Event("dialog", "text", text, "kind", "overlay");
        overlayText.Text = text;
        overlayAnswer = onAnswer;
        overlay.IsVisible = true;
    }

    void CloseOverlay(string answer)
    {
        overlay.IsVisible = false;
        Log.Event("dialog_answer", "text", overlayText.Text, "answer", answer);
        var a = overlayAnswer;
        overlayAnswer = null;
        a?.Invoke(answer);
    }

    void SetStatus(string s) => status.Text = s;

    void StartSearch()
    {
        string q = (procBox.Text ?? "").Trim();
        if (q.Length == 0) return;
        pendingQuery = q;
        Log.Event("search", "proc_no", q);
        if (Opt.Rows > 0) grid.SelectedItem = null; else grid.ItemsSource = null;
        openBtn.IsEnabled = false;
        searchBtn.IsEnabled = false;
        SetStatus("Searching...");
        searchTimer.Interval = TimeSpan.FromMilliseconds(Opt.Fast ? 50 : 300 + Opt.Rng.NextDouble() * 900);
        searchTimer.Start();
    }

    async Task FinishSearch()
    {
        searchTimer.Stop();
        searchBtn.IsEnabled = true;
        var r = Store.Find(pendingQuery);
        if (r == null)
        {
            SetStatus("No match.");
            await Ui.Ask(this, "No procedure found for " + pendingQuery + ".", "OK");
            procBox.Focus();
            return;
        }
        if (Opt.Rows > 0)
        {
            // Neither select nor scroll: the robot has to bring the row into view and click it.
            int at = Store.Worklist.IndexOf(r);
            SetStatus("Found at row " + (at + 1).ToString(CultureInfo.InvariantCulture) + ". Select it, then Open.");
            return;
        }
        grid.ItemsSource = new List<ProcRow> { r };
        SetStatus("1 procedure found. Select it, then Open.");
    }

    void OpenRecord()
    {
        if (grid.SelectedItem is not ProcRow r) return;
        current = r;
        Log.Event("open", "proc_no", r.ProcNo);
        header.Text = $"{r.PatientName}   MRN {r.Mrn}   DOB {r.Dob}   {r.Sex}   •   {r.ProcNo}";
        reverting = true;
        tabs.SelectedIndex = 0;
        reverting = false;
        prevTab = 0;
        ShowTab(0);
        homeView.IsVisible = false;
        recordView.IsVisible = true;
        SetStatus("Record open: " + r.ProcNo);
    }

    void TabsChanged(object sender, SelectionChangedEventArgs e)
    {
        if (!ReferenceEquals(e.Source, tabs) || reverting || current == null) return;
        int t = tabs.SelectedIndex, from = prevTab;
        if (t < 0) return;
        if (t == ReportsTab && from == MedsTab && !string.IsNullOrEmpty(current.MissingField))
        {
            // Hold the tab change until the user answers the in-window warning.
            Dispatcher.UIThread.Post(() => SelectQuietly(from));
            ShowOverlay("Record not filled: " + current.MissingField + " is missing. Continue anyway?", a =>
            {
                if (a == "Yes") Dispatcher.UIThread.Post(async () => await EnterTab(t));
            });
            return;
        }
        Dispatcher.UIThread.Post(async () => await EnterTab(t));
    }

    void SelectQuietly(int i)
    {
        reverting = true;
        try { tabs.SelectedIndex = i; } finally { reverting = false; }
    }

    async Task EnterTab(int t)
    {
        SelectQuietly(t);
        prevTab = t;
        Log.Event("tab", "proc_no", current.ProcNo, "tab", TabNames[t]);
        ShowTab(t);
        await Ui.MaybeSessionWarning(this);
    }

    void ShowTab(int t)
    {
        var r = current;
        var host = (ContentControl)tabItems[t].Content;
        var sp = new StackPanel { Margin = new Thickness(12) };
        void Line(string k, string v)
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 3, 0, 3) };
            row.Children.Add(new TextBlock { Text = k, Width = 170, Foreground = Brushes.DimGray });
            row.Children.Add(new TextBlock { Text = string.IsNullOrEmpty(v) ? "—" : v });
            sp.Children.Add(row);
        }
        switch (t)
        {
            case 0:
                Line("Patient", r.PatientName); Line("MRN", r.Mrn); Line("Date of birth", r.Dob); Line("Sex", r.Sex);
                Line("Report", r.Signed == "Y" ? "Signed" : "Unsigned draft");
                break;
            case 1:
                Line("Procedure", r.Procedure); Line("Date", r.ProcDate); Line("Cardiologist", r.Cardiologist);
                Line("Access site", r.MissingField == "Access site" ? "" : "Right radial");
                break;
            case 2:
                Line("LVEF (%)", r.Lvef); Line("Aortic pressure (mmHg)", r.AoPressure); Line("LVEDP (mmHg)", r.LvEdp);
                Line("Cardiac output (L/min)", r.CardiacOutput);
                Line("Fluoroscopy time", r.MissingField == "Fluoroscopy time" ? "" : "8.4 min");
                Line("Contrast volume", r.MissingField == "Contrast volume" ? "" : "120 mL");
                break;
            case 3:
                foreach (var m in (r.Medications ?? "").Split(';')) Line("Medication", m.Trim());
                break;
            default:
                if (Opt.Ecg)
                {
                    sp.Children.Add(Ui.Label("Lead II rhythm strip (review before export)", 14, FontWeight.SemiBold).Id("EcgLabel"));
                    ecg = new EcgStrip { Margin = new Thickness(0, 6, 0, 10) };
                    ecg.ReviewedChanged += () =>
                    {
                        Log.Event("ecg_reviewed", "proc_no", current?.ProcNo ?? "");
                        SetStatus("ECG strip reviewed.");
                    };
                    sp.Children.Add(ecg);
                }
                sp.Children.Add(Ui.Label("Documents", 14, FontWeight.SemiBold));
                var list = new ListBox { Height = 120, Margin = new Thickness(0, 8, 0, 8) }.Id("DocumentList");
                list.ItemsSource = new[] { r.ProcNo + "_cath_report.pdf  (" + (r.Signed == "Y" ? "signed" : "draft") + ")",
                                           "Consent form (scanned)", "Discharge letter (pending)" };
                list.SelectedIndex = 0;
                sp.Children.Add(list);
                sp.Children.Add(new TextBlock { Text = "Use Actions › Export PDF... to save the catheterisation report.",
                                                Foreground = Brushes.Gray });
                break;
        }
        host.Content = sp;
    }

    async Task TryExport()
    {
        if (current == null || tabs.SelectedIndex != ReportsTab)
        {
            SetStatus("Open a record's Reports tab to export.");
            return;
        }
        var r = current;
        if (Opt.Ecg && (ecg == null || !ecg.Reviewed))
        {
            Log.Event("export_refused", "proc_no", r.ProcNo, "reason", "ecg");
            SetStatus("Review the ECG strip first: click it.");
            return;
        }
        if (r.Signed != "Y" && await Ui.Ask(this, "Unsigned report. Export a draft copy?", "Yes", "No") != "Yes")
            return;
        await Ui.MaybeSessionWarning(this);
        IStorageFolder docs = null;
        try { docs = await StorageProvider.TryGetWellKnownFolderAsync(WellKnownFolder.Documents); } catch { }
        var file = await StorageProvider.SaveFilePickerAsync(new FilePickerSaveOptions
        {
            Title = "Save report as",
            SuggestedFileName = r.ProcNo + "_cath_report.pdf",
            DefaultExtension = "pdf",
            ShowOverwritePrompt = true,
            SuggestedStartLocation = docs,
            FileTypeChoices = new[] { new FilePickerFileType("PDF document") { Patterns = new[] { "*.pdf" } } }
        });
        if (file == null)
        {
            Log.Event("save_cancel", "proc_no", r.ProcNo);
            return;
        }
        string path = file.TryGetLocalPath() ?? file.Name;
        try
        {
            var pdf = Store.MakePdf(r);
            File.WriteAllBytes(path, pdf);
            Log.Event("saved", "proc_no", r.ProcNo, "path", path, "bytes", pdf.Length.ToString(CultureInfo.InvariantCulture));
            SetStatus("Saved " + path);
        }
        catch (Exception)
        {
            await Ui.Ask(this, "Could not write " + path + ".", "OK");
        }
    }

    void HomeClick()
    {
        if (current == null || overlay.IsVisible) return;
        Log.Event("home");
        current = null;
        procBox.Text = "";
        if (Opt.Rows > 0) grid.SelectedItem = null; else grid.ItemsSource = null;
        openBtn.IsEnabled = false;
        recordView.IsVisible = false;
        homeView.IsVisible = true;
        SetStatus("Ready. Enter a procedure number.");
        procBox.Focus();
    }

    public void FocusSearch() => procBox.Focus();
}

static class Flow
{
    public static void Start(IClassicDesktopStyleApplicationLifetime desktop)
    {
        Log.Event("start", "seed", Opt.Seed.ToString(CultureInfo.InvariantCulture),
                  "chaos", Opt.Chaos.ToString("0.000", CultureInfo.InvariantCulture),
                  "build", "avalonia" + (Opt.NoIds ? "-noids" : "") + (Opt.Rows > 0 ? "-rows" : "") + (Opt.Ecg ? "-ecg" : ""),
                  "pid", Environment.ProcessId.ToString(CultureInfo.InvariantCulture));
        Dispatcher.UIThread.Post(async () =>
        {
            if (!Store.Load(Opt.Data))
            {
                await Ui.Ask(null, "Could not load the procedure list (data/procedures.csv).", "OK");
                desktop.Shutdown(1);
                return;
            }
            var login = new LoginWindow();
            var closed = new TaskCompletionSource<bool>();
            login.Closed += (s, e) => closed.TrySetResult(login.Ok);
            login.Show();
            if (!await closed.Task) { desktop.Shutdown(0); return; }

            var splash = new SplashWindow();
            var splashDone = new TaskCompletionSource<bool>();
            splash.Closed += (s, e) => splashDone.TrySetResult(true);
            splash.Show();
            await splashDone.Task;

            var main = new MainWindow();
            desktop.MainWindow = main;
            main.Closed += (s, e) => desktop.Shutdown(0);
            main.Show();
            main.Activate();
            main.FocusSearch();
        });
    }
}
