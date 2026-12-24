import QtQuick

// Darkens the wallpaper behind the text so that it stays readable on a bright
// one. Attached to the left edge and fading out to the right and towards the
// top, it has no edge of its own, and on a dark wallpaper it hardly shows.
//
// With a weaker backdrop it takes less of the wallpaper, but never behind the
// text: black at 0.6 over white leaves 5.3:1 for the light text.
Item {
    id: shade

    // From here down it has its full strength.
    property real solidFrom
    // How far the text on it reaches to the right.
    property real textRight

    // Painted small and stretched: there is no detail in it.
    Canvas {
        id: paint
        readonly property real full: Math.max(0.01, Math.min(1, shade.solidFrom / Math.max(1, shade.height)))
        readonly property real strength: Theme.backdrop
        // Of the least shade behind the text: none at full strength, where it is
        // as it is, and all of it from 0.9 down.
        readonly property real least: Math.min(1, (1 - strength) * 10)
        // Where the text ends; does not matter at full strength.
        readonly property real reach: least > 0
            ? Math.max(0, Math.min(1, shade.textRight / Math.max(1, shade.width))) : 0
        width: 256
        height: 256
        transform: Scale { xScale: shade.width / paint.width; yScale: shade.height / paint.height }
        onFullChanged: requestPaint()
        onStrengthChanged: requestPaint()
        onReachChanged: requestPaint()
        onPaint: {
            const context = getContext("2d");
            context.reset();
            const smooth = t => t * t * (3 - 2 * t);
            // Many stops along one curve, so that no edge shows anywhere.
            const fill = (gradient, alpha) => {
                for (let i = 0; i <= 32; i++)
                    gradient.addColorStop(i / 32, Qt.rgba(0, 0, 0, alpha(i / 32)));
                context.fillStyle = gradient;
            };
            const behind = x => x <= reach || reach >= 1 ? 1 : 1 - smooth((x - reach) / (1 - reach));
            fill(context.createLinearGradient(0, 0, width, 0),
                 x => 0.6 * Math.max(strength * (1 - smooth(x * x)), least * behind(x)));
            context.fillRect(0, 0, width, height);
            context.globalCompositeOperation = "destination-in";
            fill(context.createLinearGradient(0, 0, 0, height * full), smooth);
            context.fillRect(0, 0, width, height);
        }
    }
}
