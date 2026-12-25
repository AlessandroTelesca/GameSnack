import QtQuick
import QtQuick.Shapes

// One stroke of the light which runs round an outline (Light.qml): a dash of a
// part of the whole way, ending where the light has got to.
ShapePath {
    // Of the way round the outline, and how far along it the light is.
    property real part
    property real way
    property real head
    // The outline.
    property rect box
    property real corner

    fillColor: "transparent"
    strokeStyle: ShapePath.DashLine
    capStyle: ShapePath.RoundCap
    // In widths of the stroke, as Qt has them.
    dashPattern: [part * way / strokeWidth, (1 - part) * way / strokeWidth]
    dashOffset: ((part * way - head) % way + way) % way / strokeWidth

    PathRectangle {
        x: box.x
        y: box.y
        width: box.width
        height: box.height
        radius: corner
    }
}
