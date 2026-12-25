import QtQuick
import QtQuick.Shapes

// The light which runs round an outline (Light.qml): a band of the outline in
// four sides and four corners, each filled with the falloff of the light as far
// as it lies on that part. The band stands still, only the ends of the gradients
// move, so that the light is one without steps along the whole way. One Shape
// for all of it: it costs less than one for each part.
Shape {
    id: band

    // See outline() of Light.qml.
    required property var parts
    // The way round, how far the light has got, its length, and how far it
    // fades out ahead.
    required property real way
    required property real head
    required property real tail
    required property real nose
    // Of the tail and of the head.
    required property color colour
    required property color white

    // Where the head is in the gradient.
    readonly property real peak: tail / (tail + nose)

    preferredRendererType: Shape.GeometryRenderer

    component Part: ShapePath {
        id: path

        required property var part
        // How far past the start of this part the head is.
        readonly property real here: ((band.head - part.from + band.nose) % band.way + band.way) % band.way
            - band.nose

        strokeWidth: -1
        startX: path.part.a.x
        startY: path.part.a.y

        fillGradient: LinearGradient {
            x1: path.part.x + path.part.ux * path.part.k * (path.here - band.tail)
            y1: path.part.y + path.part.uy * path.part.k * (path.here - band.tail)
            x2: path.part.x + path.part.ux * path.part.k * (path.here + band.nose)
            y2: path.part.y + path.part.uy * path.part.k * (path.here + band.nose)

            GradientStop { position: 0; color: Qt.alpha(band.colour, 0) }
            GradientStop { position: band.peak * 0.3; color: Qt.alpha(band.colour, 0.08) }
            GradientStop { position: band.peak * 0.55; color: Qt.alpha(band.colour, 0.24) }
            GradientStop { position: band.peak * 0.78; color: Qt.alpha(band.colour, 0.55) }
            GradientStop { position: band.peak * 0.92; color: Qt.alpha(Qt.tint(band.colour, Qt.alpha(band.white, 0.5)), 0.88) }
            GradientStop { position: band.peak; color: band.white }
            GradientStop { position: band.peak + (1 - band.peak) * 0.5; color: Qt.alpha(band.white, 0.55) }
            GradientStop { position: 1; color: Qt.alpha(band.white, 0) }
        }

        PathArc {
            x: path.part.b.x
            y: path.part.b.y
            radiusX: path.part.outer
            radiusY: path.part.outer
        }
        PathLine { x: path.part.c.x; y: path.part.c.y }
        PathArc {
            x: path.part.d.x
            y: path.part.d.y
            radiusX: path.part.inner
            radiusY: path.part.inner
            direction: PathArc.Counterclockwise
        }
        PathLine { x: path.part.a.x; y: path.part.a.y }
    }

    Part { part: band.parts[0] }
    Part { part: band.parts[1] }
    Part { part: band.parts[2] }
    Part { part: band.parts[3] }
    Part { part: band.parts[4] }
    Part { part: band.parts[5] }
    Part { part: band.parts[6] }
    Part { part: band.parts[7] }
}
