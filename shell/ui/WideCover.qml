import QtQuick
import QtQuick.Effects
import "Format.js" as Format

// What the selected cover shows where it is a wide card (Design.wideCard): the
// game's hero art with its logo. Without one the cover stands on a blurred copy
// of itself, and without that there is a tint and the title. It exists only
// while the card is, or was just now, the selected one.
Item {
    id: wide

    property var game: null
    // The size of the grown card, for which the art is read and the logo made.
    property size full
    property real hue

    readonly property string heroUrl: Format.fileUrl(game?.hero)
    readonly property string coverUrl: Format.fileUrl(game?.cover)
    readonly property bool useHero: heroUrl !== "" && hero.status !== Image.Error
    readonly property bool useCover: !useHero && coverUrl !== "" && front.status !== Image.Error
    readonly property string art: useHero ? "hero" : useCover ? "cover" : "generated"
    // Until then the card shows its cover.
    readonly property bool ready: useHero ? hero.status === Image.Ready : !useCover || front.status === Image.Ready
    readonly property bool logoShown: logo.usable
    readonly property int margin: Math.round(full.height * 0.07)
    // Beside the cover, where there is one, and without any picture beside the
    // letter.
    readonly property real textWidth: useCover ? full.width - front.width - 3 * margin
        : art === "generated" ? Math.round(full.width * 0.6) : full.width - 2 * margin

    Item {
        anchors.fill: parent
        opacity: wide.ready ? 1 : 0

        Behavior on opacity { NumberAnimation { duration: Theme.fade } }

        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Theme.style.tone(wide.hue, 0.45, 0.16) }
                GradientStop { position: 1; color: Theme.style.tone((wide.hue + 0.12) % 1, 0.5, 0.36) }
            }
        }

        // Where there is no picture at all, the first letter of the title, large
        // and faint, above and beside the words.
        Text {
            visible: wide.art === "generated"
            anchors.right: parent.right
            anchors.rightMargin: wide.margin * 2
            anchors.top: parent.top
            text: (wide.game?.title ?? "").charAt(0).toUpperCase()
            textFormat: Text.PlainText
            color: "#1affffff"
            font.family: Theme.font
            font.pixelSize: Math.max(1, Math.round(parent.height * 0.66))
            font.weight: Theme.bold
        }

        // The cover blurred, as a ground for itself. Read small.
        Image {
            id: soft
            anchors.fill: parent
            visible: false
            source: wide.useCover ? wide.coverUrl : ""
            sourceSize: Qt.size(32, 48)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }

        MultiEffect {
            anchors.fill: parent
            visible: wide.useCover && soft.status === Image.Ready
            source: soft
            autoPaddingEnabled: false
            blurEnabled: true
            blur: 1
            blurMax: 32
            brightness: -0.18
        }

        Image {
            id: hero
            anchors.fill: parent
            visible: wide.useHero
            source: wide.full.width > 0 ? wide.heroUrl : ""
            sourceSize: Qt.size(Math.ceil(wide.full.width * Screen.devicePixelRatio),
                                Math.ceil(wide.full.height * Screen.devicePixelRatio))
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            cache: false
        }

        Image {
            id: front
            visible: wide.useCover
            height: Math.round(parent.height * 0.86)
            width: Math.round(height / 1.5)
            anchors.right: parent.right
            anchors.rightMargin: Math.round((parent.height - height) / 2)
            anchors.verticalCenter: parent.verticalCenter
            source: wide.useHero ? "" : wide.coverUrl
            sourceSize.height: Math.ceil(wide.full.height * Screen.devicePixelRatio)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }

        // Under the logo, whatever the art is like. A title in letters needs
        // more of it, and higher up.
        Rectangle {
            anchors.fill: parent
            gradient: Gradient {
                GradientStop { position: wide.logoShown ? 0.4 : 0.2; color: "#00000000" }
                GradientStop { position: wide.logoShown ? 0.7 : 0.55; color: wide.logoShown ? "#5c000000" : "#a0000000" }
                GradientStop { position: 1; color: "#cc000000" }
            }
        }

        Rectangle {
            width: parent.width * 0.65
            height: parent.height
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "#66000000" }
                GradientStop { position: 1; color: "#00000000" }
            }
        }
    }

    // Laid out for the grown card and scaled with it, so that nothing reflows
    // while it grows.
    Item {
        id: words
        x: wide.margin * scale
        y: wide.height - wide.margin * scale - height
        width: wide.textWidth
        height: wide.logoShown ? logo.height : title.height
        transformOrigin: Item.TopLeft
        scale: Math.min(1, wide.width / Math.max(1, wide.full.width))

        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: "black"
            shadowOpacity: 0.7
            shadowBlur: 0.5
            shadowVerticalOffset: 2
        }

        Logo {
            id: logo
            visible: usable
            source: wide.full.height > 0 ? Format.fileUrl(wide.game?.logo) : ""
            maxWidth: Math.max(1, Math.min(wide.textWidth, wide.full.width * 0.55))
            maxHeight: Math.round(wide.full.height * 0.4)
        }

        Text {
            id: title
            readonly property int size: Math.max(10, Math.round(wide.full.height * 0.115))
            visible: !logo.usable
            width: wide.textWidth
            text: wide.game?.title ?? ""
            textFormat: Text.PlainText
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: title.size
            font.weight: Theme.bold
            font.letterSpacing: -title.size * 0.015
            lineHeight: 0.95
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
        }
    }
}
