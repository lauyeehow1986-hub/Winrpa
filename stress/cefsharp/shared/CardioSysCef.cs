// CardioSys — CefSharp builds of the synthetic cardiology-information-system test target: the same
// web page as the Electron and WebView2 builds (../electron/renderer), in Chromium Embedded
// Framework through CefSharp, hosted two ways:
//   - WinForms (CefSharp.WinForms.NETCore): a windowed browser, a real Chrome_WidgetWin HWND
//     inside the form. Chromium can bridge the page into UIA there.
//   - WPF (CefSharp.Wpf.NETCore): offscreen rendering. Chromium paints into a bitmap that WPF
//     shows as an Image; no HWND holds the page and UIA sees one opaque element.
// Two switches, the variants of the stress suite:
//   --cdp-port <n>  CefSettings.RemoteDebuggingPort = n. CDP exists only if the vendor turned it
//                   on; there is no environment variable that turns it on from outside, as there
//                   is for WebView2.
//   --a11y          --force-renderer-accessibility, so the page's accessibility tree is built
//                   from the start instead of when an assistive tool first asks for it.
// This file is the part both hosts share: options, event log, data, the PDF, the window.cis
// bridge, and the https://cardiosys.app scheme that serves the page. All data is synthetic.
// This is a test target, not medical software.

using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.Json;
using CefSharp;

namespace CardioSysCef
{
    public static class Opt
    {
        public static double Chaos = 0.2;
        public static int Seed = Environment.TickCount & 0x7FFFFFFF;
        public static bool Fast;
        public static bool A11y;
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
                else if (a == "--a11y")
                    A11y = true;
                else if (a == "--fast")
                    Fast = true;
            }
            Chaos = Math.Max(0, Math.Min(1, Chaos));
            Rng = new Random(Seed);
        }

        // Walk up from the exe (bin/Release/net10.0-windows/win-x64) to the stress folder.
        static string FindUp(string rel)
        {
            string dir = AppContext.BaseDirectory;
            for (int i = 0; i < 9 && dir != null; i++)
            {
                foreach (var cand in new[] { Path.Combine(dir, rel), Path.Combine(dir, "stress", rel) })
                    if (File.Exists(cand)) return cand;
                dir = Path.GetDirectoryName(dir.TrimEnd('\\', '/'));
            }
            return "";
        }

        // CEF settings both hosts share. Each build keeps its own profile under %TEMP%\cardiosys.
        public static void Apply(CefSettingsBase settings, string kind)
        {
            string root = Path.Combine(Path.GetTempPath(), "cardiosys", kind + "-cef");
            settings.RootCachePath = root;
            settings.CachePath = Path.Combine(root, "cache");
            settings.LogSeverity = LogSeverity.Disable;
            settings.PersistSessionCookies = false;
            if (CdpPort > 0) settings.RemoteDebuggingPort = CdpPort;
            if (A11y) settings.CefCommandLineArgs.Add("force-renderer-accessibility");
            settings.RegisterScheme(new CefCustomScheme
            {
                SchemeName = "https",
                DomainName = "cardiosys.app",
                SchemeHandlerFactory = new PageScheme()
            });
        }
    }

    public static class Log
    {
        public static string Kind = "cef";
        static string FilePath => Path.Combine(Path.GetTempPath(), "cardiosys", Kind + "-events.jsonl");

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

    public static class Store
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

    // https://cardiosys.app/ serves ../electron/renderer. index.html gets one extra script,
    // cefbridge.js, ahead of app.js: the page's CSP is script-src 'self', so the bridge has to
    // come from the page's own origin, and loading it as a file means it is in place before
    // app.js runs (no race with injecting it from the browser process).
    sealed class PageScheme : ISchemeHandlerFactory
    {
        public IResourceHandler Create(IBrowser browser, IFrame frame, string schemeName, IRequest request)
        {
            var uri = new Uri(request.Url);
            string name = uri.AbsolutePath.TrimStart('/');
            if (name == "") name = "index.html";
            if (name == "cefbridge.js")
                return ResourceHandler.FromString(Bridge.Script, Encoding.UTF8, false, "text/javascript");
            string path = Path.GetFullPath(Path.Combine(Opt.Renderer, name.Replace('/', Path.DirectorySeparatorChar)));
            if (!path.StartsWith(Path.GetFullPath(Opt.Renderer), StringComparison.OrdinalIgnoreCase) || !File.Exists(path))
                return ResourceHandler.ForErrorMessage("Not found", System.Net.HttpStatusCode.NotFound);
            string mime = Cef.GetMimeType(Path.GetExtension(path).TrimStart('.'));
            if (name == "index.html")
            {
                string html = File.ReadAllText(path, Encoding.UTF8)
                    .Replace("<script src=\"app.js\"></script>", "<script src=\"cefbridge.js\"></script>\n  <script src=\"app.js\"></script>");
                return ResourceHandler.FromString(html, Encoding.UTF8, false, "text/html");
            }
            return ResourceHandler.FromByteArray(File.ReadAllBytes(path), mime);
        }
    }

    // What each host supplies to the bridge: its UI thread and its native dialogs.
    public interface IHostUi
    {
        void Post(Action action);
        void ShowMessage(string text, bool error);
        string AskSavePath(string fileName);   // null if cancelled
        void SetStatus(string text);
    }

    // window.cis, as the Electron preload exposes it: calls go out by CefSharp.PostMessage and
    // replies come back by ExecuteScriptAsync. Everything runs on the host's UI thread, in order.
    public sealed class Bridge
    {
        public const string Script = @"(() => {
  let seq = 0; const pending = new Map();
  window.__cisReply = (id, result) => {
    const done = pending.get(id);
    if (done) { pending.delete(id); done(result); }
  };
  const call = (method, ...args) => new Promise((resolve) => {
    const id = ++seq; pending.set(id, resolve);
    CefSharp.PostMessage(JSON.stringify({ id, method, args }));
  });
  window.cis = {
    config: () => call('config'), rand: () => call('rand'),
    log: (event, extra) => call('log', event, extra || {}),
    find: (procNo) => call('find', procNo), login: (u, p) => call('login', u, p),
    message: (text, buttons) => call('message', text, buttons || ['OK']),
    save: (procNo) => call('save', procNo),
  };
})();";

        readonly IWebBrowser web;
        readonly IHostUi ui;
        readonly string build;

        public Bridge(IWebBrowser web, IHostUi ui, string build)
        {
            this.web = web;
            this.ui = ui;
            this.build = build;
            web.JavascriptMessageReceived += (s, e) =>
            {
                string json = e.Message as string;
                if (json != null) ui.Post(() => Handle(json));
            };
        }

        void Reply(int id, object result) =>
            web.ExecuteScriptAsync("window.__cisReply(" + id.ToString(CultureInfo.InvariantCulture) + ", " + JsonSerializer.Serialize(result) + ")");

        void Handle(string json)
        {
            using var doc = JsonDocument.Parse(json);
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
                        ["dataPath"] = Opt.Data, ["build"] = build
                    });
                    break;
                case "rand":
                    Reply(id, Opt.Rng.NextDouble());
                    break;
                case "find":
                    Reply(id, Store.Find(Arg(0)));
                    break;
                case "log":
                    var extra = new Dictionary<string, string>();
                    if (args.Length > 1 && args[1].ValueKind == JsonValueKind.Object)
                        foreach (var p in args[1].EnumerateObject())
                            extra[p.Name] = p.Value.ValueKind == JsonValueKind.String ? p.Value.GetString() : p.Value.GetRawText();
                    Log.Event(Arg(0), extra);
                    Reply(id, null);
                    break;
                case "login":
                    if (Arg(0) == "cardio1" && Arg(1) == "Test-1234")
                    {
                        Log.Event("login_ok", "user", Arg(0));
                        ui.SetStatus("Signed in: " + Arg(0));
                        Reply(id, true);
                    }
                    else
                    {
                        Log.Event("login_fail", "user", Arg(0));
                        Message("Invalid user ID or password.", true);
                        Reply(id, false);
                    }
                    break;
                case "message":
                    Message(Arg(0), false);
                    Reply(id, "OK");
                    break;
                case "save":
                    Reply(id, Save(Arg(0)));
                    break;
                default:
                    Reply(id, null);
                    break;
            }
        }

        void Message(string text, bool error)
        {
            Log.Event("dialog", "text", text, "kind", "native");
            ui.ShowMessage(text, error);
            Log.Event("dialog_answer", "text", text, "answer", "OK");
        }

        string Save(string procNo)
        {
            var rec = Store.Find(procNo);
            string file = rec == null ? null : ui.AskSavePath(procNo + "_cath_report.pdf");
            if (file == null)
            {
                Log.Event("save_cancel", "proc_no", procNo);
                return null;
            }
            var bytes = Store.MakePdf(rec);
            File.WriteAllBytes(file, bytes);
            Log.Event("saved", "proc_no", procNo, "path", file, "bytes", bytes.Length.ToString(CultureInfo.InvariantCulture));
            ui.SetStatus("Saved " + Path.GetFileName(file));
            return file;
        }

        public static void LogStart(string build) =>
            Log.Event("start", "seed", Opt.Seed.ToString(CultureInfo.InvariantCulture),
                      "chaos", Opt.Chaos.ToString("0.000", CultureInfo.InvariantCulture), "build", build,
                      "cdp_port", Opt.CdpPort.ToString(CultureInfo.InvariantCulture), "a11y", Opt.A11y ? "1" : "0",
                      "pid", Environment.ProcessId.ToString(CultureInfo.InvariantCulture));
    }
}
