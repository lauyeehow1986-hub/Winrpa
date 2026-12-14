// CardioSys — CefSharp WinForms host. A windowed ChromiumWebBrowser fills a WinForms form with a
// menu and status bar; message boxes and Save As are native WinForms dialogs. Shared parts are in
// ../shared/CardioSysCef.cs. Synthetic data only; a test target, not medical software.

using System;
using System.IO;
using System.Windows.Forms;
using CefSharp;
using CefSharp.WinForms;

namespace CardioSysCef
{
    sealed class MainForm : Form, IHostUi
    {
        const string Build = "CefSharp WinForms";
        readonly ChromiumWebBrowser web;
        readonly ToolStripStatusLabel status = new ToolStripStatusLabel("Starting…") { Spring = true, TextAlign = System.Drawing.ContentAlignment.MiddleLeft };

        public MainForm()
        {
            Text = "CardioSys — Sign in";
            Width = 1180;
            Height = 780;
            StartPosition = FormStartPosition.CenterScreen;

            var menu = new MenuStrip();
            var file = new ToolStripMenuItem("&File");
            file.DropDownItems.Add(new ToolStripMenuItem("E&xit", null, (s, e) => Close()));
            var help = new ToolStripMenuItem("&Help");
            help.DropDownItems.Add(new ToolStripMenuItem("&About CardioSys", null, (s, e) =>
                MessageBox.Show(this, "CardioSys CefSharp WinForms test build. Synthetic data only.", "About CardioSys")));
            menu.Items.Add(file);
            menu.Items.Add(help);
            var bar = new StatusStrip();
            bar.Items.Add(status);

            web = new ChromiumWebBrowser("https://cardiosys.app/index.html") { Dock = DockStyle.Fill };
            web.MenuHandler = new NoMenu();
            web.TitleChanged += (s, e) => Post(() => Text = e.Title);
            new Bridge(web, this, Build);

            Controls.Add(web);
            Controls.Add(menu);
            Controls.Add(bar);
            MainMenuStrip = menu;
            status.Text = "Connected · " + Store.Procs.Count + " procedures · synthetic data"
                        + (Opt.CdpPort > 0 ? " · CDP " + Opt.CdpPort : "") + (Opt.A11y ? " · a11y" : "");
        }

        public void Post(Action action)
        {
            if (IsDisposed) return;
            BeginInvoke(action);
        }

        public void ShowMessage(string text, bool error) =>
            MessageBox.Show(this, text, "CardioSys", MessageBoxButtons.OK, error ? MessageBoxIcon.Error : MessageBoxIcon.Information);

        public string AskSavePath(string fileName)
        {
            using var dlg = new SaveFileDialog
            {
                Title = "Save report as",
                FileName = fileName,
                InitialDirectory = Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments),
                Filter = "PDF files (*.pdf)|*.pdf",
                OverwritePrompt = true
            };
            return dlg.ShowDialog(this) == DialogResult.OK ? dlg.FileName : null;
        }

        public void SetStatus(string text) => status.Text = text;
    }

    // No Chromium right-click menu (Back, Print, View source...), as a packaged app would have.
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
            Log.Kind = "cefforms";
            Store.Load(Opt.Data);
            Bridge.LogStart("cefforms");
            if (string.IsNullOrEmpty(Opt.Renderer) || !Directory.Exists(Opt.Renderer))
            {
                MessageBox.Show("Cannot find ../electron/renderer next to this build.", "CardioSys");
                return 1;
            }
            Application.SetHighDpiMode(HighDpiMode.PerMonitorV2);
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            var settings = new CefSettings();
            Opt.Apply(settings, "cefforms");
            if (!Cef.Initialize(settings, performDependencyCheck: true, browserProcessHandler: null))
            {
                MessageBox.Show("CEF did not start.", "CardioSys");
                return 1;
            }
            Application.Run(new MainForm());
            Cef.Shutdown();
            return 0;
        }
    }
}
