// CardioSys core shared by the two MAUI builds (native controls and Blazor Hybrid): options,
// the synthetic procedure list, the JSONL event log, the one-page PDF and the shell's Save As.
// Same data, log fields and PDF as the WPF, WinUI, Uno and WebView2 builds (see ../../DESIGN.md).
// All data is synthetic. This is a test target, not medical software.

#nullable disable

using System.Diagnostics;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;

namespace CardioSys.Core;

public class ProcRow
{
    public string ProcNo = "", Mrn = "", PatientName = "", Dob = "", Sex = "", Procedure = "", ProcDate = "",
                  Cardiologist = "", Lvef = "", AoPressure = "", LvEdp = "", CardiacOutput = "", Medications = "",
                  MissingField = "", Signed = "";

    static string Cell(string s, int w) => (s ?? "").Length >= w ? s.Substring(0, w - 1) + " " : (s ?? "").PadRight(w);

    // The list shows this line (the same padded line as the Uno and Avalonia builds).
    public override string ToString() =>
        Cell(ProcNo, 16) + Cell(Mrn, 11) + Cell(PatientName, 24) + Cell(Procedure, 30) + Cell(ProcDate, 12) + Cardiologist;

    public string Line => ToString();
}

public static class Opt
{
    public static double Chaos = 0.2;
    public static int Seed = Environment.TickCount & 0x7FFFFFFF;
    public static bool Fast, NoIds;
    public static int Rows, CdpPort;
    public static string Data = "";
    public static Random Rng = new Random();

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
            else if (a == "--cdp-port" && i + 1 < args.Length)
                int.TryParse(args[++i], out CdpPort);
            else if (a == "--fast") Fast = true;
            else if (a == "--no-ids") NoIds = true;
        }
        Chaos = Math.Max(0, Math.Min(1, Chaos));
        Rng = new Random(Seed);
    }

    static string FindData()
    {
        string dir = AppContext.BaseDirectory;
        for (int i = 0; i < 10 && dir != null; i++)
        {
            foreach (var cand in new[] { Path.Combine(dir, "data", "procedures.csv"),
                                         Path.Combine(dir, "stress", "data", "procedures.csv") })
                if (File.Exists(cand)) return cand;
            dir = Path.GetDirectoryName(dir.TrimEnd('\\', '/'));
        }
        return "";
    }
}

public static class Log
{
    public static string Kind = "maui";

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

    static readonly object gate = new object();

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
            lock (gate) File.AppendAllText(Path.Combine(dir, Kind + "-events.jsonl"), sb.ToString(), new UTF8Encoding(false));
        }
        catch
        {
            // the log is best-effort; never stop the app over it
        }
    }

    public static void Start(string build) =>
        Event("start", "seed", Opt.Seed.ToString(CultureInfo.InvariantCulture),
              "chaos", Opt.Chaos.ToString("0.000", CultureInfo.InvariantCulture), "build", build,
              "pid", Environment.ProcessId.ToString(CultureInfo.InvariantCulture));
}

public static class Store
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
        Procs.FirstOrDefault(p => string.Equals(p.ProcNo, (procNo ?? "").Trim(), StringComparison.OrdinalIgnoreCase));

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

    // Save As, write the PDF, log it. Returns the path, or null when cancelled.
    public static string Export(ProcRow r)
    {
        string path = Native.SaveAs(Native.GetActiveWindow(), "Save report as", r.ProcNo + "_cath_report.pdf",
                                    Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments));
        if (path == null)
        {
            Log.Event("save_cancel", "proc_no", r.ProcNo);
            return null;
        }
        var pdf = MakePdf(r);
        File.WriteAllBytes(path, pdf);
        Log.Event("saved", "proc_no", r.ProcNo, "path", path, "bytes", pdf.Length.ToString(CultureInfo.InvariantCulture));
        return path;
    }
}

public static class Native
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

    // The shell's Save As (#32770), titled so the runner finds it. MAUI has no save picker of
    // its own; it asks "already exists. Replace it?" itself.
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
