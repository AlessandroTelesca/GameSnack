import QtQuick

// What a design lays over a button or a row, between its fill and its contents:
// a layer of the ink's colour for hover, press and focus, and, on a button, a
// plain still outline under the pointer or with the focus. Design.qml has how
// much of each; the classic design has neither.
Item {
    id: decor

    property real radius
    property color ink: Theme.text
    property bool hovered
    property bool pressed
    property bool focused
    // It shows the focus in its own fill, so no layer is laid over it for that.
    property bool ownFocus
    // Nothing else around it tells where the input is.
    property bool ringed

    readonly property int ring: ringed && (hovered || focused) ? Theme.style.buttonRing : 0
    // On a fill of the accent an outline of it would be lost, so there it stands
    // off the edge, with a gap.
    readonly property int off: ink.hslLightness < 0.25 ? ring + 2 : 0

    anchors.fill: parent

    Rectangle {
        anchors.fill: parent
        radius: decor.radius
        color: decor.ink
        opacity: decor.pressed ? Theme.style.pressLayer : decor.focused && !decor.ownFocus ? Theme.style.focusLayer
            : decor.hovered ? Theme.style.hoverLayer : 0
        visible: opacity > 0
    }

    Rectangle {
        visible: decor.ring > 0
        anchors.fill: parent
        anchors.margins: -decor.off
        radius: decor.radius + decor.off
        color: "transparent"
        border.width: decor.ring
        border.color: Theme.accent

        // Keeps it apart from a bright wallpaper.
        Rectangle {
            anchors.fill: parent
            anchors.margins: -1
            radius: parent.radius + 1
            color: "transparent"
            border.width: 1
            border.color: Theme.style.ringEdge
        }
    }
}
