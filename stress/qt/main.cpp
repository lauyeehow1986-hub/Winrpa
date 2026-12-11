// CardioSys — Qt 6 Widgets (C++) build of the synthetic cardiology-information-system test target.
// Same workflow, data and event log as the other builds (see ../DESIGN.md), written the way a
// typical Qt Widgets line-of-business app is, which gives winrpa new problems:
//   - Every message box is a QMessageBox: a window Qt draws itself, not a Win32 #32770 dialog,
//     so nothing that looks for native dialogs sees it.
//   - Save As is QFileDialog. By default Qt shows the native shell dialog (#32770); with
//     --qt-dialog it shows Qt's own file dialog, and its "replace?" prompt is a QMessageBox.
//   - Export PDF is only on the Actions menu, a QMenu popup window.
//   - Home is an icon-only tool button with a tooltip and no text.
//   - Results are in a QTableView backed by a QStandardItemModel.
//   - The login boxes have no buddy labels, so the edits have no names; the search box has one.
//   - Widgets carry objectNames, as Qt Designer forms do; Qt turns them into AutomationIds.
// All data is synthetic. This is a test target, not medical software.

#include <QtWidgets>
#include <random>

namespace {

struct ProcRow {
    QString procNo, mrn, patientName, dob, sex, procedure, procDate, cardiologist,
        lvef, aoPressure, lvEdp, cardiacOutput, medications, missingField, signedFlag;
};

const QString kTitle = QStringLiteral("CardioSys — Qt");
const QString kSignIn = QStringLiteral("CardioSys — Sign in");
const QString kCaption = QStringLiteral("CardioSys");

struct Options {
    double chaos = 0.2;
    quint32 seed = 0;
    bool fast = false;
    bool qtDialog = false;
    QString data;
    std::mt19937 rng;
    double next() { return std::uniform_real_distribution<double>(0.0, 1.0)(rng); }
} opt;

QString findData()
{
    QDir dir(QCoreApplication::applicationDirPath());
    for (int i = 0; i < 6; ++i) {
        for (const QString &rel : {QStringLiteral("data/procedures.csv"), QStringLiteral("stress/data/procedures.csv")}) {
            if (QFileInfo::exists(dir.filePath(rel))) return dir.filePath(rel);
        }
        if (!dir.cdUp()) break;
    }
    return {};
}

void parseArgs(const QStringList &args)
{
    opt.seed = static_cast<quint32>(QDateTime::currentMSecsSinceEpoch() & 0x7FFFFFFF);
    opt.data = findData();
    for (int i = 1; i < args.size(); ++i) {
        const QString &a = args[i];
        if (a == "--chaos" && i + 1 < args.size()) opt.chaos = args[++i].toDouble();
        else if (a == "--seed" && i + 1 < args.size()) opt.seed = args[++i].toUInt();
        else if (a == "--data" && i + 1 < args.size()) opt.data = args[++i];
        else if (a == "--fast") opt.fast = true;
        else if (a == "--qt-dialog") opt.qtDialog = true;
    }
    opt.chaos = qBound(0.0, opt.chaos, 1.0);
    opt.rng.seed(opt.seed);
}

// ---- event log: one JSON object per line in %TEMP%\cardiosys\qt-events.jsonl ----------------

QString esc(const QString &s)
{
    QString out;
    for (QChar c : s) {
        if (c == '"' || c == '\\') { out += '\\'; out += c; }
        else if (c.unicode() < 32) out += QStringLiteral("\\u%1").arg(int(c.unicode()), 4, 16, QChar('0'));
        else out += c;
    }
    return out;
}

void logEvent(const QString &ev, const QStringList &kv = {})
{
    const QString dir = QDir(QDir::tempPath()).filePath("cardiosys");
    QDir().mkpath(dir);
    QString line = QStringLiteral("{\"ts\":\"%1\",\"app\":\"qt\",\"event\":\"%2\"")
                       .arg(QDateTime::currentDateTimeUtc().toString("yyyy-MM-dd'T'HH:mm:ss.zzz'Z'"), esc(ev));
    for (int i = 0; i + 1 < kv.size(); i += 2)
        line += QStringLiteral(",\"%1\":\"%2\"").arg(esc(kv[i]), esc(kv[i + 1]));
    line += "}\n";
    QFile f(QDir(dir).filePath("qt-events.jsonl"));
    if (f.open(QIODevice::Append | QIODevice::WriteOnly)) f.write(line.toUtf8()); // best-effort
}

// ---- data -----------------------------------------------------------------------------------

QList<ProcRow> procs;

bool loadStore(const QString &file)
{
    QFile f(file);
    if (file.isEmpty() || !f.open(QIODevice::ReadOnly | QIODevice::Text)) return false;
    const QStringList lines = QString::fromUtf8(f.readAll()).split('\n');
    if (lines.size() < 2) return false;
    const QStringList head = lines[0].trimmed().split(',');
    for (int n = 1; n < lines.size(); ++n) {
        const QString line = lines[n].trimmed();
        if (line.isEmpty()) continue;
        const QStringList f = line.split(',');
        auto g = [&](const char *name) {
            const int i = head.indexOf(QLatin1String(name));
            return i >= 0 && i < f.size() ? f[i] : QString();
        };
        procs.append({g("proc_no"), g("mrn"), g("patient_name"), g("dob"), g("sex"), g("procedure"),
                      g("proc_date"), g("cardiologist"), g("lvef"), g("ao_pressure"), g("lv_edp"),
                      g("cardiac_output"), g("medications"), g("missing_field"), g("signed")});
    }
    return !procs.isEmpty();
}

const ProcRow *findProc(const QString &procNo)
{
    for (const ProcRow &p : procs)
        if (p.procNo.compare(procNo.trimmed(), Qt::CaseInsensitive) == 0) return &p;
    return nullptr;
}

// One page, Helvetica, ASCII only: the same small valid PDF the other builds write.
QByteArray makePdf(const ProcRow &r)
{
    auto pesc = [](const QString &s) {
        QByteArray out;
        for (QChar c : s) {
            const ushort u = c.unicode();
            if (u < 32 || u > 126) out += '?';
            else if (u == '(' || u == ')' || u == '\\') { out += '\\'; out += char(u); }
            else out += char(u);
        }
        return out;
    };
    QString meds = r.medications;
    meds.replace(';', ", ");
    const QStringList lines = {
        "CardioSys - Cardiac Catheterisation Report",
        "SYNTHETIC TEST DATA - NOT A REAL PATIENT",
        "",
        "Procedure no: " + r.procNo,
        "Patient: " + r.patientName + "   MRN: " + r.mrn + "   DOB: " + r.dob + "   Sex: " + r.sex,
        "Procedure: " + r.procedure + "   Date: " + r.procDate,
        "Cardiologist: " + r.cardiologist,
        "",
        "LVEF: " + r.lvef + "%   Aortic pressure: " + r.aoPressure + " mmHg",
        "LVEDP: " + r.lvEdp + " mmHg   Cardiac output: " + r.cardiacOutput + " L/min",
        "Medications: " + meds,
        "",
        r.signedFlag == "Y" ? "Report status: signed" : "Report status: DRAFT (unsigned)"};
    QByteArray content = "BT /F1 11 Tf 50 790 Td 16 TL\n";
    for (const QString &l : lines) content += "(" + pesc(l) + ") Tj T*\n";
    content += "ET\n";
    const QList<QByteArray> objs = {
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
        "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
        "<< /Length " + QByteArray::number(content.size()) + " >>\nstream\n" + content + "endstream"};
    QByteArray pdf = "%PDF-1.4\n";
    QList<qsizetype> offs;
    for (int i = 0; i < objs.size(); ++i) {
        offs.append(pdf.size());
        pdf += QByteArray::number(i + 1) + " 0 obj\n" + objs[i] + "\nendobj\n";
    }
    const qsizetype xref = pdf.size();
    pdf += "xref\n0 " + QByteArray::number(objs.size() + 1) + "\n0000000000 65535 f \n";
    for (qsizetype o : offs) pdf += QByteArray::number(o).rightJustified(10, '0') + " 00000 n \n";
    pdf += "trailer\n<< /Size " + QByteArray::number(objs.size() + 1) + " /Root 1 0 R >>\nstartxref\n" +
           QByteArray::number(xref) + "\n%%EOF\n";
    return pdf;
}

// ---- dialogs --------------------------------------------------------------------------------

// QMessageBox, logged like the other builds' message boxes.
QString ask(QWidget *parent, const QString &text, QMessageBox::StandardButtons buttons, QMessageBox::Icon icon)
{
    logEvent("dialog", {"text", text, "kind", "messagebox"});
    QMessageBox box(icon, kCaption, text, buttons, parent);
    box.setObjectName("messageBox");
    const int r = box.exec();
    const QString answer = r == QMessageBox::Yes ? "Yes" : r == QMessageBox::No ? "No"
                         : r == QMessageBox::Ok ? "OK" : "Cancel";
    logEvent("dialog_answer", {"text", text, "answer", answer});
    return answer;
}

void maybeSessionWarning(QWidget *parent)
{
    if (opt.chaos > 0 && opt.next() < opt.chaos)
        ask(parent, "Session will expire in 5 minutes.", QMessageBox::Ok, QMessageBox::Information);
}

QIcon lineIcon(const QList<QLineF> &lines)
{
    QPixmap pm(20, 20);
    pm.fill(Qt::transparent);
    QPainter p(&pm);
    p.setRenderHint(QPainter::Antialiasing);
    p.setPen(QPen(QColor(0x48, 0x3d, 0x8b), 2));
    p.drawLines(lines);
    return QIcon(pm);
}

class LoginDialog : public QDialog {
public:
    LoginDialog()
    {
        setObjectName("LoginDialog");
        setWindowTitle(kSignIn);
        setWindowFlag(Qt::WindowContextHelpButtonHint, false);
        auto *title = new QLabel("CardioSys");
        title->setStyleSheet("font-size: 20px; font-weight: 600;");
        auto *sub = new QLabel("Cardiology Information System (synthetic test build)");
        sub->setStyleSheet("color: gray;");
        user_->setObjectName("userEdit");
        pass_->setObjectName("passwordEdit");
        pass_->setEchoMode(QLineEdit::Password);
        user_->setMinimumWidth(220);
        auto *login = new QPushButton("Log in");
        login->setObjectName("loginButton");
        login->setDefault(true);
        connect(login, &QPushButton::clicked, this, &LoginDialog::tryLogin);
        // Labels without setBuddy(): the edits get no accessible name.
        auto *lay = new QVBoxLayout(this);
        lay->setContentsMargins(24, 24, 24, 24);
        lay->addWidget(title);
        lay->addWidget(sub);
        lay->addSpacing(12);
        lay->addWidget(new QLabel("User ID"));
        lay->addWidget(user_);
        lay->addWidget(new QLabel("Password"));
        lay->addWidget(pass_);
        lay->addSpacing(8);
        lay->addWidget(login, 0, Qt::AlignRight);
        setFixedSize(sizeHint());
        user_->setFocus();
    }

private:
    void tryLogin()
    {
        const QString u = user_->text().trimmed();
        if (u == "cardio1" && pass_->text() == "Test-1234") { // synthetic test account
            logEvent("login_ok", {"user", u});
            accept();
        } else {
            logEvent("login_fail", {"user", u});
            ask(this, "Wrong user ID or password.", QMessageBox::Ok, QMessageBox::Critical);
            pass_->clear();
            pass_->setFocus();
        }
    }
    QLineEdit *user_ = new QLineEdit;
    QLineEdit *pass_ = new QLineEdit;
};

void runSplash()
{
    QWidget w(nullptr, Qt::SplashScreen | Qt::FramelessWindowHint);
    w.setObjectName("SplashWindow");
    w.setWindowTitle(QStringLiteral("CardioSys — Loading"));
    w.setStyleSheet("QWidget#SplashWindow { border: 2px solid steelblue; background: white; }");
    auto *title = new QLabel("CardioSys");
    title->setStyleSheet("font-size: 20px; font-weight: 600;");
    auto *bar = new QProgressBar;
    bar->setRange(0, 100);
    auto *lay = new QVBoxLayout(&w);
    lay->setContentsMargins(28, 28, 28, 28);
    lay->addWidget(title);
    lay->addWidget(new QLabel("Loading worklists and reference data..."));
    lay->addWidget(bar);
    w.resize(420, 160);
    w.show();
    const double total = opt.fast ? 300 : 2000 + opt.next() * 4000;
    QElapsedTimer sw;
    sw.start();
    QEventLoop loop;
    QTimer t;
    QObject::connect(&t, &QTimer::timeout, [&] {
        bar->setValue(int(qMin<double>(100, sw.elapsed() * 100.0 / total)));
        if (sw.elapsed() >= total) loop.quit();
    });
    t.start(50);
    loop.exec();
}

class MainWindow : public QMainWindow {
public:
    MainWindow()
    {
        setObjectName("MainWindow");
        setWindowTitle(kTitle);
        resize(1000, 680);

        // ---- menu: Export PDF lives only here, inside the Actions popup
        auto *file = menuBar()->addMenu("&File");
        file->setObjectName("fileMenu");
        file->addAction("E&xit", this, &QWidget::close);
        auto *actions = menuBar()->addMenu("&Actions");
        actions->setObjectName("actionsMenu");
        actions->addAction("Print...")->setEnabled(false);
        actions->addAction("Export PDF...", this, &MainWindow::tryExport);
        actions->addSeparator();
        actions->addAction("Sign report")->setEnabled(false);

        // ---- toolbar: icon-only buttons, tooltips only
        auto *bar = addToolBar("Main");
        bar->setObjectName("mainToolBar");
        bar->setMovable(false);
        auto *home = new QToolButton;
        home->setObjectName("homeButton");
        home->setIcon(lineIcon({{2, 10, 10, 2}, {10, 2, 18, 10}, {4, 9, 4, 18}, {4, 18, 16, 18}, {16, 18, 16, 9}}));
        home->setToolTip("Home");
        home->setAutoRaise(true);
        connect(home, &QToolButton::clicked, this, &MainWindow::homeClick);
        bar->addWidget(home);
        auto *refresh = new QToolButton;
        refresh->setIcon(lineIcon({{3, 10, 3, 5}, {3, 10, 8, 10}, {3, 10, 10, 17}}));
        refresh->setToolTip("Refresh");
        refresh->setEnabled(false);
        bar->addWidget(refresh);
        bar->addSeparator();
        auto *print = new QToolButton;
        print->setIcon(lineIcon({{4, 2, 13, 2}, {13, 2, 16, 5}, {16, 5, 16, 18}, {16, 18, 4, 18}, {4, 18, 4, 2}}));
        print->setToolTip("Print");
        print->setEnabled(false);
        bar->addWidget(print);

        status_->setObjectName("statusLabel");
        statusBar()->addWidget(status_, 1);

        stack_->setObjectName("pages");
        stack_->addWidget(buildHome());
        stack_->addWidget(buildRecord());
        setCentralWidget(stack_);

        connect(&searchTimer_, &QTimer::timeout, this, &MainWindow::finishSearch);
        searchTimer_.setSingleShot(true);
        setStatus("Ready. Enter a procedure number.");
    }

    void focusSearch() { procBox_->setFocus(); }

private:
    static constexpr int kMedsTab = 3, kReportsTab = 4;
    const QStringList tabNames_ = {"Summary", "Procedure", "Haemodynamics", "Medications", "Reports"};

    QWidget *buildHome()
    {
        auto *page = new QWidget;
        page->setObjectName("homePage");
        auto *heading = new QLabel("Procedure search");
        heading->setStyleSheet("font-size: 16px; font-weight: 600;");
        auto *hint = new QLabel("Find a catheterisation procedure by its number, e.g. CP-2026-0001.");
        hint->setStyleSheet("color: gray;");

        auto *label = new QLabel("&Procedure no.");
        label->setBuddy(procBox_); // the search box gets its accessible name from here
        procBox_->setObjectName("procEdit");
        procBox_->setFixedWidth(200);
        searchBtn_->setObjectName("searchButton");
        connect(searchBtn_, &QPushButton::clicked, this, &MainWindow::startSearch);
        connect(procBox_, &QLineEdit::returnPressed, this, &MainWindow::startSearch);
        auto *row = new QHBoxLayout;
        row->addWidget(label);
        row->addWidget(procBox_);
        row->addWidget(searchBtn_);
        row->addStretch();

        model_->setHorizontalHeaderLabels({"Procedure no.", "MRN", "Patient", "Procedure", "Date", "Cardiologist"});
        grid_->setObjectName("resultsTable");
        grid_->setModel(model_);
        grid_->setEditTriggers(QAbstractItemView::NoEditTriggers);
        grid_->setSelectionBehavior(QAbstractItemView::SelectRows);
        grid_->setSelectionMode(QAbstractItemView::SingleSelection);
        grid_->verticalHeader()->hide();
        grid_->horizontalHeader()->setStretchLastSection(true);
        grid_->setFixedHeight(300);
        connect(grid_->selectionModel(), &QItemSelectionModel::selectionChanged, this,
                [this] { openBtn_->setEnabled(grid_->selectionModel()->hasSelection()); });
        connect(grid_, &QTableView::doubleClicked, this, &MainWindow::openRecord);
        connect(grid_, &QTableView::activated, this, &MainWindow::openRecord);
        openBtn_->setObjectName("openButton");
        openBtn_->setEnabled(false);
        connect(openBtn_, &QPushButton::clicked, this, &MainWindow::openRecord);

        auto *lay = new QVBoxLayout(page);
        lay->setContentsMargins(16, 16, 16, 16);
        lay->addWidget(heading);
        lay->addWidget(hint);
        lay->addLayout(row);
        lay->addWidget(grid_);
        lay->addWidget(openBtn_, 0, Qt::AlignLeft);
        lay->addStretch();
        return page;
    }

    QWidget *buildRecord()
    {
        auto *page = new QWidget;
        page->setObjectName("recordPage");
        header_->setObjectName("recordHeader");
        header_->setStyleSheet("font-size: 15px; font-weight: 600;");
        tabs_->setObjectName("recordTabs");
        for (const QString &n : tabNames_) {
            auto *w = new QWidget;
            w->setObjectName(n.toLower() + "Tab");
            new QVBoxLayout(w);
            tabs_->addTab(w, n);
        }
        connect(tabs_, &QTabWidget::currentChanged, this, &MainWindow::tabsChanged);
        auto *lay = new QVBoxLayout(page);
        lay->setContentsMargins(16, 16, 16, 16);
        lay->addWidget(header_);
        lay->addWidget(tabs_);
        return page;
    }

    void setStatus(const QString &s) { status_->setText(s); }

    void startSearch()
    {
        const QString q = procBox_->text().trimmed();
        if (q.isEmpty()) return;
        pendingQuery_ = q;
        logEvent("search", {"proc_no", q});
        model_->removeRows(0, model_->rowCount());
        openBtn_->setEnabled(false);
        searchBtn_->setEnabled(false);
        setStatus("Searching...");
        searchTimer_.start(opt.fast ? 50 : int(300 + opt.next() * 900));
    }

    void finishSearch()
    {
        searchBtn_->setEnabled(true);
        const ProcRow *r = findProc(pendingQuery_);
        if (!r) {
            setStatus("No match.");
            ask(this, "No procedure found for " + pendingQuery_ + ".", QMessageBox::Ok, QMessageBox::Warning);
            procBox_->setFocus();
            return;
        }
        QList<QStandardItem *> items;
        for (const QString &v : {r->procNo, r->mrn, r->patientName, r->procedure, r->procDate, r->cardiologist})
            items.append(new QStandardItem(v));
        model_->appendRow(items);
        found_ = r;
        setStatus("1 procedure found. Select it, then Open.");
    }

    void openRecord()
    {
        if (!grid_->selectionModel()->hasSelection() || !found_) return;
        current_ = found_;
        const ProcRow &r = *current_;
        logEvent("open", {"proc_no", r.procNo});
        header_->setText(QStringLiteral("%1   MRN %2   DOB %3   %4   •   %5").arg(r.patientName, r.mrn, r.dob, r.sex, r.procNo));
        selectQuietly(0);
        prevTab_ = 0;
        showTab(0);
        stack_->setCurrentIndex(1);
        setStatus("Record open: " + r.procNo);
    }

    void tabsChanged(int t)
    {
        if (reverting_ || !current_) return;
        const int from = prevTab_;
        if (t == kReportsTab && from == kMedsTab && !current_->missingField.isEmpty()) {
            // Hold the tab change until the user answers.
            selectQuietly(from);
            const QString text = "Record not filled: " + current_->missingField + " is missing. Continue anyway?";
            QTimer::singleShot(0, this, [this, t, text] {
                if (ask(this, text, QMessageBox::Yes | QMessageBox::No, QMessageBox::Warning) == "Yes" && current_)
                    enterTab(t);
            });
            return;
        }
        enterTab(t);
    }

    void selectQuietly(int i)
    {
        reverting_ = true;
        tabs_->setCurrentIndex(i);
        reverting_ = false;
    }

    void enterTab(int t)
    {
        selectQuietly(t);
        maybeSessionWarning(this);
        prevTab_ = t;
        logEvent("tab", {"proc_no", current_->procNo, "tab", tabNames_[t]});
        showTab(t);
    }

    void showTab(int t)
    {
        const ProcRow &r = *current_;
        QWidget *host = tabs_->widget(t);
        // Replace the tab's contents with a fresh widget.
        delete host->findChild<QWidget *>("content", Qt::FindDirectChildrenOnly);
        auto *content = new QWidget;
        content->setObjectName("content");
        auto *outer = new QVBoxLayout(content);
        outer->setContentsMargins(0, 0, 0, 0);
        host->layout()->addWidget(content);
        auto *form = new QFormLayout;
        form->setHorizontalSpacing(24);
        auto line = [&](const QString &k, const QString &v) {
            auto *key = new QLabel(k);
            key->setStyleSheet("color: dimgray;");
            form->addRow(key, new QLabel(v.isEmpty() ? QStringLiteral("—") : v));
        };
        switch (t) {
        case 0:
            line("Patient", r.patientName); line("MRN", r.mrn); line("Date of birth", r.dob); line("Sex", r.sex);
            line("Report", r.signedFlag == "Y" ? "Signed" : "Unsigned draft");
            break;
        case 1:
            line("Procedure", r.procedure); line("Date", r.procDate); line("Cardiologist", r.cardiologist);
            line("Access site", r.missingField == "Access site" ? "" : "Right radial");
            break;
        case 2:
            line("LVEF (%)", r.lvef); line("Aortic pressure (mmHg)", r.aoPressure); line("LVEDP (mmHg)", r.lvEdp);
            line("Cardiac output (L/min)", r.cardiacOutput);
            line("Fluoroscopy time", r.missingField == "Fluoroscopy time" ? "" : "8.4 min");
            line("Contrast volume", r.missingField == "Contrast volume" ? "" : "120 mL");
            break;
        case 3:
            for (const QString &m : r.medications.split(';')) line("Medication", m.trimmed());
            break;
        default: {
            auto *docs = new QLabel("Documents");
            docs->setStyleSheet("font-size: 14px; font-weight: 600;");
            outer->addWidget(docs);
            auto *list = new QListWidget;
            list->setObjectName("documentsList");
            list->setFixedHeight(140);
            list->addItem(r.procNo + "_cath_report.pdf  (" + (r.signedFlag == "Y" ? "signed" : "draft") + ")");
            list->addItem("Consent form (scanned)");
            list->addItem("Discharge letter (pending)");
            list->setCurrentRow(0);
            outer->addWidget(list);
            auto *hint = new QLabel(QStringLiteral("Use Actions › Export PDF... to save the catheterisation report."));
            hint->setStyleSheet("color: gray;");
            outer->addWidget(hint);
            break;
        }
        }
        if (form->rowCount()) outer->addLayout(form);
        else delete form;
        outer->addStretch();
    }

    void tryExport()
    {
        if (!current_ || stack_->currentIndex() != 1 || tabs_->currentIndex() != kReportsTab) {
            setStatus("Open a record's Reports tab to export.");
            return;
        }
        const ProcRow r = *current_;
        if (r.signedFlag != "Y" &&
            ask(this, "Unsigned report. Export a draft copy?", QMessageBox::Yes | QMessageBox::No, QMessageBox::Question) != "Yes")
            return;
        maybeSessionWarning(this);
        const QString start = QDir(QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation))
                                  .filePath(r.procNo + "_cath_report.pdf");
        QFileDialog::Options o;
        if (opt.qtDialog) o |= QFileDialog::DontUseNativeDialog;
        const QString path = QFileDialog::getSaveFileName(this, "Save report as", start, "PDF document (*.pdf)", nullptr, o);
        if (path.isEmpty()) {
            logEvent("save_cancel", {"proc_no", r.procNo});
            return;
        }
        const QByteArray pdf = makePdf(r);
        QSaveFile f(path);
        if (f.open(QIODevice::WriteOnly) && f.write(pdf) == pdf.size() && f.commit()) {
            const QString native = QDir::toNativeSeparators(path);
            logEvent("saved", {"proc_no", r.procNo, "path", native, "bytes", QString::number(pdf.size())});
            setStatus("Saved " + native);
        } else {
            ask(this, "Could not write " + QDir::toNativeSeparators(path) + ".", QMessageBox::Ok, QMessageBox::Critical);
        }
    }

    void homeClick()
    {
        if (!current_ || QApplication::activeModalWidget()) return;
        logEvent("home");
        current_ = nullptr;
        found_ = nullptr;
        procBox_->clear();
        model_->removeRows(0, model_->rowCount());
        openBtn_->setEnabled(false);
        stack_->setCurrentIndex(0);
        setStatus("Ready. Enter a procedure number.");
        procBox_->setFocus();
    }

    QStackedWidget *stack_ = new QStackedWidget;
    QLineEdit *procBox_ = new QLineEdit;
    QPushButton *searchBtn_ = new QPushButton("Search");
    QPushButton *openBtn_ = new QPushButton("Open");
    QStandardItemModel *model_ = new QStandardItemModel(this);
    QTableView *grid_ = new QTableView;
    QTabWidget *tabs_ = new QTabWidget;
    QLabel *status_ = new QLabel;
    QLabel *header_ = new QLabel;
    QTimer searchTimer_;
    QString pendingQuery_;
    const ProcRow *found_ = nullptr;
    const ProcRow *current_ = nullptr;
    int prevTab_ = 0;
    bool reverting_ = false;
};

} // namespace

int main(int argc, char *argv[])
{
    QApplication app(argc, argv);
    QApplication::setApplicationName("CardioSys");
    parseArgs(QCoreApplication::arguments());
    logEvent("start", {"seed", QString::number(opt.seed), "chaos", QString::number(opt.chaos, 'f', 3),
                       "build", opt.qtDialog ? "qt-qtdialog" : "qt",
                       "pid", QString::number(QCoreApplication::applicationPid())});
    if (!loadStore(opt.data)) {
        QMessageBox::critical(nullptr, kCaption, "Could not load the procedure list (data/procedures.csv).");
        return 1;
    }
    {
        LoginDialog login;
        if (login.exec() != QDialog::Accepted) return 0;
    }
    runSplash();
    MainWindow w;
    w.show();
    w.activateWindow();
    w.raise();
    w.focusSearch();
    return app.exec();
}
