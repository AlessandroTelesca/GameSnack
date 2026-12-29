import QtQuick
import Quickshell
import "Pads.js" as Pads

// The settings page: a panel beside the shelf, or above its covers in a tall
// window, so that a change shows behind it. It gets its keys and buttons from
// Session.pageInput and exists only while it is open. What the sections hold is
// in their Panes.
Item {
    id: sheet

    required property var session
    // The Settings.
    required property var prefs
    // The MonitorTrial.
    required property var trial
    // The OwnGames.
    required property var own
    // The Hotkeys.
    required property var hotkeys
    // The Controller.
    required property var controller
    // The edge of the row of covers which a tall window stands the page on, or,
    // with the covers at the top, hangs it from.
    required property real rowEdge
    // Takes the pointer; a direct child of the window's origin, for the mask.
    readonly property alias panel: box

    readonly property int unit: Math.min(width, height)
    readonly property bool upright: height > width
    // Not smaller than on the panel with the facts.
    readonly property int smallSize: Theme.style.type(Math.max(12, Math.round(unit * 0.0165)), 12, unit)
    readonly property int textSize: Theme.style.type(Math.max(13, Math.round(unit * 0.018)), 14, unit)
    readonly property int margin: Math.max(8, Math.round(unit * 0.03))
    readonly property int padding: Math.round(textSize * Theme.style.pagePadding)
    // From the edge of a row to what is in it, and so the left edge of the title,
    // the tabs and the banner as well.
    readonly property int inset: Math.round(textSize * 0.55) + Math.round(textSize * 0.15)
        + Theme.style.rowIndent(textSize)
    readonly property color paper: Theme.style.paper
    // How wide the page has to be for its sections to stand on one line, which
    // every design but classic makes room for. That one wraps them as before.
    readonly property int tabsNeed: {
        if (Theme.design === "classic") return 0;
        let sum = Math.max(0, tabs.count - 1) * flow.spacing;
        for (let i = 0; i < tabs.count; i++) sum += tabs.itemAt(i)?.implicitWidth ?? 0;
        return Math.ceil(sum) + inset + tabStrip.edge + 2 * padding;
    }

    // The sections, in the order of the tabs. A new one is a Pane here.
    readonly property var sections: [display, behaviour, launchers, games, hidden, artwork, pad]
    property int section: 0
    // A page opened from a row of the section, or null, and what was below it:
    // [{pane, focus}].
    property Pane sub: null
    property var trail: []
    readonly property Pane pane: trial.active ? confirm : sub ?? sections[section]
    readonly property bool tabbed: !trial.active && sub === null
    // What Up and Down step through; "@tabs" is the strip of sections.
    readonly property var stops: (tabbed ? ["@tabs"] : []).concat(pane.ids.filter(id => !id.startsWith("note:")))
    property string focusId: ""
    // Its place in "stops", for when its row goes.
    property int focusAt: 0
    // The game which was selected on the shelf when the page was opened.
    property var shelfGame: null
    // What the last change of the own games had to warn of.
    property string caveat: ""
    // The change which a pane waits for: {token, pane, word}.
    property var awaited: null
    readonly property bool revealed: sub !== null && sub.key === "key" && sub.revealed
    // The keys are GameSnack's. Without them the page shows no focus, and says
    // how to get them back.
    readonly property bool keyboard: session.navActive

    // Changes which are on their way to the file, so that a second step goes on
    // from the first.
    property var pending: ({})
    // What the last change did.
    property string status: ""
    property bool failed: false
    // Where the pointer was last seen.
    property point lastPointer: Qt.point(-1, -1)

    readonly property var names: ({
        output: "Monitor", autoNavigation: "Controls work on an empty desktop",
        onlineArtwork: "Download missing pictures", steamGridDbKey: "API key", cardSize: "Size of the other covers",
        selectedSize: "Size of the selected cover", cardPosition: "Position of the cards",
        outline: "Outline of the selected cover",
        backdrop: "Wallpaper through the pictures", animations: "Animations",
        sources: "Launchers", buttons: "Controller", design: "Design", light: "Light"
    })
    readonly property string banner: {
        if (prefs.fileError !== "")
            return "The settings file " + prefs.fileError + ", so the defaults are used and nothing can be "
                + "saved. Repair or delete " + short(prefs.path) + ".";
        if (!prefs.writable) return "Nothing can be saved: " + short(prefs.writeProblem) + ".";
        if (prefs.ignored.length > 0)
            return "Not understood in the settings file, so the default is used: "
                + prefs.ignored.map(key => names[key] ?? key).join(", ") + ".";
        return "";
    }

    readonly property var keyHints: {
        const hint = (key, label, rank) => ({ key: key, label: label, rank: rank });
        if (!keyboard) return [hint("Click", "to continue", 10)];
        const found = [];
        const spec = focusId === "@tabs" ? null : pane.row(focusId);
        const usable = spec !== null && (spec.enabled ?? true);
        const verb = spec === null ? "" : spec.kind === "switch" ? "Toggle" : spec.kind === "choice" ? "Next"
            : spec.kind === "field"
            ? spec.verb ?? "Save" : spec.kind === "button" ? (spec.action || "Choose") : "";
        // A switch says it all with "Toggle".
        const onTabs = focusId === "@tabs";
        const changes = onTabs || (usable && (spec.kind === "slider" || spec.kind === "choice"));
        const leave = tabbed ? "Close" : trial.active ? "Go back" : "Back";
        const resets = usable && spec.reset !== undefined;
        // Every button of a pad is taken as the answer then.
        if (pane.waiting)
            return [session.padActive && !pane.waitsForKey ? hint("Press", "a button", 10)
                : hint("Esc", "Cancel", 10)];
        if (session.padActive) {
            const add = (action, label, rank) => {
                const name = Pads.button(prefs.buttons, action);
                if (name !== "") found.push(hint(name, label, rank));
            };
            if (changes) found.push(hint("←→", onTabs ? "Section" : "Change", 7));
            if (usable && verb !== "" && spec.kind !== "field") add("accept", verb, 8);
            if (resets) add("details", spec.resetLabel ?? "Reset", 5);
            const sectionKeys = [Pads.button(prefs.buttons, "previousCategory"),
                Pads.button(prefs.buttons, "nextCategory")].filter(name => name !== "").join("/");
            if (tabbed && !onTabs && sectionKeys !== "") found.push(hint(sectionKeys, "Section", 6));
            add("back", leave, 10);
            // Start closes as well; on a sub-page it is the only way to do so at once.
            if (!tabbed && !trial.active) add("settings", "Close", 4);
        } else {
            found.push(hint("↑↓", "Move", 6));
            if (changes) found.push(hint("←→", onTabs ? "Section" : "Change", 7));
            if (usable && verb !== "") found.push(hint("Enter", verb, 8));
            if (resets) found.push(hint("Del", spec.resetLabel ?? "Reset", 5));
            found.push(hint("Esc", leave, 10));
        }
        return found;
    }

    // With "~" for the home directory, as the user knows the file.
    function short(text: string): string {
        const home = Quickshell.env("HOME");
        return home ? text.split(home + "/").join("~/") : text;
    }

    function value(key: string): var {
        // Without a value of its own it follows the size of the others.
        if (key === "selectedSize" && !sizeSet()) return value("cardSize");
        return pending[key] !== undefined ? pending[key] : prefs[key];
    }

    // Whether "selectedSize" has a value of its own.
    function sizeSet(): bool {
        return pending.selectedSize !== undefined ? pending.selectedSize !== null : prefs.selectedSizeSet;
    }

    function put(key: string, value: var): void {
        if (!prefs.writable) return;
        pending = Object.assign({}, pending, { [key]: value });
        prefs.change({ [key]: value });
    }

    // The default, by leaving the key out of the file.
    function restore(key: string): void {
        if (!prefs.writable) return;
        pending = Object.assign({}, pending, { [key]: prefs.defaults[key] });
        prefs.change({ [key]: null });
    }

    function sourceOn(name: string): bool {
        return pending["source:" + name] ?? prefs.sourceOn(name);
    }

    function putSource(name: string, on: bool): void {
        if (!prefs.writable) return;
        pending = Object.assign({}, pending, { ["source:" + name]: on });
        prefs.change({ sources: { [name]: on } });
    }

    // What was not saved is said of the page on which it was, not of the next one.
    function turned(): void {
        if (status !== "Not saved") return;
        status = "";
        failed = false;
    }

    // Opens a sub-page.
    function open(next: Pane): void {
        turned();
        pane.cancel();
        trail = trail.concat([{ pane: sub, focus: focusId }]);
        // Nothing of the next one is picked before it is ready.
        focusId = "";
        sub = next;
        next.opened();
        enter();
    }

    function close(): void {
        if (sub === null) return;
        turned();
        const last = sub;
        const below = trail[trail.length - 1];
        trail = trail.slice(0, -1);
        focusId = "";
        sub = below.pane;
        last.closed();
        select(below.focus, true);
    }

    // Back to the section, on the row "id".
    function home(id: string): void {
        if (sub === null) return;
        const open = trail.map(below => below.pane).concat([sub]).filter(pane => pane !== null).reverse();
        turned();
        trail = [];
        focusId = "";
        sub = null;
        for (const pane of open) pane.closed();
        select(stops.includes(id) ? id : stops[stops.length > 1 ? 1 : 0], true);
    }

    // The pane hears of the end of a change it has started, if it is still in
    // sight then. "word" says in the line at the foot that it has worked.
    function expect(token: int, pane: Pane, word: string): void {
        if (token === 0) return;
        awaited = { token: token, pane: pane, word: word };
        caveat = "";
        brief.stop();
        status = "";
    }

    function say(text: string, isFailed: bool, stays: bool): void {
        status = text;
        failed = isFailed;
        if (stays || isFailed) brief.stop();
        else brief.restart();
    }

    // A button of the pad each, as one change.
    function putButtons(patch: var): void {
        if (!prefs.writable) return;
        pending = Object.assign({}, pending, { buttons: Object.assign({}, value("buttons"), patch) });
        prefs.change({ buttons: patch });
    }

    // While a field has the focus, what is typed goes to it.
    function syncEntry(): void {
        const spec = focusId === "" || focusId === "@tabs" ? null : pane.row(focusId);
        const entry = session.entry;
        if (spec !== null && spec.kind === "field" && spec.store !== undefined && (spec.enabled ?? true)) {
            const field = pane.key + "/" + focusId;
            if (!entry.active || entry.field !== field) session.beginEntry(field, spec.value, false);
        } else if (entry.active && !entry.masked) {
            session.endEntry();
        }
    }

    // To the row where a pane starts.
    function enter(): void {
        view.contentY = 0;
        const rows = stops.filter(id => id !== "@tabs");
        select(pane.start !== "" ? pane.start : rows[0] ?? "@tabs", true);
    }

    // Scrolled into sight if the keys or the pad brought the focus there; a
    // row under the pointer must not move away from it.
    function select(id: string, scroll: bool): void {
        if (id !== focusId) pane.cancel();
        focusId = id;
        focusAt = Math.max(0, stops.indexOf(id));
        syncEntry();
        if (scroll) Qt.callLater(reveal);
    }

    // "stay": on the tabs, where the focus was. An empty section, which leaves it
    // nowhere else to be, does not count as that for the next one.
    function show(index: int, stay: bool): void {
        const onTabs = stay || (focusId === "@tabs" && stops.length > 1);
        turned();
        pane.cancel();
        caveat = "";
        focusId = "";
        section = (index + sections.length) % sections.length;
        view.contentY = 0;
        if (onTabs) select("@tabs", true);
        else enter();
    }

    function move(step: int): void {
        const at = Math.max(0, Math.min(stops.length - 1, stops.indexOf(focusId) + step));
        select(stops[at], true);
    }

    // As many rows as fit, more or less.
    function movePage(step: int): void {
        move(step * Math.max(1, Math.floor(view.height / (textSize * 4)) - 1));
    }

    function reveal(): void {
        const at = pane.ids.indexOf(focusId);
        if (at < 0) {
            view.contentY = 0;
            return;
        }
        let top = 0;
        for (let i = 0; i < at; i++)
            top += (rows.itemAt(i)?.height ?? 0) + list.spacing;
        const bottom = top + (rows.itemAt(at)?.height ?? 0);
        const most = Math.max(0, list.height - view.height);
        const stopped = stops.indexOf(focusId);
        // At the ends, with the notes before and after them.
        const low = stopped === (tabbed ? 1 : 0) ? 0 : top;
        // Above the arrow's strip and the fade, which take the end of the view
        // while more follows.
        const high = stopped === stops.length - 1 ? list.height
            : Math.min(list.height, bottom + fade.height + view.strip);
        if (low < view.contentY) view.contentY = low;
        if (high > view.contentY + view.height) view.contentY = Math.min(top, high - view.height);
        view.contentY = Math.max(0, Math.min(most, view.contentY));
    }

    function scroll(by: real): void {
        view.contentY = Math.max(0, Math.min(Math.max(0, list.height - view.height), view.contentY + by));
    }

    function activate(): void {
        if (focusId === "@tabs") {
            move(1);
            return;
        }
        const spec = pane.row(focusId);
        if (spec === null || !(spec.enabled ?? true)) return;
        if (spec.kind === "switch") spec.set(!spec.on);
        else if (spec.kind === "choice") spec.set(spec.options[(chosen(spec) + 1) % spec.options.length].value);
        else if (spec.activate !== undefined) spec.activate();
    }

    function change(step: int): void {
        if (focusId === "@tabs") {
            show(section + step, true);
            return;
        }
        const spec = pane.row(focusId);
        if (spec === null || !(spec.enabled ?? true)) return;
        if (spec.kind === "switch") {
            if (spec.on !== step > 0) spec.set(step > 0);
        } else if (spec.kind === "slider") {
            const value = Math.max(spec.from, Math.min(spec.to, Math.round((spec.value + step * spec.step) * 100) / 100));
            if (value !== spec.value) spec.set(value);
        } else if (spec.kind === "choice") {
            const at = Math.max(0, Math.min(spec.options.length - 1, chosen(spec) + step));
            if (spec.options[at].value !== spec.value) spec.set(spec.options[at].value);
        }
    }

    // Which option of a row of kind "choice" is the current one.
    function chosen(spec: var): int {
        return spec.options.findIndex(option => option.value === spec.value);
    }

    function reset(): void {
        const spec = focusId === "@tabs" ? null : pane.row(focusId);
        if (spec !== null && (spec.enabled ?? true) && spec.reset !== undefined) spec.reset();
    }

    // Escape and B close one thing at a time; Start and the sign close the page.
    // Neither leaves a monitor on trial behind.
    function leave(all: bool): void {
        if (pane.waiting) {
            pane.cancel();
            if (!all) return;
        }
        if (trial.active) trial.revert();
        else if (sub !== null && !all) close();
        else session.settingsOpen = false;
    }

    function input(name: string, step: int): void {
        switch (name) {
        case "up": move(-1); break;
        case "down": move(1); break;
        case "left": change(-1); break;
        case "right": change(1); break;
        case "first": select(stops[tabbed && stops.length > 1 ? 1 : 0], true); break;
        case "last": select(stops[stops.length - 1], true); break;
        case "page": movePage(step); break;
        case "section": if (tabbed) show(section + step, false); break;
        case "accept": activate(); break;
        case "reset": reset(); break;
        case "back": leave(false); break;
        case "close": leave(true); break;
        }
    }

    // The pointer takes the focus once it has moved. Where it is first seen
    // counts as where it rests, as the page may have opened under it. Rows which
    // move under a resting pointer take nothing, so this looks at the place in
    // the window, not at what the rows report.
    function hovered(position: point): void {
        // Nor while something else would be lost: what is being typed into a
        // field, or the wait for a button. Without the keyboard the page stays
        // as it was left, also under a pointer on its way back.
        if (!keyboard || pane.waiting || (session.entry.active && !session.entry.masked)) {
            lastPointer = position;
            return;
        }
        const known = lastPointer.x >= 0;
        const moved = position.x !== lastPointer.x || position.y !== lastPointer.y;
        lastPointer = position;
        if (!known || !moved) return;
        const at = list.mapFromItem(null, position.x, position.y);
        const id = list.childAt(at.x, at.y)?.modelData;
        if (id !== undefined && id !== focusId && stops.includes(id)) select(id, false);
    }

    function report(): var {
        const rect = item => {
            const at = item.mapToItem(null, 0, 0);
            return { x: at.x, y: at.y, w: item.width, h: item.height };
        };
        const shown = [];
        for (let i = 0; i < rows.count; i++) {
            const item = rows.itemAt(i);
            if (item) shown.push(item.report());
        }
        const strip = [];
        for (let i = 0; i < tabs.count; i++) {
            const chip = tabs.itemAt(i);
            if (chip && tabStrip.visible)
                strip.push({ key: sections[i].key, text: chip.text, note: chip.note, marked: chip.marked,
                    filled: chip.filled, rect: rect(chip) });
        }
        return {
            section: sections[section].key, sub: pane === sections[section] ? "" : pane.key,
            title: title.text, focus: focusId, rect: rect(box), close: rect(cross), sign: cross.sign,
            back: back.visible ? rect(back) : null, tabs: strip, rows: shown, view: rect(rowArea),
            contentY: view.contentY, contentHeight: list.height, fade: fade.visible ? rect(fade) : null,
            more: more.visible ? rect(more) : null,
            banner: notice.visible ? { text: notice.text, rect: rect(notice), cut: notice.truncated } : null,
            status: status, failed: failed, waiting: pane.waiting,
            hints: { rect: rect(hints), text: hints.text },
            textSize: textSize, smallSize: smallSize
        };
    }

    onStopsChanged: {
        if (focusId === "") return;
        const at = stops.indexOf(focusId);
        if (at >= 0) focusAt = at;
        else select(stops[Math.max(0, Math.min(stops.length - 1, focusAt))] ?? "@tabs", true);
    }
    onWidthChanged: Qt.callLater(reveal)
    onHeightChanged: Qt.callLater(reveal)

    Component.onCompleted: {
        prefs.check();
        const entry = session.entries[session.selected];
        shelfGame = entry ? { id: entry.id, title: entry.title, source: entry.source } : null;
        const at = sections.findIndex(other => other.key === session.settingsSection);
        section = Math.max(0, at);
        if (sections[section] === games) own.refresh();
        hotkeys.refresh();
        enter();
    }
    Component.onDestruction: {
        pane.cancel();
        if (sub !== null) sub.closed();
        session.endEntry();
    }
    onSectionChanged: {
        if (sections[section] === games) own.refresh();
        // The config may have been edited meanwhile.
        else if (sections[section] === behaviour) hotkeys.refresh();
    }

    Connections {
        target: sheet.session.entry
        function onTextChanged(): void {
            const entry = sheet.session.entry;
            if (!entry.active || entry.masked || entry.field !== sheet.pane.key + "/" + sheet.focusId) return;
            const spec = sheet.pane.row(sheet.focusId);
            if (spec !== null && spec.store !== undefined) spec.store(entry.text);
        }
    }

    Connections {
        target: sheet.own
        function onFinished(token: int, reply: var): void {
            const awaited = sheet.awaited;
            if (awaited === null || awaited.token !== token) return;
            sheet.awaited = null;
            const warning = reply.warnings.join("; ");
            if (sheet.sub === awaited.pane) awaited.pane.done(reply);
            sheet.caveat = warning === "" ? "" : awaited.word + ", but note: " + sheet.short(warning);
            sheet.say(sheet.caveat || awaited.word, false, warning !== "");
        }
        function onFailed(token: int, status: int, message: string): void {
            const awaited = sheet.awaited;
            if (awaited === null || awaited.token !== token) return;
            sheet.awaited = null;
            sheet.say("Not saved", true, true);
            if (sheet.sub === awaited.pane) awaited.pane.broke(sheet.short(message));
        }
    }

    Connections {
        target: sheet.session
        function onPageInput(name: string, step: int): void {
            sheet.input(name, step);
        }
        // Asked for again while open.
        function onSettingsSectionChanged(): void {
            const at = sheet.sections.findIndex(other => other.key === sheet.session.settingsSection);
            if (at < 0 || !sheet.tabbed) return;
            sheet.focusId = "";
            sheet.show(at, false);
        }
    }

    Connections {
        target: sheet.trial
        function onActiveChanged(): void {
            if (sheet.trial.active) {
                while (sheet.sub !== null) sheet.close();
                sheet.enter();
            } else {
                sheet.section = 0;
                sheet.select("monitor", true);
            }
        }
    }

    Connections {
        target: sheet.prefs
        function onBusyChanged(): void {
            if (!sheet.prefs.busy) sheet.pending = {};
        }
        function onSaved(keys: var): void {
            sheet.status = "Saved";
            sheet.failed = false;
            brief.restart();
        }
        function onFailed(keys: var, message: string): void {
            brief.stop();
            sheet.status = "Not saved: " + message;
            sheet.failed = true;
        }
    }

    Timer {
        id: brief
        interval: 2000
        onTriggered: sheet.status = ""
    }

    PaneDisplay { id: display; page: sheet }
    PaneBehaviour { id: behaviour; page: sheet }
    PaneLaunchers { id: launchers; page: sheet }
    PaneHidden { id: hidden; page: sheet }
    PaneArtwork { id: artwork; page: sheet }
    PaneGames { id: games; page: sheet }
    PaneController { id: pad; page: sheet }
    PaneConfirm { id: confirm; page: sheet }

    Rectangle {
        id: box
        width: sheet.upright ? sheet.width - 2 * sheet.margin
            : Math.round(Math.min(sheet.width - 2 * sheet.margin,
                Math.max(sheet.textSize * 30, sheet.unit * 0.66, sheet.tabsNeed)))
        // In a tall window it stands on the covers and leaves the art above it, or
        // the other way round.
        readonly property real beyond: Theme.turned ? sheet.height - sheet.rowEdge : sheet.rowEdge
        height: sheet.upright
            ? Math.round(Math.min(sheet.textSize * 40,
                                  Math.max(sheet.textSize * 30, beyond - 2 * sheet.margin),
                                  sheet.height - 2 * sheet.margin))
            : sheet.height - 2 * sheet.margin
        x: sheet.upright ? sheet.margin : sheet.width - width - sheet.margin
        y: !sheet.upright ? sheet.margin : Theme.turned
            ? Math.min(sheet.height - sheet.margin - height, Math.round(sheet.rowEdge) + sheet.margin)
            : Math.max(sheet.margin, Math.round(sheet.rowEdge) - sheet.margin - height)
        radius: Theme.style.radius("panel", height, sheet.textSize)
        // Nearly opaque: covers showing through a panel this large distract.
        color: Theme.style.frost ? "transparent" : sheet.paper
        border.width: 1
        border.color: Theme.edge

        Frost {
            radius: box.radius
            tint: sheet.paper
            solid: true
        }

        // Takes what misses the controls, so that it does not go through.
        Press {
            anchors.fill: parent
            hoverEnabled: false
            onTouched: sheet.session.keysTaken()
        }

        Item {
            id: header
            x: sheet.padding
            y: sheet.padding
            width: box.width - 2 * sheet.padding
            height: Math.round(sheet.textSize * 2.1)

            Chip {
                id: back
                visible: sheet.sub !== null && !sheet.trial.active
                role: "button"
                x: sheet.inset
                anchors.verticalCenter: parent.verticalCenter
                textSize: sheet.smallSize
                text: "‹ Back"
                activateOnPress: true
                onTouched: sheet.session.keysTaken()
                onActivated: sheet.close()
            }

            Text {
                id: title
                x: back.visible ? back.x + back.width + Math.round(sheet.textSize * 0.7) : sheet.inset
                width: cross.x - x - sheet.padding / 2
                anchors.verticalCenter: parent.verticalCenter
                text: sheet.tabbed ? "Settings" : sheet.pane.title
                textFormat: Text.PlainText
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Math.round(sheet.textSize * 1.4)
                font.weight: Theme.bold
                elide: Text.ElideRight
            }

            CloseButton {
                id: cross
                x: parent.width - width
                width: parent.height
                height: parent.height
                sign: Math.round(sheet.textSize * 0.75)
                activateOnPress: true
                // Closing does not fetch the keys, only keeps those here.
                onTouched: if (sheet.keyboard) sheet.session.keysTaken()
                onActivated: sheet.session.closeSettings()
            }
        }

        // The sections, on as many lines as they take: one, where the page can
        // be wide enough for it (tabsNeed).
        Rectangle {
            id: tabStrip
            readonly property int edge: Math.round(sheet.textSize * 0.3)
            visible: sheet.tabbed
            x: sheet.padding
            y: header.y + header.height + Math.round(sheet.textSize * 0.4)
            width: header.width
            height: visible ? flow.height + 2 * edge : 0
            radius: Theme.style.radius("tabs", height, sheet.textSize)
            // With the focus the current tab is filled; a ring here would be a
            // second one around it.
            color: sheet.focusId === "@tabs" && sheet.keyboard ? Theme.style.tabsFocus : "transparent"

            Rectangle {
                visible: Theme.style.tabLine
                anchors.bottom: parent.bottom
                width: parent.width
                height: 1
                color: Theme.edge
            }

            Flow {
                id: flow
                x: sheet.inset
                y: tabStrip.edge
                width: parent.width - x - tabStrip.edge
                spacing: Math.round(sheet.smallSize * 0.35)

                Repeater {
                    id: tabs
                    model: sheet.sections.length

                    Chip {
                        required property int index
                        role: "tab"
                        textSize: sheet.smallSize
                        text: sheet.sections[index].title
                        note: sheet.sections[index].note
                        marked: index === sheet.section
                        filled: marked && sheet.focusId === "@tabs" && sheet.keyboard
                        activateOnPress: true
                        onTouched: sheet.session.keysTaken()
                        onActivated: {
                            sheet.show(index, false);
                            sheet.select("@tabs", false);
                        }
                        onWheeled: delta => sheet.show(sheet.section + (delta > 0 ? -1 : 1), false)
                    }
                }
            }
        }

        Text {
            id: notice
            visible: sheet.banner !== ""
            x: sheet.padding + sheet.inset
            y: (tabStrip.visible ? tabStrip.y + tabStrip.height : header.y + header.height)
                + Math.round(sheet.textSize * 0.5)
            width: box.width - x - sheet.padding
            text: sheet.banner
            textFormat: Text.PlainText
            color: Theme.style.warning
            font.family: Theme.font
            font.pixelSize: sheet.smallSize
            font.weight: Theme.regular
            wrapMode: Text.Wrap
            maximumLineCount: 5
            elide: Text.ElideRight
        }

        Item {
            id: view

            property real contentY: 0

            x: sheet.padding
            y: notice.y + (notice.visible ? notice.height : 0) + Math.round(sheet.textSize * (notice.visible ? 0.5 : 0))
            width: header.width
            height: Math.max(0, footer.y - y - gap)
            onHeightChanged: Qt.callLater(sheet.reveal)

            readonly property bool moreBelow: list.height - contentY - height > 1
            // Between the view and the footer.
            readonly property int gap: Math.round(sheet.textSize * 0.4)
            // What the rows give up at the end of the view while more follows: with
            // the gap under it, room for the arrow, so that it lies on none of them.
            readonly property int strip: more.height - gap

            // Where the rows are.
            Item {
                id: rowArea
                width: parent.width
                height: view.height - (view.moreBelow ? view.strip : 0)
                clip: true

                HoverHandler {
                    onPointChanged: if (hovered) sheet.hovered(point.scenePosition)
                }

                Column {
                    id: list
                    y: -view.contentY
                    width: parent.width - (marker.visible ? marker.width + 4 : 0)
                    spacing: Math.round(sheet.textSize * Theme.style.rowGap)
                    onHeightChanged: sheet.scroll(0)

                    Repeater {
                        id: rows
                        model: sheet.pane.ids

                        SettingsRow {
                            page: box.parent
                            width: list.width
                        }
                    }
                }

                // So that a row cut off does not look like a few specks. It is
                // still while the list is.
                Rectangle {
                    id: fade
                    visible: view.moreBelow
                    width: parent.width
                    height: sheet.textSize
                    y: parent.height - height
                    gradient: Gradient {
                        GradientStop {
                            position: 0
                            color: Qt.alpha(sheet.paper, 0)
                        }
                        GradientStop {
                            position: 1
                            color: sheet.paper
                        }
                    }
                }
            }

            // Says that more follows.
            Icon {
                id: more
                visible: view.moreBelow
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: rowArea.bottom
                name: "chevron"
                color: Theme.textDim
                size: Math.round(sheet.textSize * 0.9)
            }

            // Where the rows are within a longer list.
            Rectangle {
                id: marker
                visible: list.height > view.height
                x: view.width - width
                width: Math.max(3, Math.round(sheet.textSize * 0.22))
                height: Math.max(width * 4, view.height * view.height / Math.max(1, list.height))
                y: (view.height - height) * view.contentY / Math.max(1, list.height - view.height)
                radius: width / 2
                color: Theme.style.marker
            }

            // Over the rows, which would take the wheel; it takes no clicks.
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
                onWheel: wheel => sheet.scroll(-(wheel.angleDelta.y / 120) * sheet.textSize * 3.5)
            }
        }

        Column {
            id: footer
            x: sheet.padding
            y: box.height - height - Math.round(sheet.padding * 0.7)
            width: header.width
            spacing: Math.round(sheet.textSize * 0.3)

            // Keeps its height, so that nothing moves when it appears.
            Text {
                width: parent.width
                height: Math.round(sheet.smallSize * 1.4)
                text: sheet.status
                textFormat: Text.PlainText
                color: sheet.failed ? Theme.style.warning : Theme.textDim
                horizontalAlignment: Text.AlignHCenter
                font.family: Theme.font
                font.pixelSize: sheet.smallSize
                font.weight: Theme.regular
                elide: Text.ElideRight
            }

            Item {
                width: parent.width
                height: hints.height

                Hints {
                    id: hints
                    anchors.horizontalCenter: parent.horizontalCenter
                    keys: sheet.keyHints
                    textSize: sheet.smallSize
                    room: parent.width
                    width: implicitWidth
                    height: implicitHeight
                }
            }
        }
    }
}
