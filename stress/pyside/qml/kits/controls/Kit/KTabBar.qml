// TabBar of TabButtons (UIA TabItems). The app decides the current tab: a click only asks.
import QtQuick
import QtQuick.Controls

TabBar {
    id: bar
    property var names: []
    property int shown: 0
    signal tabClicked(int index)
    currentIndex: shown
    Repeater {
        model: bar.names
        TabButton {
            text: modelData
            width: implicitWidth + 24
            onClicked: { bar.currentIndex = bar.shown; bar.tabClicked(index) }
        }
    }
    onShownChanged: currentIndex = shown
}
