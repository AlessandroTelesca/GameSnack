import QtQuick
import QtQuick.Effects
import QtQuick.Shapes

// The light of the design "modern" on a button or a cover: a soft still glow
// for as long as it is selected, and a light which runs once round its edge when
// it becomes so, quicker, brighter and with a flash when it does something.
// Nothing of it moves at rest, and only the still glow is there without
// animations.
Item {
    id: light

    // The Decor it lies on.
    property var button: null
    readonly property real radius: button ? Math.max(0, Math.min(button.radius, width / 2, height / 2)) : 0
    // Under the pointer, with the focus or the current one.
    readonly property bool lit: button !== null && (button.hovered || button.focused || button.marked)
    // On a fill of the accent, where it has to be paler than that.
    readonly property bool onAccent: button !== null && button.ink.hslLightness < 0.25
    readonly property color colour: onAccent ? Qt.tint(Theme.accent, "#a0ffffff") : Theme.accent
    // The width the rest is measured in.
    readonly property real thin: Math.max(1, Math.min(2, height / 36))
    // How far the light reaches beyond the outline.
    readonly property int reach: Math.ceil(12 * thin) + 6

    property bool armed: false
    property bool fast: false
    // From 0 to 1 in a lap.
    property real phase: 0

    function lap(quick: bool): void {
        if (!Theme.animations || button === null || !visible || width <= 0) return;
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

    // A button which comes into being selected is not one which becomes so.
    Component.onCompleted: Qt.callLater(() => light.armed = true)

    onLitChanged: {
        if (!armed) return;
        if (lit) lap(false);
        else if (!fast) halt();
    }

    Connections {
        target: light.button
        function onPressedChanged(): void {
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
        duration: (light.fast ? 440 : light.button?.quiet ? 900 : 760) * Theme.lightSlow
        easing.type: light.fast ? Easing.OutSine : Easing.InOutSine
        onRunningChanged: Theme.style.lightsRunning += running ? 1 : -1
    }

    // Also one which goes in the middle of its lap.
    Component.onDestruction: if (run.running) run.stop()

    // The still glow: an edge and what spills from it, outwards, or inwards
    // where it would be cut.
    Item {
        anchors.fill: parent
        opacity: light.lit ? 1 : 0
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
            out: (light.button?.inset ? -1 : 1) * 1.6 * light.thin
            round: light.radius
            border.width: 1.6 * light.thin
            border.color: Qt.alpha(Theme.accent, 0.34)
        }
        Ring {
            visible: !light.button?.quiet
            out: (light.button?.inset ? -1 : 1) * 3.6 * light.thin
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
        active: run.running
        sourceComponent: comet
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
            readonly property real way: Math.max(1, 2 * (box.width + box.height) - (8 - 2 * Math.PI) * corner)
            // It comes round and a little further.
            readonly property real head: light.phase * way * 1.15
            readonly property real strong: (light.fast ? 1.35 : 1) * (light.button?.quiet ? 0.8 : 1)

            opacity: Math.max(0, Math.min(1, light.phase * 8, (1 - light.phase) * 3.5))

            // What glows around it.
            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer
                layer.enabled: true
                layer.effect: MultiEffect {
                    autoPaddingEnabled: false
                    blurEnabled: true
                    blur: 1
                    blurMax: 32
                    brightness: 0.15
                    saturation: 0.2
                }

                LightStreak {
                    part: light.fast ? 0.46 : 0.3
                    way: streaks.way
                    head: streaks.head
                    box: streaks.box
                    corner: streaks.corner
                    strokeWidth: 8 * light.thin * streaks.strong
                    strokeColor: Theme.accent
                }
                LightStreak {
                    part: light.fast ? 0.2 : 0.1
                    way: streaks.way
                    head: streaks.head
                    box: streaks.box
                    corner: streaks.corner
                    strokeWidth: 5 * light.thin * streaks.strong
                    strokeColor: light.colour
                }
            }

            // The tail: shorter strokes over longer ones, so that it grows
            // brighter and broader towards its head.
            Repeater {
                model: 6

                Shape {
                    id: tail
                    required property int index

                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer

                    LightStreak {
                        part: (light.fast ? 0.62 : 0.46) * (1 - tail.index / 6.6)
                        way: streaks.way
                        head: streaks.head
                        box: streaks.box
                        corner: streaks.corner
                        strokeWidth: (0.9 + 0.24 * tail.index) * light.thin * streaks.strong
                        strokeColor: Qt.alpha(light.colour, 0.24 + 0.05 * tail.index)
                    }
                }
            }

            Shape {
                anchors.fill: parent
                preferredRendererType: Shape.CurveRenderer

                LightStreak {
                    part: light.fast ? 0.09 : 0.045
                    way: streaks.way
                    head: streaks.head
                    box: streaks.box
                    corner: streaks.corner
                    strokeWidth: 2.4 * light.thin * streaks.strong
                    strokeColor: Qt.tint(light.colour, "#d8ffffff")
                }
            }
        }
    }
}
