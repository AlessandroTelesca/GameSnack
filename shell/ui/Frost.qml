import QtQuick
import QtQuick.Effects

// The glass of a panel, for a design which has "frost": a blurred picture of the
// game which is shown, the tint over it and a little light from above. It lies
// under what is in the panel. The wallpaper belongs to another surface and
// cannot be blurred; the tint alone has to hold against it.
Loader {
    id: frost

    property real radius
    property color tint
    // Nothing of what lies under it shows through: for a panel over the shelf,
    // whose covers and buttons would else be seen in it.
    property bool solid: false

    anchors.fill: parent
    anchors.margins: 1
    active: Theme.style.frost

    sourceComponent: Item {
        id: glass

        readonly property real round: Math.max(0, frost.radius - 1)

        Rectangle {
            visible: frost.solid
            anchors.fill: parent
            radius: glass.round
            color: Qt.rgba(frost.tint.r, frost.tint.g, frost.tint.b, 1)
        }

        // Read and kept small: nothing of a shape is to be seen.
        Image {
            id: picture
            width: 48
            height: 27
            visible: false
            source: Theme.art
            sourceSize: Qt.size(48, 27)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }

        Rectangle {
            id: outline
            anchors.fill: parent
            radius: glass.round
            visible: false
            layer.enabled: true
        }

        MultiEffect {
            anchors.fill: parent
            visible: Theme.art !== "" && picture.status === Image.Ready
            opacity: 0.55
            source: picture
            autoPaddingEnabled: false
            blurEnabled: true
            blur: 1
            blurMax: 48
            saturation: 0.25
            maskEnabled: true
            maskSource: outline
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1
        }

        Rectangle {
            anchors.fill: parent
            radius: glass.round
            color: frost.tint
        }

        Rectangle {
            anchors.fill: parent
            radius: glass.round
            gradient: Gradient {
                GradientStop { position: 0; color: "#12ffffff" }
                GradientStop { position: 0.3; color: "#00ffffff" }
            }
        }
    }
}
