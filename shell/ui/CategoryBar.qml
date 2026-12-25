import QtQuick

// The row above the covers: the search button and the categories, or in their
// place the search field. It fills the window from its origin, and whatever
// takes the pointer is a direct child of it, moved by its own x and y, so that
// the input mask notices every move.
Item {
    id: bar

    property var categories: []
    property string current
    // Whether there is anything to choose between.
    property bool choices: true
    property bool fieldShown: false
    property bool typing: false
    property string text
    property string preedit
    property int cursor
    property int selectionStart
    property int selectionEnd
    property bool activateOnPress
    property int textSize
    property real closeSize
    // Where it may be: from "start" to "end", around the height "middle".
    property int start
    property int end
    property int middle

    property var hitItems: []
    // The first category shown, when not all fit.
    property int first: 0
    // Of each category its place, or null while it is out of sight.
    property var places: []
    property bool arrows: false
    // Where what is shown ends.
    property int used: start
    property real wheelTurn: 0

    readonly property int chipHeight: Theme.style.chipHeight(textSize)
    // All that the widths of the chips follow from, beside the text size.
    readonly property string look: [Theme.font, Theme.strong, Theme.medium, Theme.style.chipPadding(textSize)].join()
    readonly property int gap: Math.round(textSize * 0.4)
    readonly property int chipStart: start + chipHeight + 2 * gap

    signal touched
    signal chosen(key: string)
    signal stepped(step: int)
    signal searchAsked
    signal searchCleared

    function flashField(): void {
        lit.flash();
    }

    function turnWheel(delta: real): void {
        if (delta * wheelTurn < 0) wheelTurn = 0;
        wheelTurn += delta;
        const steps = Math.trunc(wheelTurn / 120);
        if (steps === 0) return;
        wheelTurn -= steps * 120;
        stepped(-steps);
    }

    // As Chip measures itself.
    function chipWidth(category: var): int {
        return Math.max(chipHeight, Math.ceil(names.advanceWidth(category.name) + Math.round(textSize * 0.4)
                                              + counts.advanceWidth(String(category.count)) + Theme.style.chipPadding(textSize))) + 1;
    }

    // Places the categories. If they do not all fit, the row scrolls only as far
    // as it takes to show the current one, between two arrows, which both step
    // round the categories.
    function arrange(): void {
        const widths = categories.map(chipWidth);
        const span = (from, to) => widths.slice(from, to + 1).reduce((sum, w) => sum + w, 0) + gap * (to - from);
        const next = categories.map(() => null);
        let overflow = false, x = chipStart;
        if (choices && !fieldShown && widths.length > 0) {
            const last = widths.length - 1;
            const all = span(0, last) <= end - chipStart;
            const arrow = chipHeight + gap;
            const room = end - chipStart - (all ? 0 : 2 * arrow);
            if (all) {
                first = 0;
            } else {
                const at = Math.max(0, categories.findIndex(category => category.key === current));
                let from = Math.min(first, at);
                while (from < at && span(from, at) > room) from++;
                while (from > 0 && span(from - 1, last) <= room) from--;
                first = from;
                x += arrow;
            }
            const limit = x + room;
            for (let i = first; i <= last && room >= chipHeight; i++) {
                const width = Math.min(widths[i], room);
                if (x + width > limit) break;
                next[i] = { x: x, width: width };
                x += width + gap;
            }
            overflow = !all;
            used = all ? x - gap : x - gap + arrow;
            // The arrow after the last one shown.
            later_.x = x;
        } else {
            used = fieldShown ? field.x + field.width : chipStart - 2 * gap;
        }
        places = next;
        arrows = overflow;
        Qt.callLater(collect);
    }

    function collect(): void {
        const items = [];
        if (visible) {
            if (searchButton.visible) items.push(searchButton);
            if (field.visible) items.push(field);
            if (earlier_.visible) items.push(earlier_);
            for (let i = 0; i < chips.count; i++) {
                const chip = chips.itemAt(i);
                if (chip && chip.visible) items.push(chip);
            }
            if (later_.visible) items.push(later_);
        }
        if (items.length !== hitItems.length || items.some((item, i) => item !== hitItems[i]))
            hitItems = items;
    }

    // What is where, for the tests.
    function report(): var {
        const rect = item => ({ x: item.x, y: item.y, w: item.width, h: item.height });
        const shown = [];
        for (let i = 0; i < chips.count; i++) {
            const chip = chips.itemAt(i);
            if (chip.visible)
                shown.push({ key: categories[i].key, text: chip.text, marked: chip.marked, rect: rect(chip) });
        }
        const clear = cross.mapToItem(null, 0, 0);
        return {
            chips: shown,
            earlier: visible && earlier_.visible ? rect(earlier_) : null,
            later: visible && later_.visible ? rect(later_) : null,
            search: visible && searchButton.visible ? rect(searchButton) : null,
            field: visible && field.visible ? {
                rect: rect(field), clear: { x: clear.x, y: clear.y, w: cross.width, h: cross.height },
                sign: cross.sign,
                text: typed.text, typing: typing, cursor: cursor, caret: caret.visible
            } : null
        };
    }

    onCategoriesChanged: Qt.callLater(arrange)
    onCurrentChanged: Qt.callLater(arrange)
    onChoicesChanged: Qt.callLater(arrange)
    onFieldShownChanged: Qt.callLater(arrange)
    onStartChanged: Qt.callLater(arrange)
    onEndChanged: Qt.callLater(arrange)
    onTextSizeChanged: Qt.callLater(arrange)
    onLookChanged: Qt.callLater(arrange)
    onChipHeightChanged: Qt.callLater(arrange)
    onVisibleChanged: Qt.callLater(arrange)
    Component.onCompleted: arrange()

    FontMetrics {
        id: names
        font.family: Theme.font
        font.pixelSize: bar.textSize
        font.weight: Theme.strong
    }

    FontMetrics {
        id: counts
        font.family: Theme.font
        font.pixelSize: Math.round(bar.textSize * 0.82)
        font.weight: Theme.medium
    }

    Chip {
        id: searchButton
        role: "icon"
        visible: !bar.fieldShown
        x: bar.start
        y: bar.middle - Math.round(height / 2)
        width: bar.chipHeight
        height: bar.chipHeight
        textSize: bar.textSize
        icon: "search"
        activateOnPress: bar.activateOnPress
        onTouched: bar.touched()
        onActivated: bar.searchAsked()
    }

    Chip {
        id: earlier_
        role: "icon"
        visible: bar.arrows
        x: bar.chipStart
        y: searchButton.y
        width: bar.chipHeight
        height: bar.chipHeight
        textSize: bar.textSize
        text: Theme.style.arrowIcons ? "" : "‹"
        icon: Theme.style.arrowIcons ? "left" : ""
        activateOnPress: bar.activateOnPress
        onTouched: bar.touched()
        onActivated: bar.stepped(-1)
        onWheeled: delta => bar.turnWheel(delta)
    }

    Repeater {
        id: chips
        model: bar.categories.length
        onItemAdded: Qt.callLater(bar.arrange)

        Chip {
            required property int index
            role: "chip"
            readonly property var category: bar.categories[index] ?? null
            readonly property var place: bar.places[index] ?? null

            visible: place !== null
            x: place?.x ?? 0
            y: searchButton.y
            width: place?.width ?? 0
            height: bar.chipHeight
            textSize: bar.textSize
            text: category?.name ?? ""
            note: String(category?.count ?? "")
            marked: category !== null && category.key === bar.current
            activateOnPress: bar.activateOnPress
            onTouched: bar.touched()
            onActivated: bar.chosen(category.key)
            onWheeled: delta => bar.turnWheel(delta)
        }
    }

    Chip {
        id: later_
        role: "icon"
        visible: bar.arrows
        y: searchButton.y
        width: bar.chipHeight
        height: bar.chipHeight
        textSize: bar.textSize
        text: Theme.style.arrowIcons ? "" : "›"
        icon: Theme.style.arrowIcons ? "right" : ""
        activateOnPress: bar.activateOnPress
        onTouched: bar.touched()
        onActivated: bar.stepped(1)
        onWheeled: delta => bar.turnWheel(delta)
    }

    // The search field. It only shows what the key surface has taken in.
    Rectangle {
        id: field
        visible: bar.fieldShown
        x: bar.start
        y: searchButton.y
        width: Math.max(bar.chipHeight * 2, Math.min(bar.end - bar.start, Math.round(bar.textSize * 19)))
        height: bar.chipHeight
        radius: Theme.style.radius("bar", height, bar.textSize)
        color: Theme.style.barField
        border.width: bar.typing ? Math.max(1, Math.round(bar.textSize * 0.09)) : 1
        border.color: bar.typing ? Theme.accent : Theme.edge

        Decor {
            id: lit
            radius: field.radius
            focused: bar.typing
            ownFocus: true
        }

        Press {
            anchors.fill: parent
            cursorShape: Qt.IBeamCursor
            activateOnPress: bar.activateOnPress
            onTouched: bar.touched()
            onActivated: bar.searchAsked()
        }

        Icon {
            id: magnifier
            x: Math.round(bar.textSize * 0.75)
            anchors.verticalCenter: parent.verticalCenter
            name: "search"
            color: Theme.textDim
            size: Math.round(bar.textSize * 0.95)
        }

        Item {
            id: line

            readonly property string shown: bar.text.slice(0, bar.cursor) + bar.preedit + bar.text.slice(bar.cursor)
            function width_(length: int): real {
                return letters.advanceWidth(shown.slice(0, length));
            }
            readonly property real caretAt: bar.typing ? width_(bar.cursor + bar.preedit.length)
                                                       : width_(shown.length)

            x: magnifier.x + magnifier.width + Math.round(bar.textSize * 0.5)
            width: parent.width - x - cross.width
            height: parent.height
            clip: true

            FontMetrics {
                id: letters
                font: typed.font
            }

            // Scrolled so that the cursor is in sight.
            Item {
                x: Math.min(0, line.width - line.caretAt - 2)
                height: parent.height

                Rectangle {
                    visible: bar.typing && bar.selectionEnd > bar.selectionStart
                    x: line.width_(bar.selectionStart)
                    anchors.verticalCenter: parent.verticalCenter
                    width: line.width_(bar.selectionEnd) - x
                    height: Math.round(bar.textSize * 1.35)
                    color: Theme.style.selection
                }

                Text {
                    id: typed
                    anchors.verticalCenter: parent.verticalCenter
                    text: line.shown
                    textFormat: Text.PlainText
                    color: Theme.text
                    font.family: Theme.font
                    font.pixelSize: bar.textSize
                    font.weight: Theme.medium
                }

                // Does not blink: that would draw for as long as it is there.
                Rectangle {
                    id: caret
                    visible: bar.typing
                    x: line.caretAt
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.max(1, Math.round(bar.textSize * 0.1))
                    height: Math.round(bar.textSize * 1.25)
                    color: Theme.accent
                }
            }

            Text {
                visible: line.shown === ""
                anchors.verticalCenter: parent.verticalCenter
                x: bar.typing ? Math.round(bar.textSize * 0.3) : 0
                text: "Search games"
                textFormat: Text.PlainText
                color: Theme.textDim
                opacity: Theme.style.soften(0.55)
                font: typed.font
            }
        }

        CloseButton {
            id: cross
            anchors.right: parent.right
            width: parent.height
            height: parent.height
            sign: bar.closeSize
            activateOnPress: bar.activateOnPress
            onTouched: bar.touched()
            onActivated: bar.searchCleared()
        }
    }
}
