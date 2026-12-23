import QtQuick

// Darkens the wallpaper behind the text so that it stays readable on a bright
// one. Attached to the left edge and fading out to the right and towards the
// top, it has no edge of its own, and on a dark wallpaper it hardly shows.
Item {
    id: shade

    // From here down it has its full strength.
    property real solidFrom

    // Painted small and stretched: there is no detail in it.
    Canvas {
        id: paint
        readonly property real full: Math.max(0.01, Math.min(1, shade.solidFrom / Math.max(1, shade.height)))
        width: 256
        height: 256
        transform: Scale { xScale: shade.width / paint.width; yScale: shade.height / paint.height }
        onFullChanged: requestPaint()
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
            fill(context.createLinearGradient(0, 0, width, 0), x => 0.55 * (1 - smooth(Math.pow(x, 1.5))));
            context.fillRect(0, 0, width, height);
            context.globalCompositeOperation = "destination-in";
            fill(context.createLinearGradient(0, 0, 0, height * full), smooth);
            context.fillRect(0, 0, width, height);
        }
    }
}
