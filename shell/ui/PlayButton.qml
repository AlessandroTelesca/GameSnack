import QtQuick
import QtQuick.Effects
import QtQuick.Shapes

Item {
    id: button

    // For while GameSnack holds the keyboard: a press takes it away, and Qt then
    // cancels the click.
    property bool activateOnPress: false
    property int textSize

    signal activated

    implicitWidth: row.implicitWidth + textSize * 2.8
    implicitHeight: Math.round(textSize * 2.7)

    RectangularShadow {
        anchors.fill: face
        radius: face.radius
        blur: button.textSize
        offset.y: button.textSize * 0.25
        color: "#80000000"
    }

    Rectangle {
        id: face
        anchors.fill: parent
        radius: height / 2
        color: pointer.containsMouse ? Theme.accentBright : Theme.accent

        Row {
            id: row
            anchors.centerIn: parent
            spacing: Math.round(button.textSize * 0.6)

            Shape {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.round(button.textSize * 0.7)
                height: Math.round(button.textSize * 0.85)
                preferredRendererType: Shape.CurveRenderer

                ShapePath {
                    strokeWidth: -1
                    fillColor: Theme.accentText
                    startX: 0
                    startY: 0
                    PathLine { x: Math.round(button.textSize * 0.7); y: Math.round(button.textSize * 0.425) }
                    PathLine { x: 0; y: Math.round(button.textSize * 0.85) }
                    PathLine { x: 0; y: 0 }
                }
            }

            Text {
                text: "Play"
                textFormat: Text.PlainText
                color: Theme.accentText
                font.family: Theme.font
                font.pixelSize: button.textSize
                font.weight: Font.DemiBold
            }
        }
    }

    MouseArea {
        id: pointer
        // Whether this press has activated already.
        property bool spent: false
        anchors.fill: parent
        hoverEnabled: true
        onPressed: {
            spent = button.activateOnPress;
            if (spent) button.activated();
        }
        onClicked: if (!spent) button.activated()
    }
}
