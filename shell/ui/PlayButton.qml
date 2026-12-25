import QtQuick
import QtQuick.Effects
import QtQuick.Shapes

Item {
    id: button

    // For while GameSnack holds the keyboard: a press takes it away, and Qt then
    // cancels the click.
    property bool activateOnPress: false
    property int textSize
    // Its game is on the way. The button says so and keeps its size, so that
    // nothing moves beside it.
    property bool busy: false
    readonly property string text: busy ? "Starting…" : "Play"
    // It is what Enter does.
    property bool focused: false

    function flash(): void {
        decor.flash();
    }

    signal activated
    // Every press, before what it does.
    signal touched

    implicitWidth: Math.round(textSize * 0.7) + row.spacing + Math.ceil(play.advanceWidth) + textSize * 2.8
    implicitHeight: Theme.style.playHeight(textSize)

    TextMetrics {
        id: play
        text: "Play"
        font: label.font
    }

    RectangularShadow {
        anchors.fill: face
        radius: face.radius
        blur: button.textSize
        offset.y: button.textSize * 0.25
        color: Theme.style.buttonShadow
    }

    Rectangle {
        id: face
        anchors.fill: parent
        radius: Theme.style.radius("button", height, button.textSize)
        color: pointer.containsMouse ? Theme.style.playHover : Theme.accent

        Decor {
            id: decor
            radius: face.radius
            ink: Theme.accentText
            hovered: pointer.containsMouse
            pressed: pointer.pressed
            focused: button.focused
            calm: true
            // Not a layer over it: only a design with a light shows this.
            ownFocus: true
        }

        Row {
            id: row
            anchors.centerIn: parent
            spacing: Math.round(button.textSize * 0.6)

            Shape {
                visible: !button.busy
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
                id: label
                text: button.text
                textFormat: Text.PlainText
                color: Theme.accentText
                font.family: Theme.font
                font.pixelSize: button.textSize
                font.weight: Theme.strong
            }
        }
    }

    Press {
        id: pointer
        anchors.fill: parent
        activateOnPress: button.activateOnPress
        onTouched: button.touched()
        onActivated: button.activated()
    }
}
