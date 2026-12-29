import QtQuick

// One row of the settings page, drawn from its description (see Pane): the label
// with its value or button at the right, then what it needs below, over the
// whole width.
Rectangle {
    id: row

    required property string modelData
    // The SettingsPage.
    required property var page

    readonly property var spec: page.pane.row(modelData) ?? ({ kind: "note", text: "" })
    readonly property string kind: spec.kind
    readonly property bool note: kind === "note"
    readonly property bool usable: spec.enabled ?? true
    // The row the page is on, and whether that shows: only with the keys here.
    readonly property bool current: page.focusId === modelData
    // A row which grows while it has the focus, by a message or by waiting for
    // keys, is to stay in sight as a whole.
    onHeightChanged: if (current) Qt.callLater(page.reveal)
    readonly property bool focused: current && page.keyboard
    // It waits for something, which has to look unlike the focus.
    readonly property bool lit: spec.lit ?? false
    readonly property bool warning: spec.warning ?? false
    // What the sign of a warning takes before its text.
    readonly property int signRoom: Math.round(smallSize * 1.4)
    // What is typed is this field's.
    readonly property bool typed: kind === "field" && page.session.entry.active
        && page.session.entry.field === page.pane.key + "/" + modelData
    readonly property int textSize: page.textSize
    readonly property int smallSize: page.smallSize
    // A field has its box to set it apart. With less around it the form for a
    // new game is there down to Save at 1920x1080 and 2560x1440.
    readonly property int padding: Math.round(textSize * (kind === "field" ? 0.4 : Theme.style.rowPadding))
    // Of the line with the label; it does not change with the focus.
    readonly property int lineHeight: Math.round(smallSize * 2.05)
    // Choices which do not fit beside the label, with room for "Reset", stand
    // below it, as many on a line as fit.
    readonly property bool wrapped: kind === "choice"
        && label.implicitWidth + choice.implicitWidth + reset.implicitWidth + 3 * Math.round(textSize * 0.6)
            > column.width

    // A button which is the whole row looks like one without the focus, too.
    readonly property bool plate: kind === "button" && (spec.action ?? "") === ""

    height: column.height + 2 * (note ? Math.round(padding * 0.6) : padding)
    radius: Theme.style.radius("row", height, textSize)
    color: lit ? Theme.style.rowLit : focused ? Theme.style.rowFocus : plate ? Theme.style.rowPlate : "transparent"
    border.width: focused ? Theme.style.rowRingWidth(textSize) : plate ? Theme.style.rowPlateEdge : 0
    border.color: focused ? Theme.accent : Theme.edge

    // What is where, for the tests. Never what a field holds.
    function report(): var {
        const rect = item => {
            const at = item.mapToItem(null, 0, 0);
            return { x: at.x, y: at.y, w: item.width, h: item.height };
        };
        const found = {
            id: modelData, kind: kind, enabled: usable, focused: focused, rect: rect(row),
            label: spec.label ?? "", detail: spec.detail ?? (note ? spec.text : ""),
            labelCut: label.visible && label.truncated,
            // Only a text that is meant to be on one line may be cut.
            detailCut: (detail.visible && detail.truncated) && !(spec.elide ?? false),
            value: kind === "slider" ? spec.text : kind === "choice" ? spec.value : "", mark: spec.mark ?? "", on: spec.on ?? null,
            markCut: mark.visible && mark.truncated, lit: lit, fill: String(row.color),
            sign: noteSign.visible ? rect(noteSign) : detailSign.visible ? rect(detailSign) : null,
            reset: reset.visible ? rect(reset) : null,
            chip: action.visible ? rect(action) : null,
            action: action.visible ? action.text : "",
            track: slider.visible ? rect(slider) : null
        };
        if (kind === "choice") {
            found.choices = [];
            for (let i = 0; i < options.count; i++) {
                const chip = options.itemAt(i);
                found.choices.push({ label: chip.text, marked: chip.marked, rect: rect(chip) });
            }
        }
        if (kind === "field" && spec.masked) {
            const entry = page.session.entry;
            found.field = { length: entry.text.length, revealed: page.revealed, caret: caret.visible,
                shown: page.revealed ? "" : letters.text };
        } else if (kind === "field") {
            const entry = page.session.entry;
            found.field = { length: field.value.length, caret: caret.visible, text: field.value,
                shown: letters.text, cursor: typed ? entry.cursor : 0,
                selected: typed ? entry.selectionEnd - entry.selectionStart : 0, box: rect(field),
                caretAt: rect(caret), placeholder: hint.visible ? hint.text : "", placeholderAt: rect(hint),
                lettersAt: rect(letters), border: field.border.width, edge: String(field.border.color) };
        }
        return found;
    }

    // The focus has a fill of its own already.
    Decor {
        id: decor
        visible: !row.note && row.usable
        inset: true
        radius: row.radius
        ink: Theme.text
        hovered: pointer.containsMouse
        pressed: pointer.pressed
        focused: row.focused
        ownFocus: true
    }

    Connections {
        target: row.page
        function onActed(id: string): void {
            if (id !== row.modelData) return;
            decor.flash();
            if (action.visible) action.flash();
        }
    }

    Press {
        id: pointer
        anchors.fill: parent
        visible: !row.note
        activateOnPress: true
        onTouched: row.page.session.keysTaken()
        onActivated: {
            row.page.select(row.modelData, false);
            // Enter saves from a text field; a click in it must not.
            if (row.kind !== "field") row.page.activate();
        }
    }

    Column {
        id: column
        x: row.page.inset
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - 2 * x
        spacing: Math.round(row.textSize * 0.25)

        Text {
            id: noteText
            visible: row.note
            width: parent.width
            leftPadding: row.warning ? row.signRoom : 0
            text: row.spec.text ?? ""
            textFormat: Text.PlainText
            color: row.warning ? Theme.style.warning : row.spec.strong ? Theme.text : Theme.textDim
            opacity: row.warning || row.spec.strong ? 1 : Theme.style.soften(0.8)
            font.family: Theme.font
            font.pixelSize: row.spec.strong ? row.textSize : row.smallSize
            font.weight: row.warning ? Theme.strong : Theme.regular
            wrapMode: Text.Wrap

            // Beside the first line, so that colour is not all that tells a
            // warning from help.
            Icon {
                id: noteSign
                visible: row.note && row.warning
                name: "warning"
                color: Theme.style.warning
                size: row.smallSize
                y: Math.round((noteText.contentHeight / Math.max(1, noteText.lineCount) - size) / 2)
            }
        }

        Item {
            visible: !row.note && (row.kind !== "field" || (row.spec.label ?? "") !== "")
            width: parent.width
            height: Math.max(row.lineHeight, label.height)

            Text {
                id: label
                anchors.verticalCenter: parent.verticalCenter
                // A switch keeps the room for "Reset" also without it, so that
                // its label does not break anew when the focus comes.
                width: Math.max(0, right.x - Math.round(row.textSize * 0.6)
                    - (row.kind === "switch" && !reset.visible ? reset.implicitWidth + right.spacing : 0))
                // Names, of games and monitors, are cut; the page's own words are not.
                wrapMode: row.spec.name ? Text.NoWrap : Text.Wrap
                text: row.spec.label ?? ""
                textFormat: Text.PlainText
                color: Theme.text
                opacity: row.usable ? 1 : 0.65
                font.family: Theme.font
                font.pixelSize: row.textSize
                font.weight: Theme.strong
                elide: Text.ElideRight
            }

            Row {
                id: right
                x: parent.width - width
                height: parent.height
                spacing: Math.round(row.textSize * 0.6)

                Chip {
                    id: reset
                    anchors.verticalCenter: parent.verticalCenter
                    // Stays without the keyboard: nothing is to move for that.
                    visible: (row.current || (row.spec.resetShown ?? false)) && row.usable
                        && row.spec.reset !== undefined
                    textSize: row.smallSize
                    text: row.spec.resetLabel ?? "Reset"
                    activateOnPress: true
                    onTouched: row.page.session.keysTaken()
                    onActivated: row.spec.reset()
                }

                Text {
                    id: mark
                    anchors.verticalCenter: parent.verticalCenter
                    visible: text !== ""
                    width: Math.min(implicitWidth, Math.round(column.width * (row.lit ? 0.6 : 0.4)))
                    text: row.kind === "slider" ? row.spec.text : row.spec.mark ?? ""
                    textFormat: Text.PlainText
                    color: row.lit ? Theme.style.accentBright : row.spec.mark === "Current" ? Theme.accent : Theme.textDim
                    opacity: row.usable ? 1 : 0.65
                    font.family: Theme.font
                    font.pixelSize: row.lit ? row.textSize : row.smallSize
                    font.weight: row.lit ? Theme.strong : Theme.medium
                    elide: Text.ElideRight
                }

                Chip {
                    id: action
                    anchors.verticalCenter: parent.verticalCenter
                    visible: (row.spec.action ?? "") !== ""
                    opacity: row.usable ? 1 : 0.6
                    textSize: row.smallSize
                    text: row.spec.action ?? ""
                    marked: row.focused && row.usable
                    activateOnPress: true
                    onTouched: row.page.session.keysTaken()
                    onActivated: {
                        row.page.select(row.modelData, false);
                        row.page.activate();
                    }
                }

                // The choices, where they fit on this line.
                Item {
                    id: beside
                    anchors.verticalCenter: parent.verticalCenter
                    visible: row.kind === "choice" && !row.wrapped
                    width: choice.width
                    height: choice.height
                }

                // A switch: a knob which is at the right and lit when on.
                Rectangle {
                    id: toggle
                    readonly property bool on: row.spec.on ?? false
                    anchors.verticalCenter: parent.verticalCenter
                    visible: row.kind === "switch"
                    opacity: row.usable ? 1 : 0.6
                    width: Theme.style.switchWidth(row.textSize)
                    height: Theme.style.switchHeight(row.textSize)
                    radius: Theme.style.radius("switch", height, row.textSize)
                    color: on ? Theme.style.switchOn : Theme.style.switchOff
                    border.width: 1
                    border.color: on ? Theme.style.switchOnEdge : Theme.style.switchOffEdge

                    Rectangle {
                        width: parent.height - 2 * Theme.style.switchInset(row.textSize)
                            - (toggle.on ? 0 : Theme.style.thumbShrink(row.textSize))
                        height: width
                        radius: Theme.style.radius("thumb", height, row.textSize)
                        y: Math.round((parent.height - height) / 2)
                        x: toggle.on ? parent.width - width - y : y
                        color: toggle.on ? Theme.style.thumbOn : Theme.style.thumbOff

                        Icon {
                            anchors.centerIn: parent
                            visible: Theme.style.switchCheck && toggle.on
                            name: "check"
                            color: Theme.text
                            size: Math.round(parent.width * 0.7)
                        }
                    }
                }
            }
        }

        Item {
            id: below
            visible: row.wrapped
            width: parent.width
            height: choice.height
        }

        // One of a few: side by side, the current one marked. In the line of the
        // label where that has room, else in one of its own (see "wrapped").
        Row {
            id: choice
            parent: row.wrapped ? below : beside
            visible: row.kind === "choice"
            opacity: row.usable ? 1 : 0.6
            spacing: Math.round(row.textSize * 0.3)

            Repeater {
                id: options
                model: row.kind === "choice" ? row.spec.options.length : 0

                Chip {
                    required property int index
                    readonly property var option: row.spec.options?.[index] ?? null
                    role: "segment"
                    textSize: row.smallSize
                    text: option?.label ?? ""
                    marked: option !== null && option.value === row.spec.value
                    activateOnPress: true
                    onTouched: row.page.session.keysTaken()
                    onActivated: {
                        row.page.select(row.modelData, false);
                        if (row.usable) row.spec.set(option.value);
                    }
                }
            }
        }

        Item {
            id: slider
            visible: row.kind === "slider"
            width: parent.width
            height: Theme.style.sliderHeight(row.textSize)

            readonly property real ratio: row.kind === "slider"
                ? Math.max(0, Math.min(1, (row.spec.value - row.spec.from) / (row.spec.to - row.spec.from))) : 0
            readonly property int knob: Theme.style.knobWidth(row.textSize)

            function setAt(x: real): void {
                const spec = row.spec;
                if (!row.usable) return;
                const at = Math.max(0, Math.min(1, (x - knob / 2) / (width - knob)));
                const steps = Math.round(at * (spec.to - spec.from) / spec.step);
                const value = Math.round((spec.from + steps * spec.step) * 100) / 100;
                if (value !== spec.value) spec.set(value);
            }

            Rectangle {
                x: slider.knob / 2
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - slider.knob
                height: Theme.style.trackHeight(row.textSize)
                radius: Theme.style.radius("track", height, row.textSize)
                color: Theme.style.track

                Rectangle {
                    width: parent.width * slider.ratio
                    height: parent.height
                    radius: parent.radius
                    color: row.usable ? Theme.accent : Theme.style.trackOff
                }
            }

            Rectangle {
                x: (parent.width - width) * slider.ratio
                anchors.verticalCenter: parent.verticalCenter
                width: slider.knob
                height: Theme.style.knobHeight(row.textSize)
                radius: Math.min(width, Theme.style.radius("thumb", height, row.textSize)) / (height > width ? 2 : 1)
                color: row.usable ? Theme.style.knob : Theme.style.knobOff
                border.width: Theme.style.knobEdgeWidth(row.textSize)
                border.color: Theme.style.knobEdge
            }

            MouseArea {
                anchors.fill: parent
                preventStealing: true
                onPressed: mouse => {
                    row.page.session.keysTaken();
                    row.page.select(row.modelData, false);
                    slider.setAt(mouse.x);
                }

                // Follows the drag, with a passive grab: Qt cancels the grab of
                // the area when, as the keyboard is taken back, the shell has no
                // active window for a moment.
                PointHandler {
                    onPointChanged: if (active) slider.setAt(point.position.x)
                }
            }
        }

        // The text field. What is typed comes from the key surface.
        Rectangle {
            id: field
            visible: row.kind === "field"
            width: parent.width
            height: Theme.style.fieldHeight(row.textSize)
            radius: Theme.style.radius("field", height, row.textSize)
            color: Theme.style.field
            border.width: row.warning ? Theme.style.fieldFocusWidth + 1 : row.focused ? Theme.style.fieldFocusWidth : 1
            border.color: row.warning ? Theme.style.warning : row.focused ? Theme.accent : Theme.style.fieldEdge

            readonly property var entry: row.page.session.entry
            readonly property string value: row.kind !== "field" ? ""
                : row.typed ? entry.text : row.spec.value ?? ""
            // What an input method is composing stands at the cursor.
            readonly property string preedit: row.typed && !row.spec.masked ? entry.preedit : ""
            readonly property int cursor: row.typed ? entry.cursor + preedit.length : 0
            // Line breaks and tabs, which a command may hold, as signs of the
            // same length, so that the cursor stays where it is.
            readonly property string shown: row.spec.masked && !row.page.revealed ? "•".repeat(value.length)
                : (value.slice(0, cursor - preedit.length) + preedit + value.slice(cursor - preedit.length))
                    .replace(/[\n\r\u2028\u2029]/g, "↵").replace(/\t/g, "→")

            function widthTo(length: int): real {
                return metrics.advanceWidth(shown.slice(0, length));
            }

            FontMetrics {
                id: metrics
                font: letters.font
            }

            Item {
                id: line
                x: Math.round(row.textSize * 0.6)
                width: parent.width - 2 * x
                height: parent.height
                clip: true

                // Scrolled only as far as it takes to keep the cursor in sight,
                // so that what is selected behind it stays; from the start again
                // without the focus.
                Item {
                    id: scrolled

                    readonly property real cursorAt: field.widthTo(field.cursor)
                    // Not widthTo(), which a change of the font does not reach.
                    readonly property real textWidth: letters.implicitWidth
                    property real offset: 0

                    function follow(): void {
                        const room = line.width - 2;
                        const kept = Math.max(offset, Math.min(0, room - textWidth));
                        offset = Math.min(0, -cursorAt + Math.max(0, Math.min(room, kept + cursorAt)));
                    }

                    x: row.typed ? offset : 0
                    height: parent.height
                    onCursorAtChanged: follow()
                    onTextWidthChanged: follow()
                    Component.onCompleted: follow()

                    Connections {
                        target: line
                        function onWidthChanged(): void {
                            scrolled.follow();
                        }
                    }

                    Rectangle {
                        visible: row.typed && field.entry.selectionEnd > field.entry.selectionStart
                        x: field.widthTo(field.entry.selectionStart)
                        anchors.verticalCenter: parent.verticalCenter
                        width: field.widthTo(field.entry.selectionEnd) - x
                        height: Math.round(row.textSize * 1.35)
                        color: Theme.style.selection
                    }

                    Text {
                        id: letters
                        anchors.verticalCenter: parent.verticalCenter
                        // As long as it is while typed into, to be scrolled.
                        width: row.typed ? undefined : line.width
                        elide: row.typed ? Text.ElideNone : row.spec.elideMiddle ? Text.ElideMiddle : Text.ElideRight
                        text: field.shown
                        textFormat: Text.PlainText
                        color: Theme.text
                        font.family: Theme.font
                        font.pixelSize: row.textSize
                        font.weight: Theme.regular
                    }

                    // Does not blink: that would draw for as long as it is there.
                    Rectangle {
                        id: caret
                        visible: row.typed && row.page.keyboard
                        x: field.widthTo(field.cursor)
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(2, Math.round(row.textSize * 0.1))
                        height: Math.round(row.textSize * 1.25)
                        color: Theme.accent
                    }
                }

                Text {
                    id: hint
                    visible: field.shown === ""
                    anchors.verticalCenter: parent.verticalCenter
                    // Clear of the caret, which is only there while typed into.
                    x: row.typed ? Math.round(row.textSize * 0.4) : 0
                    width: parent.width - x
                    text: row.spec.placeholder ?? ""
                    textFormat: Text.PlainText
                    color: Theme.textDim
                    opacity: Theme.style.soften(0.65)
                    font: letters.font
                    elide: Text.ElideRight
                }
            }
        }

        Text {
            id: detail
            visible: !row.note && text !== ""
            width: parent.width
            leftPadding: row.warning ? row.signRoom : 0
            text: row.spec.detail ?? ""
            textFormat: Text.PlainText
            color: row.warning ? Theme.style.warning : Theme.textDim
            // Never brighter than the label above it.
            opacity: row.warning ? 1 : row.usable ? Theme.style.soften(0.75) : 0.62
            font.family: Theme.font
            font.pixelSize: row.smallSize
            font.weight: row.warning ? Theme.strong : Theme.regular
            wrapMode: (row.spec.elide ?? false) ? Text.NoWrap : Text.Wrap
            elide: (row.spec.elide ?? false) ? Text.ElideRight : Text.ElideNone

            Icon {
                id: detailSign
                visible: detail.visible && row.warning
                name: "warning"
                color: Theme.style.warning
                size: row.smallSize
                y: Math.round((detail.contentHeight / Math.max(1, detail.lineCount) - size) / 2)
            }
        }
    }
}
