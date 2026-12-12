// Bare documents list: Texts in a bordered Rectangle.
import QtQuick

Rectangle {
    id: l
    property var items: []
    implicitWidth: 420
    implicitHeight: 140
    border.color: "#8a96a8"
    Accessible.role: Accessible.List
    Accessible.name: "Documents"
    Accessible.ignored: !cis.a11y
    Column {
        x: 1; y: 1
        Repeater {
            model: l.items
            Rectangle {
                width: l.width - 2; height: 30
                color: index === 0 ? "#cfe0f7" : "white"
                Text { x: 8; anchors.verticalCenter: parent.verticalCenter; text: modelData; font.pixelSize: 15 }
                Accessible.role: Accessible.ListItem
                Accessible.name: modelData
                Accessible.ignored: !cis.a11y
            }
        }
    }
}
