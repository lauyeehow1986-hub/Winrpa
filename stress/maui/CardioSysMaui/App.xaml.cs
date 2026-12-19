using System.Globalization;
using CardioSys.Core;

namespace CardioSysMaui;

// Start-up: options, data, then one window. Sign-in and the main screen share it: the page and
// the title change, the window (and its HWND) stays.
public partial class App : Application
{
	public App()
	{
		InitializeComponent();
		UserAppTheme = AppTheme.Light;
	}

	protected override Window CreateWindow(IActivationState? activationState)
	{
		Opt.Parse(Environment.GetCommandLineArgs().Skip(1).ToArray());
		Log.Kind = "maui";
		Log.Start("maui" + (Opt.NoIds ? "-noids" : "") + (Opt.Rows > 0 ? "-rows" : ""));
		Store.Load(Opt.Data);
		var w = new Window(new LoginPage()) { Title = Ui.SignIn, Width = 1100, Height = 760 };
		w.Destroying += (s, e) => Log.Event("exit");
		return w;
	}
}
