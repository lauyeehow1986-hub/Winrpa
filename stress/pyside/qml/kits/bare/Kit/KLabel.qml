// Bare label. A plain Qt Quick Text is not in the UIA tree unless it carries an Accessible
// attachment, so the a11y build gives it one and the fully bare build leaves it out.
import QtQuick

Text {
    font.pixelSize: 15
    Accessible.role: Accessible.StaticText
    Accessible.name: text
    Accessible.ignored: !cis.a11y
}
