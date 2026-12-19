#nullable disable

using CardioSys.Core;

namespace CardioSysMauiBlazor;

// What the page asks of the MAUI host: native prompts, the window title, and Save As.
public static class HostBridge
{
    public const string SignIn = "CardioSys — Sign in";
    public const string MainTitle = "CardioSys — MAUI Blazor";

    static Window Win => Application.Current.Windows[0];

    public static void SetTitle(string t) => Win.Title = t;

    // DisplayAlertAsync: a WinUI ContentDialog drawn over the BlazorWebView, not in the page.
    public static async Task<string> Message(string text)
    {
        Log.Event("dialog", "text", text, "kind", "contentdialog");
        await Win.Page.DisplayAlertAsync("CardioSys", text, "OK");
        Log.Event("dialog_answer", "text", text, "answer", "OK");
        return "OK";
    }

    public static async Task<bool> Login(string user, string pass)
    {
        if (user == "cardio1" && pass == "Test-1234") // synthetic test account
        {
            Log.Event("login_ok", "user", user);
            return true;
        }
        Log.Event("login_fail", "user", user);
        await Message("Wrong user ID or password.");
        return false;
    }

    // The shell's Save As runs a modal loop. Posted, so it does not run inside the WebView2
    // message handler that delivered the click.
    public static Task<string> Save(ProcRow r)
    {
        var done = new TaskCompletionSource<string>();
        Application.Current.Dispatcher.Dispatch(() =>
        {
            try { done.SetResult(Store.Export(r)); }
            catch (Exception e) { done.SetException(e); }
        });
        return done.Task;
    }
}
