using System.Globalization;
using Windows.ApplicationModel.Activation;
using Windows.UI.Xaml;

namespace CardioSysUwp;

// Start-up: options, data, then the sign-in page in the app's one window. The sign-in and main
// views are pages of that window (a UWP app has one CoreWindow per view), so the frame's title
// changes from "CardioSys — Sign in" to "CardioSys — UWP". Suspend and resume are logged, so the
// runner can see that minimising the app really suspended it.
public sealed partial class App : Application
{
    public App()
    {
        InitializeComponent();
        Suspending += (s, e) => Log.Event("suspend");
        Resuming += (s, e) => Log.Event("resume");
    }

    protected override async void OnLaunched(LaunchActivatedEventArgs args)
    {
        // A second launch of a running app lands here too: just bring the window forward.
        if (Window.Current.Content != null)
        {
            Log.Event("relaunch");
            Window.Current.Activate();
            return;
        }
        Opt.Load();
        Log.Event("start", "seed", Opt.Seed.ToString(CultureInfo.InvariantCulture),
                  "chaos", Opt.Chaos.ToString("0.000", CultureInfo.InvariantCulture),
                  "build", "uwp", "options", Opt.OptionsFrom,
                  "pid", Environment.ProcessId.ToString(CultureInfo.InvariantCulture),
                  "prelaunch", args.PrelaunchActivated ? "1" : "0");
        Window.Current.Content = new SignInPage();
        Window.Current.Activate();
        Ui.Resize(420, 440);
        Log.Event("signin_shown", "ms", Opt.SinceStart());
        if (!Store.Load(Opt.Data))
        {
            await Ui.Ask("Could not load the procedure list (data/procedures.csv).", "OK");
            Exit();
        }
    }
}
