"""CardioSys — PySide6 Qt WebEngine build of the synthetic cardiology-information-system target.

A QMainWindow around a QWebEngineView that loads the very page the Electron and WebView2 builds
load (../electron/renderer). The page talks to the host through window.cis, here a shim over
QWebChannel, so the three builds differ only in what hosts the page: a third way of embedding
Chromium, with Qt's process model (python.exe plus QtWebEngineProcess.exe children) and Qt's
accessibility bridge in front of Chromium's. Message boxes are QMessageBox, Save As is the
native QFileDialog.
  --cdp-port N   set QTWEBENGINE_REMOTE_DEBUGGING so the page can be driven over CDP
Events go to %TEMP%\\cardiosys\\pysideweb-events.jsonl. All data is synthetic; this is a test
target, not medical software.
"""

import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from cis_data import Opt, Store, documents_dir, log_event, parse_args, write_pdf  # noqa: E402

PAGE = os.path.normpath(os.path.join(HERE, "..", "electron", "renderer", "index.html"))
CAPTION = "CardioSys"

# window.cis as the Electron preload exposes it (async, Promise-based), over QWebChannel. Calls
# made before the channel is up are queued.
SHIM = r"""
(() => {
  let seq = 0, bridge = null;
  const pending = new Map(), queue = [];
  const send = (id, method, args) => bridge.call(id, method, JSON.stringify(args));
  new QWebChannel(qt.webChannelTransport, (ch) => {
    bridge = ch.objects.bridge;
    bridge.reply.connect((id, json) => {
      const done = pending.get(id);
      if (done) { pending.delete(id); done(JSON.parse(json)); }
    });
    queue.splice(0).forEach((q) => send(q[0], q[1], q[2]));
  });
  const call = (method, ...args) => new Promise((resolve) => {
    const id = ++seq; pending.set(id, resolve);
    if (bridge) send(id, method, args); else queue.push([id, method, args]);
  });
  window.cis = {
    config: () => call('config'), rand: () => call('rand'),
    log: (event, extra) => call('log', event, extra || {}),
    find: (procNo) => call('find', procNo), login: (u, p) => call('login', u, p),
    message: (text, buttons) => call('message', text, buttons || ['OK']),
    save: (procNo) => call('save', procNo),
  };
})();
"""


def main():
    parse_args(sys.argv[1:], "pysideweb")
    port = 0
    if "--cdp-port" in sys.argv:
        i = sys.argv.index("--cdp-port")
        port = int(sys.argv[i + 1]) if i + 1 < len(sys.argv) else 0
    if port:
        os.environ["QTWEBENGINE_REMOTE_DEBUGGING"] = "127.0.0.1:%d" % port

    from PySide6.QtCore import QFile, QIODevice, QObject, Qt, QTimer, QUrl, Signal, Slot
    from PySide6.QtWebChannel import QWebChannel
    from PySide6.QtWebEngineCore import QWebEngineScript
    from PySide6.QtWebEngineWidgets import QWebEngineView
    from PySide6.QtWidgets import QApplication, QFileDialog, QLabel, QMainWindow, QMessageBox

    class Bridge(QObject):
        reply = Signal(int, str)

        def __init__(self, win):
            super().__init__()
            self.win = win

        def send(self, rid, result):
            self.reply.emit(rid, json.dumps(result))

        @Slot(int, str, str)
        def call(self, rid, method, args_json):
            args = json.loads(args_json or "[]")

            def arg(i):
                return args[i] if i < len(args) and isinstance(args[i], str) else ""

            if method == "config":
                return self.send(rid, {"fast": Opt.fast, "chaos": Opt.chaos, "dataOk": bool(Store.procs),
                                       "dataPath": Opt.data, "build": "PySide Web"})
            if method == "rand":
                return self.send(rid, Opt.rng.random())
            if method == "find":
                return self.send(rid, Store.find(arg(0)))
            if method == "log":
                extra = args[1] if len(args) > 1 and isinstance(args[1], dict) else {}
                log_event(arg(0), **{k: v if isinstance(v, str) else json.dumps(v) for k, v in extra.items()})
                return self.send(rid, None)
            # Modal dialogs run after this channel callback returns, not inside it.
            QTimer.singleShot(0, lambda: self.modal(rid, method, args, arg))

        def modal(self, rid, method, args, arg):
            if method == "login":
                if arg(0) == "cardio1" and arg(1) == "Test-1234":  # synthetic test account
                    log_event("login_ok", user=arg(0))
                    self.win.status.setText("Signed in: " + arg(0))
                    return self.send(rid, True)
                log_event("login_fail", user=arg(0))
                self.win.message("Invalid user ID or password.", ["OK"], QMessageBox.Critical)
                return self.send(rid, False)
            if method == "message":
                buttons = args[1] if len(args) > 1 and isinstance(args[1], list) else ["OK"]
                return self.send(rid, self.win.message(arg(0), buttons, QMessageBox.Information))
            if method == "save":
                return self.send(rid, self.win.save(arg(0)))
            self.send(rid, None)

    class Window(QMainWindow):
        def __init__(self):
            super().__init__()
            self.setWindowTitle("CardioSys — Sign in")
            self.resize(1180, 780)
            mb = self.menuBar()
            mb.addMenu("&File").addAction("E&xit", self.close)
            mb.addMenu("&Help").addAction("&About CardioSys", lambda: QMessageBox.about(
                self, "About CardioSys", "CardioSys Qt WebEngine test build. Synthetic data only."))
            self.status = QLabel("Starting…")
            self.statusBar().addWidget(self.status, 1)

            self.view = QWebEngineView(self)
            self.view.setContextMenuPolicy(Qt.NoContextMenu)
            self.view.titleChanged.connect(self.setWindowTitle)
            page = self.view.page()
            self.bridge = Bridge(self)
            self.channel = QWebChannel(page)
            self.channel.registerObject("bridge", self.bridge)
            page.setWebChannel(self.channel)
            f = QFile(":/qtwebchannel/qwebchannel.js")
            if not f.open(QIODevice.ReadOnly):
                raise RuntimeError("qwebchannel.js resource not found")
            lib = bytes(f.readAll()).decode("utf-8")
            f.close()
            script = QWebEngineScript()
            script.setName("cis-shim")
            script.setSourceCode(lib + "\n" + SHIM)
            script.setInjectionPoint(QWebEngineScript.DocumentCreation)
            script.setWorldId(QWebEngineScript.MainWorld)
            script.setRunsOnSubFrames(False)
            page.scripts().insert(script)
            self.setCentralWidget(self.view)
            self.view.load(QUrl.fromLocalFile(PAGE))

        def message(self, text, buttons, icon):
            log_event("dialog", text=text, kind="messagebox")
            std = {"OK": QMessageBox.Ok, "Yes": QMessageBox.Yes, "No": QMessageBox.No, "Cancel": QMessageBox.Cancel}
            flags = QMessageBox.StandardButton(0)
            for b in buttons:
                flags |= std.get(b, QMessageBox.Ok)
            box = QMessageBox(icon, CAPTION, text, flags, self)
            box.setObjectName("messageBox")
            r = QMessageBox.StandardButton(box.exec())
            answer = {QMessageBox.Yes: "Yes", QMessageBox.No: "No", QMessageBox.Ok: "OK"}.get(r, "Cancel")
            log_event("dialog_answer", text=text, answer=answer)
            return answer

        def save(self, proc_no):
            r = Store.find(proc_no)
            if r is None:
                return None
            start = os.path.join(documents_dir(), proc_no + "_cath_report.pdf")
            path, _ = QFileDialog.getSaveFileName(self, "Save report as", start, "PDF files (*.pdf)")
            if not path:
                log_event("save_cancel", proc_no=proc_no)
                return None
            try:
                write_pdf(r, path)
            except OSError:
                self.message("Could not write %s." % os.path.normpath(path), ["OK"], QMessageBox.Critical)
                return None
            self.status.setText("Saved " + os.path.normpath(path))
            return os.path.normpath(path)

    QApplication.setAttribute(Qt.AA_ShareOpenGLContexts)
    app = QApplication(sys.argv)
    app.setApplicationName("CardioSys")
    log_event("start", seed=Opt.seed, chaos="%.3f" % Opt.chaos, build="pyside-web" + ("-cdp" if port else ""),
              pid=os.getpid())
    if not Store.load(Opt.data):
        QMessageBox.critical(None, CAPTION, "Could not load the procedure list (data/procedures.csv).")
        return 1
    if not os.path.exists(PAGE):
        QMessageBox.critical(None, CAPTION, "Cannot find ../electron/renderer next to this build.")
        return 1
    w = Window()
    w.show()
    return app.exec()


if __name__ == "__main__":
    sys.exit(main())
