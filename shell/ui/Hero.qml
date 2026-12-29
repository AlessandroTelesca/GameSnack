import QtQuick

// The art of one game over the wallpaper, faded into what is behind it (at the
// bottom instead of the top with the covers at the top),
// crossfading to the next one. Behind it, over the whole item, the ground: the
// same picture blurred and darkened, which takes the place of the wallpaper as
// far as the settings say (Theme). Two layers take turns; the one out of sight
// holds nothing.
Item {
    id: hero

    property var game: null
    // In a tall window the art is faded on both sides instead of running to the
    // right edge.
    readonly property bool upright: height > width
    readonly property bool grounded: Theme.groundCover > 0
    property HeroLayer front: first
    readonly property HeroLayer back: front === first ? second : first
    // Null while there is no ground.
    readonly property Ground frontGround: floor.item ? (front === first ? floor.item.one : floor.item.two) : null
    readonly property Ground backGround: floor.item ? (front === first ? floor.item.two : floor.item.one) : null
    readonly property string kind: front.kind

    property bool fading: false

    function show(): void {
        // The fading layer is still in sight and must not change.
        if (fading) return;
        if (game === null) {
            back.game = null;
            if (front.game !== null) swap();
        } else if (front.key === front.keyOf(game)) {
            back.game = null;
        } else {
            back.game = game;
            Qt.callLater(finish);
        }
    }

    // Brings the back layer up once its art is there.
    function finish(): void {
        if (!fading && back.game !== null && back.ready && (backGround?.ready ?? true)) swap();
    }

    function swap(): void {
        fading = true;
        front = back;
        fadeGround();
        // Without a fade there is nothing to wait for, and a timer which fires
        // may draw two more frames.
        if (Theme.fade > 0) done.restart();
        else Qt.callLater(hero.faded);
    }

    // The new ground comes in over the old one, which stays opaque beneath it,
    // so that the wallpaper never shows through. Only with no new one the old
    // one goes, to the plain ground.
    function fadeGround(): void {
        groundFade.stop();
        if (!floor.item) return;
        frontGround.z = 1;
        backGround.z = 0;
        frontGround.opacity = 0;
        groundFade.target = front.game !== null ? frontGround : backGround;
        groundFade.to = front.game !== null ? 1 : 0;
        if (Theme.fade > 0) groundFade.start();
        else groundFade.target.opacity = groundFade.to;
    }

    function faded(): void {
        fading = false;
        groundFade.complete();
        if (backGround) backGround.opacity = 0;
        back.game = null;
        show();
    }

    onGameChanged: show()

    // Slightly longer than the fade.
    Timer {
        id: done
        interval: Theme.fade + 30
        onTriggered: hero.faded()
    }

    NumberAnimation {
        id: groundFade
        property: "opacity"
        duration: Theme.fade
        easing.type: Easing.InOutQuad
    }

    // Small and stretched: that is all there is in it, and it costs next to
    // nothing. An eighth of the size, but never more than 240 across: it is
    // blurred by so many of its own pixels, and in a larger one shapes would
    // show again. As one layer, so that its opacity is that of the whole. It
    // exists only while the settings ask for it: a layer switched off and on
    // again out of sight would stay empty.
    Loader {
        id: floor
        active: hero.grounded

        sourceComponent: Item {
            id: small

            readonly property alias one: pictureOne
            readonly property alias two: pictureTwo

            readonly property real shrink: Math.max(8, Math.max(hero.width, hero.height) / 240)

            width: Math.ceil(hero.width / shrink)
            height: Math.ceil(hero.height / shrink)
            transform: Scale {
                xScale: hero.width / Math.max(1, small.width)
                yScale: hero.height / Math.max(1, small.height)
            }
            opacity: Theme.groundCover
            layer.enabled: true
            layer.smooth: true

            // Where there is no picture.
            Rectangle {
                anchors.fill: parent
                color: Theme.ground
            }

            component Picture: Ground {
                anchors.fill: parent
                onReadyChanged: Qt.callLater(hero.finish)
                // As it would be had it been there all along.
                Component.onCompleted: {
                    z = of === hero.front ? 1 : 0;
                    opacity = of === hero.front && of.game !== null ? 1 : 0;
                }
            }

            Picture { id: pictureOne; of: first }
            Picture { id: pictureTwo; of: second }
        }
    }

    // Where the sharp art is.
    Item {
        id: area
        x: hero.upright ? 0 : Math.round(hero.width * 0.2)
        // Turned over with the rest: at the bottom, behind the text.
        y: Theme.turned ? hero.height - height : 0
        width: hero.width - x
        height: Math.round(hero.upright ? Math.min(hero.height * 0.5, hero.width * 0.8) : hero.height * 0.74)
        opacity: Theme.artCover

        // Runs to the top, or turned to the bottom, and off the right edge of a
        // wide window; fades to nothing towards the other sides. A fade at that
        // edge, however short, would be a bright line along the edge of the
        // screen on a bright wallpaper. The ramps are linear: where the mask is applied they are
        // smoothed (HeroLayer).
        Canvas {
            id: edges
            width: Math.max(1, Math.ceil(area.width / 2))
            height: Math.max(1, Math.ceil(area.height / 2))
            // Painted, but not drawn.
            opacity: 0
            // Whether the art of a tall window runs off its right edge.
            readonly property bool bleeds: Theme.style.artBleeds
            onBleedsChanged: requestPaint()
            readonly property bool turned: Theme.turned
            onTurnedChanged: requestPaint()
            onPaint: {
                const context = getContext("2d");
                const ramp = (from, to, x) => Math.max(0, Math.min(1, (x - from) / (to - from)));
                // Many stops, so that no edge shows where one ramp meets the next.
                const fill = (gradient, alpha) => {
                    for (let i = 0; i <= 50; i++)
                        gradient.addColorStop(i / 50, Qt.rgba(0, 0, 0, alpha(i / 50)));
                    context.fillStyle = gradient;
                };
                context.reset();
                fill(context.createLinearGradient(0, 0, width, 0), !hero.upright ? x => ramp(0, 0.6, x)
                     : bleeds ? x => ramp(0, 0.56, x) : x => ramp(0, 0.56, x) * (1 - ramp(0.74, 1, x)));
                context.fillRect(0, 0, width, height);
                context.globalCompositeOperation = "destination-in";
                fill(context.createLinearGradient(0, 0, 0, height),
                     turned ? y => ramp(0, 0.58, y) : y => 1 - ramp(0.42, 1, y));
                context.fillRect(0, 0, width, height);
            }
        }

        component Layer: HeroLayer {
            anchors.fill: parent
            mask: edges
            opacity: game !== null && hero.front === this ? 1 : 0
            onReadyChanged: Qt.callLater(hero.finish)

            Behavior on opacity {
                NumberAnimation { duration: Theme.fade; easing.type: Easing.InOutQuad }
            }
        }

        Layer { id: first }
        Layer { id: second }
    }

    onUprightChanged: edges.requestPaint()
}
