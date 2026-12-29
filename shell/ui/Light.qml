import QtQuick
import QtQuick.Effects
import QtQuick.Shapes

// The light of the design "modern" round the selected cover, as "light" of the
// settings has it ("way"): "circle", a light which runs once round its edge;
// "glow", a soft glow round it which swells once; or "still", nothing. Each plays
// as another game becomes the selected one, and quicker, with a flash, when its
// card is pressed or started. Nothing of it moves or is left to see at rest: the
// still glow of the selected cover is its coloured shadow (Card.qml).
Item {
    id: light

    property real radius
    // Its card is the selected one.
    property bool selected
    property bool pressed
    // It has become that, and the light has not shown it yet.
    property bool due
    // Of the game, for the tests.
    property string name
    // What was due has been seen to.
    signal played

    readonly property string way: Theme.animations ? Theme.lightStyle : "still"
    readonly property alias playing: run.running
    // The width the comet is measured in.
    readonly property real thin: Math.max(1, Math.min(2, height / 36))
    // The room the comet has beyond the outline.
    readonly property int room: Math.ceil(12 * thin) + 6
    // How far the glow reaches beyond the outline: little, and less on a small
    // cover.
    readonly property int reach: Math.max(4, Math.round(Math.min(24, height * 0.042)))
    // Of the glow, from 0 to 1: up and down again as one breath, or, quicker,
    // for a press.
    readonly property real level: way !== "glow" || !run.running ? 0
        : fast ? Math.sin(Math.PI * phase) : Math.pow(Math.sin(Math.PI * phase), 2)

    property bool fast: false
    // From 0 to 1 while it plays.
    property real phase: 0

    function play(quick: bool): void {
        if (way === "still" || width <= 0) return;
        // Not made slower by what follows from a press, nor started again by
        // it: the press and what it does are one.
        if (fast && run.running && (!quick || phase < 0.6)) return;
        fast = quick;
        run.restart();
        const at = mapToItem(null, 0, 0);
        Theme.style.lightStarted({ name: name, x: at.x, y: at.y, w: width, h: height, quick: quick });
    }

    function arrive(): void {
        if (!due) return;
        play(false);
        played();
    }

    // Later, when the card has its place.
    onDueChanged: if (due) Qt.callLater(arrive)
    Component.onCompleted: if (due) Qt.callLater(arrive)
    // The light of a card left behind stops.
    onSelectedChanged: if (!selected) run.stop()
    onPressedChanged: if (pressed) play(true)
    onWayChanged: run.stop()

    NumberAnimation {
        id: run
        target: light
        property: "phase"
        from: 0
        to: 1
        duration: (light.way === "glow" ? (light.fast ? 520 : 3000) : light.fast ? 440 : 900) * Theme.lightSlow
        easing.type: light.way === "glow" ? Easing.Linear : light.fast ? Easing.OutSine : Easing.InOutSine
        onRunningChanged: Theme.style.lightsRunning += running ? 1 : -1
    }

    // Also one which goes in the middle of it.
    Component.onDestruction: if (run.running) run.stop()

    // The flash of a press.
    Rectangle {
        anchors.fill: parent
        visible: run.running && light.fast
        radius: light.radius
        color: Theme.accent
        opacity: 0.2 * (1 - light.phase) * (1 - light.phase)
    }

    // The running light, there only while it runs.
    Loader {
        anchors.fill: parent
        anchors.margins: -light.room
        active: run.running && light.way === "circle"
        sourceComponent: comet
    }

    // The glow, there only while it swells. Only its opacity moves: nothing of
    // it is made anew for a frame.
    Loader {
        anchors.fill: parent
        active: run.running && light.way === "glow"
        opacity: light.level
        sourceComponent: glow
    }

    // Rings outside the edge which grow fainter, and no line: soft also at its
    // brightest.
    Component {
        id: glow

        Item {
            id: halo

            readonly property int step: Math.max(1, Math.ceil(light.reach / 16))
            readonly property int rings: Math.ceil(light.reach / step)

            Repeater {
                model: halo.rings

                Rectangle {
                    required property int index
                    anchors.fill: parent
                    anchors.margins: -(index + 1) * halo.step
                    radius: light.radius + (index + 1) * halo.step
                    color: "transparent"
                    border.width: halo.step
                    border.color: Qt.alpha(Theme.accent, 0.56 * Math.pow(1 - index / halo.rings, 2))
                }
            }
        }
    }

    // The sides and corners of an outline for a band of a width, clockwise from
    // the end of its upper left corner, see LightBand.
    function outline(box: rect, corner: real, width: real): var {
        const r = Math.max(0.5, corner);
        const out = width / 2;
        const into = Math.min(out, r - 0.01);
        const left = box.x, top = box.y, right = box.x + box.width, bottom = box.y + box.height;
        const flat = Math.max(0, box.width - 2 * r), steep = Math.max(0, box.height - 2 * r);
        const turn = Math.PI * r / 2, chord = Math.SQRT1_2;
        const parts = [];
        let from = 0;
        // From one point of the middle of the band to the next, with the way out
        // of the outline at both.
        const add = (x0, y0, ax, ay, x1, y1, bx, by, round, long) => {
            const across = Math.hypot(x1 - x0, y1 - y0);
            parts.push({
                x: x0, y: y0, from: from,
                ux: across > 0 ? (x1 - x0) / across : 0, uy: across > 0 ? (y1 - y0) / across : 0,
                k: long > 0 ? across / long : 0,
                a: Qt.point(x0 + ax * out, y0 + ay * out), b: Qt.point(x1 + bx * out, y1 + by * out),
                c: Qt.point(x1 - bx * into, y1 - by * into), d: Qt.point(x0 - ax * into, y0 - ay * into),
                outer: round ? r + out : 0, inner: round ? r - into : 0
            });
            from += long;
        };
        add(left + r, top, 0, -1, right - r, top, 0, -1, false, flat);
        add(right - r, top, 0, -1, right, top + r, 1, 0, true, turn);
        add(right, top + r, 1, 0, right, bottom - r, 1, 0, false, steep);
        add(right, bottom - r, 1, 0, right - r, bottom, 0, 1, true, turn);
        add(right - r, bottom, 0, 1, left + r, bottom, 0, 1, false, flat);
        add(left + r, bottom, 0, 1, left, bottom - r, -1, 0, true, turn);
        add(left, bottom - r, -1, 0, left, top + r, -1, 0, false, steep);
        add(left, top + r, -1, 0, left + r, top, 0, -1, true, turn);
        return { parts: parts, way: from, longest: Math.max(flat, steep, turn) };
    }

    Component {
        id: comet

        Item {
            id: streaks

            // Along the middle of the edge.
            readonly property rect box: Qt.rect(light.room + light.thin / 2, light.room + light.thin / 2,
                                                Math.max(1, width - 2 * light.room - light.thin),
                                                Math.max(1, height - 2 * light.room - light.thin))
            readonly property real corner: Math.max(0, light.radius - light.thin / 2)
            readonly property real strong: light.fast ? 1.08 : 0.8
            readonly property var core: light.outline(box, corner, 2.6 * light.thin * strong)
            readonly property var bloom: light.outline(box, corner, 4 * light.thin * strong)
            readonly property real way: Math.max(1, core.way)
            readonly property real nose: 8 * light.thin * strong
            // No longer than leaves room for itself on the longest side.
            readonly property real tail: Math.max(1, Math.min((light.fast ? 0.66 : 0.5) * way,
                                                              way - core.longest - nose - 1))
            // It comes round and a little further.
            readonly property real head: light.phase * way * 1.15
            readonly property color white: Qt.tint(Theme.accent, "#d8ffffff")

            opacity: Math.max(0, Math.min(1, light.phase * 8, (1 - light.phase) * 3.5))

            // What glows around it.
            Item {
                anchors.fill: parent
                layer.enabled: true
                layer.effect: MultiEffect {
                    autoPaddingEnabled: false
                    blurEnabled: true
                    blur: 1
                    blurMax: 18
                    brightness: 0.1
                    saturation: 0.2
                }

                LightBand {
                    anchors.fill: parent
                    parts: streaks.bloom.parts
                    way: streaks.way
                    head: streaks.head
                    tail: streaks.tail
                    nose: streaks.nose
                    colour: Theme.accent
                    // Not white, or the head would stand out as a blot.
                    white: Qt.tint(Theme.accent, "#50ffffff")
                }
            }

            // The line itself. Smoothed as one, so that no seam shows between
            // its parts.
            Item {
                anchors.fill: parent
                layer.enabled: true
                layer.smooth: true
                layer.samples: 4

                LightBand {
                    anchors.fill: parent
                    parts: streaks.core.parts
                    way: streaks.way
                    head: streaks.head
                    tail: streaks.tail
                    nose: streaks.nose
                    colour: Theme.accent
                    white: streaks.white
                }
            }
        }
    }
}
