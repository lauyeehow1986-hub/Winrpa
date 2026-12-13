"""CardioSys — Textual build: a terminal (TUI) version of the synthetic cardiology-information-system
test target.

It runs in a console window, not a GUI one: under the console host (conhost.exe) or Windows
Terminal. What UI Automation sees of it is the terminal's, not the app's:
  - the window belongs to the terminal host process (conhost.exe, or WindowsTerminal.exe with
    OpenConsole.exe), so its PID is not this program's PID;
  - the whole screen is one text element with a UIA TextPattern: rows of characters, no widgets.
So a robot reads the screen as text, clicks character cells (Textual takes VT mouse input) and
types keystrokes. The prompts are drawn modal screens; Save As is a drawn dialog with a path field.

Run:  python cardiosys_tui.py [--chaos 0.2] [--seed N] [--fast] [--data path]
Log:  %TEMP%\\cardiosys\\tui-events.jsonl
All data is synthetic. This is a test target, not medical software.
"""

import ctypes
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "pyside"))
from cis_data import Opt, Store, documents_dir, log_event, parse_args, session_warning_due, write_pdf  # noqa: E402

from textual.app import App, ComposeResult  # noqa: E402
from textual.binding import Binding  # noqa: E402
from textual.containers import Horizontal, Vertical  # noqa: E402
from textual.screen import ModalScreen, Screen  # noqa: E402
from textual.widgets import (Button, ContentSwitcher, DataTable, Footer, Input, Label,  # noqa: E402
                             ProgressBar, Static, TabbedContent, TabPane)

TITLE = "CardioSys — Textual"
SIGN_IN = "CardioSys — Sign in"
TABS = ["Summary", "Procedure", "Haemodynamics", "Medications", "Reports"]
TAB_IDS = ["t-" + t.lower() for t in TABS]
COLS = [("Procedure no.", "proc_no"), ("MRN", "mrn"), ("Patient", "patient_name"), ("Procedure", "procedure"),
        ("Date", "proc_date"), ("Cardiologist", "cardiologist")]


def set_title(s):
    """The console's title is the window's (and the Windows Terminal tab's) name."""
    try:
        ctypes.windll.kernel32.SetConsoleTitleW(s)
    except Exception:
        pass


class Ask(ModalScreen):
    """A drawn warning: the message and its buttons, over the screen."""
    DEFAULT_CSS = """
    Ask { align: center middle; }
    #box { width: 64; height: auto; border: thick $warning; background: $surface; padding: 1 2; }
    #msg { width: 100%; margin-bottom: 1; }
    #btns { width: 100%; height: auto; align: center middle; }
    #btns Button { margin: 0 2; min-width: 10; }
    """

    def __init__(self, text, buttons):
        super().__init__()
        self.text, self.buttons = text, buttons

    def compose(self) -> ComposeResult:
        with Vertical(id="box"):
            yield Label("CardioSys")
            yield Static(self.text, id="msg")
            with Horizontal(id="btns"):
                for b in (["OK"] if self.buttons == "ok" else ["Yes", "No"]):
                    yield Button(b, id="b-" + b.lower(), variant="primary" if b != "No" else "default")

    def on_button_pressed(self, ev: Button.Pressed) -> None:
        ev.stop()
        self.dismiss(str(ev.button.label))


class SaveAs(ModalScreen):
    """The drawn Save As dialog: a file-name field with Save and Cancel."""
    DEFAULT_CSS = """
    SaveAs { align: center middle; }
    #box { width: 100%; height: auto; border: thick $primary; background: $surface; padding: 0 1; }
    #path { width: 100%; }
    #btns { width: 100%; height: auto; align: right middle; }
    #btns Button { margin: 0 1; min-width: 10; }
    """

    def __init__(self, initial):
        super().__init__()
        self.initial = initial

    def compose(self) -> ComposeResult:
        with Vertical(id="box"):
            yield Label("Save report as")
            yield Label("File name:")
            yield Input(self.initial, id="path")
            with Horizontal(id="btns"):
                yield Button("Save", id="b-save", variant="primary")
                yield Button("Cancel", id="b-cancel")

    def on_mount(self) -> None:
        self.query_one("#path", Input).focus()

    def on_input_submitted(self, ev: Input.Submitted) -> None:
        ev.stop()
        self.dismiss(ev.value.strip() or None)

    def on_button_pressed(self, ev: Button.Pressed) -> None:
        ev.stop()
        self.dismiss(self.query_one("#path", Input).value.strip() if ev.button.id == "b-save" else None)


class SignIn(Screen):
    DEFAULT_CSS = """
    SignIn { align: center middle; }
    #box { width: 60; height: auto; border: round $primary; padding: 1 2; }
    #box Input { width: 40; }
    #login { margin-top: 1; }
    """

    def compose(self) -> ComposeResult:
        with Vertical(id="box"):
            yield Label("[b]CardioSys[/b]")
            yield Label("Cardiology Information System (synthetic test build)")
            yield Label("User ID")
            yield Input(id="user")
            yield Label("Password")
            yield Input(id="pw", password=True)
            yield Button("Log in", id="login", variant="primary")

    def on_mount(self) -> None:
        set_title(SIGN_IN)
        self.query_one("#user", Input).focus()

    def on_input_submitted(self, ev: Input.Submitted) -> None:
        self.try_login()

    def on_button_pressed(self, ev: Button.Pressed) -> None:
        if ev.button.id == "login":
            self.try_login()

    def try_login(self):
        u = self.query_one("#user", Input).value.strip()
        pw = self.query_one("#pw", Input)
        if u == "cardio1" and pw.value == "Test-1234":  # synthetic test account
            log_event("login_ok", user=u)
            self.app.switch_screen(Splash())
        else:
            log_event("login_fail", user=u)
            pw.value = ""
            self.app.ask("Wrong user ID or password.", "ok", lambda _a: pw.focus())


class Splash(Screen):
    DEFAULT_CSS = """
    Splash { align: center middle; }
    #box { width: 60; height: auto; border: solid $primary; padding: 1 2; }
    """

    def compose(self) -> ComposeResult:
        with Vertical(id="box"):
            yield Label("[b]CardioSys[/b]")
            yield Label("Loading worklists and reference data...")
            yield ProgressBar(total=100, show_eta=False, id="bar")

    def on_mount(self) -> None:
        set_title("CardioSys — Loading")
        total = 300 if Opt.fast else int(2000 + Opt.rng.random() * 4000)
        self.steps, self.i = max(1, total // 50), 0
        self.timer = self.set_interval(0.05, self.tick)

    def tick(self):
        self.i += 1
        self.query_one("#bar", ProgressBar).progress = min(100, self.i * 100 / self.steps)
        if self.i >= self.steps:
            self.timer.stop()
            self.app.switch_screen(Main())


class Main(Screen):
    BINDINGS = [Binding("f2", "home", "Home"), Binding("f5", "export", "Export PDF")]
    DEFAULT_CSS = """
    #title { background: $primary; color: $text; width: 100%; padding: 0 1; }
    #home, #record { padding: 0 1; }
    #row { height: auto; }
    #row Label { padding: 1 1 0 0; }
    #proc { width: 30; }
    #results { height: 6; margin: 1 0; }
    #header { text-style: bold; margin-bottom: 1; }
    #pages { height: 1fr; }
    /* Not docked: the Footer docks to the bottom edge too, and two docked widgets overlap. */
    #status { height: 1; background: $panel; padding: 0 1; }
    TabPane { padding: 1 1; }
    """

    def compose(self) -> ComposeResult:
        yield Static(TITLE, id="title")
        with ContentSwitcher(initial="home", id="pages"):
            with Vertical(id="home"):
                yield Label("[b]Procedure search[/b]")
                yield Label("Find a catheterisation procedure by its number, e.g. CP-2026-0001.")
                with Horizontal(id="row"):
                    yield Label("Procedure no.")
                    yield Input(id="proc")
                    yield Button("Search", id="search")
                t = DataTable(id="results", cursor_type="row", zebra_stripes=False)
                yield t
                yield Button("Open", id="open", disabled=True)
            with Vertical(id="record"):
                yield Label("", id="header")
                with TabbedContent(id="tabs"):
                    for name, tid in zip(TABS, TAB_IDS):
                        with TabPane(name, id=tid):
                            yield Static("", id="body-" + tid)
                            if name == "Reports":
                                yield Button("Export PDF...", id="export")
        yield Static("", id="status")
        yield Footer()

    def on_mount(self) -> None:
        set_title(TITLE)
        t = self.query_one("#results", DataTable)
        for h, k in COLS:
            t.add_column(h, key=k)
        self.found = self.current = None
        self.prev_tab = TAB_IDS[0]
        self.searching = False
        self.allow_reports = False
        self.status("Ready. Enter a procedure number.")
        self.query_one("#proc", Input).focus()

    def status(self, s):
        self.query_one("#status", Static).update(s)

    @property
    def modal(self):
        return len(self.app.screen_stack) > 1 and self.app.screen is not self

    # ---- search
    def on_input_submitted(self, ev: Input.Submitted) -> None:
        if ev.input.id == "proc":
            self.start_search()

    def on_button_pressed(self, ev: Button.Pressed) -> None:
        b = ev.button.id
        if b == "search":
            self.start_search()
        elif b == "open":
            self.open_record()
        elif b == "export":
            self.action_export()

    def start_search(self):
        q = self.query_one("#proc", Input).value.strip()
        if not q or self.searching:
            return
        self.searching = True
        log_event("search", proc_no=q)
        self.found = None
        self.query_one("#results", DataTable).clear()
        self.query_one("#open", Button).disabled = True
        self.query_one("#search", Button).disabled = True
        self.status("Searching...")
        self.set_timer(0.05 if Opt.fast else 0.3 + Opt.rng.random() * 0.9, lambda: self.finish_search(q))

    def finish_search(self, q):
        self.searching = False
        self.query_one("#search", Button).disabled = False
        r = Store.find(q)
        if r is None:
            self.status("No match.")
            self.app.ask("No procedure found for %s." % q, "ok", lambda _a: self.query_one("#proc", Input).focus())
            return
        self.query_one("#results", DataTable).add_row(*[r[k] for _, k in COLS], key=r["proc_no"])
        self.found = r
        self.query_one("#open", Button).disabled = False
        self.status("1 procedure found. Select it, then Open.")

    def on_data_table_row_selected(self, ev: DataTable.RowSelected) -> None:
        self.open_record()

    # ---- record
    def open_record(self):
        if self.found is None or self.modal:
            return
        self.current = r = self.found
        log_event("open", proc_no=r["proc_no"])
        self.query_one("#header", Label).update("%s   MRN %s   DOB %s   %s   |   %s" %
                                                (r["patient_name"], r["mrn"], r["dob"], r["sex"], r["proc_no"]))
        for i, tid in enumerate(TAB_IDS):
            self.query_one("#body-" + tid, Static).update(self.tab_text(i))
        self.prev_tab = TAB_IDS[0]
        self.allow_reports = False
        self.query_one("#tabs", TabbedContent).active = TAB_IDS[0]
        self.query_one("#pages", ContentSwitcher).current = "record"
        self.status("Record open: " + r["proc_no"])

    def tab_text(self, t):
        r = self.current
        mf = r["missing_field"]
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
            docs = ["%s_cath_report.pdf  (%s)" % (r["proc_no"], "signed" if r["signed"] == "Y" else "draft"),
                    "Consent form (scanned)", "Discharge letter (pending)"]
            return "[b]Documents[/b]\n" + "\n".join("  " + d for d in docs) + \
                "\n\nPress Export PDF... (or F5) to save the catheterisation report."
        return "\n".join("%-26s %s" % (k, v if v else "-") for k, v in rows)

    def on_tabbed_content_tab_activated(self, ev: TabbedContent.TabActivated) -> None:
        if self.current is None:
            return
        t, frm = ev.pane.id, self.prev_tab
        if t == frm:
            return
        tabs = self.query_one("#tabs", TabbedContent)
        if t == TAB_IDS[4] and frm == TAB_IDS[3] and self.current["missing_field"] and not self.allow_reports:
            tabs.active = frm   # hold the tab change until the user answers
            text = "Record not filled: %s is missing. Continue anyway?" % self.current["missing_field"]

            def answered(a):
                if a == "Yes" and self.current:
                    self.allow_reports = True
                    tabs.active = t
            self.app.ask(text, "yesno", answered)
            return
        self.allow_reports = False
        self.prev_tab = t
        log_event("tab", proc_no=self.current["proc_no"], tab=TABS[TAB_IDS.index(t)])
        if session_warning_due():
            self.app.ask("Session will expire in 5 minutes.", "ok", lambda _a: None)

    # ---- export, home
    def action_export(self):
        if self.modal or self.current is None or self.query_one("#pages", ContentSwitcher).current != "record" \
                or self.query_one("#tabs", TabbedContent).active != TAB_IDS[4]:
            self.status("Open a record's Reports tab to export.")
            return
        r = self.current

        def after_draft(a):
            if a != "Yes":
                return
            if session_warning_due():
                self.app.ask("Session will expire in 5 minutes.", "ok", lambda _a: self.save_as(r))
            else:
                self.save_as(r)
        if r["signed"] != "Y":
            self.app.ask("Unsigned report. Export a draft copy?", "yesno", after_draft)
        else:
            after_draft("Yes")

    def save_as(self, r):
        initial = os.path.join(documents_dir(), r["proc_no"] + "_cath_report.pdf")

        def chosen(path):
            if not path:
                log_event("save_cancel", proc_no=r["proc_no"])
                return
            path = os.path.normpath(path)
            if not path.lower().endswith(".pdf"):
                path += ".pdf"
            if os.path.exists(path):
                self.app.ask("%s already exists. Replace it?" % os.path.basename(path), "yesno",
                             lambda a: self.write(r, path) if a == "Yes" else self.save_as(r))
            else:
                self.write(r, path)
        log_event("dialog", text="Save report as", kind="saveas")
        self.app.push_screen(SaveAs(initial), chosen)

    def write(self, r, path):
        try:
            write_pdf(r, path)
            self.status("Saved " + os.path.basename(path))
        except OSError:
            self.app.ask("Could not write %s." % path, "ok", lambda _a: None)

    def action_home(self):
        if self.current is None or self.modal:
            return
        log_event("home")
        self.current = self.found = None
        self.query_one("#proc", Input).value = ""
        self.query_one("#results", DataTable).clear()
        self.query_one("#open", Button).disabled = True
        self.query_one("#pages", ContentSwitcher).current = "home"
        self.status("Ready. Enter a procedure number.")
        self.query_one("#proc", Input).focus()


class CardioSysTui(App):
    TITLE = TITLE
    ENABLE_COMMAND_PALETTE = False
    BINDINGS = [Binding("ctrl+q", "quit", "Quit")]

    def on_mount(self) -> None:
        self.push_screen(SignIn())

    def ask(self, text, buttons, then):
        log_event("dialog", text=text, kind="modal")

        def done(answer):
            log_event("dialog_answer", text=text, answer=answer)
            then(answer)
        self.push_screen(Ask(text, buttons), done)


def main():
    parse_args(sys.argv[1:], "tui")
    host = "wt" if os.environ.get("WT_SESSION") else "conhost"
    log_event("start", seed=Opt.seed, chaos="%.3f" % Opt.chaos, build="tui", pid=os.getpid(), host=host,
              python=sys.version.split()[0])
    if not Store.load(Opt.data):
        print("Could not load the procedure list (data/procedures.csv).")
        return 1
    set_title(SIGN_IN)
    CardioSysTui().run()
    return 0


if __name__ == "__main__":
    sys.exit(main())
