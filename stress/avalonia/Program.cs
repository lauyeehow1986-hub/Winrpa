using System;
using Avalonia;

namespace CardioSys.Avalonia;

sealed class Program
{
    [STAThread]
    public static int Main(string[] args)
    {
        Opt.Parse(args);
        return BuildAvaloniaApp().StartWithClassicDesktopLifetime(args, global::Avalonia.Controls.ShutdownMode.OnExplicitShutdown);
    }

    public static AppBuilder BuildAvaloniaApp()
        => AppBuilder.Configure<App>()
            .UsePlatformDetect()
            .WithInterFont()
            .LogToTrace();
}
