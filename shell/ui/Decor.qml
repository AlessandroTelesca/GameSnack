import QtQuick

// What a design lays over a button or a row, between its fill and its contents:
// a layer of the ink's colour for hover, press and focus, and a decoration of
// its own (Design.qml). The classic design has neither.
Item {
    id: decor

    property real radius
    property color ink: Theme.text
    property bool hovered
    property bool pressed
    property bool focused
    // It shows the focus in its own fill, so no layer is laid over it for that.
    property bool ownFocus
    // Its focus tells what Enter does, not where the input is: a design which
    // glows around the focus leaves it be.
    property bool calm
    // The current one of several, which lasts.
    property bool marked
    // Nothing may be drawn around it: it is cut at its edges.
    property bool inset
    // A cover, over which less is laid than over a button.
    property bool quiet
    // It is selected while the input is elsewhere: a cover out of navigation
    // mode which is not under the pointer. Nothing is to move for it.
    property bool resting
    // How bright a decoration which breathes is, from 0 to 1, and 1 while none
    // does: for what else is to go up and down with it.
    property real breath: 1

    // It has done something by other means than a press on it.
    signal flashed

    function flash(): void {
        flashed();
    }

    anchors.fill: parent

    Rectangle {
        anchors.fill: parent
        radius: decor.radius
        color: decor.ink
        opacity: decor.pressed ? Theme.style.pressLayer : decor.focused && !decor.ownFocus ? Theme.style.focusLayer
            : decor.hovered ? Theme.style.hoverLayer : 0
        visible: opacity > 0
    }

    Loader {
        anchors.fill: parent
        active: Theme.style.decoration !== null
        sourceComponent: Theme.style.decoration
        onLoaded: item.button = decor
    }
}
