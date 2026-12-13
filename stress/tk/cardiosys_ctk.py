"""CardioSys — CustomTkinter build of the synthetic cardiology-information-system test target.

CustomTkinter draws its widgets on Tk canvases, so UI Automation sees what it sees in any Tk app
(unnamed "TkChild" panes) and less: no native menu bar, no native message boxes. What a typical
CustomTkinter app looks like, and what this build does:
  - every button, entry, tab and table cell is a canvas drawing with no name or role;
  - the warnings are drawn CTkToplevel popups (CustomTkinter has no message box), titled
    "CardioSys", with drawn Yes / No / OK buttons, opened at a random spot over the window;
  - Home is an icon-only button (find it by image template: the app writes tk/home_icon.png);
  - entries show grey placeholder text ("User ID", "Password", "CP-YYYY-NNNN") instead of labels;
  - dark appearance by default (--light for light);
  - Save As is still the shell's own dialog (tkinter.filedialog), as in real CustomTkinter apps.

Run:  pythonw cardiosys_ctk.py [--chaos 0.2] [--seed N] [--fast] [--light] [--data path]
Log:  %TEMP%\\cardiosys\\ctk-events.jsonl
All data is synthetic. This is a test target, not medical software.
"""

import os
import sys
import tkinter as tk
from tkinter import filedialog

import customtkinter as ctk

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "pyside"))
from cis_data import Opt, Store, documents_dir, log_event, parse_args, session_warning_due, write_pdf  # noqa: E402

TITLE = "CardioSys — CustomTkinter"
SIGN_IN = "CardioSys — Sign in"
CAPTION = "CardioSys"
TABS = ["Summary", "Procedure", "Haemodynamics", "Medications", "Reports"]
MEDS, REPORTS = 3, 4
COLS = [("Procedure no.", "proc_no", 130), ("MRN", "mrn", 100), ("Patient", "patient_name", 160),
        ("Procedure", "procedure", 190), ("Date", "proc_date", 100), ("Cardiologist", "cardiologist", 130)]
ICON_PNG = os.path.join(HERE, "home_icon.png")


def house_icon(master):
    """22x22 gold house on a transparent background; written to tk/home_icon.png for template matching."""
    img = tk.PhotoImage(master=master, width=22, height=22)
    ink, door = "#E8B931", "#8B5A2B"
    for i in range(10):
        img.put(ink, to=(11 - i, 1 + i, 13 - i, 3 + i))
        img.put(ink, to=(10 + i, 1 + i, 12 + i, 3 + i))
    img.put(ink, to=(4, 10, 18, 21))
    img.put(door, to=(9, 14, 13, 21))
    try:
        img.write(ICON_PNG, format="png")
    except tk.TclError:
        pass
    return img


class Popup:
    """A drawn modal warning: a CTkToplevel with a message and drawn buttons."""

    def __init__(self, app, text, buttons):
        self.answer = None
        parent = app.main if app.main is not None else app.root
        log_event("dialog", text=text, kind="ctk-popup")
        w = self.w = ctk.CTkToplevel(parent)
        w.title(CAPTION)
        w.resizable(False, False)
        w.transient(parent)
        w.protocol("WM_DELETE_WINDOW", lambda: None)
        f = ctk.CTkFrame(w, corner_radius=0)
        f.pack(fill="both", expand=True)
        ctk.CTkLabel(f, text=text, wraplength=360, justify="left", font=ctk.CTkFont(size=14)).pack(padx=22, pady=(20, 14), anchor="w")
        row = ctk.CTkFrame(f, fg_color="transparent")
        row.pack(padx=22, pady=(0, 18), anchor="e")
        for b in buttons:
            ctk.CTkButton(row, text=b, width=80, command=lambda b=b: self.done(b)).pack(side="left", padx=4)
        w.update_idletasks()
        # Anywhere over the main window (a fixed seed gives the same spots).
        px, py = parent.winfo_rootx(), parent.winfo_rooty()
        pw, ph = max(parent.winfo_width(), 500), max(parent.winfo_height(), 400)
        ww, wh = w.winfo_reqwidth(), w.winfo_reqheight()
        x = px + int(Opt.rng.random() * max(1, pw - ww))
        y = py + int(Opt.rng.random() * max(1, ph - wh))
        w.geometry("+%d+%d" % (x, y))
        w.lift()
        w.after(50, self.grab)
        parent.wait_window(w)
        log_event("dialog_answer", text=text, answer=self.answer)

    def grab(self):
        try:
            self.w.grab_set()
            self.w.focus_force()
        except tk.TclError:
            pass

    def done(self, b):
        self.answer = b
        self.w.grab_release()
        self.w.destroy()


class App:
    def __init__(self, root):
        self.root = root
        self.main = None
        self.found = self.current = None
        self.prev_tab = 0
        self.searching = self.modal = self.selected = False
        self.sign_in()

    def ask(self, text, buttons):
        self.modal = True
        try:
            return Popup(self, text, buttons).answer
        finally:
            self.modal = False

    # ---- sign in, splash
    def sign_in(self):
        r = self.root
        r.title(SIGN_IN)
        r.resizable(False, False)
        f = self.login = ctk.CTkFrame(r, corner_radius=0)
        f.pack(fill="both", expand=True)
        ctk.CTkLabel(f, text="CardioSys", font=ctk.CTkFont(size=24, weight="bold")).pack(padx=28, pady=(24, 0), anchor="w")
        ctk.CTkLabel(f, text="Cardiology Information System (synthetic test build)").pack(padx=28, pady=(0, 14), anchor="w")
        self.user = ctk.CTkEntry(f, width=280, placeholder_text="User ID")
        self.user.pack(padx=28, pady=6)
        self.pw = ctk.CTkEntry(f, width=280, placeholder_text="Password", show="•")
        self.pw.pack(padx=28, pady=6)
        ctk.CTkButton(f, text="Log in", width=110, command=self.try_login).pack(padx=28, pady=(10, 24), anchor="e")
        r.bind("<Return>", lambda e: self.try_login())
        r.update_idletasks()
        r.geometry("+%d+%d" % ((r.winfo_screenwidth() - r.winfo_reqwidth()) // 2, (r.winfo_screenheight() - r.winfo_reqheight()) // 3))
        r.after(100, self.user.focus_set)

    def try_login(self):
        if self.main is not None or self.modal:
            return
        u = self.user.get().strip()
        if u == "cardio1" and self.pw.get() == "Test-1234":  # synthetic test account
            log_event("login_ok", user=u)
            self.root.unbind("<Return>")
            self.root.withdraw()
            self.splash()
        else:
            log_event("login_fail", user=u)
            self.ask("Wrong user ID or password.", ["OK"])
            self.pw.delete(0, "end")
            self.pw.focus_set()

    def splash(self):
        s = ctk.CTkToplevel(self.root)
        s.title("CardioSys — Loading")
        s.overrideredirect(True)
        s.attributes("-topmost", True)
        ctk.CTkLabel(s, text="CardioSys", font=ctk.CTkFont(size=24, weight="bold")).pack(padx=20, pady=(16, 0), anchor="w")
        ctk.CTkLabel(s, text="Loading worklists and reference data...").pack(padx=20, anchor="w")
        bar = ctk.CTkProgressBar(s, width=360)
        bar.set(0)
        bar.pack(padx=20, pady=(8, 18))
        s.update_idletasks()
        s.geometry("+%d+%d" % ((s.winfo_screenwidth() - s.winfo_reqwidth()) // 2, (s.winfo_screenheight() - s.winfo_reqheight()) // 3))
        total = 300 if Opt.fast else int(2000 + Opt.rng.random() * 4000)
        steps = max(1, total // 50)

        def tick(i=0):
            bar.set(min(1.0, i / steps))
            if i >= steps:
                s.destroy()
                self.build_main()
            else:
                s.after(50, tick, i + 1)
        tick()

    # ---- main window
    def build_main(self):
        w = self.main = ctk.CTkToplevel(self.root)
        w.title(TITLE)
        w.geometry("1060x700+80+60")
        w.protocol("WM_DELETE_WINDOW", self.root.destroy)
        top = ctk.CTkFrame(w, corner_radius=0, height=48)
        top.pack(fill="x")
        self.icon = house_icon(w)
        ctk.CTkButton(top, image=self.icon, text="", width=40, height=34, command=self.home_click).pack(side="left", padx=(8, 4), pady=6)
        ctk.CTkLabel(top, text="CardioSys", font=ctk.CTkFont(size=16, weight="bold")).pack(side="left", padx=8)
        ctk.CTkButton(top, text="Print", width=70, state="disabled").pack(side="right", padx=8)
        ctk.CTkButton(top, text="Refresh", width=80, state="disabled").pack(side="right")
        self.status = ctk.CTkLabel(w, text="", anchor="w")
        self.status.pack(side="bottom", fill="x", padx=12, pady=4)
        self.body = ctk.CTkFrame(w, fg_color="transparent")
        self.body.pack(fill="both", expand=True, padx=16, pady=10)
        self.home_page = self.build_home(self.body)
        self.record_page = self.build_record(self.body)
        self.home_page.pack(fill="both", expand=True)
        self.set_status("Ready. Enter a procedure number.")
        w.after(250, lambda: (w.lift(), w.focus_force(), self.proc_box.focus_set()))

    def build_home(self, parent):
        p = ctk.CTkFrame(parent, fg_color="transparent")
        ctk.CTkLabel(p, text="Procedure search", font=ctk.CTkFont(size=18, weight="bold")).pack(anchor="w")
        row = ctk.CTkFrame(p, fg_color="transparent")
        row.pack(anchor="w", pady=10)
        ctk.CTkLabel(row, text="Procedure no.").pack(side="left", padx=(0, 10))
        self.proc_box = ctk.CTkEntry(row, width=200, placeholder_text="CP-YYYY-NNNN")
        self.proc_box.pack(side="left", padx=(0, 10))
        self.proc_box.bind("<Return>", lambda e: self.start_search())
        self.search_btn = ctk.CTkButton(row, text="Search", width=90, command=self.start_search)
        self.search_btn.pack(side="left")
        table = ctk.CTkFrame(p)
        table.pack(anchor="w", pady=(4, 10))
        for c, (h, _, wd) in enumerate(COLS):
            ctk.CTkLabel(table, text=h, width=wd, anchor="w", font=ctk.CTkFont(weight="bold")).grid(row=0, column=c, padx=6, pady=(6, 2))
        self.row_cells = []
        for c, (_, _, wd) in enumerate(COLS):
            lab = ctk.CTkLabel(table, text="", width=wd, anchor="w", corner_radius=4)
            lab.grid(row=1, column=c, padx=6, pady=(2, 8))
            lab.bind("<Button-1>", lambda e: self.select_row())
            lab.bind("<Double-Button-1>", lambda e: (self.select_row(), self.open_record()))
            self.row_cells.append(lab)
        self.open_btn = ctk.CTkButton(p, text="Open", width=90, state="disabled", command=self.open_record)
        self.open_btn.pack(anchor="w")
        return p

    def build_record(self, parent):
        p = ctk.CTkFrame(parent, fg_color="transparent")
        self.header = ctk.CTkLabel(p, text="", font=ctk.CTkFont(size=16, weight="bold"))
        self.header.pack(anchor="w", pady=(0, 6))
        self.tabs = ctk.CTkTabview(p, command=self.tab_changed, anchor="w")
        for n in TABS:
            self.tabs.add(n)
        self.tabs.pack(fill="both", expand=True)
        return p

    def set_status(self, s):
        self.status.configure(text=s)

    def paint_row(self):
        colour = ("#3B8ED0", "#1F6AA5") if self.selected else "transparent"
        for lab in self.row_cells:
            lab.configure(fg_color=colour)
        self.open_btn.configure(state="normal" if self.found is not None and self.selected else "disabled")

    def select_row(self):
        if self.found is None:
            return
        self.selected = True
        self.paint_row()

    def start_search(self):
        q = self.proc_box.get().strip()
        if not q or self.searching or self.modal:
            return
        self.searching = True
        log_event("search", proc_no=q)
        self.found = None
        self.selected = False
        for lab in self.row_cells:
            lab.configure(text="")
        self.paint_row()
        self.search_btn.configure(state="disabled")
        self.set_status("Searching...")
        self.main.after(50 if Opt.fast else int(300 + Opt.rng.random() * 900), self.finish_search, q)

    def finish_search(self, q):
        self.searching = False
        self.search_btn.configure(state="normal")
        r = Store.find(q)
        if r is None:
            self.set_status("No match.")
            self.ask("No procedure found for %s." % q, ["OK"])
            self.proc_box.focus_set()
            return
        for lab, (_, k, _) in zip(self.row_cells, COLS):
            lab.configure(text=r[k])
        self.found = r
        self.set_status("Found at row 1. Select it, then Open.")

    def open_record(self):
        if self.found is None or not self.selected or self.modal:
            return
        self.current = r = self.found
        log_event("open", proc_no=r["proc_no"])
        self.header.configure(text="%s   MRN %s   DOB %s   %s   •   %s" %
                              (r["patient_name"], r["mrn"], r["dob"], r["sex"], r["proc_no"]))
        self.prev_tab = 0
        self.tabs.set(TABS[0])
        for t in range(len(TABS)):
            self.show_tab(t) if t == 0 else self.clear_tab(t)
        self.home_page.pack_forget()
        self.record_page.pack(fill="both", expand=True)
        self.set_status("Record open: " + r["proc_no"])

    def tab_changed(self):
        t, frm = TABS.index(self.tabs.get()), self.prev_tab
        if self.current is None or t == frm:
            return
        if self.modal:
            self.tabs.set(TABS[frm])
            return
        if t == REPORTS and frm == MEDS and self.current["missing_field"]:
            self.tabs.set(TABS[frm])   # hold the tab change until the user answers
            text = "Record not filled: %s is missing. Continue anyway?" % self.current["missing_field"]

            def later():
                if self.ask(text, ["Yes", "No"]) == "Yes" and self.current:
                    self.prev_tab = t
                    self.tabs.set(TABS[t])
                    self.enter_tab(t)
            self.main.after_idle(later)
            return
        self.prev_tab = t
        self.main.after_idle(self.enter_tab, t)

    def enter_tab(self, t):
        if self.current is None:
            return
        if session_warning_due():
            self.ask("Session will expire in 5 minutes.", ["OK"])
        log_event("tab", proc_no=self.current["proc_no"], tab=TABS[t])
        self.show_tab(t)

    def clear_tab(self, t):
        for c in self.tabs.tab(TABS[t]).winfo_children():
            c.destroy()

    def show_tab(self, t):
        r = self.current
        self.clear_tab(t)
        pg = self.tabs.tab(TABS[t])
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
            ctk.CTkLabel(pg, text="Documents", font=ctk.CTkFont(weight="bold")).grid(row=0, column=0, sticky="w", padx=8, pady=(8, 2))
            docs = ["%s_cath_report.pdf  (%s)" % (r["proc_no"], "signed" if r["signed"] == "Y" else "draft"),
                    "Consent form (scanned)", "Discharge letter (pending)"]
            for i, d in enumerate(docs):
                ctk.CTkLabel(pg, text=d, anchor="w").grid(row=1 + i, column=0, sticky="w", padx=16)
            ctk.CTkButton(pg, text="Export PDF...", width=130, command=self.try_export).grid(row=5, column=0, sticky="w", padx=8, pady=14)
            return
        for i, (k, v) in enumerate(rows):
            ctk.CTkLabel(pg, text=k, text_color=("#555555", "#9A9A9A"), anchor="w").grid(row=i, column=0, sticky="w", padx=(8, 28), pady=2)
            ctk.CTkLabel(pg, text=v if v else "—", anchor="w").grid(row=i, column=1, sticky="w", pady=2)

    def try_export(self):
        if self.current is None or self.modal:
            return
        r = self.current
        if r["signed"] != "Y" and self.ask("Unsigned report. Export a draft copy?", ["Yes", "No"]) != "Yes":
            return
        if session_warning_due():
            self.ask("Session will expire in 5 minutes.", ["OK"])
        self.modal = True
        try:
            path = filedialog.asksaveasfilename(parent=self.main, title="Save report as", initialdir=documents_dir(),
                                                initialfile=r["proc_no"] + "_cath_report.pdf", defaultextension=".pdf",
                                                filetypes=[("PDF document", "*.pdf")], confirmoverwrite=True)
        finally:
            self.modal = False
        if not path:
            log_event("save_cancel", proc_no=r["proc_no"])
            return
        try:
            write_pdf(r, path)
            self.set_status("Saved " + os.path.normpath(path))
        except OSError:
            self.ask("Could not write %s." % os.path.normpath(path), ["OK"])

    def home_click(self):
        if self.current is None or self.modal:
            return
        log_event("home")
        self.current = self.found = None
        self.selected = False
        self.proc_box.delete(0, "end")
        for lab in self.row_cells:
            lab.configure(text="")
        self.paint_row()
        self.record_page.pack_forget()
        self.home_page.pack(fill="both", expand=True)
        self.set_status("Ready. Enter a procedure number.")
        self.proc_box.focus_set()


def main():
    parse_args(sys.argv[1:], "ctk", ("--light",))
    ctk.set_appearance_mode("light" if "--light" in Opt.flags else "dark")
    root = ctk.CTk()
    log_event("start", seed=Opt.seed, chaos="%.3f" % Opt.chaos, build="ctk", pid=os.getpid(),
              ctk=ctk.__version__, tk=root.tk.call("info", "patchlevel"))
    if not Store.load(Opt.data):
        from tkinter import messagebox
        messagebox.showerror(CAPTION, "Could not load the procedure list (data/procedures.csv).")
        return 1
    App(root)
    root.mainloop()
    return 0


if __name__ == "__main__":
    sys.exit(main())
