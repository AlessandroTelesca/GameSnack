import QtQuick
import QtQuick.Effects

// One game's picture as the ground behind everything: blurred and darkened, or
// its gradient, and opaque. It is made small and stretched (Hero), there is no
// detail in it.
Item {
    id: ground

    // Whose picture.
    required property HeroLayer of

    readonly property string url: of.game === null ? "" : of.useHero ? of.heroUrl : of.useCover ? of.coverUrl : ""
    readonly property bool ready: url === "" || picture.status === Image.Ready || picture.status === Image.Error

    Rectangle {
        anchors.fill: parent
        visible: ground.of.kind === "gradient"
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.2; color: Theme.style.tone(ground.of.hue, 0.45, 0.11) }
            GradientStop { position: 1; color: Theme.style.tone((ground.of.hue + 0.12) % 1, 0.5, 0.22) }
        }
    }

    Item {
        id: content
        anchors.fill: parent
        visible: false
        // Always: a layer switched off and on again while out of sight stays
        // empty.
        layer.enabled: true

        Image {
            id: picture
            anchors.fill: parent
            source: ground.width > 0 ? ground.url : ""
            // Read small: it is blurred anyway.
            sourceSize: Qt.size(ground.width, ground.height)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
        }

        // Darkens towards the plain ground, dark enough for text whatever the
        // picture, and never to black. Under the blur, so that it is one with
        // it in a crossfade.
        Rectangle {
            anchors.fill: parent
            color: Theme.ground
            opacity: Theme.style.groundWash
        }
    }

    MultiEffect {
        anchors.fill: parent
        visible: ground.url !== "" && picture.status === Image.Ready
        source: content
        autoPaddingEnabled: false
        blurEnabled: true
        blur: 1
        // No shape is left of the picture, which the sharp art shows elsewhere and
        // larger: only soft areas of colour.
        blurMax: 64
    }
}
