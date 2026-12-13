// CardioSys — WinForms build of the synthetic cardiology-information-system test target.
// Same workflow, data and event log as the other builds (see ../DESIGN.md), written the way a
// typical 2010s WinForms line-of-business app is. One source, built three ways (see build.cmd):
//   net48         .NET Framework 4.8, current accessibility (the default for a 4.8 target)
//   net48-legacy  the same exe with Switch.UseLegacyAccessibilityFeatures[.2/.3/.4]=true in its
//                 .exe.config, approximating an app built for .NET 4.6/4.7 (MSAA-era providers)
//   net10         .NET 10, whose WinForms has full UIA providers
// What it gives winrpa that the other builds don't:
//   - The worklist is a DataGridView with 10,000 rows. Cells are named "<column> Row <n>" and carry
//     their text only as a value, so a cell can't be found by the procedure number in its name.
//   - The procedure number is a MaskedTextBox (\C\P-0000-0000).
//   - Export PDF is on a ToolStrip drop-down; Home is an icon-only ToolStrip button.
//   - Native MessageBox warnings and the shell Save As (SaveFileDialog).
// --no-scroll: Search selects the matching row but leaves it scrolled out of view.
// ../mixed/formshost compiles this file with WPFHOST defined: its worklist is WPF controls in an
// ElementHost (HostedWorklist).
// All data is synthetic. This is a test target, not medical software.

using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Windows.Forms;

namespace CardioSysWinForms
{
    public class ProcRow
    {
        public string ProcNo, Mrn, PatientName, Dob, Sex, Procedure, ProcDate, Cardiologist,
                      Lvef, AoPressure, LvEdp, CardiacOutput, Medications, MissingField, Signed;
        public bool Filler;
    }

    static class Opt
    {
        public static double Chaos = 0.2;
        public static int Seed = Environment.TickCount & 0x7FFFFFFF;
        public static bool Fast, NoScroll;
        public static int Rows = 10000;
        public static string Data = "";
        public static Random Rng;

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
                else if (a == "--fast")
                    Fast = true;
                else if (a == "--no-scroll")
                    NoScroll = true;
            }
            Chaos = Math.Max(0, Math.Min(1, Chaos));
            Rng = new Random(Seed);
        }

        static string FindData()
        {
            string dir = AppDomain.CurrentDomain.BaseDirectory;
            for (int i = 0; i < 7 && dir != null; i++)
            {
                foreach (var cand in new[] { Path.Combine(dir, "data", "procedures.csv"),
                                             Path.Combine(dir, "stress", "data", "procedures.csv") })
                    if (File.Exists(cand)) return cand;
                dir = Path.GetDirectoryName(dir.TrimEnd('\\', '/'));
            }
            return "";
        }

        public static string Build()
        {
#if WPFHOST && NETFRAMEWORK
            return "formshost-net48";
#elif WPFHOST
            return "formshost-net10";
#elif NETFRAMEWORK
            bool legacy = string.Equals(System.Configuration.ConfigurationManager.AppSettings["variant"], "legacy",
                                        StringComparison.OrdinalIgnoreCase);
            return legacy ? "winforms-net48-legacy" : "winforms-net48";
#else
            return "winforms-net10";
#endif
        }
    }

    static class Log
    {
#if AXHOST
        const string Kind = "axhost";
#elif WPFHOST
        const string Kind = "formshost";
#else
        const string Kind = "winforms";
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
                // best-effort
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
            foreach (var line in lines.Skip(1))
            {
                if (string.IsNullOrWhiteSpace(line)) continue;
                var f = line.Split(',');
                Func<string, string> G = n => { int i = Array.IndexOf(head, n); return i >= 0 && i < f.Length ? f[i] : ""; };
                Procs.Add(new ProcRow
                {
                    ProcNo = G("proc_no"), Mrn = G("mrn"), PatientName = G("patient_name"), Dob = G("dob"),
                    Sex = G("sex"), Procedure = G("procedure"), ProcDate = G("proc_date"),
                    Cardiologist = G("cardiologist"), Lvef = G("lvef"), AoPressure = G("ao_pressure"),
                    LvEdp = G("lv_edp"), CardiacOutput = G("cardiac_output"), Medications = G("medications"),
                    MissingField = G("missing_field"), Signed = G("signed")
                });
            }
            // Pad the worklist with older synthetic procedures (CP-2025-xxxxx) so the real ones sit
            // at the far end of a 10,000-row grid.
            var rng = new Random(7);
            string[] who = { "Dr A. Tan", "Dr B. Lim", "Dr C. Ng", "Dr D. Wong" };
            string[] what = { "Coronary angiogram", "PCI", "Right heart catheterisation" };
            for (int i = 0; Worklist.Count + Procs.Count < Math.Max(Procs.Count, Opt.Rows); i++)
                Worklist.Add(new ProcRow
                {
                    ProcNo = "CP-2025-" + (i + 1).ToString("D5", CultureInfo.InvariantCulture),
                    Mrn = "S" + rng.Next(1000000, 9999999).ToString(CultureInfo.InvariantCulture) + "X",
                    PatientName = "Synthetic Patient " + (i + 1).ToString(CultureInfo.InvariantCulture),
                    Procedure = what[rng.Next(what.Length)], ProcDate = "2025-" + rng.Next(1, 13).ToString("D2") + "-" + rng.Next(1, 29).ToString("D2"),
                    Cardiologist = who[rng.Next(who.Length)], Filler = true
                });
            Worklist.AddRange(Procs);
            return Procs.Count > 0;
        }

        public static ProcRow Find(string procNo) =>
            Procs.FirstOrDefault(p => string.Equals(p.ProcNo, procNo.Trim(), StringComparison.OrdinalIgnoreCase));

        public static byte[] MakePdf(ProcRow r)
        {
            Func<string, string> Esc = s =>
            {
                var sb = new StringBuilder();
                foreach (char c in s ?? "")
                {
                    if (c < 32 || c > 126) sb.Append('?');
                    else if (c == '(' || c == ')' || c == '\\') sb.Append('\\').Append(c);
                    else sb.Append(c);
                }
                return sb.ToString();
            };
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
#if AXHOST
        public const string Title = "CardioSys — AxHost";
#elif WPFHOST
        public const string Title = "CardioSys — WinForms host";
#else
        public const string Title = "CardioSys — WinForms";
#endif
        public const string SignIn = "CardioSys — Sign in";
        public const string Caption = "CardioSys";

        public static string Ask(IWin32Window owner, string text, MessageBoxButtons buttons, MessageBoxIcon icon)
        {
            Log.Event("dialog", "text", text, "kind", "messagebox");
            var r = MessageBox.Show(owner, text, Caption, buttons, icon);
            string answer = r == DialogResult.Yes ? "Yes" : r == DialogResult.No ? "No" : r == DialogResult.OK ? "OK" : "Cancel";
            Log.Event("dialog_answer", "text", text, "answer", answer);
            return answer;
        }

        public static void MaybeSessionWarning(IWin32Window owner)
        {
            if (Opt.Chaos > 0 && Opt.Rng.NextDouble() < Opt.Chaos)
                Ask(owner, "Session will expire in 5 minutes.", MessageBoxButtons.OK, MessageBoxIcon.Information);
        }
    }

    class LoginForm : Form
    {
        // No labels linked to the boxes (no mnemonic), as in many old WinForms logins: the edits
        // are found by control Name (AutomationId) instead.
        readonly TextBox user = new TextBox { Name = "userBox", Width = 220 };
        readonly TextBox pass = new TextBox { Name = "passwordBox", Width = 220, UseSystemPasswordChar = true };

        public LoginForm()
        {
            Text = Ui.SignIn;
            FormBorderStyle = FormBorderStyle.FixedDialog;
            MaximizeBox = MinimizeBox = false;
            StartPosition = FormStartPosition.CenterScreen;
            AutoSize = true;
            AutoSizeMode = AutoSizeMode.GrowAndShrink;
            Padding = new Padding(20);
            var login = new Button { Name = "loginButton", Text = "Log in", Width = 90 };
            login.Click += (s, e) => TryLogin();
            AcceptButton = login;
            var t = new TableLayoutPanel { ColumnCount = 1, AutoSize = true, Dock = DockStyle.Fill };
            t.Controls.Add(new Label { Text = "CardioSys", Font = new Font(Font.FontFamily, 16, FontStyle.Bold), AutoSize = true });
            t.Controls.Add(new Label { Text = "Cardiology Information System (synthetic test build)", ForeColor = Color.Gray, AutoSize = true, Margin = new Padding(3, 3, 3, 12) });
            t.Controls.Add(new Label { Text = "User ID", AutoSize = true });
            t.Controls.Add(user);
            t.Controls.Add(new Label { Text = "Password", AutoSize = true });
            t.Controls.Add(pass);
            t.Controls.Add(login);
            Controls.Add(t);
        }

        void TryLogin()
        {
            string u = user.Text.Trim();
            if (u == "cardio1" && pass.Text == "Test-1234") // synthetic test account
            {
                Log.Event("login_ok", "user", u);
                DialogResult = DialogResult.OK;
            }
            else
            {
                Log.Event("login_fail", "user", u);
                Ui.Ask(this, "Wrong user ID or password.", MessageBoxButtons.OK, MessageBoxIcon.Error);
                pass.Clear();
                pass.Focus();
            }
        }
    }

    class SplashForm : Form
    {
        public SplashForm()
        {
            Text = "CardioSys — Loading";
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.CenterScreen;
            Size = new Size(420, 140);
            BackColor = Color.White;
            var bar = new ProgressBar { Dock = DockStyle.Bottom, Height = 18, Maximum = 100 };
            Controls.Add(new Label { Text = "CardioSys\nLoading worklists and reference data...", Dock = DockStyle.Fill, Padding = new Padding(24), Font = new Font(Font.FontFamily, 11) });
            Controls.Add(bar);
            double total = Opt.Fast ? 300 : 2000 + Opt.Rng.NextDouble() * 4000;
            var sw = Stopwatch.StartNew();
            var t = new Timer { Interval = 50 };
            t.Tick += (s, e) =>
            {
                bar.Value = (int)Math.Min(100, sw.ElapsedMilliseconds * 100.0 / total);
                if (sw.ElapsedMilliseconds >= total) { t.Stop(); Close(); }
            };
            Shown += (s, e) => t.Start();
        }
    }

    class MainForm : Form
    {
#if AXHOST
        // ../axhost adds a tab that holds an ActiveX control.
        static readonly string[] TabNames = { "Summary", "Procedure", "Haemodynamics", "Medications", "Reports", "Angiogram" };
#else
        static readonly string[] TabNames = { "Summary", "Procedure", "Haemodynamics", "Medications", "Reports" };
#endif
        const int MedsTab = 3, ReportsTab = 4;

        readonly MaskedTextBox procBox = new MaskedTextBox { Name = "procBox", Mask = @"\C\P-0000-0000", Width = 150, PromptChar = '_' };
        readonly Button searchBtn = new Button { Name = "searchButton", Text = "Search", Width = 90 };
        readonly Button openBtn = new Button { Name = "openButton", Text = "Open", Width = 90, Enabled = false };
        readonly DateTimePicker fromDate = new DateTimePicker { Name = "fromDate", Format = DateTimePickerFormat.Short, Width = 120, Value = new DateTime(2025, 1, 1) };
#if WPFHOST
        readonly HostedWorklist hosted = new HostedWorklist { Dock = DockStyle.Fill };
#else
        readonly DataGridView grid = new DataGridView { Name = "worklistGrid" };
#endif
        readonly TabControl tabs = new TabControl { Name = "recordTabs", Dock = DockStyle.Fill };
        readonly Label header = new Label { Name = "recordHeader", Dock = DockStyle.Top, Height = 30, Font = new Font(SystemFonts.DefaultFont.FontFamily, 11, FontStyle.Bold) };
        readonly ToolStripStatusLabel status = new ToolStripStatusLabel();
        readonly Panel homeView = new Panel { Name = "homeView", Dock = DockStyle.Fill, Padding = new Padding(12) };
        readonly Panel recordView = new Panel { Name = "recordView", Dock = DockStyle.Fill, Padding = new Padding(12), Visible = false };
        readonly Timer searchTimer = new Timer();
        string pendingQuery = "";
        ProcRow current;
        int prevTab;
        bool reverting;

        public MainForm()
        {
            Text = Ui.Title;
            Size = new Size(1000, 680);
            StartPosition = FormStartPosition.CenterScreen;

            // ---- toolbar: icon-only Home, and a Report drop-down holding Export PDF
            var bar = new ToolStrip { Name = "mainToolStrip", GripStyle = ToolStripGripStyle.Hidden };
            var home = new ToolStripButton { Name = "homeButton", DisplayStyle = ToolStripItemDisplayStyle.Image, Image = HouseIcon(), ToolTipText = "Home", AutoToolTip = false };
            home.Click += (s, e) => HomeClick();
            var report = new ToolStripDropDownButton { Name = "reportMenu", Text = "Report" };
            var export = new ToolStripMenuItem { Name = "exportPdf", Text = "Export PDF..." };
            export.Click += (s, e) => TryExport();
            report.DropDownItems.Add(new ToolStripMenuItem { Text = "Print...", Enabled = false });
            report.DropDownItems.Add(export);
            report.DropDownItems.Add(new ToolStripSeparator());
            report.DropDownItems.Add(new ToolStripMenuItem { Text = "Sign report", Enabled = false });
            bar.Items.Add(home);
            bar.Items.Add(new ToolStripSeparator());
            bar.Items.Add(report);

            var sb = new StatusStrip();
            sb.Items.Add(status);

            BuildHome();
            BuildRecord();
            Controls.Add(recordView);
            Controls.Add(homeView);
            Controls.Add(bar);
            Controls.Add(sb);

            searchTimer.Tick += (s, e) => FinishSearch();
            SetStatus("Ready. Enter a procedure number.");
        }

        static Bitmap HouseIcon()
        {
            var b = new Bitmap(16, 16);
            using (var g = Graphics.FromImage(b))
            using (var p = new Pen(Color.DarkSlateBlue, 2))
            {
                g.DrawLines(p, new[] { new Point(1, 8), new Point(8, 1), new Point(15, 8) });
                g.DrawLines(p, new[] { new Point(3, 7), new Point(3, 15), new Point(13, 15), new Point(13, 7) });
            }
            return b;
        }

        void BuildHome()
        {
            var row = new FlowLayoutPanel { Dock = DockStyle.Top, Height = 36, WrapContents = false };
            // The label's mnemonic makes it the MaskedTextBox's UIA name ("Procedure no.").
            row.Controls.Add(new Label { Text = "&Procedure no.", AutoSize = true, Margin = new Padding(3, 7, 3, 3) });
            row.Controls.Add(procBox);
            row.Controls.Add(searchBtn);
            row.Controls.Add(new Label { Text = "From &date", AutoSize = true, Margin = new Padding(16, 7, 3, 3) });
            row.Controls.Add(fromDate);
            searchBtn.Click += (s, e) => StartSearch();
            procBox.KeyDown += (s, e) => { if (e.KeyCode == Keys.Enter) { e.SuppressKeyPress = true; StartSearch(); } };

#if WPFHOST
            hosted.SelectionChanged += () =>
            {
                openBtn.Enabled = SelectedReal() != null;
                if (hosted.Selected != null) SetStatus("Selected " + hosted.Selected.ProcNo + ".");
            };
            hosted.OpenRequested += () => { if (SelectedReal() != null) OpenRecord(); };
#else
            grid.Dock = DockStyle.Fill;
            grid.ReadOnly = true;
            grid.AllowUserToAddRows = false;
            grid.AllowUserToDeleteRows = false;
            grid.SelectionMode = DataGridViewSelectionMode.FullRowSelect;
            grid.MultiSelect = false;
            grid.RowHeadersVisible = false;
            grid.AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill;
            foreach (var h in new[] { "Procedure no.", "MRN", "Patient", "Procedure", "Date", "Cardiologist" })
                grid.Columns.Add(h.Replace(" ", "").Replace(".", ""), h);
            grid.Rows.Add(Store.Worklist.Count);
            for (int i = 0; i < Store.Worklist.Count; i++)
            {
                var p = Store.Worklist[i];
                var cells = grid.Rows[i].Cells;
                cells[0].Value = p.ProcNo; cells[1].Value = p.Mrn; cells[2].Value = p.PatientName;
                cells[3].Value = p.Procedure; cells[4].Value = p.ProcDate; cells[5].Value = p.Cardiologist;
                grid.Rows[i].Tag = p;
            }
            grid.ClearSelection();
            grid.SelectionChanged += (s, e) => openBtn.Enabled = SelectedReal() != null;
            grid.CellDoubleClick += (s, e) => { if (e.RowIndex >= 0 && SelectedReal() != null) OpenRecord(); };
#endif
            openBtn.Click += (s, e) => OpenRecord();

            var bottom = new FlowLayoutPanel { Dock = DockStyle.Bottom, Height = 40 };
            bottom.Controls.Add(openBtn);
            var title = new Label { Text = "Procedure search", Dock = DockStyle.Top, Height = 28, Font = new Font(Font.FontFamily, 12, FontStyle.Bold) };
#if WPFHOST
            homeView.Controls.Add(hosted);
            // The other builds leave the tab order as the docking order has it (grid first).
            title.TabIndex = 0; row.TabIndex = 1; hosted.TabIndex = 2; bottom.TabIndex = 3;
#else
            homeView.Controls.Add(grid);
#endif
            homeView.Controls.Add(bottom);
            homeView.Controls.Add(row);
            homeView.Controls.Add(title);
        }

        ProcRow SelectedReal()
        {
#if WPFHOST
            var p = hosted.Selected;
#else
            if (grid.SelectedRows.Count != 1) return null;
            var p = grid.SelectedRows[0].Tag as ProcRow;
#endif
            return p != null && !p.Filler ? p : null;
        }

        void BuildRecord()
        {
            foreach (var n in TabNames) tabs.TabPages.Add(new TabPage(n) { Name = "tab" + n });
            tabs.Selecting += TabsSelecting;
            recordView.Controls.Add(tabs);
            recordView.Controls.Add(header);
        }

        void SetStatus(string s) => status.Text = s;

        void StartSearch()
        {
            string q = procBox.Text.Trim();
            if (!procBox.MaskCompleted) { SetStatus("Enter a full procedure number."); return; }
            pendingQuery = q;
#if WPFHOST
            Log.Event("search", "proc_no", q, "cardiologist", hosted.Cardiologist);
#else
            Log.Event("search", "proc_no", q);
#endif
            ClearWorklist();
            openBtn.Enabled = false;
            searchBtn.Enabled = false;
            SetStatus("Searching...");
            searchTimer.Interval = Opt.Fast ? 50 : 300 + (int)(Opt.Rng.NextDouble() * 900);
            searchTimer.Start();
        }

        void ClearWorklist()
        {
#if WPFHOST
            hosted.Clear();
#else
            grid.ClearSelection();
#endif
        }

        void FinishSearch()
        {
            searchTimer.Stop();
            searchBtn.Enabled = true;
            var r = Store.Find(pendingQuery);
            if (r == null)
            {
                SetStatus("No match.");
                Ui.Ask(this, "No procedure found for " + pendingQuery + ".", MessageBoxButtons.OK, MessageBoxIcon.Warning);
                procBox.Focus();
                return;
            }
#if WPFHOST
            int at = hosted.RowOf(r);
            SetStatus(at == 0 ? r.ProcNo + " is not in this list. Change the filter."
                              : "Found at row " + at.ToString(CultureInfo.InvariantCulture) + ". Select it, then Open.");
#else
            int i = Store.Worklist.IndexOf(r);
            grid.ClearSelection();
            grid.Rows[i].Selected = true;
            if (!Opt.NoScroll)
            {
                grid.CurrentCell = grid.Rows[i].Cells[0];
                grid.FirstDisplayedScrollingRowIndex = Math.Max(0, i - 2);
            }
            SetStatus("Found at row " + (i + 1).ToString(CultureInfo.InvariantCulture) + ". Open it.");
#endif
        }

        void OpenRecord()
        {
            var r = SelectedReal();
            if (r == null) return;
            current = r;
            Log.Event("open", "proc_no", r.ProcNo);
            header.Text = r.PatientName + "   MRN " + r.Mrn + "   DOB " + r.Dob + "   " + r.Sex + "   •   " + r.ProcNo;
            reverting = true;
            tabs.SelectedIndex = 0;
            reverting = false;
            prevTab = 0;
            ShowTab(0);
            homeView.Visible = false;
            recordView.Visible = true;
            SetStatus("Record open: " + r.ProcNo);
        }

        void TabsSelecting(object sender, TabControlCancelEventArgs e)
        {
            if (reverting || current == null || e.TabPageIndex < 0) return;
            int t = e.TabPageIndex, from = prevTab;
            if (t == ReportsTab && from == MedsTab && !string.IsNullOrEmpty(current.MissingField))
            {
                // Hold the tab change, ask after the click has finished, then move on a Yes.
                e.Cancel = true;
                BeginInvoke(new Action(() =>
                {
                    var a = Ui.Ask(this, "Record not filled: " + current.MissingField + " is missing. Continue anyway?",
                                   MessageBoxButtons.YesNo, MessageBoxIcon.Warning);
                    if (a == "Yes") EnterTab(t);
                }));
                return;
            }
            BeginInvoke(new Action(() => EnterTab(t)));
        }

        void EnterTab(int t)
        {
            if (current == null) return;
            reverting = true;
            try { tabs.SelectedIndex = t; } finally { reverting = false; }
            Ui.MaybeSessionWarning(this);
            prevTab = t;
            Log.Event("tab", "proc_no", current.ProcNo, "tab", TabNames[t]);
            ShowTab(t);
        }

        void ShowTab(int t)
        {
            var r = current;
            var page = tabs.TabPages[t];
#if AXHOST
            AngiogramView.Close();
            if (t == AngiogramView.Tab) { AngiogramView.Show(page, r); return; }
#endif
            page.SuspendLayout();
            foreach (Control c in page.Controls.Cast<Control>().ToList()) { page.Controls.Remove(c); c.Dispose(); }
            var tbl = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2, AutoScroll = true, Padding = new Padding(8) };
            tbl.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 190));
            Action<string, string> Line = (k, v) =>
            {
                tbl.Controls.Add(new Label { Text = k, ForeColor = Color.DimGray, AutoSize = true, Margin = new Padding(3, 5, 3, 5) });
                tbl.Controls.Add(new Label { Text = string.IsNullOrEmpty(v) ? "—" : v, AutoSize = true, Margin = new Padding(3, 5, 3, 5) });
            };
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
                    var list = new ListBox { Name = "documentsList", Width = 420, Height = 120 };
                    list.Items.Add(r.ProcNo + "_cath_report.pdf  (" + (r.Signed == "Y" ? "signed" : "draft") + ")");
                    list.Items.Add("Consent form (scanned)");
                    list.Items.Add("Discharge letter (pending)");
                    list.SelectedIndex = 0;
                    tbl.Controls.Add(new Label { Text = "Documents", AutoSize = true, Font = new Font(Font, FontStyle.Bold) });
                    tbl.Controls.Add(new Label { Text = "" });
                    tbl.Controls.Add(list);
                    tbl.SetColumnSpan(list, 2);
                    break;
            }
            page.Controls.Add(tbl);
            page.ResumeLayout();
        }

        void TryExport()
        {
            if (current == null || tabs.SelectedIndex != ReportsTab)
            {
                SetStatus("Open a record's Reports tab to export.");
                return;
            }
            var r = current;
            if (r.Signed != "Y" && Ui.Ask(this, "Unsigned report. Export a draft copy?", MessageBoxButtons.YesNo, MessageBoxIcon.Question) != "Yes")
                return;
            Ui.MaybeSessionWarning(this);
            using (var dlg = new SaveFileDialog
            {
                Title = "Save report as",
                FileName = r.ProcNo + "_cath_report.pdf",
                DefaultExt = "pdf",
                Filter = "PDF document (*.pdf)|*.pdf",
                OverwritePrompt = true,
                InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments)
            })
            {
                if (dlg.ShowDialog(this) != DialogResult.OK)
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
                    Ui.Ask(this, "Could not write " + dlg.FileName + ".", MessageBoxButtons.OK, MessageBoxIcon.Error);
                }
            }
        }

        void HomeClick()
        {
            if (current == null) return;
            Log.Event("home");
            current = null;
            procBox.Text = "";
            ClearWorklist();
            openBtn.Enabled = false;
            recordView.Visible = false;
            homeView.Visible = true;
            SetStatus("Ready. Enter a procedure number.");
            procBox.Focus();
        }

        protected override void OnShown(EventArgs e)
        {
            base.OnShown(e);
            procBox.Focus();
        }
    }

    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            Opt.Parse(args);
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Log.Event("start", "seed", Opt.Seed.ToString(CultureInfo.InvariantCulture),
                      "chaos", Opt.Chaos.ToString("0.000", CultureInfo.InvariantCulture),
                      "build", Opt.Build(), "pid", Process.GetCurrentProcess().Id.ToString(CultureInfo.InvariantCulture));
            if (!Store.Load(Opt.Data))
            {
                MessageBox.Show("Could not load the procedure list (data/procedures.csv).", Ui.Caption, MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
            using (var login = new LoginForm())
                if (login.ShowDialog() != DialogResult.OK) return 0;
            using (var splash = new SplashForm()) splash.ShowDialog();
            Application.Run(new MainForm());
            return 0;
        }
    }
}
