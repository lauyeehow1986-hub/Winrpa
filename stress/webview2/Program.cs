// CardioSys — WinForms + WebView2 build of the synthetic cardiology-information-system test target.
// The commonest shape of a "modern" hospital desktop client: a .NET WinForms shell (menu, status
// bar, native dialogs) around an embedded Edge WebView2 that renders the web UI. The page is the
// very same renderer the Electron build loads (../electron/renderer), mapped to a virtual host,
// so the two builds differ only in what hosts the page. What that gives winrpa:
//   - The page lives in msedgewebview2.exe child processes, inside a window owned by
//     CardioSysWebView2.exe: UIA elements and the window that holds them have different pids.
//   - CDP only if someone opens the port: --cdp-port <n> here, or the
//     WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS environment variable, which WebView2 always honours.
//   - Message boxes and Save As are native WinForms dialogs; .NET asks "already exists, replace?"
//     itself, in a message box captioned with the Save As dialog's title.
// All data is synthetic. This is a test target, not medical software.

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace CardioSysWebView2
{
    static class Opt
    {
        public static double Chaos = 0.2;
        public static int Seed = Environment.TickCount & 0x7FFFFFFF;
        public static bool Fast;
        public static int CdpPort;
        public static string Data = "";
        public static string Renderer = "";
        public static Random Rng;

        public static void Parse(string[] args)
        {
            Data = FindUp(Path.Combine("data", "procedures.csv"));
            Renderer = Path.GetDirectoryName(FindUp(Path.Combine("electron", "renderer", "index.html")) ?? "") ?? "";
            for (int i = 0; i < args.Length; i++)
            {
                string a = args[i];
                if (a == "--chaos" && i + 1 < args.Length)
                    double.TryParse(args[++i], NumberStyles.Float, CultureInfo.InvariantCulture, out Chaos);
                else if (a == "--seed" && i + 1 < args.Length)
                    int.TryParse(args[++i], out Seed);
                else if (a == "--data" && i + 1 < args.Length)
                    Data = args[++i];
                else if (a == "--cdp-port" && i + 1 < args.Length)
                    int.TryParse(args[++i], out CdpPort);
                else if (a == "--fast")
                    Fast = true;
            }
            Chaos = Math.Max(0, Math.Min(1, Chaos));
            Rng = new Random(Seed);
        }

        // Walk up from the exe (bin/Release/net10.0-windows) to the stress folder.
        static string FindUp(string rel)
        {
            string dir = AppContext.BaseDirectory;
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
        const string Kind = "webview2";
        static readonly string FilePath = Path.Combine(Path.GetTempPath(), "cardiosys", Kind + "-events.jsonl");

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
                File.AppendAllText(FilePath, JsonSerializer.Serialize(rec) + "\n", new UTF8Encoding(false));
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

    class MainForm : Form
    {
        // window.cis, as the Electron preload exposes it, over chrome.webview.postMessage.
        const string Bridge = @"(() => {
  let seq = 0; const pending = new Map();
  window.chrome.webview.addEventListener('message', (e) => {
    const m = e.data; const done = pending.get(m.id);
    if (done) { pending.delete(m.id); done(m.result); }
  });
  const call = (method, ...args) => new Promise((resolve) => {
    const id = ++seq; pending.set(id, resolve);
    window.chrome.webview.postMessage({ id, method, args });
  });
  window.cis = {
    config: () => call('config'), rand: () => call('rand'),
    log: (event, extra) => call('log', event, extra || {}),
    find: (procNo) => call('find', procNo), login: (u, p) => call('login', u, p),
    message: (text, buttons) => call('message', text, buttons || ['OK']),
    save: (procNo) => call('save', procNo),
  };
})();";

        readonly WebView2 web = new WebView2 { Dock = DockStyle.Fill };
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
                MessageBox.Show(this, "CardioSys WebView2 test build. Synthetic data only.", "About CardioSys")));
            menu.Items.Add(file);
            menu.Items.Add(help);

            var bar = new StatusStrip();
            bar.Items.Add(status);

            Controls.Add(web);
            Controls.Add(menu);
            Controls.Add(bar);
            MainMenuStrip = menu;

            Load += async (s, e) => await StartWeb();
        }

        async System.Threading.Tasks.Task StartWeb()
        {
            var options = new CoreWebView2EnvironmentOptions();
            if (Opt.CdpPort > 0) options.AdditionalBrowserArguments = "--remote-debugging-port=" + Opt.CdpPort;
            string profile = Path.Combine(Path.GetTempPath(), "cardiosys", "webview2-profile");
            var env = await CoreWebView2Environment.CreateAsync(null, profile, options);
            await web.EnsureCoreWebView2Async(env);
            var core = web.CoreWebView2;
            core.Settings.AreDefaultContextMenusEnabled = false;
            core.Settings.IsStatusBarEnabled = false;
            core.DocumentTitleChanged += (s, e) => Text = core.DocumentTitle;
            core.WebMessageReceived += OnMessage;
            await core.AddScriptToExecuteOnDocumentCreatedAsync(Bridge);
            core.SetVirtualHostNameToFolderMapping("cardiosys.app", Opt.Renderer, CoreWebView2HostResourceAccessKind.DenyCors);
            status.Text = "Connected · " + Store.Procs.Count + " procedures · synthetic data";
            core.Navigate("https://cardiosys.app/index.html");
        }

        void Reply(int id, object result) =>
            web.CoreWebView2.PostWebMessageAsJson(JsonSerializer.Serialize(new Dictionary<string, object> { ["id"] = id, ["result"] = result }));

        void OnMessage(object sender, CoreWebView2WebMessageReceivedEventArgs e)
        {
            using var doc = JsonDocument.Parse(e.WebMessageAsJson);
            var root = doc.RootElement;
            int id = root.GetProperty("id").GetInt32();
            string method = root.GetProperty("method").GetString();
            var args = root.GetProperty("args").EnumerateArray().Select(a => a.Clone()).ToArray();
            string Arg(int i) => i < args.Length && args[i].ValueKind == JsonValueKind.String ? args[i].GetString() : "";

            switch (method)
            {
                case "config":
                    Reply(id, new Dictionary<string, object>
                    {
                        ["fast"] = Opt.Fast, ["chaos"] = Opt.Chaos, ["dataOk"] = Store.Procs.Count > 0,
                        ["dataPath"] = Opt.Data, ["build"] = "WebView2"
                    });
                    return;
                case "rand":
                    Reply(id, Opt.Rng.NextDouble());
                    return;
                case "find":
                    Reply(id, Store.Find(Arg(0)));
                    return;
                case "log":
                    var extra = new Dictionary<string, string>();
                    if (args.Length > 1 && args[1].ValueKind == JsonValueKind.Object)
                        foreach (var p in args[1].EnumerateObject())
                            extra[p.Name] = p.Value.ValueKind == JsonValueKind.String ? p.Value.GetString() : p.Value.GetRawText();
                    Log.Event(Arg(0), extra);
                    Reply(id, null);
                    return;
            }

            // Modal dialogs must not run inside a WebView2 event handler (a nested message loop
            // there can deadlock the control), so post them to run after the handler returns.
            BeginInvoke(new Action(() =>
            {
                switch (method)
                {
                    case "login":
                        if (Arg(0) == "cardio1" && Arg(1) == "Test-1234")
                        {
                            Log.Event("login_ok", "user", Arg(0));
                            status.Text = "Signed in: " + Arg(0);
                            Reply(id, true);
                        }
                        else
                        {
                            Log.Event("login_fail", "user", Arg(0));
                            Message("Invalid user ID or password.", MessageBoxIcon.Error);
                            Reply(id, false);
                        }
                        break;
                    case "message":
                        Reply(id, Message(Arg(0), MessageBoxIcon.Information));
                        break;
                    case "save":
                        Reply(id, Save(Arg(0)));
                        break;
                    default:
                        Reply(id, null);
                        break;
                }
            }));
        }

        string Message(string text, MessageBoxIcon icon)
        {
            Log.Event("dialog", "text", text, "kind", "native");
            MessageBox.Show(this, text, "CardioSys", MessageBoxButtons.OK, icon);
            Log.Event("dialog_answer", "text", text, "answer", "OK");
            return "OK";
        }

        string Save(string procNo)
        {
            var rec = Store.Find(procNo);
            using var dlg = new SaveFileDialog
            {
                Title = "Save report as",
                FileName = procNo + "_cath_report.pdf",
                InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments),
                Filter = "PDF files (*.pdf)|*.pdf",
                OverwritePrompt = true
            };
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

    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            Opt.Parse(args);
            Store.Load(Opt.Data);
            Log.Event("start", "seed", Opt.Seed.ToString(CultureInfo.InvariantCulture),
                      "chaos", Opt.Chaos.ToString("0.000", CultureInfo.InvariantCulture), "build", "webview2",
                      "pid", Environment.ProcessId.ToString(CultureInfo.InvariantCulture));
            if (string.IsNullOrEmpty(Opt.Renderer) || !Directory.Exists(Opt.Renderer))
            {
                MessageBox.Show("Cannot find ../electron/renderer next to this build.", "CardioSys");
                return 1;
            }
            Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            Application.Run(new MainForm());
            return 0;
        }
    }
}
