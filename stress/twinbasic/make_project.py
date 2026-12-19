"""Generates build/CardioSysTB.twinproj, the twinBASIC project of CardioSys, from text sources.

A .twinproj is twinBASIC's single-file project container (a small binary tree of folders and
files). This script writes one from:
  src/*.twin            the code (one module, three form classes);
  the FORMS table below the form layouts, written out as twinBASIC's .tbform JSON;
  control_defaults.json the full property set twinBASIC BETA 1063 saves for each control class
                        (taken from its bundled sample projects), which every control starts from.
build.cmd then compiles it headlessly to a 32-bit exe with `twinBASIC.exe <proj> --buildAndExit32`.

Run:  python make_project.py            (no arguments; writes build/CardioSysTB.twinproj)
All data is synthetic. This is a test target, not medical software.
"""

import copy
import json
import os
import struct

HERE = os.path.dirname(os.path.abspath(__file__))
MAGIC = b"\x1c\xa5\x0b\xea"
EM = "\u2014"

# Colours: VB system colours are negative (0x80000000 | COLOR_*); others are &HBBGGRR.
BTNFACE, BTNTEXT, WINDOW, WINTEXT = -2147483633, -2147483630, -2147483643, -2147483640
HILITE, HILITE_TEXT, WHITE, GREY = -2147483635, -2147483634, 0xFFFFFF, 0x696969

DEFAULTS = json.load(open(os.path.join(HERE, "control_defaults.json"), encoding="utf-8"))
OVERRIDES = {  # what every control of a class gets before its own properties
    "Label": {"Alignment": "vbLeftJustify", "FontSize": 10, "FontBold": False, "ForeColor": BTNTEXT,
              "BackStyle": "vbBFTransparent", "BorderStyle": "vbNoBorder", "UseMnemonic": False},
    "TextBox": {"FontSize": 10, "MultiLine": False, "ScrollBars": "vbSBNone", "Text": "", "TabStop": True},
    "CommandButton": {"FontSize": 10},
    "ListBox": {"FontSize": 10, "Anchors": None},
    "Shape": {"Shape": "vbShapeRectangle"},
    "Menu": {"WindowList": False},  # True makes every item a (window-list) submenu: no Click
}


def ctl(cls, name, x=0, y=0, w=0, h=0, **props):
    d = copy.deepcopy(DEFAULTS[cls])
    for k, v in OVERRIDES.get(cls, {}).items():
        if v is not None:
            d[k] = v
    d.update({"Name": name, "Left": x, "Top": y, "Width": w, "Height": h})
    if cls == "Menu":
        for k in ("Left", "Top", "Width", "Height"):
            d.pop(k)
    d.update(props)
    return d


def lbl(name, x, y, w, h, caption="", **props):
    return ctl("Label", name, x, y, w, h, Caption=caption, **props)


def menu(name, caption, children=(), **props):
    d = ctl("Menu", name, Caption=caption, **props)
    if children:
        # twinBASIC builds a menu from the last child to the first: store them reversed.
        d["_children"] = list(reversed(children))
    return d


# ---- form layouts (pixels) ---------------------------------------------------------------------

def sign_in():
    return dict(
        Caption="CardioSys " + EM + " Sign in", Width=380, Height=300, BorderStyle="vbFixedSingle",
        MaxButton=False, MinButton=False, StartUpPosition="vbStartUpScreen",
        _children=[
            lbl("lblBrand", 20, 14, 320, 32, "CardioSys", FontSize=16, FontBold=True),
            lbl("lblSub", 20, 48, 340, 20, "Cardiology Information System (synthetic test build)"),
            lbl("lblUser", 20, 80, 200, 20, "User ID"),
            ctl("TextBox", "txtUser", 20, 100, 320, 26, TabIndex=0),
            lbl("lblPw", 20, 134, 200, 20, "Password"),
            ctl("TextBox", "txtPw", 20, 154, 320, 26, TabIndex=1, PasswordChar="\u2022"),
            ctl("CommandButton", "cmdLogin", 240, 196, 100, 30, Caption="Log in", Default=True, _Default=True, TabIndex=2),
        ])


def splash():
    return dict(
        Caption="CardioSys " + EM + " Loading", Width=420, Height=130, BorderStyle="vbBSNone",
        ControlBox=False, MaxButton=False, MinButton=False, ShowInTaskbar=False, TopMost=True,
        StartUpPosition="vbStartUpScreen",
        _children=[
            ctl("Shape", "shpFrame", 0, 0, 420, 130),
            lbl("lblBrand", 18, 14, 300, 32, "CardioSys", FontSize=16, FontBold=True),
            lbl("lblLoading", 18, 50, 380, 20, "Loading worklists and reference data..."),
            ctl("Shape", "shpTrack", 18, 82, 382, 18),
            lbl("lblBar", 19, 83, 0, 16, "", BackStyle="vbBFOpaque", BackColor=HILITE),
            ctl("Timer", "tmrTick", 380, 10, 27, 27, Interval=50, Enabled=False),
        ])


GRID_COLS = [("Procedure no.", 120), ("MRN", 90), ("Patient", 160), ("Procedure", 170), ("Date", 90),
             ("Cardiologist", 130)]
TABS = ["Summary", "Procedure", "Haemodynamics", "Medications", "Reports"]


def main_form():
    kids = [
        menu("mnuFile", "&File", [menu("mnuExit", "E&xit")]),
        menu("mnuActions", "&Actions", [
            menu("mnuPrint", "&Print...", Enabled=False),
            menu("mnuExport", "&Export PDF..."),
            menu("mnuSep1", "-"),
            menu("mnuSign", "&Sign report", Enabled=False),
        ]),
        ctl("CommandButton", "cmdHome", 8, 6, 70, 28, Caption="Home", TabStop=False),
        ctl("CommandButton", "cmdRefresh", 82, 6, 80, 28, Caption="Refresh", Enabled=False, TabStop=False),
        ctl("CommandButton", "cmdPrint", 166, 6, 70, 28, Caption="Print", Enabled=False, TabStop=False),
        ctl("Shape", "shpRule", 0, 40, 1000, 1),
        lbl("lblStatus", 0, 590, 1000, 24, "", BorderStyle="vbFixedSingleBorder"),
        # ---- home page: search box and the FlexGrid-style results grid, all drawn with
        # windowless Labels on a Shape (the grid has no window, so UIA sees none of it).
        lbl("lblSearchTitle", 16, 52, 400, 26, "Procedure search", FontSize=13, FontBold=True),
        lbl("lblSearchHint", 16, 82, 700, 20, "Find a catheterisation procedure by its number, e.g. CP-2026-0001."),
        lbl("lblProcNo", 16, 116, 100, 20, "Procedure no."),
        ctl("TextBox", "txtProc", 120, 112, 200, 26, TabIndex=0),
        ctl("CommandButton", "cmdSearch", 330, 110, 90, 30, Caption="Search", TabIndex=1),
        ctl("Shape", "shpGrid", 16, 152, 762, 262, BackStyle="vbBFOpaque", BackColor=WINDOW, BorderColor=GREY),
    ]
    x = 16
    for i, (head, w) in enumerate(GRID_COLS):
        kids.append(lbl("lblHead%d" % i, x, 152, w + 1, 26, " " + head, BorderStyle="vbFixedSingleBorder",
                        BackStyle="vbBFOpaque", BackColor=BTNFACE))
        kids.append(lbl("lblCell%d" % i, x, 177, w + 1, 26, "", BorderStyle="vbFixedSingleBorder",
                        BackStyle="vbBFOpaque", BackColor=WINDOW, ForeColor=WINTEXT, Visible=False))
        x += w
    kids += [
        ctl("CommandButton", "cmdOpen", 16, 424, 90, 30, Caption="Open", Enabled=False, TabIndex=2),
        # ---- record page: header, drawn tabs (Labels), and caption/value Label pairs.
        lbl("lblHeader", 16, 50, 940, 24, "", FontSize=12, FontBold=True, Visible=False),
        ctl("Shape", "shpBody", 16, 111, 940, 440, Visible=False),
    ]
    x = 16
    for i, t in enumerate(TABS):
        w = 140 if t == "Haemodynamics" else 120
        kids.append(lbl("lblTab%d" % i, x, 84, w, 28, t, Alignment="vbCenter", BorderStyle="vbFixedSingleBorder",
                        BackStyle="vbBFOpaque", BackColor=BTNFACE, Visible=False))
        x += w - 1
    for i in range(6):
        kids.append(lbl("lblKey%d" % i, 36, 128 + i * 32, 230, 22, "", ForeColor=GREY, Visible=False))
        kids.append(lbl("lblVal%d" % i, 280, 128 + i * 32, 600, 22, "", Visible=False))
    kids += [
        lbl("lblDocs", 36, 128, 300, 22, "Documents", FontBold=True, Visible=False),
        ctl("ListBox", "lstDocs", 36, 154, 420, 90, Visible=False, IntegralHeight=False),
        lbl("lblDocsHint", 36, 256, 700, 22,
            "Use Actions > Export PDF... to save the catheterisation report.", Visible=False),
        ctl("Timer", "tmrSearch", 960, 4, 27, 27, Interval=500, Enabled=False),
    ]
    return dict(Caption="CardioSys " + EM + " twinBASIC", Width=1000, Height=680,
                StartUpPosition="vbStartUpScreen", _children=kids)


FORMS = [("frmSignIn", "01", sign_in), ("frmSplash", "02", splash), ("frmMain", "03", main_form)]


def form_json(name, ident, build):
    f = copy.deepcopy(DEFAULTS["Form"])
    spec = build()
    f.update({k: v for k, v in spec.items() if k != "_children"})
    f.update({"Name": name, "FormDesignerId": "{%s}" % designer_id(ident), "__lastUpdateMarker": 1})
    f["ScaleWidth"], f["ScaleHeight"] = f["Width"] * 15, f["Height"] * 15
    tab = 0
    for c in spec["_children"]:
        if "TabIndex" in DEFAULTS[c["_className"]] and "TabIndex" not in c:
            c["TabIndex"] = 10 + tab
            tab += 1
    # Top-level menus are built last-to-first too (the other controls keep their order: it is
    # their z-order, and the grid Shape must stay behind the grid Labels).
    kids = spec["_children"]
    slots = [i for i, c in enumerate(kids) if c["_className"] == "Menu"]
    for i, c in zip(slots, reversed([kids[i] for i in slots])):
        kids[i] = c
    f["_children"] = kids
    return json.dumps([f], indent="\t", ensure_ascii=False)


def designer_id(ident):
    return "C4D10515-7B1C-4C5A-9E0A-0000000000" + ident


SETTINGS = {
    "configuration.inherits": "Defaults",
    "project.appTitle": "CardioSys",
    "project.buildPath": "${SourcePath}\\Build\\${ProjectName}_${Architecture}.${FileExtension}",
    "project.buildType": "Standard EXE",
    "project.description": "CardioSys (twinBASIC build) - synthetic test target for winrpa",
    "project.exportPathIsV2": True,
    "project.id": "{C4D10515-7B1C-4C5A-9E0A-000000000000}",
    "project.name": "CardioSysTB",
    "project.optionExplicit": True,
    "project.references": [
        {"id": "{F50B82D0-DCAB-43FE-9631-11959D4A4728}", "isCompilerPackage": True,
         "name": "[COMPILER PACKAGE] twinBASIC - VB Compatibility Package (Forms)", "path32": "", "path64": "",
         "publisher": "TWINBASIC-COMPILER", "symbolId": "VB", "versionMajor": 0, "versionMinor": 0},
        {"id": "{00020430-0000-0000-C000-000000000046}", "lcid": 0, "name": "OLE Automation",
         "path32": "C:\\Windows\\SysWOW64\\stdole2.tlb", "path64": "C:\\Windows\\System32\\stdole2.tlb",
         "symbolId": "stdole", "versionMajor": 2, "versionMinor": 0},
    ],
    "project.settingsVersion": 1,
    "project.startupObject": "Sub Main",
    "project.warnings": {"errors": [], "hints": [], "ignored": [], "info": [], "warnings": []},
    "runtime.useUnicodeStandardLibrary": True,
}


# ---- the container --------------------------------------------------------------------------------

def folder(name, children, kind=0):
    return {"type": 2, "name": name, "c": kind, "children": children}


def file(name, data):
    return {"type": 1, "name": name, "c": 0, "data": data}


def put(e, out, root=False):
    nb = e["name"].encode("utf-8")
    if not root:
        out += struct.pack("<H", e["type"])
    out += struct.pack("<I", len(nb)) + nb + struct.pack("<I", 0) + bytes(8) + bytes([e["c"]])
    if e["type"] == 2:
        out += struct.pack("<I", len(e["children"]))
        for ch in e["children"]:
            put(ch, out)
    else:
        out += struct.pack("<I", len(e["data"])) + e["data"] + struct.pack("<I", 0)


def crlf(code):
    # The IDE counts lines (and sees " _" continuations) only with CRLF line ends.
    return code.replace("\r\n", "\n").replace("\n", "\r\n").encode("utf-8")


def main():
    src = os.path.join(HERE, "src")
    sources = []
    for name, ident, build in FORMS:
        code = open(os.path.join(src, name + ".twin"), encoding="utf-8").read()
        header = '[FormDesignerId("%s")]\n[PredeclaredId]\n' % designer_id(ident)
        sources.append(file(name + ".tbform", form_json(name, ident, build).encode("utf-8")))
        sources.append(file(name + ".twin", crlf(header + code)))
    sources.append(file("CardioSys.twin", crlf(open(os.path.join(src, "CardioSys.twin"), encoding="utf-8").read())))
    root = folder("CardioSysTB", [
        folder("Miscellaneous", [], 6), folder("Packages", [], 7), folder("ImportedTypeLibraries", [], 5),
        folder("Resources", [], 2), folder("Sources", sources, 3),
        {"type": 1, "name": "Settings", "c": 4,
         "data": json.dumps(SETTINGS, indent="\t").encode("utf-8")},
    ])
    out = bytearray(MAGIC + struct.pack("<H", 1))
    put(root, out, root=True)
    os.makedirs(os.path.join(HERE, "build"), exist_ok=True)
    path = os.path.join(HERE, "build", "CardioSysTB.twinproj")
    with open(path, "wb") as f:
        f.write(out)
    print("wrote %s (%d bytes)" % (path, len(out)))


if __name__ == "__main__":
    main()
