pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.functions
import "../../common/functions/lock_layout.js" as LockLayout
import "../../common/functions/lock_subject.js" as Subject

/**
 * Recorte's picture: the wallpaper inside a Material outline, its subject leaving through the top.
 *
 * One pass over the screen, the flat colour around the shape included. The outline is a formula in
 * the shader, not a mask, so it changes with the hour, with each key and until it covers the
 * screen without a texture of its own.
 */
ShaderEffect {
    id: root

    required property LockPicture picture
    // { x, y, radius } on the screen, and how much of the radius is drawn.
    required property var shape
    property real size: 1
    property var outline: LockLayout.outline(0, 0, false)
    // 0 in its frame, 1 where the wallpaper is.
    property real open: 0
    property real settle: root.open
    property bool pops: true
    property bool animated: true

    readonly property var frame: LockLayout.cutoutPicture(root.shape, root.picture.pictureFrame, root.picture.subjectFrame)
    readonly property real zoom: root.frame.scale * root.size
    readonly property var placed: {
        const k = root.zoom + (1 - root.zoom) * root.settle;
        // Shrunk around the shape's own centre.
        const x = root.shape.x + (root.frame.x - root.shape.x) * root.size;
        const y = root.shape.y + (root.frame.y - root.shape.y) * root.size;
        return [k, 0, 0, k, x * (1 - root.settle), y * (1 - root.settle)];
    }

    // ── Uniforms ────────────────────────────────────────────────────────────
    readonly property vector2d extent: Qt.vector2d(root.width, root.height)
    readonly property vector2d center: Qt.vector2d(root.shape.x, root.shape.y)
    readonly property real radius: root.shape.radius * root.size
    property var from: root.outline
    property var to: root.outline
    property real morph: 1
    readonly property vector4d fromShape: Qt.vector4d(root.radius, root.from[0], root.from[1], root.from[2])
    readonly property vector4d toShape: Qt.vector4d(root.radius, root.to[0], root.to[1], root.to[2])
    readonly property real cover: 1.05 * Math.hypot(Math.max(root.shape.x, root.width - root.shape.x),
        Math.max(root.shape.y, root.height - root.shape.y))
    readonly property real popHeight: root.pops && root.picture.hasSubject && root.picture.headFree ? root.radius * 1.6 : 0
    property color ground: "transparent"
    property real dim: 1
    readonly property real still: root.picture.still ? 1 : 0
    readonly property real pixel: 1
    property real corner: 0
    // Only a centred wallpaper leaves a part of the screen bare.
    readonly property color backdrop: ColorUtils.applyAlpha(root.picture.plane?.centeredBackdrop ?? "black",
        root.picture.separate ? 0 : root.picture.plane?.framingCentering ?? 0)
    readonly property matrix4x4 pictureFromScreen: root.picture.matrix(
        Subject.invert(Subject.mul(root.placed, root.picture.screenFromPicture)))
    readonly property matrix4x4 subjectFromPicture: root.picture.matrix(root.picture.cutoutFromPicture)
    readonly property var source: root.picture.still ? root.picture.pictureItem : null
    readonly property var subject: root.popHeight > 0 ? root.picture.subjectItem : null

    fragmentShader: Qt.resolvedUrl("shaders/lockCutout.frag.qsb")

    // A refused password empties the field and then fails: one change on the screen.
    onOutlineChanged: Qt.callLater(root.reshape)
    function reshape() {
        const next = root.outline;
        if (next.every((v, i) => v === root.to[i]))
            return;
        root.from = root.to;
        root.to = next;
        if (root.animated && !Appearance.reducedMotion)
            change.restart();
    }
    Component.onCompleted: {
        root.from = root.outline;
        root.to = root.outline;
    }
    NumberAnimation {
        id: change
        target: root
        property: "morph"
        from: 0
        to: 1
        duration: 350 * Appearance.animMultiplier
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
    }
}
