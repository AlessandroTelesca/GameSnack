import QtQuick
import QtQuick.Effects
import "ui"
import "ui/Format.js" as Format
import "ui/Pads.js" as Pads

// Everything that is drawn: the art and the facts of the selected game, the play
// button, the categories and the carousel. Whatever takes the pointer is a direct
// child, or one of the category bar which lies over the whole window, and is
// moved by its own x and y, so that the input mask notices every move.
Item {
    id: shelf

    required property Session session
    // What the gamepad's buttons do, for the hints.
    required property var buttons
    // Items that must receive pointer input.
    property var hitItems: []

    readonly property var entries: session.entries
    readonly property int count: entries.length
    readonly property bool empty: session.library.ready && count === 0

    // Everything follows the size of the window.
    readonly property int unit: Math.min(width, height)
    readonly property int margin: Math.round(width * 0.055)
    // "cardPosition" at "top": the categories, the line and the covers at the
    // top, the text and the buttons below them.
    readonly property bool turned: Theme.turned
    // Where the row stands at the bottom. Below it: the scroll line and the
    // hints, which need their room also in a low window.
    readonly property int sill: height - Math.max(38, Math.round(height * 0.075))
    // The lower edge of the row, wherever it is.
    readonly property int floorY: turned ? rowTop + rowHeight : sill
    // Of the covers at size 1. Larger ones only as far as the facts keep their
    // room above the row, which in a low window is not much.
    readonly property int plainCardWidth: Math.round(Math.min(Math.max(width * 0.105, unit * 0.15), height * 0.20))
    readonly property int detailsText: Theme.style.type(Math.max(12, Math.round(unit * 0.0165)), 14, unit)
    readonly property int largestCardWidth: Math.floor(
        (sill - plainShelfSpace - 16 * detailsText - Math.round(margin * 0.3))
        / (Theme.style.coverAspect * scaleOf(0)))
    // Of the selected cover and of the others, each as set for it: the plain
    // size, what each has in its place is the design's (coverScale).
    readonly property int cardWidth: sizedWidth(Theme.cardSize)
    readonly property int selectedWidth: sizedWidth(Theme.selectedSize)
    readonly property int cardHeight: Math.round(cardWidth * Theme.style.coverAspect)
    readonly property int selectedHeight: Math.round(selectedWidth * Theme.style.coverAspect)
    readonly property int grownWidth: coverWidth(0)
    readonly property int grownHeight: coverHeight(0)
    // Of a grown cover in the shape of a cover; the selected one may be wider,
    // but leaves room for a neighbour on either side.
    readonly property int basisWidth: Math.round(selectedWidth * scaleOf(0))
    // The same by the size of the others, for what is drawn on them.
    readonly property int restWidth: Math.round(cardWidth * scaleOf(0))
    readonly property int restHeight: Math.round(cardHeight * scaleOf(0))
    // Of the tallest cover, the selected one unless it is set smaller.
    readonly property int rowHeight: Math.max(grownHeight, coverHeight(1))
    readonly property int widest: Math.max(basisWidth,
        width - 2 * margin - Math.min(2, Math.max(0, count - 1)) * (coverWidth(1) + selectedGap))
    readonly property int gap: Math.max(2, Math.round(cardWidth * Theme.style.coverGap),
        Theme.style.gapLeast(height, ringReach(cardWidth)))
    // On either side of the selected cover: as much as goes with its size, so
    // that its ring keeps clear of the others, and never less than "gap". With
    // both sizes alike it is that.
    readonly property int selectedGap: Math.max(gap, Math.round(selectedWidth * Theme.style.coverGap),
        Theme.style.gapLeast(height, ringReach(selectedWidth)),
        selectedWidth > cardWidth || Theme.outline > 1 ? ringReach(selectedWidth) + 1 : 0)
    // How many covers the row holds: as many as the design allows, or fewer in
    // a narrow window.
    readonly property int places: {
        let most = Theme.style.coverPlaces;
        while (most > 1 && widthOfRow(most) > width - 2 * margin) most--;
        return most;
    }
    readonly property int rowWidth: widthOfRow(places)
    // Turned: from the top the categories, as far from the upper edge as the
    // hints are from the lower one, the line under them, and the row, with room
    // above it for the ring of the selected cover and for what its glow shows.
    // None of the three follows from "turned", or switching would loop.
    readonly property int topBar: Math.max(barAir, Math.round((height - sill) * 0.65)) + Math.ceil(barHeight / 2)
    readonly property int topTrack: topBar + Math.floor(barHeight / 2) + Math.max(4, Math.round(height * 0.022))
    readonly property int topRow: topTrack + trackHeight + Math.max(ringReach(selectedWidth) + 3,
        Math.round(basisWidth * Theme.style.glowBlur * 0.6), Theme.style.wideCard ? 14 : 0)
    readonly property int rowTop: turned ? topRow : sill - rowHeight
    readonly property int barText: Theme.style.type(Math.max(12, Math.round(unit * 0.0172)), 14, unit)
    readonly property int barHeight: Theme.style.chipHeight(barText)
    // Kept free above the row for the categories, with room around them also in
    // a low window. A tall window has its room from its height.
    readonly property int plainShelfSpace: Math.max(Math.round(unit * 0.085), Math.round(height * 0.065),
        barHeight + 2 * Math.max(6, Math.round(unit * 0.02))) + Theme.style.barAir(height)
    // The focus ring grows with the covers, and reaches up into that room. One
    // set thicker than usual takes more of it only where the air under the
    // categories does not hold it, as a low window has no room to spare.
    readonly property int shelfSpace: {
        const room = plainShelfSpace + 2 * Math.max(0,
            Math.min(ringReach(selectedWidth), usualReach(selectedWidth)) - usualReach(plainCardWidth));
        const short_ = ringReach(selectedWidth) + 2 - Math.floor((room - barHeight) / 2);
        return Theme.outline > 1 ? room + 2 * Math.max(0, short_) : room;
    }
    // The line under the row, which tells where it is.
    readonly property int trackHeight: Math.max(2, Math.round(unit * 0.003))
    // The size of the sign which closes the facts, the message and the field.
    readonly property int closeSize: Math.round(barText * 0.65)
    readonly property int factsText: Theme.style.type(Math.max(13, Math.round(unit * 0.02)), 16, unit)
    readonly property int hintsY: Math.min(height - hints.implicitHeight - 1,
        sill + Math.round((height - sill) * 0.65 - hints.implicitHeight / 2))
    // The line under the row: above the hints also in a low window, and below
    // the focus ring. Turned, it is above the row, below the categories.
    readonly property int trackY: turned ? topTrack
        : sill + Math.max(2, Math.min(Math.max(Math.round(height * 0.022),
                                               Theme.outline > 1 ? ringReach(selectedWidth) + 2 : 0),
                                      hints.y - sill - trackHeight - 1))
    // The height of the categories: in the middle of the room above the row.
    readonly property int barAir: Math.max(4, Math.round((shelfSpace - barHeight) / 2))
    readonly property int barMiddle: turned ? topBar : sill - rowHeight - Math.round(shelfSpace / 2)
    // Turned, where the text may start below the row, and where the buttons
    // stand: close under the covers, with "textRoom" over them for a logo or a
    // title and its facts. What is left over stays below, with the art.
    readonly property int textTop: turned
        ? floorY + Math.max(ringReach(selectedWidth) + 3, Math.round(height * 0.022)) : 0
    readonly property int textRoom: Theme.style.wideCard ? factsText * 4 : Math.round(height * 0.17 + factsText * 2.2)
    readonly property int textApart: Math.round(height * 0.026)
    readonly property int playLine: {
        const lowest = hintsY - barAir - play.height;
        const spare = lowest - textTop - textRoom - textApart;
        const air = Math.max(0, Math.min(Math.round(spare * 0.4), Math.round(height * 0.03)));
        return Math.min(lowest, textTop + air + textRoom + textApart);
    }
    // What the settings page of a tall window stands on, or, turned, hangs from.
    readonly property int pageEdge: turned ? floorY : rowTop

    // Index of the first game within the row.
    property int first: 0
    // The game whose art and facts are shown: the selected one, once it lasts.
    property var shown: null
    // Set while the pointer itself changes the selection: the row then stays put.
    property bool pointing: false
    // Where the pointer was last seen.
    property point lastPointer: Qt.point(-1, -1)
    // Where the pointer was when it last selected a card.
    property point heldAt: Qt.point(-1, -1)
    property string hoverId: ""
    // The game which was selected last, and, while its card has still to show
    // that it has become that, the same in "due": only a selection of another
    // game sets it, so nothing else plays a light again. The first one is none.
    property string lastChosen: ""
    property string due: ""
    // The selected game at the last update.
    property string lastId: ""
    property real wheelTurn: 0

    // At once, unlike "shown": the panel and its buttons are about this one.
    readonly property var selectedGame: entries[session.selected] ?? null
    readonly property int detailsWidth: Math.round(Math.min(width - 2 * margin, Math.max(unit * 0.42, 260)))
    // No room beside the facts: the panel takes their place.
    readonly property bool stacked: width - margin - detailsWidth < info.x + info.width + gap
    readonly property var keyHints: {
        if (!session.navActive) return [];
        const hint = (key, label, rank) => ({ key: key, label: label, rank: rank });
        if (session.padActive) return padHints(hint);
        const found = [];
        // Without a game there is nothing to choose, play or mark.
        const games = count > 0;
        const favorite = selectedGame?.favorite ? "Unfavorite" : "Favorite";
        if (session.searching) {
            found.push(hint("Enter", "Done", 9), hint("←→", "Cursor", 5),
                       hint("Esc", session.search === "" ? "Close" : "Clear", 10));
            if (games) found.splice(1, 0, hint("↑↓", "Choose", 8));
        } else if (session.detailsOpen) {
            if (games)
                found.push(hint("←→", "Choose", 6), hint("Enter", "Play", 7), hint("F", favorite, 8),
                           hint("H", "Hide", 9));
            found.push(hint("Esc", "Close details", 10));
        } else {
            if (games) found.push(hint("←→", "Choose", 8), hint("Enter", "Play", 9));
            if (session.search !== "") {
                found.push(hint("Ctrl F", "Edit search", 7));
                if (games) found.push(hint("I", "Details", 5), hint("F", favorite, 4));
                found.push(hint("Esc", "Clear", 10));
            } else {
                if (games)
                    found.push(hint("↑↓", "Category", 6), hint("F", favorite, 4), hint("I", "Details", 5));
                found.push(hint("Ctrl F", "Search", 7), hint("Esc", "Leave", 10));
            }
            if (games && session.category === "favorites" && session.search === "")
                found.splice(2, 0, hint("Shift ←→", "Move", 3));
            // Without games it is the way to get some.
            found.splice(found.length - 1, 0, hint("S", "Settings", games ? 2 : 8));
        }
        if (session.undoTitle !== "" && !session.searching) found.unshift(hint("U", "Undo", 9));
        return found;
    }

    // The same for the buttons of a pad, as the settings have them.
    function padHints(hint: var): var {
        const found = [];
        const games = count > 0;
        const add = (action, label, rank) => {
            const name = Pads.button(buttons, action);
            if (name !== "") found.push(hint(name, label, rank));
        };
        const favorite = selectedGame?.favorite ? "Unfavorite" : "Favorite";
        if (session.searching) {
            add("accept", "Done", 9);
            if (games) found.push(hint("D-pad", "Choose", 8));
            add("back", session.search === "" ? "Close" : "Clear", 10);
            return found;
        }
        if (games) {
            found.push(hint("←→", "Choose", 6));
            add("accept", "Play", 9);
        }
        if (session.detailsOpen) {
            if (games) add("favorite", favorite, 8);
            add("back", "Close details", 10);
            return found;
        }
        if (games) {
            const category = [Pads.button(buttons, "previousCategory"), Pads.button(buttons, "nextCategory")]
                .filter(name => name !== "").join("/");
            if (session.search === "" && category !== "") found.push(hint(category, "Category", 5));
            add("details", "Details", 4);
            add("favorite", favorite, 3);
        }
        // With nothing open, a mode which came by itself has nothing to leave.
        if (session.search !== "") add("back", "Clear", 10);
        else if (!session.navAutomatic) add("back", "Leave", 7);
        add("settings", "Settings", games ? 2 : 8);
        return found;
    }

    // How far the focus ring reaches with covers of this plain size, see Card.
    function ringReach(cardWidth: int): int {
        return 2 * Theme.ringWidth(Math.round(cardWidth * scaleOf(0)));
    }

    // The same as the design has it, with "outline" at 1.
    function usualReach(cardWidth: int): int {
        return 2 * Math.max(2, Math.round(Math.round(cardWidth * scaleOf(0)) * Theme.style.ringRatio));
    }

    // Of the cover "offset" places from the selected one, as a factor.
    function scaleOf(offset: int): real {
        return offset === 0 ? Theme.style.selectedScale(height) : Theme.style.coverScale(offset);
    }

    // The plain width of a cover at a size of the settings.
    function sizedWidth(size: real): int {
        const width = Math.round(plainCardWidth * size);
        return size <= 1 ? width : Math.max(plainCardWidth, Math.min(width, largestCardWidth));
    }

    // Of the cover "offset" places from the selected one.
    function coverWidth(offset: int): int {
        const width = Math.round((offset === 0 ? selectedWidth : cardWidth) * scaleOf(offset)
                                 * Theme.style.coverStretch(offset));
        return offset === 0 ? Math.min(width, widest) : width;
    }

    function coverHeight(offset: int): int {
        return Math.round((offset === 0 ? selectedHeight : cardHeight) * scaleOf(offset));
    }

    // Behind the cover "offset" places from the selected one.
    function gapAfter(offset: int): int {
        return offset === 0 || offset === -1 ? selectedGap : gap;
    }

    // Of a row of this many covers, wherever in it the selection is.
    function widthOfRow(count: int): int {
        let most = 0;
        for (let selected = 0; selected < count; selected++) {
            let sum = 0;
            for (let i = 0; i < count; i++)
                sum += coverWidth(i - selected) + (i < count - 1 ? gapAfter(i - selected) : 0);
            most = Math.max(most, sum);
        }
        return most;
    }

    // Where a cover starts, from the left end of the row: "column" is its place
    // in the row, -1 before it, and "offset" its place from the selected one.
    function coverLeft(column: int, offset: int): int {
        let x = 0;
        for (let i = 0; i < column; i++) x += coverWidth(i - column + offset) + gapAfter(i - column + offset);
        for (let i = column; i < 0; i++) x -= coverWidth(i - column + offset) + gapAfter(i - column + offset);
        return x;
    }

    function clamp(value: int, low: int, high: int): int {
        return Math.max(low, Math.min(high, value));
    }

    // Scrolls the row as far as the selection needs and updates the cards.
    function sync(): void {
        if (width <= 0 || height <= 0) return;
        const selected = session.selected;
        // One more cover stays visible ahead of the keys and the wheel. A list
        // that changes around the same game leaves the row where it is.
        const stepped = !pointing && session.selectedId !== lastId;
        const ahead = stepped && places > 2 ? 1 : 0;
        lastId = session.selectedId;
        let start = Math.max(first, selected - places + 1 + ahead);
        start = Math.min(start, selected - ahead);
        // Or the selection keeps its place and the row moves under it.
        if (stepped && Theme.style.coverLead >= 0)
            start = selected - Math.min(Theme.style.coverLead, places - 1);
        first = clamp(start, 0, Math.max(0, count - places));

        // The row and one card on either side. A card stays the same item for as
        // long as its game is among them.
        const from = Math.max(0, first - 1);
        const wanted = entries.slice(from, first + places + 1).map(game => game.id);
        for (let i = slots.count - 1; i >= 0; i--)
            if (!wanted.includes(slots.get(i).gameId)) slots.remove(i);
        wanted.forEach((id, i) => {
            let at = i;
            while (at < slots.count && slots.get(at).gameId !== id) at++;
            if (at === slots.count) slots.insert(i, { gameId: id });
            else if (at !== i) slots.move(at, i, 1);
        });
        for (let i = 0; i < cards.count; i++)
            cards.itemAt(i).place(from + i);
        collectHitItems();
    }

    function collectHitItems(): void {
        const items = [];
        for (let i = 0; i < cards.count; i++) {
            const item = cards.itemAt(i);
            if (item && item.interactive) items.push(item);
        }
        if (play.visible) items.push(play);
        if (more.visible) items.push(more);
        if (gear.visible) items.push(gear);
        if (stow.visible) items.push(stow);
        items.push(...bar.hitItems);
        if (details.visible) items.push(details);
        if (toast.visible) items.push(toast);
        if (items.length !== hitItems.length || items.some((item, i) => item !== hitItems[i]))
            hitItems = items;
    }

    // Shows the selected game. Right away if nothing or a vanished game is
    // shown, or if only its data changed.
    function present(): void {
        const game = entries[session.selected] ?? null;
        const current = shown === null ? undefined : entries.find(other => other.id === shown.id);
        if (game === null || current === undefined || current.id === game.id) {
            settle.stop();
            shown = game;
        } else {
            shown = current;
            settle.restart();
        }
    }

    function update(): void {
        sync();
        present();
    }

    // What is where and what is shown, for the tests.
    function report(): string {
        const rect = (item, x, y) => ({ x: x, y: y, w: item.width, h: item.height });
        let peek = null;
        let cardLogo = false;
        const row = [];
        for (let i = 0; i < cards.count; i++) {
            const card = cards.itemAt(i);
            if (card.peek) {
                const seen = card.face.mapToItem(null, 0, 0);
                peek = { index: card.gameIndex, id: card.gameId, drawn: rect(card.face, seen.x, seen.y) };
            }
            if (!card.interactive) continue;
            const drawn = card.face.mapToItem(null, 0, 0);
            if (card.selected && card.shows) cardLogo = card.shows.logoShown;
            row.push({
                index: card.gameIndex, id: card.gameId, generated: card.generated,
                hit: rect(card, card.x, card.y), drawn: rect(card.face, drawn.x, drawn.y),
                favorite: card.favorite, starting: card.starting,
                // Of a wide card: what it shows.
                wide: card.shows ? { art: card.shows.art, logo: card.shows.logoShown, ready: card.shows.ready } : null,
                ring: card.selected && card.navActive ? { reach: card.ringReach, stroke: card.ringStroke } : null
            });
        }
        return JSON.stringify({
            window: { w: width, h: height },
            ready: session.library.ready, count: count, selected: session.selected,
            selectedId: session.selectedId, first: first, places: places, items: slots.count,
            gap: gap, cards: row, peek: peek, play: play.visible ? rect(play, play.x, play.y) : null,
            empty: empty, shown: shown?.id ?? "", title: shown ? info.title : "",
            logo: info.usesLogo || cardLogo, facts: info.facts, art: hero.kind,
            logoBox: info.usesLogo ? { w: info.logoSize.width, h: info.logoSize.height } : null,
            info: rect({ width: info.width, height: info.used }, info.x, info.y + info.height - info.used),
            infoShown: info.visible, favorite: info.favorite, playText: play.text,
            more: more.visible ? rect(more, more.x, more.y) : null,
            settings: gear.visible ? rect(gear, gear.x, gear.y) : null,
            stow: stow.visible ? rect(stow, stow.x, stow.y) : null,
            bar: bar.report(),
            details: details.visible ? details.report() : null,
            toast: toast.visible ? toast.report() : null,
            scroll: scroll.visible ? rect(scroll, scroll.x, scroll.y) : null,
            hints: hints.visible ? {
                rect: rect(hints, hints.x, hints.y), text: hints.text
            } : null
        });
    }

    // Cards appearing or moving under a resting pointer must not take the
    // selection, and a pointer crossing the row must not flip through it.
    // entered: the pointer is new on the card. That alone is no movement, as the
    // card may have come to it: it counts as where it rests.
    function pointAt(index: int, position: point, entered: bool): void {
        const moved = position.x !== lastPointer.x || position.y !== lastPointer.y;
        lastPointer = position;
        if (entered || !moved) return;
        // A selection may have moved another card under the pointer, which a
        // small movement must not select, and then the next one.
        if (heldAt.x >= 0 && Math.hypot(position.x - heldAt.x, position.y - heldAt.y)
                < cardWidth * Theme.style.hoverHold) return;
        const id = entries[index]?.id ?? "";
        if (index === session.selected) hover.stop();
        else if (!hover.running || hoverId !== id) {
            hoverId = id;
            hover.restart();
        }
    }

    function unpoint(id: string): void {
        if (hoverId === id) hover.stop();
    }

    function selectByPointer(index: int): void {
        pointing = true;
        session.select(index);
        pointing = false;
    }

    function activate(index: int): void {
        pointing = true;
        session.activate(index);
        pointing = false;
        // Nothing was started, and the press may have taken the keyboard.
        if (session.navActive) session.keysTaken();
    }

    function turnWheel(delta: real): void {
        if (delta * wheelTurn < 0) wheelTurn = 0;
        wheelTurn += delta;
        const steps = Math.trunc(wheelTurn / 120);
        if (steps === 0) return;
        wheelTurn -= steps * 120;
        session.select(session.selected - steps);
    }

    // Once everything that follows from the size has.
    onWidthChanged: Qt.callLater(update)
    onHeightChanged: Qt.callLater(update)
    onPlacesChanged: Qt.callLater(update)
    Component.onCompleted: {
        lastChosen = session.selectedId;
        update();
    }

    Connections {
        target: shelf.session
        function onSelectedIdChanged(): void {
            const id = shelf.session.selectedId;
            if (id === "" || id === shelf.lastChosen) return;
            shelf.due = shelf.lastChosen === "" || !Theme.style.cardLight ? "" : id;
            shelf.lastChosen = id;
        }
        function onChanged(): void {
            // The keys and the wheel win over a pointer on its way.
            if (!shelf.pointing) {
                hover.stop();
                shelf.heldAt = Qt.point(-1, -1);
            }
            shelf.update();
        }
        function onSettingsOpenChanged(): void {
            hover.stop();
        }
        // Also by the keys and the pad: the card shows it.
        function onPlayAsked(): void {
            for (let i = 0; i < cards.count; i++) {
                const card = cards.itemAt(i);
                if (card.selected) card.flash();
            }
        }
    }

    Connections {
        target: Theme
        function onDesignChanged(): void {
            Qt.callLater(shelf.update);
        }
    }

    // Of the game which is shown, for a design which takes its accent and its
    // glass from it.
    Binding {
        target: Theme
        property: "art"
        value: Theme.design === "modern" && shelf.shown
            ? Format.fileUrl(shelf.shown.hero || shelf.shown.cover) : ""
    }

    // And without a picture the hue it is drawn in.
    Binding {
        target: Theme
        property: "artHue"
        value: Theme.design === "modern" && shelf.shown && !(shelf.shown.hero || shelf.shown.cover)
            ? Format.hue(shelf.shown.id) : -1
    }

    Timer {
        id: hover
        interval: Theme.hoverDelay
        onTriggered: {
            const index = shelf.entries.findIndex(game => game.id === shelf.hoverId);
            if (index < 0) return;
            shelf.heldAt = shelf.lastPointer;
            shelf.selectByPointer(index);
        }
    }

    Timer {
        id: settle
        interval: Theme.settleDelay
        onTriggered: shelf.shown = shelf.entries[shelf.session.selected] ?? null
    }

    // Over the whole window: the art, and the ground behind it.
    Hero {
        id: hero
        anchors.fill: parent
        // Without a backdrop the art is not even read.
        game: Theme.backdrop > 0 ? shelf.shown : null
    }

    Shade {
        visible: shelf.count > 0 || shelf.empty
        plainWidth: shelf.height > shelf.width ? shelf.width : Math.round(shelf.width * Theme.style.shadeSpan)
        mostWidth: shelf.width
        height: shelf.height
        // Turned, the text is all below the row, and the shade has come by there.
        solidFrom: shelf.turned ? shelf.floorY : play.y - shelf.unit * Theme.style.shadeRise
        // One which holds behind the text does so as far as there is text.
        textRight: Theme.style.shadeHold > 0 ? info.x + info.drawnWidth + shelf.margin : info.x + info.width
    }

    InfoPanel {
        id: info
        x: shelf.margin
        width: Math.round(Math.min(shelf.width - 2 * shelf.margin, Math.max(shelf.width * 0.34, shelf.unit * 0.6)))
        height: Math.max(0, Math.min(play.y - shelf.textApart - shelf.textTop, Math.round(shelf.height * 0.42)))
        y: play.y - shelf.textApart - height
        visible: !(details.visible && shelf.stacked)
        room: Math.max(width, shelf.width - 2 * shelf.margin
            - (details.visible && !shelf.stacked ? shelf.detailsWidth + shelf.gap : 0))
        game: shelf.shown
        favorite: shelf.shown?.favorite ?? false
        source: !shelf.shown ? "" : shelf.shown.source === "manual" ? "Added by you"
            : shelf.session.sourceName(shelf.shown.source)
        logoWidth: Math.round(Math.min(width, shelf.unit * 0.48))
        logoHeight: Math.round(shelf.height * 0.19)
        titleSize: Math.max(12, Math.round(shelf.unit * 0.058))
        factSize: shelf.factsText
    }

    Text {
        id: emptyLine
        visible: shelf.empty
        x: shelf.margin
        // Next to the categories.
        y: shelf.turned ? shelf.trackY : play.y + play.height - height
        width: shelf.width - 2 * shelf.margin
        text: shelf.session.search !== "" ? "No matches" : "No games found yet"
        textFormat: Text.PlainText
        color: Theme.text
        font.family: Theme.font
        font.pixelSize: Theme.style.type(Math.max(13, Math.round(shelf.unit * 0.028)), 20, shelf.unit)
        font.weight: Theme.medium
        elide: Text.ElideRight
        style: Text.Raised
        styleColor: Theme.style.emptyHalo
    }

    PlayButton {
        id: play
        visible: shelf.count > 0
        x: shelf.margin
        y: shelf.turned ? shelf.playLine : shelf.rowTop - shelf.shelfSpace - height
        width: Math.round(implicitWidth)
        height: implicitHeight
        textSize: Theme.style.type(Math.max(14, Math.round(shelf.unit * 0.021)), 16, shelf.unit)
        busy: shelf.session.launchingId !== "" && shelf.session.launchingId === shelf.session.selectedId
        focused: shelf.session.navActive && !shelf.session.settingsOpen && !shelf.session.searching
        activateOnPress: shelf.session.navActive
        onActivated: shelf.activate(shelf.session.selected)
        onVisibleChanged: shelf.collectHitItems()
    }

    // Opens the panel with the facts.
    Chip {
        id: more
        role: "icon"
        visible: play.visible
        x: play.x + play.width + Math.round(play.textSize * 0.6)
        y: play.y
        width: play.height
        height: play.height
        textSize: Math.round(play.textSize * 1.1)
        text: "i"
        marked: shelf.session.detailsOpen
        activateOnPress: shelf.session.navActive
        onTouched: shelf.session.keysTaken()
        onActivated: shelf.session.toggleDetails()
        onVisibleChanged: Qt.callLater(shelf.collectHitItems)
    }

    CategoryBar {
        id: bar
        anchors.fill: parent
        visible: shelf.session.library.ready
            && (shelf.count > 0 || fieldShown || shelf.session.category !== "all")
        categories: shelf.session.categories
        current: shelf.session.search !== "" ? "" : shelf.session.category
        // Not "All" and one source which holds the same games.
        choices: categories.length > 2 || (categories.length === 2
            && (!categories[1].key.startsWith("source:") || categories[1].count !== categories[0].count))
        fieldShown: shelf.session.searching || shelf.session.search !== ""
        typing: shelf.session.searching
        text: shelf.session.search
        preedit: shelf.session.preedit
        cursor: shelf.session.cursor
        selectionStart: shelf.session.selectionStart
        selectionEnd: shelf.session.selectionEnd
        activateOnPress: shelf.session.navActive
        textSize: shelf.barText
        closeSize: shelf.closeSize
        start: shelf.margin
        end: gear.x - gap
        middle: shelf.barMiddle
        onTouched: shelf.session.keysTaken()
        onChosen: key => shelf.session.setCategory(key)
        onStepped: step => shelf.session.nextCategory(step)
        onSearchAsked: shelf.session.openSearch()
        onSearchCleared: shelf.session.closeSearch()
        onHitItemsChanged: shelf.collectHitItems()
    }

    // Opens the settings page. At the end of the row of the categories, and
    // there without them as well: an empty library may need a setting.
    Chip {
        id: gear
        role: "icon"
        visible: shelf.session.library.ready
        x: stow.x - bar.gap - width
        y: bar.middle - Math.round(height / 2)
        width: bar.chipHeight
        height: bar.chipHeight
        textSize: bar.textSize
        icon: "gear"
        activateOnPress: shelf.session.navActive
        onTouched: shelf.session.keysTaken()
        onActivated: shelf.session.openSettings("")
        onVisibleChanged: Qt.callLater(shelf.collectHitItems)
    }

    // Puts GameSnack away to the right. Outermost in that row.
    Chip {
        id: stow
        role: "icon"
        visible: gear.visible
        x: shelf.width - shelf.margin - width
        y: gear.y
        width: gear.width
        height: gear.height
        textSize: gear.textSize
        icon: Theme.style.awayIcon
        activateOnPress: shelf.session.navActive
        // Later, as this may take the surface away.
        onActivated: Qt.callLater(shelf.session.setPutAway, true)
        onVisibleChanged: Qt.callLater(shelf.collectHitItems)
    }

    // The rounded outlines of a cover: one for all cards which are not selected,
    // and one for the selected one, which may be of another size.
    component Outline: Rectangle {
        visible: false
        layer.enabled: true
        layer.smooth: true
    }

    Outline {
        id: outline
        width: shelf.restWidth
        height: shelf.restHeight
        radius: Theme.style.coverRadius(shelf.restWidth, shelf.unit)
    }

    Outline {
        id: chosenOutline
        width: shelf.grownWidth
        height: shelf.grownHeight
        radius: Theme.style.coverRadius(shelf.basisWidth, shelf.unit)
    }

    ListModel {
        id: slots
    }

    Repeater {
        id: cards
        model: slots

        delegate: Card {
            id: card

            required property string gameId
            property int gameIndex: -1
            // Place within the row; -1 and "places" wait just outside.
            property int column: 0
            property int selectedIndex: 0

            function place(index: int): void {
                gameIndex = index;
                column = index - shelf.first;
                selectedIndex = shelf.session.selected;
                game = shelf.entries[index];
                // A new card appears where it belongs; it moves from then on.
                if (!animate) Qt.callLater(() => card.animate = true);
            }

            selected: gameIndex === selectedIndex
            due: shelf.due === gameId
            onPlayed: shelf.due = ""
            favorite: game?.favorite ?? false
            starting: shelf.session.launchingId === gameId
            interactive: gameIndex >= 0 && column >= 0 && column < shelf.places
            peek: gameIndex >= 0 && column === shelf.places
            before: gameIndex >= 0 && column === -1 && Theme.style.peekBefore
            fade: Theme.style.coverFade(offset)
            shade: Theme.style.coverShade(offset)
            basis: selected ? shelf.basisWidth : shelf.restWidth
            basisHeight: selected ? shelf.grownHeight : shelf.restHeight
            // Read for the larger of the two, so that no cover is read anew as it
            // is selected.
            read: Qt.size(Math.max(shelf.basisWidth, shelf.restWidth), Math.max(shelf.grownHeight, shelf.restHeight))
            navActive: shelf.session.navActive && !shelf.session.settingsOpen
            searching: shelf.session.searching
            grown: Qt.size(shelf.grownWidth, shelf.grownHeight)
            mask: selected ? chosenOutline : outline

            readonly property int offset: gameIndex - selectedIndex

            width: shelf.coverWidth(offset)
            height: shelf.coverHeight(offset)
            x: {
                const at = shelf.margin + shelf.coverLeft(column, offset);
                return peek && Theme.style.peekCut ? Math.max(at, shelf.width - Math.round(width * 0.6)) : at;
            }
            // Covers of different heights stand on a common line, or, turned,
            // hang from one; "coverLift" moves them towards the middle.
            y: {
                const spare = Math.round((shelf.rowHeight - height) * Theme.style.coverLift);
                return shelf.turned ? shelf.rowTop + spare : shelf.floorY - height - spare;
            }

            onPointed: (position, entered) => shelf.pointAt(gameIndex, position, entered)
            onUnpointed: shelf.unpoint(gameId)
            onActivated: shelf.activate(gameIndex)
            onWheeled: delta => shelf.turnWheel(delta)
        }
    }

    // Where the row is within a longer list.
    Rectangle {
        id: scroll
        visible: shelf.count > shelf.places
        x: shelf.margin
        y: shelf.trackY
        width: Theme.style.wideTrack ? shelf.width - 2 * shelf.margin : shelf.rowWidth
        height: shelf.trackHeight
        radius: height / 2
        color: Theme.style.scrollTrack

        Rectangle {
            height: parent.height
            radius: height / 2
            width: Math.max(height * 4, parent.width * shelf.places / Math.max(1, shelf.count))
            x: (parent.width - width) * shelf.first / Math.max(1, shelf.count - shelf.places)
            color: Theme.style.scrollThumb
            Behavior on x { NumberAnimation { duration: Theme.move; easing.type: Easing.OutCubic } }

            // Keeps it apart from a bright wallpaper.
            Rectangle {
                anchors.fill: parent
                anchors.margins: -1
                radius: height / 2
                color: "transparent"
                border.width: 1
                border.color: Theme.style.scrollRim
            }
        }
    }

    Details {
        id: details
        // The settings page lies over it.
        visible: shelf.session.detailsOpen && shelf.selectedGame !== null && !shelf.session.settingsOpen
        game: shelf.selectedGame
        // "Source: Your games" would not say who put it there.
        source: !shelf.selectedGame ? "" : shelf.selectedGame.source === "manual" ? "Added by you"
            : shelf.session.sourceName(shelf.selectedGame.source)
        textSize: shelf.detailsText
        closeSize: shelf.closeSize
        activateOnPress: shelf.session.navActive
        // Right of the facts, level with the button; or in the place of the facts.
        // Turned, it starts below the covers and grows downwards, and reaches up
        // over them only where it has no room below.
        readonly property int lowest: shelf.stacked ? play.y - shelf.textApart : shelf.hintsY - 1
        readonly property int floor: shelf.stacked ? lowest
            : !shelf.turned ? play.y + play.height
            : Math.max(play.y + play.height, Math.min(lowest, ceiling + implicitHeight))
        width: shelf.stacked
            ? Math.min(shelf.width - 2 * shelf.margin, Math.max(shelf.detailsWidth, Math.round(shelf.unit * 0.62)))
            : shelf.detailsWidth
        // With a wide card the row is taller, and in a low window the panel
        // would reach into the message at the top.
        readonly property int ceiling: shelf.turned
            ? Math.max(shelf.barMiddle + Math.ceil(shelf.barHeight / 2) + 1,
                       Math.min(shelf.textTop, lowest - implicitHeight))
            : Theme.style.wideCard && toast.visible && !toast.beside
                ? toast.y + toast.height + 2 : Math.round(shelf.margin * 0.3)
        height: Math.min(implicitHeight, floor - ceiling)
        x: shelf.stacked ? shelf.margin : shelf.width - shelf.margin - width
        y: floor - height
        onTouched: shelf.session.keysTaken()
        onClosed: shelf.session.detailsOpen = false
        onFavored: shelf.session.favorite()
        onHid: shelf.session.hide()
        onVisibleChanged: Qt.callLater(shelf.collectHitItems)
    }

    Toast {
        id: toast
        // In the row of the categories if there is room, else at the top, or,
        // turned, at the bottom right of the buttons.
        readonly property int limit: gear.x - bar.gap
        readonly property bool beside: limit - implicitWidth >= bar.used + 2 * bar.gap
        // A failed start goes first. What was hidden shows again after it, and
        // "U" works meanwhile.
        readonly property bool failed: shelf.session.failedTitle !== ""
        visible: (failed || shelf.session.undoTitle !== "") && !shelf.session.settingsOpen
        title: failed ? shelf.session.failedTitle : shelf.session.undoTitle
        reason: shelf.session.failedReason
        textSize: bar.textSize
        closeSize: shelf.closeSize
        readonly property int clear: more.x + more.width + bar.gap
        room: shelf.width - shelf.margin - (shelf.turned ? clear : shelf.margin)
        activateOnPress: shelf.session.navActive
        width: implicitWidth
        height: implicitHeight
        // At the top it moves left of the facts where they reach up to it.
        readonly property int middle: Math.round((shelf.width - width) / 2)
        readonly property bool underFacts: details.visible && !shelf.stacked && details.y < y + height
            && details.y + details.height > y
        readonly property int free: shelf.turned ? Math.max(middle, clear) : middle
        x: beside ? limit - width
            : underFacts ? Math.max(shelf.turned ? clear : shelf.margin, Math.min(free, details.x - bar.gap - width))
            : free
        y: beside ? bar.middle - Math.round(height / 2)
            : shelf.turned ? shelf.hintsY - height - 4 : Math.round(shelf.margin * 0.4)
        onTouched: shelf.session.keysTaken()
        onUndone: shelf.session.undoHide()
        onDismissed: failed ? shelf.session.forgetFailure() : shelf.session.forgetHidden()
        onListed: shelf.session.openSettings("hidden")
        onVisibleChanged: Qt.callLater(shelf.collectHitItems)
    }

    // Under the row, only while the keys are GameSnack's. Takes no pointer.
    Hints {
        id: hints
        // The settings page shows its own.
        visible: shelf.session.navActive && !shelf.session.settingsOpen
        keys: shelf.keyHints
        textSize: Theme.style.type(Math.max(11, Math.round(shelf.unit * 0.0142)), 12, shelf.unit)
        room: shelf.width - 2 * shelf.margin
        x: shelf.margin
        y: shelf.hintsY
        width: implicitWidth
        height: implicitHeight
    }

    Binding {
        target: shelf.session
        property: "pageSize"
        value: shelf.places
    }
}
