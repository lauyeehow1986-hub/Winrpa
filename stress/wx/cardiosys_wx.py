"""CardioSys — wxPython build of the synthetic cardiology-information-system test target.

wxWidgets wraps the native Win32 controls, so most of this window is the same EDIT, BUTTON,
SysListView32 and SysTabControl32 controls a C++ Win32 app would have, with UIA from Windows'
own proxies. The parts wxWidgets draws itself are the interesting ones:
  --grid   the search result is shown in a wx.grid.Grid (drawn by wxWidgets, "basic
           accessibility" only) instead of a native wx.ListCtrl.
The menu bar is a native Win32 menu, the tool bar a native ToolbarWindow32 with icon-only
buttons, the prompts are wx.MessageDialog (Windows' own message box or task dialog) and Save As
is wx.FileDialog (the shell dialog).

Run:  pythonw cardiosys_wx.py [--chaos 0.2] [--seed N] [--fast] [--grid] [--data path]
Log:  %TEMP%\\cardiosys\\wx-events.jsonl
All data is synthetic. This is a test target, not medical software.
"""

import os
import sys

import wx
import wx.grid

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "pyside"))
from cis_data import Opt, Store, documents_dir, log_event, parse_args, session_warning_due, write_pdf  # noqa: E402

TITLE = "CardioSys — wxPython"
SIGN_IN = "CardioSys — Sign in"
CAPTION = "CardioSys"
TABS = ["Summary", "Procedure", "Haemodynamics", "Medications", "Reports"]
MEDS, REPORTS = 3, 4
COLS = [("Procedure no.", "proc_no", 120), ("MRN", "mrn", 90), ("Patient", "patient_name", 160),
        ("Procedure", "procedure", 170), ("Date", "proc_date", 90), ("Cardiologist", "cardiologist", 130)]


def ask(parent, text, buttons):
    """buttons: "ok" or "yesno". Returns "OK", "Yes" or "No"."""
    log_event("dialog", text=text, kind="messagebox")
    style = wx.OK | wx.ICON_INFORMATION if buttons == "ok" else wx.YES_NO | wx.ICON_WARNING
    dlg = wx.MessageDialog(parent, text, CAPTION, style)
    r = dlg.ShowModal()
    dlg.Destroy()
    answer = {wx.ID_OK: "OK", wx.ID_YES: "Yes", wx.ID_NO: "No"}.get(r, "Cancel")
    log_event("dialog_answer", text=text, answer=answer)
    return answer


def maybe_session_warning(parent):
    if session_warning_due():
        ask(parent, "Session will expire in 5 minutes.", "ok")


def line_bitmap(lines):
    bmp = wx.Bitmap(20, 20)
    dc = wx.MemoryDC(bmp)
    dc.SetBackground(wx.Brush(wx.SystemSettings.GetColour(wx.SYS_COLOUR_BTNFACE)))
    dc.Clear()
    dc.SetPen(wx.Pen(wx.Colour(0x48, 0x3D, 0x8B), 2))
    for l in lines:
        dc.DrawLine(*l)
    dc.SelectObject(wx.NullBitmap)
    return bmp


class LoginDialog(wx.Dialog):
    def __init__(self):
        super().__init__(None, title=SIGN_IN)
        title = wx.StaticText(self, label="CardioSys")
        title.SetFont(title.GetFont().Scaled(1.6).Bold())
        sub = wx.StaticText(self, label="Cardiology Information System (synthetic test build)")
        self.user = wx.TextCtrl(self, size=(240, -1))
        self.pw = wx.TextCtrl(self, size=(240, -1), style=wx.TE_PASSWORD)
        login = wx.Button(self, label="Log in")
        login.SetDefault()
        login.Bind(wx.EVT_BUTTON, self.try_login)
        s = wx.BoxSizer(wx.VERTICAL)
        s.Add(title, 0, wx.ALL, 4)
        s.Add(sub, 0, wx.ALL, 4)
        s.AddSpacer(10)
        s.Add(wx.StaticText(self, label="User ID"), 0, wx.LEFT | wx.TOP, 4)
        s.Add(self.user, 0, wx.ALL, 4)
        s.Add(wx.StaticText(self, label="Password"), 0, wx.LEFT | wx.TOP, 4)
        s.Add(self.pw, 0, wx.ALL, 4)
        s.Add(login, 0, wx.ALL | wx.ALIGN_RIGHT, 4)
        outer = wx.BoxSizer(wx.VERTICAL)
        outer.Add(s, 0, wx.ALL, 18)
        self.SetSizerAndFit(outer)
        self.CentreOnScreen()
        self.user.SetFocus()

    def try_login(self, _):
        u = self.user.GetValue().strip()
        if u == "cardio1" and self.pw.GetValue() == "Test-1234":  # synthetic test account
            log_event("login_ok", user=u)
            self.EndModal(wx.ID_OK)
        else:
            log_event("login_fail", user=u)
            ask(self, "Wrong user ID or password.", "ok")
            self.pw.SetValue("")
            self.pw.SetFocus()


class Splash(wx.Frame):
    def __init__(self, done):
        super().__init__(None, title="CardioSys — Loading", size=(420, 150),
                         style=wx.FRAME_NO_TASKBAR | wx.BORDER_SIMPLE | wx.STAY_ON_TOP)
        p = wx.Panel(self)
        t = wx.StaticText(p, label="CardioSys")
        t.SetFont(t.GetFont().Scaled(1.6).Bold())
        self.gauge = wx.Gauge(p, range=100, size=(360, 18))
        s = wx.BoxSizer(wx.VERTICAL)
        s.Add(t, 0, wx.ALL, 6)
        s.Add(wx.StaticText(p, label="Loading worklists and reference data..."), 0, wx.ALL, 6)
        s.Add(self.gauge, 0, wx.ALL, 6)
        p.SetSizer(s)
        self.CentreOnScreen()
        self.total = 300 if Opt.fast else int(2000 + Opt.rng.random() * 4000)
        self.sw = wx.StopWatch()
        self.done = done
        self.timer = wx.Timer(self)
        self.Bind(wx.EVT_TIMER, self.tick)
        self.timer.Start(50)

    def tick(self, _):
        t = self.sw.Time()
        self.gauge.SetValue(int(min(100, t * 100 / self.total)))
        if t >= self.total:
            self.timer.Stop()
            self.Destroy()
            self.done()


class MainFrame(wx.Frame):
    def __init__(self, grid):
        super().__init__(None, title=TITLE, size=(1000, 680))
        self.use_grid = grid
        self.found = self.current = None
        self.prev_tab = 0
        self.pending = ""

        mb = wx.MenuBar()
        fm = wx.Menu()
        fm.Append(wx.ID_EXIT, "E&xit")
        am = wx.Menu()
        am.Append(wx.ID_PRINT, "Print...").Enable(False)
        exp = am.Append(wx.ID_ANY, "Export PDF...")
        am.AppendSeparator()
        am.Append(wx.ID_ANY, "Sign report").Enable(False)
        mb.Append(fm, "&File")
        mb.Append(am, "&Actions")
        self.SetMenuBar(mb)
        self.Bind(wx.EVT_MENU, lambda _: self.Close(), id=wx.ID_EXIT)
        self.Bind(wx.EVT_MENU, self.try_export, exp)

        tb = self.CreateToolBar(wx.TB_FLAT | wx.TB_HORIZONTAL)
        home = tb.AddTool(wx.ID_HOME, "", line_bitmap([(2, 10, 10, 2), (10, 2, 18, 10), (4, 9, 4, 18), (4, 18, 16, 18), (16, 18, 16, 9)]),
                          shortHelp="Home")
        tb.AddTool(wx.ID_REFRESH, "", line_bitmap([(3, 10, 3, 5), (3, 10, 8, 10), (3, 10, 10, 17)]), shortHelp="Refresh")
        tb.AddSeparator()
        tb.AddTool(wx.ID_PRINT, "", line_bitmap([(4, 2, 13, 2), (13, 2, 16, 5), (16, 5, 16, 18), (16, 18, 4, 18), (4, 18, 4, 2)]),
                   shortHelp="Print")
        tb.EnableTool(wx.ID_REFRESH, False)
        tb.EnableTool(wx.ID_PRINT, False)
        tb.Realize()
        self.Bind(wx.EVT_TOOL, self.home_click, home)
        self.CreateStatusBar()

        self.book = wx.Simplebook(self)
        self.home_page = self.build_home(self.book)
        self.record_page = self.build_record(self.book)
        self.book.AddPage(self.home_page, "home")
        self.book.AddPage(self.record_page, "record")
        self.search_timer = wx.Timer(self)
        self.Bind(wx.EVT_TIMER, self.finish_search, self.search_timer)
        self.set_status("Ready. Enter a procedure number.")

    # ---- home page
    def build_home(self, parent):
        p = wx.Panel(parent)
        heading = wx.StaticText(p, label="Procedure search")
        heading.SetFont(heading.GetFont().Scaled(1.3).Bold())
        hint = wx.StaticText(p, label="Find a catheterisation procedure by its number, e.g. CP-2026-0001.")
        label = wx.StaticText(p, label="&Procedure no.")   # just before the edit: its UIA name
        self.proc_box = wx.TextCtrl(p, size=(200, -1), style=wx.TE_PROCESS_ENTER)
        self.proc_box.Bind(wx.EVT_TEXT_ENTER, self.start_search)
        self.search_btn = wx.Button(p, label="Search")
        self.search_btn.Bind(wx.EVT_BUTTON, self.start_search)
        row = wx.BoxSizer(wx.HORIZONTAL)
        row.Add(label, 0, wx.ALIGN_CENTER_VERTICAL | wx.RIGHT, 8)
        row.Add(self.proc_box, 0, wx.RIGHT, 8)
        row.Add(self.search_btn)
        if self.use_grid:
            self.grid = wx.grid.Grid(p, size=(800, 260))
            self.grid.CreateGrid(0, len(COLS))
            for i, (h, _, w) in enumerate(COLS):
                self.grid.SetColLabelValue(i, h)
                self.grid.SetColSize(i, w)
            self.grid.HideRowLabels()
            self.grid.EnableEditing(False)
            self.grid.SetSelectionMode(wx.grid.Grid.SelectRows)
            self.grid.Bind(wx.grid.EVT_GRID_SELECT_CELL, lambda e: (e.Skip(), wx.CallAfter(self.sync_open)))
            self.grid.Bind(wx.grid.EVT_GRID_RANGE_SELECTED, lambda e: (e.Skip(), wx.CallAfter(self.sync_open)))
            self.grid.Bind(wx.grid.EVT_GRID_CELL_LEFT_DCLICK, self.open_record)
            results = self.grid
        else:
            self.list = wx.ListCtrl(p, size=(800, 260), style=wx.LC_REPORT | wx.LC_SINGLE_SEL)
            for i, (h, _, w) in enumerate(COLS):
                self.list.InsertColumn(i, h, width=w)
            self.list.Bind(wx.EVT_LIST_ITEM_SELECTED, lambda e: self.sync_open())
            self.list.Bind(wx.EVT_LIST_ITEM_DESELECTED, lambda e: self.sync_open())
            self.list.Bind(wx.EVT_LIST_ITEM_ACTIVATED, self.open_record)
            results = self.list
        self.open_btn = wx.Button(p, label="Open")
        self.open_btn.Disable()
        self.open_btn.Bind(wx.EVT_BUTTON, self.open_record)
        s = wx.BoxSizer(wx.VERTICAL)
        s.Add(heading, 0, wx.BOTTOM, 4)
        s.Add(hint, 0, wx.BOTTOM, 10)
        s.Add(row, 0, wx.BOTTOM, 10)
        s.Add(results, 0, wx.BOTTOM, 10)
        s.Add(self.open_btn)
        outer = wx.BoxSizer(wx.VERTICAL)
        outer.Add(s, 1, wx.ALL | wx.EXPAND, 16)
        p.SetSizer(outer)
        return p

    def has_selection(self):
        if self.found is None:
            return False
        if self.use_grid:
            return self.grid.GetNumberRows() > 0 and (bool(self.grid.GetSelectedRows()) or self.grid.IsSelection())
        return self.list.GetFirstSelected() >= 0

    def sync_open(self):
        self.open_btn.Enable(self.has_selection())

    def clear_results(self):
        if self.use_grid:
            if self.grid.GetNumberRows():
                self.grid.DeleteRows(0, self.grid.GetNumberRows())
        else:
            self.list.DeleteAllItems()
        self.open_btn.Disable()

    # ---- record page
    def build_record(self, parent):
        p = wx.Panel(parent)
        self.header = wx.StaticText(p, label="")
        self.header.SetFont(self.header.GetFont().Scaled(1.2).Bold())
        self.tabs = wx.Notebook(p)
        self.tab_pages = []
        for n in TABS:
            pg = wx.Panel(self.tabs)
            pg.SetSizer(wx.BoxSizer(wx.VERTICAL))
            self.tabs.AddPage(pg, n)
            self.tab_pages.append(pg)
        self.tabs.Bind(wx.EVT_NOTEBOOK_PAGE_CHANGED, self.tab_changed)
        s = wx.BoxSizer(wx.VERTICAL)
        s.Add(self.header, 0, wx.BOTTOM, 8)
        s.Add(self.tabs, 1, wx.EXPAND)
        outer = wx.BoxSizer(wx.VERTICAL)
        outer.Add(s, 1, wx.ALL | wx.EXPAND, 16)
        p.SetSizer(outer)
        return p

    def set_status(self, s):
        self.SetStatusText(s)

    def start_search(self, _):
        q = self.proc_box.GetValue().strip()
        if not q or self.search_timer.IsRunning():
            return
        self.pending = q
        log_event("search", proc_no=q)
        self.found = None
        self.clear_results()
        self.search_btn.Disable()
        self.set_status("Searching...")
        self.search_timer.StartOnce(50 if Opt.fast else int(300 + Opt.rng.random() * 900))

    def finish_search(self, _):
        self.search_btn.Enable()
        r = Store.find(self.pending)
        if r is None:
            self.set_status("No match.")
            ask(self, "No procedure found for %s." % self.pending, "ok")
            self.proc_box.SetFocus()
            return
        vals = [r[k] for _, k, _ in COLS]
        if self.use_grid:
            self.grid.AppendRows(1)
            for i, v in enumerate(vals):
                self.grid.SetCellValue(0, i, v)
            self.grid.ClearSelection()
        else:
            i = self.list.InsertItem(0, vals[0])
            for c, v in enumerate(vals[1:], 1):
                self.list.SetItem(i, c, v)
        self.found = r
        self.set_status("1 procedure found. Select it, then Open.")

    def open_record(self, _):
        if not self.has_selection():
            return
        self.current = r = self.found
        log_event("open", proc_no=r["proc_no"])
        self.header.SetLabel("%s   MRN %s   DOB %s   %s   •   %s" %
                             (r["patient_name"], r["mrn"], r["dob"], r["sex"], r["proc_no"]))
        self.tabs.ChangeSelection(0)   # no page-changing events
        self.prev_tab = 0
        self.show_tab(0)
        self.book.SetSelection(1)
        self.record_page.Layout()
        self.set_status("Record open: " + r["proc_no"])

    def tab_changed(self, e):
        # PAGE_CHANGED, not PAGE_CHANGING: on a tab selected through UI Automation (no mouse),
        # wxMSW's CHANGING event reports the tab under the mouse pointer as the new page.
        t, frm = self.tabs.GetSelection(), self.prev_tab
        if self.current is None or t < 0 or t == frm:
            return
        if t == REPORTS and frm == MEDS and self.current["missing_field"]:
            self.tabs.ChangeSelection(frm)   # hold the tab change until the user answers
            text = "Record not filled: %s is missing. Continue anyway?" % self.current["missing_field"]

            def later():
                if ask(self, text, "yesno") == "Yes" and self.current:
                    self.tabs.ChangeSelection(t)
                    self.enter_tab(t)
            wx.CallAfter(later)
            return
        wx.CallAfter(self.enter_tab, t)

    def enter_tab(self, t):
        if self.current is None:
            return
        maybe_session_warning(self)
        self.prev_tab = t
        log_event("tab", proc_no=self.current["proc_no"], tab=TABS[t])
        self.show_tab(t)

    def show_tab(self, t):
        r = self.current
        pg = self.tab_pages[t]
        pg.DestroyChildren()
        s = pg.GetSizer()
        s.Clear()
        form = wx.FlexGridSizer(cols=2, vgap=6, hgap=24)

        def line(k, v):
            key = wx.StaticText(pg, label=k)
            key.SetForegroundColour(wx.Colour(0x69, 0x69, 0x69))
            form.Add(key)
            form.Add(wx.StaticText(pg, label=v if v else "—"))

        mf = r["missing_field"]
        if t == 0:
            line("Patient", r["patient_name"]); line("MRN", r["mrn"]); line("Date of birth", r["dob"]); line("Sex", r["sex"])
            line("Report", "Signed" if r["signed"] == "Y" else "Unsigned draft")
        elif t == 1:
            line("Procedure", r["procedure"]); line("Date", r["proc_date"]); line("Cardiologist", r["cardiologist"])
            line("Access site", "" if mf == "Access site" else "Right radial")
        elif t == 2:
            line("LVEF (%)", r["lvef"]); line("Aortic pressure (mmHg)", r["ao_pressure"]); line("LVEDP (mmHg)", r["lv_edp"])
            line("Cardiac output (L/min)", r["cardiac_output"])
            line("Fluoroscopy time", "" if mf == "Fluoroscopy time" else "8.4 min")
            line("Contrast volume", "" if mf == "Contrast volume" else "120 mL")
        elif t == 3:
            for m in r["medications"].split(";"):
                line("Medication", m.strip())
        else:
            docs = wx.StaticText(pg, label="Documents")
            docs.SetFont(docs.GetFont().Bold())
            s.Add(docs, 0, wx.ALL, 8)
            lst = wx.ListBox(pg, size=(420, 90), choices=[
                "%s_cath_report.pdf  (%s)" % (r["proc_no"], "signed" if r["signed"] == "Y" else "draft"),
                "Consent form (scanned)", "Discharge letter (pending)"])
            lst.SetSelection(0)
            s.Add(lst, 0, wx.LEFT | wx.RIGHT, 8)
            s.Add(wx.StaticText(pg, label="Use Actions › Export PDF... to save the catheterisation report."), 0, wx.ALL, 8)
        if form.GetItemCount():
            s.Add(form, 0, wx.ALL, 12)
        pg.Layout()

    def try_export(self, _):
        if self.current is None or self.book.GetSelection() != 1 or self.tabs.GetSelection() != REPORTS:
            self.set_status("Open a record's Reports tab to export.")
            return
        r = self.current
        if r["signed"] != "Y" and ask(self, "Unsigned report. Export a draft copy?", "yesno") != "Yes":
            return
        maybe_session_warning(self)
        dlg = wx.FileDialog(self, "Save report as", documents_dir(), r["proc_no"] + "_cath_report.pdf",
                            "PDF document (*.pdf)|*.pdf", wx.FD_SAVE | wx.FD_OVERWRITE_PROMPT)
        ok = dlg.ShowModal() == wx.ID_OK
        path = dlg.GetPath()
        dlg.Destroy()
        if not ok or not path:
            log_event("save_cancel", proc_no=r["proc_no"])
            return
        try:
            write_pdf(r, path)
            self.set_status("Saved " + os.path.normpath(path))
        except OSError:
            ask(self, "Could not write %s." % os.path.normpath(path), "ok")

    def home_click(self, _):
        if self.current is None or wx.GetActiveWindow() is not self:
            return
        log_event("home")
        self.current = self.found = None
        self.proc_box.SetValue("")
        self.clear_results()
        self.book.SetSelection(0)
        self.set_status("Ready. Enter a procedure number.")
        self.proc_box.SetFocus()


def main():
    app = wx.App(False)
    parse_args(sys.argv[1:], "wx", ("--grid",))
    grid = "--grid" in Opt.flags
    log_event("start", seed=Opt.seed, chaos="%.3f" % Opt.chaos, build="wx-grid" if grid else "wx", pid=os.getpid())
    if not Store.load(Opt.data):
        wx.MessageBox("Could not load the procedure list (data/procedures.csv).", CAPTION, wx.ICON_ERROR)
        return 1
    login = LoginDialog()
    ok = login.ShowModal() == wx.ID_OK
    login.Destroy()
    if not ok:
        return 0

    def show_main():
        w = MainFrame(grid)
        w.Show()
        w.Raise()
        w.proc_box.SetFocus()
        app.SetTopWindow(w)

    Splash(show_main).Show()
    app.MainLoop()
    return 0


if __name__ == "__main__":
    sys.exit(main())
