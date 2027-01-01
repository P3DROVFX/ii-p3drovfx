import QtQuick
import QtQuick.Shapes
import qs.iitools
import qs.monitor

/**
 * A picture cut to a shape or to a radius per corner, cropped to fill it. The shape samples the
 * picture directly, so a grid of them needs no layer and no mask each.
 */
Item {
    id: root
    property string source: ""
    /// An outline of MonitorStyle.shapes (centred, 50 units of radius); "" for the box itself.
    property string shape: ""
    /// The same, for outlines that go from 0 to 100 (ToolsShapes.appIcon).
    property string outline: ""
    property var radii: 0
    property color empty: MonitorStyle.l2
    /// How large the picture is decoded: a little over what is on screen.
    property real decode: Math.min(1600, Math.ceil(Math.max(root.width, root.height) * Screen.devicePixelRatio / 64) * 64)
    readonly property bool ready: picture.status === Image.Ready
    readonly property bool failed: picture.status === Image.Error

    readonly property bool _boxed: root.shape === "" && root.outline === ""
    readonly property real _w: root._boxed ? root.width : 100
    readonly property real _h: root._boxed ? root.height : 100
    readonly property real _from: root.shape === "" ? 0 : -50

    function _corner(i: int): real {
        return Array.isArray(root.radii) || typeof root.radii === "object" ? Number(root.radii[i] ?? 0) : Number(root.radii ?? 0);
    }
    property real _r0: _corner(0)
    property real _r1: _corner(1)
    property real _r2: _corner(2)
    property real _r3: _corner(3)
    Behavior on _r0 { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast; easing.type: Easing.OutCubic } }
    Behavior on _r1 { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast; easing.type: Easing.OutCubic } }
    Behavior on _r2 { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast; easing.type: Easing.OutCubic } }
    Behavior on _r3 { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast; easing.type: Easing.OutCubic } }

    Image {
        id: picture
        visible: false
        source: root.width > 0 ? ToolsFormat.local(root.source) : ""
        sourceSize: Qt.size(root.decode, root.decode)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        mipmap: true
    }
    Shape {
        x: root.shape === "" ? 0 : root.width / 2
        y: root.shape === "" ? 0 : root.height / 2
        width: root._boxed ? root.width : 100
        height: root._boxed ? root.height : 100
        scale: root._boxed ? 1 : root.width / 100
        transformOrigin: Item.TopLeft
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            readonly property real cover: root.ready ? Math.max(root._w / picture.implicitWidth, root._h / picture.implicitHeight) : 1
            strokeWidth: -1
            fillColor: root.empty
            fillItem: root.ready ? picture : null
            fillTransform: PlanarTransform.fromAffineMatrix(cover, 0, 0, cover,
                root._from + (root._w - picture.implicitWidth * cover) / 2, root._from + (root._h - picture.implicitHeight * cover) / 2)
            PathSvg { path: root.shape || root.outline || ToolsShapes.rounded(root.width, root.height, [root._r0, root._r1, root._r2, root._r3]) }
        }
    }
}
