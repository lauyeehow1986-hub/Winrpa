// CardioSys — UWP build of the synthetic cardiology-information-system test target.
// Same workflow, data and event log as the other builds (see ../../DESIGN.md), written the way a
// typical UWP app on modern .NET is, which gives winrpa these problems:
//   - It runs in an AppContainer under ApplicationFrameHost: the visible top-level window
//     (ApplicationFrameWindow) belongs to ApplicationFrameHost.exe, and the app's own
//     Windows.UI.Core.CoreWindow sits inside it. The PID of the window found by title is not the
//     app's PID.
//   - It is launched by AUMID through the shell, so there is no child process and no command
//     line: switches come from options.txt in the package's LocalState folder, and the event log
//     is written there too (%LOCALAPPDATA%\Packages\<PackageFamilyName>\LocalState).
//   - Minimised, the app is suspended by the system (it logs "suspend" and "resume").
//   - Save As is a FileSavePicker: the dialog belongs to another process (the picker host), and
//     the app writes the PDF through the StorageFile the picker hands back.
//   - The session warning is a MessageDialog; "Record not filled", "Unsigned report" and
//     "No procedure found" are ContentDialogs. Both are drawn inside the app's window.
//   - Export PDF is only on the Actions menu of a MenuBar, and needs the Reports tab's
//     "Report type" ComboBox set to "Catheterisation report".
//   - The record's tabs are a Pivot; Home is a NavigationViewItem; results are a ListView whose
//     items have no names of their own.
// All data is synthetic. This is a test target, not medical software.

using System.Diagnostics;
using System.Globalization;
using System.Text;
using Windows.ApplicationModel;
using Windows.Foundation;
using Windows.Storage;
using Windows.Storage.Pickers;
using Windows.UI;
using Windows.UI.Core;
using Windows.UI.Popups;
using Windows.UI.Text;
using Windows.UI.ViewManagement;
using Windows.UI.Xaml;
using Windows.UI.Xaml.Controls;
using Windows.UI.Xaml.Media;

namespace CardioSysUwp;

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
    public static bool Fast;
    public static string Data = "", OptionsFrom = "none";
    public static Random Rng = new Random();
    static readonly Stopwatch Clock = Stopwatch.StartNew();

    // An AUMID launch has no command line, and the app cannot read %TEMP%\cardiosys: the runner
    // writes the switches to LocalState\options.txt before it starts the app.
    public static void Load()
    {
        Data = Path.Combine(Package.Current.InstalledLocation.Path, "data", "procedures.csv");
        string f = Path.Combine(ApplicationData.Current.LocalFolder.Path, "options.txt");
        string[] args = Array.Empty<string>();
        try
        {
            if (File.Exists(f))
            {
                args = File.ReadAllText(f).Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries);
                OptionsFrom = "file";
            }
        }
        catch { OptionsFrom = "unreadable"; }
        for (int i = 0; i < args.Length; i++)
        {
            string a = args[i];
            if (a == "--chaos" && i + 1 < args.Length)
                double.TryParse(args[++i], NumberStyles.Float, CultureInfo.InvariantCulture, out Chaos);
            else if (a == "--seed" && i + 1 < args.Length)
                int.TryParse(args[++i], out Seed);
            else if (a == "--fast")
                Fast = true;
        }
        Chaos = Math.Max(0, Math.Min(1, Chaos));
        Rng = new Random(Seed);
    }

    public static string SinceStart() => Clock.ElapsedMilliseconds.ToString(CultureInfo.InvariantCulture);
}

static class Log
{
    const string Kind = "uwp";
    static string? file;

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
            file ??= Path.Combine(ApplicationData.Current.LocalFolder.Path, Kind + "-events.jsonl");
            var sb = new StringBuilder();
            sb.Append("{\"ts\":\"").Append(DateTime.UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture))
              .Append("\",\"app\":\"").Append(Kind).Append("\",\"event\":\"").Append(Esc(ev)).Append('"');
            for (int i = 0; i + 1 < kv.Length; i += 2)
                sb.Append(",\"").Append(Esc(kv[i])).Append("\":\"").Append(Esc(kv[i + 1])).Append('"');
            sb.Append("}\n");
            File.AppendAllText(file, sb.ToString(), new UTF8Encoding(false));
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

static class Ui
{
    // The view title. The frame window shows it together with the package's DisplayName
    // ("CardioSys"); the runner matches the frame by a pattern, not the exact title.
    public const string Title = "CardioSys — UWP";
    public const string SignIn = "CardioSys — Sign in";
    public static readonly Brush Secondary = new SolidColorBrush(Color.FromArgb(255, 96, 96, 96));
    public static readonly Brush Divider = new SolidColorBrush(Color.FromArgb(255, 210, 210, 210));
    static bool asking;

    public static void SetTitle(string t) => ApplicationView.GetForCurrentView().Title = t;

    public static void Resize(double w, double h)
    {
        var v = ApplicationView.GetForCurrentView();
        v.SetPreferredMinSize(new Size(320, 320));
        v.TryResizeView(new Size(w, h));
    }

    // MessageDialog: the system's own dialog, drawn over the app's window.
    public static async Task<string> Ask(string text, params string[] buttons)
    {
        Log.Event("dialog", "text", text, "kind", "messagedialog");
        var d = new MessageDialog(text, "CardioSys");
        foreach (var b in buttons) d.Commands.Add(new UICommand(b));
        d.DefaultCommandIndex = 0;
        d.CancelCommandIndex = (uint)(buttons.Length - 1);
        string answer;
        asking = true;
        try { answer = (await d.ShowAsync())?.Label ?? buttons[^1]; }
        finally { asking = false; }
        Log.Event("dialog_answer", "text", text, "answer", answer);
        return answer;
    }

    public static bool Asking => asking;

    public static async Task MaybeSessionWarning()
    {
        if (Opt.Chaos > 0 && Opt.Rng.NextDouble() < Opt.Chaos)
            await Ask("Session will expire in 5 minutes.", "OK");
    }

    public static TextBlock Label(string text, double size = 14, bool bold = false) =>
        new TextBlock { Text = text, FontSize = size, FontWeight = bold ? FontWeights.SemiBold : FontWeights.Normal,
                        VerticalAlignment = VerticalAlignment.Center };
}

public sealed class SignInPage : Page
{
    readonly TextBox user = new() { Width = 280 };
    readonly PasswordBox pass = new() { Width = 280 };

    public SignInPage()
    {
        Ui.SetTitle(Ui.SignIn);
        var login = new Button { Content = "Log in", Width = 100, Margin = new Thickness(0, 14, 0, 0) };
        login.Click += (s, e) => TryLogin();
        pass.KeyDown += (s, e) => { if (e.Key == Windows.System.VirtualKey.Enter) { e.Handled = true; TryLogin(); } };
        var sp = new StackPanel { Padding = new Thickness(28), Spacing = 6 };
        sp.Children.Add(Ui.Label("CardioSys", 22, true));
        sp.Children.Add(new TextBlock { Text = "Cardiology Information System (synthetic test build)",
                                        Foreground = Ui.Secondary, Margin = new Thickness(0, 0, 0, 14), TextWrapping = TextWrapping.Wrap });
        sp.Children.Add(Ui.Label("User ID"));
        sp.Children.Add(user);
        sp.Children.Add(Ui.Label("Password"));
        sp.Children.Add(pass);
        sp.Children.Add(login);
        Content = sp;
        Loaded += (s, e) => user.Focus(FocusState.Programmatic);
    }

    async void TryLogin()
    {
        string u = user.Text.Trim();
        if (u == "cardio1" && pass.Password == "Test-1234") // synthetic test account
        {
            Log.Event("login_ok", "user", u);
            Window.Current.Content = new MainPage();
            Ui.Resize(1100, 720);
            Log.Event("window_shown", "ms", Opt.SinceStart());
        }
        else
        {
            Log.Event("login_fail", "user", u);
            await Ui.Ask("Wrong user ID or password.", "OK");
            pass.Password = "";
            pass.Focus(FocusState.Programmatic);
        }
    }
}

public sealed class MainPage : Page
{
    static readonly string[] TabNames = { "Summary", "Procedure", "Haemodynamics", "Medications", "Reports" };
    public const string ReportType = "Catheterisation report";

    readonly TextBox procBox = new() { Width = 220 };
    readonly Button searchBtn = new() { Content = "Search", Width = 100 };
    readonly Button openBtn = new() { Content = "Open", Width = 100, IsEnabled = false, Margin = new Thickness(0, 10, 0, 0) };
    readonly ListView results = new() { Height = 220, SelectionMode = ListViewSelectionMode.Single };
    // The tabs are a Pivot with empty items; the tab bodies live in tabBody below it, so a
    // reverted and re-made selection (the Reports warning) never shows stale content.
    readonly Pivot tabs = new() { VerticalAlignment = VerticalAlignment.Top };
    readonly ContentControl tabBody = new() { HorizontalContentAlignment = HorizontalAlignment.Stretch,
                                              VerticalContentAlignment = VerticalAlignment.Stretch };
    readonly TextBlock status = new() { Margin = new Thickness(12, 6, 12, 6) };
    readonly TextBlock header = new() { FontSize = 16, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 0, 0, 6) };
    readonly NavigationView nav = new() { PaneDisplayMode = NavigationViewPaneDisplayMode.Left, IsSettingsVisible = false,
                                         IsBackButtonVisible = NavigationViewBackButtonVisible.Collapsed,
                                         IsPaneToggleButtonVisible = false, OpenPaneLength = 170, AlwaysShowHeader = false };
    readonly NavigationViewItem navHome = new() { Content = "Home", Icon = new SymbolIcon(Symbol.Home) };
    readonly NavigationViewItem navRecord = new() { Content = "Record", Icon = new SymbolIcon(Symbol.Document), IsEnabled = false };
    readonly FrameworkElement homeView, recordView;
    readonly DispatcherTimer searchTimer = new();
    string pendingQuery = "", prevTab = "Summary", reportType = "";
    ProcRow? current;
    bool reverting, dialogOpen;

    public MainPage()
    {
        Ui.SetTitle(Ui.Title);

        // ---- menu bar: Export PDF lives only here, inside the Actions flyout
        var menu = new MenuBar();
        var file = new MenuBarItem { Title = "File" };
        var exit = new MenuFlyoutItem { Text = "Exit" };
        exit.Click += (s, e) => { Log.Event("exit"); Application.Current.Exit(); };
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

        var statusBar = new Border { BorderThickness = new Thickness(0, 1, 0, 0), BorderBrush = Ui.Divider, Child = status };
        var root = new Grid();
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        root.RowDefinitions.Add(new RowDefinition { Height = new GridLength(1, GridUnitType.Star) });
        root.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });
        Grid.SetRow(nav, 1);
        Grid.SetRow(statusBar, 2);
        root.Children.Add(menu);
        root.Children.Add(nav);
        root.Children.Add(statusBar);
        Content = root;

        searchTimer.Tick += (s, e) => FinishSearch();
        SetStatus("Ready. Enter a procedure number.");
        Loaded += (s, e) => procBox.Focus(FocusState.Programmatic);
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
        foreach (var t in head.Children.OfType<TextBlock>()) t.FontWeight = FontWeights.SemiBold;

        var sp = new StackPanel();
        sp.Children.Add(Ui.Label("Procedure search", 18, true));
        sp.Children.Add(new TextBlock { Text = "Find a catheterisation procedure by its number, e.g. CP-2026-0001.",
                                        Foreground = Ui.Secondary, Margin = new Thickness(0, 4, 0, 14) });
        sp.Children.Add(row);
        sp.Children.Add(head);
        sp.Children.Add(new Border { BorderThickness = new Thickness(1), BorderBrush = Ui.Divider, Child = results });
        sp.Children.Add(openBtn);
        return sp;
    }

    FrameworkElement BuildRecord()
    {
        foreach (var n in TabNames)
            tabs.Items.Add(new PivotItem { Header = n });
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
        if (q.Length == 0 || dialogOpen || Ui.Asking) return;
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
        var d = new ContentDialog { Title = title, Content = text };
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

    string CurrentTab() => tabs.SelectedItem is PivotItem p ? (string)p.Header : "";

    void SelectQuietly(string name)
    {
        var t = tabs.Items.OfType<PivotItem>().FirstOrDefault(p => (string)p.Header == name);
        if (t == null) return;
        reverting = true;
        try { tabs.SelectedItem = t; } finally { reverting = false; }
    }

    void Later(Action a) => _ = Dispatcher.RunAsync(CoreDispatcherPriority.Normal, () => a());

    void TabsChanged(object sender, SelectionChangedEventArgs e)
    {
        if (reverting || current == null) return;
        string t = CurrentTab(), from = prevTab;
        if (t.Length == 0 || t == from) return;
        if (t == "Reports" && from == "Medications" && !string.IsNullOrEmpty(current.MissingField))
        {
            // Hold the tab change until the user answers the in-window warning.
            Later(() => SelectQuietly(from));
            Warn(t, current.MissingField);
            return;
        }
        EnterTab(t);
    }

    async void Warn(string t, string missing)
    {
        if (await Dialog("Incomplete record", "Record not filled: " + missing + " is missing. Continue anyway?", "Yes", "No") == "Yes")
            Later(() => EnterTab(t));
    }

    async void EnterTab(string t)
    {
        if (current == null) return;
        SelectQuietly(t);
        prevTab = t;
        await Ui.MaybeSessionWarning();
        if (current == null) return;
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
            row.Children.Add(new TextBlock { Text = k, Width = 190, Foreground = Ui.Secondary });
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
                                                Foreground = Ui.Secondary, Margin = new Thickness(0, 6, 0, 0) });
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
        await Ui.MaybeSessionWarning();
        // The picker runs in another process; it asks "already exists. Replace it?" itself.
        var picker = new FileSavePicker { SuggestedStartLocation = PickerLocationId.DocumentsLibrary,
                                          SuggestedFileName = r.ProcNo + "_cath_report" };
        picker.FileTypeChoices.Add("PDF document", new List<string> { ".pdf" });
        Log.Event("save_dialog", "proc_no", r.ProcNo);
        StorageFile? file;
        try { file = await picker.PickSaveFileAsync(); }
        catch (Exception ex)
        {
            Log.Event("save_error", "proc_no", r.ProcNo, "text", ex.Message);
            await Ui.Ask("Could not open Save As: " + ex.Message, "OK");
            return;
        }
        if (file == null)
        {
            Log.Event("save_cancel", "proc_no", r.ProcNo);
            return;
        }
        try
        {
            var pdf = Store.MakePdf(r);
            await FileIO.WriteBytesAsync(file, pdf);
            Log.Event("saved", "proc_no", r.ProcNo, "path", file.Path, "bytes", pdf.Length.ToString(CultureInfo.InvariantCulture));
            SetStatus("Saved " + file.Path);
        }
        catch (Exception)
        {
            await Ui.Ask("Could not write " + file.Path + ".", "OK");
        }
    }

    void HomeClick()
    {
        if (current == null || dialogOpen || Ui.Asking) return;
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
