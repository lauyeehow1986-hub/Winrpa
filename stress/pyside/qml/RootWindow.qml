// A plain QtQuick Window root, not ApplicationWindow.
import QtQuick

Window {
    width: 1000; height: 680
    visible: true
    color: "white"
    title: content.title
    CisApp { id: content }
}
