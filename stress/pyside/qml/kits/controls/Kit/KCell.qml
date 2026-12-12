// One results cell: an ItemDelegate, a UIA ListItem named by its text.
import QtQuick
import QtQuick.Controls

ItemDelegate {
    property bool selected: false
    highlighted: selected
    width: 150
}
