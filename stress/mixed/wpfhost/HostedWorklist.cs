// The worklist of the WPF-hosts-WinForms build: a WindowsFormsHost holding a ComboBox, a
// DateTimePicker and a DataGridView. The filters decide which rows the grid shows, so a robot
// that can't work the hosted controls can't reach the record. Nothing is selected by a search.

using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Windows.Forms.Integration;
using WF = System.Windows.Forms;

namespace CardioSysWpf
{
    class HostedWorklist : WindowsFormsHost
    {
        public const string All = "All cardiologists";
        const int FillerRows = 970;

        readonly WF.ComboBox who = new WF.ComboBox { Name = "cardiologistBox", DropDownStyle = WF.ComboBoxStyle.DropDownList, Width = 170 };
        readonly WF.DateTimePicker from = new WF.DateTimePicker
        {
            Name = "fromDate", Width = 130, Format = WF.DateTimePickerFormat.Custom, CustomFormat = "yyyy-MM-dd",
            Value = new DateTime(2025, 1, 1)
        };
        readonly WF.DataGridView grid = new WF.DataGridView
        {
            Name = "worklistGrid", Dock = WF.DockStyle.Fill, ReadOnly = true, AllowUserToAddRows = false,
            AllowUserToDeleteRows = false, AllowUserToResizeRows = false, MultiSelect = false, RowHeadersVisible = false,
            StandardTab = true, // Tab leaves the grid (and the host) instead of walking its cells
            SelectionMode = WF.DataGridViewSelectionMode.FullRowSelect,
            AutoSizeColumnsMode = WF.DataGridViewAutoSizeColumnsMode.Fill
        };
        readonly List<ProcRow> all = new List<ProcRow>();
        bool filling;

        public event Action SelectionChanged;
        public event Action OpenRequested;

        public HostedWorklist()
        {
            Name = "worklistHost";
            BuildRows();
            var bar = new WF.FlowLayoutPanel { Dock = WF.DockStyle.Top, Height = 34, WrapContents = false };
            bar.Controls.Add(new WF.Label { Text = "Cardiologist", AutoSize = true, Margin = new WF.Padding(3, 7, 3, 3) });
            bar.Controls.Add(who);
            bar.Controls.Add(new WF.Label { Text = "From date", AutoSize = true, Margin = new WF.Padding(16, 7, 3, 3) });
            bar.Controls.Add(from);
            who.Items.Add(All);
            foreach (var d in Store.Procs.Select(p => p.Cardiologist).Distinct().OrderBy(x => x, StringComparer.Ordinal)) who.Items.Add(d);
            who.SelectedIndex = 0;
            foreach (var h in new[] { "Procedure no.", "MRN", "Patient", "Procedure", "Date", "Cardiologist" })
                grid.Columns.Add(h.Replace(" ", "").Replace(".", ""), h);
            foreach (WF.DataGridViewColumn c in grid.Columns) c.SortMode = WF.DataGridViewColumnSortMode.NotSortable;
            Fill();
            who.SelectedIndexChanged += (s, e) => { Log.Event("filter", "cardiologist", Cardiologist, "from", FromDate); Fill(); };
            from.ValueChanged += (s, e) => { Log.Event("filter", "cardiologist", Cardiologist, "from", FromDate); Fill(); };
            grid.SelectionChanged += (s, e) => { if (!filling) SelectionChanged?.Invoke(); };
            grid.CellDoubleClick += (s, e) => { if (e.RowIndex >= 0 && Selected != null) OpenRequested?.Invoke(); };

            var panel = new WF.Panel { Name = "worklistPanel", Dock = WF.DockStyle.Fill };
            panel.Controls.Add(grid);
            panel.Controls.Add(bar);
            // Tab: the filters, then the grid. Docking wants the grid added first.
            bar.TabIndex = 0; grid.TabIndex = 1;
            Child = panel;
        }

        // The real procedures among synthetic older ones by the same cardiologists, newest first.
        void BuildRows()
        {
            var rng = new Random(7);
            var names = Store.Procs.Select(p => p.Cardiologist).Distinct().ToList();
            string[] what = { "Coronary angiogram", "PCI", "Right heart catheterisation" };
            for (int i = 0; i < FillerRows; i++)
                all.Add(new ProcRow
                {
                    ProcNo = "CP-2025-" + (i + 1).ToString("D4", CultureInfo.InvariantCulture),
                    Mrn = "S" + rng.Next(1000000, 9999999).ToString(CultureInfo.InvariantCulture) + "X",
                    PatientName = "Synthetic Patient " + (i + 1).ToString(CultureInfo.InvariantCulture),
                    Procedure = what[rng.Next(what.Length)],
                    ProcDate = new DateTime(2026, 1, 1).AddDays(rng.Next(0, 364)).ToString("yyyy-MM-dd", CultureInfo.InvariantCulture),
                    Cardiologist = names[rng.Next(names.Count)]
                });
            all.AddRange(Store.Procs);
            all.Sort((a, b) =>
            {
                int c = string.CompareOrdinal(b.ProcDate, a.ProcDate);
                return c != 0 ? c : string.CompareOrdinal(a.ProcNo, b.ProcNo);
            });
        }

        public string Cardiologist => (string)who.SelectedItem;
        public string FromDate => from.Value.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);
        public int Count => grid.Rows.Count;

        void Fill()
        {
            filling = true;
            grid.SuspendLayout();
            grid.Rows.Clear();
            string w = Cardiologist, d = FromDate;
            foreach (var p in all.Where(p => (w == All || p.Cardiologist == w) && string.CompareOrdinal(p.ProcDate, d) >= 0))
            {
                int i = grid.Rows.Add(p.ProcNo, p.Mrn, p.PatientName, p.Procedure, p.ProcDate, p.Cardiologist);
                grid.Rows[i].Tag = p;
            }
            grid.ClearSelection();
            grid.ResumeLayout();
            filling = false;
            SelectionChanged?.Invoke();
        }

        // 1-based row of a procedure in the filtered list, 0 when the filters leave it out.
        public int RowOf(ProcRow r)
        {
            for (int i = 0; i < grid.Rows.Count; i++) if (ReferenceEquals(grid.Rows[i].Tag, r)) return i + 1;
            return 0;
        }

        public ProcRow Selected => grid.SelectedRows.Count == 1 ? grid.SelectedRows[0].Tag as ProcRow : null;

        public void Clear() => grid.ClearSelection();
    }
}
