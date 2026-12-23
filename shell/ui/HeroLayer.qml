import QtQuick
import QtQuick.Effects
import "Format.js" as Format

// One game's art: its hero image, else its cover blurred, else a soft gradient.
Item {
    id: layer

    property var game: null
    property Item mask

    readonly property string key: keyOf(game)
    readonly property string heroUrl: Format.fileUrl(game?.hero)
    readonly property string coverUrl: Format.fileUrl(game?.cover)
    readonly property bool useHero: heroUrl !== "" && art.status !== Image.Error
    readonly property bool useCover: !useHero && coverUrl !== "" && soft.status !== Image.Error
    readonly property string kind: game === null ? "" : useHero ? "hero" : useCover ? "cover" : "gradient"
    readonly property bool ready: game !== null
        && (useHero ? art.status === Image.Ready : !useCover || soft.status === Image.Ready)
    readonly property real hue: Format.hue(game?.id ?? "")

    function keyOf(other: var): string {
        return other ? JSON.stringify([other.id, other.hero, other.cover]) : "";
    }

    Item {
        id: content
        anchors.fill: parent
        visible: false
        layer.enabled: layer.game !== null

        // Shown by opacity: the parent is invisible, and there a child that turns
        // visible later is never drawn.
        Rectangle {
            anchors.fill: parent
            opacity: layer.kind === "gradient" ? 0.45 : 0
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.2; color: Qt.hsla(layer.hue, 0.45, 0.2, 1) }
                GradientStop { position: 1; color: Qt.hsla((layer.hue + 0.12) % 1, 0.5, 0.38, 1) }
            }
        }

        Image {
            id: art
            anchors.fill: parent
            // Not before the size is known, or it would be read at full size first.
            source: layer.width > 0 ? layer.heroUrl : ""
            sourceSize: Qt.size(Math.ceil(layer.width * Screen.devicePixelRatio),
                                Math.ceil(layer.height * Screen.devicePixelRatio))
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
        }

        // Read small: it is blurred anyway.
        Image {
            id: soft
            anchors.fill: parent
            source: layer.useHero ? "" : layer.coverUrl
            sourceSize: Qt.size(96, 144)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }
    }

    MultiEffect {
        anchors.fill: parent
        visible: layer.game !== null
        source: content
        autoPaddingEnabled: false
        maskEnabled: true
        maskSource: layer.mask
        // Follows the mask's alpha instead of cutting at a threshold, through a
        // smoothstep: a linear ramp in the mask fades smoothly.
        maskThresholdMin: 0.5
        maskSpreadAtMin: 1
        blurEnabled: layer.useCover
        blur: 1
        blurMax: 48
    }
}
