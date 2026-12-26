import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * The dock's own trash can: an open frosted bin, seen from the front, with
 * crumpled paper piling up in it. It takes its colours from the shell's fixed
 * primary tones, so it is the same glass on light and dark docks.
 *
 * Drawn on a canvas that repaints only while something changes; at rest it is
 * one still picture. All drawing is on a 104 unit tall grid.
 */
Item {
    id: root

    /** How full it is, 0–1. */
    property var theme: null
    property real level: 0
    /** Something is held over it. */
    property bool offered: false
    property real renderScale: 1

    /** A piece of paper falls in. */
    function receive(): void {
        if (Appearance.reducedMotion || root._empty > 0)
            return;
        dropAnimation.restart();
    }
    /** The paper is swirled away. The level it had is kept until it is gone. */
    function clear(): void {
        if (Appearance.reducedMotion || root._shown <= 0.01 || emptyAnimation.running)
            return;
        dropAnimation.stop();
        root._drop = 0;
        root._emptyFrom = root._shown;
        emptyAnimation.restart();
    }

    implicitHeight: 36
    implicitWidth: root.height

    // ── Motion ───────────────────────────────────────────────────────────────
    property real _shown: root.level
    Behavior on _shown {
        enabled: !Appearance.reducedMotion
        NumberAnimation {
            duration: Appearance.animation.elementMove.duration
            easing.type: Easing.OutCubic
        }
    }
    property real _offer: root.offered ? 1 : 0
    Behavior on _offer {
        enabled: !Appearance.reducedMotion
        NumberAnimation {
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Easing.OutCubic
        }
    }
    property real _drop: 0
    property real _empty: 0
    property real _emptyFrom: 0
    NumberAnimation {
        id: dropAnimation
        target: root
        property: "_drop"
        from: 0
        to: 1
        duration: 800 * Appearance.animMultiplier
        onStopped: root._drop = 0
    }
    NumberAnimation {
        id: emptyAnimation
        target: root
        property: "_empty"
        from: 0.001
        to: 1
        duration: 1700 * Appearance.animMultiplier
        onStopped: root._empty = 0
    }

    function _part(t: real, from: real, to: real): real {
        return Math.max(0, Math.min(1, (t - from) / (to - from)));
    }
    function _ease(t: real): real {
        return t * t * (3 - 2 * t);
    }
    // It takes the landing, and the last of the paper, like something soft.
    readonly property real _squash: (root._drop > 0 ? Math.sin(root._part(root._drop, 0.5, 0.95) * Math.PI) * 0.07 : 0)
        - (root._empty > 0 ? Math.sin(root._part(root._empty, 0.72, 0.98) * Math.PI * 2) * 0.05 : 0)
    readonly property real _spin: root._empty > 0 ? root._ease(root._part(root._empty, 0.02, 0.86)) * 720
        : root._drop > 0 ? root._ease(root._part(root._drop, 0.45, 1)) * 120 : 0

    // ── Colours ──────────────────────────────────────────────────────────────
    readonly property color _light: theme?.hasScheme ? theme.accentText : Appearance.m3colors.m3primaryFixed
    readonly property color _mid: theme?.hasScheme ? theme.accent : Appearance.m3colors.m3primaryFixedDim
    readonly property color _strong: theme?.hasScheme ? theme.text : Appearance.m3colors.m3onPrimaryFixedVariant
    // The inside: between the glass and the pill, so the mouth reads on both.
    readonly property color _inner: ColorUtils.mix(root._mid, root._strong, 0.55)
    readonly property color _deep: ColorUtils.mix(root._mid, root._strong, 0.3)
    readonly property color _base: ColorUtils.mix(root._mid, root._strong, 0.72)
    readonly property var _paper: [ColorUtils.mix("#ffffff", root._light, 0.92),
        ColorUtils.mix("#ffffff", root._light, 0.35), ColorUtils.mix(root._light, root._strong, 0.86)]

    on_ShownChanged: canvas.requestPaint()
    on_OfferChanged: canvas.requestPaint()
    on_DropChanged: canvas.requestPaint()
    on_EmptyChanged: canvas.requestPaint()
    on_PaperChanged: canvas.requestPaint()
    on_BaseChanged: canvas.requestPaint()
    on_InnerChanged: canvas.requestPaint()

    Item {
        id: body
        readonly property real unit: root.height / 104
        width: 104 * unit
        height: 104 * unit
        anchors.centerIn: parent
        transform: Scale {
            origin.x: 52 * body.unit
            origin.y: 100 * body.unit
            xScale: (1 + root._offer * 0.05) * (1 + root._squash)
            yScale: (1 + root._offer * 0.05) * (1 - root._squash)
        }

        // Taller than the bin: paper falls in from above.
        Canvas {
            id: canvas
            readonly property real density: 2 * root.renderScale
            readonly property real above: 18
            y: -above * body.unit
            width: 104 * body.unit * density
            height: (104 + above) * body.unit * density
            scale: 1 / density
            transformOrigin: Item.TopLeft
            smooth: true
            onWidthChanged: requestPaint()

            // [x, y, radius, shape, the level it turns up at]
            readonly property var pile: [[37, 78, 13, 0, 0.03], [58, 79, 13, 1, 0.07], [47, 66, 13, 2, 0.12], [34, 56, 12, 1, 0.17],
                [62, 58, 13, 0, 0.22], [47, 46, 14, 2, 0.27], [37, 34, 11, 0, 0.3], [58, 35, 11, 1, 0.33],
                [34, 28, 12, 1, 0.62], [62, 27, 13, 2, 0.74], [48, 21, 15, 2, 0.87]]
            readonly property var shapes: [
                [[1, -0.1], [0.7, -0.8], [0.02, -1], [-0.75, -0.72], [-1, 0.05], [-0.7, 0.75], [0.1, 1], [0.8, 0.62]],
                [[0.95, 0.2], [0.86, -0.55], [0.25, -0.95], [-0.5, -1], [-1, -0.35], [-0.88, 0.5], [-0.2, 0.95], [0.6, 0.8]],
                [[1, 0.1], [0.55, -0.7], [-0.1, -0.92], [-0.85, -0.8], [-0.95, 0.1], [-0.6, 0.9], [0.25, 0.92], [0.75, 0.7]]]
            readonly property var folds: [[0.12, -0.15], [-0.18, 0.1], [0.05, 0.2]]
            readonly property var tones: [0, 1, 0, 2, 1, 2, 1, 2]

            function paper(ctx, x, y, turn, size, shape, radius) {
                if (size <= 0.01)
                    return;
                ctx.save();
                ctx.translate(x, y);
                ctx.rotate(turn * Math.PI / 180);
                ctx.scale(size * radius, size * radius);
                const points = canvas.shapes[shape];
                const fold = canvas.folds[shape];
                ctx.lineWidth = 0.09;
                ctx.lineJoin = "round";
                for (let i = 0; i < 8; i++) {
                    const a = points[i];
                    const b = points[(i + 1) % 8];
                    const tone = root._paper[canvas.tones[(i + shape * 3) % 8]];
                    ctx.beginPath();
                    ctx.moveTo(fold[0], fold[1]);
                    ctx.lineTo(a[0], a[1]);
                    ctx.lineTo(b[0], b[1]);
                    ctx.closePath();
                    ctx.fillStyle = tone;
                    ctx.strokeStyle = tone;
                    ctx.fill();
                    ctx.stroke();
                }
                ctx.restore();
            }
            // The walls from the end of the mouth, round the foot, and back.
            function walls(ctx) {
                ctx.lineTo(72.2, 83.5);
                ctx.bezierCurveTo(71.6, 88.7, 67.6, 92, 62.3, 92);
                ctx.lineTo(33.7, 92);
                ctx.bezierCurveTo(28.4, 92, 24.4, 88.7, 23.8, 83.5);
                ctx.lineTo(17.5, 30);
            }
            function lip(ctx) {
                ctx.moveTo(17.5, 30);
                ctx.bezierCurveTo(17.5, 35, 31, 38.5, 48, 38.5);
                ctx.bezierCurveTo(65, 38.5, 78.5, 35, 78.5, 30);
            }

            onPaint: {
                const ctx = getContext("2d");
                const tint = (color, alpha) => Qt.rgba(color.r, color.g, color.b, alpha);
                ctx.reset();
                ctx.scale(body.unit * density, body.unit * density);
                ctx.translate(4, 8 + above);

                // Inside: the far wall, darker further down.
                ctx.beginPath();
                ctx.moveTo(17.5, 30);
                ctx.bezierCurveTo(17.5, 25, 31, 21.5, 48, 21.5);
                ctx.bezierCurveTo(65, 21.5, 78.5, 25, 78.5, 30);
                walls(ctx);
                ctx.closePath();
                const inside = ctx.createLinearGradient(0, 21.5, 0, 40);
                inside.addColorStop(0, root._inner);
                inside.addColorStop(1, root._deep);
                ctx.fillStyle = inside;
                ctx.fill();

                // What is in it, which may stand over the mouth but not beside it.
                ctx.save();
                ctx.beginPath();
                ctx.moveTo(8, -40);
                ctx.lineTo(88, -40);
                ctx.lineTo(88, 30);
                ctx.lineTo(78.5, 30);
                walls(ctx);
                ctx.lineTo(8, 30);
                ctx.closePath();
                ctx.clip();
                const level = root._empty > 0 ? root._emptyFrom : root._shown;
                const last = pile.length - 1;
                for (let i = 0; i <= last; i++) {
                    const ball = pile[i];
                    const there = root._ease(root._part(level, ball[4], ball[4] + 0.12));
                    if (there <= 0)
                        continue;
                    if (root._empty > 0) {
                        // Top first, each in a tightening circle to the bottom.
                        const q = root._part(root._empty, 0.04 + (last - i) * 0.04, 0.34 + (last - i) * 0.04);
                        const sink = root._ease(q);
                        const angle = q * q * 5;
                        paper(ctx, 48 + (ball[0] - 48) * (1 - q) * Math.cos(angle) + Math.sin(angle) * 7 * (1 - q),
                            ball[1] + (84 - ball[1]) * sink, i * 41 + q * 260, there * (1 - sink), ball[3], ball[2]);
                    } else {
                        paper(ctx, ball[0], ball[1] - 14 * (1 - there), i * 41, there, ball[3], ball[2]);
                    }
                }
                if (root._drop > 0) {
                    const q = root._part(root._drop, 0, 0.55);
                    if (q < 1)
                        paper(ctx, 48, -14 + q * q * (82 - level * 50), q * 200, 1, 0, 13);
                } else if (root._offer > 0) {
                    paper(ctx, 48, 2 + root._offer * 5, -8 * root._offer, root._offer, 0, 11);
                }
                ctx.restore();

                // The frosted front.
                const front = ctx.createLinearGradient(0, 30, 0, 92);
                front.addColorStop(0, tint(root._light, 0.8 + root._offer * 0.12));
                front.addColorStop(0.5, tint(root._mid, 0.87));
                front.addColorStop(1, tint(root._base, 0.97));
                ctx.beginPath();
                lip(ctx);
                walls(ctx);
                ctx.closePath();
                ctx.fillStyle = front;
                ctx.fill();
                const shine = ctx.createLinearGradient(17.5, 0, 78.5, 0);
                shine.addColorStop(0, Qt.rgba(1, 1, 1, 0.6));
                shine.addColorStop(0.28, Qt.rgba(1, 1, 1, 0));
                shine.addColorStop(0.82, Qt.rgba(1, 1, 1, 0));
                shine.addColorStop(1, Qt.rgba(1, 1, 1, 0.26));
                ctx.fillStyle = shine;
                ctx.fill();
                // No ring around the mouth: only the light the front edge catches.
                const edge = ctx.createLinearGradient(17.5, 0, 78.5, 0);
                edge.addColorStop(0, Qt.rgba(1, 1, 1, 0));
                edge.addColorStop(0.35, Qt.rgba(1, 1, 1, 0.5 + root._offer * 0.4));
                edge.addColorStop(1, Qt.rgba(1, 1, 1, 0));
                ctx.beginPath();
                lip(ctx);
                ctx.lineWidth = 1.3;
                ctx.strokeStyle = edge;
                ctx.stroke();
            }
        }

        MaterialSymbol {
            x: 52 * body.unit - width / 2
            y: 72 * body.unit - height / 2
            text: "recycling"
            fill: 1
            iconSize: 37 * body.unit
            renderType: Text.CurveRendering
            color: root._strong
            rotation: root._spin
        }
    }
}
