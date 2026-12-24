import QtQuick

// A small button: an icon, a text and a dimmed note, any of them left out.
Rectangle {
    id: chip

    property string icon
    property color iconColor: labelColor
    property string text
    property string note
    property int textSize
    // Marked as the current one.
    property bool marked: false
    // Filled with the accent: the current one, with the focus.
    property bool filled: false
    property alias activateOnPress: pointer.activateOnPress
    readonly property color labelColor: filled ? Theme.accentText : marked ? Theme.accent : Theme.text

    signal touched
    signal activated
    signal wheeled(delta: real)

    // Also the width of a chip with these, for those who place it beforehand.
    implicitWidth: Math.max(implicitHeight, Math.ceil(row.implicitWidth + textSize * 1.5))
    implicitHeight: Math.round(textSize * 2.05)
    radius: height / 2
    color: filled ? Theme.accent : pointer.containsMouse ? Theme.chipHover : Theme.chip
    border.width: marked ? Math.max(1, Math.round(textSize * 0.09)) : 1
    border.color: marked ? Theme.accent : Theme.edge

    Row {
        id: row
        anchors.centerIn: parent
        spacing: Math.round(chip.textSize * 0.4)

        Icon {
            anchors.verticalCenter: parent.verticalCenter
            visible: chip.icon !== ""
            name: chip.icon
            color: chip.iconColor
            size: Math.round(chip.textSize * 0.95)
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: text !== ""
            // Cut short in a chip narrower than its text.
            width: Math.min(implicitWidth, Math.max(0, chip.width - chip.textSize))
            text: chip.text
            textFormat: Text.PlainText
            color: chip.labelColor
            font.family: Theme.font
            font.pixelSize: chip.textSize
            font.weight: Font.DemiBold
            elide: Text.ElideRight
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: text !== ""
            text: chip.note
            textFormat: Text.PlainText
            color: chip.filled ? Theme.accentText : Theme.textDim
            opacity: 0.8
            font.family: Theme.font
            font.pixelSize: Math.round(chip.textSize * 0.82)
            font.weight: Font.Medium
        }
    }

    Press {
        id: pointer
        anchors.fill: parent
        onTouched: chip.touched()
        onActivated: chip.activated()
        onWheel: wheel => chip.wheeled(wheel.angleDelta.y || wheel.angleDelta.x)
    }
}
