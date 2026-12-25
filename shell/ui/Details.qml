import QtQuick
import "Format.js" as Format

// What is known locally about a game, and what can be done with it.
Rectangle {
    id: panel

    property var game: null
    property string source
    property int textSize
    property real closeSize
    property bool activateOnPress

    readonly property int padding: Math.round(textSize * 1.2)
    // Between the title, the lines and the buttons, and above the buttons.
    readonly property int apart: Math.round(textSize * 0.95)
    readonly property int lift: Math.round(textSize * 0.2)
    // Cut lower than it would be, as in a low window: the title takes one line
    // and all moves closer, so that the buttons are whole.
    readonly property bool tight: visible && height < implicitHeight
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

    function flash(name: string): void {
        if (name === "favorite") favorite.flash();
        else if (name === "hide") hide.flash();
    }

    // What is where, for the tests.
    function report(): var {
        const rect = item => {
            const at = item.mapToItem(null, 0, 0);
            return { x: at.x, y: at.y, w: item.width, h: item.height };
        };
        return {
            rect: rect(panel), close: rect(cross), sign: cross.sign, favorite: rect(favorite), hide: rect(hide),
            icon: favorite.icon, title: title.text, lines: lines, buttons: [favorite.text, hide.text]
        };
    }

    // With all its room, also while it is tight: nothing here may follow from
    // the height.
    implicitHeight: whole.height + facts.height + lift + favorite.height
        + 2 * apart + 2 * padding
    radius: Theme.style.radius("panel", height, textSize)
    color: Theme.style.frost ? "transparent" : Theme.panel
    border.width: 1
    border.color: Theme.edge
    clip: true

    Frost {
        radius: panel.radius
        tint: Theme.panel
        solid: true
    }

    // Takes what misses the buttons, so that it does not go through.
    Press {
        anchors.fill: parent
        hoverEnabled: false
        onTouched: panel.touched()
    }

    Column {
        id: column
        x: panel.padding
        y: panel.tight ? Math.round(panel.textSize * 0.75) : panel.padding
        width: parent.width - 2 * panel.padding
        spacing: panel.tight ? Math.round(panel.textSize * 0.25) : panel.apart

        Text {
            id: title
            width: parent.width - cross.width
            text: panel.game?.title ?? ""
            textFormat: Text.PlainText
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: Math.round(panel.textSize * 1.35)
            font.weight: Theme.bold
            wrapMode: Text.Wrap
            maximumLineCount: panel.tight ? 1 : 2
            elide: Text.ElideRight
        }

        Column {
            id: facts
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
                        opacity: Theme.style.soften(0.65)
                        font.family: Theme.font
                        font.pixelSize: panel.textSize
                        font.weight: Theme.regular
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width - x
                        text: entry.modelData[1]
                        textFormat: Text.PlainText
                        color: Theme.text
                        font.family: Theme.font
                        font.pixelSize: panel.textSize
                        font.weight: Theme.medium
                        elide: Text.ElideRight
                    }
                }
            }
        }

        Flow {
            width: parent.width
            spacing: Math.round(panel.textSize * 0.5)
            topPadding: panel.tight ? 0 : panel.lift

            Chip {
                id: favorite
                textSize: panel.textSize
                icon: panel.game?.favorite ? "star" : "star-outline"
                iconColor: marked ? labelColor : Theme.textDim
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

    // The title as it is with room, for the height.
    Text {
        id: whole
        visible: false
        width: title.width
        text: title.text
        textFormat: Text.PlainText
        font: title.font
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
    }

    CloseButton {
        id: cross
        x: parent.width - width - Math.round(panel.padding * 0.4)
        y: Math.round(panel.padding * 0.4)
        width: Math.round(panel.textSize * 2)
        height: width
        sign: panel.closeSize
        activateOnPress: panel.activateOnPress
        onTouched: panel.touched()
        onActivated: panel.closed()
    }
}
