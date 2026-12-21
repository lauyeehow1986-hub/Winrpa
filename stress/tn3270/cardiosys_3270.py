"""CardioSys — 3270 build: the synthetic cardiology-information-system test target as a TN3270
host, the way hospital back-office systems on a mainframe are reached.

It is a TN3270 server (RFC 1576 / RFC 2355 basics) written with the Python standard library only.
It listens on 127.0.0.1 only and talks the real protocol, so any 3270 emulator can drive it:
  - telnet negotiation of TERMINAL-TYPE, END-OF-RECORD and BINARY, then 3270 data-stream mode;
  - each screen is an Erase/Write of a 24x80 buffer of fields: protected labels, unprotected
    input fields (the password one non-display), and a cursor position (Insert Cursor);
  - the terminal answers with an AID (Enter, PF1-PF24, PA1-PA3, Clear) and the fields the
    operator modified (Read Modified). The keyboard stays locked until the host writes again,
    so "Searching..." and the start-up splash lock it, as a busy host does.
No window, no UI Automation: a robot reads the screen through the emulator (s3270's screen buffer,
or wc3270's console text) and answers with keys.

The workflow is the one in ../DESIGN.md, in 3270 terms:
  sign-in panel -> splash (keyboard locked, 2-6 s) -> Procedure search (Enter searches, "O" in Sel
  or PF4 opens) -> Patient record, tabs on PF5-PF9 (Summary, Procedure, Haemodynamics,
  Medications, Reports) -> PF10 Export PDF -> Save report as panel (a file-name field across three
  rows; Enter saves, PF12 cancels) -> PF3 Home.
Warnings are drawn in a pop-up band (rows 17-21) and answered with Y or N in a reply field and
Enter, or Enter alone for the OK kind.

Run:  python cardiosys_3270.py [--port 3270] [--chaos 0.2] [--seed N] [--fast] [--data path]
Log:  %TEMP%\\cardiosys\\tn3270-events.jsonl
All data is synthetic. This is a test target, not medical software.
"""

import os
import socket
import sys
import time

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "pyside"))
from cis_data import Opt, Store, documents_dir, log_event, parse_args, session_warning_due, write_pdf  # noqa: E402

ROWS, COLS = 24, 80
SIZE = ROWS * COLS
TABS = ["Summary", "Procedure", "Haemodynamics", "Medications", "Reports"]
TAB_KEYS = {"PF5": 0, "PF6": 1, "PF7": 2, "PF8": 3, "PF9": 4}
NAME = "CardioSys - 3270"

# ---- telnet
IAC, DONT, DO, WONT, WILL, SB, SE, EOR = 255, 254, 253, 252, 251, 250, 240, 239
O_BINARY, O_TTYPE, O_EOR = 0, 24, 25
TT_IS, TT_SEND = 0, 1

# ---- 3270 data stream
# The 6-bit code table: buffer addresses (12-bit form), attribute bytes and the WCC are sent as
# these graphic codes.
CODES = [0x40, 0xC1, 0xC2, 0xC3, 0xC4, 0xC5, 0xC6, 0xC7, 0xC8, 0xC9, 0x4A, 0x4B, 0x4C, 0x4D, 0x4E, 0x4F,
         0x50, 0xD1, 0xD2, 0xD3, 0xD4, 0xD5, 0xD6, 0xD7, 0xD8, 0xD9, 0x5A, 0x5B, 0x5C, 0x5D, 0x5E, 0x5F,
         0x60, 0x61, 0xE2, 0xE3, 0xE4, 0xE5, 0xE6, 0xE7, 0xE8, 0xE9, 0x6A, 0x6B, 0x6C, 0x6D, 0x6E, 0x6F,
         0xF0, 0xF1, 0xF2, 0xF3, 0xF4, 0xF5, 0xF6, 0xF7, 0xF8, 0xF9, 0x7A, 0x7B, 0x7C, 0x7D, 0x7E, 0x7F]
CMD_EW = 0xF5                    # Erase/Write (default 24x80 screen)
ORD_SF, ORD_SBA, ORD_IC = 0x1D, 0x11, 0x13
A_PROT, A_NUM, A_HI, A_DARK = 0x20, 0x10, 0x08, 0x0C
A_LABEL = A_PROT | A_NUM         # protected + numeric = autoskip: the cursor jumps over it
W_RESET_MDT, W_RESTORE, W_ALARM = 0x01, 0x02, 0x04
AIDS = {0x7D: "ENTER", 0x6D: "CLEAR", 0x6C: "PA1", 0x6E: "PA2", 0x6B: "PA3",
        0x7A: "PF10", 0x7B: "PF11", 0x7C: "PF12", 0x4A: "PF22", 0x4B: "PF23", 0x4C: "PF24"}
AIDS.update({0xF1 + i: "PF%d" % (i + 1) for i in range(9)})
AIDS.update({0xC1 + i: "PF%d" % (i + 13) for i in range(9)})
SHORT_READ = {"CLEAR", "PA1", "PA2", "PA3"}


def addr_bytes(a):
    return bytes([CODES[(a >> 6) & 0x3F], CODES[a & 0x3F]])


def decode_addr(b1, b2):
    if b1 & 0xC0 == 0:           # 14-bit binary form
        return ((b1 & 0x3F) << 8) | b2
    return ((b1 & 0x3F) << 6) | (b2 & 0x3F)


def at(row, col):
    """Buffer address of a 1-based row and column."""
    return (row - 1) * COLS + (col - 1)


class Panel:
    """One screen: characters, field attributes and the cursor, written with one Erase/Write."""

    def __init__(self):
        self.cells = [" "] * SIZE
        self.attrs = {}
        self.fields = {}         # name -> (first data address, length)
        self.cursor = 0

    def text(self, row, col, s, hi=False):
        """A protected (autoskip) label: its attribute byte sits in the cell before it."""
        a = at(row, col)
        self.attrs[(a - 1) % SIZE] = A_LABEL | (A_HI if hi else 0)
        for i, ch in enumerate(s[:SIZE - a]):
            self.cells[a + i] = ch
            self.attrs.pop(a + i, None)

    def field(self, row, col, length, name, value="", dark=False):
        """An input field, closed by a protected attribute so it cannot run on into the next one."""
        a = at(row, col)
        self.attrs[(a - 1) % SIZE] = (A_DARK if dark else A_HI)
        for i in range(length):
            self.cells[a + i] = value[i] if i < len(value) else None   # None: null, not a space
            self.attrs.pop(a + i, None)
        self.attrs[(a + length) % SIZE] = A_LABEL
        self.fields[name] = (a, length)
        if not self.cursor:
            self.cursor = a

    def stream(self, restore=True, alarm=False):
        wcc = W_RESET_MDT | (W_RESTORE if restore else 0) | (W_ALARM if alarm else 0)
        out = bytearray([CMD_EW, CODES[wcc], ORD_SBA]) + addr_bytes(0)
        for a in range(SIZE):
            if a in self.attrs:
                out += bytes([ORD_SF, CODES[self.attrs[a]]])
            elif self.cells[a] is None:
                out.append(0x00)
            else:
                out += self.cells[a].encode("cp037", errors="replace")
        out.append(ORD_SBA)
        out += addr_bytes(self.cursor)
        out.append(ORD_IC)
        return bytes(out)


class Hangup(Exception):
    pass


class Session:
    """One terminal connection: telnet negotiation, then the CardioSys panels."""

    def __init__(self, sock):
        self.sock = sock
        self.buf = bytearray()
        self.ttype = None
        self.state = "signin"
        self.values = {}         # field values the host keeps between screens
        self.message = ""
        self.alarm = False
        self.prompt = None       # (text, kind, then)
        self.found = self.current = None
        self.tab = 0
        self.allow_reports = False
        self.save_initial = ""

    # ---- telnet layer
    def send_raw(self, b):
        self.sock.sendall(b)

    def send_record(self, data):
        self.send_raw(data.replace(b"\xff", b"\xff\xff") + bytes([IAC, EOR]))

    def recv(self):
        b = self.sock.recv(65536)
        if not b:
            raise Hangup()
        self.buf += b

    def negotiate(self):
        self.send_raw(bytes([IAC, DO, O_TTYPE]))
        agreed = set()
        asked_tt = False
        t0 = time.time()
        while not (self.ttype and {("will", O_EOR), ("do", O_EOR), ("will", O_BINARY), ("do", O_BINARY)} <= agreed):
            if time.time() - t0 > 20:
                raise Hangup()
            for kind, opt, sub in self.telnet_events():
                if kind == "will" and opt == O_TTYPE and not asked_tt:
                    asked_tt = True
                    self.send_raw(bytes([IAC, SB, O_TTYPE, TT_SEND, IAC, SE]))
                elif kind == "sb" and opt == O_TTYPE and sub[:1] == bytes([TT_IS]):
                    self.ttype = sub[1:].decode("ascii", "replace")
                    if not self.ttype.upper().startswith("IBM-327"):
                        log_event("connect_refused", ttype=self.ttype)
                        raise Hangup()
                    self.send_raw(bytes([IAC, DO, O_EOR, IAC, WILL, O_EOR, IAC, DO, O_BINARY, IAC, WILL, O_BINARY]))
                elif kind in ("will", "do") and opt in (O_EOR, O_BINARY):
                    agreed.add((kind, opt))
                elif kind == "will" and opt != O_TTYPE:
                    self.send_raw(bytes([IAC, DONT, opt]))    # TN3270E, NAWS, ...: not offered here
                elif kind == "do":
                    self.send_raw(bytes([IAC, WONT, opt]))
                elif kind == "wont" and opt == O_TTYPE:
                    log_event("connect_refused", ttype="none")
                    raise Hangup()
            if not (self.ttype and len(agreed) == 4):
                self.recv()

    def telnet_events(self):
        """Take whole telnet commands off the front of the buffer (negotiation only)."""
        out = []
        while len(self.buf) >= 3 and self.buf[0] == IAC:
            c = self.buf[1]
            if c in (DO, DONT, WILL, WONT):
                out.append(({DO: "do", DONT: "dont", WILL: "will", WONT: "wont"}[c], self.buf[2], b""))
                del self.buf[:3]
            elif c == SB:
                end = self.buf.find(bytes([IAC, SE]))
                if end < 0:
                    break
                out.append(("sb", self.buf[2], bytes(self.buf[3:end])))
                del self.buf[:end + 2]
            else:
                del self.buf[:2]
        return out

    def read_record(self):
        """The next 3270 record from the terminal (up to IAC EOR), with IAC IAC undone."""
        while True:
            data = bytearray()
            i = 0
            while i < len(self.buf):
                b = self.buf[i]
                if b != IAC:
                    data.append(b)
                    i += 1
                    continue
                if i + 1 >= len(self.buf):
                    break
                c = self.buf[i + 1]
                if c == IAC:
                    data.append(IAC)
                    i += 2
                elif c == EOR:
                    del self.buf[:i + 2]
                    return bytes(data)
                elif c in (DO, DONT, WILL, WONT):
                    if i + 2 >= len(self.buf):
                        break
                    i += 3                     # late negotiation: ignored
                else:
                    i += 2
            self.recv()

    def parse_input(self, rec):
        aid = AIDS.get(rec[0], "0x%02X" % rec[0]) if rec else "NONE"
        fields = {}
        if aid not in SHORT_READ and len(rec) >= 3:
            i, cur, data = 3, None, bytearray()
            while i < len(rec):
                if rec[i] == ORD_SBA and i + 2 < len(rec):
                    if cur is not None:
                        fields[cur] = bytes(data)
                    cur, data = decode_addr(rec[i + 1], rec[i + 2]), bytearray()
                    i += 3
                else:
                    data.append(rec[i])
                    i += 1
            if cur is not None:
                fields[cur] = bytes(data)
        return aid, {a: d.replace(b"\x00", b"").decode("cp037", "replace") for a, d in fields.items()}

    # ---- panels
    def frame(self, title):
        p = Panel()
        p.text(1, 2, NAME, hi=True)
        p.text(1, 40 - len(title) // 2, title, hi=True)
        if self.state != "signin":
            p.text(1, 72, "cardio1")
        return p

    def draw(self):
        p = getattr(self, "panel_" + self.state)()
        if self.prompt:
            text, kind, _ = self.prompt
            # The fields underneath stay on screen but are not the reply: make them labels.
            for name, (a, n) in list(p.fields.items()):
                if name != "reply":
                    p.attrs[(a - 1) % SIZE] = A_LABEL
                    p.cells[a:a + n] = [c if c is not None else " " for c in p.cells[a:a + n]]
            p.fields = {}
            p.cursor = 0
            bar = "+" + "-" * 76 + "+"
            p.text(17, 2, bar)
            def row(s):  # "| text ... |", 78 wide; a longer text is shown whole, without the right edge
                return "| %-74s |" % s if len(s) <= 74 else "| " + s
            p.text(18, 2, row("CardioSys"))
            p.text(19, 2, row(text))
            if kind == "yesno":
                p.text(20, 2, "| Reply Y (Yes) or N (No) . .")
                p.field(20, 32, 1, "reply")
                p.text(20, 79, "|")
            else:
                p.text(20, 2, row("Press Enter to continue."))
                p.cursor = at(20, 4)
            p.text(21, 2, bar)
        if self.message:
            p.text(22, 2, self.message[:78], hi=True)
        return p

    def panel_signin(self):
        p = self.frame("Sign in")
        p.text(3, 2, "Cardiology Information System (synthetic test build, not medical software)")
        p.text(6, 2, "User ID  . . .")
        p.field(6, 18, 8, "user", self.values.get("user", ""))
        p.text(7, 2, "Password . . .")
        p.field(7, 18, 12, "pw", "", dark=True)
        p.text(24, 2, "Enter=Log in   PF3=Exit")
        if self.values.get("user"):
            p.cursor = p.fields["pw"][0]
        return p

    def panel_splash(self):
        p = self.frame("Loading")
        p.text(10, 20, "CardioSys", hi=True)
        p.text(12, 20, "Loading worklists and reference data...")
        n = int(40 * self.progress)
        p.text(14, 20, "[" + "#" * n + "." * (40 - n) + "]")
        p.cursor = at(24, 80)
        return p

    def panel_search(self):
        p = self.frame("Procedure search")
        p.text(3, 2, "Find a catheterisation procedure by its number, e.g. CP-2026-0001.")
        p.text(5, 2, "Procedure no. . .")
        p.field(5, 21, 14, "proc", self.values.get("proc", ""))
        p.text(7, 2, "Sel Procedure no.  MRN       Patient           Date        Cardiologist", hi=True)
        if self.found:
            r = self.found
            p.field(9, 3, 1, "sel")
            p.text(9, 6, "%-12s   %-8s  %-16s  %-10s  %s" % (r["proc_no"], r["mrn"], r["patient_name"],
                                                            r["proc_date"], r["cardiologist"]))
            p.text(10, 6, r["procedure"])
            p.cursor = p.fields["sel"][0]
        else:
            p.text(9, 6, "(no results)")
            p.cursor = p.fields["proc"][0]
        p.text(24, 2, "Enter=Search   O in Sel or PF4=Open   PF12=Sign off")
        return p

    def panel_record(self):
        p = self.frame("Patient record")
        r = self.current
        p.text(2, 2, "%s   MRN %s   DOB %s   %s   |   %s" % (r["patient_name"], r["mrn"], r["dob"], r["sex"], r["proc_no"]))
        p.text(4, 2, "PF5 Summary  PF6 Procedure  PF7 Haemodynamics  PF8 Medications  PF9 Reports")
        p.text(6, 2, "---- %s ----" % TABS[self.tab], hi=True)
        for i, line in enumerate(self.tab_lines()):
            p.text(8 + i, 4, line)
        p.text(24, 2, "PF3=Home   PF5-PF9=Tabs   PF10=Export PDF (Reports)")
        p.cursor = at(24, 80)
        return p

    def panel_saveas(self):
        p = self.frame("Save report as")
        p.text(3, 2, "File name:")
        p.field(4, 2, 3 * COLS - 4, "path", self.values.get("path", ""))
        p.text(8, 2, "Type the full path of the PDF file.")
        p.text(24, 2, "Enter=Save   PF12=Cancel")
        return p

    def tab_lines(self):
        r = self.current
        mf = r["missing_field"]
        t = self.tab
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
            return ["Documents"] + ["  " + d for d in docs] + ["", "Press PF10 to save the catheterisation report."]
        return ["%-26s %s" % (k, v if v else "-") for k, v in rows]

    # ---- output
    def show(self, restore=True):
        self.send_record(self.draw().stream(restore=restore, alarm=self.alarm))
        self.alarm = False

    def ask(self, text, kind, then):
        log_event("dialog", text=text, kind="panel")
        self.prompt = (text, kind, then)

    # ---- the session
    def run(self):
        self.negotiate()
        log_event("connect", ttype=self.ttype)
        self.show()
        while True:
            aid, mod = self.parse_input(self.read_record())
            self.handle(aid, mod)
            if self.state == "bye":
                return
            self.show()

    def take_values(self, mod):
        """Field values from a Read Modified: the host keeps them, keyed by field name."""
        p = self.draw()
        for name, (a, n) in p.fields.items():
            if a in mod:
                self.values[name] = mod[a][:n].strip()

    def handle(self, aid, mod):
        self.message = ""
        if aid == "CLEAR":
            return                     # the screen is written again as it was
        self.take_values(mod)
        if self.prompt:
            text, kind, then = self.prompt
            if aid != "ENTER":
                self.message, self.alarm = "Answer the message first.", True
                return
            if kind == "yesno":
                v = self.values.pop("reply", "").upper()
                if v not in ("Y", "YES", "N", "NO"):
                    self.message, self.alarm = "Reply Y or N.", True
                    return
                answer = "Yes" if v.startswith("Y") else "No"
            else:
                answer = "OK"
            self.prompt = None
            log_event("dialog_answer", text=text, answer=answer)
            then(answer)
            return
        getattr(self, "on_" + self.state)(aid)

    def on_signin(self, aid):
        if aid == "PF3":
            log_event("signoff")
            self.state = "bye"
            return
        if aid != "ENTER":
            self.message, self.alarm = "Key not active here.", True
            return
        u, pw = self.values.get("user", ""), self.values.pop("pw", "")
        if u == "cardio1" and pw == "Test-1234":  # synthetic test account
            log_event("login_ok", user=u)
            self.splash()
            self.state = "search"
            self.values = {}
        else:
            log_event("login_fail", user=u)
            self.ask("Wrong user ID or password.", "ok", lambda _a: None)

    def splash(self):
        """The start-up splash: the keyboard stays locked while the host writes the bar."""
        self.state = "splash"
        total = 0.3 if Opt.fast else 2.0 + Opt.rng.random() * 4.0
        t0 = time.time()
        while True:
            self.progress = min(1.0, (time.time() - t0) / total)
            self.show(restore=False)
            if self.progress >= 1.0:
                break
            time.sleep(min(0.5, total / 4))

    def on_search(self, aid):
        if aid == "PF12":
            log_event("signoff")
            self.state = "bye"
            return
        if aid == "PF3":
            self.message = "This is the home screen. PF12 signs off."
            return
        sel = self.values.pop("sel", "").upper()
        if (aid == "PF4" or (aid == "ENTER" and sel in ("O", "S"))) and self.found:
            self.open_record()
            return
        if aid == "PF4":
            self.message, self.alarm = "Search first, then open.", True
            return
        if aid != "ENTER":
            self.message, self.alarm = "Key not active here.", True
            return
        q = self.values.get("proc", "")
        if not q:
            self.message, self.alarm = "Type a procedure number.", True
            return
        log_event("search", proc_no=q)
        self.found = None
        time.sleep(0.05 if Opt.fast else 0.3 + Opt.rng.random() * 0.9)   # the host is busy; the keyboard stays locked
        r = Store.find(q)
        if r is None:
            self.message = "No match."
            self.ask("No procedure found for %s." % q, "ok", lambda _a: None)
            return
        self.found = r
        self.message = "1 procedure found. Type O beside it and press Enter, or press PF4."

    def open_record(self):
        self.current = r = self.found
        log_event("open", proc_no=r["proc_no"])
        self.tab = 0
        self.allow_reports = False
        self.state = "record"
        self.message = "Record open: " + r["proc_no"]

    def on_record(self, aid):
        if aid == "PF3":
            log_event("home")
            self.current = self.found = None
            self.values = {}
            self.state = "search"
            self.message = "Ready. Enter a procedure number."
            return
        if aid in TAB_KEYS:
            self.go_tab(TAB_KEYS[aid])
            return
        if aid == "PF10":
            self.export()
            return
        self.message, self.alarm = "Key not active here.", True

    def go_tab(self, t):
        frm = self.tab
        if t == frm:
            return
        if t == 4 and frm == 3 and self.current["missing_field"] and not self.allow_reports:
            text = "Record not filled: %s is missing. Continue anyway?" % self.current["missing_field"]

            def answered(a):
                if a == "Yes" and self.current:
                    self.allow_reports = True
                    self.go_tab(t)
            self.ask(text, "yesno", answered)
            return
        self.allow_reports = False
        self.tab = t
        log_event("tab", proc_no=self.current["proc_no"], tab=TABS[t])
        if session_warning_due():
            self.ask("Session will expire in 5 minutes.", "ok", lambda _a: None)

    def export(self):
        if self.tab != 4:
            self.message, self.alarm = "Open the Reports tab (PF9) to export.", True
            return
        r = self.current

        def after_draft(a):
            if a != "Yes":
                return
            if session_warning_due():
                self.ask("Session will expire in 5 minutes.", "ok", lambda _a: self.save_as(r))
            else:
                self.save_as(r)
        if r["signed"] != "Y":
            self.ask("Unsigned report. Export a draft copy?", "yesno", after_draft)
        else:
            after_draft("Yes")

    def save_as(self, r):
        self.values["path"] = os.path.join(documents_dir(), r["proc_no"] + "_cath_report.pdf")
        log_event("dialog", text="Save report as", kind="saveas")
        self.state = "saveas"

    def on_saveas(self, aid):
        r = self.current
        if aid in ("PF12", "PF3"):
            log_event("save_cancel", proc_no=r["proc_no"])
            self.state = "record"
            return
        if aid != "ENTER":
            self.message, self.alarm = "Key not active here.", True
            return
        path = self.values.get("path", "")
        if not path:
            log_event("save_cancel", proc_no=r["proc_no"])
            self.state = "record"
            return
        path = os.path.normpath(path)
        if not path.lower().endswith(".pdf"):
            path += ".pdf"
        if os.path.exists(path):
            self.ask("%s already exists. Replace it?" % os.path.basename(path), "yesno",
                     lambda a: self.write(r, path) if a == "Yes" else None)
        else:
            self.write(r, path)

    def write(self, r, path):
        try:
            write_pdf(r, path)
            self.state = "record"
            self.message = "Saved " + os.path.basename(path)
        except OSError:
            self.ask("Could not write %s." % path[:40], "ok", lambda _a: None)


def main():
    port = 3270
    argv = sys.argv[1:]
    if "--port" in argv:
        i = argv.index("--port")
        port = int(argv[i + 1])
        del argv[i:i + 2]
    parse_args(argv, "tn3270")
    if not Store.load(Opt.data):
        print("Could not load the procedure list (data/procedures.csv).")
        return 1
    srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    srv.bind(("127.0.0.1", port))     # loopback only
    srv.listen(1)
    log_event("start", seed=Opt.seed, chaos="%.3f" % Opt.chaos, build="tn3270", pid=os.getpid(), port=port,
              python=sys.version.split()[0])
    print("CardioSys 3270 host listening on 127.0.0.1:%d (pid %d)" % (port, os.getpid()), flush=True)
    while True:                       # one terminal at a time, as one application instance
        conn, peer = srv.accept()
        conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        s = Session(conn)
        try:
            s.run()
        except (Hangup, OSError):
            pass
        finally:
            log_event("disconnect")
            try:
                conn.close()
            except OSError:
                pass


if __name__ == "__main__":
    sys.exit(main())
