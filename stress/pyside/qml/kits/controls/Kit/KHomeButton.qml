// Icon-only tool button (a house drawn on a Canvas): no text, so no UIA name unless given one.
import QtQuick
import QtQuick.Controls

ToolButton {
    property string accName: "Home"
    Accessible.name: cis.a11y ? accName : ""
    ToolTip.visible: hovered
    ToolTip.text: "Home"
    contentItem: Canvas {
        implicitWidth: 20; implicitHeight: 20
        onPaint: {
            var c = getContext("2d"); c.strokeStyle = "#483d8b"; c.lineWidth = 2; c.beginPath()
            c.moveTo(2, 10); c.lineTo(10, 2); c.lineTo(18, 10); c.moveTo(4, 9); c.lineTo(4, 18)
            c.lineTo(16, 18); c.lineTo(16, 9); c.stroke()
        }
    }
}
