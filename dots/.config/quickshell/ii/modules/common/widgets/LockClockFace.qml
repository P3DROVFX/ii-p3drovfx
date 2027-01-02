pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import qs.modules.common
import qs.modules.common.functions
import "../functions/lock_faces.js" as LockFaces

/**
 * The lock clock in one of its faces (lock_faces.js), hours over minutes or in a line.
 *
 * The digits are painted once into a sheet whose channels say which ink goes where; the
 * shader gives them colour. So the gaps between digits are real holes, a colour change or a
 * wallpaper subject in front costs no repaint, and at rest the clock is one texture.
 *
 * `unit` decides the texture's size: animate the item's `scale`, not the unit.
 */
Item {
    id: root

    property string face: "bloco"
    property string time: "0930"
    // Outlines instead of solid numerals: the Always On drawing.
    property bool thin: false
    // Pixels per face unit.
    property real unit: 1
    // Esticado only: height over a digit's width. Its box keeps the resting height.
    property real stretch: LockFaces.TALL_REST
    property color inkHours: Appearance.colors.colOnLayer0
    property color inkMinutes: root.inkHours
    property bool animated: true
    // The entrance, 0 to 1: the digits grow into place one after the other.
    property real entry: 1
    // Between Bloco's digits, in face units; 0 is the face's own.
    property real gap: 0

    // The wallpaper's subject, drawn in front by cutting the numerals with its alpha.
    property Item subject: null
    property real subjectCover: 0
    property matrix4x4 subjectFromClock

    readonly property bool inLine: LockFaces.isLine(root.face)
    readonly property var art: LockFaces.art(root.face, root.time, { "thin": root.thin, "stretch": root.stretch, "gap": root.gap })
    readonly property real restHeight: (root.inLine ? LockFaces.TALL_REST * 100 : root.art.height) * root.unit

    implicitWidth: root.art.width * root.unit
    implicitHeight: root.restHeight
    Accessible.role: Accessible.StaticText
    Accessible.name: root.time.slice(0, 2) + ":" + root.time.slice(2)

    // Esticado can be asked for more than its resting height. The sheet takes the tallest it has
    // been, in steps, so a height that moves does not cost a new texture on every frame.
    property real crest: LockFaces.TALL_REST
    onStretchChanged: root.reach()
    Component.onCompleted: root.reach()
    function reach() {
        if (root.stretch > root.crest)
            root.crest = Math.ceil(root.stretch * 2) / 2;
    }

    Item {
        id: sheet
        // Room for the edges' antialiasing and for a digit that springs in.
        readonly property int margin: Math.ceil(root.restHeight * 0.02) + 2
        x: -margin
        y: -margin
        width: Math.ceil(root.implicitWidth) + 2 * margin
        height: Math.ceil(root.inLine ? root.crest * 100 * root.unit : root.restHeight) + 2 * margin

        layer.enabled: true
        layer.smooth: true
        layer.effect: ShaderEffect {
            // Premultiplied, as every texture of the scene graph is.
            readonly property color inkHours: root.inkHours
            readonly property color inkMinutes: root.inkMinutes
            readonly property vector2d extent: Qt.vector2d(sheet.width, sheet.height)
            readonly property real subjectCover: root.subject ? root.subjectCover : 0
            readonly property var subject: root.subject
            readonly property matrix4x4 subjectFromSheet: {
                const m = Qt.matrix4x4();
                m.translate(Qt.vector3d(-sheet.margin, -sheet.margin, 0));
                return root.subjectFromClock.times(m);
            }
            fragmentShader: Qt.resolvedUrl("shaders/lockClock.frag.qsb")
        }

        Repeater {
            model: 4
            delegate: Digit {}
        }
    }

    component Stroke: ShapePath {
        property var stroke: null
        readonly property color ink: {
            if (!stroke || stroke.tone === "gap")
                return "black";
            if (stroke.tone === "soft")
                return Qt.rgba(0, 1, 0, 0.4);
            return stroke.tone === "first" || (stroke.tone === "main" && !stroke.minutes) ? "#ff0000" : "#00ff00";
        }
        fillColor: stroke?.fill ? ink : "transparent"
        fillRule: ShapePath.WindingFill
        strokeColor: stroke?.width > 0 ? ink : "transparent"
        strokeWidth: stroke?.width > 0 ? stroke.width : -1
        capStyle: stroke?.cap === "round" ? ShapePath.RoundCap : ShapePath.FlatCap
        joinStyle: stroke?.join === "round" ? ShapePath.RoundJoin : ShapePath.MiterJoin
        miterLimit: 3
        PathSvg { path: stroke?.d ?? "" }
    }

    component Digit: Item {
        id: digit
        required property int index
        readonly property var art: root.art.digits[index]
        readonly property string ch: art.ch

        x: sheet.margin + art.x * root.unit
        y: sheet.margin + art.y * root.unit
        width: art.width * root.unit
        height: art.height * root.unit

        readonly property real turn: Math.max(0, Math.min(1, (root.entry - 0.13 * digit.index) / 0.6)) - 1
        opacity: Math.min(1, 1.8 * (digit.turn + 1))
        scale: 0.55 + 0.45 * (1 + 1.6 * Math.pow(digit.turn, 3) + 0.6 * Math.pow(digit.turn, 2))

        onChChanged: if (root.animated && !Appearance.reducedMotion && root.visible) arrival.restart()

        SequentialAnimation {
            id: arrival
            PropertyAction { targets: [body]; properties: "opacity"; value: 0 }
            ParallelAnimation {
                NumberAnimation {
                    target: body
                    property: "scale"
                    from: 0.8
                    to: 1
                    duration: Appearance.animation.elementMove.duration
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                }
                NumberAnimation {
                    target: body
                    property: "opacity"
                    to: 1
                    duration: Appearance.animation.elementMoveFast.duration
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.expressiveEffects
                }
            }
        }

        Item {
            id: body
            width: digit.width
            height: digit.height
            transformOrigin: Item.Center

            Shape {
                width: digit.art.width
                height: digit.art.height
                scale: root.unit
                transformOrigin: Item.TopLeft
                preferredRendererType: Shape.CurveRenderer

                Stroke { stroke: digit.strokeAt(0) }
                Stroke { stroke: digit.strokeAt(1) }
                Stroke { stroke: digit.strokeAt(2) }
            }

            // Slivers too thin to read, left between three digits: back to the wallpaper.
            Repeater {
                model: digit.art.covers
                delegate: Rectangle {
                    required property var modelData
                    x: modelData.x * root.unit
                    y: modelData.y * root.unit
                    width: modelData.width * root.unit
                    height: modelData.height * root.unit
                    color: "black"
                    antialiasing: true
                }
            }
        }

        function strokeAt(i) {
            const stroke = digit.art.strokes[i];
            return stroke ? Object.assign({ "minutes": digit.art.minutes }, stroke) : null;
        }
    }
}
