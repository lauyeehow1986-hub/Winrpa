"""CardioSys - GTK build (GTK 3 or GTK 4) of the synthetic cardiology-information-system test target.

Same workflow, data and event log as the other builds (see ../DESIGN.md). One script, two
toolkits: --gtk 3 imports Gtk 3.0, --gtk 4 imports Gtk 4.0 (both from MSYS2's UCRT64 packages,
run with MSYS2's own Python and PyGObject). GTK is a Linux toolkit; on Windows it has no UI
Automation provider (GTK 3's ATK has no Windows bridge, and MSYS2 builds GTK 4 with its AccessKit
backend switched off), so UI Automation sees:

  - GTK 3: one top-level window (class gdkWindowToplevel) with the system title bar only.
  - GTK 4: one top-level window (class gdkSurfaceToplevel) with no children at all: GTK 4 draws
    its own title bar and caption buttons.

What the robot meets, beyond pixels:
  - Inputs sit right of their labels ("User name", "Password", "Procedure no.").
  - The worklist is a Gtk.TreeView (GTK 3) or a Gtk.ColumnView (GTK 4); both make widgets only
    for the rows on screen, so a far row is reached by searching (the app scrolls to it).
  - Warnings are separate top-level windows of the same process: Gtk.MessageDialog in GTK 3
    (titled "CardioSys", moved to a random place under --chaos), Gtk.AlertDialog in GTK 4 (GTK 4
    has no API to place a window, so it opens where GTK puts it).
  - Save As is the Windows shell's own dialog in both: Gtk.FileChooserNative (GTK 3) and
    Gtk.FileDialog (GTK 4). The shell dialog asks before replacing a file.
  - The Home button is an icon only (find it by image template, gtk/home_icon.png).

Run:  pythonw cardiosys_gtk.py --gtk 3|4 [--chaos 0.2] [--seed N] [--fast] [--rows 2000] [--data path]
Log:  %TEMP%\\cardiosys\\gtk3-events.jsonl or gtk4-events.jsonl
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

HERE = os.path.dirname(os.path.abspath(__file__))
SIGN_IN = "CardioSys — Sign in"
TAB_NAMES = ["Summary", "Procedure", "Haemodynamics", "Medications", "Reports"]
MEDS_TAB, REPORTS_TAB = 3, 4
WIN_W, WIN_H, WIN_X, WIN_Y = 1000, 680, 120, 80
COLS = [("Procedure no.", "proc_no"), ("MRN", "mrn"), ("Patient", "patient_name"),
        ("Procedure", "procedure"), ("Date", "proc_date"), ("Cardiologist", "cardiologist")]


# ---------------------------------------------------------------- options, log, data

class Opt:
    gtk = 3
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
        if a == "--gtk" and nxt is not None:
            Opt.gtk = int(nxt); i += 1
        elif a == "--chaos" and nxt is not None:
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
    if Opt.gtk not in (3, 4):
        raise SystemExit("--gtk must be 3 or 4")
    Opt.chaos = max(0.0, min(1.0, Opt.chaos))
    Opt.rng = random.Random(Opt.seed)


def kind():
    return "gtk%d" % Opt.gtk


def log_event(ev, **kv):
    try:
        d = os.path.join(os.environ.get("TEMP", "."), "cardiosys")
        os.makedirs(d, exist_ok=True)
        rec = {"ts": _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z",
               "app": kind(), "event": ev}
        rec.update({k: str(v) for k, v in kv.items()})
        with open(os.path.join(d, kind() + "-events.jsonl"), "a", encoding="utf-8", newline="\n") as f:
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
    """The 24x24 house: gold roof and walls, a brown door, transparent elsewhere (as Kivy's)."""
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


# ---------------------------------------------------------------- GTK 3 / GTK 4 shims

Gtk = Gdk = Gio = GLib = GObject = None


def import_gtk():
    global Gtk, Gdk, Gio, GLib, GObject
    import gi
    gi.require_version("Gtk", "%d.0" % Opt.gtk)
    gi.require_version("Gdk", "%d.0" % Opt.gtk)
    from gi.repository import Gdk as _Gdk, Gio as _Gio, GLib as _GLib, GObject as _GObject, Gtk as _Gtk
    Gtk, Gdk, Gio, GLib, GObject = _Gtk, _Gdk, _Gio, _GLib, _GObject


def G4():
    return Opt.gtk == 4


def delay(lo, hi):
    return 0.05 if Opt.fast else Opt.rng.uniform(lo, hi)


def after(seconds, fn):
    def run():
        fn()
        return False
    GLib.timeout_add(max(1, int(seconds * 1000)), run)


def add(box, child, expand=False):
    """Append to a Gtk.Box; expand takes the spare room along the box's axis."""
    if G4():
        if box.get_orientation() == Gtk.Orientation.VERTICAL:
            child.set_vexpand(expand)
        else:
            child.set_hexpand(expand)
        box.append(child)
    else:
        box.pack_start(child, expand, True, 0)
    return child


def clear(box):
    if G4():
        c = box.get_first_child()
        while c is not None:
            nxt = c.get_next_sibling()
            box.remove(c)
            c = nxt
    else:
        for c in box.get_children():
            box.remove(c)


def show(w):
    if not G4():
        w.show_all()


def margins(w, n):
    w.set_margin_start(n)
    w.set_margin_end(n)
    w.set_margin_top(n)
    w.set_margin_bottom(n)
    return w


def vbox(spacing=6):
    return Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=spacing)


def hbox(spacing=10):
    return Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=spacing)


def label(text, width=None, markup=False):
    lb = Gtk.Label()
    if markup:
        lb.set_markup(text)
    else:
        lb.set_text(text)
    lb.set_xalign(0)
    if width:
        lb.set_size_request(width, -1)
    return lb


def entry(width=240, password=False):
    e = Gtk.Entry()
    e.set_size_request(width, -1)
    if password:
        e.set_visibility(False)
    return e


def button(text, on_click):
    b = Gtk.Button(label=text)
    b.connect("clicked", lambda *_a: on_click())
    b.set_halign(Gtk.Align.START)
    return b


def scrolled(child):
    sw = Gtk.ScrolledWindow()
    sw.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.AUTOMATIC)
    if G4():
        sw.set_child(child)
    else:
        sw.add(child)
    return sw


# ---------------------------------------------------------------- warnings

class Ask:
    window = None  # the main window, set at start


def ask(text, buttons, on_answer=None):
    """A modal warning: a separate top-level window of this process. GTK 3: Gtk.MessageDialog,
    moved to a random place over the main window under --chaos. GTK 4: Gtk.AlertDialog, which
    GTK places itself."""
    log_event("dialog", text=text, kind="alertdialog" if G4() else "messagedialog")

    def answered(label_):
        log_event("dialog_answer", text=text, answer=label_)
        if on_answer:
            after(0.05, lambda: on_answer(label_))

    # A dialog closed without a button (Escape, the title bar's Close) counts as its last button.
    if G4():
        dlg = Gtk.AlertDialog()
        dlg.set_message(text)
        dlg.set_buttons(buttons)
        dlg.set_modal(True)
        dlg.set_default_button(0)
        dlg.set_cancel_button(len(buttons) - 1)

        def done(d, res):
            try:
                k = d.choose_finish(res)
            except GLib.Error:
                k = len(buttons) - 1
            answered(buttons[k] if 0 <= k < len(buttons) else buttons[-1])
        dlg.choose(Ask.window, None, done)
        return dlg

    dlg = Gtk.MessageDialog(transient_for=Ask.window, modal=True, destroy_with_parent=True,
                            message_type=Gtk.MessageType.QUESTION if len(buttons) > 1 else Gtk.MessageType.WARNING,
                            buttons=Gtk.ButtonsType.NONE, text=text)
    dlg.set_title("CardioSys")
    for k, b in enumerate(buttons):
        dlg.add_button(b, k)

    def response(d, rid):
        d.destroy()
        answered(buttons[rid] if 0 <= rid < len(buttons) else buttons[-1])
    dlg.connect("response", response)
    dlg.show_all()
    if Opt.chaos > 0:
        wx, wy = Ask.window.get_position()
        ww, wh = Ask.window.get_size()
        dw, dh = dlg.get_size()
        dlg.move(int(wx + Opt.rng.uniform(0, max(1, ww - dw))), int(wy + Opt.rng.uniform(40, max(41, wh - dh))))
    return dlg


def maybe_session_warning(then):
    if Opt.chaos > 0 and Opt.rng.random() < Opt.chaos:
        ask("Session will expire in 5 minutes.", ["OK"], lambda _a: then())
    else:
        then()


# ---------------------------------------------------------------- the worklist (TreeView / ColumnView)

class Worklist:
    """GTK 3: Gtk.TreeView over a Gtk.ListStore. GTK 4: Gtk.ColumnView over a Gio.ListStore."""

    def __init__(self, on_select):
        self.on_select = on_select
        self.quiet = False
        if G4():
            self._build4()
        else:
            self._build3()

    def _build3(self):
        self.store = Gtk.ListStore(*([str] * len(COLS)))
        for r in Store.worklist:
            self.store.append([r[k] for _h, k in COLS])
        self.view = Gtk.TreeView(model=self.store)
        for c, (h, _k) in enumerate(COLS):
            col = Gtk.TreeViewColumn(h, Gtk.CellRendererText(), text=c)
            col.set_resizable(True)
            col.set_expand(True)
            self.view.append_column(col)
        self.sel = self.view.get_selection()
        self.sel.set_mode(Gtk.SelectionMode.SINGLE)
        self.sel.connect("changed", self._changed3)
        self.widget = scrolled(self.view)

    def _changed3(self, sel):
        if self.quiet:
            return
        _m, it = sel.get_selected()
        self.on_select(self.store.get_path(it).get_indices()[0] if it is not None else -1)

    def _build4(self):
        class RowItem(GObject.Object):
            def __init__(self, r):
                super().__init__()
                self.r = r
        self.store = Gio.ListStore(item_type=RowItem)
        self.store.splice(0, 0, [RowItem(r) for r in Store.worklist])
        self.sel = Gtk.SingleSelection(model=self.store)
        self.sel.set_autoselect(False)
        self.sel.set_can_unselect(True)
        self.sel.set_selected(Gtk.INVALID_LIST_POSITION)
        self.sel.connect("notify::selected", self._changed4)
        self.view = Gtk.ColumnView(model=self.sel)
        for h, k in COLS:
            f = Gtk.SignalListItemFactory()
            f.connect("setup", lambda _f, item: item.set_child(label("")))
            f.connect("bind", lambda _f, item, k=k: item.get_child().set_text(item.get_item().r[k]))
            col = Gtk.ColumnViewColumn(title=h, factory=f)
            col.set_expand(True)
            col.set_resizable(True)
            self.view.append_column(col)
        self.widget = scrolled(self.view)

    def _changed4(self, sel, _pspec):
        if self.quiet:
            return
        i = sel.get_selected()
        self.on_select(-1 if i == Gtk.INVALID_LIST_POSITION else int(i))

    def select(self, i):
        """Select row i and scroll it into view, without calling on_select."""
        self.quiet = True
        try:
            if G4():
                self.sel.set_selected(i)
                self.view.scroll_to(i, None, Gtk.ListScrollFlags.SELECT, None)
            else:
                path = Gtk.TreePath.new_from_indices([i])
                self.sel.select_path(path)
                self.view.scroll_to_cell(path, None, True, 0.1, 0.0)
        finally:
            self.quiet = False


# ---------------------------------------------------------------- the app

class CardioSys:
    def __init__(self, win):
        self.win = win
        self.current = None
        self.prev_tab = 0
        self.reverting = False
        self.found_index = -1
        self.pending_query = None
        self.pages = Gtk.Stack()
        if G4():
            win.set_child(self.pages)
        else:
            win.add(self.pages)
        self.build_login()

    # ---- login and splash
    def build_login(self):
        g = Gtk.Grid(column_spacing=12, row_spacing=10)
        margins(g, 30)
        g.attach(label('<span size="xx-large">CardioSys</span>', markup=True), 0, 0, 2, 1)
        g.attach(label("Cardiology information system (synthetic test data)"), 0, 1, 2, 1)
        self.user = entry()
        self.password = entry(password=True)
        g.attach(label("User name", width=120), 0, 2, 1, 1)
        g.attach(self.user, 1, 2, 1, 1)
        g.attach(label("Password", width=120), 0, 3, 1, 1)
        g.attach(self.password, 1, 3, 1, 1)
        self.user.connect("activate", lambda *_a: self.password.grab_focus())
        self.password.connect("activate", lambda *_a: self.do_login())
        g.attach(button("Log in", self.do_login), 1, 4, 1, 1)
        g.set_halign(Gtk.Align.START)
        g.set_valign(Gtk.Align.START)
        self.pages.add_named(g, "login")
        splash = label("Loading worklist ...")
        margins(splash, 40)
        splash.set_valign(Gtk.Align.START)
        self.pages.add_named(splash, "splash")
        self.pages.set_visible_child_name("login")
        after(0.2, self.user.grab_focus)

    def do_login(self):
        u = self.user.get_text().strip()
        p = self.password.get_text()
        if u == "cardio1" and p == "Test-1234":
            log_event("login_ok", user=u)
            self.pages.set_visible_child_name("splash")
            after(0.2 if Opt.fast else 1.5, self.show_main)
        else:
            log_event("login_fail", user=u)
            self.password.set_text("")
            ask("Invalid user name or password.", ["OK"], lambda _a: self.password.grab_focus())

    # ---- main window
    def show_main(self):
        page = vbox(6)
        margins(page, 10)
        bar = hbox(10)
        # Exactly 24x24 screen pixels, so the robot's template matches it.
        home = Gtk.Button()
        img = Gtk.Image.new_from_file(make_icons())
        if G4():
            img.set_pixel_size(24)
            home.set_child(img)
            home.set_has_frame(False)
        else:
            home.set_image(img)
            home.set_always_show_image(True)
            home.set_relief(Gtk.ReliefStyle.NONE)
        home.set_tooltip_text("Home")
        home.connect("clicked", lambda *_a: self.go_home())
        add(bar, home)
        add(bar, label("<b>CardioSys</b>", markup=True))
        add(page, bar)
        self.views = Gtk.Stack()
        self.views.add_named(self.build_home(), "home")
        self.views.add_named(self.build_record(), "record")
        add(page, self.views, expand=True)
        self.status = label("Ready.")
        add(page, self.status)
        self.pages.add_named(page, "main")
        show(page)
        self.views.set_visible_child_name("home")
        self.pages.set_visible_child_name("main")
        self.win.set_title(title())
        self.add_keys()
        after(0.1, self.proc_box.grab_focus)

    def add_keys(self):
        def handle(keyval, ctrl):
            if not ctrl or self.views.get_visible_child_name() != "home":
                return False
            k = Gdk.keyval_to_lower(keyval)
            if k == Gdk.KEY_f:
                self.proc_box.grab_focus()
                return True
            if k == Gdk.KEY_o and self.open_btn.get_sensitive():
                self.open_found()
                return True
            return False
        if G4():
            ctl = Gtk.EventControllerKey()
            ctl.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
            ctl.connect("key-pressed", lambda _c, kv, _kc, st:
                        handle(kv, bool(st & Gdk.ModifierType.CONTROL_MASK)))
            self.win.add_controller(ctl)
        else:
            self.win.connect("key-press-event", lambda _w, ev:
                             handle(ev.keyval, bool(ev.state & Gdk.ModifierType.CONTROL_MASK)))

    def build_home(self):
        v = vbox(6)
        add(v, label('<span size="large">Procedure search</span>', markup=True))
        row = hbox(12)
        add(row, label("Procedure no.", width=120))
        self.proc_box = entry(width=170)
        self.proc_box.connect("activate", lambda *_a: self.do_search())
        add(row, self.proc_box)
        self.search_btn = button("Search", self.do_search)
        add(row, self.search_btn)
        add(v, row)
        self.grid = Worklist(self.select_row)
        add(v, self.grid.widget, expand=True)
        foot = hbox()
        self.open_btn = button("Open", self.open_found)
        self.open_btn.set_sensitive(False)
        add(foot, self.open_btn)
        add(v, foot)
        return v

    def select_row(self, i):
        self.found_index = i
        r = Store.worklist[i] if i >= 0 else None
        self.open_btn.set_sensitive(bool(r and not r.get("filler")))

    def do_search(self):
        q = self.proc_box.get_text().strip().upper()
        if not q:
            return
        log_event("search", proc_no=q)
        self.set_status("Searching ...")
        self.search_btn.set_sensitive(False)
        self.pending_query = q
        after(delay(0.3, 1.2), self.finish_search)

    def finish_search(self):
        q = self.pending_query
        self.search_btn.set_sensitive(True)
        i, r = Store.find(q)
        if r is None:
            self.set_status("No match.")
            ask("No procedure found for %s." % q, ["OK"], lambda _a: self.proc_box.grab_focus())
            return
        self.grid.select(i)
        self.select_row(i)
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
            clear(body)
        self.record_header.set_markup('<span size="large">%s  %s  (%s)</span>' % (
            GLib.markup_escape_text(r["proc_no"]), GLib.markup_escape_text(r["patient_name"]),
            GLib.markup_escape_text(r["mrn"])))
        self.switch_tab(0)
        self.prev_tab = 0
        self.show_tab(0)
        self.views.set_visible_child_name("record")
        self.set_status("Record open: " + r["proc_no"])

    # ---- record tabs
    def build_record(self):
        v = vbox(6)
        self.record_header = label("")
        add(v, self.record_header)
        self.tabs = Gtk.Notebook()
        self.bodies = []
        for n in TAB_NAMES:
            body = vbox(6)
            margins(body, 12)
            self.tabs.append_page(body, Gtk.Label(label=n))
            self.bodies.append(body)
        self.tabs.connect("switch-page", self.on_tab)
        add(v, self.tabs, expand=True)
        return v

    def switch_tab(self, t):
        self.reverting = True
        try:
            self.tabs.set_current_page(t)
        finally:
            self.reverting = False

    def on_tab(self, nb, _page, t):
        if self.reverting or self.current is None or t == self.prev_tab:
            return
        if t == REPORTS_TAB and self.prev_tab == MEDS_TAB and self.current.get("missing_field"):
            # Hold the change: let the notebook finish switching, then go back to Medications
            # and ask. (Stopping "switch-page" instead left GTK 3's notebook ignoring later
            # clicks on Reports: after a No, clicking Reports again did not emit "switch-page".)
            clear(self.bodies[t])
            missing = self.current["missing_field"]

            def hold():
                self.switch_tab(MEDS_TAB)
                ask("Record not filled: %s is missing. Continue anyway?" % missing,
                    ["Yes", "No"], lambda a: self.enter_tab(t, force=True) if a == "Yes" else None)
                return False
            GLib.idle_add(hold)
            return
        self.enter_tab(t)

    def enter_tab(self, t, force=False):
        if force:
            self.switch_tab(t)
        self.prev_tab = t
        clear(self.bodies[t])
        cur = self.current

        def done():
            if self.current is not cur:
                return
            log_event("tab", proc_no=cur["proc_no"], tab=TAB_NAMES[t])
            self.show_tab(t)
        maybe_session_warning(done)

    def show_tab(self, t):
        r = self.current
        body = self.bodies[t]
        clear(body)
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
        g = Gtk.Grid(column_spacing=20, row_spacing=8)
        for k, (name, val) in enumerate(pairs):
            g.attach(label(name, width=180), 0, k, 1, 1)
            g.attach(label(val), 1, k, 1, 1)
        add(body, g)
        if t == REPORTS_TAB:
            add(body, label("Documents"))
            for d in ["Catheterisation report " + r["proc_no"], "Haemodynamic tracing", "Consent form"]:
                add(body, label("    " + d))
            add(body, button("Export PDF...", self.export_pdf))
        show(body)

    # ---- export and the shell's Save As dialog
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
        name = r["proc_no"] + ".pdf"
        if G4():
            dlg = Gtk.FileDialog()
            dlg.set_title("Save report as")
            dlg.set_modal(True)
            dlg.set_initial_name(name)
            if os.path.isdir(docs):
                dlg.set_initial_folder(Gio.File.new_for_path(docs))

            def done(d, res):
                try:
                    f = d.save_finish(res)
                except GLib.Error:
                    f = None
                self.saved_to(f.get_path() if f is not None else None, r)
            self.save_dlg = dlg
            dlg.save(self.win, None, done)
            return
        dlg = Gtk.FileChooserNative.new("Save report as", self.win, Gtk.FileChooserAction.SAVE, "_Save", "_Cancel")
        dlg.set_do_overwrite_confirmation(True)
        if os.path.isdir(docs):
            dlg.set_current_folder(docs)
        dlg.set_current_name(name)

        def response(d, rid):
            path = d.get_filename() if rid == Gtk.ResponseType.ACCEPT else None
            d.destroy()
            self.saved_to(path, r)
        dlg.connect("response", response)
        self.save_dlg = dlg  # a FileChooserNative must outlive this call
        dlg.show()

    def saved_to(self, path, r):
        self.save_dlg = None
        if not path:
            log_event("save_cancel", proc_no=r["proc_no"])
            return
        if not path.lower().endswith(".pdf"):
            path += ".pdf"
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
        if self.views.get_visible_child_name() != "record":
            return
        log_event("home")
        self.current = None
        self.views.set_visible_child_name("home")
        self.proc_box.set_text("")
        after(0.05, self.proc_box.grab_focus)
        self.set_status("Ready.")

    def set_status(self, s):
        self.status.set_text(s)


def title():
    return "CardioSys — GTK %d" % Opt.gtk


def build_name():
    return "gtk-%d.%d.%d" % (Gtk.get_major_version(), Gtk.get_minor_version(), Gtk.get_micro_version())


def main():
    parse_args(sys.argv[1:])
    if not Store.load(Opt.data):
        import ctypes
        ctypes.windll.user32.MessageBoxW(None, "Could not load the procedure list (data/procedures.csv).",
                                         "CardioSys", 0x10)
        return 1
    import_gtk()
    # NON_UNIQUE: a second copy is its own process, not a hand-off to the first (GTK's default).
    app = Gtk.Application(application_id="org.example.CardioSysGtk%d" % Opt.gtk,
                          flags=Gio.ApplicationFlags.NON_UNIQUE)

    def activate(a):
        if G4():
            # No CSS transition on the window frame. With MSYS2's GTK 4.24.2 and the default
            # style, each warning window shown left about 80 GDI objects in use after it closed,
            # and 40 tab switches left about 80 (measured in this process with GetGuiResources;
            # the same with the cairo and GL renderers). Windows stops a process at 10,000: a
            # 9-round run shows about 350 warnings, and the app crashed in round 5. With this
            # rule the same probes left 0 per warning and 4 per 40 switches, the shadow is still
            # drawn, and a 9-round run peaked at 255 GDI objects.
            css = Gtk.CssProvider()
            css.load_from_string("window.csd { transition: none; }")
            Gtk.StyleContext.add_provider_for_display(Gdk.Display.get_default(), css,
                                                      Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        win = Gtk.ApplicationWindow(application=a)
        win.set_title(SIGN_IN)
        win.set_default_size(WIN_W, WIN_H)
        Ask.window = win
        a.cis = CardioSys(win)
        if G4():
            win.present()
        else:
            win.move(WIN_X, WIN_Y)
            win.show_all()
        log_event("start", seed=Opt.seed, chaos="%.3f" % Opt.chaos, build=build_name(), pid=os.getpid())
    app.connect("activate", activate)
    return app.run(None)


if __name__ == "__main__":
    sys.exit(main())
