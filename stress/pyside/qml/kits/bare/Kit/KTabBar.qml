// Bare tab strip: a Row of Rectangles.
import QtQuick

Row {
    id: bar
    property var names: []
    property int shown: 0
    signal tabClicked(int index)
    spacing: 2
    height: 36
    Repeater {
        model: bar.names
        Rectangle {
            width: t.implicitWidth + 32
            height: 36
            color: index === bar.shown ? "white" : "#dde3ec"
            border.color: "#8a96a8"
            Text { id: t; anchors.centerIn: parent; text: modelData; font.pixelSize: 15; font.bold: index === bar.shown }
            MouseArea { anchors.fill: parent; onClicked: bar.tabClicked(index) }
            Accessible.role: Accessible.PageTab
            Accessible.name: modelData
            Accessible.selected: index === bar.shown
            Accessible.ignored: !cis.a11y
            Accessible.onPressAction: bar.tabClicked(index)
        }
    }
}
