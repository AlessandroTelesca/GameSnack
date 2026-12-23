import QtQuick
import QtQuick.Effects
import "ui"

// Everything that is drawn: the art and the facts of the selected game, the play
// button and the carousel. Whatever takes the pointer is a direct child and is
// moved by its own x and y, so that the input mask notices every move.
Item {
    id: shelf

    required property Session session
    // Items that must receive pointer input.
    property var hitItems: []

    readonly property var entries: session.entries
    readonly property int count: entries.length
    readonly property bool empty: session.library.ready && count === 0

    // Everything follows the size of the window.
    readonly property int unit: Math.min(width, height)
    readonly property int margin: Math.round(width * 0.055)
    readonly property int floorY: height - Math.round(height * 0.065)
    readonly property int cardWidth: Math.round(Math.min(Math.max(width * 0.105, unit * 0.15), height * 0.20))
    readonly property int cardHeight: Math.round(cardWidth * 1.5)
    readonly property int grownWidth: Math.round(cardWidth * 1.22)
    readonly property int grownHeight: Math.round(cardHeight * 1.22)
    readonly property int gap: Math.max(2, Math.round(cardWidth * 0.11))
    // How many covers the row holds: five, or fewer in a narrow window.
    readonly property int places: Math.max(1, Math.min(5,
        Math.floor((width - 2 * margin - (grownWidth - cardWidth) + gap) / Math.max(1, cardWidth + gap))))
    readonly property int rowWidth: places * cardWidth + (grownWidth - cardWidth) + (places - 1) * gap
    readonly property int rowTop: floorY - grownHeight
    // Kept free above the row for categories.
    readonly property int shelfSpace: Math.round(height * 0.065)

    // Index of the first game within the row.
    property int first: 0
    // The game whose art and facts are shown: the selected one, once it lasts.
    property var shown: null
    // Set while the pointer itself changes the selection: the row then stays put.
    property bool pointing: false
    // Where the pointer was last seen.
    property point lastPointer: Qt.point(-1, -1)
    property string hoverId: ""
    // The selected game at the last update.
    property string lastId: ""
    property real wheelTurn: 0

    function clamp(value: int, low: int, high: int): int {
        return Math.max(low, Math.min(high, value));
    }

    // Scrolls the row as far as the selection needs and updates the cards.
    function sync(): void {
        if (width <= 0 || height <= 0) return;
        const selected = session.selected;
        // One more cover stays visible ahead of the keys and the wheel. A list
        // that changes around the same game leaves the row where it is.
        const ahead = !pointing && session.selectedId !== lastId && places > 2 ? 1 : 0;
        lastId = session.selectedId;
        let start = Math.max(first, selected - places + 1 + ahead);
        start = Math.min(start, selected - ahead);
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
        const row = [];
        for (let i = 0; i < cards.count; i++) {
            const card = cards.itemAt(i);
            if (card.peek) {
                const seen = card.face.mapToItem(null, 0, 0);
                peek = { index: card.gameIndex, id: card.gameId, drawn: rect(card.face, seen.x, seen.y) };
            }
            if (!card.interactive) continue;
            const drawn = card.face.mapToItem(null, 0, 0);
            row.push({
                index: card.gameIndex, id: card.gameId, generated: card.generated,
                hit: rect(card, card.x, card.y), drawn: rect(card.face, drawn.x, drawn.y)
            });
        }
        return JSON.stringify({
            ready: session.library.ready, count: count, selected: session.selected,
            selectedId: session.selectedId, first: first, places: places, items: slots.count,
            gap: gap, cards: row, peek: peek, play: play.visible ? rect(play, play.x, play.y) : null,
            empty: empty, shown: shown?.id ?? "", title: shown ? info.title : "",
            logo: info.usesLogo, facts: info.facts, art: hero.kind,
            logoBox: info.usesLogo ? { w: info.logoSize.width, h: info.logoSize.height } : null,
            info: rect({ width: info.width, height: info.used }, info.x, info.y + info.height - info.used)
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
    Component.onCompleted: update()

    Connections {
        target: shelf.session
        function onChanged(): void {
            // The keys and the wheel win over a pointer on its way.
            if (!shelf.pointing) hover.stop();
            shelf.update();
        }
    }

    Timer {
        id: hover
        interval: Theme.hoverDelay
        onTriggered: {
            const index = shelf.entries.findIndex(game => game.id === shelf.hoverId);
            if (index >= 0) shelf.selectByPointer(index);
        }
    }

    Timer {
        id: settle
        interval: Theme.settleDelay
        onTriggered: shelf.shown = shelf.entries[shelf.session.selected] ?? null
    }

    Hero {
        id: hero
        readonly property bool portrait: shelf.height > shelf.width
        x: portrait ? 0 : Math.round(shelf.width * 0.2)
        width: shelf.width - x
        height: Math.round(portrait ? Math.min(shelf.height * 0.5, shelf.width * 0.8) : shelf.height * 0.74)
        upright: portrait
        game: shelf.shown
    }

    Shade {
        visible: shelf.count > 0 || shelf.empty
        width: shelf.height > shelf.width ? shelf.width : Math.round(shelf.width * 0.62)
        height: shelf.height
        solidFrom: play.y - shelf.unit * 0.18
    }

    InfoPanel {
        id: info
        x: shelf.margin
        width: Math.round(Math.min(shelf.width - 2 * shelf.margin, Math.max(shelf.width * 0.34, shelf.unit * 0.6)))
        height: Math.max(0, Math.min(play.y - Math.round(shelf.height * 0.026), Math.round(shelf.height * 0.42)))
        y: play.y - Math.round(shelf.height * 0.026) - height
        game: shelf.shown
        logoWidth: Math.round(Math.min(width, shelf.unit * 0.48))
        logoHeight: Math.round(shelf.height * 0.19)
        titleSize: Math.max(12, Math.round(shelf.unit * 0.058))
        factSize: Math.max(13, Math.round(shelf.unit * 0.02))
    }

    Text {
        id: emptyLine
        visible: shelf.empty
        x: shelf.margin
        y: play.y + play.height - height
        width: shelf.width - 2 * shelf.margin
        text: shelf.session.search !== "" ? "No matches" : "No games found yet"
        textFormat: Text.PlainText
        color: Theme.text
        font.family: Theme.font
        font.pixelSize: Math.max(13, Math.round(shelf.unit * 0.028))
        font.weight: Font.Medium
        elide: Text.ElideRight
        style: Text.Raised
        styleColor: "#c0000000"
    }

    PlayButton {
        id: play
        visible: shelf.count > 0
        x: shelf.margin
        y: shelf.rowTop - shelf.shelfSpace - height
        width: Math.round(implicitWidth)
        height: implicitHeight
        textSize: Math.max(14, Math.round(shelf.unit * 0.021))
        activateOnPress: shelf.session.navActive
        onActivated: shelf.activate(shelf.session.selected)
        onVisibleChanged: shelf.collectHitItems()
    }

    // The rounded outline of a cover, for all cards.
    Rectangle {
        id: outline
        width: shelf.grownWidth
        height: shelf.grownHeight
        radius: Math.round(width * 0.065)
        visible: false
        layer.enabled: true
        layer.smooth: true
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
            interactive: gameIndex >= 0 && column >= 0 && column < shelf.places
            peek: gameIndex >= 0 && column === shelf.places
            navActive: shelf.session.navActive
            grown: Qt.size(shelf.grownWidth, shelf.grownHeight)
            mask: outline

            width: selected ? shelf.grownWidth : shelf.cardWidth
            height: selected ? shelf.grownHeight : shelf.cardHeight
            x: shelf.margin + column * (shelf.cardWidth + shelf.gap)
               + (gameIndex > selectedIndex ? shelf.grownWidth - shelf.cardWidth : 0)
            y: shelf.floorY - height

            onPointed: (position, entered) => shelf.pointAt(gameIndex, position, entered)
            onUnpointed: shelf.unpoint(gameId)
            onActivated: shelf.activate(gameIndex)
            onWheeled: delta => shelf.turnWheel(delta)
        }
    }

    // Where the row is within a longer list.
    Rectangle {
        visible: shelf.count > shelf.places
        x: shelf.margin
        y: shelf.floorY + Math.round(shelf.height * 0.022)
        width: shelf.rowWidth
        height: Math.max(2, Math.round(shelf.unit * 0.003))
        radius: height / 2
        color: "#80909090"

        Rectangle {
            height: parent.height
            radius: height / 2
            width: Math.max(height * 4, parent.width * shelf.places / Math.max(1, shelf.count))
            x: (parent.width - width) * shelf.first / Math.max(1, shelf.count - shelf.places)
            color: Theme.text
            Behavior on x { NumberAnimation { duration: Theme.move; easing.type: Easing.OutCubic } }

            // Keeps it apart from a bright wallpaper.
            Rectangle {
                anchors.fill: parent
                anchors.margins: -1
                radius: height / 2
                color: "transparent"
                border.width: 1
                border.color: "#60000000"
            }
        }
    }
}
