// Bare message box: a dimmed overlay and a box, re-parented to the window's content item.
import QtQuick

Item {
    id: dlg
    property string text: ""
    property var buttons: ["OK"]
    property var done: null
    signal answered(string answer)
    visible: false

    function show(t, b, cb) {
        text = t; buttons = b; done = cb
        shade.parent = dlg.Window.window.contentItem
        shade.visible = true
        visible = true
    }
    function answer(a) { shade.visible = false; visible = false; var cb = done; done = null; answered(a); if (cb) cb(a) }

    Rectangle {
        id: shade
        visible: false
        anchors.fill: parent
        z: 2000
        color: "#66000000"
        MouseArea { anchors.fill: parent; hoverEnabled: true }
        Rectangle {
            id: box
            objectName: "modal"
            anchors.centerIn: parent
            width: Math.max(380, msg.implicitWidth + 48)
            height: msg.implicitHeight + 120
            color: "white"
            border.color: "#4a5568"
            Accessible.role: Accessible.Dialog
            Accessible.name: "CardioSys"
            Accessible.ignored: !cis.a11y
            Rectangle { width: parent.width; height: 34; color: "#2f4a6d"
                Text { x: 12; anchors.verticalCenter: parent.verticalCenter; text: "CardioSys"; color: "white"; font.pixelSize: 15; font.bold: true } }
            Text { id: msg; objectName: "modalText"; x: 24; y: 50; width: Math.min(implicitWidth, 560); text: dlg.text; font.pixelSize: 15; wrapMode: Text.Wrap
                Accessible.role: Accessible.StaticText; Accessible.name: dlg.text; Accessible.ignored: !cis.a11y }
            Row {
                anchors.right: parent.right; anchors.bottom: parent.bottom; anchors.margins: 14; spacing: 10
                Repeater { model: dlg.buttons; KButton { text: modelData; onClicked: dlg.answer(modelData) } }
            }
        }
    }
}
