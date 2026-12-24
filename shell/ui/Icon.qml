import QtQuick
import QtQuick.Shapes

// The few signs that are drawn rather than typed: no font has them all.
Item {
    id: icon

    // "star", "star-outline", "search", "close" or "gear".
    property string name
    readonly property bool outlined: name === "star-outline"
    property color color: Theme.text
    property real size

    implicitWidth: size
    implicitHeight: size

    Shape {
        anchors.fill: parent
        visible: icon.name === "star" || icon.outlined
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: icon.outlined ? Math.max(1, icon.size * 0.09) : -1
            strokeColor: icon.color
            fillColor: icon.outlined ? "transparent" : icon.color
            joinStyle: ShapePath.RoundJoin
            // Five points, the first one up.
            PathPolyline {
                path: {
                    const points = [];
                    // The outline reaches half its width beyond the path.
                    const scale = icon.outlined ? 0.92 : 1;
                    for (let i = 0; i <= 10; i++) {
                        const radius = icon.size * (i % 2 ? 0.22 : 0.52) * scale;
                        points.push(Qt.point(icon.size / 2 + radius * Math.sin(i * Math.PI / 5),
                                             icon.size * 0.54 - radius * Math.cos(i * Math.PI / 5)));
                    }
                    return points;
                }
            }
        }
    }

    Shape {
        anchors.fill: parent
        visible: icon.name === "search"
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeColor: icon.color
            strokeWidth: Math.max(1.5, icon.size * 0.13)
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
                centerX: icon.size * 0.42
                centerY: icon.size * 0.42
                radiusX: icon.size * 0.32
                radiusY: icon.size * 0.32
                startAngle: 0
                sweepAngle: 360
            }
        }

        ShapePath {
            strokeColor: icon.color
            strokeWidth: Math.max(1.5, icon.size * 0.13)
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            startX: icon.size * 0.66
            startY: icon.size * 0.66
            PathLine { x: icon.size * 0.92; y: icon.size * 0.92 }
        }
    }

    // Eight teeth around a hole.
    Shape {
        anchors.fill: parent
        visible: icon.name === "gear"
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeWidth: -1
            fillColor: icon.color
            fillRule: ShapePath.OddEvenFill

            PathPolyline {
                path: {
                    const points = [];
                    for (let tooth = 0; tooth <= 8; tooth++) {
                        // Up the flank, along the tip and down to the next gap.
                        for (const [turn, radius] of [[-0.3, 0.36], [-0.17, 0.5], [0.17, 0.5], [0.3, 0.36]]) {
                            if (tooth === 8 && turn > -0.3) break;
                            const angle = (tooth + turn) * Math.PI / 4;
                            points.push(Qt.point(icon.size * (0.5 + radius * Math.sin(angle)),
                                                 icon.size * (0.5 - radius * Math.cos(angle))));
                        }
                    }
                    return points;
                }
            }

            PathAngleArc {
                centerX: icon.size * 0.5
                centerY: icon.size * 0.5
                radiusX: icon.size * 0.15
                radiusY: icon.size * 0.15
                startAngle: 0
                sweepAngle: 360
            }
        }
    }

    Shape {
        anchors.fill: parent
        visible: icon.name === "close"
        preferredRendererType: Shape.CurveRenderer

        ShapePath {
            strokeColor: icon.color
            strokeWidth: Math.max(1.5, icon.size * 0.13)
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            startX: icon.size * 0.1
            startY: icon.size * 0.1
            PathLine { x: icon.size * 0.9; y: icon.size * 0.9 }
            PathMove { x: icon.size * 0.9; y: icon.size * 0.1 }
            PathLine { x: icon.size * 0.1; y: icon.size * 0.9 }
        }
    }
}
