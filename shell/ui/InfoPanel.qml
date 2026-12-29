import QtQuick
import QtQuick.Effects
import "Format.js" as Format

// The logo or title of a game and one line of facts, standing on the bottom edge.
Item {
    id: panel

    property var game: null
    property bool favorite: false
    // Where the game is from, in words.
    property string source
    // How wide the pane of facts may be, which in a narrow window is more than
    // the logo and the title take.
    property real room: width
    // The most room a logo may take.
    property real logoWidth
    property real logoHeight
    property int titleSize
    property int factSize

    // Where the selected card is wide it carries the logo, and only the facts
    // are here, in one pane with a column for each.
    readonly property bool pilled: Theme.style.wideCard
    readonly property bool usesLogo: !pilled && logo.usable
    readonly property alias title: title.text
    readonly property alias facts: facts.text
    // As drawn, without the transparent padding of its file.
    readonly property size logoSize: Qt.size(logo.width, logo.height)
    // Height of what is drawn, up from the bottom edge, and its width.
    readonly property real used: pilled ? stats.height : column.height
    readonly property real drawnWidth: game === null ? 0 : pilled ? stats.width
        : Math.max(usesLogo ? logo.width : title.contentWidth,
            facts.contentWidth + (star.visible ? star.width + factRow.spacing : 0))
    // [{label, text, icon}] of the facts in that pane.
    readonly property var labels: {
        if (!pilled || game === null) return [];
        const played = Format.lastPlayed(game.lastPlayed, new Date()).replace(/^(Last p|P)layed /, "");
        return [{ label: "Source", text: source, icon: favorite && Theme.style.factStar ? "star" : "" },
                { label: "Last played", text: played.charAt(0).toUpperCase() + played.slice(1), icon: "" },
                { label: "Playtime", text: Format.playtime(game.playtimeMin).replace(" in total", ""), icon: "" }]
            .filter(fact => fact.text !== "");
    }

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
        targets: [column, stats]
        property: "opacity"
        from: 0
        to: 1
        duration: Theme.fade
    }

    // One pane of glass, a column for each fact with its name over it.
    Rectangle {
        id: stats

        readonly property int padding: Math.round(panel.factSize * 0.9)
        readonly property int spacing: Math.round(panel.factSize * 2)
        readonly property real share: Math.max(0, panel.room - 2 * padding - (panel.labels.length - 1) * spacing)
            / Math.max(1, panel.labels.length)

        visible: panel.labels.length > 0
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        width: columns.width + 2 * padding
        height: columns.height + Math.round(1.3 * padding)
        radius: Math.round(panel.factSize * 1.1)
        color: "transparent"
        border.width: 1
        border.color: Theme.edge

        Frost {
            radius: stats.radius
            tint: Theme.chip
        }

        Row {
            id: columns
            anchors.centerIn: parent
            spacing: stats.spacing

            Repeater {
                model: panel.labels

                Column {
                    id: fact
                    required property var modelData
                    required property int index

                    spacing: Math.round(panel.factSize * 0.15)

                    Text {
                        text: fact.modelData.label
                        textFormat: Text.PlainText
                        color: Theme.textDim
                        font.family: Theme.font
                        font.pixelSize: Math.round(panel.factSize * 0.66)
                        font.weight: Theme.strong
                        font.capitalization: Font.AllUppercase
                        font.letterSpacing: panel.factSize * 0.07

                        // Between this column and the one before it.
                        Rectangle {
                            visible: fact.index > 0
                            x: -Math.round(stats.spacing / 2)
                            width: 1
                            height: fact.height
                            color: Theme.edge
                        }
                    }

                    Row {
                        spacing: Math.round(panel.factSize * 0.35)

                        Icon {
                            id: mark
                            anchors.verticalCenter: parent.verticalCenter
                            visible: fact.modelData.icon !== ""
                            name: fact.modelData.icon
                            color: Theme.accent
                            size: panel.factSize
                        }

                        Text {
                            width: Math.min(implicitWidth,
                                Math.max(0, stats.share - (mark.visible ? mark.width + parent.spacing : 0)))
                            text: fact.modelData.text
                            textFormat: Text.PlainText
                            color: Theme.text
                            font.family: Theme.font
                            font.pixelSize: Math.round(panel.factSize * 1.05)
                            font.weight: Theme.strong
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }

    Column {
        id: column
        visible: !panel.pilled
        anchors.left: parent.left
        anchors.bottom: parent.bottom
        width: parent.width
        spacing: Math.round(panel.factSize * 1.3)

        layer.enabled: !panel.pilled
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: Theme.style.halo
            shadowOpacity: Theme.style.haloStrength
            shadowBlur: 0.6
            shadowVerticalOffset: 2
        }

        // What the line of facts takes off the height, with the space over it.
        readonly property real below: factRow.visible ? factRow.height + spacing : 0

        // Logo and title give way where the row leaves too little room over it.
        Logo {
            id: logo
            visible: panel.usesLogo
            source: panel.logoHeight > 0 && !panel.pilled ? Format.fileUrl(panel.game?.logo) : ""
            maxWidth: panel.logoWidth
            maxHeight: Math.max(0, Math.min(panel.logoHeight, panel.height - column.below))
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
            maximumLineCount: Math.max(1, Math.min(3,
                Math.floor((panel.height - column.below) / (panel.titleSize * 1.15))))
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
