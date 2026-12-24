import QtQuick

// The message after hiding a game, with the way back.
Rectangle {
    id: toast

    property string title
    property int textSize
    property real closeSize
    property bool activateOnPress
    // The most it may be wide.
    property real room

    readonly property int padding: Math.round(textSize * 0.45)
    // Between the message and the button to undo.
    readonly property int textGap: Math.round(textSize * 0.85)

    signal touched
    signal undone
    signal dismissed
    // The list of all hidden games was asked for.
    signal listed

    // The link to that list, left out where it would crowd out the title.
    readonly property bool linked: room >= textSize * 24
    readonly property real linkWidth: linked ? list.width + padding : 0

    function report(): var {
        const rect = item => {
            const at = item.mapToItem(null, 0, 0);
            return { x: at.x, y: at.y, w: item.width, h: item.height };
        };
        return {
            rect: rect(toast), message: rect(message), undo: rect(undo), close: rect(cross), sign: cross.sign,
            list: linked ? rect(list) : null, text: message.text
        };
    }

    implicitWidth: Math.min(room, Math.ceil(message.implicitWidth + message.x) + textGap + undo.width
                                  + linkWidth + cross.width + 2 * padding)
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
        width: Math.max(0, undo.x - x - toast.textGap)
        text: "Hidden: " + toast.title
        textFormat: Text.PlainText
        color: Theme.text
        font.family: Theme.font
        font.pixelSize: toast.textSize
        elide: Text.ElideRight
    }

    Chip {
        id: list
        visible: toast.linked
        x: cross.x - width - toast.padding
        anchors.verticalCenter: parent.verticalCenter
        textSize: toast.textSize
        text: "All hidden"
        activateOnPress: toast.activateOnPress
        onTouched: toast.touched()
        onActivated: toast.listed()
    }

    Chip {
        id: undo
        x: cross.x - toast.linkWidth - width - toast.padding
        anchors.verticalCenter: parent.verticalCenter
        textSize: toast.textSize
        text: "Undo"
        marked: true
        activateOnPress: toast.activateOnPress
        onTouched: toast.touched()
        onActivated: toast.undone()
    }

    CloseButton {
        id: cross
        x: toast.width - width - toast.padding
        anchors.verticalCenter: parent.verticalCenter
        width: undo.height
        height: undo.height
        sign: toast.closeSize
        activateOnPress: toast.activateOnPress
        onTouched: toast.touched()
        onActivated: toast.dismissed()
    }
}
