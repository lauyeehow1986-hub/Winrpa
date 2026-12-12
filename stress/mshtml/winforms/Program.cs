// CardioSys — MSHTML build of the synthetic cardiology-information-system test target.
// A .NET Framework 4.8 WinForms shell around System.Windows.Forms.WebBrowser, the Internet
// Explorer control that a great many in-house hospital and line-of-business apps still embed.
// It shows ../page/index.html, the CardioSys page rewritten for IE11's engine (ES5). What that
// gives winrpa:
//   - The page is drawn by MSHTML in an "Internet Explorer_Server" window inside this process,
//     and reaches UI Automation through MSHTML's own provider, not Chromium's.
//   - The page talks to this program through window.external (ObjectForScripting): synchronous
//     COM calls, so a message box shown by the host blocks the page's script until answered.
//   - alert() and confirm() are MSHTML's own #32770 boxes ("Message from webpage"), next to the
//     host's native message boxes and an in-page <div role="dialog">.
//   - Save As is the WinForms SaveFileDialog; .NET asks "already exists, replace?" itself, in a
//     message box captioned with the Save As dialog's title.
// All data is synthetic. This is a test target, not medical software.

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Web.Script.Serialization;
using System.Windows.Forms;

namespace CardioSysMshtml
{
    static class Opt
    {
        public static double Chaos = 0.2;
        public static int Seed = Environment.TickCount & 0x7FFFFFFF;
        public static bool Fast;
        public static string Data = "";
        public static string Page = "";
        public static Random Rng;

        public static void Parse(string[] args)
        {
            Data = FindUp(Path.Combine("data", "procedures.csv"));
            Page = FindUp(Path.Combine("mshtml", "page", "index.html"));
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

        // Walk up from the exe (bin/Release/net48) to the stress folder.
        static string FindUp(string rel)
        {
            string dir = AppDomain.CurrentDomain.BaseDirectory;
            for (int i = 0; i < 7 && dir != null; i++)
            {
                foreach (var cand in new[] { Path.Combine(dir, rel), Path.Combine(dir, "stress", rel) })
                    if (File.Exists(cand)) return cand;
                dir = Path.GetDirectoryName(dir.TrimEnd('\\', '/'));
            }
            return "";
        }
    }

    static class Log
    {
        const string Kind = "mshtml";
        static readonly string FilePath = Path.Combine(Path.GetTempPath(), "cardiosys", Kind + "-events.jsonl");
        static readonly JavaScriptSerializer Json = new JavaScriptSerializer();

        public static void Event(string ev, IDictionary<string, string> extra = null)
        {
            try
            {
                Directory.CreateDirectory(Path.GetDirectoryName(FilePath));
                var rec = new Dictionary<string, string>
                {
                    ["ts"] = DateTime.UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'", CultureInfo.InvariantCulture),
                    ["app"] = Kind,
                    ["event"] = ev
                };
                if (extra != null) foreach (var kv in extra) rec[kv.Key] = kv.Value;
                File.AppendAllText(FilePath, Json.Serialize(rec) + "\n", new UTF8Encoding(false));
            }
            catch
            {
                // best-effort log; never stop the app over it
            }
        }

        public static void Event(string ev, params string[] kv)
        {
            var d = new Dictionary<string, string>();
            for (int i = 0; i + 1 < kv.Length; i += 2) d[kv[i]] = kv[i + 1];
            Event(ev, d);
        }
    }

    static class Store
    {
        public static readonly List<Dictionary<string, string>> Procs = new List<Dictionary<string, string>>();

        public static bool Load(string file)
        {
            if (string.IsNullOrEmpty(file) || !File.Exists(file)) return false;
            var lines = File.ReadAllLines(file, Encoding.UTF8).Where(l => !string.IsNullOrWhiteSpace(l)).ToArray();
            if (lines.Length < 2) return false;
            var head = lines[0].Split(',');
            foreach (var line in lines.Skip(1))
            {
                var f = line.Split(',');
                var row = new Dictionary<string, string>();
                for (int i = 0; i < head.Length; i++) row[head[i]] = i < f.Length ? f[i] : "";
                Procs.Add(row);
            }
            return Procs.Count > 0;
        }

        public static Dictionary<string, string> Find(string procNo) =>
            Procs.FirstOrDefault(p => string.Equals(p["proc_no"], (procNo ?? "").Trim(), StringComparison.OrdinalIgnoreCase));

        // One page, Helvetica, ASCII only: the same small valid PDF the other builds write.
        public static byte[] MakePdf(Dictionary<string, string> r)
        {
            string G(string k) => r.TryGetValue(k, out var v) ? v : "";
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
                "Procedure no: " + G("proc_no"),
                "Patient: " + G("patient_name") + "   MRN: " + G("mrn") + "   DOB: " + G("dob") + "   Sex: " + G("sex"),
                "Procedure: " + G("procedure") + "   Date: " + G("proc_date"),
                "Cardiologist: " + G("cardiologist"),
                "",
                "LVEF: " + G("lvef") + "%   Aortic pressure: " + G("ao_pressure") + " mmHg",
                "LVEDP: " + G("lv_edp") + " mmHg   Cardiac output: " + G("cardiac_output") + " L/min",
                "Medications: " + G("medications").Replace(";", ", "),
                "",
                G("signed") == "Y" ? "Report status: signed" : "Report status: DRAFT (unsigned)"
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

    // window.external, as the page sees it. Every call is synchronous.
    [ComVisible(true)]
    public class Bridge
    {
        static readonly JavaScriptSerializer Json = new JavaScriptSerializer();
        readonly MainForm form;
        internal Bridge(MainForm f) { form = f; }

        public string config() => Json.Serialize(new Dictionary<string, object>
        {
            ["fast"] = Opt.Fast, ["chaos"] = Opt.Chaos, ["dataOk"] = Store.Procs.Count > 0,
            ["dataPath"] = Opt.Data, ["build"] = "MSHTML"
        });

        public double rand() => Opt.Rng.NextDouble();

        public void log(string ev, string json)
        {
            var extra = new Dictionary<string, string>();
            if (!string.IsNullOrEmpty(json))
                foreach (var kv in Json.Deserialize<Dictionary<string, object>>(json))
                    extra[kv.Key] = Convert.ToString(kv.Value, CultureInfo.InvariantCulture);
            Log.Event(ev, extra);
        }

        public string find(string procNo)
        {
            var r = Store.Find(procNo);
            return r == null ? "" : Json.Serialize(r);
        }

        public bool login(string user, string pass)
        {
            if (user == "cardio1" && pass == "Test-1234")
            {
                Log.Event("login_ok", "user", user);
                form.Status("Signed in: " + user);
                return true;
            }
            Log.Event("login_fail", "user", user);
            form.Message("Invalid user ID or password.", MessageBoxIcon.Error);
            return false;
        }

        public string message(string text) => form.Message(text, MessageBoxIcon.Information);

        public string save(string procNo) => form.Save(procNo) ?? "";
    }

    public class MainForm : Form
    {
        readonly WebBrowser web = new WebBrowser
        {
            Dock = DockStyle.Fill,
            IsWebBrowserContextMenuEnabled = false,
            AllowWebBrowserDrop = false
        };
        readonly ToolStripStatusLabel status = new ToolStripStatusLabel("Starting…") { Spring = true, TextAlign = System.Drawing.ContentAlignment.MiddleLeft };

        public MainForm()
        {
            Text = "CardioSys — Sign in";
            Width = 1180;
            Height = 780;
            StartPosition = FormStartPosition.CenterScreen;

            var menu = new MenuStrip();
            var file = new ToolStripMenuItem("&File");
            file.DropDownItems.Add(new ToolStripMenuItem("E&xit", null, (s, e) => Close()));
            var help = new ToolStripMenuItem("&Help");
            help.DropDownItems.Add(new ToolStripMenuItem("&About CardioSys", null, (s, e) =>
                MessageBox.Show(this, "CardioSys MSHTML test build. Synthetic data only.", "About CardioSys")));
            menu.Items.Add(file);
            menu.Items.Add(help);

            var bar = new StatusStrip();
            bar.Items.Add(status);

            Controls.Add(web);
            Controls.Add(menu);
            Controls.Add(bar);
            MainMenuStrip = menu;

            web.ObjectForScripting = new Bridge(this);
            web.DocumentTitleChanged += (s, e) => { if (!string.IsNullOrEmpty(web.DocumentTitle)) Text = web.DocumentTitle; };
            status.Text = "Connected · " + Store.Procs.Count + " procedures · synthetic data";
            Load += (s, e) => web.Navigate(new Uri(Opt.Page));
        }

        internal void Status(string text) => status.Text = text;

        internal string Message(string text, MessageBoxIcon icon)
        {
            Log.Event("dialog", "text", text, "kind", "native");
            MessageBox.Show(this, text, "CardioSys", MessageBoxButtons.OK, icon);
            Log.Event("dialog_answer", "text", text, "answer", "OK");
            return "OK";
        }

        internal string Save(string procNo)
        {
            var rec = Store.Find(procNo);
            using (var dlg = new SaveFileDialog
            {
                Title = "Save report as",
                FileName = procNo + "_cath_report.pdf",
                InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments),
                Filter = "PDF files (*.pdf)|*.pdf",
                OverwritePrompt = true
            })
            {
                if (rec == null || dlg.ShowDialog(this) != DialogResult.OK)
                {
                    Log.Event("save_cancel", "proc_no", procNo);
                    return null;
                }
                var bytes = Store.MakePdf(rec);
                File.WriteAllBytes(dlg.FileName, bytes);
                Log.Event("saved", "proc_no", procNo, "path", dlg.FileName, "bytes", bytes.Length.ToString(CultureInfo.InvariantCulture));
                status.Text = "Saved " + Path.GetFileName(dlg.FileName);
                return dlg.FileName;
            }
        }
    }

    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            Opt.Parse(args);
            Store.Load(Opt.Data);
            Log.Event("start", "seed", Opt.Seed.ToString(CultureInfo.InvariantCulture),
                      "chaos", Opt.Chaos.ToString("0.000", CultureInfo.InvariantCulture), "build", "mshtml",
                      "pid", System.Diagnostics.Process.GetCurrentProcess().Id.ToString(CultureInfo.InvariantCulture));
            if (string.IsNullOrEmpty(Opt.Page))
            {
                MessageBox.Show("Cannot find ../page/index.html next to this build.", "CardioSys");
                return 1;
            }
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainForm());
            return 0;
        }
    }
}
