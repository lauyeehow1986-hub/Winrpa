// CardioSys — CefSharp WPF host. CefSharp.Wpf renders offscreen: Chromium paints into a bitmap that
// WPF draws, and WPF forwards mouse and keyboard input to it. No Chromium HWND exists, so whatever
// Chromium knows about the page's accessibility has no way into UIA: a robot without CDP sees the
// page as one element and has to read it from the screen. Menu, status bar, message boxes and
// Save As are ordinary WPF / Win32 dialogs. Shared parts are in ../shared/CardioSysCef.cs.
// Synthetic data only; a test target, not medical software.

using System;
using System.IO;
using System.Windows;
using System.Windows.Controls;
using CefSharp;
using CefSharp.Wpf;

namespace CardioSysCef
{
    sealed class MainWindow : Window, IHostUi
    {
        const string Build = "CefSharp WPF";
        readonly ChromiumWebBrowser web;
        readonly TextBlock status = new TextBlock { Text = "Starting…" };

        public MainWindow()
        {
            Title = "CardioSys — Sign in";
            Width = 1180;
            Height = 780;
            WindowStartupLocation = WindowStartupLocation.CenterScreen;

            var menu = new Menu();
            var file = new MenuItem { Header = "_File" };
            var exit = new MenuItem { Header = "E_xit" };
            exit.Click += (s, e) => Close();
            file.Items.Add(exit);
            var help = new MenuItem { Header = "_Help" };
            var about = new MenuItem { Header = "_About CardioSys" };
            about.Click += (s, e) => MessageBox.Show(this, "CardioSys CefSharp WPF test build. Synthetic data only.", "About CardioSys");
            help.Items.Add(about);
            menu.Items.Add(file);
            menu.Items.Add(help);
            var bar = new System.Windows.Controls.Primitives.StatusBar();
            bar.Items.Add(new System.Windows.Controls.Primitives.StatusBarItem { Content = status });

            web = new ChromiumWebBrowser { Address = "https://cardiosys.app/index.html" };
            web.MenuHandler = new NoMenu();
            web.TitleChanged += (s, e) => Title = e.NewValue as string ?? Title;
            new Bridge(web, this, Build);

            var dock = new DockPanel();
            DockPanel.SetDock(menu, Dock.Top);
            DockPanel.SetDock(bar, Dock.Bottom);
            dock.Children.Add(menu);
            dock.Children.Add(bar);
            dock.Children.Add(web);
            Content = dock;
            status.Text = "Connected · " + Store.Procs.Count + " procedures · synthetic data"
                        + (Opt.CdpPort > 0 ? " · CDP " + Opt.CdpPort : "") + (Opt.A11y ? " · a11y" : "");
        }

        public void Post(Action action) => Dispatcher.BeginInvoke(action);

        public void ShowMessage(string text, bool error) =>
            MessageBox.Show(this, text, "CardioSys", MessageBoxButton.OK, error ? MessageBoxImage.Error : MessageBoxImage.Information);

        public string AskSavePath(string fileName)
        {
            var dlg = new Microsoft.Win32.SaveFileDialog
            {
                Title = "Save report as",
                FileName = fileName,
                InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments),
                Filter = "PDF files (*.pdf)|*.pdf",
                OverwritePrompt = true
            };
            return dlg.ShowDialog(this) == true ? dlg.FileName : null;
        }

        public void SetStatus(string text) => status.Text = text;
    }

    // No Chromium right-click menu, as a packaged app would have.
    sealed class NoMenu : IContextMenuHandler
    {
        public void OnBeforeContextMenu(IWebBrowser w, IBrowser b, IFrame f, IContextMenuParams p, IMenuModel model) => model.Clear();
        public bool OnContextMenuCommand(IWebBrowser w, IBrowser b, IFrame f, IContextMenuParams p, CefMenuCommand c, CefEventFlags e) => false;
        public void OnContextMenuDismissed(IWebBrowser w, IBrowser b, IFrame f) { }
        public bool RunContextMenu(IWebBrowser w, IBrowser b, IFrame f, IContextMenuParams p, IMenuModel m, IRunContextMenuCallback c) => false;
    }

    static class Program
    {
        [STAThread]
        static int Main(string[] args)
        {
            Opt.Parse(args);
            Log.Kind = "cefwpf";
            Store.Load(Opt.Data);
            Bridge.LogStart("cefwpf");
            if (string.IsNullOrEmpty(Opt.Renderer) || !Directory.Exists(Opt.Renderer))
            {
                MessageBox.Show("Cannot find ../electron/renderer next to this build.", "CardioSys");
                return 1;
            }
            var settings = new CefSettings();
            Opt.Apply(settings, "cefwpf");
            if (!Cef.Initialize(settings, performDependencyCheck: true, browserProcessHandler: null))
            {
                MessageBox.Show("CEF did not start.", "CardioSys");
                return 1;
            }
            var app = new Application { ShutdownMode = ShutdownMode.OnMainWindowClose };
            app.Run(new MainWindow());
            Cef.Shutdown();
            return 0;
        }
    }
}
