// TextField: a UIA Edit. Without Accessible.name (and no placeholder) it has no name at all.
import QtQuick
import QtQuick.Controls

TextField {
    property string accName: ""
    property bool password: false
    echoMode: password ? TextInput.Password : TextInput.Normal
    implicitWidth: 220
    Accessible.name: cis.a11y ? accName : ""
}
