import QtQuick
import QtQuick.Effects
import "Format.js" as Format

// One game's art: its hero image, else its cover blurred, else a soft gradient.
Item {
    id: root

    property var game: null
    property Item mask

    readonly property string key: keyOf(game)
    readonly property string heroUrl: Format.fileUrl(game?.hero)
    readonly property string coverUrl: Format.fileUrl(game?.cover)
    // Of the two pictures, Null while there is no game.
    readonly property int heroStatus: picture.item?.heroStatus ?? Image.Null
    readonly property int coverStatus: picture.item?.coverStatus ?? Image.Null
    readonly property bool useHero: heroUrl !== "" && heroStatus !== Image.Error
    readonly property bool useCover: !useHero && coverUrl !== "" && coverStatus !== Image.Error
    readonly property string kind: game === null ? "" : useHero ? "hero" : useCover ? "cover" : "gradient"
    readonly property bool ready: game !== null
        && (useHero ? heroStatus === Image.Ready : !useCover || coverStatus === Image.Ready)
    readonly property real hue: Format.hue(game?.id ?? "")

    function keyOf(other: var): string {
        return other ? JSON.stringify([other.id, other.hero, other.cover]) : "";
    }

    // Only while there is a game, so that nothing is read or held without one,
    // and built anew for the next: a layer switched off and on again while out
    // of sight can stay empty.
    Loader {
        id: picture
        anchors.fill: parent
        active: root.game !== null

        sourceComponent: Item {
            readonly property alias heroStatus: art.status
            readonly property alias coverStatus: soft.status

            Item {
                id: content
                anchors.fill: parent
                visible: false
                layer.enabled: true

                // Shown by opacity: the parent is invisible, and there a child
                // that turns visible later is never drawn.
                Rectangle {
                    anchors.fill: parent
                    opacity: root.kind === "gradient" ? 0.45 : 0
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.2; color: Theme.style.tone(root.hue, 0.45, 0.2) }
                        GradientStop { position: 1; color: Theme.style.tone((root.hue + 0.12) % 1, 0.5, 0.38) }
                    }
                }

                Image {
                    id: art
                    anchors.fill: parent
                    // Not before the size is known, or it would be read at full
                    // size first.
                    source: root.width > 0 ? root.heroUrl : ""
                    sourceSize: Qt.size(Math.ceil(root.width * Screen.devicePixelRatio),
                                        Math.ceil(root.height * Screen.devicePixelRatio))
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: false
                }

                // Read small: it is blurred anyway.
                Image {
                    id: soft
                    anchors.fill: parent
                    source: root.useHero ? "" : root.coverUrl
                    sourceSize: Qt.size(96, 144)
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                }
            }

            MultiEffect {
                anchors.fill: parent
                source: content
                autoPaddingEnabled: false
                maskEnabled: true
                maskSource: root.mask
                // Follows the mask's alpha instead of cutting at a threshold,
                // through a smoothstep: a linear ramp in the mask fades smoothly.
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1
                blurEnabled: root.useCover || Theme.style.artBlur > 0
                blur: root.useCover ? 1 : Theme.style.artBlur
                blurMax: 48
            }
        }
    }
}
