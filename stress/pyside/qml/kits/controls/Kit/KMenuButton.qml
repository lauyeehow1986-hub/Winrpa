// An "Actions" menu: a ToolButton that opens a Controls Menu (an in-scene popup).
import QtQuick
import QtQuick.Controls

ToolButton {
    id: btn
    property var items: []          // [{text, enabled}], text "-" for a separator
    signal triggered(string item)
    onClicked: menu.open()
    Menu {
        id: menu
        y: btn.height
        Repeater {
            model: btn.items
            MenuItem {
                text: modelData.text === "-" ? "" : modelData.text
                enabled: modelData.enabled
                visible: modelData.text !== "-"
                height: visible ? implicitHeight : 0
                onTriggered: btn.triggered(modelData.text)
            }
        }
    }
}
