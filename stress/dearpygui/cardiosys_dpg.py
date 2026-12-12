"""CardioSys - Dear PyGui build of the synthetic cardiology-information-system test target.

Same workflow, data and event log as the other builds (see ../DESIGN.md). Dear PyGui draws its
whole UI on the GPU inside one window, so UI Automation sees a single pane and nothing inside it:
no edits, no buttons, no tabs, no dialogs. The robot has to work from pixels and the keyboard:
OCR to find and read text, image templates for icons, keyboard focus and the clipboard to type
and read back.

What it gives winrpa that the other builds don't:
  - Every control, every warning and the Save As dialog are drawn: nothing to find by selector.
  - The Home button is an icon only (find it by image template).
  - Warnings pop up at random positions (--chaos), so they must be found on screen each time.
  - --theme light|dark changes every colour (templates and OCR must cope with both).
  - --offscreen opens the window partly off the right edge of the screen.
  - --font segoe|default: Segoe UI at 18 px (the default; most Dear PyGui apps load a TTF), or
    Dear PyGui's built-in 13 px bitmap font, which Windows OCR misreads.

Run:  pythonw cardiosys_dpg.py [--chaos 0.2] [--seed N] [--fast] [--theme dark|light]
                               [--font segoe|default] [--offscreen] [--rows 2000] [--data path]
Log:  %TEMP%\\cardiosys\\dearpygui-events.jsonl
All data is synthetic. This is a test target, not medical software.
"""

import csv
import ctypes
import datetime as _dt
import json
import os
import random
import sys
import time

import dearpygui.dearpygui as dpg

KIND = "dearpygui"
TITLE = "CardioSys — Dear PyGui"
SIGN_IN = "CardioSys — Sign in"


def set_title(title):
    """Set the viewport's title through SetWindowTextW. Dear PyGui hands the title to Windows as
    ANSI, so an em dash arrives as mojibake ("CardioSys \u00e2\u20ac\u201d Sign in"). It applies
    that title on its next frame, so the Unicode one is set a moment later."""
    dpg.set_viewport_title(title)
    after(0.15, lambda: unicode_title(title))
    after(0.6, lambda: unicode_title(title))


def unicode_title(title):
    user32 = ctypes.windll.user32
    pid = ctypes.c_ulong()
    found = []
    proto = ctypes.WINFUNCTYPE(ctypes.c_bool, ctypes.c_void_p, ctypes.c_void_p)

    def cb(hwnd, _):
        user32.GetWindowThreadProcessId(ctypes.c_void_p(hwnd), ctypes.byref(pid))
        if pid.value == os.getpid() and user32.IsWindowVisible(ctypes.c_void_p(hwnd)):
            found.append(hwnd)
        return True
    user32.EnumWindows(proto(cb), None)
    for hwnd in found:
        user32.SetWindowTextW(ctypes.c_void_p(hwnd), title)


TAB_NAMES = ["Summary", "Procedure", "Haemodynamics", "Medications", "Reports"]
MEDS_TAB, REPORTS_TAB = 3, 4


# ---------------------------------------------------------------- options, log, data

class Opt:
    chaos = 0.2
    seed = int(time.time() * 1000) & 0x7FFFFFFF
    fast = False
    theme = "dark"
    font = "segoe"
    offscreen = False
    rows = 2000
    data = ""
    rng = random.Random()


def parse_args(argv):
    here = os.path.dirname(os.path.abspath(__file__))
    Opt.data = os.path.join(here, "..", "data", "procedures.csv")
    i = 0
    while i < len(argv):
        a = argv[i]
        nxt = argv[i + 1] if i + 1 < len(argv) else None
        if a == "--chaos" and nxt is not None:
            Opt.chaos = float(nxt); i += 1
        elif a == "--seed" and nxt is not None:
            Opt.seed = int(nxt); i += 1
        elif a == "--theme" and nxt is not None:
            Opt.theme = nxt; i += 1
        elif a == "--rows" and nxt is not None:
            Opt.rows = int(nxt); i += 1
        elif a == "--data" and nxt is not None:
            Opt.data = nxt; i += 1
        elif a == "--fast":
            Opt.fast = True
        elif a == "--font" and nxt is not None:
            Opt.font = nxt; i += 1
        elif a == "--offscreen":
            Opt.offscreen = True
        i += 1
    Opt.chaos = max(0.0, min(1.0, Opt.chaos))
    Opt.rng = random.Random(Opt.seed)


def log_event(ev, **kv):
    try:
        d = os.path.join(os.environ.get("TEMP", "."), "cardiosys")
        os.makedirs(d, exist_ok=True)
        rec = {"ts": _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z",
               "app": KIND, "event": ev}
        rec.update({k: str(v) for k, v in kv.items()})
        with open(os.path.join(d, KIND + "-events.jsonl"), "a", encoding="utf-8", newline="\n") as f:
            f.write(json.dumps(rec, ensure_ascii=False, separators=(",", ":")) + "\n")
    except OSError:
        pass  # best-effort


class Store:
    procs = []
    worklist = []

    @classmethod
    def load(cls, path):
        if not os.path.exists(path):
            return False
        with open(path, encoding="utf-8", newline="") as f:
            cls.procs = [dict(r) for r in csv.DictReader(f)]
        filler_rng = random.Random(7)
        names = ["Tan", "Lim", "Ng", "Lee", "Wong", "Chua", "Goh", "Ong", "Koh", "Teo"]
        given = ["Wei", "Mei", "Hui", "Jun", "Ling", "Kai", "Yan", "Hao", "Xin", "Min"]
        procs = ["Coronary angiogram", "PCI with stent (LAD)", "Right heart cath", "Pacemaker check"]
        docs = ["Dr P. Nair", "Dr A. Seow", "Dr L. Chen", "Dr R. Iyer"]
        filler = []
        for i in range(max(0, Opt.rows - len(cls.procs))):
            filler.append({
                "proc_no": "CP-2025-%05d" % (i + 1),
                "mrn": "M%07d" % filler_rng.randint(1000000, 9999999),
                "patient_name": "%s %s" % (filler_rng.choice(given), filler_rng.choice(names)),
                "procedure": filler_rng.choice(procs),
                "proc_date": "2025-%02d-%02d" % (filler_rng.randint(1, 12), filler_rng.randint(1, 28)),
                "cardiologist": filler_rng.choice(docs),
                "filler": True,
            })
        cls.worklist = filler + cls.procs
        return bool(cls.procs)

    @classmethod
    def find(cls, proc_no):
        q = proc_no.strip().upper()
        for i, r in enumerate(cls.worklist):
            if not r.get("filler") and r["proc_no"].upper() == q:
                return i, r
        return -1, None


def make_pdf(r):
    def esc(s):
        out = []
        for c in s or "":
            if ord(c) < 32 or ord(c) > 126:
                out.append("?")
            elif c in "()\\":
                out.append("\\" + c)
            else:
                out.append(c)
        return "".join(out)

    lines = [
        "CardioSys - Cardiac Catheterisation Report",
        "SYNTHETIC TEST DATA - NOT A REAL PATIENT",
        "",
        "Procedure no: " + r["proc_no"],
        "Patient: %s   MRN: %s   DOB: %s   Sex: %s" % (r["patient_name"], r["mrn"], r["dob"], r["sex"]),
        "Procedure: %s   Date: %s" % (r["procedure"], r["proc_date"]),
        "Cardiologist: " + r["cardiologist"],
        "",
        "LVEF: %s%%   Aortic pressure: %s mmHg" % (r["lvef"], r["ao_pressure"]),
        "LVEDP: %s mmHg   Cardiac output: %s L/min" % (r["lv_edp"], r["cardiac_output"]),
        "Medications: " + (r["medications"] or "").replace(";", ", "),
        "",
        "Report status: signed" if r["signed"] == "Y" else "Report status: DRAFT (unsigned)",
    ]
    content = "BT /F1 11 Tf 50 790 Td 16 TL\n" + "".join("(%s) Tj T*\n" % esc(l) for l in lines) + "ET\n"
    objs = [
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        "<< /Length %d >>\nstream\n%sendstream" % (len(content), content),
    ]
    pdf = "%PDF-1.4\n"
    offs = []
    for i, o in enumerate(objs):
        offs.append(len(pdf))
        pdf += "%d 0 obj\n%s\nendobj\n" % (i + 1, o)
    xref = len(pdf)
    pdf += "xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
    pdf += "".join("%010d 00000 n \n" % o for o in offs)
    pdf += "trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, xref)
    return pdf.encode("ascii")


# ---------------------------------------------------------------- timers and dialogs

_timers = []  # (due, fn)


def after(seconds, fn):
    _timers.append((time.monotonic() + seconds, fn))


def run_timers():
    now = time.monotonic()
    due = [t for t in _timers if t[0] <= now]
    for t in due:
        _timers.remove(t)
        t[1]()


def delay(lo, hi):
    return 0.05 if Opt.fast else Opt.rng.uniform(lo, hi)


def ask(text, buttons, on_answer=None):
    """A drawn modal warning at a random place inside the window (no OS dialog exists)."""
    log_event("dialog", text=text, kind="popup")
    vw = max(400, dpg.get_viewport_client_width())
    vh = max(300, dpg.get_viewport_client_height())
    w = 380
    pos = [Opt.rng.randint(10, max(10, vw - w - 10)), Opt.rng.randint(40, max(40, vh - 170))]
    win = dpg.generate_uuid()

    def answer(_s=None, _a=None, label=None):
        dpg.delete_item(win)
        log_event("dialog_answer", text=text, answer=label)
        if on_answer:
            # A modal opened in the same frame that closes another one is never shown,
            # so whatever comes next (the Save dialog, another warning) waits a frame.
            after(0.05, lambda: on_answer(label))

    with dpg.window(tag=win, label="CardioSys", modal=True, no_close=True, no_collapse=True,
                    no_resize=True, autosize=True, pos=pos, min_size=[w, 90]):
        dpg.add_text(text, wrap=w - 20)
        dpg.add_spacer(height=6)
        with dpg.group(horizontal=True):
            for b in buttons:
                dpg.add_button(label=b, width=80, user_data=b,
                               callback=lambda s, a, u: answer(label=u))


def maybe_session_warning(then):
    if Opt.chaos > 0 and Opt.rng.random() < Opt.chaos:
        ask("Session will expire in 5 minutes.", ["OK"], lambda _a: then())
    else:
        then()


# ---------------------------------------------------------------- the app

class App:
    def __init__(self):
        self.current = None
        self.prev_tab = 0
        self.reverting = False
        self.found_index = -1
        self.pending_query = None

    # ---- login and splash
    def build_login(self):
        with dpg.window(tag="login", no_title_bar=True, no_move=True, no_resize=True):
            dpg.add_spacer(height=30)
            dpg.add_text("CardioSys", tag="login_title")
            dpg.add_text("Cardiology information system (synthetic test data)")
            dpg.add_spacer(height=16)
            dpg.add_input_text(tag="user", hint="User name", width=240)
            dpg.add_input_text(tag="password", hint="Password", password=True, width=240,
                               on_enter=True, callback=lambda: self.do_login())
            dpg.add_spacer(height=8)
            dpg.add_button(label="Log in", width=100, callback=lambda: self.do_login())
        dpg.set_primary_window("login", True)
        dpg.focus_item("user")

    def do_login(self):
        u = dpg.get_value("user").strip()
        p = dpg.get_value("password")
        if u == "cardio1" and p == "Test-1234":
            log_event("login_ok", user=u)
            dpg.set_primary_window("login", False)
            dpg.hide_item("login")
            self.show_splash()
        else:
            log_event("login_fail", user=u)
            dpg.set_value("password", "")
            ask("Invalid user name or password.", ["OK"], lambda _a: dpg.focus_item("password"))

    def show_splash(self):
        with dpg.window(tag="splash", no_title_bar=True, no_move=True, no_resize=True):
            dpg.add_spacer(height=80)
            dpg.add_text("Loading worklist ...")
        dpg.set_primary_window("splash", True)
        after(0.2 if Opt.fast else 1.5, self.show_main)

    # ---- main window
    def show_main(self):
        dpg.delete_item("splash")
        set_title(TITLE)
        with dpg.window(tag="main", no_title_bar=True, no_move=True, no_resize=True):
            with dpg.group(horizontal=True):
                dpg.add_image_button("home_icon", tag="home", width=24, height=24,
                                     callback=lambda: self.go_home())
                with dpg.tooltip("home"):
                    dpg.add_text("Home")
                dpg.add_text("CardioSys", tag="brand")
            dpg.add_separator()
            with dpg.group(tag="home_view"):
                self.build_home()
            with dpg.group(tag="record_view", show=False):
                self.build_record()
            dpg.add_separator()
            dpg.add_text("Ready.", tag="status")
        dpg.set_primary_window("main", True)
        with dpg.handler_registry():
            dpg.add_key_press_handler(dpg.mvKey_F, callback=self.on_ctrl_key, user_data="find")
            dpg.add_key_press_handler(dpg.mvKey_O, callback=self.on_ctrl_key, user_data="open")
        dpg.focus_item("proc_box")

    def on_ctrl_key(self, _s, _a, what):
        if not (dpg.is_key_down(dpg.mvKey_LControl) or dpg.is_key_down(dpg.mvKey_RControl)):
            return
        if what == "find" and dpg.is_item_shown("home_view"):
            dpg.focus_item("proc_box")
        elif what == "open" and dpg.is_item_shown("home_view") and dpg.is_item_enabled("open_btn"):
            self.open_found()

    def build_home(self):
        dpg.add_text("Procedure search")
        with dpg.group(horizontal=True):
            dpg.add_text("Procedure no.")
            dpg.add_input_text(tag="proc_box", hint="CP-YYYY-NNNN", width=160, uppercase=True,
                               on_enter=True, callback=lambda: self.do_search())
            dpg.add_button(label="Search", tag="search_btn", callback=lambda: self.do_search())
        with dpg.table(tag="grid", header_row=True, clipper=True, scrollY=True, height=-60,
                       row_background=True, borders_innerV=True, policy=dpg.mvTable_SizingStretchProp):
            for h in ["Procedure no.", "MRN", "Patient", "Procedure", "Date", "Cardiologist"]:
                dpg.add_table_column(label=h)
            for i, r in enumerate(Store.worklist):
                with dpg.table_row():
                    dpg.add_selectable(label=r["proc_no"], tag="row_%d" % i, span_columns=True,
                                       user_data=i, callback=self.on_row)
                    for k in ["mrn", "patient_name", "procedure", "proc_date", "cardiologist"]:
                        dpg.add_text(r[k])
        with dpg.group(horizontal=True):
            dpg.add_button(label="Open", tag="open_btn", width=90, enabled=False,
                           callback=lambda: self.open_found())

    def on_row(self, sender, value, i):
        if self.found_index >= 0 and self.found_index != i:
            dpg.set_value("row_%d" % self.found_index, False)
        self.found_index = i if value else -1
        r = Store.worklist[i] if value else None
        dpg.configure_item("open_btn", enabled=bool(r and not r.get("filler")))

    def do_search(self):
        q = dpg.get_value("proc_box").strip().upper()
        if not q:
            return
        log_event("search", proc_no=q)
        self.set_status("Searching ...")
        dpg.configure_item("search_btn", enabled=False)
        self.pending_query = q
        after(delay(0.3, 1.2), self.finish_search)

    def finish_search(self):
        q = self.pending_query
        dpg.configure_item("search_btn", enabled=True)
        i, r = Store.find(q)
        if r is None:
            self.set_status("No match.")
            ask("No procedure found for %s." % q, ["OK"], lambda _a: dpg.focus_item("proc_box"))
            return
        self.on_row(None, True, i)
        dpg.set_value("row_%d" % i, True)
        # Rows are a fixed height with the clipper, so scroll by row index.
        row_h = 13 + 2 * 2 + 4
        dpg.set_y_scroll("grid", max(0, (i - 2) * row_h))
        self.set_status("Found at row %d. Open it." % (i + 1))

    def open_found(self):
        if self.found_index < 0:
            return
        r = Store.worklist[self.found_index]
        if r.get("filler"):
            return
        self.current = r
        log_event("open", proc_no=r["proc_no"])
        # Clear the previous record's tab contents so a robot never reads stale values.
        for k in range(len(TAB_NAMES)):
            dpg.delete_item("tab_body_%d" % k, children_only=True)
        dpg.set_value("record_header", "%s  %s  (%s)" % (r["proc_no"], r["patient_name"], r["mrn"]))
        self.reverting = True
        dpg.set_value("tabs", "tab_0")
        self.reverting = False
        self.prev_tab = 0
        self.show_tab(0)
        dpg.hide_item("home_view")
        dpg.show_item("record_view")
        self.set_status("Record open: " + r["proc_no"])

    # ---- record tabs
    def build_record(self):
        dpg.add_text("", tag="record_header")
        with dpg.tab_bar(tag="tabs", callback=self.on_tab):
            for i, n in enumerate(TAB_NAMES):
                with dpg.tab(label=n, tag="tab_%d" % i):
                    dpg.add_group(tag="tab_body_%d" % i)

    def tab_index(self, tab_item):
        alias = dpg.get_item_alias(tab_item) or str(tab_item)
        return int(alias.split("_")[-1]) if alias.startswith("tab_") else 0

    def on_tab(self, _sender, tab_item):
        if self.reverting or self.current is None:
            return
        t = self.tab_index(tab_item)
        if t == self.prev_tab:
            return
        if t == REPORTS_TAB and self.prev_tab == MEDS_TAB and self.current.get("missing_field"):
            # Hold the change: go back to Medications and ask.
            self.reverting = True
            dpg.set_value("tabs", "tab_%d" % MEDS_TAB)
            self.reverting = False
            ask("Record not filled: %s is missing. Continue anyway?" % self.current["missing_field"],
                ["Yes", "No"], lambda a: self.enter_tab(t, force=True) if a == "Yes" else None)
            return
        self.enter_tab(t)

    def enter_tab(self, t, force=False):
        if force:
            self.reverting = True
            dpg.set_value("tabs", "tab_%d" % t)
            self.reverting = False
        self.prev_tab = t

        def done():
            log_event("tab", proc_no=self.current["proc_no"], tab=TAB_NAMES[t])
            self.show_tab(t)
        maybe_session_warning(done)

    def show_tab(self, t):
        r = self.current
        body = "tab_body_%d" % t
        dpg.delete_item(body, children_only=True)
        pairs = {
            0: [("Patient", r["patient_name"]), ("MRN", r["mrn"]), ("Date of birth", r["dob"]),
                ("Sex", r["sex"]), ("Procedure", r["procedure"])],
            1: [("Procedure", r["procedure"]), ("Date", r["proc_date"]), ("Cardiologist", r["cardiologist"]),
                ("Missing", r["missing_field"] or "-")],
            2: [("LVEF", r["lvef"] + " %"), ("Aortic pressure", r["ao_pressure"] + " mmHg"),
                ("LVEDP", r["lv_edp"] + " mmHg"), ("Cardiac output", r["cardiac_output"] + " L/min")],
            3: [("Medication %d" % (k + 1), m) for k, m in enumerate((r["medications"] or "").split(";"))],
            4: [("Report status", "signed" if r["signed"] == "Y" else "DRAFT (unsigned)")],
        }[t]
        with dpg.table(parent=body, header_row=False, policy=dpg.mvTable_SizingFixedFit):
            dpg.add_table_column()
            dpg.add_table_column()
            for k, v in pairs:
                with dpg.table_row():
                    dpg.add_text(k)
                    dpg.add_text(v)
        if t == REPORTS_TAB:
            dpg.add_spacer(parent=body, height=6)
            dpg.add_text("Documents", parent=body)
            dpg.add_listbox(["Catheterisation report " + r["proc_no"], "Haemodynamic tracing", "Consent form"],
                            parent=body, num_items=3, width=320)
            dpg.add_spacer(parent=body, height=6)
            dpg.add_button(label="Export PDF...", parent=body, callback=lambda: self.export_pdf())

    # ---- export and the drawn Save As dialog
    def export_pdf(self):
        r = self.current
        if r is None or self.prev_tab != REPORTS_TAB:
            return

        def go():
            maybe_session_warning(self.save_dialog)
        if r["signed"] != "Y":
            ask("Unsigned report. Export a draft copy?", ["Yes", "No"], lambda a: go() if a == "Yes" else None)
        else:
            go()

    def save_dialog(self):
        r = self.current
        docs = os.path.join(os.path.expanduser("~"), "Documents")
        vw = dpg.get_viewport_client_width()
        with dpg.window(tag="save_dlg", label="Save report as", modal=True, no_close=True,
                        no_collapse=True, autosize=True, pos=[max(10, vw // 2 - 260), 120]):
            dpg.add_text("File name")
            dpg.add_input_text(tag="save_name", default_value=os.path.join(docs, r["proc_no"] + ".pdf"),
                               width=500, on_enter=True, callback=lambda: self.save_ok())
            dpg.add_spacer(height=6)
            with dpg.group(horizontal=True):
                dpg.add_button(label="Save", width=80, callback=lambda: self.save_ok())
                dpg.add_button(label="Cancel", width=80, callback=lambda: self.save_cancel())
        dpg.focus_item("save_name")

    def save_cancel(self):
        dpg.delete_item("save_dlg")
        log_event("save_cancel", proc_no=self.current["proc_no"])

    def save_ok(self):
        path = dpg.get_value("save_name").strip().strip('"')
        if not path:
            return
        if not path.lower().endswith(".pdf"):
            path += ".pdf"
        if os.path.exists(path):
            dpg.delete_item("save_dlg")

            def replace(a):
                if a == "Yes":
                    self.write_pdf(path)
                else:
                    log_event("save_cancel", proc_no=self.current["proc_no"])
            # The Save dialog closes this frame; the question opens on the next (see ask()).
            after(0.05, lambda: ask("%s already exists. Replace it?" % os.path.basename(path),
                                    ["Yes", "No"], replace))
            return
        dpg.delete_item("save_dlg")
        self.write_pdf(path)

    def write_pdf(self, path):
        r = self.current
        try:
            os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
            data = make_pdf(r)
            with open(path, "wb") as f:
                f.write(data)
            log_event("saved", proc_no=r["proc_no"], path=path, bytes=len(data))
            self.set_status("Saved " + path)
        except OSError as e:
            ask("Could not save the file: %s" % e.strerror, ["OK"])

    def go_home(self):
        if not dpg.is_item_shown("record_view"):
            return
        log_event("home")
        self.current = None
        dpg.hide_item("record_view")
        dpg.show_item("home_view")
        dpg.set_value("proc_box", "")
        dpg.focus_item("proc_box")
        self.set_status("Ready.")

    def set_status(self, s):
        dpg.set_value("status", s)


# ---------------------------------------------------------------- theme, icon, main

GOLD = (242, 191, 51)
DOOR = (89, 51, 26)


def icon_pixel(x, y):
    """The 24x24 house: gold roof and walls, a brown door, transparent elsewhere."""
    roof = y < 11 and abs(x - 11.5) <= y + 0.5
    body = 11 <= y <= 21 and 5 <= x <= 18
    door = 15 <= y <= 21 and 10 <= x <= 13
    if door:
        return DOOR
    if roof or body:
        return GOLD
    return None


def write_png(path, w, h, rgb_rows):
    import struct
    import zlib

    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    raw = b"".join(b"\x00" + bytes(v for px in row for v in px) for row in rgb_rows)
    png = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) +
           chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))
    with open(path, "wb") as f:
        f.write(png)


def home_texture():
    n = 24
    px = []
    for y in range(n):
        for x in range(n):
            c = icon_pixel(x, y)
            px += [c[0] / 255, c[1] / 255, c[2] / 255, 1.0] if c else [0.0, 0.0, 0.0, 0.0]
    with dpg.texture_registry():
        dpg.add_static_texture(n, n, px, tag="home_icon")
    # Template for image search: the part of the icon with no background showing through
    # (rows 5-21, columns 7-16), so it matches in both themes.
    tpl = os.path.join(os.path.dirname(os.path.abspath(__file__)), "home_icon.png")
    if not os.path.exists(tpl):
        try:
            write_png(tpl, 10, 17, [[icon_pixel(x, y) for x in range(7, 17)] for y in range(5, 22)])
        except OSError:
            pass


def light_theme():
    with dpg.theme() as t:
        with dpg.theme_component(dpg.mvAll):
            c = dpg.add_theme_color
            c(dpg.mvThemeCol_WindowBg, (245, 245, 245))
            c(dpg.mvThemeCol_PopupBg, (255, 255, 250))
            c(dpg.mvThemeCol_ChildBg, (245, 245, 245))
            c(dpg.mvThemeCol_Text, (20, 20, 20))
            c(dpg.mvThemeCol_TextDisabled, (140, 140, 140))
            c(dpg.mvThemeCol_FrameBg, (255, 255, 255))
            c(dpg.mvThemeCol_FrameBgHovered, (230, 238, 250))
            c(dpg.mvThemeCol_Button, (210, 222, 240))
            c(dpg.mvThemeCol_ButtonHovered, (180, 200, 235))
            c(dpg.mvThemeCol_Header, (190, 210, 240))
            c(dpg.mvThemeCol_HeaderHovered, (205, 220, 245))
            c(dpg.mvThemeCol_Tab, (215, 222, 232))
            c(dpg.mvThemeCol_TabActive, (170, 195, 235))
            c(dpg.mvThemeCol_TabHovered, (190, 210, 240))
            c(dpg.mvThemeCol_TableHeaderBg, (220, 225, 235))
            c(dpg.mvThemeCol_TableRowBg, (255, 255, 255))
            c(dpg.mvThemeCol_TableRowBgAlt, (240, 243, 248))
            c(dpg.mvThemeCol_TitleBg, (200, 210, 225))
            c(dpg.mvThemeCol_TitleBgActive, (170, 190, 220))
            c(dpg.mvThemeCol_ModalWindowDimBg, (0, 0, 0, 60))
            c(dpg.mvThemeCol_Border, (170, 170, 170))
    return t


def main():
    parse_args(sys.argv[1:])
    log_event("start", seed=Opt.seed, chaos="%.3f" % Opt.chaos,
              build="dearpygui-" + getattr(dpg, "__version__", "2"), pid=os.getpid(),
              theme=Opt.theme)
    if not Store.load(Opt.data):
        ctypes.windll.user32.MessageBoxW(None, "Could not load the procedure list (data/procedures.csv).",
                                         "CardioSys", 0x10)
        return 1
    dpg.create_context()
    dpg.configure_app(keyboard_navigation=True)
    w, h = 1000, 680
    x, y = 120, 80
    if Opt.offscreen:
        sw = ctypes.windll.user32.GetSystemMetrics(0)
        x = max(0, sw - int(w * 0.7))
    dpg.create_viewport(title=SIGN_IN, width=w, height=h, x_pos=x, y_pos=y)
    home_texture()
    segoe = os.path.join(os.environ.get("WINDIR", r"C:\Windows"), "Fonts", "segoeui.ttf")
    if Opt.font != "default" and os.path.exists(segoe):
        with dpg.font_registry():
            dpg.bind_font(dpg.add_font(segoe, 18))
    if Opt.theme == "light":
        dpg.bind_theme(light_theme())
    app = App()
    app.build_login()
    dpg.setup_dearpygui()
    dpg.show_viewport()
    set_title(SIGN_IN)
    while dpg.is_dearpygui_running():
        run_timers()
        dpg.render_dearpygui_frame()
    dpg.destroy_context()
    return 0


if __name__ == "__main__":
    sys.exit(main())
