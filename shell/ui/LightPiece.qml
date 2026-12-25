import QtQuick
import QtQuick.Shapes

// One side or one corner of the light which runs round an outline (Light.qml):
// a band of the outline, filled with the falloff of the light as far as it lies
// on this part. The band stands still, only the ends of the gradient move, so
// that the light is one without steps along the whole way.
Shape {
    id: piece

    // {x, y, ux, uy, k, from}: where the part starts, the direction from there
    // to where it ends, how much shorter that is than the way round a corner,
    // and how far round the outline it starts. {a, b, c, d, outer, inner}: its
    // corners and radii, 0 for a side.
    required property var part
    // The way round, how far the light has got, its length, and how far it
    // fades out ahead.
    required property real way
    required property real head
    required property real tail
    required property real nose
    // Of the tail and of the head.
    required property color colour
    required property color white

    // How far past the start of this part the head is.
    readonly property real here: ((head - part.from + nose) % way + way) % way - nose
    // Where the head is in the gradient.
    readonly property real peak: tail / (tail + nose)

    preferredRendererType: Shape.GeometryRenderer

    ShapePath {
        strokeWidth: -1
        startX: piece.part.a.x
        startY: piece.part.a.y

        fillGradient: LinearGradient {
            x1: piece.part.x + piece.part.ux * piece.part.k * (piece.here - piece.tail)
            y1: piece.part.y + piece.part.uy * piece.part.k * (piece.here - piece.tail)
            x2: piece.part.x + piece.part.ux * piece.part.k * (piece.here + piece.nose)
            y2: piece.part.y + piece.part.uy * piece.part.k * (piece.here + piece.nose)

            GradientStop { position: 0; color: Qt.alpha(piece.colour, 0) }
            GradientStop { position: piece.peak * 0.3; color: Qt.alpha(piece.colour, 0.08) }
            GradientStop { position: piece.peak * 0.55; color: Qt.alpha(piece.colour, 0.24) }
            GradientStop { position: piece.peak * 0.78; color: Qt.alpha(piece.colour, 0.55) }
            GradientStop { position: piece.peak * 0.92; color: Qt.alpha(Qt.tint(piece.colour, Qt.alpha(piece.white, 0.5)), 0.88) }
            GradientStop { position: piece.peak; color: piece.white }
            GradientStop { position: piece.peak + (1 - piece.peak) * 0.5; color: Qt.alpha(piece.white, 0.55) }
            GradientStop { position: 1; color: Qt.alpha(piece.white, 0) }
        }

        PathArc {
            x: piece.part.b.x
            y: piece.part.b.y
            radiusX: piece.part.outer
            radiusY: piece.part.outer
        }
        PathLine { x: piece.part.c.x; y: piece.part.c.y }
        PathArc {
            x: piece.part.d.x
            y: piece.part.d.y
            radiusX: piece.part.inner
            radiusY: piece.part.inner
            direction: PathArc.Counterclockwise
        }
        PathLine { x: piece.part.a.x; y: piece.part.a.y }
    }
}
