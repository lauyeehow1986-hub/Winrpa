// Bare icon-only Home button: a Canvas house in a Rectangle.
import QtQuick

Rectangle {
    id: h
    property string accName: "Home"
    signal clicked()
    implicitWidth: 32; implicitHeight: 32
    color: ma.containsMouse ? "#dde3ec" : "transparent"
    Canvas {
        anchors.centerIn: parent; width: 20; height: 20
        onPaint: {
            var c = getContext("2d"); c.strokeStyle = "#483d8b"; c.lineWidth = 2; c.beginPath()
            c.moveTo(2, 10); c.lineTo(10, 2); c.lineTo(18, 10); c.moveTo(4, 9); c.lineTo(4, 18)
            c.lineTo(16, 18); c.lineTo(16, 9); c.stroke()
        }
    }
    MouseArea { id: ma; anchors.fill: parent; hoverEnabled: true; onClicked: h.clicked() }
    Accessible.role: Accessible.Button
    Accessible.name: accName
    Accessible.ignored: !cis.a11y
    Accessible.onPressAction: clicked()
}
