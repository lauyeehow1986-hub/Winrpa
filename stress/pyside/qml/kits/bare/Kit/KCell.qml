// Bare results cell.
import QtQuick

Rectangle {
    id: c
    property string text: ""
    property bool selected: false
    signal clicked()
    signal doubleClicked()
    width: 150
    height: 32
    color: selected ? "#cfe0f7" : "white"
    border.color: "#d0d6de"
    Text { anchors.fill: parent; anchors.leftMargin: 8; verticalAlignment: Text.AlignVCenter; text: c.text; font.pixelSize: 15; elide: Text.ElideRight }
    MouseArea { anchors.fill: parent; onClicked: c.clicked(); onDoubleClicked: c.doubleClicked() }
    Accessible.role: Accessible.Cell
    Accessible.name: text
    Accessible.ignored: !cis.a11y
    Accessible.onPressAction: clicked()
}
