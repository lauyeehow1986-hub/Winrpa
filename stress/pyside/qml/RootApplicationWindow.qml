import QtQuick
import QtQuick.Controls

ApplicationWindow {
    width: 1000; height: 680
    visible: true
    title: content.title
    CisApp { id: content }
}
