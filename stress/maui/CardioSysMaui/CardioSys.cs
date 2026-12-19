// CardioSys — .NET MAUI build (Windows head only, unpackaged) of the synthetic
// cardiology-information-system test target. Same workflow, data and event log as the WPF,
// WinUI, Uno and Avalonia builds (see ../../DESIGN.md); the shared core is ../shared/CardioCore.cs.
// MAUI on Windows is WinUI 3 underneath, but every control goes through a MAUI handler, so what
// UI Automation sees is what those handlers pass on:
//   - Sign-in and the main screen are the same window: Window.Title changes, the HWND does not.
//   - Every prompt is DisplayAlertAsync, which MAUI shows as a WinUI ContentDialog inside the
//     window ("Wrong user ID", "No procedure found", "Record not filled", "Unsigned report",
//     "Session will expire").
//   - The record is a TabbedPage pushed on a NavigationPage (WinUI NavigationView, tabs on top).
//   - Home is an icon-only ToolbarItem; Export PDF... is a secondary ToolbarItem, so it lives in
//     the command bar's "More" overflow menu.
//   - AutomationId is set on controls, and also on a Border, a layout and the tab pages, to see
//     which of them MAUI passes on to UIA (--no-ids drops them all).
//   - --rows N: the results CollectionView holds N rows, virtualised; Search reports "Found at
//     row N." but neither selects nor scrolls, as in the WPF 20k build.
// Save As is the shell's dialog (#32770). All data is synthetic. This is a test target, not
// medical software.

#nullable disable

using System.Collections.ObjectModel;
using System.Globalization;
using CardioSys.Core;

namespace CardioSysMaui;

static class Ui
{
    public const string Title = "CardioSys — MAUI";
    public const string SignIn = "CardioSys — Sign in";

    // AutomationId, unless --no-ids. MAUI only takes it before the handler is created.
    public static T Id<T>(this T e, string id) where T : Element
    {
        if (!Opt.NoIds) e.AutomationId = id;
        return e;
    }

    public static Label Text(string text, double size = 14, bool bold = false, Color color = null) =>
        new Label { Text = text, FontSize = size, FontAttributes = bold ? FontAttributes.Bold : FontAttributes.None,
                    TextColor = color ?? Colors.Black, VerticalOptions = LayoutOptions.Center };

    public static readonly Color Gray = Color.FromRgb(96, 96, 96);

    public static bool DialogOpen;

    // DisplayAlertAsync: on Windows a ContentDialog drawn inside the window. With two buttons the
    // first is the accept button.
    public static async Task<string> Alert(Page page, string title, string text, string accept, string cancel = null)
    {
        Log.Event("dialog", "text", text, "kind", "contentdialog");
        DialogOpen = true;
        string answer;
        try
        {
            if (cancel == null)
            {
                await page.DisplayAlertAsync(title, text, accept);
                answer = accept;
            }
            else
            {
                answer = await page.DisplayAlertAsync(title, text, accept, cancel) ? accept : cancel;
            }
        }
        finally
        {
            DialogOpen = false;
        }
        Log.Event("dialog_answer", "text", text, "answer", answer);
        return answer;
    }

    public static async Task MaybeSessionWarning(Page page)
    {
        if (Opt.Chaos > 0 && Opt.Rng.NextDouble() < Opt.Chaos)
            await Alert(page, "Session", "Session will expire in 5 minutes.", "OK");
    }
}

// One status line, shown at the foot of whichever page is in front.
static class Status
{
    static string text = "Ready. Enter a procedure number.";
    public static event Action Changed;
    public static string Text => text;

    public static void Set(string s)
    {
        text = s;
        Changed?.Invoke();
    }

    public static View Bar()
    {
        var l = new Label { Text = text, Margin = new Thickness(12, 6), TextColor = Colors.Black }.Id("StatusText");
        Changed += () => l.Text = text;
        return new Border { StrokeThickness = 0, BackgroundColor = Color.FromRgb(238, 238, 238), Content = l };
    }
}

public class LoginPage : ContentPage
{
    readonly Entry user = new Entry { WidthRequest = 280, TextColor = Colors.Black }.Id("UserId");
    readonly Entry pass = new Entry { WidthRequest = 280, IsPassword = true, TextColor = Colors.Black }.Id("Password");

    public LoginPage()
    {
        BackgroundColor = Colors.White;
        var login = new Button { Text = "Log in", WidthRequest = 100, HorizontalOptions = LayoutOptions.Start,
                                 Margin = new Thickness(0, 14, 0, 0) }.Id("LoginButton");
        login.Clicked += (s, e) => TryLogin();
        pass.Completed += (s, e) => TryLogin();
        Content = new VerticalStackLayout
        {
            Padding = new Thickness(28), Spacing = 6, WidthRequest = 340,
            HorizontalOptions = LayoutOptions.Center, VerticalOptions = LayoutOptions.Center,
            Children =
            {
                Ui.Text("CardioSys", 22, true),
                new Label { Text = "Cardiology Information System (synthetic test build)", TextColor = Ui.Gray,
                            Margin = new Thickness(0, 0, 0, 14) },
                Ui.Text("User ID"), user, Ui.Text("Password"), pass, login
            }
        }.Id("LoginPanel");
    }

    protected override async void OnAppearing()
    {
        base.OnAppearing();
        if (Store.Procs.Count == 0)
        {
            await Ui.Alert(this, "CardioSys", "Could not load the procedure list (data/procedures.csv).", "OK");
            Application.Current.Quit();
            return;
        }
        user.Focus();
    }

    async void TryLogin()
    {
        if (Ui.DialogOpen) return;
        string u = (user.Text ?? "").Trim();
        if (u == "cardio1" && pass.Text == "Test-1234") // synthetic test account
        {
            Log.Event("login_ok", "user", u);
            var w = Window;
            w.Title = Ui.Title;
            w.Page = new NavigationPage(new HomePage()) { BarBackgroundColor = Color.FromRgb(245, 245, 245), BarTextColor = Colors.Black };
            return;
        }
        Log.Event("login_fail", "user", u);
        await Ui.Alert(this, "Sign in", "Wrong user ID or password.", "OK");
        pass.Text = "";
        pass.Focus();
    }
}

public class HomePage : ContentPage
{
    readonly Entry procBox = new Entry { WidthRequest = 220, TextColor = Colors.Black, Placeholder = "CP-2026-0001" }.Id("ProcNoBox");
    readonly Button searchBtn = new Button { Text = "Search", WidthRequest = 100 }.Id("SearchButton");
    readonly Button openBtn = new Button { Text = "Open", WidthRequest = 100, IsEnabled = false, HorizontalOptions = LayoutOptions.Start,
                                           Margin = new Thickness(0, 10, 0, 0) }.Id("OpenButton");
    readonly CollectionView results = new CollectionView { SelectionMode = SelectionMode.Single }.Id("ResultsList");
    readonly ObservableCollection<ProcRow> found = new ObservableCollection<ProcRow>();
    IDispatcherTimer searchTimer;
    string pendingQuery = "";

    public HomePage()
    {
        Title = Opt.Rows > 0 ? "Worklist" : "Procedure search";
        BackgroundColor = Colors.White;
        searchBtn.Clicked += (s, e) => StartSearch();
        procBox.Completed += (s, e) => StartSearch();
        openBtn.Clicked += (s, e) => OpenRecord();

        results.HeightRequest = Opt.Rows > 0 ? 360 : 220;
        results.ItemsSource = Opt.Rows > 0 ? Store.Worklist : found;
        results.ItemTemplate = new DataTemplate(() =>
        {
            var l = new Label { FontFamily = "Consolas", Padding = new Thickness(8, 4), TextColor = Colors.Black };
            l.SetBinding(Label.TextProperty, nameof(ProcRow.Line));
            return l;
        });
        results.SelectionChanged += (s, e) =>
        {
            openBtn.IsEnabled = results.SelectedItem != null;
            if (Opt.Rows > 0 && results.SelectedItem is ProcRow r) Status.Set("Selected " + r.ProcNo + ".");
        };

        var head = new Label
        {
            FontFamily = "Consolas", FontAttributes = FontAttributes.Bold, TextColor = Colors.Black, Margin = new Thickness(8, 0, 0, 4),
            Text = new ProcRow { ProcNo = "Procedure no.", Mrn = "MRN", PatientName = "Patient", Procedure = "Procedure",
                                 ProcDate = "Date", Cardiologist = "Cardiologist" }.ToString()
        };
        var row = new HorizontalStackLayout { Spacing = 8, Margin = new Thickness(0, 0, 0, 14),
                                              Children = { Ui.Text("Procedure no."), procBox, searchBtn } }.Id("SearchRow");
        var body = new VerticalStackLayout
        {
            Padding = new Thickness(20, 12),
            Children =
            {
                new Label { Text = Opt.Rows > 0 ? "All procedures. Search gives a procedure's row number."
                                                : "Find a catheterisation procedure by its number, e.g. CP-2026-0001.",
                            TextColor = Ui.Gray, Margin = new Thickness(0, 0, 0, 14) },
                row, head,
                new Border { Stroke = Ui.Gray, StrokeThickness = 1, Content = results }.Id("ResultsFrame"),
                openBtn
            }
        };
        var grid = new Grid { RowDefinitions = { new RowDefinition(GridLength.Star), new RowDefinition(GridLength.Auto) } };
        grid.Add(body, 0, 0);
        grid.Add(Status.Bar(), 0, 1);
        Content = grid;
        Status.Set("Ready. Enter a procedure number.");
    }

    protected override void OnAppearing()
    {
        base.OnAppearing();
        procBox.Focus();
    }

    public void Reset()
    {
        procBox.Text = "";
        if (Opt.Rows > 0) results.SelectedItem = null; else found.Clear();
        openBtn.IsEnabled = false;
        Status.Set("Ready. Enter a procedure number.");
    }

    void StartSearch()
    {
        string q = (procBox.Text ?? "").Trim();
        if (q.Length == 0 || Ui.DialogOpen) return;
        pendingQuery = q;
        Log.Event("search", "proc_no", q);
        if (Opt.Rows > 0) results.SelectedItem = null; else found.Clear();
        openBtn.IsEnabled = false;
        searchBtn.IsEnabled = false;
        Status.Set("Searching...");
        searchTimer ??= Dispatcher.CreateTimer();
        searchTimer.IsRepeating = false;
        searchTimer.Interval = TimeSpan.FromMilliseconds(Opt.Fast ? 50 : 300 + Opt.Rng.NextDouble() * 900);
        searchTimer.Tick -= OnSearchTick;
        searchTimer.Tick += OnSearchTick;
        searchTimer.Start();
    }

    void OnSearchTick(object s, EventArgs e) => FinishSearch();

    async void FinishSearch()
    {
        searchTimer.Stop();
        searchBtn.IsEnabled = true;
        var r = Store.Find(pendingQuery);
        if (r == null)
        {
            Status.Set("No match.");
            await Ui.Alert(this, "No match", "No procedure found for " + pendingQuery + ".", "OK");
            procBox.Focus();
            return;
        }
        if (Opt.Rows > 0)
        {
            int at = Store.Worklist.IndexOf(r) + 1;
            Status.Set("Found at row " + at.ToString(CultureInfo.InvariantCulture) + ". Select it, then Open.");
            return;
        }
        found.Add(r);
        Status.Set("1 procedure found. Select it, then Open.");
    }

    async void OpenRecord()
    {
        if (results.SelectedItem is not ProcRow r || Ui.DialogOpen) return;
        Log.Event("open", "proc_no", r.ProcNo);
        await Navigation.PushAsync(new RecordPage(r, this), false);
        Status.Set("Record open: " + r.ProcNo);
    }
}

public class RecordPage : TabbedPage
{
    static readonly string[] TabNames = { "Summary", "Procedure", "Haemodynamics", "Medications", "Reports" };
    readonly ProcRow r;
    readonly HomePage home;
    string prevTab = "Summary";
    bool reverting, closed;

    public RecordPage(ProcRow r, HomePage home)
    {
        this.r = r;
        this.home = home;
        Title = "Record " + r.ProcNo;
        BackgroundColor = Colors.White;
        BarBackgroundColor = Colors.White;
        BarTextColor = Colors.Black;
        SelectedTabColor = Color.FromRgb(0, 95, 184);
        UnselectedTabColor = Colors.Black;
        foreach (var t in TabNames) Children.Add(BuildTab(t));

        // Icon-only Home, and Export PDF... in the overflow menu.
        var homeItem = new ToolbarItem { IconImageSource = new FontImageSource { Glyph = "", FontFamily = "Segoe MDL2 Assets", Color = Colors.Black, Size = 16 },
                                         Order = ToolbarItemOrder.Primary }.Id("HomeButton");
        homeItem.Clicked += (s, e) => GoHome();
        var export = new ToolbarItem { Text = "Export PDF...", Order = ToolbarItemOrder.Secondary }.Id("ExportPdf");
        export.Clicked += (s, e) => TryExport();
        ToolbarItems.Add(homeItem);
        ToolbarItems.Add(new ToolbarItem { Text = "Print...", Order = ToolbarItemOrder.Secondary, IsEnabled = false });
        ToolbarItems.Add(export);
        ToolbarItems.Add(new ToolbarItem { Text = "Sign report", Order = ToolbarItemOrder.Secondary, IsEnabled = false });

        CurrentPageChanged += TabChanged;
    }

    ContentPage Tab(string name) => Children.OfType<ContentPage>().FirstOrDefault(p => p.Title == name);

    ContentPage BuildTab(string t)
    {
        var sp = new VerticalStackLayout { Padding = new Thickness(14), Spacing = 6 };
        void Line(string k, string v) =>
            sp.Children.Add(new HorizontalStackLayout { Children = { new Label { Text = k, WidthRequest = 190, TextColor = Ui.Gray },
                                                                     new Label { Text = string.IsNullOrEmpty(v) ? "—" : v, TextColor = Colors.Black } } });
        sp.Children.Add(new Label { Text = $"{r.PatientName}   MRN {r.Mrn}   DOB {r.Dob}   {r.Sex}   •   {r.ProcNo}", FontSize = 16,
                                    FontAttributes = FontAttributes.Bold, TextColor = Colors.Black, Margin = new Thickness(0, 0, 0, 10) });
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
                Line("Allergy status", r.MissingField == "Allergy status" ? "" : "No known drug allergies");
                break;
            default:
                sp.Children.Add(Ui.Text("Documents", 15, true));
                foreach (var d in new[] { r.ProcNo + "_cath_report.pdf  (" + (r.Signed == "Y" ? "signed" : "draft") + ")",
                                          "Consent form (scanned)", "Discharge letter (pending)" })
                    sp.Children.Add(new Label { Text = d, TextColor = Colors.Black, Margin = new Thickness(8, 2) });
                sp.Children.Add(new Label { Text = "Use More (…) › Export PDF... to save the report.", TextColor = Ui.Gray,
                                            Margin = new Thickness(0, 6, 0, 0) });
                break;
        }
        var grid = new Grid { RowDefinitions = { new RowDefinition(GridLength.Star), new RowDefinition(GridLength.Auto) } };
        grid.Add(new ScrollView { Content = sp }, 0, 0);
        grid.Add(Status.Bar(), 0, 1);
        return new ContentPage { Title = t, BackgroundColor = Colors.White, Content = grid }.Id("Tab" + t);
    }

    void SelectQuietly(string name)
    {
        var p = Tab(name);
        if (p == null) return;
        reverting = true;
        try { CurrentPage = p; } finally { reverting = false; }
    }

    void TabChanged(object sender, EventArgs e)
    {
        if (reverting || closed) return;
        string t = CurrentPage?.Title ?? "", from = prevTab;
        if (t.Length == 0 || t == from) return;
        if (t == "Reports" && from == "Medications" && !string.IsNullOrEmpty(r.MissingField))
        {
            // Hold the tab change until the user answers the in-window warning.
            Dispatcher.Dispatch(() => SelectQuietly(from));
            Warn(t, r.MissingField);
            return;
        }
        EnterTab(t);
    }

    async void Warn(string t, string missing)
    {
        if (await Ui.Alert(this, "Incomplete record", "Record not filled: " + missing + " is missing. Continue anyway?", "Yes", "No") == "Yes")
            Dispatcher.Dispatch(() => EnterTab(t));
    }

    async void EnterTab(string t)
    {
        if (closed) return;
        SelectQuietly(t);
        prevTab = t;
        Log.Event("tab", "proc_no", r.ProcNo, "tab", t);
        await Ui.MaybeSessionWarning(this);
    }

    async void TryExport()
    {
        if (Ui.DialogOpen || closed) return;
        if (CurrentPage?.Title != "Reports")
        {
            Status.Set("Open the Reports tab to export.");
            return;
        }
        if (r.Signed != "Y" && await Ui.Alert(this, "Unsigned report", "Unsigned report. Export a draft copy?", "Yes", "No") != "Yes")
            return;
        await Ui.MaybeSessionWarning(this);
        try
        {
            string path = Store.Export(r);
            if (path != null) Status.Set("Saved " + path);
        }
        catch (Exception)
        {
            await Ui.Alert(this, "Export", "Could not write the report.", "OK");
        }
    }

    async void GoHome()
    {
        if (Ui.DialogOpen || closed) return;
        closed = true;
        Log.Event("home");
        home.Reset();
        await Navigation.PopToRootAsync(false);
    }
}
