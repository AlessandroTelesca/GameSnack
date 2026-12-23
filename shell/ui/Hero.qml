import QtQuick

// The art of one game, faded into the wallpaper, crossfading to the next one.
// Two layers take turns; the one out of sight holds nothing.
Item {
    id: hero

    property var game: null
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

    // Solid in the upper middle only, fading to nothing towards all four sides
    // and, more gently, in the corners.
    Canvas {
        id: edges
        width: Math.max(1, Math.ceil(hero.width / 2))
        height: Math.max(1, Math.ceil(hero.height / 2))
        // Painted, but not drawn.
        opacity: 0
        onPaint: {
            const context = getContext("2d");
            const smooth = (from, to, x) => {
                const t = Math.max(0, Math.min(1, (x - from) / (to - from)));
                return t * t * (3 - 2 * t);
            };
            // Many stops, so that no edge shows where one ramp meets the next.
            const fill = (gradient, alpha) => {
                for (let i = 0; i <= 32; i++)
                    gradient.addColorStop(i / 32, Qt.rgba(0, 0, 0, alpha(i / 32)));
                context.fillStyle = gradient;
            };
            context.reset();
            fill(context.createLinearGradient(0, 0, width, 0), x => smooth(0, 0.56, x) * (1 - smooth(0.74, 1, x)));
            context.fillRect(0, 0, width, height);
            context.globalCompositeOperation = "destination-in";
            fill(context.createLinearGradient(0, 0, 0, height), y => smooth(0, 0.24, y) * (1 - smooth(0.42, 1, y)));
            context.fillRect(0, 0, width, height);
            // An ellipse, to take the box out of the corners.
            context.scale(width, height);
            fill(context.createRadialGradient(0.62, 0.38, 0, 0.62, 0.38, 0.72), r => 1 - 0.85 * smooth(0.45, 1, r));
            context.fillRect(0, 0, 1, 1);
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
