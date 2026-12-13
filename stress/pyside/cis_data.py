"""The data layer shared by the three PySide6 CardioSys builds (Qt Widgets, QML, Qt WebEngine):
options, the event log, the procedure list and the one-page PDF. Same data, log format and PDF as
the other builds (see ../DESIGN.md). All data is synthetic; this is a test target, not medical
software.
"""

import csv
import datetime as _dt
import json
import os
import random
import time


class Opt:
    kind = "pyside"         # names the event log: %TEMP%\cardiosys\<kind>-events.jsonl
    chaos = 0.2
    seed = int(time.time() * 1000) & 0x7FFFFFFF
    fast = False
    data = ""
    flags = set()           # build-specific switches, e.g. {"--no-names", "--qt-dialog"}
    rng = random.Random()


def parse_args(argv, kind, known_flags=()):
    here = os.path.dirname(os.path.abspath(__file__))
    Opt.kind = kind
    Opt.data = os.path.join(here, "..", "data", "procedures.csv")
    i = 0
    while i < len(argv):
        a = argv[i]
        nxt = argv[i + 1] if i + 1 < len(argv) else None
        if a == "--chaos" and nxt is not None:
            Opt.chaos = float(nxt); i += 1
        elif a == "--seed" and nxt is not None:
            Opt.seed = int(nxt); i += 1
        elif a == "--data" and nxt is not None:
            Opt.data = nxt; i += 1
        elif a == "--fast":
            Opt.fast = True
        elif a in known_flags:
            Opt.flags.add(a)
        i += 1
    Opt.chaos = max(0.0, min(1.0, Opt.chaos))
    Opt.rng = random.Random(Opt.seed)


def log_event(ev, **kv):
    try:
        d = os.path.join(os.environ.get("TEMP", "."), "cardiosys")
        os.makedirs(d, exist_ok=True)
        rec = {"ts": _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%f")[:-3] + "Z",
               "app": Opt.kind, "event": ev}
        rec.update({k: str(v) for k, v in kv.items()})
        with open(os.path.join(d, Opt.kind + "-events.jsonl"), "a", encoding="utf-8", newline="\n") as f:
            f.write(json.dumps(rec, ensure_ascii=False, separators=(",", ":")) + "\n")
    except OSError:
        pass  # best-effort


def delay_ms(lo, hi):
    return 50 if Opt.fast else int(Opt.rng.uniform(lo, hi))


def session_warning_due():
    return Opt.chaos > 0 and Opt.rng.random() < Opt.chaos


class Store:
    procs = []

    @classmethod
    def load(cls, path):
        if not path or not os.path.exists(path):
            return False
        with open(path, encoding="utf-8", newline="") as f:
            cls.procs = [dict(r) for r in csv.DictReader(f)]
        return bool(cls.procs)

    @classmethod
    def find(cls, proc_no):
        q = (proc_no or "").strip().upper()
        for r in cls.procs:
            if r["proc_no"].upper() == q:
                return r
        return None


def report_lines(r):
    return [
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

    content = "BT /F1 11 Tf 50 790 Td 16 TL\n" + "".join("(%s) Tj T*\n" % esc(l) for l in report_lines(r)) + "ET\n"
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


def write_pdf(r, path):
    """Write the report and log it; returns the byte count or raises OSError."""
    data = make_pdf(r)
    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    tmp = path + ".part"
    with open(tmp, "wb") as f:
        f.write(data)
    os.replace(tmp, path)
    log_event("saved", proc_no=r["proc_no"], path=os.path.normpath(path), bytes=len(data))
    return len(data)


def documents_dir():
    return os.path.join(os.path.expanduser("~"), "Documents")
