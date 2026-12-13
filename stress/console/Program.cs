// CardioSys — Console: a line-oriented menu loop, the console twin of the Textual build.
//
// Like a classic in-house terminal tool it clears the screen, prints a menu and reads a line or a
// key. There is nothing to click: a robot reads the screen through the terminal's UIA TextPattern
// and answers with keystrokes. The window belongs to the terminal host (conhost.exe, or Windows
// Terminal), not to this process. Same data, event log format and PDF as the other builds
// (see ../DESIGN.md).
//
// Run:  CardioSysConsole.exe [--chaos 0.2] [--seed N] [--fast] [--data path]
// Log:  %TEMP%\cardiosys\console-events.jsonl
// All data is synthetic. This is a test target, not medical software.

using System.Text;

static class Program
{
    const string Kind = "console";
    const string Title = "CardioSys — Console";
    static readonly string[] Tabs = { "Summary", "Procedure", "Haemodynamics", "Medications", "Reports" };
    const int Meds = 3, Reports = 4;

    static double chaos = 0.2;
    static int seed = Environment.TickCount & 0x7FFFFFFF;
    static bool fast;
    static string data = "";
    static Random rng = new();
    static List<Dictionary<string, string>> procs = new();
    static string status = "";

    static int Main(string[] args)
    {
        Console.OutputEncoding = Encoding.UTF8;
        Console.InputEncoding = Encoding.UTF8;
        for (int i = 0; i < args.Length; i++)
        {
            string? next = i + 1 < args.Length ? args[i + 1] : null;
            if (args[i] == "--chaos" && next != null) { chaos = double.Parse(next, System.Globalization.CultureInfo.InvariantCulture); i++; }
            else if (args[i] == "--seed" && next != null) { seed = int.Parse(next); i++; }
            else if (args[i] == "--data" && next != null) { data = next; i++; }
            else if (args[i] == "--fast") fast = true;
        }
        chaos = Math.Clamp(chaos, 0, 1);
        rng = new Random(seed);
        if (data == "") data = FindData();
        Log("start", ("seed", seed.ToString()), ("chaos", chaos.ToString("0.000", System.Globalization.CultureInfo.InvariantCulture)),
            ("build", "console"), ("pid", Environment.ProcessId.ToString()),
            ("host", Environment.GetEnvironmentVariable("WT_SESSION") != null ? "wt" : "conhost"),
            ("dotnet", Environment.Version.ToString()));
        if (!Load(data)) { Console.WriteLine("Could not load the procedure list (data/procedures.csv)."); return 1; }
        try
        {
            SignIn();
            Splash();
            Console.Title = Title;
            HomeLoop();
        }
        catch (EndOfStreamException) { }
        return 0;
    }

    // ---- sign in, splash
    static void SignIn()
    {
        Console.Title = "CardioSys — Sign in";
        while (true)
        {
            Console.Clear();
            Console.WriteLine("CardioSys");
            Console.WriteLine("Cardiology Information System (synthetic test build)");
            Console.WriteLine();
            Console.WriteLine("Sign in");
            Console.Write("User ID: ");
            string user = ReadLine().Trim();
            Console.Write("Password: ");
            string pw = ReadSecret();
            if (user == "cardio1" && pw == "Test-1234")   // synthetic test account
            {
                Log("login_ok", ("user", user));
                return;
            }
            Log("login_fail", ("user", user));
            Ask("Wrong user ID or password.", false);
        }
    }

    static void Splash()
    {
        Console.Title = "CardioSys — Loading";
        Console.Clear();
        Console.WriteLine("CardioSys");
        Console.WriteLine("Loading worklists and reference data...");
        int total = fast ? 300 : (int)(2000 + rng.NextDouble() * 4000);
        int steps = Math.Max(1, total / 50);
        Console.Write("[");
        int shown = 0;
        for (int i = 1; i <= steps; i++)
        {
            Thread.Sleep(50);
            int want = i * 40 / steps;
            for (; shown < want; shown++) Console.Write("#");
        }
        Console.WriteLine("]");
    }

    // ---- home: search
    static void HomeLoop()
    {
        status = "Ready. Enter a procedure number.";
        while (true)
        {
            Console.Clear();
            Header();
            Console.WriteLine("Procedure search");
            Console.WriteLine("Find a catheterisation procedure by its number, e.g. CP-2026-0001.");
            Console.WriteLine();
            Console.WriteLine("Status: " + status);
            Console.Write("Procedure no.: ");
            string q = ReadLine().Trim();
            if (q == "") continue;
            Log("search", ("proc_no", q));
            Console.WriteLine("Searching...");
            Thread.Sleep(fast ? 50 : (int)(300 + rng.NextDouble() * 900));
            var r = procs.FirstOrDefault(p => string.Equals(p["proc_no"], q, StringComparison.OrdinalIgnoreCase));
            if (r == null)
            {
                status = "No match.";
                Ask("No procedure found for " + q + ".", false);
                continue;
            }
            Console.WriteLine();
            Console.WriteLine(Row("Procedure no.", "MRN", "Patient", "Procedure", "Date", "Cardiologist"));
            Console.WriteLine(Row(r["proc_no"], r["mrn"], r["patient_name"], r["procedure"], r["proc_date"], r["cardiologist"]));
            Console.WriteLine();
            Console.WriteLine("1 procedure found.");
            Console.Write("[O] Open   [H] Home  > ");
            char c = ReadChoice("OH");
            if (c == 'O') Record(r);
            status = "Ready. Enter a procedure number.";
        }
    }

    static string Row(params string[] v) =>
        string.Format("  {0,-14}{1,-10}{2,-18}{3,-24}{4,-12}{5}", v[0], v[1], v[2], v[3], v[4], v[5]);

    static void Header()
    {
        Console.WriteLine(Title);
        Console.WriteLine(new string('=', 60));
    }

    // ---- record: tabs, export, home
    static void Record(Dictionary<string, string> r)
    {
        Log("open", ("proc_no", r["proc_no"]));
        int tab = 0;
        status = "Record open: " + r["proc_no"];
        while (true)
        {
            Console.Clear();
            Header();
            Console.WriteLine($"{r["patient_name"]}   MRN {r["mrn"]}   DOB {r["dob"]}   {r["sex"]}   |   {r["proc_no"]}");
            Console.WriteLine("[1] Summary  [2] Procedure  [3] Haemodynamics  [4] Medications  [5] Reports  [E] Export PDF  [H] Home");
            Console.WriteLine();
            Console.WriteLine("---- " + Tabs[tab] + " ----");
            foreach (var line in TabLines(r, tab)) Console.WriteLine("  " + line);
            Console.WriteLine();
            Console.WriteLine("Status: " + status);
            Console.Write("Choice > ");
            char c = ReadChoice("12345EH");
            if (c >= '1' && c <= '5')
            {
                int t = c - '1';
                if (t == tab) continue;
                if (t == Reports && tab == Meds && r["missing_field"] != "" &&
                    !Ask($"Record not filled: {r["missing_field"]} is missing. Continue anyway?", true)) continue;
                if (Chance()) Ask("Session will expire in 5 minutes.", false);
                tab = t;
                Log("tab", ("proc_no", r["proc_no"]), ("tab", Tabs[t]));
                status = "Record open: " + r["proc_no"];
            }
            else if (c == 'E')
            {
                if (tab != Reports) { status = "Open the Reports tab to export."; continue; }
                Export(r);
            }
            else
            {
                Log("home");
                return;
            }
        }
    }

    static IEnumerable<string> TabLines(Dictionary<string, string> r, int t)
    {
        string mf = r["missing_field"];
        (string, string)[] rows;
        if (t == 0)
            rows = new[] { ("Patient", r["patient_name"]), ("MRN", r["mrn"]), ("Date of birth", r["dob"]), ("Sex", r["sex"]),
                           ("Report", r["signed"] == "Y" ? "Signed" : "Unsigned draft") };
        else if (t == 1)
            rows = new[] { ("Procedure", r["procedure"]), ("Date", r["proc_date"]), ("Cardiologist", r["cardiologist"]),
                           ("Access site", mf == "Access site" ? "" : "Right radial") };
        else if (t == 2)
            rows = new[] { ("LVEF (%)", r["lvef"]), ("Aortic pressure (mmHg)", r["ao_pressure"]), ("LVEDP (mmHg)", r["lv_edp"]),
                           ("Cardiac output (L/min)", r["cardiac_output"]),
                           ("Fluoroscopy time", mf == "Fluoroscopy time" ? "" : "8.4 min"),
                           ("Contrast volume", mf == "Contrast volume" ? "" : "120 mL") };
        else if (t == 3)
            rows = r["medications"].Split(';').Select(m => ("Medication", m.Trim())).ToArray();
        else
        {
            return new[] { "Documents",
                           $"  {r["proc_no"]}_cath_report.pdf  ({(r["signed"] == "Y" ? "signed" : "draft")})",
                           "  Consent form (scanned)", "  Discharge letter (pending)", "",
                           "Press E to export the catheterisation report as PDF." };
        }
        return rows.Select(kv => string.Format("{0,-26} {1}", kv.Item1, kv.Item2 == "" ? "-" : kv.Item2));
    }

    static void Export(Dictionary<string, string> r)
    {
        if (r["signed"] != "Y" && !Ask("Unsigned report. Export a draft copy?", true)) return;
        if (Chance()) Ask("Session will expire in 5 minutes.", false);
        string initial = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments), r["proc_no"] + "_cath_report.pdf");
        Log("dialog", ("text", "Save report as"), ("kind", "saveas"));
        while (true)
        {
            Console.WriteLine();
            Console.WriteLine("Save report as");
            Console.WriteLine("Default: " + initial);
            Console.Write("File name (Enter = default, - = cancel): ");
            string path = ReadLine().Trim();
            if (path == "-") { Log("save_cancel", ("proc_no", r["proc_no"])); status = "Export cancelled."; return; }
            if (path == "") path = initial;
            path = Path.GetFullPath(path);
            if (!path.EndsWith(".pdf", StringComparison.OrdinalIgnoreCase)) path += ".pdf";
            if (File.Exists(path) && !Ask(Path.GetFileName(path) + " already exists. Replace it?", true)) continue;
            try
            {
                byte[] pdf = MakePdf(r);
                Directory.CreateDirectory(Path.GetDirectoryName(path)!);
                File.WriteAllBytes(path + ".part", pdf);
                File.Move(path + ".part", path, true);
                Log("saved", ("proc_no", r["proc_no"]), ("path", path), ("bytes", pdf.Length.ToString()));
                status = "Saved " + Path.GetFileName(path);
            }
            catch (Exception e) when (e is IOException || e is UnauthorizedAccessException)
            {
                Ask("Could not write " + path + ".", false);
            }
            return;
        }
    }

    // ---- prompts and input
    // A warning is printed as a box under the current screen and answered with a key.
    static bool Ask(string text, bool yesNo)
    {
        Log("dialog", ("text", text), ("kind", "prompt"));
        int w = Math.Max(text.Length, 40) + 2;
        Console.WriteLine();
        Console.WriteLine("  +" + new string('-', w) + "+");
        Console.WriteLine("  | " + "CardioSys".PadRight(w - 1) + "|");
        Console.WriteLine("  | " + text.PadRight(w - 1) + "|");
        Console.WriteLine("  | " + (yesNo ? "[Y] Yes   [N] No" : "[Enter] OK").PadRight(w - 1) + "|");
        Console.WriteLine("  +" + new string('-', w) + "+");
        Console.Write("  > ");
        string answer;
        if (yesNo) answer = ReadChoice("YN") == 'Y' ? "Yes" : "No";
        else
        {
            while (ReadKey().Key != ConsoleKey.Enter) { }
            Console.WriteLine();
            answer = "OK";
        }
        Log("dialog_answer", ("text", text), ("answer", answer));
        return answer != "No";
    }

    static ConsoleKeyInfo ReadKey()
    {
        try { return Console.ReadKey(true); }
        catch (InvalidOperationException) { throw new EndOfStreamException(); }
    }

    static char ReadChoice(string allowed)
    {
        while (true)
        {
            char c = char.ToUpperInvariant(ReadKey().KeyChar);
            if (allowed.IndexOf(c) >= 0) { Console.WriteLine(c); return c; }
        }
    }

    static string ReadLine() => Console.ReadLine() ?? throw new EndOfStreamException();

    static string ReadSecret()
    {
        var sb = new StringBuilder();
        while (true)
        {
            var k = ReadKey();
            if (k.Key == ConsoleKey.Enter) { Console.WriteLine(); return sb.ToString(); }
            if (k.Key == ConsoleKey.Backspace) { if (sb.Length > 0) { sb.Length--; Console.Write("\b \b"); } continue; }
            if (k.KeyChar >= ' ') { sb.Append(k.KeyChar); Console.Write('*'); }
        }
    }

    static bool Chance() => chaos > 0 && rng.NextDouble() < chaos;

    // ---- data, log, PDF
    static string FindData()
    {
        for (var d = new DirectoryInfo(AppContext.BaseDirectory); d != null; d = d.Parent)
        {
            string p = Path.Combine(d.FullName, "data", "procedures.csv");
            if (File.Exists(p)) return p;
        }
        return "";
    }

    static bool Load(string path)
    {
        if (path == "" || !File.Exists(path)) return false;
        var lines = File.ReadAllLines(path, Encoding.UTF8);
        var head = lines[0].Split(',');
        foreach (var l in lines.Skip(1))
        {
            if (l.Trim() == "") continue;
            var v = l.Split(',');
            var d = new Dictionary<string, string>();
            for (int i = 0; i < head.Length; i++) d[head[i]] = i < v.Length ? v[i] : "";
            procs.Add(d);
        }
        return procs.Count > 0;
    }

    static void Log(string ev, params (string, string)[] kv)
    {
        try
        {
            string dir = Path.Combine(Environment.GetEnvironmentVariable("TEMP") ?? ".", "cardiosys");
            Directory.CreateDirectory(dir);
            var sb = new StringBuilder();
            sb.Append("{\"ts\":\"").Append(DateTime.UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'"))
              .Append("\",\"app\":\"").Append(Kind).Append("\",\"event\":").Append(Json(ev));
            foreach (var (k, v) in kv) sb.Append(',').Append(Json(k)).Append(':').Append(Json(v));
            sb.Append("}\n");
            File.AppendAllText(Path.Combine(dir, Kind + "-events.jsonl"), sb.ToString(), new UTF8Encoding(false));
        }
        catch (IOException) { }   // best-effort
    }

    static string Json(string s)
    {
        var sb = new StringBuilder("\"");
        foreach (char c in s)
        {
            if (c == '"' || c == '\\') sb.Append('\\').Append(c);
            else if (c < ' ') sb.AppendFormat("\\u{0:x4}", (int)c);
            else sb.Append(c);
        }
        return sb.Append('"').ToString();
    }

    static string[] ReportLines(Dictionary<string, string> r) => new[]
    {
        "CardioSys - Cardiac Catheterisation Report",
        "SYNTHETIC TEST DATA - NOT A REAL PATIENT",
        "",
        "Procedure no: " + r["proc_no"],
        $"Patient: {r["patient_name"]}   MRN: {r["mrn"]}   DOB: {r["dob"]}   Sex: {r["sex"]}",
        $"Procedure: {r["procedure"]}   Date: {r["proc_date"]}",
        "Cardiologist: " + r["cardiologist"],
        "",
        $"LVEF: {r["lvef"]}%   Aortic pressure: {r["ao_pressure"]} mmHg",
        $"LVEDP: {r["lv_edp"]} mmHg   Cardiac output: {r["cardiac_output"]} L/min",
        "Medications: " + r["medications"].Replace(";", ", "),
        "",
        r["signed"] == "Y" ? "Report status: signed" : "Report status: DRAFT (unsigned)",
    };

    static byte[] MakePdf(Dictionary<string, string> r)
    {
        static string Esc(string s)
        {
            var sb = new StringBuilder();
            foreach (char c in s)
            {
                if (c < 32 || c > 126) sb.Append('?');
                else if (c == '(' || c == ')' || c == '\\') sb.Append('\\').Append(c);
                else sb.Append(c);
            }
            return sb.ToString();
        }
        string content = "BT /F1 11 Tf 50 790 Td 16 TL\n" + string.Concat(ReportLines(r).Select(l => $"({Esc(l)}) Tj T*\n")) + "ET\n";
        string[] objs =
        {
            "<< /Type /Catalog /Pages 2 0 R >>",
            "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
            "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
            $"<< /Length {content.Length} >>\nstream\n{content}endstream",
        };
        var pdf = new StringBuilder("%PDF-1.4\n");
        var offs = new List<int>();
        for (int i = 0; i < objs.Length; i++)
        {
            offs.Add(pdf.Length);
            pdf.Append($"{i + 1} 0 obj\n{objs[i]}\nendobj\n");
        }
        int xref = pdf.Length;
        pdf.Append($"xref\n0 {objs.Length + 1}\n0000000000 65535 f \n");
        foreach (int o in offs) pdf.Append(o.ToString("D10")).Append(" 00000 n \n");
        pdf.Append($"trailer\n<< /Size {objs.Length + 1} /Root 1 0 R >>\nstartxref\n{xref}\n%%EOF\n");
        return Encoding.ASCII.GetBytes(pdf.ToString());
    }
}
