#nullable disable

using Microsoft.AspNetCore.Components;
using Microsoft.AspNetCore.Components.Web;
using CardioSys.Core;

namespace CardioSysMauiBlazor.Components;

public partial class CardioApp
{
    static readonly string[] Tabs = { "Summary", "Procedure", "Haemodynamics", "Medications", "Reports" };

    string view = "login", who = "", user = "", pass = "", query = "", splashStep = "Connecting to procedure database";
    int barPct;
    bool searching, rowSelected, busy;
    ProcRow hit, current;
    string currentTab = "Summary";
    Dictionary<string, string> ids = new Dictionary<string, string>();
    ElementReference userRef, passRef, queryRef;

    string modalText;
    string[] modalButtons = Array.Empty<string>();
    string[] modalIds = Array.Empty<string>();
    TaskCompletionSource<string> modalDone;

    static string Rid() => "btn-" + Guid.NewGuid().ToString("N").Substring(0, 7);

    static MarkupString Field(ProcRow r, string name, string value) =>
        new MarkupString(r.MissingField == name ? "<i class=\"missing\">not recorded</i>" : System.Net.WebUtility.HtmlEncode(value));

    protected override async Task OnAfterRenderAsync(bool firstRender)
    {
        if (!firstRender) return;
        if (Store.Procs.Count == 0) await Modal("Procedure data not found. Start with --data <procedures.csv>.", "OK");
        await Focus(userRef);
    }

    static async Task Focus(ElementReference el)
    {
        try { await el.FocusAsync(); } catch { }
    }

    // In-page modal: resolves with the label of the button pressed.
    Task<string> Modal(string text, params string[] buttons)
    {
        Log.Event("dialog", "text", text, "kind", "in-page");
        modalDone = new TaskCompletionSource<string>();
        modalText = text;
        modalButtons = buttons;
        modalIds = buttons.Select(_ => Rid()).ToArray();
        StateHasChanged();
        return modalDone.Task;
    }

    void Answer(string label)
    {
        string text = modalText;
        modalText = null;
        modalButtons = Array.Empty<string>();
        Log.Event("dialog_answer", "text", text, "answer", label);
        modalDone?.TrySetResult(label);
    }

    async Task MaybeSessionWarning()
    {
        if (Opt.Chaos > 0 && Opt.Rng.NextDouble() < Opt.Chaos)
            await HostBridge.Message("Session will expire in 5 minutes.");
    }

    async Task PassKey(KeyboardEventArgs e)
    {
        if (e.Key == "Enter") await DoLogin();
    }

    async Task DoLogin()
    {
        if (view != "login") return;
        string u = user.Trim();
        if (!await HostBridge.Login(u, pass))
        {
            pass = "";
            await Focus(passRef);
            return;
        }
        who = "Signed in: " + u;
        view = "splash";
        HostBridge.SetTitle("CardioSys — Loading");
        int total = Opt.Fast ? 300 : 2000 + (int)(Opt.Rng.NextDouble() * 4000);
        string[] steps = { "Connecting to procedure database", "Loading worklists", "Checking report signatures", "Starting" };
        var t0 = DateTime.UtcNow;
        double el;
        while ((el = (DateTime.UtcNow - t0).TotalMilliseconds) < total)
        {
            double f = el / total;
            barPct = (int)Math.Round(f * 100);
            splashStep = steps[Math.Min(steps.Length - 1, (int)Math.Floor(f * steps.Length))];
            StateHasChanged();
            await Task.Delay(50);
        }
        HostBridge.SetTitle(HostBridge.MainTitle);
        await GoHome();
    }

    async Task GoHome()
    {
        current = null;
        query = "";
        hit = null;
        rowSelected = false;
        view = "home";
        StateHasChanged();
        await Task.Yield();
        await Focus(queryRef);
    }

    async Task QueryKey(KeyboardEventArgs e)
    {
        if (e.Key == "Enter") await DoSearch();
    }

    async Task DoSearch()
    {
        string q = query.Trim();
        if (q.Length == 0 || searching) return;
        Log.Event("search", "proc_no", q);
        hit = null;
        rowSelected = false;
        searching = true;
        StateHasChanged();
        await Task.Delay(Opt.Fast ? 50 : 300 + (int)(Opt.Rng.NextDouble() * 900));
        var rec = Store.Find(q);
        searching = false;
        if (rec == null)
        {
            StateHasChanged();
            await Modal("No procedure found for " + q + ".", "OK");
            await Focus(queryRef);
            return;
        }
        hit = rec;
    }

    void RowKey(KeyboardEventArgs e)
    {
        if (e.Key == "Enter") OpenFound();
    }

    void OpenFound()
    {
        if (hit == null || !rowSelected && view != "home") return;
        var rec = hit;
        current = rec;
        Log.Event("open", "proc_no", rec.ProcNo);
        // Buttons rebuilt with fresh ids each time a record opens.
        ids = Tabs.Concat(new[] { "Home", "Export" }).ToDictionary(t => t, _ => Rid());
        currentTab = "Summary";
        view = "record";
    }

    async Task GoHomeClick()
    {
        Log.Event("home");
        await GoHome();
    }

    async Task SwitchTab(string t)
    {
        if (busy || t == currentTab) return;
        busy = true;
        try
        {
            if (t == "Reports" && currentTab == "Medications" && !string.IsNullOrEmpty(current.MissingField))
            {
                var a = await Modal("Record not filled: " + current.MissingField + " is missing. Continue anyway?", "Yes", "No");
                if (a != "Yes") return;
            }
            await MaybeSessionWarning();
            Log.Event("tab", "proc_no", current.ProcNo, "tab", t);
            currentTab = t;
        }
        finally
        {
            busy = false;
        }
    }

    async Task DoExport()
    {
        if (busy) return;
        busy = true;
        try
        {
            if (current.Signed != "Y")
            {
                var a = await Modal("Unsigned report. Export a draft copy?", "Yes", "No");
                if (a != "Yes") return;
            }
            await MaybeSessionWarning();
            await HostBridge.Save(current);
        }
        finally
        {
            busy = false;
        }
    }
}
