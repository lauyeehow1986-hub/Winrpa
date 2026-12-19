// CardioSys — Uno Platform build of the synthetic cardiology-information-system test target.
// Same workflow, data and event log as the WPF, WinUI and Avalonia builds (see ../../DESIGN.md).
// One source, two heads:
//   - net10.0-desktop: Uno's Skia renderer in a Win32 host. Everything is drawn into one HWND;
//     what UI Automation sees is whatever Uno's own peers report for that window.
//   - net10.0-windows: the same code on real WinUI 3 (Windows App SDK), unpackaged.
// Things that make it awkward for winrpa:
//   - Sign-in and the main screen are the same window: the title changes, the HWND does not.
//   - Every prompt ("Wrong user ID", "No procedure found", "Record not filled", "Unsigned report",
//     "Session will expire") is a ContentDialog drawn inside that window.
//   - Export PDF is only on the Actions menu of a MenuBar.
//   - Home is an icon-only button.
//   - --rows N: the results list holds N rows, virtualised; Search reports "Found at row N." but
//     neither selects nor scrolls, as in the WPF 20k build.
//   - --ecg: the Reports tab has a drawn ECG strip with no automation peer; export is refused until
//     the strip has been clicked.
//   - --no-ids: no AutomationIds anywhere.
// Save As is the shell's dialog (#32770) on both heads. All data is synthetic. This is a test
// target, not medical software.

#nullable disable

using System.Collections.ObjectModel;
using System.Diagnostics;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;

namespace CardioSys.Uno;

public class ProcRow
{
    public string ProcNo = "", Mrn = "", PatientName = "", Dob = "", Sex = "", Procedure = "", ProcDate = "",
                  Cardiologist = "", Lvef = "", AoPressure = "", LvEdp = "", CardiacOutput = "", Medications = "",
                  MissingField = "", Signed = "";

    static string Cell(string s, int w) => (s ?? "").Length >= w ? s.Substring(0, w - 1) + " " : (s ?? "").PadRight(w);

    // The list shows this text, and it is also the row's UIA name.
    public override string ToString() =>
        Cell(ProcNo, 16) + Cell(Mrn, 11) + Cell(PatientName, 24) + Cell(Procedure, 30) + Cell(ProcDate, 12) + Cardiologist;
}

static class Opt
{
    public static double Chaos = 0.2;
    public static int Seed = Environment.TickCount & 0x7FFFFFFF;
    public static bool Fast, NoIds, Ecg;
    public static int Rows;
    public static string Data = "";
    public static Random Rng = new Random();

#if HAS_UNO
    public const string Head = "uno-skia";
#else
    public const string Head = "uno-winappsdk";
#endif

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
        for (int i = 0; i < 10 && dir != null; i++)
        {
            foreach (var cand in new[] { System.IO.Path.Combine(dir, "data", "procedures.csv"),
                                         System.IO.Path.Combine(dir, "stress", "data", "procedures.csv") })
                if (File.Exists(cand)) return cand;
            dir = System.IO.Path.GetDirectoryName(dir.TrimEnd('\\', '/'));
        }
        return "";
    }

    public static string SinceStart() =>
        ((int)(DateTime.Now - Process.GetCurrentProcess().StartTime).TotalMilliseconds).ToString(CultureInfo.InvariantCulture);
}

static class Log
{
    const string Kind = "uno";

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

static class Native
{
    [DllImport("user32.dll")]
    public static extern IntPtr GetActiveWindow();

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct OPENFILENAME
    {
        public int lStructSize;
        public IntPtr hwndOwner, hInstance;
        public string lpstrFilter;
        public IntPtr lpstrCustomFilter;
        public int nMaxCustFilter, nFilterIndex;
        public IntPtr lpstrFile;
        public int nMaxFile;
        public IntPtr lpstrFileTitle;
        public int nMaxFileTitle;
        public string lpstrInitialDir, lpstrTitle;
        public int Flags;
        public short nFileOffset, nFileExtension;
        public string lpstrDefExt;
        public IntPtr lCustData, lpfnHook, lpTemplateName, pvReserved;
        public int dwReserved, FlagsEx;
    }

    [DllImport("comdlg32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool GetSaveFileNameW(ref OPENFILENAME ofn);

    // The shell's Save As (#32770), titled so the runner finds it; it asks "already exists.
    // Replace it?" itself.
    public static string SaveAs(IntPtr owner, string title, string fileName, string initialDir)
    {
        const int n = 1024;
        IntPtr buf = Marshal.AllocHGlobal(n * 2);
        try
        {
            var init = new char[n];
            fileName.CopyTo(0, init, 0, Math.Min(fileName.Length, n - 1));
            Marshal.Copy(init, 0, buf, n);
            var ofn = new OPENFILENAME
            {
                lStructSize = Marshal.SizeOf<OPENFILENAME>(),
                hwndOwner = owner,
                lpstrFilter = "PDF document (*.pdf)\0*.pdf\0",
                nFilterIndex = 1,
                lpstrFile = buf,
                nMaxFile = n,
                lpstrInitialDir = initialDir,
                lpstrTitle = title,
                lpstrDefExt = "pdf",
                // OFN_OVERWRITEPROMPT | OFN_HIDEREADONLY | OFN_NOCHANGEDIR | OFN_PATHMUSTEXIST | OFN_EXPLORER
                Flags = 0x2 | 0x4 | 0x8 | 0x800 | 0x80000
            };
            return GetSaveFileNameW(ref ofn) ? Marshal.PtrToStringUni(buf) : null;
        }
        finally
        {
            Marshal.FreeHGlobal(buf);
        }
    }
}

static class Ui
{
    public const string Title = "CardioSys — Uno";
    public const string SignIn = "CardioSys — Sign in";

    // AutomationId, unless --no-ids.
    public static T Id<T>(this T c, string id) where T : DependencyObject
    {
        if (!Opt.NoIds) AutomationProperties.SetAutomationId(c, id);
        return c;
    }

    public static TextBlock Label(string text, double size = 14, bool bold = false) =>
        new TextBlock { Text = text, FontSize = size, FontWeight = bold ? Microsoft.UI.Text.FontWeights.SemiBold : Microsoft.UI.Text.FontWeights.Normal,
                        VerticalAlignment = VerticalAlignment.Center };

    public static Brush Gray => new SolidColorBrush(Windows.UI.Color.FromArgb(255, 96, 96, 96));

    public static bool DialogOpen;

    // A ContentDialog: drawn inside the window, blocking it, with no window of its own. The first
    // button is the default; with one button it is the close button.
    public static async Task<string> Dialog(UIElement root, string title, string text, string primary, string secondary = null)
    {
        Log.Event("dialog", "text", text, "kind", "contentdialog");
        var d = new ContentDialog { Title = title, Content = text, XamlRoot = root.XamlRoot };
        if (secondary == null) { d.CloseButtonText = primary; d.DefaultButton = ContentDialogButton.Close; }
        else { d.PrimaryButtonText = primary; d.CloseButtonText = secondary; d.DefaultButton = ContentDialogButton.Primary; }
        d.Id("Dialog");
        DialogOpen = true;
        ContentDialogResult res;
        try { res = await d.ShowAsync(); }
        finally { DialogOpen = false; }
        string answer = secondary == null ? primary : res == ContentDialogResult.Primary ? primary : secondary;
        Log.Event("dialog_answer", "text", text, "answer", answer);
        return answer;
    }

    public static async Task MaybeSessionWarning(UIElement root)
    {
        if (Opt.Chaos > 0 && Opt.Rng.NextDouble() < Opt.Chaos)
            await Dialog(root, "Session", "Session will expire in 5 minutes.", "OK");
    }
}

// A drawn lead-II rhythm strip. It has no automation peer of its own, and nothing under it is in
// the UIA tree; the only way to "review" it is a pointer press on it.
public sealed class EcgStrip : Grid
{
    public bool Reviewed { get; private set; }
    public event Action ReviewedChanged;

    public EcgStrip()
    {
        Height = 96;
        Background = new SolidColorBrush(Windows.UI.Color.FromArgb(255, 255, 246, 246));
        AutomationProperties.SetAccessibilityView(this, AccessibilityView.Raw);
        var canvas = new Canvas { Height = 96 };
        AutomationProperties.SetAccessibilityView(canvas, AccessibilityView.Raw);
        var grid = new SolidColorBrush(Windows.UI.Color.FromArgb(255, 240, 190, 190));
        for (int x = 0; x <= 760; x += 20)
            canvas.Children.Add(Raw(new Line { X1 = x, Y1 = 0, X2 = x, Y2 = 96, Stroke = grid, StrokeThickness = x % 100 == 0 ? 1 : 0.5 }));
        for (int y = 0; y <= 96; y += 16)
            canvas.Children.Add(Raw(new Line { X1 = 0, Y1 = y, X2 = 760, Y2 = y, Stroke = grid, StrokeThickness = 0.5 }));
        var trace = new Polyline { Stroke = new SolidColorBrush(Colors.Black), StrokeThickness = 1.5 };
        double baseY = 56;
        for (int beat = 0; beat < 8; beat++)
        {
            double x0 = 10 + beat * 94;
            foreach (var (dx, dy) in new (double, double)[] { (0, 0), (14, 0), (20, -6), (26, 0), (34, 0), (37, 4), (41, -40), (45, 12), (49, 0), (62, 0), (70, -10), (80, 0), (94, 0) })
                trace.Points.Add(new Windows.Foundation.Point(x0 + dx, baseY + dy));
        }
        canvas.Children.Add(Raw(trace));
        Children.Add(canvas);
        PointerPressed += (s, e) =>
        {
            if (Reviewed) return;
            Reviewed = true;
            Background = new SolidColorBrush(Windows.UI.Color.FromArgb(255, 236, 250, 236));
            ReviewedChanged?.Invoke();
        };
    }

    static UIElement Raw(UIElement e)
    {
        AutomationProperties.SetAccessibilityView(e, AccessibilityView.Raw);
        return e;
    }

    protected override AutomationPeer OnCreateAutomationPeer() => null;
}

public sealed class LoginView : Grid
{
    public event Action LoggedIn;
    readonly TextBox user = new TextBox { Width = 280 }.Id("UserId");
    readonly PasswordBox pass = new PasswordBox { Width = 280 }.Id("Password");

    public LoginView()
    {
        var login = new Button { Content = "Log in", Width = 100, Margin = new Thickness(0, 14, 0, 0) }.Id("LoginButton");
        login.Click += (s, e) => TryLogin();
        pass.KeyDown += (s, e) => { if (e.Key == Windows.System.VirtualKey.Enter) { e.Handled = true; TryLogin(); } };
        var sp = new StackPanel { Padding = new Thickness(28), Spacing = 6, HorizontalAlignment = HorizontalAlignment.Center,
                                  VerticalAlignment = VerticalAlignment.Center, Width = 340 };
        sp.Children.Add(Ui.Label("CardioSys", 22, true));
        sp.Children.Add(new TextBlock { Text = "Cardiology Information System (synthetic test build)", Foreground = Ui.Gray,
                                        TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0, 0, 0, 14) });
        sp.Children.Add(Ui.Label("User ID"));
        sp.Children.Add(user);
        sp.Children.Add(Ui.Label("Password"));
        sp.Children.Add(pass);
        sp.Children.Add(login);
        Children.Add(sp);
        Loaded += (s, e) => user.Focus(FocusState.Programmatic);
    }

    async void TryLogin()
    {
        if (Ui.DialogOpen) return;
        string u = user.Text.Trim();
        if (u == "cardio1" && pass.Password == "Test-1234") // synthetic test account
        {
            Log.Event("login_ok", "user", u);
            LoggedIn?.Invoke();
            return;
        }
        Log.Event("login_fail", "user", u);
        await Ui.Dialog(this, "Sign in", "Wrong user ID or password.", "OK");
        pass.Password = "";
        pass.Focus(FocusState.Programmatic);
    }
}

public sealed class MainView : Grid
{
    static readonly string[] TabNames = { "Summary", "Procedure", "Haemodynamics", "Medications", "Reports" };

    readonly TextBox procBox = new TextBox { Width = 220 }.Id("ProcNoBox");
    readonly Button searchBtn = new Button { Content = "Search", Width = 100 }.Id("SearchButton");
    readonly Button openBtn = new Button { Content = "Open", Width = 100, IsEnabled = false, Margin = new Thickness(0, 10, 0, 0) }.Id("OpenButton");
    readonly ListView results = new ListView { SelectionMode = ListViewSelectionMode.Single, FontFamily = new FontFamily("Consolas") }.Id("ResultsList");
    readonly ObservableCollection<ProcRow> found = new ObservableCollection<ProcRow>();
    readonly TabView tabs = new TabView { IsAddTabButtonVisible = false, CanReorderTabs = false, CanDragTabs = false,
                                          VerticalAlignment = VerticalAlignment.Top }.Id("RecordTabs");
    readonly ContentControl tabBody = new ContentControl { HorizontalContentAlignment = HorizontalAlignment.Stretch,
                                                           VerticalContentAlignment = VerticalAlignment.Stretch };
    readonly TextBlock status = new TextBlock { Margin = new Thickness(12, 6, 12, 6) }.Id("StatusText");
    readonly TextBlock header = new TextBlock { FontSize = 16, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, Margin = new Thickness(0, 0, 0, 10) };
    readonly FrameworkElement homeView, recordView;
    readonly DispatcherTimer searchTimer = new DispatcherTimer();
    EcgStrip ecg;
    string pendingQuery = "", prevTab = "Summary";
    ProcRow current;
    bool reverting;

    public MainView()
    {
        // ---- menu bar: Export PDF lives only here, inside the Actions flyout
        var menu = new MenuBar();
        var file = new MenuBarItem { Title = "File" }.Id("FileMenu");
        var exit = new MenuFlyoutItem { Text = "Exit" };
        exit.Click += (s, e) => Application.Current.Exit();
        file.Items.Add(exit);
        var actions = new MenuBarItem { Title = "Actions" }.Id("ActionsMenu");
        var export = new MenuFlyoutItem { Text = "Export PDF..." }.Id("ExportPdf");
        export.Click += (s, e) => TryExport();
        actions.Items.Add(new MenuFlyoutItem { Text = "Print...", IsEnabled = false });
        actions.Items.Add(export);
        actions.Items.Add(new MenuFlyoutSeparator());
        actions.Items.Add(new MenuFlyoutItem { Text = "Sign report", IsEnabled = false });
        menu.Items.Add(file);
        menu.Items.Add(actions);

        // ---- icon-only Home button, beside the menu
        var home = new Button { Content = new SymbolIcon(Symbol.Home), Width = 40, Height = 32, Margin = new Thickness(8, 0, 0, 0) }.Id("HomeButton");
        home.Click += (s, e) => HomeClick();
        var top = new StackPanel { Orientation = Orientation.Horizontal };
        top.Children.Add(home);
        top.Children.Add(menu);

        homeView = BuildHome();
        recordView = BuildRecord();
        recordView.Visibility = Visibility.Collapsed;
        var body = new Grid { Padding = new Thickness(20, 12, 20, 12) };
        body.Children.Add(homeView);
        body.Children.Add(recordView);

        var statusBar = new Border { BorderThickness = new Thickness(0, 1, 0, 0), BorderBrush = Ui.Gray, Child = status };
        RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        Grid.SetRow(body, 1);
        Grid.SetRow(statusBar, 2);
        Children.Add(top);
        Children.Add(body);
        Children.Add(statusBar);

        searchTimer.Tick += (s, e) => FinishSearch();
        SetStatus("Ready. Enter a procedure number.");
        Loaded += (s, e) => procBox.Focus(FocusState.Programmatic);
    }

    FrameworkElement BuildHome()
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Margin = new Thickness(0, 0, 0, 14) };
        row.Children.Add(Ui.Label("Procedure no."));
        row.Children.Add(procBox);
        row.Children.Add(searchBtn);
        searchBtn.Click += (s, e) => StartSearch();
        procBox.KeyDown += (s, e) => { if (e.Key == Windows.System.VirtualKey.Enter) { e.Handled = true; StartSearch(); } };

        results.Height = Opt.Rows > 0 ? 360 : 220;
        if (Opt.Rows > 0) results.ItemsSource = Store.Worklist;
        else results.ItemsSource = found;
        results.SelectionChanged += (s, e) =>
        {
            openBtn.IsEnabled = results.SelectedItem != null;
            if (Opt.Rows > 0 && results.SelectedItem is ProcRow r) SetStatus("Selected " + r.ProcNo + ".");
        };
        results.DoubleTapped += (s, e) => { if (results.SelectedItem != null) OpenRecord(); };
        openBtn.Click += (s, e) => OpenRecord();

        var head = new TextBlock { FontFamily = new FontFamily("Consolas"), FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
                                   Margin = new Thickness(12, 0, 0, 4),
                                   Text = new ProcRow { ProcNo = "Procedure no.", Mrn = "MRN", PatientName = "Patient", Procedure = "Procedure",
                                                        ProcDate = "Date", Cardiologist = "Cardiologist" }.ToString() };

        var sp = new StackPanel();
        sp.Children.Add(Ui.Label(Opt.Rows > 0 ? "Worklist" : "Procedure search", 18, true));
        sp.Children.Add(new TextBlock { Text = Opt.Rows > 0 ? "All procedures. Search gives a procedure's row number."
                                                            : "Find a catheterisation procedure by its number, e.g. CP-2026-0001.",
                                        Foreground = Ui.Gray, Margin = new Thickness(0, 4, 0, 14) });
        sp.Children.Add(row);
        sp.Children.Add(head);
        sp.Children.Add(new Border { BorderThickness = new Thickness(1), BorderBrush = Ui.Gray, Child = results });
        sp.Children.Add(openBtn);
        return sp;
    }

    FrameworkElement BuildRecord()
    {
        foreach (var n in TabNames)
            tabs.TabItems.Add(new TabViewItem { Header = n, IsClosable = false }.Id("Tab" + n));
        tabs.SelectionChanged += TabsChanged;
        var grid = new Grid();
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        grid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        grid.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        Grid.SetRow(tabs, 1);
        Grid.SetRow(tabBody, 2);
        grid.Children.Add(header);
        grid.Children.Add(tabs);
        grid.Children.Add(tabBody);
        return grid;
    }

    void SetStatus(string s) => status.Text = s;

    void StartSearch()
    {
        string q = procBox.Text.Trim();
        if (q.Length == 0 || Ui.DialogOpen) return;
        pendingQuery = q;
        Log.Event("search", "proc_no", q);
        if (Opt.Rows > 0) results.SelectedItem = null; else found.Clear();
        openBtn.IsEnabled = false;
        searchBtn.IsEnabled = false;
        SetStatus("Searching...");
        searchTimer.Interval = TimeSpan.FromMilliseconds(Opt.Fast ? 50 : 300 + Opt.Rng.NextDouble() * 900);
        searchTimer.Start();
    }

    async void FinishSearch()
    {
        searchTimer.Stop();
        searchBtn.IsEnabled = true;
        var r = Store.Find(pendingQuery);
        if (r == null)
        {
            SetStatus("No match.");
            await Ui.Dialog(this, "No match", "No procedure found for " + pendingQuery + ".", "OK");
            procBox.Focus(FocusState.Programmatic);
            return;
        }
        if (Opt.Rows > 0)
        {
            int at = Store.Worklist.IndexOf(r) + 1;
            SetStatus("Found at row " + at.ToString(CultureInfo.InvariantCulture) + ". Select it, then Open.");
            return;
        }
        found.Add(r);
        SetStatus("1 procedure found. Select it, then Open.");
    }

    void OpenRecord()
    {
        if (results.SelectedItem is not ProcRow r || Ui.DialogOpen) return;
        current = r;
        ecg = null;
        Log.Event("open", "proc_no", r.ProcNo);
        header.Text = $"{r.PatientName}   MRN {r.Mrn}   DOB {r.Dob}   {r.Sex}   •   {r.ProcNo}";
        SelectQuietly("Summary");
        prevTab = "Summary";
        ShowTab("Summary");
        homeView.Visibility = Visibility.Collapsed;
        recordView.Visibility = Visibility.Visible;
        SetStatus("Record open: " + r.ProcNo);
    }

    TabViewItem Tab(string name) => tabs.TabItems.OfType<TabViewItem>().FirstOrDefault(t => (string)t.Header == name);

    string CurrentTab() => tabs.SelectedItem is TabViewItem t ? (string)t.Header : "";

    void SelectQuietly(string name)
    {
        var t = Tab(name);
        if (t == null) return;
        reverting = true;
        try { tabs.SelectedItem = t; } finally { reverting = false; }
    }

    void TabsChanged(object sender, SelectionChangedEventArgs e)
    {
        if (reverting || current == null) return;
        string t = CurrentTab(), from = prevTab;
        if (t.Length == 0 || t == from) return;
        if (t == "Reports" && from == "Medications" && !string.IsNullOrEmpty(current.MissingField))
        {
            // Hold the tab change until the user answers the in-window warning.
            DispatcherQueue.TryEnqueue(() => SelectQuietly(from));
            Warn(t, current.MissingField);
            return;
        }
        EnterTab(t);
    }

    async void Warn(string t, string missing)
    {
        if (await Ui.Dialog(this, "Incomplete record", "Record not filled: " + missing + " is missing. Continue anyway?", "Yes", "No") == "Yes")
            DispatcherQueue.TryEnqueue(() => EnterTab(t));
    }

    async void EnterTab(string t)
    {
        if (current == null) return;
        SelectQuietly(t);
        prevTab = t;
        Log.Event("tab", "proc_no", current.ProcNo, "tab", t);
        ShowTab(t);
        await Ui.MaybeSessionWarning(this);
    }

    void ShowTab(string t)
    {
        var r = current;
        if (r == null) return;
        var sp = new StackPanel { Padding = new Thickness(14), Spacing = 6 };
        void Line(string k, string v)
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal };
            row.Children.Add(new TextBlock { Text = k, Width = 190, Foreground = Ui.Gray });
            row.Children.Add(new TextBlock { Text = string.IsNullOrEmpty(v) ? "—" : v });
            sp.Children.Add(row);
        }
        switch (t)
        {
            case "Summary":
                Line("Patient", r.PatientName); Line("MRN", r.Mrn); Line("Date of birth", r.Dob); Line("Sex", r.Sex);
                Line("Report", r.Signed == "Y" ? "Signed" : "Unsigned draft");
                break;
            case "Procedure":
                Line("Procedure", r.Procedure); Line("Date", r.ProcDate); Line("Cardiologist", r.Cardiologist);
                Line("Access site", r.MissingField == "Access site" ? "" : "Right radial");
                break;
            case "Haemodynamics":
                Line("LVEF (%)", r.Lvef); Line("Aortic pressure (mmHg)", r.AoPressure); Line("LVEDP (mmHg)", r.LvEdp);
                Line("Cardiac output (L/min)", r.CardiacOutput);
                Line("Fluoroscopy time", r.MissingField == "Fluoroscopy time" ? "" : "8.4 min");
                Line("Contrast volume", r.MissingField == "Contrast volume" ? "" : "120 mL");
                break;
            case "Medications":
                foreach (var m in (r.Medications ?? "").Split(';')) Line("Medication", m.Trim());
                break;
            default:
                if (Opt.Ecg)
                {
                    sp.Children.Add(Ui.Label("Lead II rhythm strip (review before export)", 15, true).Id("EcgLabel"));
                    ecg = new EcgStrip { Width = 760, HorizontalAlignment = HorizontalAlignment.Left };
                    ecg.ReviewedChanged += () =>
                    {
                        Log.Event("ecg_reviewed", "proc_no", r.ProcNo);
                        SetStatus("ECG strip reviewed.");
                    };
                    sp.Children.Add(ecg);
                }
                sp.Children.Add(Ui.Label("Documents", 15, true));
                var list = new ListView { Height = 130, SelectionMode = ListViewSelectionMode.Single }.Id("DocumentList");
                list.Items.Add(r.ProcNo + "_cath_report.pdf  (" + (r.Signed == "Y" ? "signed" : "draft") + ")");
                list.Items.Add("Consent form (scanned)");
                list.Items.Add("Discharge letter (pending)");
                list.SelectedIndex = 0;
                sp.Children.Add(list);
                sp.Children.Add(new TextBlock { Text = (Opt.Ecg ? "Review the strip, then use" : "Use") + " Actions › Export PDF... to save the report.",
                                                Foreground = Ui.Gray, Margin = new Thickness(0, 6, 0, 0) });
                break;
        }
        tabBody.Content = new ScrollViewer { Content = sp };
    }

    async void TryExport()
    {
        if (Ui.DialogOpen) return;
        if (current == null || CurrentTab() != "Reports" || recordView.Visibility != Visibility.Visible)
        {
            SetStatus("Open a record's Reports tab to export.");
            return;
        }
        var r = current;
        if (Opt.Ecg && (ecg == null || !ecg.Reviewed))
        {
            Log.Event("export_refused", "proc_no", r.ProcNo, "state", "ecg_not_reviewed");
            SetStatus("Review the ECG strip first: click it.");
            return;
        }
        if (r.Signed != "Y" && await Ui.Dialog(this, "Unsigned report", "Unsigned report. Export a draft copy?", "Yes", "No") != "Yes")
            return;
        await Ui.MaybeSessionWarning(this);
        string path = Native.SaveAs(Native.GetActiveWindow(), "Save report as", r.ProcNo + "_cath_report.pdf",
                                    Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments));
        if (path == null)
        {
            Log.Event("save_cancel", "proc_no", r.ProcNo);
            return;
        }
        try
        {
            var pdf = Store.MakePdf(r);
            File.WriteAllBytes(path, pdf);
            Log.Event("saved", "proc_no", r.ProcNo, "path", path, "bytes", pdf.Length.ToString(CultureInfo.InvariantCulture));
            SetStatus("Saved " + path);
        }
        catch (Exception)
        {
            await Ui.Dialog(this, "Export", "Could not write " + path + ".", "OK");
        }
    }

    void HomeClick()
    {
        if (current == null || Ui.DialogOpen) return;
        Log.Event("home");
        current = null;
        ecg = null;
        procBox.Text = "";
        if (Opt.Rows > 0) results.SelectedItem = null; else found.Clear();
        openBtn.IsEnabled = false;
        recordView.Visibility = Visibility.Collapsed;
        homeView.Visibility = Visibility.Visible;
        SetStatus("Ready. Enter a procedure number.");
        procBox.Focus(FocusState.Programmatic);
    }
}
