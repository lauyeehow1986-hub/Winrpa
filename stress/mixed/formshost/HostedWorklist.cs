// The worklist of the WinForms-hosts-WPF build: an ElementHost holding a filter button, which
// opens a WPF Popup with the list of cardiologists, and a virtualizing WPF DataGrid with the
// whole worklist. The filter decides which rows the grid shows, so a robot that can't work the
// popup can't reach the record. Nothing is selected, and nothing scrolls, after a search.

using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Forms.Integration;
using System.Windows.Input;

namespace CardioSysWinForms
{
    // WPF binds to properties; ProcRow has fields.
    class RowView
    {
        public readonly ProcRow Row;
        public RowView(ProcRow r) { Row = r; }
        public string ProcNo => Row.ProcNo;
        public string Mrn => Row.Mrn;
        public string PatientName => Row.PatientName;
        public string Procedure => Row.Procedure;
        public string ProcDate => Row.ProcDate;
        public string Cardiologist => Row.Cardiologist;
    }

    class HostedWorklist : ElementHost
    {
        public const string All = "All cardiologists";

        readonly ToggleButton filter = new ToggleButton { Padding = new Thickness(10, 3, 10, 3), MinWidth = 190 };
        readonly ListBox names = new ListBox { Width = 190, MaxHeight = 220 };
        readonly Popup popup;
        readonly DataGrid grid = new DataGrid();
        readonly List<RowView> all;
        string who = All;

        public event Action SelectionChanged;
        public event Action OpenRequested;

        public HostedWorklist()
        {
            Name = "worklistHost";
            System.Windows.Automation.AutomationProperties.SetAutomationId(filter, "cardiologistFilter");
            System.Windows.Automation.AutomationProperties.SetAutomationId(names, "cardiologistList");
            System.Windows.Automation.AutomationProperties.SetAutomationId(grid, "worklistGrid");

            // Filler rows carry made-up cardiologists; give them real ones, so that every filter
            // still leaves a long list.
            var real = Store.Worklist.Where(p => !p.Filler).Select(p => p.Cardiologist).Distinct()
                            .OrderBy(x => x, StringComparer.Ordinal).ToList();
            int k = 0;
            foreach (var p in Store.Worklist) if (p.Filler) p.Cardiologist = real[k++ % real.Count];
            all = Store.Worklist.Select(p => new RowView(p)).ToList();

            names.Items.Add(All);
            foreach (var n in real) names.Items.Add(n);
            names.SelectedIndex = 0;
            popup = new Popup
            {
                PlacementTarget = filter, Placement = PlacementMode.Bottom, StaysOpen = false, AllowsTransparency = true,
                PopupAnimation = PopupAnimation.Fade,
                Child = new Border { BorderBrush = System.Windows.Media.Brushes.Gray, BorderThickness = new Thickness(1), Child = names }
            };
            filter.Checked += (s, e) => { popup.IsOpen = true; names.Focus(); };
            popup.Closed += (s, e) => filter.IsChecked = false;
            // A click on the button while the popup is open closes it, and must not open it again.
            popup.Opened += (s, e) => filter.IsHitTestVisible = false;
            popup.Closed += (s, e) => filter.Dispatcher.BeginInvoke(new Action(() => filter.IsHitTestVisible = true));
            names.PreviewMouseLeftButtonUp += (s, e) => Choose();
            names.PreviewKeyDown += (s, e) =>
            {
                if (e.Key == Key.Enter) { e.Handled = true; Choose(); }
                else if (e.Key == Key.Escape) { e.Handled = true; popup.IsOpen = false; }
            };

            grid.AutoGenerateColumns = false;
            grid.IsReadOnly = true;
            grid.CanUserAddRows = false;
            grid.SelectionMode = DataGridSelectionMode.Single;
            grid.HeadersVisibility = DataGridHeadersVisibility.Column;
            grid.IsSynchronizedWithCurrentItem = false;
            foreach (var h in new[] { "Procedure no.", "MRN", "Patient", "Procedure", "Date", "Cardiologist" })
            {
                string p = h == "Procedure no." ? "ProcNo" : h == "MRN" ? "Mrn" : h == "Patient" ? "PatientName" : h == "Date" ? "ProcDate" : h;
                grid.Columns.Add(new DataGridTextColumn { Header = h, Binding = new Binding(p), Width = new DataGridLength(1, DataGridLengthUnitType.Star) });
            }
            grid.SelectionChanged += (s, e) => SelectionChanged?.Invoke();
            grid.MouseDoubleClick += (s, e) => { if (Selected != null) OpenRequested?.Invoke(); };

            var bar = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 4, 0, 8) };
            bar.Children.Add(new TextBlock { Text = "Cardiologist", VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0, 0, 8, 0) });
            bar.Children.Add(filter);
            var dock = new DockPanel { Background = System.Windows.Media.Brushes.White };
            DockPanel.SetDock(bar, System.Windows.Controls.Dock.Top);
            dock.Children.Add(bar);
            dock.Children.Add(popup);
            dock.Children.Add(grid);
            Child = dock;
            Fill();
        }

        void Choose()
        {
            if (names.SelectedItem is string n)
            {
                who = n;
                Log.Event("filter", "cardiologist", who);
                Fill();
            }
            popup.IsOpen = false;
        }

        void Fill()
        {
            filter.Content = who;
            grid.ItemsSource = all.Where(v => who == All || v.Cardiologist == who).ToList();
        }

        public string Cardiologist => who;

        // 1-based row of a procedure in the filtered list, 0 when the filter leaves it out.
        public int RowOf(ProcRow r) => ((List<RowView>)grid.ItemsSource).FindIndex(v => ReferenceEquals(v.Row, r)) + 1;

        public ProcRow Selected => (grid.SelectedItem as RowView)?.Row;

        public void Clear() => grid.SelectedItem = null;
    }
}
