// Documents list: a ListView of ItemDelegates (UIA List of ListItems).
import QtQuick
import QtQuick.Controls

ListView {
    property var items: []
    implicitHeight: 140
    implicitWidth: 420
    clip: true
    model: items
    currentIndex: 0
    Accessible.role: Accessible.List
    delegate: ItemDelegate { text: modelData; width: ListView.view.width; highlighted: ListView.isCurrentItem }
}
