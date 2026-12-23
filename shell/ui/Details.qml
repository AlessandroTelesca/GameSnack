import QtQuick
import "Format.js" as Format

// What is known locally about a game, and what can be done with it.
Rectangle {
    id: panel

    property var game: null
    property string source
    property int textSize
    property bool activateOnPress

    readonly property int padding: Math.round(textSize * 1.2)
    // [label, value] of each line.
    readonly property var lines: {
        if (game === null) return [];
        const found = [["Source", source],
                       ["Last played", game.lastPlayed > 0 ? Format.date(game.lastPlayed) : "Never"]];
        if (game.playtimeMin > 0) found.push(["Playtime", Format.duration(game.playtimeMin)]);
        if (game.launches > 0) found.push(["Started here", game.launches === 1 ? "Once" : game.launches + " times"]);
        return found;
    }

    signal touched
    signal closed
    signal favored
    signal hid

    // What is where, for the tests.
    function report(): var {
        const rect = item => {
            const at = item.mapToItem(null, 0, 0);
            return { x: at.x, y: at.y, w: item.width, h: item.height };
        };
        return {
            rect: rect(panel), close: rect(cross), favorite: rect(favorite), hide: rect(hide),
            title: title.text, lines: lines, buttons: [favorite.text, hide.text]
        };
    }

    implicitHeight: column.height + 2 * padding
    radius: Math.round(textSize * 0.9)
    color: Theme.panel
    border.width: 1
    border.color: Theme.edge
    clip: true

    // Takes what misses the buttons, so that it does not go through.
    Press {
        anchors.fill: parent
        hoverEnabled: false
        onTouched: panel.touched()
    }

    Column {
        id: column
        x: panel.padding
        y: panel.padding
        width: parent.width - 2 * panel.padding
        spacing: Math.round(panel.textSize * 0.95)

        Text {
            id: title
            width: parent.width - cross.width
            text: panel.game?.title ?? ""
            textFormat: Text.PlainText
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: Math.round(panel.textSize * 1.35)
            font.weight: Font.Bold
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }

        Column {
            width: parent.width
            spacing: Math.round(panel.textSize * 0.45)

            Repeater {
                model: panel.lines

                Row {
                    id: entry
                    required property var modelData

                    width: parent.width

                    Text {
                        width: Math.round(Math.min(parent.width * 0.45, panel.textSize * 7.5))
                        text: entry.modelData[0]
                        textFormat: Text.PlainText
                        color: Theme.textDim
                        opacity: 0.65
                        font.family: Theme.font
                        font.pixelSize: panel.textSize
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width - x
                        text: entry.modelData[1]
                        textFormat: Text.PlainText
                        color: Theme.text
                        font.family: Theme.font
                        font.pixelSize: panel.textSize
                        font.weight: Font.Medium
                        elide: Text.ElideRight
                    }
                }
            }
        }

        Flow {
            width: parent.width
            spacing: Math.round(panel.textSize * 0.5)
            topPadding: Math.round(panel.textSize * 0.2)

            Chip {
                id: favorite
                textSize: panel.textSize
                icon: "star"
                iconColor: panel.game?.favorite ? Theme.accent : Theme.textDim
                text: panel.game?.favorite ? "Unfavorite" : "Favorite"
                marked: panel.game?.favorite ?? false
                activateOnPress: panel.activateOnPress
                onTouched: panel.touched()
                onActivated: panel.favored()
            }

            Chip {
                id: hide
                textSize: panel.textSize
                text: panel.game?.hidden ? "Unhide" : "Hide"
                activateOnPress: panel.activateOnPress
                onTouched: panel.touched()
                onActivated: panel.hid()
            }
        }
    }

    Item {
        id: cross
        x: parent.width - width - Math.round(panel.padding * 0.4)
        y: Math.round(panel.padding * 0.4)
        width: Math.round(panel.textSize * 2)
        height: width

        Text {
            anchors.centerIn: parent
            text: "×"
            textFormat: Text.PlainText
            color: close.containsMouse ? Theme.accent : Theme.textDim
            font.family: Theme.font
            font.pixelSize: Math.round(panel.textSize * 1.5)
        }

        Press {
            id: close
            anchors.fill: parent
            activateOnPress: panel.activateOnPress
            onTouched: panel.touched()
            onActivated: panel.closed()
        }
    }
}
