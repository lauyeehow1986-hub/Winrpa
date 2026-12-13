"""CardioSys — PySide6 Qt Quick (QML) build of the synthetic cardiology-information-system target.

One window that goes login -> splash -> home <-> record (qml/CisApp.qml). Message boxes are drawn
inside the scene; Save As is QtQuick.Dialogs' FileDialog, which is the native shell dialog on
Windows. Switches pick the variant:
  --bare         widgets are bare Rectangle+MouseArea+Text (module Kit from qml/kits/bare)
                 instead of Qt Quick Controls (qml/kits/controls)
  --no-a11y      no Accessible.name on the text boxes and icon button (Controls), or every
                 Accessible.* switched off (bare)
  --no-names     no objectNames, so no AutomationIds
  --window-root  a plain QtQuick Window root instead of ApplicationWindow
Events go to %TEMP%\\cardiosys\\pysideqml-events.jsonl. All data is synthetic; this is a test
target, not medical software.
"""

import os
import sys

from PySide6.QtCore import Property, QObject, QUrl, Slot
from PySide6.QtGui import QGuiApplication
from PySide6.QtQml import QQmlApplicationEngine

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from cis_data import Opt, Store, documents_dir, log_event, parse_args, session_warning_due, write_pdf  # noqa: E402

FLAGS = ("--bare", "--no-a11y", "--no-names", "--window-root")


class Backend(QObject):
    def __init__(self):
        super().__init__()
        self._a11y = "--no-a11y" not in Opt.flags
        self._names = "--no-names" not in Opt.flags

    @Property(str, constant=True)
    def title(self):
        return "CardioSys — PySide QML"

    @Property(bool, constant=True)
    def a11y(self):
        return self._a11y

    @Property(bool, constant=True)
    def names(self):
        return self._names

    @Slot(str, "QVariantMap")
    def log(self, event, extra):
        log_event(event, **{k: v for k, v in (extra or {}).items()})

    @Slot(str, str, result=bool)
    def login(self, user, pw):
        if user == "cardio1" and pw == "Test-1234":  # synthetic test account
            log_event("login_ok", user=user)
            return True
        log_event("login_fail", user=user)
        return False

    @Slot(str, result="QVariantMap")
    def find(self, proc_no):
        return dict(Store.find(proc_no) or {})

    @Slot(int, int, result=int)
    def delay(self, lo, hi):
        return 50 if Opt.fast else int(Opt.rng.uniform(lo, hi))

    @Slot(result=int)
    def splashMs(self):
        return 300 if Opt.fast else int(2000 + Opt.rng.random() * 4000)

    @Slot(result=bool)
    def sessionWarningDue(self):
        return session_warning_due()

    @Slot(result=str)
    def docsUrl(self):
        return QUrl.fromLocalFile(documents_dir()).toString()

    @Slot(str, result=str)
    def saveUrl(self, proc_no):
        return QUrl.fromLocalFile(os.path.join(documents_dir(), proc_no + "_cath_report.pdf")).toString()

    @Slot(str, str, result=str)
    def save(self, proc_no, url):
        r = Store.find(proc_no)
        path = QUrl(url).toLocalFile()
        if r is None or not path:
            return ""
        try:
            write_pdf(r, path)
        except OSError:
            return ""
        return os.path.normpath(path)


def main():
    parse_args(sys.argv[1:], "pysideqml", FLAGS)
    app = QGuiApplication(sys.argv)
    app.setApplicationName("CardioSys")
    build = "pyside-qml" + "".join(f.replace("--", "-") for f in FLAGS if f in Opt.flags)
    log_event("start", seed=Opt.seed, chaos="%.3f" % Opt.chaos, build=build, pid=os.getpid())
    if not Store.load(Opt.data):
        print("Could not load the procedure list (data/procedures.csv).", file=sys.stderr)
        return 1
    backend = Backend()
    engine = QQmlApplicationEngine()
    kit = "bare" if "--bare" in Opt.flags else "controls"
    engine.addImportPath(os.path.join(HERE, "qml", "kits", kit))
    engine.rootContext().setContextProperty("cis", backend)
    root = "RootWindow.qml" if "--window-root" in Opt.flags else "RootApplicationWindow.qml"
    engine.load(QUrl.fromLocalFile(os.path.join(HERE, "qml", root)))
    if not engine.rootObjects():
        return 1
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
