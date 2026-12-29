import QtQuick
import qs.services
import qs.music

// 12-lobed Cookie progress ring & interactive scrubber for Clean Now Playing
// (Tocando agora — limpo). Follows the exact 180-point perimeter from the prototype,
// progressing clockwise from 12 o'clock with a circular knob.
Item {
    id: root

    property real positionMs: 0
    property real durationMs: 0
    property color trackColor: MusicStyle.colOutline
    property real trackOpacity: 0.6
    property color indicatorColor: MusicStyle.colPrimary
    property color knobBorderColor: MusicStyle.colBackground
    property real strokeWidth: MusicStyle.npCleanRingStroke
    // Where the next song is mixed in, 0…1; -1 when it is not.
    property real mixStart: -1
    property real mixEnd: -1
    property color mixColor: MusicStyle.colTertiary
    onMixStartChanged: ringCanvas.requestPaint()
    onMixEndChanged: ringCanvas.requestPaint()
    onMixColorChanged: ringCanvas.requestPaint()
    property real knobRadius: MusicStyle.npCleanKnobRadius
    property real knobStroke: MusicStyle.npCleanKnobStroke
    signal seeked(real ms)

    property bool dragging: false
    property real dragFraction: 0
    readonly property real liveFraction: durationMs > 0 ? Math.max(0, Math.min(1, positionMs / durationMs)) : 0
    readonly property real shownFraction: dragging ? dragFraction : liveFraction
    // Expose preview time while scrubbing so the stage can reflect it live.
    readonly property real shownPositionMs: dragging ? Math.round(dragFraction * durationMs) : positionMs

    Accessible.role: Accessible.Slider
    Accessible.name: Translation.tr("Track position")

    onShownFractionChanged: ringCanvas.requestPaint()
    onTrackColorChanged: ringCanvas.requestPaint()
    onIndicatorColorChanged: ringCanvas.requestPaint()
    onKnobBorderColorChanged: ringCanvas.requestPaint()
    onDraggingChanged: ringCanvas.requestPaint()
    onWidthChanged: ringCanvas.requestPaint()
    onHeightChanged: ringCanvas.requestPaint()

    Canvas {
        id: ringCanvas
        anchors.fill: parent
        antialiasing: true

        // Exact 180-vertex Cookie12Sided perimeter from the prototype in 440x440 space,
        // starting at 12 o'clock (220.0, 10.0) and winding clockwise.
        readonly property var pts: [
            [220.0,10.0],[227.3,10.9],[234.4,13.5],[241.3,17.4],[247.8,21.9],[254.1,26.5],
            [260.3,30.6],[266.5,33.6],[273.0,35.3],[279.8,35.8],[287.2,35.4],[294.9,34.6],
            [302.9,33.9],[310.7,33.9],[318.2,35.3],[325.0,38.1],[330.9,42.6],[335.8,48.4],
            [339.8,55.2],[343.1,62.4],[346.3,69.5],[349.6,76.1],[353.5,81.8],[358.2,86.5],
            [363.9,90.4],[370.5,93.7],[377.6,96.9],[384.8,100.2],[391.6,104.2],[397.4,109.1],
            [401.9,115.0],[404.7,121.8],[406.1,129.3],[406.1,137.1],[405.4,145.1],[404.6,152.8],
            [404.2,160.2],[404.7,167.0],[406.4,173.5],[409.4,179.7],[413.5,185.9],[418.1,192.2],
            [422.6,198.7],[426.5,205.6],[429.1,212.7],[430.0,220.0],[429.1,227.3],[426.5,234.4],
            [422.6,241.3],[418.1,247.8],[413.5,254.1],[409.4,260.3],[406.4,266.5],[404.7,273.0],
            [404.2,279.8],[404.6,287.2],[405.4,294.9],[406.1,302.9],[406.1,310.7],[404.7,318.2],
            [401.9,325.0],[397.4,330.9],[391.6,335.8],[384.8,339.8],[377.6,343.1],[370.5,346.3],
            [363.9,349.6],[358.2,353.5],[353.5,358.2],[349.6,363.9],[346.3,370.5],[343.1,377.6],
            [339.8,384.8],[335.8,391.6],[330.9,397.4],[325.0,401.9],[318.2,404.7],[310.7,406.1],
            [302.9,406.1],[294.9,405.4],[287.2,404.6],[279.8,404.2],[273.0,404.7],[266.5,406.4],
            [260.3,409.4],[254.1,413.5],[247.8,418.1],[241.3,422.6],[234.4,426.5],[227.3,429.1],
            [220.0,430.0],[212.7,429.1],[205.6,426.5],[198.7,422.6],[192.2,418.1],[185.9,413.5],
            [179.7,409.4],[173.5,406.4],[167.0,404.7],[160.2,404.2],[152.8,404.6],[145.1,405.4],
            [137.1,406.1],[129.3,406.1],[121.8,404.7],[115.0,401.9],[109.1,397.4],[104.2,391.6],
            [100.2,384.8],[96.9,377.6],[93.7,370.5],[90.4,363.9],[86.5,358.2],[81.8,353.5],
            [76.1,349.6],[69.5,346.3],[62.4,343.1],[55.2,339.8],[48.4,335.8],[42.6,330.9],
            [38.1,325.0],[35.3,318.2],[33.9,310.7],[33.9,302.9],[34.6,294.9],[35.4,287.2],
            [35.8,279.8],[35.3,273.0],[33.6,266.5],[30.6,260.3],[26.5,254.1],[21.9,247.8],
            [17.4,241.3],[13.5,234.4],[10.9,227.3],[10.0,220.0],[10.9,212.7],[13.5,205.6],
            [17.4,198.7],[21.9,192.2],[26.5,185.9],[30.6,179.7],[33.6,173.5],[35.3,167.0],
            [35.8,160.2],[35.4,152.8],[34.6,145.1],[33.9,137.1],[33.9,129.3],[35.3,121.8],
            [38.1,115.0],[42.6,109.1],[48.4,104.2],[55.2,100.2],[62.4,96.9],[69.5,93.7],
            [76.1,90.4],[81.8,86.5],[86.5,81.8],[90.4,76.1],[93.7,69.5],[96.9,62.4],
            [100.2,55.2],[104.2,48.4],[109.1,42.6],[115.0,38.1],[121.8,35.3],[129.3,33.9],
            [137.1,33.9],[145.1,34.6],[152.8,35.4],[160.2,35.8],[167.0,35.3],[173.5,33.6],
            [179.7,30.6],[185.9,26.5],[192.2,21.9],[198.7,17.4],[205.6,13.5],[212.7,10.9]
        ]

        property var cumLen: []
        property real totalLen: 0

        Component.onCompleted: {
            const p = pts;
            const n = p.length;
            const cum = [0];
            let acc = 0;
            for (let i = 0; i < n; i++) {
                const a = p[i];
                const b = p[(i + 1) % n];
                acc += Math.hypot(b[0] - a[0], b[1] - a[1]);
                cum.push(acc);
            }
            cumLen = cum;
            totalLen = acc;
            requestPaint();
        }

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const w = width;
            const h = height;
            if (w <= 0 || h <= 0 || totalLen <= 0) return;

            const s = Math.min(w, h) / 440.0;
            const ox = (w - 440.0 * s) / 2;
            const oy = (h - 440.0 * s) / 2;
            ctx.translate(ox, oy);
            ctx.scale(s, s);

            const p = pts;
            const n = p.length;

            // 1. Background track (full closed cookie loop).
            ctx.beginPath();
            ctx.moveTo(p[0][0], p[0][1]);
            for (let i = 1; i < n; i++) ctx.lineTo(p[i][0], p[i][1]);
            ctx.closePath();
            ctx.strokeStyle = Qt.rgba(root.trackColor.r, root.trackColor.g, root.trackColor.b, root.trackOpacity);
            ctx.lineWidth = root.strokeWidth;
            ctx.lineJoin = "round";
            ctx.stroke();

            // The stretch of the mix.
            if (root.mixStart >= 0 && root.mixEnd > root.mixStart) {
                const from = root.mixStart * totalLen, to = Math.min(1, root.mixEnd) * totalLen;
                ctx.beginPath();
                let begun = false;
                for (let i = 0; i < n; i++) {
                    if (cumLen[i + 1] < from || cumLen[i] > to) continue;
                    const a = p[i], b = p[(i + 1) % n], len = Math.max(0.0001, cumLen[i + 1] - cumLen[i]);
                    const at = d => { const t = Math.max(0, Math.min(1, (d - cumLen[i]) / len)); return [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t]; };
                    if (!begun) { const s0 = at(from); ctx.moveTo(s0[0], s0[1]); begun = true; }
                    const e0 = at(to);
                    ctx.lineTo(e0[0], e0[1]);
                }
                ctx.strokeStyle = root.mixColor;
                ctx.lineWidth = root.strokeWidth;
                ctx.lineCap = "round";
                ctx.lineJoin = "round";
                ctx.stroke();
            }

            // 2. Active progress path clockwise from 12 o'clock.
            const frac = Math.max(0, Math.min(1, root.shownFraction));
            const target = frac * totalLen;
            let endX = p[0][0];
            let endY = p[0][1];

            if (frac > 0.0005) {
                ctx.beginPath();
                ctx.moveTo(p[0][0], p[0][1]);
                for (let i = 0; i < n; i++) {
                    const segStart = cumLen[i];
                    const segEnd = cumLen[i + 1];
                    const nextPt = p[(i + 1) % n];
                    if (segEnd < target) {
                        ctx.lineTo(nextPt[0], nextPt[1]);
                    } else {
                        const segLen = Math.max(0.0001, segEnd - segStart);
                        const t = Math.max(0, Math.min(1, (target - segStart) / segLen));
                        endX = p[i][0] + (nextPt[0] - p[i][0]) * t;
                        endY = p[i][1] + (nextPt[1] - p[i][1]) * t;
                        ctx.lineTo(endX, endY);
                        break;
                    }
                }
                ctx.strokeStyle = root.indicatorColor;
                ctx.lineWidth = root.strokeWidth;
                ctx.lineCap = "round";
                ctx.lineJoin = "round";
                ctx.stroke();
            }

            // 3. Scrubber knob at current progress position.
            const r = root.dragging || ringMouse.inRing ? root.knobRadius + 1.5 : root.knobRadius;
            ctx.beginPath();
            ctx.arc(endX, endY, r, 0, Math.PI * 2);
            ctx.fillStyle = root.indicatorColor;
            ctx.fill();
            ctx.lineWidth = root.knobStroke;
            ctx.strokeStyle = root.knobBorderColor;
            ctx.stroke();
        }
    }

    MouseArea {
        id: ringMouse
        anchors.fill: parent
        hoverEnabled: true
        enabled: root.durationMs > 0
        property bool inRing: false
        cursorShape: inRing || root.dragging ? Qt.PointingHandCursor : Qt.ArrowCursor

        function isNearRing(mx, my): bool {
            const cx = width / 2;
            const cy = height / 2;
            const dist = Math.hypot(mx - cx, my - cy);
            const r = Math.min(width, height) / 2;
            return dist >= r * 0.72 && dist <= r * 1.06;
        }

        function fractionAt(mx, my): real {
            const cx = width / 2;
            const cy = height / 2;
            let a = Math.atan2(mx - cx, -(my - cy));
            if (a < 0) a += Math.PI * 2;
            return Math.max(0, Math.min(1, a / (Math.PI * 2)));
        }

        onPositionChanged: mouse => {
            inRing = isNearRing(mouse.x, mouse.y);
            if (root.dragging) {
                root.dragFraction = fractionAt(mouse.x, mouse.y);
            }
        }
        onExited: {
            inRing = false;
            ringCanvas.requestPaint();
        }
        onInRingChanged: ringCanvas.requestPaint()
        onPressed: mouse => {
            if (!isNearRing(mouse.x, mouse.y)) {
                mouse.accepted = false;
                return;
            }
            root.dragging = true;
            root.dragFraction = fractionAt(mouse.x, mouse.y);
        }
        onReleased: {
            if (!root.dragging) return;
            const ms = Math.round(root.dragFraction * root.durationMs);
            root.dragging = false;
            root.seeked(ms);
        }
        onCanceled: root.dragging = false
    }
}
