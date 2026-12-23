import QtQuick
import QtQuick.Effects
import "Format.js" as Format

// The logo or title of a game and one line of facts, standing on the bottom edge.
Item {
    id: panel

    property var game: null
    property real logoWidth
    property real logoHeight
    property int titleSize
    property int factSize

    readonly property bool usesLogo: logo.source != "" && logo.status !== Image.Error
    readonly property alias title: title.text
    readonly property alias facts: facts.text
    // Height of what is drawn, up from the bottom edge.
    readonly property alias used: column.height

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
        spacing: Math.round(panel.factSize * 0.9)

        layer.enabled: true
        layer.effect: MultiEffect {
            shadowEnabled: true
            shadowColor: "black"
            shadowOpacity: 0.85
            shadowBlur: 0.6
            shadowVerticalOffset: 2
        }

        Image {
            id: logo
            visible: panel.usesLogo
            width: panel.logoWidth
            height: panel.logoHeight
            source: panel.logoHeight > 0 ? Format.fileUrl(panel.game?.logo) : ""
            sourceSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
            fillMode: Image.PreserveAspectFit
            horizontalAlignment: Image.AlignLeft
            verticalAlignment: Image.AlignBottom
            asynchronous: true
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
            font.weight: Font.Bold
            font.letterSpacing: -panel.titleSize * 0.015
            lineHeight: 0.95
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
        }

        Text {
            id: facts
            visible: text !== ""
            width: parent.width
            text: Format.facts(panel.game, new Date())
            textFormat: Text.PlainText
            color: Theme.textDim
            font.family: Theme.font
            font.pixelSize: panel.factSize
            font.weight: Font.DemiBold
            elide: Text.ElideRight
        }
    }
}
