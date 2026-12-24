import QtQuick

// What closes or dismisses something: one sign, which looks and measures the
// same wherever it is.
Item {
    id: button

    property real sign
    property alias activateOnPress: pointer.activateOnPress

    signal touched
    signal activated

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
