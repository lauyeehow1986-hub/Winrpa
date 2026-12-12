// Bare "Actions" menu: a button and a popup Rectangle re-parented to the window so it draws on top.
import QtQuick

Rectangle {
    id: btn
    property string text: ""
    property var items: []
    signal triggered(string item)
    implicitWidth: label.implicitWidth + 24
    implicitHeight: 32
    color: ma.containsMouse || pop.visible ? "#dde3ec" : "transparent"
    Text { id: label; anchors.centerIn: parent; text: btn.text; font.pixelSize: 15 }
    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; onClicked: btn.openMenu() }
    Accessible.role: Accessible.ButtonMenu
    Accessible.name: text
    Accessible.ignored: !cis.a11y
    Accessible.onPressAction: openMenu()

    function openMenu() {
        var root = btn.Window.window.contentItem
        catcher.parent = root
        pop.parent = root
        var p = btn.mapToItem(root, 0, btn.height)
        pop.x = p.x; pop.y = p.y
        catcher.visible = true
        pop.visible = true
    }
    function closeMenu() { pop.visible = false; catcher.visible = false }

    MouseArea { id: catcher; visible: false; anchors.fill: parent; z: 999; onClicked: btn.closeMenu() }
    Rectangle {
        id: pop
        visible: false
        z: 1000
        width: 200
        height: col.implicitHeight + 8
        color: "white"
        border.color: "#8a96a8"
        Column {
            id: col
            x: 4; y: 4
            Repeater {
                model: btn.items
                Rectangle {
                    width: 192
                    height: modelData.text === "-" ? 9 : 30
                    color: im.containsMouse && modelData.enabled ? "#cfe0f7" : "white"
                    Rectangle { visible: modelData.text === "-"; anchors.centerIn: parent; width: parent.width - 8; height: 1; color: "#c0c6cf" }
                    Text {
                        visible: modelData.text !== "-"
                        anchors.verticalCenter: parent.verticalCenter; x: 10
                        text: modelData.text; font.pixelSize: 15
                        color: modelData.enabled ? "#111111" : "#9a9a9a"
                    }
                    MouseArea {
                        id: im; anchors.fill: parent; hoverEnabled: true
                        enabled: modelData.enabled && modelData.text !== "-"
                        onClicked: { btn.closeMenu(); btn.triggered(modelData.text) }
                    }
                    Accessible.role: Accessible.MenuItem
                    Accessible.name: modelData.text
                    Accessible.ignored: !cis.a11y || modelData.text === "-"
                    Accessible.onPressAction: if (im.enabled) { btn.closeMenu(); btn.triggered(modelData.text) }
                }
            }
        }
    }
}
