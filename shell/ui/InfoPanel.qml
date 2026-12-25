import QtQuick
import QtQuick.Effects
import "Format.js" as Format

// The logo or title of a game and one line of facts, standing on the bottom edge.
Item {
    id: panel

    property var game: null
    property bool favorite: false
    // The most room a logo may take.
    property real logoWidth
    property real logoHeight
    property int titleSize
    property int factSize

    readonly property bool usesLogo: logo.usable
    readonly property alias title: title.text
    readonly property alias facts: facts.text
    // As drawn, without the transparent padding of its file.
    readonly property size logoSize: Qt.size(logo.width, logo.height)
    // Height of what is drawn, up from the bottom edge, and its width.
    readonly property alias used: column.height
    readonly property real drawnWidth: game === null ? 0 : Math.max(usesLogo ? logo.width : title.contentWidth,
        facts.contentWidth + (star.visible ? star.width + factRow.spacing : 0))

    // Appears rather than jumps when another game is shown.
    property string shownId: ""
    onGameChanged: {
        const id = game?.id ?? "";
        if (id === shownId) return;
        shownId = id;
        appear.restart();
    }

    NumberAnimation {
        id: appear
        target: column
        property: "opacity"
        from: 0
        to: 1
        duration: Theme.fade
    }

    Column {
        id: column
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        width: parent.width
        spacing: Math.round(panel.factSize * 1.3)

        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: Theme.style.halo
            shadowOpacity: Theme.style.haloStrength
            shadowBlur: 0.6
            shadowVerticalOffset: 2
        }

        Logo {
            id: logo
            visible: panel.usesLogo
            source: panel.logoHeight > 0 ? Format.fileUrl(panel.game?.logo) : ""
            maxWidth: panel.logoWidth
            maxHeight: panel.logoHeight
        }

        Text {
            id: title
            visible: panel.game !== null && !panel.usesLogo
            width: parent.width
            text: panel.game?.title ?? ""
            textFormat: Text.PlainText
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: panel.titleSize
            font.weight: Theme.bold
            font.letterSpacing: -panel.titleSize * 0.015
            lineHeight: 0.95
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
        }

        Row {
            id: factRow
            visible: star.visible || facts.text !== ""
            width: parent.width
            spacing: Math.round(panel.factSize * 0.45)

            // The mark of a favorite.
            Icon {
                id: star
                anchors.verticalCenter: parent.verticalCenter
                visible: panel.favorite
                name: "star"
                color: Theme.accent
                size: Math.round(panel.factSize * 1.05)
            }

            Text {
                id: facts
                width: factRow.width - (star.visible ? star.width + factRow.spacing : 0)
                text: Format.facts(panel.game, new Date()) || (panel.favorite ? "Favorite" : "")
                textFormat: Text.PlainText
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: panel.factSize
                font.weight: Theme.strong
                elide: Text.ElideRight
            }
        }
    }
}
