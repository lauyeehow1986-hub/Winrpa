"""CardioSys — PySide6 Qt Widgets build of the synthetic cardiology-information-system test target.

A line-for-line port of ../qt/main.cpp, so the two can be compared: same widgets, objectNames,
menus and dialogs, but the Qt runtime is the one in the PySide6 wheel and the process is
python(w).exe, not a compiled exe. Switches:
  --no-names   no objectNames at all, as in apps built by hand rather than in Designer: UIA then
               has no useful AutomationIds and a script must go by name, control type and place.
  --qt-dialog  Qt's own QFileDialog instead of the native shell dialog.
Events go to %TEMP%\\cardiosys\\pyside-events.jsonl. All data is synthetic; this is a test
target, not medical software.
"""

import os
import sys

from PySide6.QtCore import QElapsedTimer, QEventLoop, QLineF, QMarginsF, Qt, QTimer
from PySide6.QtGui import (QColor, QFont, QIcon, QPageLayout, QPageSize, QPainter, QPdfWriter, QPen,
                           QPixmap, QStandardItem, QStandardItemModel)
from PySide6.QtWidgets import (QAbstractItemView, QApplication, QDialog, QFileDialog, QFormLayout,
                               QHBoxLayout, QLabel, QLineEdit, QListWidget, QMainWindow,
                               QMessageBox, QProgressBar, QPushButton, QStackedWidget, QTableView,
                               QTabWidget, QToolButton, QVBoxLayout, QWidget)

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from cis_data import Opt, Store, documents_dir, log_event, parse_args, report_lines, session_warning_due  # noqa: E402

TITLE = "CardioSys — PySide"
SIGN_IN = "CardioSys — Sign in"
CAPTION = "CardioSys"


def named(w, name):
    if "--no-names" not in Opt.flags:
        w.setObjectName(name)
    return w


def ask(parent, text, buttons, icon):
    log_event("dialog", text=text, kind="messagebox")
    box = QMessageBox(icon, CAPTION, text, buttons, parent)
    named(box, "messageBox")
    r = box.exec()
    answer = {QMessageBox.Yes: "Yes", QMessageBox.No: "No", QMessageBox.Ok: "OK"}.get(QMessageBox.StandardButton(r), "Cancel")
    log_event("dialog_answer", text=text, answer=answer)
    return answer


def maybe_session_warning(parent):
    if session_warning_due():
        ask(parent, "Session will expire in 5 minutes.", QMessageBox.Ok, QMessageBox.Information)


def write_pdf(r, path):
    """The report through QPdfWriter, as a Qt app would write it (the other builds hand-write it)."""
    tmp = path + ".part"
    pw = QPdfWriter(tmp)
    pw.setTitle("CardioSys report " + r["proc_no"])
    pw.setPageSize(QPageSize(QPageSize.A4))
    pw.setPageMargins(QMarginsF(18, 18, 18, 18), QPageLayout.Millimeter)
    pw.setResolution(300)
    p = QPainter()
    if not p.begin(pw):
        raise OSError("cannot write " + path)
    p.setFont(QFont("Helvetica", 11))
    step = p.fontMetrics().height() * 1.4
    for i, line in enumerate(report_lines(r)):
        p.drawText(0, int((i + 1) * step), line)
    p.end()
    del pw
    os.replace(tmp, path)
    size = os.path.getsize(path)
    log_event("saved", proc_no=r["proc_no"], path=os.path.normpath(path), bytes=size)
    return size


def line_icon(lines):
    pm = QPixmap(20, 20)
    pm.fill(Qt.transparent)
    p = QPainter(pm)
    p.setRenderHint(QPainter.Antialiasing)
    p.setPen(QPen(QColor(0x48, 0x3D, 0x8B), 2))
    p.drawLines([QLineF(*l) for l in lines])
    p.end()
    return QIcon(pm)


class LoginDialog(QDialog):
    def __init__(self):
        super().__init__()
        named(self, "LoginDialog")
        self.setWindowTitle(SIGN_IN)
        self.setWindowFlag(Qt.WindowContextHelpButtonHint, False)
        title = QLabel("CardioSys")
        title.setStyleSheet("font-size: 20px; font-weight: 600;")
        sub = QLabel("Cardiology Information System (synthetic test build)")
        sub.setStyleSheet("color: gray;")
        self.user = named(QLineEdit(), "userEdit")
        self.pw = named(QLineEdit(), "passwordEdit")
        self.pw.setEchoMode(QLineEdit.Password)
        self.user.setMinimumWidth(220)
        login = named(QPushButton("Log in"), "loginButton")
        login.setDefault(True)
        login.clicked.connect(self.try_login)
        # Labels without setBuddy(): the edits get no accessible name.
        lay = QVBoxLayout(self)
        lay.setContentsMargins(24, 24, 24, 24)
        for w in (title, sub):
            lay.addWidget(w)
        lay.addSpacing(12)
        lay.addWidget(QLabel("User ID"))
        lay.addWidget(self.user)
        lay.addWidget(QLabel("Password"))
        lay.addWidget(self.pw)
        lay.addSpacing(8)
        lay.addWidget(login, 0, Qt.AlignRight)
        self.setFixedSize(self.sizeHint())
        self.user.setFocus()

    def try_login(self):
        u = self.user.text().strip()
        if u == "cardio1" and self.pw.text() == "Test-1234":  # synthetic test account
            log_event("login_ok", user=u)
            self.accept()
        else:
            log_event("login_fail", user=u)
            ask(self, "Wrong user ID or password.", QMessageBox.Ok, QMessageBox.Critical)
            self.pw.clear()
            self.pw.setFocus()


def run_splash():
    w = QWidget(None, Qt.SplashScreen | Qt.FramelessWindowHint)
    w.setObjectName("SplashWindow")
    w.setWindowTitle("CardioSys — Loading")
    w.setStyleSheet("QWidget#SplashWindow { border: 2px solid steelblue; background: white; }")
    title = QLabel("CardioSys")
    title.setStyleSheet("font-size: 20px; font-weight: 600;")
    bar = QProgressBar()
    bar.setRange(0, 100)
    lay = QVBoxLayout(w)
    lay.setContentsMargins(28, 28, 28, 28)
    lay.addWidget(title)
    lay.addWidget(QLabel("Loading worklists and reference data..."))
    lay.addWidget(bar)
    w.resize(420, 160)
    w.show()
    total = 300 if Opt.fast else 2000 + Opt.rng.random() * 4000
    sw = QElapsedTimer()
    sw.start()
    loop = QEventLoop()
    t = QTimer()

    def tick():
        bar.setValue(int(min(100, sw.elapsed() * 100.0 / total)))
        if sw.elapsed() >= total:
            loop.quit()

    t.timeout.connect(tick)
    t.start(50)
    loop.exec()
    t.stop()
    w.close()


class MainWindow(QMainWindow):
    MEDS, REPORTS = 3, 4
    TABS = ["Summary", "Procedure", "Haemodynamics", "Medications", "Reports"]

    def __init__(self):
        super().__init__()
        named(self, "MainWindow")
        self.setWindowTitle(TITLE)
        self.resize(1000, 680)
        self.found = None
        self.current = None
        self.prev_tab = 0
        self.reverting = False
        self.pending = ""

        # ---- menu: Export PDF lives only here, inside the Actions popup
        mb = self.menuBar()
        file = named(mb.addMenu("&File"), "fileMenu")
        file.addAction("E&xit", self.close)
        actions = named(mb.addMenu("&Actions"), "actionsMenu")
        actions.addAction("Print...").setEnabled(False)
        actions.addAction("Export PDF...", self.try_export)
        actions.addSeparator()
        actions.addAction("Sign report").setEnabled(False)

        # ---- toolbar: icon-only buttons, tooltips only
        bar = named(self.addToolBar("Main"), "mainToolBar")
        bar.setMovable(False)
        home = named(QToolButton(), "homeButton")
        home.setIcon(line_icon([(2, 10, 10, 2), (10, 2, 18, 10), (4, 9, 4, 18), (4, 18, 16, 18), (16, 18, 16, 9)]))
        home.setToolTip("Home")
        home.setAutoRaise(True)
        home.clicked.connect(self.home_click)
        bar.addWidget(home)
        refresh = QToolButton()
        refresh.setIcon(line_icon([(3, 10, 3, 5), (3, 10, 8, 10), (3, 10, 10, 17)]))
        refresh.setToolTip("Refresh")
        refresh.setEnabled(False)
        bar.addWidget(refresh)
        bar.addSeparator()
        prn = QToolButton()
        prn.setIcon(line_icon([(4, 2, 13, 2), (13, 2, 16, 5), (16, 5, 16, 18), (16, 18, 4, 18), (4, 18, 4, 2)]))
        prn.setToolTip("Print")
        prn.setEnabled(False)
        bar.addWidget(prn)

        self.status = named(QLabel(), "statusLabel")
        self.statusBar().addWidget(self.status, 1)

        self.stack = named(QStackedWidget(), "pages")
        self.proc_box = QLineEdit()
        self.search_btn = QPushButton("Search")
        self.open_btn = QPushButton("Open")
        self.model = QStandardItemModel(self)
        self.grid = QTableView()
        self.tabs = QTabWidget()
        self.header = QLabel()
        self.stack.addWidget(self.build_home())
        self.stack.addWidget(self.build_record())
        self.setCentralWidget(self.stack)

        self.search_timer = QTimer(self)
        self.search_timer.setSingleShot(True)
        self.search_timer.timeout.connect(self.finish_search)
        self.set_status("Ready. Enter a procedure number.")

    def build_home(self):
        page = named(QWidget(), "homePage")
        heading = QLabel("Procedure search")
        heading.setStyleSheet("font-size: 16px; font-weight: 600;")
        hint = QLabel("Find a catheterisation procedure by its number, e.g. CP-2026-0001.")
        hint.setStyleSheet("color: gray;")
        label = QLabel("&Procedure no.")
        label.setBuddy(self.proc_box)  # the search box gets its accessible name from here
        named(self.proc_box, "procEdit")
        self.proc_box.setFixedWidth(200)
        named(self.search_btn, "searchButton")
        self.search_btn.clicked.connect(self.start_search)
        self.proc_box.returnPressed.connect(self.start_search)
        row = QHBoxLayout()
        row.addWidget(label)
        row.addWidget(self.proc_box)
        row.addWidget(self.search_btn)
        row.addStretch()

        self.model.setHorizontalHeaderLabels(["Procedure no.", "MRN", "Patient", "Procedure", "Date", "Cardiologist"])
        named(self.grid, "resultsTable")
        self.grid.setModel(self.model)
        self.grid.setEditTriggers(QAbstractItemView.NoEditTriggers)
        self.grid.setSelectionBehavior(QAbstractItemView.SelectRows)
        self.grid.setSelectionMode(QAbstractItemView.SingleSelection)
        self.grid.verticalHeader().hide()
        self.grid.horizontalHeader().setStretchLastSection(True)
        self.grid.setFixedHeight(300)
        self.grid.selectionModel().selectionChanged.connect(
            lambda *_: self.open_btn.setEnabled(self.grid.selectionModel().hasSelection()))
        self.grid.doubleClicked.connect(self.open_record)
        self.grid.activated.connect(self.open_record)
        named(self.open_btn, "openButton")
        self.open_btn.setEnabled(False)
        self.open_btn.clicked.connect(self.open_record)

        lay = QVBoxLayout(page)
        lay.setContentsMargins(16, 16, 16, 16)
        lay.addWidget(heading)
        lay.addWidget(hint)
        lay.addLayout(row)
        lay.addWidget(self.grid)
        lay.addWidget(self.open_btn, 0, Qt.AlignLeft)
        lay.addStretch()
        return page

    def build_record(self):
        page = named(QWidget(), "recordPage")
        named(self.header, "recordHeader")
        self.header.setStyleSheet("font-size: 15px; font-weight: 600;")
        named(self.tabs, "recordTabs")
        for n in self.TABS:
            w = named(QWidget(), n.lower() + "Tab")
            QVBoxLayout(w)
            self.tabs.addTab(w, n)
        self.tabs.currentChanged.connect(self.tabs_changed)
        lay = QVBoxLayout(page)
        lay.setContentsMargins(16, 16, 16, 16)
        lay.addWidget(self.header)
        lay.addWidget(self.tabs)
        return page

    def set_status(self, s):
        self.status.setText(s)

    def start_search(self):
        q = self.proc_box.text().strip()
        if not q:
            return
        self.pending = q
        log_event("search", proc_no=q)
        self.model.removeRows(0, self.model.rowCount())
        self.open_btn.setEnabled(False)
        self.search_btn.setEnabled(False)
        self.set_status("Searching...")
        self.search_timer.start(50 if Opt.fast else int(300 + Opt.rng.random() * 900))

    def finish_search(self):
        self.search_btn.setEnabled(True)
        r = Store.find(self.pending)
        if r is None:
            self.set_status("No match.")
            ask(self, "No procedure found for %s." % self.pending, QMessageBox.Ok, QMessageBox.Warning)
            self.proc_box.setFocus()
            return
        self.model.appendRow([QStandardItem(r[k]) for k in
                              ("proc_no", "mrn", "patient_name", "procedure", "proc_date", "cardiologist")])
        self.found = r
        self.set_status("1 procedure found. Select it, then Open.")

    def open_record(self, *_):
        if not self.grid.selectionModel().hasSelection() or self.found is None:
            return
        self.current = r = self.found
        log_event("open", proc_no=r["proc_no"])
        self.header.setText("%s   MRN %s   DOB %s   %s   •   %s" %
                            (r["patient_name"], r["mrn"], r["dob"], r["sex"], r["proc_no"]))
        self.select_quietly(0)
        self.prev_tab = 0
        self.show_tab(0)
        self.stack.setCurrentIndex(1)
        self.set_status("Record open: " + r["proc_no"])

    def tabs_changed(self, t):
        if self.reverting or self.current is None:
            return
        frm = self.prev_tab
        if t == self.REPORTS and frm == self.MEDS and self.current["missing_field"]:
            # Hold the tab change until the user answers.
            self.select_quietly(frm)
            text = "Record not filled: %s is missing. Continue anyway?" % self.current["missing_field"]

            def later():
                if ask(self, text, QMessageBox.Yes | QMessageBox.No, QMessageBox.Warning) == "Yes" and self.current:
                    self.enter_tab(t)

            QTimer.singleShot(0, later)
            return
        self.enter_tab(t)

    def select_quietly(self, i):
        self.reverting = True
        self.tabs.setCurrentIndex(i)
        self.reverting = False

    def enter_tab(self, t):
        self.select_quietly(t)
        maybe_session_warning(self)
        self.prev_tab = t
        log_event("tab", proc_no=self.current["proc_no"], tab=self.TABS[t])
        self.show_tab(t)

    def show_tab(self, t):
        r = self.current
        host = self.tabs.widget(t)
        old = host.findChild(QWidget, "content", Qt.FindDirectChildrenOnly)
        if old is not None:
            old.setParent(None)
            old.deleteLater()
        content = QWidget()
        content.setObjectName("content")  # internal lookup only, kept in both variants
        outer = QVBoxLayout(content)
        outer.setContentsMargins(0, 0, 0, 0)
        host.layout().addWidget(content)
        form = QFormLayout()
        form.setHorizontalSpacing(24)

        def line(k, v):
            key = QLabel(k)
            key.setStyleSheet("color: dimgray;")
            form.addRow(key, QLabel(v if v else "—"))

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
            docs = QLabel("Documents")
            docs.setStyleSheet("font-size: 14px; font-weight: 600;")
            outer.addWidget(docs)
            lst = named(QListWidget(), "documentsList")
            lst.setFixedHeight(140)
            lst.addItem("%s_cath_report.pdf  (%s)" % (r["proc_no"], "signed" if r["signed"] == "Y" else "draft"))
            lst.addItem("Consent form (scanned)")
            lst.addItem("Discharge letter (pending)")
            lst.setCurrentRow(0)
            outer.addWidget(lst)
            hint = QLabel("Use Actions › Export PDF... to save the catheterisation report.")
            hint.setStyleSheet("color: gray;")
            outer.addWidget(hint)
        if form.rowCount():
            outer.addLayout(form)
        outer.addStretch()

    def try_export(self):
        if self.current is None or self.stack.currentIndex() != 1 or self.tabs.currentIndex() != self.REPORTS:
            self.set_status("Open a record's Reports tab to export.")
            return
        r = self.current
        if r["signed"] != "Y" and ask(self, "Unsigned report. Export a draft copy?",
                                      QMessageBox.Yes | QMessageBox.No, QMessageBox.Question) != "Yes":
            return
        maybe_session_warning(self)
        start = os.path.join(documents_dir(), r["proc_no"] + "_cath_report.pdf")
        opts = QFileDialog.Options()
        if "--qt-dialog" in Opt.flags:
            opts |= QFileDialog.DontUseNativeDialog
        path, _ = QFileDialog.getSaveFileName(self, "Save report as", start, "PDF document (*.pdf)", "", opts)
        if not path:
            log_event("save_cancel", proc_no=r["proc_no"])
            return
        try:
            write_pdf(r, path)
            self.set_status("Saved " + os.path.normpath(path))
        except OSError:
            ask(self, "Could not write %s." % os.path.normpath(path), QMessageBox.Ok, QMessageBox.Critical)

    def home_click(self):
        if self.current is None or QApplication.activeModalWidget() is not None:
            return
        log_event("home")
        self.current = self.found = None
        self.proc_box.clear()
        self.model.removeRows(0, self.model.rowCount())
        self.open_btn.setEnabled(False)
        self.stack.setCurrentIndex(0)
        self.set_status("Ready. Enter a procedure number.")
        self.proc_box.setFocus()


def main():
    app = QApplication(sys.argv)
    app.setApplicationName("CardioSys")
    parse_args(sys.argv[1:], "pyside", ("--no-names", "--qt-dialog"))
    build = "pyside" + ("-nonames" if "--no-names" in Opt.flags else "") + ("-qtdialog" if "--qt-dialog" in Opt.flags else "")
    log_event("start", seed=Opt.seed, chaos="%.3f" % Opt.chaos, build=build, pid=os.getpid())
    if not Store.load(Opt.data):
        QMessageBox.critical(None, CAPTION, "Could not load the procedure list (data/procedures.csv).")
        return 1
    login = LoginDialog()
    if login.exec() != QDialog.Accepted:
        return 0
    del login
    run_splash()
    w = MainWindow()
    w.show()
    w.activateWindow()
    w.raise_()
    w.proc_box.setFocus()
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
