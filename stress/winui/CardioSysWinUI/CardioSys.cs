// CardioSys — WinUI 3 build of the synthetic cardiology-information-system test target.
// Same workflow, data and event log as the WPF, Electron and Win32 builds (see ../../DESIGN.md),
// written the way a typical Windows App SDK app is, which gives winrpa these problems:
//   - It runs packaged (MSIX identity, launched by AUMID through the shell, so the launcher's
//     PID is not the app's) and unpackaged (self-contained exe) from the same source.
//   - "Record not filled", "Unsigned report" and "No procedure found" are ContentDialogs: an
//     overlay inside the main window, not a window of its own and not #32770.
//   - Export PDF is only on the Actions menu of a MenuBar; its MenuFlyout, like the ComboBox
//     drop-down, opens in a separate popup window.
//   - Export needs the Reports tab's "Report type" ComboBox set to "Catheterisation report".
//   - Home is a NavigationViewItem (a ListItem with no AutomationId).
//   - The record's tabs are a TabView whose tabs can be torn out into a new top-level window.
//   - Results are a ListView whose items have no names of their own.
// The packaged build cannot take command-line arguments (an AUMID launch through the shell has
// none), so with no arguments the app reads them from %TEMP%\cardiosys\winui-options.txt.
// All data is synthetic. This is a test target, not medical software.

using System.Diagnostics;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.UI;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.Graphics;

namespace CardioSysWinUI;

public class ProcRow
{
    public string ProcNo = "", Mrn = "", PatientName = "", Dob = "", Sex = "", Procedure = "", ProcDate = "",
                  Cardiologist = "", Lvef = "", AoPressure = "", LvEdp = "", CardiacOutput = "", Medications = "",
                  MissingField = "", Signed = "";
}

static class Opt
{
    public static double Chaos = 0.2;
    public static int Seed = Environment.TickCount & 0x7FFFFFFF;
    public static bool Fast, Packaged;
    public static string Data = "", OptionsFrom = "args";
    public static Random Rng = new Random();

    public static void Parse(string[] args)
    {
        Packaged = Native.IsPackaged();
        Data = FindData();
        if (args.Length == 0)
        {
            string f = Path.Combine(Path.GetTempPath(), "cardiosys", "winui-options.txt");
            if (File.Exists(f))
            {
                args = File.ReadAllText(f).Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
                OptionsFrom = "file";
            }
            else OptionsFrom = "none";
        }
        for (int i = 0; i < args.Length; i++)
        {
            string a = args[i];
            if (a == "--chaos" && i + 1 < args.Length)
                double.TryParse(args[++i], NumberStyles.Float, CultureInfo.InvariantCulture, out Chaos);
            else if (a == "--seed" && i + 1 < args.Length)
                int.TryParse(args[++i], out Seed);
            else if (a == "--data" && i + 1 < args.Length)
                Data = args[++i];
            else if (a == "--fast")
                Fast = true;
        }
        Chaos = Math.Max(0, Math.Min(1, Chaos));
        Rng = new Random(Seed);
    }

    // The data folder is found by walking up from the exe: a loose-layout package sits about seven
    // folders below stress/ (bin\x64\Debug\<tfm>\win-x64\AppX), the published exe about six.
    static string FindData()
    {
        string? dir = AppContext.BaseDirectory;
        for (int i = 0; i < 12 && dir != null; i++)
        {
            foreach (var cand in new[] { Path.Combine(dir, "data", "procedures.csv"),
                                         Path.Combine(dir, "stress", "data", "procedures.csv") })
                if (File.Exists(cand)) return cand;
            dir = Path.GetDirectoryName(dir.TrimEnd('\\', '/'));
        }
        return "";
    }

    public static string SinceStart() =>
        ((int)(DateTime.Now - Process.GetCurrentProcess().StartTime).TotalMilliseconds).ToString(CultureInfo.InvariantCulture);
}

static class Log
{
    const string Kind = "winui";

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
            string dir = Path.Combine(Path.GetTempPath(), "cardiosys");
            Directory.CreateDirectory(dir);
            var sb = new StringBuilder();
            sb.Append("{\"ts\":\"").Append(DateTime.UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture))
              .Append("\",\"app\":\"").Append(Kind).Append("\",\"event\":\"").Append(Esc(ev)).Append('"');
            for (int i = 0; i + 1 < kv.Length; i += 2)
                sb.Append(",\"").Append(Esc(kv[i])).Append("\":\"").Append(Esc(kv[i + 1])).Append('"');
            sb.Append("}\n");
            File.AppendAllText(Path.Combine(dir, Kind + "-events.jsonl"), sb.ToString(), new UTF8Encoding(false));
        }
        catch
        {
            // the log is best-effort; never stop the app over it
        }
    }
}

static class Store
{
    public static List<ProcRow> Procs = new();

    public static bool Load(string file)
    {
        if (string.IsNullOrEmpty(file) || !File.Exists(file)) return false;
        var lines = File.ReadAllLines(file, Encoding.UTF8);
        if (lines.Length < 2) return false;
        var head = lines[0].Split(',');
        foreach (var line in lines.Skip(1))
        {
            if (string.IsNullOrWhiteSpace(line)) continue;
            var f = line.Split(',');
            string G(string n) { int i = Array.IndexOf(head, n); return i >= 0 && i < f.Length ? f[i] : ""; }
            Procs.Add(new ProcRow
            {
                ProcNo = G("proc_no"), Mrn = G("mrn"), PatientName = G("patient_name"), Dob = G("dob"),
                Sex = G("sex"), Procedure = G("procedure"), ProcDate = G("proc_date"),
                Cardiologist = G("cardiologist"), Lvef = G("lvef"), AoPressure = G("ao_pressure"),
                LvEdp = G("lv_edp"), CardiacOutput = G("cardiac_output"), Medications = G("medications"),
                MissingField = G("missing_field"), Signed = G("signed")
            });
        }
        return Procs.Count > 0;
    }

    public static ProcRow? Find(string procNo) =>
        Procs.FirstOrDefault(p => string.Equals(p.ProcNo, procNo.Trim(), StringComparison.OrdinalIgnoreCase));

    // One page, Helvetica, ASCII only: the same small valid PDF the other builds write.
    public static byte[] MakePdf(ProcRow r)
    {
        static string Esc(string s)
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
    public const uint MB_OK = 0, MB_YESNO = 4, MB_ICONERROR = 0x10, MB_ICONWARNING = 0x30, MB_ICONINFORMATION = 0x40;

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    public static extern int MessageBoxW(IntPtr hWnd, string text, string caption, uint type);

    [DllImport("user32.dll")]
    static extern uint GetDpiForWindow(IntPtr hwnd);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)]
    static extern int GetCurrentPackageFullName(ref int length, StringBuilder? name);

    public static bool IsPackaged()
    {
        int len = 0;
        return GetCurrentPackageFullName(ref len, null) != 15700; // APPMODEL_ERROR_NO_PACKAGE
    }

    public static double Scale(IntPtr hwnd)
    {
        uint dpi = GetDpiForWindow(hwnd);
        return dpi == 0 ? 1.0 : dpi / 96.0;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct OPENFILENAME
    {
        public int lStructSize;
        public IntPtr hwndOwner, hInstance;
        public string? lpstrFilter;
        public IntPtr lpstrCustomFilter;
        public int nMaxCustFilter, nFilterIndex;
        public IntPtr lpstrFile;
        public int nMaxFile;
        public IntPtr lpstrFileTitle;
        public int nMaxFileTitle;
        public string? lpstrInitialDir, lpstrTitle;
        public int Flags;
        public short nFileOffset, nFileExtension;
        public string? lpstrDefExt;
        public IntPtr lCustData, lpfnHook, lpTemplateName, pvReserved;
        public int dwReserved, FlagsEx;
    }

    [DllImport("comdlg32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool GetSaveFileNameW(ref OPENFILENAME ofn);

    // The shell's Save As (#32770, the same dialog .NET's SaveFileDialog shows), titled so the
    // runner finds it; it asks "already exists. Replace it?" itself.
    public static string? SaveAs(IntPtr owner, string title, string fileName, string initialDir)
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
    public const string Title = "CardioSys — WinUI";
    public const string SignIn = "CardioSys — Sign in";
    public const string TornTitle = "CardioSys — WinUI tab";
    public const string Caption = "CardioSys";

    public static IntPtr Hwnd(Window w) => WinRT.Interop.WindowNative.GetWindowHandle(w);

    // Size in effective pixels, centred on the window's display.
    public static void Place(Window w, int width, int height)
    {
        double s = Native.Scale(Hwnd(w));
        var size = new SizeInt32((int)(width * s), (int)(height * s));
        w.AppWindow.Resize(size);
        var wa = DisplayArea.GetFromWindowId(w.AppWindow.Id, DisplayAreaFallback.Primary).WorkArea;
        w.AppWindow.Move(new PointInt32(wa.X + (wa.Width - size.Width) / 2, wa.Y + (wa.Height - size.Height) / 2));
    }

    // Native message box (user32 MessageBox, class #32770), logged like the other builds.
    public static string Ask(IntPtr owner, string text, uint type)
    {
        Log.Event("dialog", "text", text, "kind", "messagebox");
        int r = Native.MessageBoxW(owner, text, Caption, type);
        string answer = r == 6 ? "Yes" : r == 7 ? "No" : r == 1 ? "OK" : "Cancel";
        Log.Event("dialog_answer", "text", text, "answer", answer);
        return answer;
    }

    public static void MaybeSessionWarning(IntPtr owner)
    {
        if (Opt.Chaos > 0 && Opt.Rng.NextDouble() < Opt.Chaos)
            Ask(owner, "Session will expire in 5 minutes.", Native.MB_OK | Native.MB_ICONINFORMATION);
    }

    public static TextBlock Label(string text, double size = 14, bool bold = false) =>
        new TextBlock { Text = text, FontSize = size, FontWeight = bold ? Microsoft.UI.Text.FontWeights.SemiBold : Microsoft.UI.Text.FontWeights.Normal,
                        VerticalAlignment = VerticalAlignment.Center };

    public static Brush Res(string key) => (Brush)Application.Current.Resources[key];
}

public sealed class LoginWindow : Window
{
    public event Action? LoggedIn;
    readonly TextBox user = new() { Width = 280 };
    readonly PasswordBox pass = new() { Width = 280 };

    public LoginWindow()
    {
        Title = Ui.SignIn;
        var login = new Button { Content = "Log in", Width = 100, Margin = new Thickness(0, 14, 0, 0),
                                 Style = (Style)Application.Current.Resources["AccentButtonStyle"] };
        login.Click += (s, e) => TryLogin();
        pass.KeyDown += (s, e) => { if (e.Key == Windows.System.VirtualKey.Enter) { e.Handled = true; TryLogin(); } };
        var sp = new StackPanel { Padding = new Thickness(28), Spacing = 6 };
        sp.Children.Add(Ui.Label("CardioSys", 22, true));
        sp.Children.Add(new TextBlock { Text = "Cardiology Information System (synthetic test build)",
                                        Foreground = Ui.Res("TextFillColorSecondaryBrush"), Margin = new Thickness(0, 0, 0, 14) });
        sp.Children.Add(Ui.Label("User ID"));
        sp.Children.Add(user);
        sp.Children.Add(Ui.Label("Password"));
        sp.Children.Add(pass);
        sp.Children.Add(login);
        Content = new Grid { Background = Ui.Res("ApplicationPageBackgroundThemeBrush"), Children = { sp } };
        if (AppWindow.Presenter is OverlappedPresenter p) { p.IsResizable = false; p.IsMaximizable = false; }
        Ui.Place(this, 400, 400);
        sp.Loaded += (s, e) => user.Focus(FocusState.Programmatic);
    }

    void TryLogin()
    {
        string u = user.Text.Trim();
        if (u == "cardio1" && pass.Password == "Test-1234") // synthetic test account
        {
            Log.Event("login_ok", "user", u);
            LoggedIn?.Invoke();
        }
        else
        {
            Log.Event("login_fail", "user", u);
            Ui.Ask(Ui.Hwnd(this), "Wrong user ID or password.", Native.MB_OK | Native.MB_ICONERROR);
            pass.Password = "";
            pass.Focus(FocusState.Programmatic);
        }
    }
}

// A tab dragged out of the record's TabView lands here. Closing the window puts it back.
public sealed class TornWindow : Window
{
    public readonly TabView Tabs = new() { IsAddTabButtonVisible = false };
    readonly List<(TabViewItem item, int at)> held = new();

    public TornWindow(MainWindow owner)
    {
        Title = Ui.TornTitle;
        Content = new Grid { Background = Ui.Res("ApplicationPageBackgroundThemeBrush"), Children = { Tabs } };
        Ui.Place(this, 640, 420);
        Closed += (s, e) =>
        {
            foreach (var (item, at) in held)
            {
                Tabs.TabItems.Remove(item);
                item.Content = null;
                owner.ReturnTab(item, at);
            }
            held.Clear();
        };
    }

    public void Add(TabViewItem item, int at)
    {
        held.Add((item, at));
        item.Content = new TextBlock { Text = "Detached tab: " + item.Header + ". Close this window to put it back.",
                                       Margin = new Thickness(16) };
        Tabs.TabItems.Add(item);
        Tabs.SelectedItem = item;
    }
}

public sealed class MainWindow : Window
{
    static readonly string[] TabNames = { "Summary", "Procedure", "Haemodynamics", "Medications", "Reports" };
    public const string ReportType = "Catheterisation report";

    readonly TextBox procBox = new() { Width = 220 };
    readonly Button searchBtn = new() { Content = "Search", Width = 100 };
    readonly Button openBtn = new() { Content = "Open", Width = 100, IsEnabled = false, Margin = new Thickness(0, 10, 0, 0) };
    readonly ListView results = new() { Height = 220, SelectionMode = ListViewSelectionMode.Single };
    readonly TabView tabs = new() { IsAddTabButtonVisible = false, CanReorderTabs = false, CanTearOutTabs = true,
                                     VerticalAlignment = VerticalAlignment.Top };
    // The tab bodies live here, not in the TabViewItems: TabView keeps showing stale (empty) content
    // when a selection is reverted and re-made, as the Reports warning does.
    readonly ContentControl tabBody = new() { HorizontalContentAlignment = HorizontalAlignment.Stretch,
                                              VerticalContentAlignment = VerticalAlignment.Stretch };
    readonly TextBlock status = new() { Margin = new Thickness(12, 6, 12, 6) };
    readonly TextBlock header = new() { FontSize = 16, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, Margin = new Thickness(0, 0, 0, 10) };
    readonly NavigationView nav = new() { PaneDisplayMode = NavigationViewPaneDisplayMode.Left, IsSettingsVisible = false,
                                         IsBackButtonVisible = NavigationViewBackButtonVisible.Collapsed,
                                         IsPaneToggleButtonVisible = false, OpenPaneLength = 170, AlwaysShowHeader = false };
    readonly NavigationViewItem navHome = new() { Content = "Home", Icon = new SymbolIcon(Symbol.Home) };
    readonly NavigationViewItem navRecord = new() { Content = "Record", Icon = new SymbolIcon(Symbol.Document), IsEnabled = false };
    readonly FrameworkElement homeView, recordView;
    readonly Microsoft.UI.Dispatching.DispatcherQueueTimer searchTimer;
    readonly IntPtr hwnd;
    TornWindow? torn;
    string pendingQuery = "", prevTab = "Summary", reportType = "";
    ProcRow? current;
    bool reverting, dialogOpen;

    public MainWindow()
    {
        Title = Ui.Title;
        hwnd = Ui.Hwnd(this);

        // ---- menu bar: Export PDF lives only here, inside the Actions flyout
        var menu = new MenuBar();
        var file = new MenuBarItem { Title = "File" };
        var exit = new MenuFlyoutItem { Text = "Exit" };
        exit.Click += (s, e) => Close();
        file.Items.Add(exit);
        var actions = new MenuBarItem { Title = "Actions" };
        var export = new MenuFlyoutItem { Text = "Export PDF..." };
        export.Click += (s, e) => TryExport();
        actions.Items.Add(new MenuFlyoutItem { Text = "Print...", IsEnabled = false });
        actions.Items.Add(export);
        actions.Items.Add(new MenuFlyoutSeparator());
        actions.Items.Add(new MenuFlyoutItem { Text = "Sign report", IsEnabled = false });
        menu.Items.Add(file);
        menu.Items.Add(actions);

        homeView = BuildHome();
        recordView = BuildRecord();
        recordView.Visibility = Visibility.Collapsed;
        var body = new Grid { Padding = new Thickness(20, 16, 20, 16) };
        body.Children.Add(homeView);
        body.Children.Add(recordView);

        nav.MenuItems.Add(navHome);
        nav.MenuItems.Add(navRecord);
        nav.SelectedItem = navHome;
        nav.Content = body;
        nav.ItemInvoked += (s, e) => { if (ReferenceEquals(e.InvokedItemContainer, navHome)) HomeClick(); };

        var statusBar = new Border { BorderThickness = new Thickness(0, 1, 0, 0), BorderBrush = Ui.Res("DividerStrokeColorDefaultBrush"), Child = status };
        var root = new Grid { Background = Ui.Res("ApplicationPageBackgroundThemeBrush") };
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        Grid.SetRow(nav, 1);
        Grid.SetRow(statusBar, 2);
        root.Children.Add(menu);
        root.Children.Add(nav);
        root.Children.Add(statusBar);
        Content = root;

        searchTimer = DispatcherQueue.CreateTimer();
        searchTimer.IsRepeating = false;
        searchTimer.Tick += (s, e) => FinishSearch();
        Ui.Place(this, 1100, 720);
        SetStatus("Ready. Enter a procedure number.");
        root.Loaded += (s, e) => procBox.Focus(FocusState.Programmatic);
    }

    static Grid Row(params string[] cells)
    {
        int[] widths = { 130, 100, 170, 210, 100, 150 };
        var g = new Grid { ColumnSpacing = 8 };
        for (int i = 0; i < cells.Length; i++)
        {
            g.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(widths[i]) });
            var t = new TextBlock { Text = cells[i], TextTrimming = TextTrimming.CharacterEllipsis, VerticalAlignment = VerticalAlignment.Center };
            Grid.SetColumn(t, i);
            g.Children.Add(t);
        }
        return g;
    }

    FrameworkElement BuildHome()
    {
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Margin = new Thickness(0, 0, 0, 14) };
        row.Children.Add(Ui.Label("Procedure no."));
        row.Children.Add(procBox);
        row.Children.Add(searchBtn);
        searchBtn.Click += (s, e) => StartSearch();
        procBox.KeyDown += (s, e) => { if (e.Key == Windows.System.VirtualKey.Enter) { e.Handled = true; StartSearch(); } };

        results.SelectionChanged += (s, e) => openBtn.IsEnabled = results.SelectedItem != null;
        results.DoubleTapped += (s, e) => { if (results.SelectedItem != null) OpenRecord(); };
        openBtn.Click += (s, e) => OpenRecord();

        var head = Row("Procedure no.", "MRN", "Patient", "Procedure", "Date", "Cardiologist");
        head.Margin = new Thickness(12, 0, 0, 4);
        foreach (var t in head.Children.OfType<TextBlock>()) t.FontWeight = Microsoft.UI.Text.FontWeights.SemiBold;

        var sp = new StackPanel();
        sp.Children.Add(Ui.Label("Procedure search", 18, true));
        sp.Children.Add(new TextBlock { Text = "Find a catheterisation procedure by its number, e.g. CP-2026-0001.",
                                        Foreground = Ui.Res("TextFillColorSecondaryBrush"), Margin = new Thickness(0, 4, 0, 14) });
        sp.Children.Add(row);
        sp.Children.Add(head);
        sp.Children.Add(new Border { BorderThickness = new Thickness(1), BorderBrush = Ui.Res("CardStrokeColorDefaultBrush"), Child = results });
        sp.Children.Add(openBtn);
        return sp;
    }

    FrameworkElement BuildRecord()
    {
        foreach (var n in TabNames)
            tabs.TabItems.Add(new TabViewItem { Header = n, IsClosable = false });
        tabs.SelectionChanged += TabsChanged;
        // Tear-out: WinUI asks for a new window, then hands over the dragged tab.
        tabs.TabTearOutWindowRequested += (s, e) =>
        {
            torn = new TornWindow(this);
            e.NewWindowId = torn.AppWindow.Id;
        };
        tabs.TabTearOutRequested += (s, e) =>
        {
            if (torn == null) return;
            foreach (var it in e.Items.ToList())
            {
                if (it is not TabViewItem tvi) continue;
                int at = tabs.TabItems.IndexOf(tvi);
                tabs.TabItems.Remove(tvi);
                torn.Add(tvi, at);
                Log.Event("tab_torn_out", "proc_no", current?.ProcNo ?? "", "tab", (string)tvi.Header);
            }
            torn.Activate();
        };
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

    public void ReturnTab(TabViewItem item, int at)
    {
        tabs.TabItems.Insert(Math.Max(0, Math.Min(at, tabs.TabItems.Count)), item);
        Log.Event("tab_returned", "tab", (string)item.Header);
    }

    void SetStatus(string s) => status.Text = s;

    void StartSearch()
    {
        string q = procBox.Text.Trim();
        if (q.Length == 0 || dialogOpen) return;
        pendingQuery = q;
        Log.Event("search", "proc_no", q);
        results.Items.Clear();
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
            await Dialog("No match", "No procedure found for " + pendingQuery + ".", "OK", null);
            procBox.Focus(FocusState.Programmatic);
            return;
        }
        results.Items.Add(new ListViewItem { Tag = r, Content = Row(r.ProcNo, r.Mrn, r.PatientName, r.Procedure, r.ProcDate, r.Cardiologist) });
        SetStatus("1 procedure found. Select it, then Open.");
    }

    // A ContentDialog: drawn inside the window, blocking it, with no window of its own.
    async Task<string> Dialog(string title, string text, string primary, string? secondary)
    {
        Log.Event("dialog", "text", text, "kind", "contentdialog");
        var d = new ContentDialog { Title = title, Content = text, XamlRoot = Content.XamlRoot };
        if (secondary == null) { d.CloseButtonText = primary; d.DefaultButton = ContentDialogButton.Close; }
        else { d.PrimaryButtonText = primary; d.CloseButtonText = secondary; d.DefaultButton = ContentDialogButton.Primary; }
        dialogOpen = true;
        ContentDialogResult res;
        try { res = await d.ShowAsync(); }
        finally { dialogOpen = false; }
        string answer = secondary == null ? primary : res == ContentDialogResult.Primary ? primary : secondary;
        Log.Event("dialog_answer", "text", text, "answer", answer);
        return answer;
    }

    void OpenRecord()
    {
        if (results.SelectedItem is not ListViewItem { Tag: ProcRow r }) return;
        current = r;
        reportType = "";
        Log.Event("open", "proc_no", r.ProcNo);
        header.Text = $"{r.PatientName}   MRN {r.Mrn}   DOB {r.Dob}   {r.Sex}   •   {r.ProcNo}";
        SelectQuietly("Summary");
        prevTab = "Summary";
        ShowTab("Summary");
        homeView.Visibility = Visibility.Collapsed;
        recordView.Visibility = Visibility.Visible;
        navRecord.IsEnabled = true;
        nav.SelectedItem = navRecord;
        SetStatus("Record open: " + r.ProcNo);
    }

    TabViewItem? Tab(string name)
    {
        foreach (var o in tabs.TabItems)
            if (o is TabViewItem t && (string)t.Header == name) return t;
        if (torn != null)
            foreach (var o in torn.Tabs.TabItems)
                if (o is TabViewItem t && (string)t.Header == name) return t;
        return null;
    }

    string CurrentTab() => tabs.SelectedItem is TabViewItem t ? (string)t.Header : "";

    void SelectQuietly(string name)
    {
        var t = Tab(name);
        if (t == null || !tabs.TabItems.Contains(t)) return;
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
        if (await Dialog("Incomplete record", "Record not filled: " + missing + " is missing. Continue anyway?", "Yes", "No") == "Yes")
            DispatcherQueue.TryEnqueue(() => EnterTab(t));
    }

    void EnterTab(string t)
    {
        if (current == null) return;
        SelectQuietly(t);
        Ui.MaybeSessionWarning(hwnd);
        prevTab = t;
        Log.Event("tab", "proc_no", current.ProcNo, "tab", t);
        ShowTab(t);
    }

    void ShowTab(string t)
    {
        var r = current;
        if (r == null) return;
        var sp = new StackPanel { Padding = new Thickness(14), Spacing = 6 };
        void Line(string k, string v)
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal };
            row.Children.Add(new TextBlock { Text = k, Width = 190, Foreground = Ui.Res("TextFillColorSecondaryBrush") });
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
                sp.Children.Add(Ui.Label("Documents", 15, true));
                var list = new ListView { Height = 130, SelectionMode = ListViewSelectionMode.Single };
                list.Items.Add(r.ProcNo + "_cath_report.pdf  (" + (r.Signed == "Y" ? "signed" : "draft") + ")");
                list.Items.Add("Consent form (scanned)");
                list.Items.Add("Discharge letter (pending)");
                list.SelectedIndex = 0;
                sp.Children.Add(list);
                var kind = new ComboBox { Header = "Report type", PlaceholderText = "Choose a report type", Width = 280 };
                foreach (var k in new[] { "Summary letter", ReportType, "Discharge summary" }) kind.Items.Add(k);
                kind.SelectionChanged += (s, e) =>
                {
                    reportType = kind.SelectedItem as string ?? "";
                    Log.Event("report_type", "proc_no", r.ProcNo, "state", reportType);
                    SetStatus("Report type: " + reportType);
                };
                sp.Children.Add(kind);
                sp.Children.Add(new TextBlock { Text = "Choose " + ReportType + ", then use Actions › Export PDF... to save it.",
                                                Foreground = Ui.Res("TextFillColorSecondaryBrush"), Margin = new Thickness(0, 6, 0, 0) });
                break;
        }
        tabBody.Content = new ScrollViewer { Content = sp };
    }

    async void TryExport()
    {
        if (current == null || CurrentTab() != "Reports")
        {
            SetStatus("Open a record's Reports tab to export.");
            return;
        }
        if (reportType != ReportType)
        {
            Log.Event("export_refused", "proc_no", current.ProcNo, "state", reportType);
            SetStatus("Choose the report type " + ReportType + " first.");
            return;
        }
        var r = current;
        if (r.Signed != "Y" && await Dialog("Unsigned report", "Unsigned report. Export a draft copy?", "Yes", "No") != "Yes")
            return;
        Ui.MaybeSessionWarning(hwnd);
        string? path = Native.SaveAs(hwnd, "Save report as", r.ProcNo + "_cath_report.pdf",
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
            Ui.Ask(hwnd, "Could not write " + path + ".", Native.MB_OK | Native.MB_ICONERROR);
        }
    }

    void HomeClick()
    {
        if (current == null || dialogOpen) return;
        Log.Event("home");
        current = null;
        procBox.Text = "";
        results.Items.Clear();
        openBtn.IsEnabled = false;
        recordView.Visibility = Visibility.Collapsed;
        homeView.Visibility = Visibility.Visible;
        navRecord.IsEnabled = false;
        nav.SelectedItem = navHome;
        SetStatus("Ready. Enter a procedure number.");
        procBox.Focus(FocusState.Programmatic);
    }
}
