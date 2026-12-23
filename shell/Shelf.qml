import QtQuick

// A row of cards in the lower part of the window. Cards are direct children and
// positioned by hand so that the input mask notices every move.
Item {
    id: shelf

    required property Session session
    // Items that must receive pointer input.
    property var hitItems: []

    readonly property int count: session.entries.length
    readonly property int cardWidth: Math.round(Math.min(width * 0.12, height * 0.22))
    readonly property int cardHeight: Math.round(cardWidth * 1.5)
    readonly property int grownWidth: Math.round(cardWidth * 1.2)
    readonly property int grownHeight: Math.round(cardHeight * 1.2)
    readonly property int gap: Math.round(cardWidth * 0.12)
    // One card is always grown, so the row keeps its width and a card selected
    // by hovering still covers the pointer.
    readonly property int rowWidth: count * cardWidth + (grownWidth - cardWidth) + (count - 1) * gap
    readonly property int rowX: Math.round((width - rowWidth) / 2)
    readonly property int floorY: height - Math.round(height * 0.06)

    property point lastPointer: Qt.point(-1, -1)

    // Cards moving under a resting pointer must not take the selection away
    // from the keyboard.
    function pointAt(index: int, position: point): void {
        if (position === lastPointer) return;
        lastPointer = position;
        session.select(index);
    }

    function collectHitItems(): void {
        const items = [];
        for (let i = 0; i < cards.count; i++) {
            const item = cards.itemAt(i);
            if (item) items.push(item);
        }
        hitItems = items;
    }

    Repeater {
        id: cards
        model: shelf.session.entries
        onItemAdded: shelf.collectHitItems()
        onItemRemoved: shelf.collectHitItems()

        delegate: Card {
            required property int index
            required property var modelData

            title: modelData.title
            topColor: modelData.topColor
            bottomColor: modelData.bottomColor
            selected: index === shelf.session.selected
            activateOnPress: shelf.session.navActive

            width: selected ? shelf.grownWidth : shelf.cardWidth
            height: selected ? shelf.grownHeight : shelf.cardHeight
            x: shelf.rowX + index * (shelf.cardWidth + shelf.gap)
               + (index > shelf.session.selected ? shelf.grownWidth - shelf.cardWidth : 0)
            y: shelf.floorY - height

            onPointed: position => shelf.pointAt(index, position)
            onActivated: shelf.session.activate(index)
        }
    }

    Rectangle {
        visible: shelf.session.navActive
        anchors.horizontalCenter: parent.horizontalCenter
        y: shelf.floorY - shelf.grownHeight - height - shelf.gap
        width: hint.implicitWidth + hint.font.pixelSize * 2
        height: hint.implicitHeight + hint.font.pixelSize
        radius: height / 2
        color: "#e6101014"
        border.width: 1
        border.color: "white"

        Text {
            id: hint
            anchors.centerIn: parent
            text: "Navigation mode: Left/Right select, Enter open, Esc leave"
            color: "white"
            font.pixelSize: Math.max(12, Math.round(shelf.cardWidth * 0.08))
        }
    }
}
