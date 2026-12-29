pragma ComponentBehavior: Bound
import QtQuick
import qs.music
import "../../MusicMixLogic.js" as MixLogic

// Static batched waveform painter for one editor track lane.
// Repaints only when analysis, size, cue window or loop changes — never for the playhead.
Item {
    id: root

    required property bool isDeckA
    required property var analysis
    required property color barColor
    required property real cueSec
    required property real winSec
    required property real overlapStartX   // local x of overlap start (0..width)
    required property real overlapEndX     // local x of overlap end (0..width)
    required property real blockStart       // the deck's own block: bars never leave it
    required property real blockEnd
    required property real loopBeats
    required property real bpm
    required property bool barsActive
    required property bool waveFocus       // true on "waves" tool, false on curve tools
    required property var volCurve
    required property string volInterp

    clip: true

    function _sampleAmp(arr, sec, dur) {
        if (!Array.isArray(arr) || arr.length === 0 || !(dur > 0)) return 0.15;
        // Before the first note and after the last there is only silence.
        if (sec < 0 || sec > dur) return 0;
        const idx = Math.max(0, Math.min(arr.length - 1, Math.floor((sec / dur) * (arr.length - 1))));
        const v = Number(arr[idx]);
        return isFinite(v) ? Math.max(0.05, Math.min(1.0, v)) : 0.15;
    }

    function repaint(): void {
        if (canvas.width <= 0 || canvas.height <= 0) return;
        canvas.requestPaint();
    }

    onWidthChanged: repaint()
    onHeightChanged: repaint()
    onAnalysisChanged: repaint()
    onBarColorChanged: repaint()
    onCueSecChanged: repaint()
    onWinSecChanged: repaint()
    onOverlapStartXChanged: repaint()
    onOverlapEndXChanged: repaint()
    onBlockStartChanged: repaint()
    onBlockEndChanged: repaint()
    onLoopBeatsChanged: repaint()
    onBpmChanged: repaint()
    onBarsActiveChanged: repaint()
    onWaveFocusChanged: repaint()
    onVolCurveChanged: if (waveFocus) repaint()

    Canvas {
        id: canvas
        width: parent.width
        height: parent.height
        renderStrategy: Canvas.Cooperative

        onPaint: {
            const ctx = getContext("2d");
            const w = width;
            const h = height;
            ctx.clearRect(0, 0, w, h);
            if (w <= 2 || h <= 2) return;

            const ana = root.analysis;
            const arr = (ana && Array.isArray(ana.waveform) && ana.waveform.length > 0)
                ? ana.waveform
                : (ana && Array.isArray(ana.peaks) ? ana.peaks : null);
            const dur = Math.max(1.0, Number(ana?.duration || 180));
            const winW = root.barsActive ? Math.max(1.0, root.overlapEndX - root.overlapStartX) : w * 0.25;
            const pps = winW / Math.max(0.5, root.winSec);
            const midY = h * 0.5;
            const maxBarH = Math.max(10, h - 34);
            const step = 4.5;
            const bw = 2.8;
            const br = 1.4;

            const xStart = Math.max(0, root.blockStart);
            const xEnd = Math.min(w, root.blockEnd);

            ctx.fillStyle = root.barColor.toString();

            for (let x = xStart; x + bw <= xEnd; x += step) {
                const inW = root.barsActive && x >= root.overlapStartX && x <= root.overlapEndX;
                let ts = root.cueSec + (x - root.overlapStartX) / pps;
                if (root.loopBeats > 0 && inW) {
                    const ls = root.loopBeats * 60.0 / Math.max(40.0, root.bpm);
                    if (ls > 0.05) {
                        const off = Math.max(0, x - root.overlapStartX) / pps;
                        ts = root.cueSec + (off % ls);
                    }
                }
                let am = 0;
                if (arr) {
                    const span = step / pps;
                    for (let q = 0; q < 8; q++) {
                        am = Math.max(am, root._sampleAmp(arr, ts + span * (q / 8), dur));
                    }
                } else {
                    const seed = root.isDeckA ? 1.7 : 4.3;
                    am = 0.25 + 0.55 * Math.abs(Math.sin(x * 0.09 + seed) * Math.cos(x * 0.037 + seed));
                }
                if (inW && root.waveFocus && Array.isArray(root.volCurve) && root.volCurve.length >= 2) {
                    const tNorm = Math.max(0, Math.min(1, (x - root.overlapStartX) / winW));
                    const g = Math.max(0.05, Math.min(1.0, MixLogic.evalCurve(root.volCurve, tNorm, root.volInterp, 1.0)));
                    am *= g;
                }
                const bh = Math.max(3, am * maxBarH);
                let by = midY - bh * 0.5;
                let drawH = bh;
                // Clip bar vertically along the 28px rounded corner of deck block
                const cornerR = 28;
                const distEdge = root.isDeckA ? (xEnd - (x + bw * 0.5)) : (root.blockStart < 1 ? cornerR : (x + bw * 0.5) - xStart);
                if (distEdge >= 0 && distEdge < cornerR) {
                    const vInset = cornerR - Math.sqrt(Math.max(0, cornerR * cornerR - (cornerR - distEdge) * (cornerR - distEdge)));
                    const top = Math.max(by, vInset);
                    const bot = Math.min(by + bh, h - vInset);
                    if (bot <= top) continue;
                    by = top;
                    drawH = bot - top;
                }
                ctx.globalAlpha = root.waveFocus ? (am > 0.55 ? 1.0 : 0.62) : 0.2;
                ctx.beginPath();
                ctx.roundedRect(x, by, bw, drawH, br, br);
                ctx.fill();
            }
            ctx.globalAlpha = 1.0;
        }
    }
}
