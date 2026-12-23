import QtQuick

// The message after hiding a game, with the way back.
Rectangle {
    id: toast

    property string title
    property int textSize
    property bool activateOnPress
    // The most it may be wide.
    property real room

    readonly property int padding: Math.round(textSize * 0.45)

    signal touched
    signal undone
    signal dismissed

    function report(): var {
        const rect = item => {
            const at = item.mapToItem(null, 0, 0);
            return { x: at.x, y: at.y, w: item.width, h: item.height };
        };
        return { rect: rect(toast), undo: rect(undo), close: rect(cross), text: message.text };
    }

    implicitWidth: Math.min(room, Math.ceil(message.implicitWidth + message.x) + undo.width + cross.width
                                  + 3 * padding)
    implicitHeight: undo.height + 2 * padding
    radius: height / 2
    color: Theme.panel
    border.width: 1
    border.color: Theme.edge

    Press {
        anchors.fill: parent
        hoverEnabled: false
        onTouched: toast.touched()
    }

    Text {
        id: message
        x: 2 * toast.padding + Math.round(toast.textSize * 0.3)
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, undo.x - x - toast.padding)
        text: "Hidden: " + toast.title
        textFormat: Text.PlainText
        color: Theme.text
        font.family: Theme.font
        font.pixelSize: toast.textSize
        elide: Text.ElideRight
    }

    Chip {
        id: undo
        x: cross.x - width - toast.padding
        anchors.verticalCenter: parent.verticalCenter
        textSize: toast.textSize
        text: "Undo"
        marked: true
        activateOnPress: toast.activateOnPress
        onTouched: toast.touched()
        onActivated: toast.undone()
    }

    Chip {
        id: cross
        x: toast.width - width - toast.padding
        anchors.verticalCenter: parent.verticalCenter
        textSize: toast.textSize
        text: "×"
        activateOnPress: toast.activateOnPress
        onTouched: toast.touched()
        onActivated: toast.dismissed()
    }
}
