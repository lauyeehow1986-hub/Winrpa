// Bare button: Rectangle + Text + MouseArea. Seen by UIA only through the Accessible.* lines,
// which the a11y variant turns on (Accessible.ignored hides the item otherwise).
import QtQuick

Rectangle {
    id: b
    property string text: ""
    property string accName: ""
    signal clicked()
    implicitWidth: Math.max(84, label.implicitWidth + 28)
    implicitHeight: 32
    radius: 3
    color: !enabled ? "#e6e6e6" : ma.pressed ? "#c9d6ea" : "#f4f6f9"
    border.color: "#8a96a8"
    Text { id: label; anchors.centerIn: parent; text: b.text; font.pixelSize: 15; color: b.enabled ? "#111111" : "#8c8c8c" }
    MouseArea { id: ma; anchors.fill: parent; onClicked: b.clicked() }
    Accessible.role: Accessible.Button
    Accessible.name: accName !== "" ? accName : text
    Accessible.ignored: !cis.a11y
    Accessible.onPressAction: if (enabled) clicked()
}
