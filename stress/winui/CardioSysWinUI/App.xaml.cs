using Microsoft.UI.Xaml;

namespace CardioSysWinUI;

// Start-up: options, data, sign-in, then the main window. The process ends when the main window
// closes (DispatcherShutdownMode is explicit, so closing the sign-in window does not end it).
public partial class App : Application
{
    LoginWindow? login;
    MainWindow? main;

    public App()
    {
        InitializeComponent();
        DispatcherShutdownMode = DispatcherShutdownMode.OnExplicitShutdown;
    }

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        Opt.Parse(Environment.GetCommandLineArgs().Skip(1).ToArray());
        Log.Event("start", "seed", Opt.Seed.ToString(System.Globalization.CultureInfo.InvariantCulture),
                  "chaos", Opt.Chaos.ToString("0.000", System.Globalization.CultureInfo.InvariantCulture),
                  "build", Opt.Packaged ? "winui-packaged" : "winui-unpackaged",
                  "options", Opt.OptionsFrom,
                  "pid", Environment.ProcessId.ToString(System.Globalization.CultureInfo.InvariantCulture));
        if (!Store.Load(Opt.Data))
        {
            Native.MessageBoxW(IntPtr.Zero, "Could not load the procedure list (data/procedures.csv).", Ui.Caption, Native.MB_ICONERROR);
            Exit();
            return;
        }
        login = new LoginWindow();
        login.LoggedIn += () =>
        {
            main = new MainWindow();
            main.Closed += (s, e) => { Log.Event("exit"); Exit(); };
            main.Activate();
            Log.Event("window_shown", "ms", Opt.SinceStart());
            login.Close();
            login = null;
        };
        login.Closed += (s, e) => { if (main == null) Exit(); };
        login.Activate();
        Log.Event("signin_shown", "ms", Opt.SinceStart());
    }
}
