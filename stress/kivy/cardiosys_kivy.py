"""CardioSys - Kivy build of the synthetic cardiology-information-system test target.

Same workflow, data and event log as the other builds (see ../DESIGN.md). Kivy draws everything
with OpenGL inside one SDL2 window and has no accessibility layer at all, so UI Automation sees
one pane with no children. It is the second pixels-only toolkit after Dear PyGui, and checks
whether the OCR adapter written for Dear PyGui carries over to a different renderer:

  - Inputs show their hint text in grey, inside the box; the password box shows bullets.
  - The worklist is a RecycleView: only the rows on screen exist, so a far row is reached by
    searching (the app scrolls to it), never by reading the list.
  - Warnings are Kivy Popups at random positions (--chaos), with the dimmed page behind them.
  - The Home button is an icon only (find it by image template, kivy/home_icon.png).
  - The Save As dialog is a drawn Popup too: a "File name" label over a text input.
  - Kivy closes the app on Escape by default; this build turns that off, as most apps do.

Run:  pythonw cardiosys_kivy.py [--chaos 0.2] [--seed N] [--fast] [--rows 2000] [--data path]
Log:  %TEMP%\\cardiosys\\kivy-events.jsonl
All data is synthetic. This is a test target, not medical software.
"""

import csv
import datetime as _dt
import json
import os
import random
import struct
import sys
import time
import zlib

KIND = "kivy"
TITLE = "CardioSys — Kivy"
SIGN_IN = "CardioSys — Sign in"
HERE = os.path.dirname(os.path.abspath(__file__))
TAB_NAMES = ["Summary", "Procedure", "Haemodynamics", "Medications", "Reports"]
MEDS_TAB, REPORTS_TAB = 3, 4
WIN_W, WIN_H, WIN_X, WIN_Y = 1000, 680, 120, 80


# ---------------------------------------------------------------- options, log, data

class Opt:
    chaos = 0.2
    seed = int(time.time() * 1000) & 0x7FFFFFFF
    fast = False
    rows = 2000
    data = os.path.join(HERE, "..", "data", "procedures.csv")
    rng = random.Random()


def parse_args(argv):
    i = 0
    while i < len(argv):
        a = argv[i]
        nxt = argv[i + 1] if i + 1 < len(argv) else None
        if a == "--chaos" and nxt is not None:
            Opt.chaos = float(nxt); i += 1
        elif a == "--seed" and nxt is not None:
            Opt.seed = int(nxt); i += 1
        elif a == "--rows" and nxt is not None:
            Opt.rows = int(nxt); i += 1
        elif a == "--data" and nxt is not None:
            Opt.data = nxt; i += 1
        elif a == "--fast":
            Opt.fast = True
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


# ---------------------------------------------------------------- the home icon

GOLD = (242, 191, 51)
DOOR = (89, 51, 26)


def icon_pixel(x, y):
    """The 24x24 house: gold roof and walls, a brown door, transparent elsewhere (as Dear PyGui's)."""
    roof = y < 11 and abs(x - 11.5) <= y + 0.5
    body = 11 <= y <= 21 and 5 <= x <= 18
    door = 15 <= y <= 21 and 10 <= x <= 13
    if door:
        return DOOR
    if roof or body:
        return GOLD
    return None


def write_png(path, w, h, rows, alpha):
    def chunk(tag, data):
        c = struct.pack(">I", len(data)) + tag + data
        return c + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)
    raw = b"".join(b"\x00" + bytes(v for px in row for v in px) for row in rows)
    png = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6 if alpha else 2, 0, 0, 0)) +
           chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))
    with open(path, "wb") as f:
        f.write(png)


def make_icons():
    """The button's 24x24 RGBA image, and the robot's template: the part of the icon with no
    background showing through (rows 5-21, columns 7-16)."""
    n = 24
    button = os.path.join(HERE, "home_button.png")
    tpl = os.path.join(HERE, "home_icon.png")
    try:
        if not os.path.exists(button):
            write_png(button, n, n, [[(icon_pixel(x, y) or (0, 0, 0)) + ((255,) if icon_pixel(x, y) else (0,))
                                      for x in range(n)] for y in range(n)], alpha=True)
        if not os.path.exists(tpl):
            write_png(tpl, 10, 17, [[icon_pixel(x, y) for x in range(7, 17)] for y in range(5, 22)], alpha=False)
    except OSError:
        pass
    return button


# ---------------------------------------------------------------- Kivy (imported after the config)

def configure_kivy():
    os.environ.setdefault("KIVY_NO_ARGS", "1")         # our own flags, not Kivy's
    os.environ.setdefault("KIVY_NO_CONSOLELOG", "1")
    from kivy.config import Config
    Config.set("kivy", "exit_on_escape", "0")          # Kivy's default closes the app on Escape
    Config.set("input", "mouse", "mouse,disable_multitouch")  # no red touch dots on right-click
    Config.set("graphics", "position", "custom")
    Config.set("graphics", "left", str(WIN_X))
    Config.set("graphics", "top", str(WIN_Y))
    Config.set("graphics", "width", str(WIN_W))
    Config.set("graphics", "height", str(WIN_H))
    Config.set("graphics", "resizable", "1")
    Config.set("kivy", "window_icon", "")


configure_kivy()

from kivy.app import App  # noqa: E402
from kivy.clock import Clock  # noqa: E402
from kivy.core.window import Window  # noqa: E402
from kivy.metrics import dp  # noqa: E402
from kivy.properties import BooleanProperty, NumericProperty, StringProperty  # noqa: E402
from kivy.uix.behaviors import ButtonBehavior  # noqa: E402
from kivy.uix.boxlayout import BoxLayout  # noqa: E402
from kivy.uix.button import Button  # noqa: E402
from kivy.uix.gridlayout import GridLayout  # noqa: E402
from kivy.uix.image import Image  # noqa: E402
from kivy.uix.label import Label  # noqa: E402
from kivy.uix.popup import Popup  # noqa: E402
from kivy.uix.recycleview import RecycleView  # noqa: E402
from kivy.uix.recycleview.views import RecycleDataViewBehavior  # noqa: E402
from kivy.uix.screenmanager import NoTransition, Screen, ScreenManager  # noqa: E402
from kivy.uix.tabbedpanel import TabbedPanel, TabbedPanelItem  # noqa: E402
from kivy.uix.textinput import TextInput  # noqa: E402
from kivy.uix.widget import Widget  # noqa: E402
from kivy.graphics import Color, Rectangle  # noqa: E402

FONT = 17  # sp


def delay(lo, hi):
    return 0.05 if Opt.fast else Opt.rng.uniform(lo, hi)


def after(seconds, fn):
    Clock.schedule_once(lambda _dt: fn(), seconds)


def label(text, **kw):
    kw.setdefault("font_size", "%dsp" % FONT)
    kw.setdefault("halign", "left")
    kw.setdefault("valign", "middle")
    lb = Label(text=text, **kw)
    lb.bind(size=lambda w, s: setattr(w, "text_size", s))
    return lb


def field(hint="", password=False, width=240, **kw):
    return TextInput(hint_text=hint, password=password, multiline=False, write_tab=False,
                     font_size="%dsp" % FONT, size_hint=(None, None), width=dp(width),
                     height=dp(36), padding=[dp(8), dp(8), dp(8), dp(6)], **kw)


def button(text, width=100, **kw):
    return Button(text=text, font_size="%dsp" % FONT, size_hint=(None, None), width=dp(width),
                  height=dp(36), **kw)


def ask(text, buttons, on_answer=None):
    """A drawn modal warning at a random place in the window: no OS dialog exists."""
    log_event("dialog", text=text, kind="popup")
    w, h = dp(380), dp(190)
    vw, vh = Window.width, Window.height
    x = Opt.rng.uniform(10, max(10, vw - w - 10))
    top = Opt.rng.uniform(h + 10, max(h + 10, vh - 40))
    body = BoxLayout(orientation="vertical", spacing=dp(8), padding=[dp(4), dp(4)])
    msg = Label(text=text, font_size="%dsp" % FONT, halign="left", valign="top")
    msg.bind(size=lambda lb, s: setattr(lb, "text_size", s))
    body.add_widget(msg)
    row = BoxLayout(size_hint=(1, None), height=dp(38), spacing=dp(10))
    pop = Popup(title="CardioSys", title_size="%dsp" % FONT, content=body, auto_dismiss=False,
                size_hint=(None, None), size=(w, h), pos_hint={"x": x / vw, "top": top / vh})

    def answer(label_):
        pop.dismiss()
        log_event("dialog_answer", text=text, answer=label_)
        if on_answer:
            after(0.05, lambda: on_answer(label_))
    for b in buttons:
        bt = button(b, width=80)
        bt.bind(on_release=lambda inst: answer(inst.text))
        row.add_widget(bt)
    row.add_widget(Widget())
    body.add_widget(row)
    pop.open()
    return pop


def maybe_session_warning(then):
    if Opt.chaos > 0 and Opt.rng.random() < Opt.chaos:
        ask("Session will expire in 5 minutes.", ["OK"], lambda _a: then())
    else:
        then()


# ---------------------------------------------------------------- widgets

class IconButton(ButtonBehavior, Image):
    pass


class Row(RecycleDataViewBehavior, BoxLayout):
    """One worklist row. RecycleView reuses a handful of these for whichever rows are on screen."""
    index = NumericProperty(-1)
    selected = BooleanProperty(False)
    proc_no = StringProperty("")

    def __init__(self, **kw):
        super().__init__(orientation="horizontal", **kw)
        self.cells = [label("", font_size="15sp", shorten=True) for _ in range(6)]
        for c, wt in zip(self.cells, [1.2, 1, 1.2, 1.6, 1, 1.2]):
            c.size_hint_x = wt
            self.add_widget(c)
        with self.canvas.before:
            self._bg = Color(0, 0, 0, 0)
            self._rect = Rectangle(pos=self.pos, size=self.size)
        self.bind(pos=self._sync, size=self._sync, selected=self._paint)

    def _sync(self, *_a):
        self._rect.pos, self._rect.size = self.pos, self.size

    def _paint(self, *_a):
        if self.selected:
            self._bg.rgba = (0.20, 0.40, 0.75, 1)
        elif self.index % 2:
            self._bg.rgba = (1, 1, 1, 0.05)
        else:
            self._bg.rgba = (0, 0, 0, 0)

    def refresh_view_attrs(self, rv, index, data):
        self.index = index
        self.proc_no = data["proc_no"]
        for c, k in zip(self.cells, ["proc_no", "mrn", "patient_name", "procedure", "proc_date", "cardiologist"]):
            c.text = data[k]
        self.selected = data.get("selected", False)
        self._paint()
        return super().refresh_view_attrs(rv, index, data)

    def on_touch_down(self, touch):
        if self.collide_point(*touch.pos) and not touch.is_mouse_scrolling:
            App.get_running_app().cis.select_row(self.index)
            return True
        return super().on_touch_down(touch)


class Worklist(RecycleView):
    def __init__(self, **kw):
        super().__init__(**kw)
        self.viewclass = Row
        from kivy.uix.recycleboxlayout import RecycleBoxLayout
        lay = RecycleBoxLayout(default_size=(None, dp(28)), default_size_hint=(1, None),
                               size_hint_y=None, orientation="vertical")
        lay.bind(minimum_height=lay.setter("height"))
        self.add_widget(lay)
        self.data = [dict(r, selected=False) for r in Store.worklist]
        self.bar_width = dp(10)
        self.scroll_type = ["bars", "content"]

    def scroll_to_index(self, i, above=2):
        row_h = dp(28)
        total = row_h * len(self.data)
        span = total - self.height
        if span <= 0:
            return
        top = max(0, (i - above) * row_h)
        self.scroll_y = max(0.0, min(1.0, 1 - top / span))


# ---------------------------------------------------------------- the app

class CardioSys:
    def __init__(self, root):
        self.root = root
        self.current = None
        self.prev_tab = 0
        self.reverting = False
        self.found_index = -1
        self.pending_query = None
        self.popup_open = False

    # ---- login and splash
    def build_login(self):
        s = Screen(name="login")
        box = BoxLayout(orientation="vertical", padding=[dp(30), dp(40)], spacing=dp(10),
                        size_hint=(None, None), size=(dp(520), dp(330)), pos_hint={"x": 0, "top": 1})
        box.add_widget(label("CardioSys", font_size="26sp", size_hint=(1, None), height=dp(40)))
        box.add_widget(label("Cardiology information system (synthetic test data)", size_hint=(1, None), height=dp(30)))
        box.add_widget(Widget(size_hint=(1, None), height=dp(10)))
        self.user = field("User name")
        self.password = field("Password", password=True)
        self.password.bind(on_text_validate=lambda *_a: self.do_login())
        self.user.bind(on_text_validate=lambda *_a: setattr(self.password, "focus", True))
        box.add_widget(self.user)
        box.add_widget(self.password)
        login = button("Log in")
        login.bind(on_release=lambda *_a: self.do_login())
        box.add_widget(login)
        box.add_widget(Widget())
        s.add_widget(box)
        self.root.add_widget(s)
        after(0.2, lambda: setattr(self.user, "focus", True))

    def do_login(self):
        u = self.user.text.strip()
        p = self.password.text
        if u == "cardio1" and p == "Test-1234":
            log_event("login_ok", user=u)
            self.show_splash()
        else:
            log_event("login_fail", user=u)
            self.password.text = ""
            ask("Invalid user name or password.", ["OK"], lambda _a: setattr(self.password, "focus", True))

    def show_splash(self):
        s = Screen(name="splash")
        s.add_widget(label("Loading worklist ...", size_hint=(None, None), size=(dp(400), dp(40)),
                           pos_hint={"x": 0.05, "top": 0.8}))
        self.root.add_widget(s)
        self.root.current = "splash"
        after(0.2 if Opt.fast else 1.5, self.show_main)

    # ---- main window
    def show_main(self):
        Window.set_title(TITLE)
        s = Screen(name="main")
        page = BoxLayout(orientation="vertical", padding=[dp(10), dp(8)], spacing=dp(6))
        bar = BoxLayout(size_hint=(1, None), height=dp(34), spacing=dp(10))
        # Exactly 24x24 screen pixels, drawn unfiltered, so the robot's template matches it.
        self.home_btn = IconButton(source=make_icons(), size_hint=(None, None), size=(24, 24),
                                   fit_mode="fill")
        self.home_btn.texture.mag_filter = "nearest"
        self.home_btn.bind(on_release=lambda *_a: self.go_home())
        bar.add_widget(self.home_btn)
        bar.add_widget(label("CardioSys", font_size="20sp", bold=True))
        page.add_widget(bar)
        self.views = ScreenManager(transition=NoTransition())
        hv = Screen(name="home")
        hv.add_widget(self.build_home())
        rv = Screen(name="record")
        rv.add_widget(self.build_record())
        self.views.add_widget(hv)
        self.views.add_widget(rv)
        page.add_widget(self.views)
        self.status = label("Ready.", size_hint=(1, None), height=dp(28))
        page.add_widget(self.status)
        s.add_widget(page)
        self.root.add_widget(s)
        self.root.current = "main"
        Window.bind(on_key_down=self.on_key)
        after(0.1, lambda: setattr(self.proc_box, "focus", True))

    def on_key(self, _win, _key, _scan, codepoint, modifiers):
        if "ctrl" not in modifiers or self.views.current != "home":
            return False
        if codepoint == "f":
            self.proc_box.focus = True
            return True
        if codepoint == "o" and not self.open_btn.disabled:
            self.open_found()
            return True
        return False

    def build_home(self):
        v = BoxLayout(orientation="vertical", spacing=dp(6))
        v.add_widget(label("Procedure search", font_size="19sp", size_hint=(1, None), height=dp(30)))
        row = BoxLayout(size_hint=(1, None), height=dp(36), spacing=dp(10))
        row.add_widget(label("Procedure no.", size_hint=(None, 1), width=dp(120)))
        self.proc_box = field("CP-YYYY-NNNN", width=170)
        self.proc_box.input_filter = lambda s, undo: s.upper()
        self.proc_box.bind(on_text_validate=lambda *_a: self.do_search())
        row.add_widget(self.proc_box)
        self.search_btn = button("Search", width=90)
        self.search_btn.bind(on_release=lambda *_a: self.do_search())
        row.add_widget(self.search_btn)
        row.add_widget(Widget())
        v.add_widget(row)
        head = BoxLayout(size_hint=(1, None), height=dp(28))
        for h, wt in zip(["Procedure no.", "MRN", "Patient", "Procedure", "Date", "Cardiologist"],
                         [1.2, 1, 1.2, 1.6, 1, 1.2]):
            head.add_widget(label(h, font_size="15sp", bold=True, size_hint_x=wt))
        v.add_widget(head)
        self.grid = Worklist()
        v.add_widget(self.grid)
        foot = BoxLayout(size_hint=(1, None), height=dp(40))
        self.open_btn = button("Open", width=90, disabled=True)
        self.open_btn.bind(on_release=lambda *_a: self.open_found())
        foot.add_widget(self.open_btn)
        foot.add_widget(Widget())
        v.add_widget(foot)
        return v

    def select_row(self, i):
        data = self.grid.data
        if 0 <= self.found_index < len(data):
            data[self.found_index]["selected"] = False
        self.found_index = i
        if i >= 0:
            data[i]["selected"] = True
        self.grid.refresh_from_data()
        r = Store.worklist[i] if i >= 0 else None
        self.open_btn.disabled = not (r and not r.get("filler"))

    def do_search(self):
        q = self.proc_box.text.strip().upper()
        if not q:
            return
        log_event("search", proc_no=q)
        self.set_status("Searching ...")
        self.search_btn.disabled = True
        self.pending_query = q
        after(delay(0.3, 1.2), self.finish_search)

    def finish_search(self):
        q = self.pending_query
        self.search_btn.disabled = False
        i, r = Store.find(q)
        if r is None:
            self.set_status("No match.")
            ask("No procedure found for %s." % q, ["OK"], lambda _a: setattr(self.proc_box, "focus", True))
            return
        self.select_row(i)
        self.grid.scroll_to_index(i)
        self.set_status("Found at row %d. Open it." % (i + 1))

    def open_found(self):
        if self.found_index < 0:
            return
        r = Store.worklist[self.found_index]
        if r.get("filler"):
            return
        self.current = r
        log_event("open", proc_no=r["proc_no"])
        # Clear every tab so a robot never reads the previous record's values.
        for body in self.bodies:
            body.clear_widgets()
        self.record_header.text = "%s  %s  (%s)" % (r["proc_no"], r["patient_name"], r["mrn"])
        self.switch_tab(0)
        self.prev_tab = 0
        self.show_tab(0)
        self.views.current = "record"
        self.set_status("Record open: " + r["proc_no"])

    # ---- record tabs
    def build_record(self):
        v = BoxLayout(orientation="vertical", spacing=dp(6))
        self.record_header = label("", font_size="19sp", size_hint=(1, None), height=dp(30))
        v.add_widget(self.record_header)
        self.tabs = TabbedPanel(do_default_tab=False, tab_width=dp(150), tab_height=dp(36))
        self.tab_items, self.bodies = [], []
        for n in TAB_NAMES:
            ti = TabbedPanelItem(text=n, font_size="%dsp" % FONT)
            body = BoxLayout(orientation="vertical", padding=[dp(12), dp(10)], spacing=dp(6))
            ti.add_widget(body)
            self.tabs.add_widget(ti)
            self.tab_items.append(ti)
            self.bodies.append(body)
        self.tabs.bind(current_tab=self.on_tab)
        v.add_widget(self.tabs)
        return v

    def switch_tab(self, t):
        self.reverting = True
        self.tabs.switch_to(self.tab_items[t], do_scroll=False)
        self.reverting = False

    def on_tab(self, _panel, item):
        if self.reverting or self.current is None or item not in self.tab_items:
            return
        t = self.tab_items.index(item)
        if t == self.prev_tab:
            return
        if t == REPORTS_TAB and self.prev_tab == MEDS_TAB and self.current.get("missing_field"):
            # Hold the change: back to Medications, and ask. (Switching inside this callback
            # would fight TabbedPanel's own switch, so it happens on the next frame.)
            Clock.schedule_once(lambda _dt: self.switch_tab(MEDS_TAB), 0)
            ask("Record not filled: %s is missing. Continue anyway?" % self.current["missing_field"],
                ["Yes", "No"], lambda a: self.enter_tab(t, force=True) if a == "Yes" else None)
            return
        self.enter_tab(t)

    def enter_tab(self, t, force=False):
        if force:
            self.switch_tab(t)
        self.prev_tab = t
        self.bodies[t].clear_widgets()

        def done():
            log_event("tab", proc_no=self.current["proc_no"], tab=TAB_NAMES[t])
            self.show_tab(t)
        maybe_session_warning(done)

    def show_tab(self, t):
        r = self.current
        body = self.bodies[t]
        body.clear_widgets()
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
        g = GridLayout(cols=2, size_hint=(1, None), row_default_height=dp(30), row_force_default=True,
                       spacing=[dp(20), 0])
        g.height = dp(30) * len(pairs)
        for k, val in pairs:
            g.add_widget(label(k, size_hint_x=None, width=dp(180)))
            g.add_widget(label(val))
        body.add_widget(g)
        if t == REPORTS_TAB:
            body.add_widget(label("Documents", size_hint=(1, None), height=dp(30)))
            for d in ["Catheterisation report " + r["proc_no"], "Haemodynamic tracing", "Consent form"]:
                body.add_widget(label("    " + d, size_hint=(1, None), height=dp(26)))
            exp = button("Export PDF...", width=150)
            exp.bind(on_release=lambda *_a: self.export_pdf())
            body.add_widget(exp)
        body.add_widget(Widget())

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
        body = BoxLayout(orientation="vertical", spacing=dp(8), padding=[dp(4), dp(4)])
        body.add_widget(label("File name", size_hint=(1, None), height=dp(28)))
        name = field(width=520, text=os.path.join(docs, r["proc_no"] + ".pdf"))
        body.add_widget(name)
        row = BoxLayout(size_hint=(1, None), height=dp(38), spacing=dp(10))
        ok = button("Save", width=80)
        cancel = button("Cancel", width=80)
        row.add_widget(ok)
        row.add_widget(cancel)
        row.add_widget(Widget())
        body.add_widget(row)
        body.add_widget(Widget())
        pop = Popup(title="Save report as", title_size="%dsp" % FONT, content=body, auto_dismiss=False,
                    size_hint=(None, None), size=(dp(560), dp(220)), pos_hint={"center_x": 0.5, "top": 0.85})
        self.save_pop, self.save_name = pop, name
        ok.bind(on_release=lambda *_a: self.save_ok())
        cancel.bind(on_release=lambda *_a: self.save_cancel())
        name.bind(on_text_validate=lambda *_a: self.save_ok())
        pop.open()
        after(0.1, lambda: setattr(name, "focus", True))

    def save_cancel(self):
        self.save_pop.dismiss()
        log_event("save_cancel", proc_no=self.current["proc_no"])

    def save_ok(self):
        path = self.save_name.text.strip().strip('"')
        if not path:
            return
        if not path.lower().endswith(".pdf"):
            path += ".pdf"
        self.save_pop.dismiss()
        if os.path.exists(path):
            def replace(a):
                if a == "Yes":
                    self.write_pdf(path)
                else:
                    log_event("save_cancel", proc_no=self.current["proc_no"])
            after(0.05, lambda: ask("%s already exists. Replace it?" % os.path.basename(path),
                                    ["Yes", "No"], replace))
            return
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
        if self.views.current != "record":
            return
        log_event("home")
        self.current = None
        self.views.current = "home"
        self.proc_box.text = ""
        after(0.05, lambda: setattr(self.proc_box, "focus", True))
        self.set_status("Ready.")

    def set_status(self, s):
        self.status.text = s


class CardioSysApp(App):
    title = SIGN_IN

    def build(self):
        root = ScreenManager(transition=NoTransition())
        self.cis = CardioSys(root)
        self.cis.build_login()
        return root

    def on_start(self):
        import kivy
        log_event("start", seed=Opt.seed, chaos="%.3f" % Opt.chaos, build="kivy-" + kivy.__version__,
                  pid=os.getpid(), gl=os.environ.get("KIVY_GL_BACKEND", "") or _gl_name())


def _gl_name():
    try:
        from kivy.graphics.cgl import cgl_get_backend_name
        return cgl_get_backend_name()
    except Exception:  # noqa: BLE001
        return "?"


def main():
    parse_args(sys.argv[1:])
    if not Store.load(Opt.data):
        import ctypes
        ctypes.windll.user32.MessageBoxW(None, "Could not load the procedure list (data/procedures.csv).",
                                         "CardioSys", 0x10)
        return 1
    CardioSysApp().run()
    return 0


if __name__ == "__main__":
    sys.exit(main())
