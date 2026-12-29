pragma ComponentBehavior: Bound
import QtQuick
import qs.music

// Where the kicks of one deck land. Deck A: solid lines that end in a tip below; deck B: dashed
// lines with the tip above, so the two tips meet over the ruler between them. A kick that lands
// apart from its neighbour on the other deck is in the colour of errors.
Item {
    id: root

    required property bool isDeckA
    required property var places            // on the timeline of the mix, 0..1
    required property var others            // the ones of the other deck
    required property real windowSec
    required property real beatSec
    required property color ink
    required property real overlapStartX
    required property real overlapEndX
    property real from: 0                   // the part of the lane the song covers
    property real to: width
    property bool ruler: false              // only short ticks, for the ruler

    readonly property real overlapW: Math.max(1, root.overlapEndX - root.overlapStartX)
    readonly property color wrong: MusicStyle.colError

    onPlacesChanged: canvas.requestPaint()
    onOthersChanged: canvas.requestPaint()
    onInkChanged: canvas.requestPaint()
    onWrongChanged: canvas.requestPaint()
    onOverlapStartXChanged: canvas.requestPaint()
    onOverlapEndXChanged: canvas.requestPaint()
    onFromChanged: canvas.requestPaint()
    onToChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        onPaint: {
            const ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            const places = root.places, others = root.others;
            let near = 0, last = -100;
            for (let i = 0; i < places.length; i++) {
                const x = Math.round(root.overlapStartX + places[i] * root.overlapW);
                if (x < root.from + 2 || x > root.to - 2) continue;
                if (x - last < 5) continue;         // zoomed out: a comb says nothing
                last = x;
                while (near + 1 < others.length && Math.abs(others[near + 1] - places[i]) <= Math.abs(others[near] - places[i])) near++;
                const apart = others.length > 0 ? Math.abs(others[near] - places[i]) * root.windowSec : 9;
                const inMix = places[i] > -0.01 && places[i] < 1.01;
                const paired = inMix && apart < root.beatSec / 2;
                const off = paired && apart > 0.012;
                ctx.globalAlpha = paired ? 1 : 0.4;
                ctx.fillStyle = off ? root.wrong : root.ink;
                if (root.ruler) {
                    ctx.fillRect(x - 1, root.isDeckA ? 0 : height - 7, 2, 7);
                    continue;
                }
                const tip = root.isDeckA ? height : 0, back = root.isDeckA ? -8 : 8;
                // Inside the round corners of the block.
                const edge = Math.min(x - root.from, root.to - x), inset = edge < 28 ? 28 - Math.sqrt(28 * 28 - (28 - edge) * (28 - edge)) : 0;
                if (root.isDeckA) ctx.fillRect(x - 1, inset, 2, height - inset * 2);
                else for (let y = inset; y < height - inset; y += 9) ctx.fillRect(x - 1, y, 2, Math.min(5, height - inset - y));
                if (inset > 1) continue;
                ctx.beginPath();
                ctx.moveTo(x, tip);
                ctx.lineTo(x - 5, tip + back);
                ctx.lineTo(x + 5, tip + back);
                ctx.closePath();
                ctx.fill();
            }
            ctx.globalAlpha = 1;
        }
    }
}
