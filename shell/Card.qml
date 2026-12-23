import QtQuick

Rectangle {
    id: card

    required property string title
    required property color topColor
    required property color bottomColor
    required property bool selected

    // Pointer position in window coordinates.
    signal pointed(position: point)
    signal activated

    radius: Math.round(width * 0.06)
    border.width: selected ? 3 : 0
    border.color: "white"
    gradient: Gradient {
        GradientStop { position: 0; color: card.topColor }
        GradientStop { position: 1; color: card.bottomColor }
    }

    Text {
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
            margins: Math.round(card.width * 0.08)
        }
        text: card.title
        color: "white"
        wrapMode: Text.Wrap
        font.pixelSize: Math.max(10, Math.round(card.width * 0.1))
        font.bold: card.selected
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        onEntered: card.pointed(mapToItem(null, mouseX, mouseY))
        onPositionChanged: mouse => card.pointed(mapToItem(null, mouse.x, mouse.y))
        onClicked: card.activated()
    }
}
