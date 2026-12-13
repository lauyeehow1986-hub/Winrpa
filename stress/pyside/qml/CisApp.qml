// CardioSys in Qt Quick: one window that goes login -> splash -> home <-> record. Message boxes
// are in-scene (KDialog), Save As is QtQuick.Dialogs' FileDialog (the native shell dialog on
// Windows). The widgets come from module Kit: Qt Quick Controls or bare Rectangle+MouseArea,
// chosen by the Python host. All data is synthetic; this is a test target, not medical software.
import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import Kit

Item {
    id: app
    anchors.fill: parent
    property string page: "login"
    readonly property string title: page === "login" ? "CardioSys — Sign in"
                                  : page === "splash" ? "CardioSys — Loading" : cis.title
    readonly property var tabNames: ["Summary", "Procedure", "Haemodynamics", "Medications", "Reports"]
    property var found: null
    property bool rowSelected: false
    property var current: null
    property int shownTab: 0
    property int prevTab: 0
    property string pending: ""
    property string status: "Ready. Enter a procedure number."

    function nm(n) { return cis.names ? n : "" }

    function ask(text, buttons, cb) {
        cis.log("dialog", { text: text, kind: "inscene" })
        dlg.show(text, buttons, function (a) {
            cis.log("dialog_answer", { text: text, answer: a })
            if (cb) cb(a)
        })
    }
    function maybeWarn(next) {
        if (cis.sessionWarningDue()) ask("Session will expire in 5 minutes.", ["OK"], function () { next() })
        else next()
    }

    // ---- login and splash
    function tryLogin() {
        if (cis.login(userField.text.trim(), passField.text)) {
            page = "splash"
            splash.start()
        } else {
            ask("Wrong user ID or password.", ["OK"], function () { passField.clear(); passField.forceActiveFocus() })
        }
    }

    Rectangle {
        visible: app.page === "login"
        anchors.fill: parent
        color: "#eef2f6"
        ColumnLayout {
            anchors.centerIn: parent
            spacing: 8
            KLabel { text: "CardioSys"; font.pixelSize: 24; font.bold: true }
            KLabel { text: "Cardiology Information System (synthetic test build)"; color: "gray" }
            Item { implicitHeight: 8 }
            KLabel { text: "User ID" }
            KField { id: userField; objectName: app.nm("userEdit"); accName: "User ID"; focus: true; onAccepted: app.tryLogin() }
            KLabel { text: "Password" }
            KField { id: passField; objectName: app.nm("passwordEdit"); accName: "Password"; password: true; onAccepted: app.tryLogin() }
            Item { implicitHeight: 4 }
            KButton { text: "Log in"; objectName: app.nm("loginButton"); Layout.alignment: Qt.AlignRight; onClicked: app.tryLogin() }
        }
    }

    Rectangle {
        id: splash
        visible: app.page === "splash"
        anchors.fill: parent
        color: "white"
        property real total: 1
        property real t0: 0
        property real frac: 0
        function start() { total = cis.splashMs(); t0 = Date.now(); frac = 0; tick.start() }
        Timer {
            id: tick; interval: 50; repeat: true
            onTriggered: {
                splash.frac = Math.min(1, (Date.now() - splash.t0) / splash.total)
                if (splash.frac >= 1) { stop(); app.page = "home"; procField.forceActiveFocus() }
            }
        }
        Column {
            anchors.centerIn: parent
            spacing: 10
            KLabel { text: "CardioSys"; font.pixelSize: 24; font.bold: true }
            KLabel { text: "Loading worklists and reference data..." }
            Rectangle { width: 360; height: 14; border.color: "steelblue"
                Rectangle { width: parent.width * splash.frac; height: parent.height; color: "steelblue" } }
        }
    }

    // ---- main: menu row, toolbar, pages, status line
    ColumnLayout {
        visible: app.page === "home" || app.page === "record"
        anchors.fill: parent
        spacing: 0
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 34
            color: "#f4f6f9"
            Row {
                x: 4; anchors.verticalCenter: parent.verticalCenter
                KMenuButton { text: "File"; objectName: app.nm("fileMenu"); items: [{ text: "Exit", enabled: true }]; onTriggered: Qt.quit() }
                KMenuButton {
                    text: "Actions"
                    objectName: app.nm("actionsMenu")
                    items: [{ text: "Print...", enabled: false }, { text: "Export PDF...", enabled: true },
                            { text: "-", enabled: false }, { text: "Sign report", enabled: false }]
                    onTriggered: function (item) { if (item === "Export PDF...") app.tryExport() }
                }
            }
        }
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 38
            color: "#e9edf2"
            KHomeButton { x: 6; anchors.verticalCenter: parent.verticalCenter; objectName: app.nm("homeButton"); onClicked: app.homeClick() }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            ColumnLayout {   // home page
                visible: app.page === "home"
                x: 16; y: 16
                spacing: 10
                KLabel { text: "Procedure search"; font.pixelSize: 18; font.bold: true }
                KLabel { text: "Find a catheterisation procedure by its number, e.g. CP-2026-0001."; color: "gray" }
                RowLayout {
                    spacing: 10
                    KLabel { text: "Procedure no." }
                    KField { id: procField; objectName: app.nm("procEdit"); accName: "Procedure no."; onAccepted: app.startSearch() }
                    KButton { id: searchBtn; text: "Search"; objectName: app.nm("searchButton"); onClicked: app.startSearch() }
                }
                Row {
                    Repeater {
                        model: ["Procedure no.", "MRN", "Patient", "Procedure", "Date", "Cardiologist"]
                        KLabel { width: 150; text: modelData; font.bold: true }
                    }
                }
                Row {
                    objectName: app.nm("resultsTable")
                    height: 34
                    Repeater {
                        model: app.found ? [app.found.proc_no, app.found.mrn, app.found.patient_name,
                                            app.found.procedure, app.found.proc_date, app.found.cardiologist] : []
                        KCell {
                            text: modelData
                            selected: app.rowSelected
                            onClicked: app.rowSelected = true
                            onDoubleClicked: { app.rowSelected = true; app.openRecord() }
                        }
                    }
                }
                KButton { text: "Open"; objectName: app.nm("openButton"); enabled: app.rowSelected; onClicked: app.openRecord() }
            }

            ColumnLayout {   // record page
                visible: app.page === "record"
                x: 16; y: 16
                width: parent.width - 32
                spacing: 10
                KLabel {
                    objectName: app.nm("recordHeader")
                    font.pixelSize: 17; font.bold: true
                    text: app.current ? app.current.patient_name + "   MRN " + app.current.mrn + "   DOB " + app.current.dob
                                        + "   " + app.current.sex + "   •   " + app.current.proc_no : ""
                }
                KTabBar {
                    id: tabs
                    objectName: app.nm("recordTabs")
                    names: app.tabNames
                    shown: app.shownTab
                    onTabClicked: function (i) { app.tabClicked(i) }
                }
                GridLayout {
                    visible: app.shownTab < 4
                    columns: 2
                    columnSpacing: 24
                    rowSpacing: 6
                    Repeater {
                        model: app.current && app.shownTab < 4 ? app.fieldsFor(app.shownTab) : []
                        KLabel { text: modelData; color: index % 2 === 0 ? "dimgray" : "black" }
                    }
                }
                ColumnLayout {
                    visible: app.shownTab === 4
                    spacing: 8
                    KLabel { text: "Documents"; font.pixelSize: 16; font.bold: true }
                    KList {
                        objectName: app.nm("documentsList")
                        items: app.current && app.shownTab === 4
                               ? [app.current.proc_no + "_cath_report.pdf  (" + (app.current.signed === "Y" ? "signed" : "draft") + ")",
                                  "Consent form (scanned)", "Discharge letter (pending)"] : []
                    }
                    KLabel { text: "Use Actions › Export PDF... to save the catheterisation report."; color: "gray" }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 28
            color: "#e9edf2"
            KLabel { x: 8; anchors.verticalCenter: parent.verticalCenter; objectName: app.nm("statusLabel"); text: app.status }
        }
    }

    KDialog { id: dlg; objectName: app.nm("messageBox") }

    FileDialog {
        id: saveDlg
        property string proc: ""
        title: "Save report as"
        fileMode: FileDialog.SaveFile
        nameFilters: ["PDF document (*.pdf)"]
        defaultSuffix: "pdf"
        onAccepted: {
            var p = cis.save(proc, selectedFile.toString())
            if (p) app.status = "Saved " + p
            else app.ask("Could not write the report.", ["OK"])
        }
        onRejected: cis.log("save_cancel", { proc_no: proc })
    }

    Timer { id: searchTimer; onTriggered: app.finishSearch() }

    // ---- workflow
    function startSearch() {
        var q = procField.text.trim()
        if (!q) return
        pending = q
        cis.log("search", { proc_no: q })
        found = null
        rowSelected = false
        searchBtn.enabled = false
        status = "Searching..."
        searchTimer.interval = cis.delay(300, 1200)
        searchTimer.start()
    }
    function finishSearch() {
        searchBtn.enabled = true
        var r = cis.find(pending)
        if (!r.proc_no) {
            status = "No match."
            ask("No procedure found for " + pending + ".", ["OK"], function () { procField.forceActiveFocus() })
            return
        }
        found = r
        status = "1 procedure found. Select it, then Open."
    }
    function openRecord() {
        if (!rowSelected || !found) return
        current = found
        cis.log("open", { proc_no: current.proc_no })
        shownTab = 0
        prevTab = 0
        page = "record"
        status = "Record open: " + current.proc_no
    }
    function fieldsFor(t) {
        var r = current, mf = r.missing_field
        if (t === 0) return ["Patient", r.patient_name, "MRN", r.mrn, "Date of birth", r.dob, "Sex", r.sex,
                             "Report", r.signed === "Y" ? "Signed" : "Unsigned draft"]
        if (t === 1) return ["Procedure", r.procedure, "Date", r.proc_date, "Cardiologist", r.cardiologist,
                             "Access site", mf === "Access site" ? "—" : "Right radial"]
        if (t === 2) return ["LVEF (%)", r.lvef, "Aortic pressure (mmHg)", r.ao_pressure, "LVEDP (mmHg)", r.lv_edp,
                             "Cardiac output (L/min)", r.cardiac_output,
                             "Fluoroscopy time", mf === "Fluoroscopy time" ? "—" : "8.4 min",
                             "Contrast volume", mf === "Contrast volume" ? "—" : "120 mL"]
        var out = []
        r.medications.split(";").forEach(function (m) { out.push("Medication", m.trim()) })
        return out
    }
    function tabClicked(t) {
        if (!current || t === shownTab) return
        if (t === 4 && prevTab === 3 && current.missing_field) {
            // Hold the tab change until the user answers.
            ask("Record not filled: " + current.missing_field + " is missing. Continue anyway?", ["Yes", "No"],
                function (a) { if (a === "Yes" && app.current) app.enterTab(t) })
            return
        }
        enterTab(t)
    }
    function enterTab(t) {
        shownTab = t
        prevTab = t
        var p = current.proc_no
        maybeWarn(function () { cis.log("tab", { proc_no: p, tab: app.tabNames[t] }) })
    }
    function tryExport() {
        if (!current || page !== "record" || shownTab !== 4) { status = "Open a record's Reports tab to export."; return }
        var r = current
        var go = function () {
            maybeWarn(function () {
                saveDlg.proc = r.proc_no
                saveDlg.currentFolder = cis.docsUrl()
                saveDlg.selectedFile = cis.saveUrl(r.proc_no)
                saveDlg.open()
            })
        }
        if (r.signed !== "Y") ask("Unsigned report. Export a draft copy?", ["Yes", "No"], function (a) { if (a === "Yes") go() })
        else go()
    }
    function homeClick() {
        if (!current || dlg.visible) return
        cis.log("home", {})
        current = null
        found = null
        rowSelected = false
        procField.clear()
        page = "home"
        status = "Ready. Enter a procedure number."
        procField.forceActiveFocus()
    }
}
