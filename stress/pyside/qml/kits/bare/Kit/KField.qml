// Bare text box: a TextInput in a Rectangle.
import QtQuick

FocusScope {
    id: f
    property alias text: input.text
    property string accName: ""
    property bool password: false
    signal accepted()
    function clear() { input.text = "" }
    implicitWidth: 220
    implicitHeight: 32
    Rectangle {
        anchors.fill: parent
        color: "white"
        border.color: input.activeFocus ? "#3d6fbf" : "#8a96a8"
        TextInput {
            id: input
            focus: true
            anchors.fill: parent
            anchors.margins: 7
            verticalAlignment: TextInput.AlignVCenter
            font.pixelSize: 15
            clip: true
            echoMode: f.password ? TextInput.Password : TextInput.Normal
            onAccepted: f.accepted()
            Accessible.role: Accessible.EditableText
            Accessible.name: f.accName
            Accessible.ignored: !cis.a11y
        }
    }
}
