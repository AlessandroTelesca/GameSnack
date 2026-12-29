import QtQuick
import QtQuick.Effects
import "ui"
import "ui/Format.js" as Format

// One cover of the carousel. The item itself is where the pointer finds it and
// jumps to its place at once; what is drawn follows with an animation.
Item {
    id: card

    property var game: null
    property bool selected: false
    // Whether it is within the row and takes the pointer. The others only wait
    // outside, out of sight except for the peek.
    property bool interactive: false
    // Of a grown cover in the shape of a cover, by the size of the cards it is
    // one of, the selected one or the others; the sizes of what is drawn on it
    // follow from these. The selected one may be wider.
    property real basis
    property real basisHeight
    // Of the two sizes the larger, for which the pictures are read.
    property size read
    // The opacity of its place in the row.
    property real fade: 1
    // And how much it is darkened there.
    property real shade
    // The one waiting before the row, where the design shows it.
    property bool before: false
    // The one waiting after the row: seen faintly, as a sign that there is more.
    property bool peek: false
    property bool navActive: false
    // Navigation mode is on, also with the settings page over the shelf.
    property bool live: false
    // The keys go into the search field.
    property bool searching: false
    property bool favorite: false
    // Its game is on its way.
    property bool starting: false
    property bool animate: false
    // Of the selected card.
    property size grown
    property Item mask
    property size pixels: Qt.size(Math.ceil(read.width * Screen.devicePixelRatio),
                                  Math.ceil(read.height * Screen.devicePixelRatio))

    readonly property string coverUrl: Format.fileUrl(game?.cover)
    readonly property bool generated: coverUrl === "" || cover.status === Image.Error
    readonly property real hue: Format.hue(game?.id ?? "")
    readonly property alias face: face
    // The focus ring: how far it reaches beyond the cover, and its thickness.
    readonly property int ringReach: face.ring + face.stroke
    readonly property int ringStroke: face.stroke

    // Pointer position in window coordinates; entered: it was not on this card.
    signal pointed(position: point, entered: bool)
    signal unpointed
    signal activated
    signal wheeled(delta: real)

    // It has been started by other means than a press on it.
    function flash(): void {
        light.item?.flash();
    }

    // Of a wide card: how far it has become one, from 0 to 1, and what it shows.
    property real wide: selected ? 1 : 0
    readonly property var shows: wider.item

    // Over its neighbours where a glow reaches beyond it.
    z: selected && Theme.style.wideCard && (Theme.lightStyle === "pulse" || Theme.lightStyle === "breathe") ? 1 : 0

    Behavior on wide { enabled: card.animate; NumberAnimation { duration: Theme.move; easing.type: Easing.OutCubic } }

    property real drawX: x
    property real drawY: y
    property real drawWidth: width
    property real drawHeight: height

    Behavior on drawX { enabled: card.animate; NumberAnimation { duration: Theme.move; easing.type: Easing.OutCubic } }
    Behavior on drawY { enabled: card.animate; NumberAnimation { duration: Theme.move; easing.type: Easing.OutCubic } }
    Behavior on drawWidth { enabled: card.animate; NumberAnimation { duration: Theme.move; easing.type: Easing.OutCubic } }
    Behavior on drawHeight { enabled: card.animate; NumberAnimation { duration: Theme.move; easing.type: Easing.OutCubic } }

    Item {
        id: face
        x: card.drawX - card.x
        y: card.drawY - card.y
        width: card.drawWidth
        height: card.drawHeight
        opacity: card.interactive ? card.fade : card.peek || card.before ? Theme.style.peekOpacity : 0
        visible: opacity > 0

        // Where covers differ in shape the corners are the same on all of them.
        readonly property real radius: Theme.style.wideCard ? card.mask.radius
            : card.mask.radius * width / Math.max(1, card.mask.width)
        readonly property int ring: Theme.ringWidth(card.basis)
        // Thinner while searching, or it would drown the outline of the field.
        readonly property int stroke: card.searching ? Math.min(ring, Math.max(1, Math.round(card.basis * 0.008))) : ring

        // Turned while it is on its way, by as much as it has still to go.
        transform: Rotation {
            origin.x: face.width / 2
            origin.y: face.height / 2
            axis { x: 0; y: 1; z: 0 }
            angle: Theme.style.coverTilt * Math.max(-1, Math.min(1,
                (card.x + card.width / 2 - card.drawX - card.drawWidth / 2) / Math.max(1, 1.5 * card.basis)))
        }

        Behavior on opacity { NumberAnimation { duration: Theme.move } }

        RectangularShadow {
            // It would show through the peek.
            visible: !card.peek && !card.before
            anchors.fill: parent
            radius: face.radius
            blur: card.basis * (card.selected ? Theme.style.glowBlur : 0.09)
            offset.y: card.basis * (card.selected ? Theme.style.glowDrop : 0.045)
            // Its coloured glow, with the light "breathe".
            opacity: 0.25 + 0.75 * (light.item?.breath ?? 1)
            color: card.selected ? Theme.style.coverShadowSelected : Theme.style.coverShadow
        }

        // Keeps the ring apart from a bright wallpaper.
        Rectangle {
            visible: card.selected && card.navActive && face.ring > 0
            anchors.fill: parent
            anchors.margins: -card.ringReach - 1
            radius: face.radius + card.ringReach + 1
            color: "transparent"
            border.width: 1
            border.color: Theme.style.ringEdge
            antialiasing: true
        }

        // Focus ring of navigation mode.
        Rectangle {
            visible: card.selected && card.navActive && face.ring > 0
            anchors.fill: parent
            anchors.margins: -card.ringReach
            radius: face.radius + card.ringReach
            color: "transparent"
            border.width: face.stroke
            border.color: Theme.style.ringColor
            antialiasing: true
        }

        // The covers, rounded by one mask that all cards share.
        Item {
            anchors.fill: parent
            layer.enabled: face.visible
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: ownMask.item ?? card.mask
                maskThresholdMin: 0.5
                maskSpreadAtMin: 1
            }

            // In place of a missing cover. Laid out at the grown size and
            // scaled, so that the title does not reflow while the card grows.
            Rectangle {
                width: card.basis
                height: card.basisHeight
                transformOrigin: Item.TopLeft
                scale: face.width / Math.max(1, card.basis)
                visible: cover.status !== Image.Ready
                gradient: Gradient {
                    GradientStop { position: 0; color: Theme.style.tone(card.hue, 0.42, 0.4) }
                    GradientStop { position: 1; color: Theme.style.tone((card.hue + 0.1) % 1, 0.5, 0.13) }
                }

                Text {
                    visible: card.generated
                    anchors {
                        fill: parent
                        margins: Math.round(card.basis * 0.1)
                    }
                    text: card.game?.title ?? ""
                    textFormat: Text.PlainText
                    color: Theme.style.coverText
                    font.family: Theme.font
                    font.pixelSize: Math.max(9, Math.round(card.basis * 0.115))
                    font.weight: Theme.strong
                    verticalAlignment: Text.AlignBottom
                    wrapMode: Text.Wrap
                    maximumLineCount: 6
                    elide: Text.ElideRight
                }
            }

            Image {
                id: cover
                anchors.fill: parent
                source: card.coverUrl
                sourceSize: card.pixels
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }

            Loader {
                id: wider
                anchors.fill: parent
                active: Theme.style.wideCard && card.interactive && (card.selected || card.wide > 0)
                opacity: card.wide
                sourceComponent: WideCover {
                    game: card.game
                    full: card.grown
                    hue: card.hue
                }
            }

            // Sets the unselected covers back a little.
            Rectangle {
                anchors.fill: parent
                color: Theme.style.coverDimColor
                opacity: card.selected ? 0 : card.shade
                Behavior on opacity { NumberAnimation { duration: Theme.move } }
            }

            // Stands still: nothing is to be drawn while the game loads.
            Rectangle {
                anchors.fill: parent
                visible: card.starting
                color: "#a6000000"
            }
        }

        Rectangle {
            visible: card.starting
            anchors.centerIn: parent
            width: Math.min(parent.width, Math.ceil(wait.implicitWidth + wait.font.pixelSize * 1.6))
            height: Math.round(wait.font.pixelSize * 2.2)
            radius: Theme.style.radius("pill", height, wait.font.pixelSize)
            color: Theme.panel
            border.width: 1
            border.color: Theme.accent

            Text {
                id: wait
                anchors.centerIn: parent
                text: "Starting…"
                textFormat: Text.PlainText
                color: Theme.text
                font.family: Theme.font
                font.pixelSize: Math.max(10, Math.round(card.basis * 0.09))
                font.weight: Theme.strong
            }
        }

        // The mark of a favorite.
        Rectangle {
            visible: card.favorite
            width: Math.round(Math.min(parent.width, card.basis) * 0.19)
            height: width
            x: parent.width - width - Math.round(width * 0.25)
            y: Math.round(width * 0.25)
            radius: width / 2
            color: Theme.style.badge
            border.width: 1
            border.color: Theme.style.badgeEdge

            Icon {
                anchors.centerIn: parent
                name: "star"
                color: Theme.accent
                size: Math.round(parent.width * 0.66)
            }
        }

        // At rest, the selection is marked by size and a hairline only, and so it
        // is in navigation mode where no ring is wanted.
        Rectangle {
            visible: card.selected && (!card.navActive || face.ring === 0)
            anchors.fill: parent
            radius: face.radius
            color: "transparent"
            border.width: face.ring === 0 ? 1 : Theme.style.restWidth
            border.color: face.ring === 0 ? Theme.style.bareLine : Theme.style.restLine
        }

        // The light round the selected cover.
        Loader {
            id: light
            anchors.fill: parent
            active: Theme.style.wideCard && card.interactive
            sourceComponent: Decor {
                radius: face.radius
                focused: card.selected
                ownFocus: true
                quiet: true
                resting: !card.live && !pointer.containsMouse
                pressed: pointer.pressed
            }
        }
    }

    // Each its own where they differ in shape: one mask stretched over them
    // would have corners of all kinds.
    Loader {
        id: ownMask
        active: Theme.style.wideCard
        sourceComponent: Rectangle {
            width: face.width
            height: face.height
            radius: face.radius
            visible: false
            layer.enabled: true
            layer.smooth: true
        }
    }

    MouseArea {
        id: pointer
        // Whether this press has activated already.
        property bool spent: false
        anchors.fill: parent
        enabled: card.interactive
        hoverEnabled: true
        onEntered: card.pointed(mapToItem(null, mouseX, mouseY), true)
        onPositionChanged: mouse => card.pointed(mapToItem(null, mouse.x, mouse.y), false)
        onExited: card.unpointed()
        onPressed: {
            spent = card.navActive;
            if (spent) card.activated();
        }
        onClicked: if (!spent) card.activated()
        onWheel: wheel => card.wheeled(wheel.angleDelta.y || wheel.angleDelta.x)
    }
}
