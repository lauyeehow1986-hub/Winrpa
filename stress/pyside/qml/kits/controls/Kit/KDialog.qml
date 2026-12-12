// The app's message box: a modal Controls Dialog drawn inside the window (no native window).
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Dialog {
    id: dlg
    property string text: ""
    property var buttons: ["OK"]
    property var done: null
    signal answered(string answer)
    title: "CardioSys"
    modal: true
    closePolicy: Popup.NoAutoClose
    anchors.centerIn: Overlay.overlay
    width: Math.max(360, msg.implicitWidth + 48)

    function show(t, b, cb) { text = t; buttons = b; done = cb; open() }
    function answer(a) { close(); var cb = done; done = null; answered(a); if (cb) cb(a) }

    ColumnLayout {
        anchors.fill: parent
        spacing: 16
        Label { id: msg; objectName: "modalText"; text: dlg.text; wrapMode: Text.Wrap; Layout.fillWidth: true }
        RowLayout {
            Layout.alignment: Qt.AlignRight
            Repeater {
                model: dlg.buttons
                Button { text: modelData; onClicked: dlg.answer(modelData) }
            }
        }
    }
}
