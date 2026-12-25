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
