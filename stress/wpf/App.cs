// CardioSys — WPF build of the synthetic cardiology-information-system test target.
// Same workflow, data and event log as the Electron, Win32 and Pascal builds (see ../DESIGN.md),
// but written the way a typical WPF line-of-business app is, which gives winrpa new problems:
//   - "Record not filled" is an in-window overlay dialog (no separate window, no #32770).
//   - Export PDF is only on the Actions menu, whose items open in a WPF popup window.
//   - Home is an icon-only toolbar button with a tooltip and no text, so it has no UIA name.
//   - Results are in a WPF DataGrid; rows are named after the row object's type.
//   - The login boxes have no labels linked to them, so the edits have no names.
// Worklist mode (--rows N) shows N procedures in one virtualizing DataGrid instead of one search
// hit. The real procedures sit at fixed places from row 7,342 on, among synthetic older ones.
// Search reports "Found at row N." but neither selects nor scrolls to the row.
//   --no-virtualize   row virtualization off (the control)
//   --standard        VirtualizationMode=Standard instead of Recycling
//   --group           grouped by cardiologist, IsVirtualizingWhenGrouping=True
//   --row-names       rows are named by procedure number (ToString) instead of the type name
// ../mixed/wpfhost compiles this file with WFHOST defined: its worklist is WinForms controls in a
// WindowsFormsHost (HostedWorklist).
// All data is synthetic. This is a test target, not medical software.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Shapes;
using System.Windows.Threading;

namespace CardioSysWpf
{
    // A class (not a record) on purpose: the DataGrid row's UIA name is the type name, as in
    // most real WPF apps that never override ToString().
    public class ProcRow
    {
        public static bool NameByProcNo;
        public override string ToString() => NameByProcNo ? ProcNo : base.ToString();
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
    }

    static class Opt
    {
        public static double Chaos = 0.2;
        public static int Seed = Environment.TickCount & 0x7FFFFFFF;
        public static bool Fast;
        public static string Data = "";
        public static Random Rng;
        public static int Rows;               // 0: search shows the one hit (the original build)
        public static bool NoVirtualize, Standard, Group, RowNames;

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
                else if (a == "--fast")
                    Fast = true;
                else if (a == "--rows" && i + 1 < args.Length)
                    int.TryParse(args[++i], out Rows);
                else if (a == "--no-virtualize") NoVirtualize = true;
                else if (a == "--standard") Standard = true;
                else if (a == "--group") Group = true;
                else if (a == "--row-names") RowNames = true;
            }
            ProcRow.NameByProcNo = RowNames;
            Chaos = Math.Max(0, Math.Min(1, Chaos));
            Rng = new Random(Seed);
        }

        static string FindData()
        {
            string dir = AppContext.BaseDirectory;
            for (int i = 0; i < 6 && dir != null; i++)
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
#if WFHOST
        const string Kind = "wpfhost";
#else
        const string Kind = "wpf";
#endif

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

        public static List<ProcRow> Worklist = new List<ProcRow>();

        // N rows: synthetic older procedures (CP-2025-xxxxx), with the real ones placed from row
        // 7,342 on, every 450 rows (or at the end when the list is too short for that).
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
#if WFHOST
        public const string Title = "CardioSys — WPF host";
#else
        public const string Title = "CardioSys — WPF";
#endif
        public const string SignIn = "CardioSys — Sign in";
        public const string Caption = "CardioSys";

        // Native message box (user32 MessageBox, class #32770), logged like the other builds.
        public static string Ask(Window owner, string text, MessageBoxButton buttons, MessageBoxImage icon)
        {
            Log.Event("dialog", "text", text, "kind", "messagebox");
            var r = owner != null && owner.IsVisible
                ? MessageBox.Show(owner, text, Caption, buttons, icon)
                : MessageBox.Show(text, Caption, buttons, icon);
            string answer = r == MessageBoxResult.Yes ? "Yes" : r == MessageBoxResult.No ? "No"
                          : r == MessageBoxResult.OK ? "OK" : "Cancel";
            Log.Event("dialog_answer", "text", text, "answer", answer);
            return answer;
        }

        public static void MaybeSessionWarning(Window owner)
        {
            if (Opt.Chaos > 0 && Opt.Rng.NextDouble() < Opt.Chaos)
                Ask(owner, "Session will expire in 5 minutes.", MessageBoxButton.OK, MessageBoxImage.Information);
        }

        public static TextBlock Label(string text, double size = 13, FontWeight? weight = null) =>
            new TextBlock { Text = text, FontSize = size, FontWeight = weight ?? FontWeights.Normal,
                            VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 8, 0) };
    }

    class LoginWindow : Window
    {
        readonly TextBox user = new TextBox { Width = 220, Margin = new Thickness(0, 4, 0, 8) };
        readonly PasswordBox pass = new PasswordBox { Width = 220, Margin = new Thickness(0, 4, 0, 12) };

        public LoginWindow()
        {
            Title = Ui.SignIn;
            SizeToContent = SizeToContent.WidthAndHeight;
            ResizeMode = ResizeMode.NoResize;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            var login = new Button { Content = "Log in", IsDefault = true, Width = 90, Padding = new Thickness(4),
                                     HorizontalAlignment = HorizontalAlignment.Right };
            login.Click += (s, e) => TryLogin();
            var sp = new StackPanel { Margin = new Thickness(24) };
            sp.Children.Add(Ui.Label("CardioSys", 20, FontWeights.SemiBold));
            sp.Children.Add(new TextBlock { Text = "Cardiology Information System (synthetic test build)",
                                            Foreground = Brushes.Gray, Margin = new Thickness(0, 0, 0, 16) });
            sp.Children.Add(Ui.Label("User ID"));
            sp.Children.Add(user);
            sp.Children.Add(Ui.Label("Password"));
            sp.Children.Add(pass);
            sp.Children.Add(login);
            Content = sp;
            Loaded += (s, e) => user.Focus();
        }

        void TryLogin()
        {
            string u = user.Text.Trim();
            if (u == "cardio1" && pass.Password == "Test-1234") // synthetic test account
            {
                Log.Event("login_ok", "user", u);
                DialogResult = true;
            }
            else
            {
                Log.Event("login_fail", "user", u);
                Ui.Ask(this, "Wrong user ID or password.", MessageBoxButton.OK, MessageBoxImage.Error);
                pass.Clear();
                pass.Focus();
            }
        }
    }

    class SplashWindow : Window
    {
        public SplashWindow()
        {
            Title = "CardioSys — Loading";
            WindowStyle = WindowStyle.None;
            ResizeMode = ResizeMode.NoResize;
            Width = 420; Height = 160;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;
            var bar = new ProgressBar { Height = 16, Maximum = 100, Margin = new Thickness(0, 16, 0, 0) };
            var sp = new StackPanel { Margin = new Thickness(28) };
            sp.Children.Add(Ui.Label("CardioSys", 20, FontWeights.SemiBold));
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
            Loaded += (s, e) => t.Start();
        }
    }

    class MainWindow : Window
    {
        static readonly string[] TabNames = { "Summary", "Procedure", "Haemodynamics", "Medications", "Reports" };
        const int MedsTab = 3, ReportsTab = 4;

        readonly TextBox procBox = new TextBox { Width = 200, Margin = new Thickness(0, 0, 8, 0), VerticalContentAlignment = VerticalAlignment.Center };
        readonly Button searchBtn = new Button { Content = "Search", Width = 90, Padding = new Thickness(4) };
        readonly Button openBtn = new Button { Content = "Open", Width = 90, Padding = new Thickness(4), IsEnabled = false,
                                               HorizontalAlignment = HorizontalAlignment.Left, Margin = new Thickness(0, 8, 0, 0) };
#if WFHOST
        readonly HostedWorklist hosted = new HostedWorklist { Height = 360 };
#endif
        readonly DataGrid grid = new DataGrid();
        readonly TabControl tabs = new TabControl();
        readonly TextBlock status = new TextBlock();
        readonly TextBlock header = new TextBlock { FontSize = 15, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0, 0, 0, 10) };
        readonly FrameworkElement homeView, recordView;
        readonly Grid overlay = new Grid { Visibility = Visibility.Collapsed };
        readonly TextBlock overlayText = new TextBlock { TextWrapping = TextWrapping.Wrap, FontSize = 13, Margin = new Thickness(0, 0, 0, 18) };
        readonly DispatcherTimer searchTimer = new DispatcherTimer();
        Action<string> overlayAnswer;
        string pendingQuery = "";
        ProcRow current;
        int prevTab;
        bool reverting;

        public MainWindow()
        {
            Title = Ui.Title;
            Width = 1000; Height = 680;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;

            // ---- menu: Export PDF lives only here, inside the Actions popup
            var menu = new Menu();
            var file = new MenuItem { Header = "_File" };
            var exit = new MenuItem { Header = "E_xit" };
            exit.Click += (s, e) => Close();
            file.Items.Add(exit);
            var actions = new MenuItem { Header = "_Actions" };
            var export = new MenuItem { Header = "Export PDF..." };
            export.Click += (s, e) => TryExport();
            actions.Items.Add(new MenuItem { Header = "Print...", IsEnabled = false });
            actions.Items.Add(export);
            actions.Items.Add(new Separator());
            actions.Items.Add(new MenuItem { Header = "Sign report", IsEnabled = false });
            menu.Items.Add(file);
            menu.Items.Add(actions);

            // ---- toolbar: icon-only buttons, tooltips only (no UIA name)
            var bar = new ToolBar();
            var home = IconButton("M 2,10 L 10,2 L 18,10 M 4,9 L 4,18 L 16,18 L 16,9", "Home");
            home.Click += (s, e) => HomeClick();
            bar.Items.Add(home);
            bar.Items.Add(IconButton("M 3,10 A 7,7 0 1 1 10,17 M 3,10 L 3,5 M 3,10 L 8,10", "Refresh", false));
            bar.Items.Add(new Separator());
            bar.Items.Add(IconButton("M 4,2 L 13,2 L 16,5 L 16,18 L 4,18 Z", "Print", false));
            var tray = new ToolBarTray();
            tray.ToolBars.Add(bar);

            var sb = new StatusBar();
            sb.Items.Add(new StatusBarItem { Content = status });

            homeView = BuildHome();
            recordView = BuildRecord();
            recordView.Visibility = Visibility.Collapsed;
            var body = new Grid { Margin = new Thickness(16) };
            body.Children.Add(homeView);
            body.Children.Add(recordView);

            var dock = new DockPanel();
            DockPanel.SetDock(menu, Dock.Top);
            DockPanel.SetDock(tray, Dock.Top);
            DockPanel.SetDock(sb, Dock.Bottom);
            dock.Children.Add(menu);
            dock.Children.Add(tray);
            dock.Children.Add(sb);
            dock.Children.Add(body);

            BuildOverlay();
            var root = new Grid();
            root.Children.Add(dock);
            root.Children.Add(overlay);
            Content = root;

            searchTimer.Tick += (s, e) => FinishSearch();
            SetStatus("Ready. Enter a procedure number.");
        }

        static Button IconButton(string geometry, string tip, bool enabled = true)
        {
            var path = new System.Windows.Shapes.Path { Data = Geometry.Parse(geometry), Stroke = Brushes.DarkSlateBlue, StrokeThickness = 2,
                                  Width = 20, Height = 20, Stretch = Stretch.None };
            return new Button { Content = path, ToolTip = tip, IsEnabled = enabled, Padding = new Thickness(4), Margin = new Thickness(2) };
        }

        FrameworkElement BuildHome()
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
            grid.CanUserAddRows = false;
            grid.HeadersVisibility = DataGridHeadersVisibility.Column;
            grid.Height = 300;
            foreach (var (h, p) in new[] { ("Procedure no.", "ProcNo"), ("MRN", "Mrn"), ("Patient", "PatientName"),
                                           ("Procedure", "Procedure"), ("Date", "ProcDate"), ("Cardiologist", "Cardiologist") })
                grid.Columns.Add(new DataGridTextColumn { Header = h, Binding = new System.Windows.Data.Binding(p), Width = DataGridLength.Auto });
            if (Opt.Rows > 0) SetUpWorklist();
            grid.SelectionChanged += (s, e) =>
            {
                openBtn.IsEnabled = grid.SelectedItem != null;
                // Worklist mode: say which row is selected, so a robot can read its click back.
                if (Opt.Rows > 0 && grid.SelectedItem is ProcRow sel) SetStatus("Selected " + sel.ProcNo + ".");
            };
            grid.MouseDoubleClick += (s, e) => { if (grid.SelectedItem != null) OpenRecord(); };
            grid.PreviewKeyDown += (s, e) => { if (e.Key == Key.Enter && grid.SelectedItem != null) { e.Handled = true; OpenRecord(); } };
            openBtn.Click += (s, e) => OpenRecord();

            var sp = new StackPanel();
            sp.Children.Add(Ui.Label("Procedure search", 16, FontWeights.SemiBold));
            sp.Children.Add(new TextBlock { Text = "Find a catheterisation procedure by its number, e.g. CP-2026-0001.",
                                            Foreground = Brushes.Gray, Margin = new Thickness(0, 4, 0, 12) });
            sp.Children.Add(row);
#if WFHOST
            hosted.SelectionChanged += () =>
            {
                openBtn.IsEnabled = hosted.Selected != null;
                if (hosted.Selected != null) SetStatus("Selected " + hosted.Selected.ProcNo + ".");
            };
            hosted.OpenRequested += OpenRecord;
            sp.Children.Add(hosted);
#else
            sp.Children.Add(grid);
#endif
            sp.Children.Add(openBtn);
            return sp;
        }

        FrameworkElement BuildRecord()
        {
            foreach (var n in TabNames) tabs.Items.Add(new TabItem { Header = n, Content = new ContentControl() });
            tabs.SelectionChanged += TabsChanged;
            var dp = new DockPanel();
            DockPanel.SetDock(header, Dock.Top);
            dp.Children.Add(header);
            dp.Children.Add(tabs);
            return dp;
        }

        void BuildOverlay()
        {
            var yes = new Button { Content = "Yes", Width = 80, Padding = new Thickness(4), Margin = new Thickness(0, 0, 8, 0) };
            var no = new Button { Content = "No", Width = 80, Padding = new Thickness(4) };
            yes.Click += (s, e) => CloseOverlay("Yes");
            no.Click += (s, e) => CloseOverlay("No");
            var buttons = new StackPanel { Orientation = Orientation.Horizontal, HorizontalAlignment = HorizontalAlignment.Right };
            buttons.Children.Add(yes);
            buttons.Children.Add(no);
            var card = new StackPanel { Margin = new Thickness(24) };
            card.Children.Add(Ui.Label("Incomplete record", 15, FontWeights.SemiBold));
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
            overlay.Visibility = Visibility.Visible;
        }

        void CloseOverlay(string answer)
        {
            overlay.Visibility = Visibility.Collapsed;
            Log.Event("dialog_answer", "text", overlayText.Text, "answer", answer);
            var a = overlayAnswer;
            overlayAnswer = null;
            a?.Invoke(answer);
        }

        void SetStatus(string s) => status.Text = s;

        void SetUpWorklist()
        {
            grid.Height = 360;
            grid.EnableRowVirtualization = !Opt.NoVirtualize;
            VirtualizingPanel.SetIsVirtualizing(grid, !Opt.NoVirtualize);
            VirtualizingPanel.SetVirtualizationMode(grid, Opt.Standard ? VirtualizationMode.Standard : VirtualizationMode.Recycling);
            ScrollViewer.SetCanContentScroll(grid, true);
            var view = new System.Windows.Data.ListCollectionView(Store.Worklist);
            if (Opt.Group)
            {
                view.GroupDescriptions.Add(new System.Windows.Data.PropertyGroupDescription("Cardiologist"));
                VirtualizingPanel.SetIsVirtualizingWhenGrouping(grid, true);
                var header = new FrameworkElementFactory(typeof(TextBlock));
                header.SetBinding(TextBlock.TextProperty, new System.Windows.Data.Binding("Name"));
                header.SetValue(TextBlock.FontWeightProperty, FontWeights.SemiBold);
                grid.GroupStyle.Add(new GroupStyle { HeaderTemplate = new DataTemplate { VisualTree = header } });
            }
            // An explicit CollectionView would keep the selection in step with its current item, so
            // row 1 would start out selected and a click on it would change (and report) nothing.
            grid.IsSynchronizedWithCurrentItem = false;
            grid.ItemsSource = view;
            Log.Event("worklist", "rows", Store.Worklist.Count.ToString(CultureInfo.InvariantCulture),
                      "virtualize", Opt.NoVirtualize ? "off" : (Opt.Standard ? "standard" : "recycling"),
                      "group", Opt.Group ? "cardiologist" : "none");
        }

        void StartSearch()
        {
            string q = procBox.Text.Trim();
            if (q.Length == 0) return;
            pendingQuery = q;
#if WFHOST
            Log.Event("search", "proc_no", q, "cardiologist", hosted.Cardiologist, "from", hosted.FromDate);
#else
            Log.Event("search", "proc_no", q);
#endif
            ClearWorklist();
            openBtn.IsEnabled = false;
            searchBtn.IsEnabled = false;
            SetStatus("Searching...");
            searchTimer.Interval = TimeSpan.FromMilliseconds(Opt.Fast ? 50 : 300 + Opt.Rng.NextDouble() * 900);
            searchTimer.Start();
        }

        void ClearWorklist()
        {
#if WFHOST
            hosted.Clear();
#else
            if (Opt.Rows > 0) grid.SelectedItem = null; else grid.ItemsSource = null;
#endif
        }

        void FinishSearch()
        {
            searchTimer.Stop();
            searchBtn.IsEnabled = true;
            var r = Store.Find(pendingQuery);
            if (r == null)
            {
                SetStatus("No match.");
                Ui.Ask(this, "No procedure found for " + pendingQuery + ".", MessageBoxButton.OK, MessageBoxImage.Warning);
                procBox.Focus();
                return;
            }
#if WFHOST
            int row = hosted.RowOf(r);
            SetStatus(row == 0 ? r.ProcNo + " is not in this list. Change the filters."
                               : "Found at row " + row.ToString(CultureInfo.InvariantCulture) + " of " +
                                 hosted.Count.ToString(CultureInfo.InvariantCulture) + ". Select it, then Open.");
#else
            if (Opt.Rows > 0)
            {
                // Neither select nor scroll: the robot has to bring the row into view and click it
                // itself, so a click on the wrong row shows. The row number is in the grid's
                // current order (sorting or grouping changes it).
                int at = grid.Items.IndexOf(r);
                SetStatus("Found at row " + (at + 1).ToString(CultureInfo.InvariantCulture) + ". Select it, then Open.");
                return;
            }
            grid.ItemsSource = new List<ProcRow> { r };
            SetStatus("1 procedure found. Select it, then Open.");
#endif
        }

        void OpenRecord()
        {
#if WFHOST
            var r = hosted.Selected;
            if (r == null) return;
#else
            if (!(grid.SelectedItem is ProcRow r)) return;
#endif
            current = r;
            Log.Event("open", "proc_no", r.ProcNo);
            header.Text = $"{r.PatientName}   MRN {r.Mrn}   DOB {r.Dob}   {r.Sex}   •   {r.ProcNo}";
            reverting = true;
            tabs.SelectedIndex = 0;
            reverting = false;
            prevTab = 0;
            ShowTab(0);
            homeView.Visibility = Visibility.Collapsed;
            recordView.Visibility = Visibility.Visible;
            SetStatus("Record open: " + r.ProcNo);
        }

        void TabsChanged(object sender, SelectionChangedEventArgs e)
        {
            if (!ReferenceEquals(e.OriginalSource, tabs) || reverting || current == null) return;
            int t = tabs.SelectedIndex, from = prevTab;
            if (t == ReportsTab && from == MedsTab && !string.IsNullOrEmpty(current.MissingField))
            {
                // Hold the tab change until the user answers the in-window warning.
                SelectQuietly(from);
                ShowOverlay("Record not filled: " + current.MissingField + " is missing. Continue anyway?", a =>
                {
                    if (a == "Yes") Dispatcher.BeginInvoke(new Action(() => EnterTab(t)));
                });
                return;
            }
            EnterTab(t);
        }

        void SelectQuietly(int i)
        {
            reverting = true;
            try { tabs.SelectedIndex = i; } finally { reverting = false; }
        }

        void EnterTab(int t)
        {
            SelectQuietly(t);
            Ui.MaybeSessionWarning(this);
            prevTab = t;
            Log.Event("tab", "proc_no", current.ProcNo, "tab", TabNames[t]);
            ShowTab(t);
        }

        void ShowTab(int t)
        {
            var r = current;
            var host = (ContentControl)((TabItem)tabs.Items[t]).Content;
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
                    sp.Children.Add(Ui.Label("Documents", 14, FontWeights.SemiBold));
                    var list = new ListBox { Height = 140, Margin = new Thickness(0, 8, 0, 8) };
                    list.Items.Add(r.ProcNo + "_cath_report.pdf  (" + (r.Signed == "Y" ? "signed" : "draft") + ")");
                    list.Items.Add("Consent form (scanned)");
                    list.Items.Add("Discharge letter (pending)");
                    list.SelectedIndex = 0;
                    sp.Children.Add(list);
                    sp.Children.Add(new TextBlock { Text = "Use Actions › Export PDF... to save the catheterisation report.",
                                                    Foreground = Brushes.Gray });
                    break;
            }
            host.Content = sp;
        }

        void TryExport()
        {
            if (current == null || tabs.SelectedIndex != ReportsTab)
            {
                SetStatus("Open a record's Reports tab to export.");
                return;
            }
            var r = current;
            if (r.Signed != "Y" &&
                Ui.Ask(this, "Unsigned report. Export a draft copy?", MessageBoxButton.YesNo, MessageBoxImage.Question) != "Yes")
                return;
            Ui.MaybeSessionWarning(this);
            var dlg = new Microsoft.Win32.SaveFileDialog
            {
                Title = "Save report as",
                FileName = r.ProcNo + "_cath_report.pdf",
                DefaultExt = ".pdf",
                Filter = "PDF document (*.pdf)|*.pdf",
                OverwritePrompt = true,
                InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments)
            };
            if (dlg.ShowDialog(this) != true)
            {
                Log.Event("save_cancel", "proc_no", r.ProcNo);
                return;
            }
            try
            {
                var pdf = Store.MakePdf(r);
                File.WriteAllBytes(dlg.FileName, pdf);
                Log.Event("saved", "proc_no", r.ProcNo, "path", dlg.FileName, "bytes", pdf.Length.ToString(CultureInfo.InvariantCulture));
                SetStatus("Saved " + dlg.FileName);
            }
            catch (Exception)
            {
                Ui.Ask(this, "Could not write " + dlg.FileName + ".", MessageBoxButton.OK, MessageBoxImage.Error);
            }
        }

        void HomeClick()
        {
            if (current == null || overlay.Visibility == Visibility.Visible) return;
            Log.Event("home");
            current = null;
            procBox.Text = "";
            ClearWorklist();
            openBtn.IsEnabled = false;
            recordView.Visibility = Visibility.Collapsed;
            homeView.Visibility = Visibility.Visible;
            SetStatus("Ready. Enter a procedure number.");
            procBox.Focus();
        }

        public void FocusSearch() => procBox.Focus();
    }

    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            Opt.Parse(args);
            Log.Event("start", "seed", Opt.Seed.ToString(CultureInfo.InvariantCulture),
                      "chaos", Opt.Chaos.ToString("0.000", CultureInfo.InvariantCulture),
#if WFHOST && NETFRAMEWORK
                      "build", "wpfhost-net48",
#elif WFHOST
                      "build", "wpfhost-net10",
#else
                      "build", "wpf",
#endif
                      "pid", Process.GetCurrentProcess().Id.ToString(CultureInfo.InvariantCulture));
#if WFHOST
            System.Windows.Forms.Application.EnableVisualStyles();
#endif
            var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
            if (!Store.Load(Opt.Data))
            {
                MessageBox.Show("Could not load the procedure list (data/procedures.csv).", Ui.Caption,
                                MessageBoxButton.OK, MessageBoxImage.Error);
                return 1;
            }
            if (new LoginWindow().ShowDialog() != true) return 0;
            new SplashWindow().ShowDialog();
            var main = new MainWindow();
            app.MainWindow = main;
            app.ShutdownMode = ShutdownMode.OnMainWindowClose;
            main.Show();
            main.Activate();
            main.FocusSearch();
            return app.Run();
        }
    }
}
