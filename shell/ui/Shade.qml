import QtQuick

// Darkens the wallpaper behind the text so that it stays readable on a bright
// one. Attached to the left edge and fading out to the right and towards the
// top, it has no edge of its own, and on a dark wallpaper it hardly shows.
// Over the ground it fades out less towards the top, and at last not at all:
// there the upper left would stay pale beside it.
//
// With the art weaker it takes less of the wallpaper, but never behind the
// text: black at 0.6 over white leaves 5.3:1 for the light text. Colour and
// strength are the design's.
Item {
    id: shade

    // From here down it has its full strength.
    property real solidFrom
    // How far the text on it reaches to the right.
    property real textRight
    // How wide it is with the art at full, and how wide it may be.
    property real plainWidth
    property real mostWidth

    // The least shade behind the text ends more sharply than the usual one: it
    // gets as much room to fade out in as the text takes.
    width: paint.least > 0 ? Math.max(plainWidth, Math.min(mostWidth, 2 * textRight)) : plainWidth

    // Painted small and stretched: there is no detail in it.
    Canvas {
        id: paint
        readonly property real full: Math.max(0.01, Math.min(1, shade.solidFrom / Math.max(1, shade.height)))
        readonly property real strength: Theme.artCover
        // Of the least shade behind the text: none at full strength, where it is
        // as it is, and all of it from 0.9 down.
        readonly property real least: Math.max(Theme.style.shadeHold, Math.min(1, (1 - strength) * 10))
        readonly property color ink: Theme.style.shade
        readonly property real most: Theme.style.shadeAlpha
        // Where the text ends; does not matter at full strength.
        readonly property real reach: least > 0
            ? Math.max(0, Math.min(1, shade.textRight / Math.max(1, shade.width))) : 0
        // The usual shade keeps its width within the wider one.
        readonly property real plain: least > 0 ? shade.plainWidth / Math.max(1, shade.width) : 1
        // What is left of it at the top.
        readonly property real atTop: Theme.groundCover
        width: 256
        height: 256
        transform: Scale { xScale: shade.width / paint.width; yScale: shade.height / paint.height }
        onFullChanged: requestPaint()
        onStrengthChanged: requestPaint()
        onInkChanged: requestPaint()
        onMostChanged: requestPaint()
        onReachChanged: requestPaint()
        onPlainChanged: requestPaint()
        onAtTopChanged: requestPaint()
        onPaint: {
            const context = getContext("2d");
            context.reset();
            const smooth = t => t * t * (3 - 2 * t);
            // Many stops along one curve, so that no edge shows anywhere.
            const fill = (gradient, alpha) => {
                for (let i = 0; i <= 32; i++)
                    gradient.addColorStop(i / 32, Qt.rgba(ink.r, ink.g, ink.b, alpha(i / 32)));
                context.fillStyle = gradient;
            };
            const usual = x => 1 - smooth(Math.min(1, x / plain) ** 2);
            const behind = x => x <= reach || reach >= 1 ? 1 : 1 - smooth((x - reach) / (1 - reach));
            fill(context.createLinearGradient(0, 0, width, 0),
                 x => most * Math.max(strength * usual(x), least * behind(x)));
            context.fillRect(0, 0, width, height);
            context.globalCompositeOperation = "destination-in";
            fill(context.createLinearGradient(0, 0, 0, height * full), t => atTop + (1 - atTop) * smooth(t));
            context.fillRect(0, 0, width, height);
        }
    }
}
