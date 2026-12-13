"""CardioSys — Tkinter build of the synthetic cardiology-information-system test target.

Run the same file under two Tk versions to compare them:
  py -3.12 cardiosys_tk.py   (Tk 8.6)      py -3.14 cardiosys_tk.py   (Tk 9.0)
Tk has no UI Automation or MSAA provider before Tk 9.1, so inside the window UIA sees only
unnamed "TkChild" panes: every Tk widget is its own child HWND, with bounds but no name, role,
value or pattern. What Tk does hand to Windows is native:
  - the menu bar is a Win32 menu (UIA MenuItems through Windows' own proxy);
  - messagebox.* are Win32 MessageBoxes (#32770) and filedialog.asksaveasfilename is the shell's
    Save As dialog, so all the prompts and Save As are found and answered by UIA as usual.
Everything else (the entries, buttons, the ttk.Treeview results, ttk.Notebook tabs, the
icon-only Home button) has to be found from the screen or from HWND geometry and read back
by OCR or the clipboard.

Run:  pythonw cardiosys_tk.py [--chaos 0.2] [--seed N] [--fast] [--data path]
Log:  %TEMP%\\cardiosys\\tk-events.jsonl
All data is synthetic. This is a test target, not medical software.
"""

import os
import sys
import tkinter as tk
from tkinter import filedialog, messagebox, ttk

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "pyside"))
from cis_data import Opt, Store, documents_dir, log_event, parse_args, session_warning_due, write_pdf  # noqa: E402

TITLE = "CardioSys — Tkinter"
SIGN_IN = "CardioSys — Sign in"
CAPTION = "CardioSys"
TABS = ["Summary", "Procedure", "Haemodynamics", "Medications", "Reports"]
MEDS, REPORTS = 3, 4
COLS = [("Procedure no.", "proc_no", 120), ("MRN", "mrn", 90), ("Patient", "patient_name", 160),
        ("Procedure", "procedure", 170), ("Date", "proc_date", 90), ("Cardiologist", "cardiologist", 130)]
FONT = ("Segoe UI", 10)


def ask(parent, text, buttons):
    log_event("dialog", text=text, kind="messagebox")
    if buttons == "ok":
        messagebox.showinfo(CAPTION, text, parent=parent)
        answer = "OK"
    else:
        answer = "Yes" if messagebox.askyesno(CAPTION, text, icon="warning", parent=parent) else "No"
    log_event("dialog_answer", text=text, answer=answer)
    return answer


def maybe_session_warning(parent):
    if session_warning_due():
        ask(parent, "Session will expire in 5 minutes.", "ok")


def house_icon(master):
    """A 20x20 house drawn pixel by pixel: an icon-only button, as many Tk apps have."""
    img = tk.PhotoImage(master=master, width=20, height=20)
    ink = "#483D8B"
    for i in range(9):
        img.put(ink, to=(10 - i, 2 + i, 12 - i, 4 + i))
        img.put(ink, to=(9 + i, 2 + i, 11 + i, 4 + i))
    img.put(ink, to=(4, 10, 6, 18))
    img.put(ink, to=(14, 10, 16, 18))
    img.put(ink, to=(4, 16, 16, 18))
    img.put("#B8860B", to=(8, 12, 12, 18))
    return img


class App:
    def __init__(self, root):
        self.root = root
        self.found = self.current = None
        self.prev_tab = 0
        self.searching = False
        self.modal = False
        root.withdraw()
        self.sign_in()

    # ---- sign in, splash
    def sign_in(self):
        w = self.login = tk.Toplevel(self.root)
        w.title(SIGN_IN)
        w.resizable(False, False)
        w.protocol("WM_DELETE_WINDOW", self.root.destroy)
        f = ttk.Frame(w, padding=18)
        f.pack()
        ttk.Label(f, text="CardioSys", font=("Segoe UI", 16, "bold")).pack(anchor="w")
        ttk.Label(f, text="Cardiology Information System (synthetic test build)").pack(anchor="w", pady=(0, 10))
        ttk.Label(f, text="User ID").pack(anchor="w")
        self.user = ttk.Entry(f, width=32, font=FONT)
        self.user.pack(anchor="w", pady=(0, 6))
        ttk.Label(f, text="Password").pack(anchor="w")
        self.pw = ttk.Entry(f, width=32, show="•", font=FONT)
        self.pw.pack(anchor="w", pady=(0, 8))
        ttk.Button(f, text="Log in", command=self.try_login).pack(anchor="e")
        w.bind("<Return>", lambda e: self.try_login())
        self.centre(w)
        self.user.focus_set()

    def centre(self, w):
        w.update_idletasks()
        x = (w.winfo_screenwidth() - w.winfo_reqwidth()) // 2
        y = (w.winfo_screenheight() - w.winfo_reqheight()) // 3
        w.geometry("+%d+%d" % (x, y))

    def try_login(self):
        u = self.user.get().strip()
        if u == "cardio1" and self.pw.get() == "Test-1234":  # synthetic test account
            log_event("login_ok", user=u)
            self.login.destroy()
            self.splash()
        else:
            log_event("login_fail", user=u)
            ask(self.login, "Wrong user ID or password.", "ok")
            self.pw.delete(0, "end")
            self.pw.focus_set()

    def splash(self):
        s = tk.Toplevel(self.root)
        s.title("CardioSys — Loading")
        s.overrideredirect(True)
        s.attributes("-topmost", True)
        f = ttk.Frame(s, padding=16, relief="solid", borderwidth=1)
        f.pack()
        ttk.Label(f, text="CardioSys", font=("Segoe UI", 16, "bold")).pack(anchor="w")
        ttk.Label(f, text="Loading worklists and reference data...").pack(anchor="w", pady=6)
        bar = ttk.Progressbar(f, length=360, maximum=100)
        bar.pack()
        self.centre(s)
        total = 300 if Opt.fast else int(2000 + Opt.rng.random() * 4000)
        steps = max(1, total // 50)

        def tick(i=0):
            bar["value"] = min(100, i * 100 / steps)
            if i >= steps:
                s.destroy()
                self.build_main()
            else:
                s.after(50, tick, i + 1)
        tick()

    # ---- main window
    def build_main(self):
        w = self.main = tk.Toplevel(self.root)
        w.title(TITLE)
        w.geometry("1000x680")
        w.protocol("WM_DELETE_WINDOW", self.root.destroy)
        mb = tk.Menu(w)
        fm = tk.Menu(mb, tearoff=False)
        fm.add_command(label="Exit", command=self.root.destroy)
        am = tk.Menu(mb, tearoff=False)
        am.add_command(label="Print...", state="disabled")
        am.add_command(label="Export PDF...", command=self.try_export)
        am.add_separator()
        am.add_command(label="Sign report", state="disabled")
        mb.add_cascade(label="File", menu=fm)
        mb.add_cascade(label="Actions", menu=am)
        w.config(menu=mb)

        tb = ttk.Frame(w, padding=(4, 2))
        tb.pack(fill="x")
        self.icon = house_icon(w)
        ttk.Button(tb, image=self.icon, command=self.home_click).pack(side="left")
        ttk.Button(tb, text="Refresh", state="disabled").pack(side="left", padx=2)
        ttk.Button(tb, text="Print", state="disabled").pack(side="left", padx=2)
        ttk.Separator(w).pack(fill="x")
        self.status = ttk.Label(w, text="", relief="sunken", padding=(6, 2))
        self.status.pack(side="bottom", fill="x")

        self.body = ttk.Frame(w, padding=16)
        self.body.pack(fill="both", expand=True)
        self.home_page = self.build_home(self.body)
        self.record_page = self.build_record(self.body)
        self.home_page.pack(fill="both", expand=True)
        self.set_status("Ready. Enter a procedure number.")
        w.lift()
        w.focus_force()
        self.proc_box.focus_set()

    def build_home(self, parent):
        p = ttk.Frame(parent)
        ttk.Label(p, text="Procedure search", font=("Segoe UI", 13, "bold")).pack(anchor="w")
        ttk.Label(p, text="Find a catheterisation procedure by its number, e.g. CP-2026-0001.").pack(anchor="w", pady=(2, 10))
        row = ttk.Frame(p)
        row.pack(anchor="w", pady=(0, 10))
        ttk.Label(row, text="Procedure no.").pack(side="left", padx=(0, 8))
        self.proc_box = ttk.Entry(row, width=24, font=FONT)
        self.proc_box.pack(side="left", padx=(0, 8))
        self.proc_box.bind("<Return>", lambda e: self.start_search())
        self.search_btn = ttk.Button(row, text="Search", command=self.start_search)
        self.search_btn.pack(side="left")
        self.tree = ttk.Treeview(p, columns=[c[1] for c in COLS], show="headings", height=10, selectmode="browse")
        for h, k, wd in COLS:
            self.tree.heading(k, text=h, anchor="w")
            self.tree.column(k, width=wd, anchor="w")
        self.tree.pack(anchor="w", pady=(0, 10))
        self.tree.bind("<<TreeviewSelect>>", lambda e: self.sync_open())
        self.tree.bind("<Double-1>", lambda e: self.open_record())
        self.open_btn = ttk.Button(p, text="Open", state="disabled", command=self.open_record)
        self.open_btn.pack(anchor="w")
        return p

    def build_record(self, parent):
        p = ttk.Frame(parent)
        self.header = ttk.Label(p, text="", font=("Segoe UI", 12, "bold"))
        self.header.pack(anchor="w", pady=(0, 8))
        self.tabs = ttk.Notebook(p)
        self.tab_pages = []
        for n in TABS:
            f = ttk.Frame(self.tabs, padding=12)
            self.tabs.add(f, text=n)
            self.tab_pages.append(f)
        self.tabs.pack(fill="both", expand=True)
        self.tabs.bind("<<NotebookTabChanged>>", self.tab_changed)
        return p

    def set_status(self, s):
        self.status.config(text=s)

    def sync_open(self):
        self.open_btn.config(state="normal" if self.found is not None and self.tree.selection() else "disabled")

    def start_search(self):
        q = self.proc_box.get().strip()
        if not q or self.searching:
            return
        self.searching = True
        log_event("search", proc_no=q)
        self.found = None
        self.tree.delete(*self.tree.get_children())
        self.sync_open()
        self.search_btn.config(state="disabled")
        self.set_status("Searching...")
        self.main.after(50 if Opt.fast else int(300 + Opt.rng.random() * 900), self.finish_search, q)

    def finish_search(self, q):
        self.searching = False
        self.search_btn.config(state="normal")
        r = Store.find(q)
        if r is None:
            self.set_status("No match.")
            self.modal_ask("No procedure found for %s." % q, "ok")
            self.proc_box.focus_set()
            return
        self.tree.insert("", "end", values=[r[k] for _, k, _ in COLS])
        self.found = r
        self.set_status("1 procedure found. Select it, then Open.")

    def modal_ask(self, text, buttons):
        self.modal = True
        try:
            return ask(self.main, text, buttons)
        finally:
            self.modal = False

    def open_record(self):
        if self.found is None or not self.tree.selection():
            return
        self.current = r = self.found
        log_event("open", proc_no=r["proc_no"])
        self.header.config(text="%s   MRN %s   DOB %s   %s   •   %s" %
                           (r["patient_name"], r["mrn"], r["dob"], r["sex"], r["proc_no"]))
        self.prev_tab = 0
        self.show_tab(0)
        self.tabs.select(0)   # fires <<NotebookTabChanged>> later; prev_tab already 0, so ignored
        self.home_page.pack_forget()
        self.record_page.pack(fill="both", expand=True)
        self.set_status("Record open: " + r["proc_no"])

    def tab_changed(self, _):
        t, frm = self.tabs.index("current"), self.prev_tab
        if self.current is None or t == frm:
            return
        if t == REPORTS and frm == MEDS and self.current["missing_field"]:
            self.tabs.select(frm)   # hold the tab change until the user answers
            text = "Record not filled: %s is missing. Continue anyway?" % self.current["missing_field"]

            def later():
                if self.modal_ask(text, "yesno") == "Yes" and self.current:
                    self.prev_tab = t
                    self.tabs.select(t)
                    self.enter_tab(t, already=True)
            self.main.after_idle(later)
            return
        self.prev_tab = t
        self.main.after_idle(self.enter_tab, t)

    def enter_tab(self, t, already=False):
        if self.current is None:
            return
        if session_warning_due():
            self.modal_ask("Session will expire in 5 minutes.", "ok")
        self.prev_tab = t
        log_event("tab", proc_no=self.current["proc_no"], tab=TABS[t])
        self.show_tab(t)

    def show_tab(self, t):
        r = self.current
        pg = self.tab_pages[t]
        for c in pg.winfo_children():
            c.destroy()
        mf = r["missing_field"]
        rows = []
        if t == 0:
            rows = [("Patient", r["patient_name"]), ("MRN", r["mrn"]), ("Date of birth", r["dob"]), ("Sex", r["sex"]),
                    ("Report", "Signed" if r["signed"] == "Y" else "Unsigned draft")]
        elif t == 1:
            rows = [("Procedure", r["procedure"]), ("Date", r["proc_date"]), ("Cardiologist", r["cardiologist"]),
                    ("Access site", "" if mf == "Access site" else "Right radial")]
        elif t == 2:
            rows = [("LVEF (%)", r["lvef"]), ("Aortic pressure (mmHg)", r["ao_pressure"]), ("LVEDP (mmHg)", r["lv_edp"]),
                    ("Cardiac output (L/min)", r["cardiac_output"]),
                    ("Fluoroscopy time", "" if mf == "Fluoroscopy time" else "8.4 min"),
                    ("Contrast volume", "" if mf == "Contrast volume" else "120 mL")]
        elif t == 3:
            rows = [("Medication", m.strip()) for m in r["medications"].split(";")]
        else:
            ttk.Label(pg, text="Documents", font=("Segoe UI", 10, "bold")).grid(row=0, column=0, sticky="w")
            lb = tk.Listbox(pg, width=48, height=4, font=FONT, exportselection=False)
            for d in ["%s_cath_report.pdf  (%s)" % (r["proc_no"], "signed" if r["signed"] == "Y" else "draft"),
                      "Consent form (scanned)", "Discharge letter (pending)"]:
                lb.insert("end", d)
            lb.selection_set(0)
            lb.grid(row=1, column=0, sticky="w", pady=4)
            ttk.Label(pg, text="Use Actions › Export PDF... to save the catheterisation report.").grid(row=2, column=0, sticky="w")
            return
        for i, (k, v) in enumerate(rows):
            ttk.Label(pg, text=k, foreground="#696969").grid(row=i, column=0, sticky="w", padx=(0, 24), pady=3)
            ttk.Label(pg, text=v if v else "—").grid(row=i, column=1, sticky="w", pady=3)

    def try_export(self):
        if self.current is None or self.tabs.index("current") != REPORTS or not self.record_page.winfo_ismapped():
            self.set_status("Open a record's Reports tab to export.")
            return
        r = self.current
        self.modal = True
        try:
            if r["signed"] != "Y" and ask(self.main, "Unsigned report. Export a draft copy?", "yesno") != "Yes":
                return
            maybe_session_warning(self.main)
            path = filedialog.asksaveasfilename(parent=self.main, title="Save report as", initialdir=documents_dir(),
                                                initialfile=r["proc_no"] + "_cath_report.pdf", defaultextension=".pdf",
                                                filetypes=[("PDF document", "*.pdf")], confirmoverwrite=True)
            if not path:
                log_event("save_cancel", proc_no=r["proc_no"])
                return
            try:
                write_pdf(r, path)
                self.set_status("Saved " + os.path.normpath(path))
            except OSError:
                ask(self.main, "Could not write %s." % os.path.normpath(path), "ok")
        finally:
            self.modal = False

    def home_click(self):
        if self.current is None or self.modal:
            return
        log_event("home")
        self.current = self.found = None
        self.proc_box.delete(0, "end")
        self.tree.delete(*self.tree.get_children())
        self.sync_open()
        self.record_page.pack_forget()
        self.home_page.pack(fill="both", expand=True)
        self.set_status("Ready. Enter a procedure number.")
        self.proc_box.focus_set()


def main():
    try:   # crisp text (and so better OCR) on a scaled display; must come before the first window
        import ctypes
        ctypes.windll.shcore.SetProcessDpiAwareness(1)
    except Exception:
        pass
    root = tk.Tk()
    parse_args(sys.argv[1:], "tk")
    log_event("start", seed=Opt.seed, chaos="%.3f" % Opt.chaos, build="tk", pid=os.getpid(),
              tk=root.tk.call("info", "patchlevel"), python=sys.version.split()[0])
    if not Store.load(Opt.data):
        messagebox.showerror(CAPTION, "Could not load the procedure list (data/procedures.csv).")
        return 1
    App(root)
    root.mainloop()
    return 0


if __name__ == "__main__":
    sys.exit(main())
