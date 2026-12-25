import QtQuick

// What closes or dismisses something: one sign, which looks and measures the
// same wherever it is.
Item {
    id: button

    property real sign
    property alias activateOnPress: pointer.activateOnPress

    signal touched
    signal activated

    function flash(): void {
        decor.flash();
    }

    Decor {
        id: decor
        radius: Theme.style.radius("icon", height, button.sign * 1.5)
        ink: Theme.text
        hovered: pointer.containsMouse
        pressed: pointer.pressed
    }

    Icon {
        anchors.centerIn: parent
        name: "close"
        size: button.sign
        color: pointer.containsMouse ? Theme.accent : Theme.textDim
    }

    Press {
        id: pointer
        anchors.fill: parent
        onTouched: button.touched()
        onActivated: button.activated()
    }
}
