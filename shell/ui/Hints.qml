import QtQuick

// One quiet line with the main keys. What does not fit is left out, the least
// important first.
Rectangle {
    id: hints

    // [{key, label, rank}] as they are shown; the higher the rank, the longer a
    // hint stays.
    property var keys: []
    property int textSize
    property real room

    readonly property int padding: Math.round(textSize * 0.9)
    readonly property int spacing: Math.round(textSize * 1.25)
    readonly property var shown: {
        // A change of the type, which the measurements below do not tell of.
        void [bold.font, plain.font];
        const widths = keys.map(hint => Math.ceil(bold.advanceWidth(hint.key))
            + Math.ceil(plain.advanceWidth(hint.label)) + Math.round(textSize * 0.35));
        const kept = keys.map(() => true);
        const total = () => widths.reduce((sum, width, i) => sum + (kept[i] ? width + spacing : 0), 0)
            - spacing + 2 * padding;
        const order = keys.map((hint, i) => i).sort((a, b) => keys[a].rank - keys[b].rank);
        for (let i = 0; i < order.length && total() > room; i++)
            kept[order[i]] = false;
        return keys.filter((hint, i) => kept[i]);
    }
    readonly property string text: shown.map(hint => hint.key + " " + hint.label).join(" · ")

    implicitWidth: row.width + 2 * padding
    implicitHeight: Math.round(textSize * 1.85)
    radius: Theme.style.radius("pill", height, textSize)
    color: Theme.chip

    FontMetrics {
        id: bold
        font.family: Theme.font
        font.pixelSize: hints.textSize
        font.weight: Theme.bold
    }

    FontMetrics {
        id: plain
        font.family: Theme.font
        font.pixelSize: hints.textSize
        font.weight: Theme.regular
    }

    Row {
        id: row
        anchors.centerIn: parent
        spacing: hints.spacing

        Repeater {
            model: hints.shown

            Row {
                id: hint
                required property var modelData
                spacing: Math.round(hints.textSize * 0.35)

                Text {
                    text: hint.modelData.key
                    textFormat: Text.PlainText
                    color: Theme.text
                    font: bold.font
                }

                Text {
                    text: hint.modelData.label
                    textFormat: Text.PlainText
                    color: Theme.textDim
                    opacity: Theme.style.soften(0.85)
                    font: plain.font
                }
            }
        }
    }
}
