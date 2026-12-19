using System;
using System.Globalization;

namespace CardioSys.Uno;

// Start-up: options, data, then one window. Sign-in and the main screen share it: the content
// and the title change, the window (and its HWND) stays.
public partial class App : Application
{
    Window window;

    public App()
    {
        this.InitializeComponent();
    }

    protected override async void OnLaunched(LaunchActivatedEventArgs args)
    {
        Opt.Parse(Environment.GetCommandLineArgs().Skip(1).ToArray());
        Log.Event("start", "seed", Opt.Seed.ToString(CultureInfo.InvariantCulture),
                  "chaos", Opt.Chaos.ToString("0.000", CultureInfo.InvariantCulture),
                  "build", Opt.Head + (Opt.NoIds ? "-noids" : "") + (Opt.Rows > 0 ? "-rows" : "") + (Opt.Ecg ? "-ecg" : ""),
                  "pid", Environment.ProcessId.ToString(CultureInfo.InvariantCulture));
        window = new Window { Title = Ui.SignIn };
        var host = new Grid { Background = new Microsoft.UI.Xaml.Media.SolidColorBrush(Microsoft.UI.Colors.White),
                              RequestedTheme = ElementTheme.Light };
        window.Content = host;
        try { window.AppWindow.Resize(new Windows.Graphics.SizeInt32(1100, 720)); } catch { }
        window.Closed += (s, e) => Log.Event("exit");
        window.Activate();

        if (!Store.Load(Opt.Data))
        {
            await Ui.Dialog(host, "CardioSys", "Could not load the procedure list (data/procedures.csv).", "OK");
            Exit();
            return;
        }
        var login = new LoginView();
        login.LoggedIn += () =>
        {
            host.Children.Clear();
            host.Children.Add(new MainView());
            window.Title = Ui.Title;
            Log.Event("window_shown", "ms", Opt.SinceStart());
        };
        host.Children.Add(login);
        Log.Event("signin_shown", "ms", Opt.SinceStart());
    }

    // Uno's logging hook, called by the desktop head's Program.Main. Off here.
    public static void InitializeLogging()
    {
    }
}
