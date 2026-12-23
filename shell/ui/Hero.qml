import QtQuick

// The art of one game, faded into the wallpaper, crossfading to the next one.
// Two layers take turns; the one out of sight holds nothing.
Item {
    id: hero

    property var game: null
    // In a tall window the art is faded on both sides instead of running to the
    // right edge.
    property bool upright: false
    property HeroLayer front: first
    readonly property HeroLayer back: front === first ? second : first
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
        if (!fading && back.game !== null && back.ready) swap();
    }

    function swap(): void {
        fading = true;
        front = back;
        done.restart();
    }

    onGameChanged: show()

    // Slightly longer than the fade.
    Timer {
        id: done
        interval: Theme.fade + 30
        onTriggered: {
            hero.fading = false;
            hero.back.game = null;
            hero.show();
        }
    }

    // Runs to the top, and off the right edge of a wide window; fades to
    // nothing towards the other sides. The ramps are linear: where the mask is
    // applied they are smoothed (HeroLayer).
    Canvas {
        id: edges
        width: Math.max(1, Math.ceil(hero.width / 2))
        height: Math.max(1, Math.ceil(hero.height / 2))
        // Painted, but not drawn.
        opacity: 0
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
            fill(context.createLinearGradient(0, 0, width, 0), hero.upright
                 ? x => ramp(0, 0.56, x) * (1 - ramp(0.74, 1, x))
                 : x => ramp(0, 0.6, x));
            context.fillRect(0, 0, width, height);
            context.globalCompositeOperation = "destination-in";
            // The first few pixels, soft where a floating bar leaves a gap above.
            const top = context.createLinearGradient(0, 0, 0, 8);
            top.addColorStop(0, "transparent");
            top.addColorStop(1, "black");
            context.fillStyle = top;
            context.fillRect(0, 0, width, height);
            fill(context.createLinearGradient(0, 0, 0, height), y => 1 - ramp(0.42, 1, y));
            context.fillRect(0, 0, width, height);
        }
    }
    onUprightChanged: edges.requestPaint()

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
