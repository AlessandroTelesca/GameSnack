import QtQuick

// A small button: an icon, a text and a dimmed note, any of them left out.
Rectangle {
    id: chip

    // What it is, which a design may draw differently: "button", "icon", "chip"
    // (a category), "segment" (one of a choice) or "tab".
    property string role: "button"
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
    readonly property color labelColor: Theme.style.chipInk(role, marked, filled)

    signal touched
    signal activated
    signal wheeled(delta: real)

    function flash(): void {
        decor.flash();
    }

    // Also the width of a chip with these, for those who place it beforehand.
    implicitWidth: Math.max(implicitHeight, Math.ceil(row.implicitWidth
        + (role === "tab" ? Theme.style.tabPadding(textSize) : Theme.style.chipPadding(textSize))))
    implicitHeight: Theme.style.chipHeight(textSize)
    radius: Theme.style.radius(role, height, textSize)
    color: Theme.style.chipFill(role, marked, filled, pointer.containsMouse)
    border.width: Theme.style.chipEdgeWidth(role, marked, textSize)
    border.color: Theme.style.chipEdge(role, marked)

    Decor {
        id: decor
        radius: chip.radius
        ink: chip.labelColor
        hovered: pointer.containsMouse
        pressed: pointer.pressed
        focused: chip.filled
        // The current category or section, and "i" while its panel is open.
        marked: chip.marked && (chip.role === "chip" || chip.role === "tab" || chip.role === "icon")
    }

    // Under the current tab.
    Rectangle {
        visible: Theme.style.tabLine && chip.role === "tab" && chip.marked
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        width: Math.max(0, parent.width - chip.textSize)
        height: Math.max(2, Math.round(chip.textSize * 0.2))
        radius: height / 2
        color: Theme.accent
    }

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
            // Cut short in a chip narrower than its text. A tab never is, and
            // may have too little around it for that to be told from its width,
            // which follows from this one.
            width: chip.role === "tab" ? implicitWidth : Math.min(implicitWidth, Math.max(0, chip.width - chip.textSize))
            text: chip.text
            textFormat: Text.PlainText
            color: chip.labelColor
            font.family: Theme.font
            font.pixelSize: chip.textSize
            font.weight: Theme.strong
            elide: Text.ElideRight
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: text !== ""
            text: chip.note
            textFormat: Text.PlainText
            color: Theme.style.chipNote(chip.role, chip.marked, chip.filled)
            opacity: Theme.style.soften(0.8)
            font.family: Theme.font
            font.pixelSize: Math.round(chip.textSize * 0.82)
            font.weight: Theme.medium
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
