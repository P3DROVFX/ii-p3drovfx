import QtQuick
import QtQuick.Shapes
import qs.monitor
import "../MonitorShapes.js" as Shapes

/**
 * Mirrored network chart (download above centre, upload below).
 */
Item {
    id: root
    property var rxSamples: []
    property var txSamples: []
    property bool ready: true
    required property ChartMotion motion
    property real centre: 64

    clip: true

    function clean(arr: var): var {
        const out = new Array(arr?.length || 0);
        if (!arr) {
            out.fill(0);
            return out;
        }
        for (let i = 0; i < arr.length; i++) {
            const v = arr[i];
            out[i] = v === null || v === undefined || isNaN(v) ? 0 : Number(v);
        }
        return out;
    }
    function peak(arr: var): real {
        let a = 0.1;
        for (let i = 0; i < arr.length; i++)
            if (arr[i] > a)
                a = arr[i];
        return a * 1.06;
    }

    readonly property var rx: root.clean(root.rxSamples)
    readonly property var tx: root.clean(root.txSamples)
    readonly property string rxPath: root.ready ? Shapes.half(root.rx, root.peak(root.rx), true, root.centre) : ""
    readonly property string txPath: root.ready ? Shapes.half(root.tx, root.peak(root.tx) * 1.25, false, root.centre) : ""

    Shape {
        x: root.motion.curve * root.width / 60
        width: 600
        height: 100
        transformOrigin: Item.TopLeft
        scale: 1
        transform: Scale {
            xScale: root.width > 0 ? root.width / 600 : 1
            yScale: root.height > 0 ? root.height / 100 : 1
        }
        preferredRendererType: Shape.CurveRenderer
        visible: root.ready

        ShapePath {
            strokeWidth: -1
            fillColor: MonitorStyle.p
            PathSvg { path: root.rxPath }
        }
        ShapePath {
            strokeWidth: -1
            fillColor: MonitorStyle.t
            PathSvg { path: root.txPath }
        }
    }
}
