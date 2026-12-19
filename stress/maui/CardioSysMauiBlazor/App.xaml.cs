using System.Globalization;
using CardioSys.Core;

namespace CardioSysMauiBlazor;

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
		Log.Kind = "maui-blazor";
		Log.Start("maui-blazor" + (Opt.CdpPort > 0 ? "-cdp" : ""));
		// --cdp-port N: WebView2 reads extra browser arguments from this variable when it starts,
		// which is the only way in: BlazorWebView creates the WebView2 environment itself.
		if (Opt.CdpPort > 0)
			Environment.SetEnvironmentVariable("WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS",
			                                   "--remote-debugging-port=" + Opt.CdpPort.ToString(CultureInfo.InvariantCulture));
		Store.Load(Opt.Data);
		var w = new Window(new MainPage()) { Title = HostBridge.SignIn, Width = 1100, Height = 760 };
		w.Destroying += (s, e) => Log.Event("exit");
		return w;
	}
}
