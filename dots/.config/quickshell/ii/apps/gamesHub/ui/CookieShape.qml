import QtQuick
import QtQuick.Shapes

/**
 * The scalloped shape of Material 3 Expressive. The shell's MaterialShape can become any other
 * of them, and brings them all.
 */
Shape {
    id: root

    property int lobes: 9
    /// From 0, a circle, to how far in it goes between the lobes.
    property real depth: 0.08
    property color color

    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        strokeWidth: -1
        fillColor: root.color

        PathPolyline {
            path: {
                const steps = root.lobes * 16, r = Math.min(root.width, root.height) / 2, out = [];
                for (let i = 0; i <= steps; i++) {
                    const a = 2 * Math.PI * i / steps, far = r * (1 - root.depth + root.depth * Math.cos(root.lobes * a));
                    out.push(Qt.point(root.width / 2 + far * Math.cos(a), root.height / 2 + far * Math.sin(a)));
                }
                return out;
            }
        }
    }
}
