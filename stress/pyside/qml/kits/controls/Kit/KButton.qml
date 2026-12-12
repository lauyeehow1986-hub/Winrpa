// Qt Quick Controls button: UIA Button named by its text, with or without Accessible.name.
import QtQuick
import QtQuick.Controls

Button {
    property string accName: ""
    Accessible.name: cis.a11y && accName !== "" ? accName : text
}
