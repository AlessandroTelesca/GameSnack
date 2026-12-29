import QtQuick
import QtQuick.Effects
import QtQuick.Shapes

// The light of the design "modern" on a button or a cover: a soft still glow
// for as long as it is selected, and, as "light" of the settings has it
// ("way"): "circle", a light which runs once round its edge when it becomes so;
// "pulse", a glow round the whole edge which swells twice instead; "breathe",
// that glow going softly up and down for as long as it is selected; or "still",
// nothing more. Each is quicker or brighter, with a flash, when it does
// something. Only "breathe" moves at rest, and only the still glow is there
// without animations.
Item {
    id: light

    // The Decor it lies on.
    property var button: null
    readonly property real radius: button ? Math.max(0, Math.min(button.radius, width / 2, height / 2)) : 0
    // Under the pointer, with the focus or the current one: what keeps a lap
    // going. The focus of a "calm" button is not one which comes to it.
    readonly property bool lit: button !== null
        && (button.hovered || (button.focused && !button.calm) || button.marked)
    // What has arrived since arrive() last looked.
    property bool pointed: false
    property bool focusCame: false
    // And glows on while the input is on it, under the pointer or with the focus
    // of the keys, so that only one thing does. A row has a ring of its own.
    readonly property bool held: button !== null && !button.inset
        && (button.hovered || (button.focused && !button.calm))
    // On a fill of the accent, where it has to be paler than that.
    readonly property bool onAccent: button !== null && button.ink.hslLightness < 0.25
    readonly property color colour: onAccent ? Qt.tint(Theme.accent, "#a0ffffff") : Theme.accent
    // The width the rest is measured in.
    readonly property real thin: Math.max(1, Math.min(2, height / 36))
    // How far the light reaches beyond the outline.
    readonly property int reach: Math.ceil(12 * thin) + 6

    readonly property string way: Theme.animations ? Theme.lightStyle : "still"
    // On a cover rather than a button.
    readonly property bool cover: button?.quiet ?? false
    // Selected with the input on it, shown and not covered: what may breathe. One
    // of them does (Theme.breather).
    readonly property bool breathable: way === "breathe" && Theme.awake && held && !button.resting
        && visible && width > 0
    readonly property bool breathing: breathable && Theme.breather === light
    // A breath takes 3 s, in steps of a thirtieth of a second: no more frames
    // than a slow change needs, whatever the monitor can do.
    readonly property int breathSteps: Math.round(3000 * Theme.lightSlow / 33)
    property int breathStep: 0
    // Of the glow of "pulse" and "breathe", from 0 to 1.
    readonly property real level: breathing
        ? 0.18 + 0.82 * (0.5 + 0.5 * Math.cos(2 * Math.PI * breathStep / breathSteps))
        : way === "pulse" && run.running ? swell(phase) : 0

    property bool armed: false
    property bool fast: false
    // From 0 to 1 in a lap.
    property real phase: 0

    // The pointer or the focus has arrived: one lap for the two together. None
    // for what came under a resting pointer. The focus which the pointer brings
    // is no arrival of its own: it has one on what it is on, which may be a
    // button in the row that takes the focus. A cover takes the focus only by
    // being selected, however that was done.
    function arrive(): void {
        if ((pointed && button.hovered && Theme.style.pointerCame())
                || (focusCame && button.focused && (button.quiet || !Theme.style.pointerActs())))
            lap(false);
        pointed = focusCame = false;
    }

    function lap(quick: bool): void {
        // Where nothing is to run on arrival, a press still has its flash.
        if (way === "still" || (way === "breathe" && !quick) || button === null || !visible || width <= 0) return;
        // Not made slower by what follows from a press, nor started again by
        // it: the press and what it does are one.
        if (fast && run.running && (!quick || phase < 0.6)) return;
        // One at a time: hovering along a row of buttons leaves none behind.
        if (!button.quiet) {
            const other = Theme.style.lapping;
            if (other !== null && other !== light && !quick) other.halt();
            Theme.style.lapping = light;
        }
        fast = quick;
        run.restart();
        const at = mapToItem(null, 0, 0);
        Theme.style.lightStarted({ x: at.x, y: at.y, w: width, h: height, quick: quick });
    }

    function halt(): void {
        run.stop();
    }

    // Of "pulse" along "phase": two swells, the second weaker, or for a press one
    // which is brighter.
    function swell(at: real): real {
        if (fast) return Math.sin(Math.PI * at);
        const wave = Math.sin(2 * Math.PI * at);
        return (at < 0.5 ? 0.85 : 0.6) * wave * wave;
    }

    // A button which comes into being selected is not one which becomes so.
    Component.onCompleted: {
        Theme.breathes(light, breathable);
        Qt.callLater(() => light.armed = true);
    }

    onLitChanged: if (armed && !lit && !fast) halt()
    onWayChanged: halt()
    onBreathableChanged: Theme.breathes(light, breathable)

    Connections {
        target: light.button
        // Later, when all that the same event changes has changed.
        function onHoveredChanged(): void {
            if (!light.armed || !light.button.hovered) return;
            light.pointed = true;
            Qt.callLater(light.arrive);
        }
        function onFocusedChanged(): void {
            if (!light.armed || !light.button.focused || light.button.calm) return;
            light.focusCame = true;
            Qt.callLater(light.arrive);
        }
        function onPressedChanged(): void {
            Theme.style.pointerPressedAt = Date.now();
            if (light.button.pressed) light.lap(true);
        }
        function onMarkedChanged(): void {
            if (light.armed && light.button.marked) light.lap(true);
        }
        function onFlashed(): void {
            light.lap(true);
        }
    }

    NumberAnimation {
        id: run
        target: light
        property: "phase"
        from: 0
        to: 1
        duration: (light.way === "pulse" ? (light.fast ? 520 : light.cover ? 1600 : 1400)
            : light.fast ? 440 : light.cover ? 900 : 760) * Theme.lightSlow
        easing.type: light.way === "pulse" ? Easing.Linear : light.fast ? Easing.OutSine : Easing.InOutSine
        onRunningChanged: Theme.style.lightsRunning += running ? 1 : -1
    }

    // A cover has a coloured shadow of its own, which breathes along.
    Binding {
        target: light.button
        property: "breath"
        value: light.breathing ? light.level : 1
        when: light.button !== null
    }

    // Also one which goes in the middle of its lap.
    Component.onDestruction: {
        if (run.running) run.stop();
        Theme.breathes(light, false);
    }

    Timer {
        interval: 33
        repeat: true
        running: light.breathing
        // Each time from its brightest, so that it is seen at once.
        onRunningChanged: light.breathStep = 0
        onTriggered: light.breathStep = (light.breathStep + 1) % light.breathSteps
    }

    // The still glow: an edge and what spills from it.
    Item {
        anchors.fill: parent
        // While it breathes the whole glow is what goes up and down.
        opacity: light.held && !light.breathing ? 1 : 0
        visible: opacity > 0

        Behavior on opacity {
            enabled: Theme.animations
            NumberAnimation { duration: 180 }
        }

        component Ring: Rectangle {
            property real out
            property real round
            anchors.fill: parent
            anchors.margins: -out
            radius: round + out
            color: "transparent"
        }

        // A cover has its coloured shadow for that, and its ring.
        Ring {
            visible: !light.button?.quiet
            round: light.radius
            border.width: light.thin
            border.color: Qt.alpha(light.colour, 0.9)
        }
        Ring {
            visible: !light.button?.quiet
            out: 1.6 * light.thin
            round: light.radius
            border.width: 1.6 * light.thin
            border.color: Qt.alpha(Theme.accent, 0.34)
        }
        Ring {
            visible: !light.button?.quiet
            out: 3.6 * light.thin
            round: light.radius
            border.width: 2 * light.thin
            border.color: Qt.alpha(Theme.accent, 0.13)
        }
    }

    // The flash of a press.
    Rectangle {
        anchors.fill: parent
        visible: run.running && light.fast
        radius: light.radius
        color: light.colour
        opacity: (light.button?.quiet ? 0.2 : 0.4) * (1 - light.phase) * (1 - light.phase)
    }

    // The running light, there only while it runs.
    Loader {
        anchors.fill: parent
        anchors.margins: -light.reach
        active: run.running && light.way === "circle"
        sourceComponent: comet
    }

    // The glow of "pulse" and "breathe". Only its opacity moves: nothing of it is
    // made or blurred anew for a frame.
    Loader {
        anchors.fill: parent
        active: light.breathing || (light.way === "pulse" && run.running)
        opacity: light.level
        sourceComponent: glow
    }

    // An edge, and rings outside it which grow fainter.
    Component {
        id: glow

        Item {
            id: halo

            // Wide and strong on a cover, to be seen from across a room.
            readonly property int rings: 14
            readonly property int step: Math.max(1, Math.round((light.cover
                ? Math.min(16 * light.thin, light.height * 0.08)
                : Math.min(9 * light.thin, light.height * 0.35)) / rings))

            Repeater {
                model: halo.rings

                Rectangle {
                    required property int index
                    anchors.fill: parent
                    anchors.margins: -(index + 1) * halo.step
                    radius: light.radius + (index + 1) * halo.step
                    color: "transparent"
                    border.width: halo.step
                    border.color: Qt.alpha(light.colour, 0.9 * Math.pow(1 - index / halo.rings, 1.5))
                }
            }

            // Paler than the ring of a cover, or it would be lost on that. A
            // cover whose outline is set to none has the soft rings alone.
            Rectangle {
                anchors.fill: parent
                visible: !light.cover || Theme.outline > 0
                radius: light.radius
                color: "transparent"
                border.width: Math.round(2 * light.thin)
                border.color: Qt.tint(light.colour, "#66ffffff")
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
            readonly property rect box: Qt.rect(light.reach + light.thin / 2, light.reach + light.thin / 2,
                                                Math.max(1, width - 2 * light.reach - light.thin),
                                                Math.max(1, height - 2 * light.reach - light.thin))
            readonly property real corner: Math.max(0, light.radius - light.thin / 2)
            readonly property real strong: (light.fast ? 1.35 : 1) * (light.button?.quiet ? 0.8 : 1)
            readonly property var core: light.outline(box, corner, 2.6 * light.thin * strong)
            readonly property var bloom: light.outline(box, corner, 7 * light.thin * strong)
            readonly property real way: Math.max(1, core.way)
            readonly property real nose: 8 * light.thin * strong
            // No longer than leaves room for itself on the longest side.
            readonly property real tail: Math.max(1, Math.min((light.fast ? 0.66 : 0.5) * way,
                                                              way - core.longest - nose - 1))
            // It comes round and a little further.
            readonly property real head: light.phase * way * 1.15
            readonly property color white: Qt.tint(light.colour, "#d8ffffff")

            opacity: Math.max(0, Math.min(1, light.phase * 8, (1 - light.phase) * 3.5))

            // What glows around it.
            Item {
                anchors.fill: parent
                layer.enabled: true
                layer.effect: MultiEffect {
                    autoPaddingEnabled: false
                    blurEnabled: true
                    blur: 1
                    blurMax: 32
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
                    white: Qt.tint(light.colour, "#50ffffff")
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
                    colour: light.colour
                    white: streaks.white
                }
            }
        }
    }
}
