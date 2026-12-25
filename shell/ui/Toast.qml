import QtQuick

// The message after hiding a game, with the way back; or, with a "reason", that
// a game could not be started.
Rectangle {
    id: toast

    property string title
    // Why the game could not be started, "" for a hidden one.
    property string reason
    readonly property bool failure: reason !== ""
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
    readonly property bool linked: !failure && room >= textSize * 24
    readonly property real linkWidth: linked ? list.width + padding : 0

    function report(): var {
        const rect = item => {
            const at = item.mapToItem(null, 0, 0);
            return { x: at.x, y: at.y, w: item.width, h: item.height };
        };
        return {
            rect: rect(toast), message: rect(message), undo: failure ? null : rect(undo), close: rect(cross),
            sign: cross.sign, list: linked ? rect(list) : null, text: message.text,
            reason: failure ? why.text : null
        };
    }

    implicitWidth: Math.min(room,
        Math.ceil(lines.x + Math.max(message.implicitWidth, failure ? why.implicitWidth : 0)) + textGap
        + (failure ? 0 : undo.width + linkWidth + padding) + cross.width + padding)
    implicitHeight: undo.height + 2 * padding
    radius: Theme.style.radius("pill", height, textSize)
    color: Theme.style.frost ? "transparent" : Theme.panel
    border.width: 1
    border.color: Theme.edge

    Frost {
        radius: toast.radius
        tint: Theme.panel
        solid: true
    }

    Press {
        anchors.fill: parent
        hoverEnabled: false
        onTouched: toast.touched()
    }

    Column {
        id: lines
        x: 2 * toast.padding + Math.round(toast.textSize * 0.3)
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, (toast.failure ? cross.x : undo.x) - x - toast.textGap)

        Text {
            id: message
            width: parent.width
            text: (toast.failure ? "Could not start " : "Hidden: ") + toast.title
            textFormat: Text.PlainText
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: toast.textSize
            font.weight: Theme.regular
            elide: Text.ElideRight
        }

        // A line of its own, so that a long title does not cut it off.
        Text {
            id: why
            visible: toast.failure
            width: parent.width
            text: toast.reason
            textFormat: Text.PlainText
            color: Theme.textDim
            font.family: Theme.font
            font.pixelSize: Math.round(toast.textSize * 0.85)
            font.weight: Theme.regular
            elide: Text.ElideRight
        }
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
        visible: !toast.failure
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
