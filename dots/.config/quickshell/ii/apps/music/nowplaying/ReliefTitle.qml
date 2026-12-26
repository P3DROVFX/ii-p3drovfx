pragma ComponentBehavior: Bound
import QtQuick
import qs.music

// The song's name in the relief Now Playing. It gets smaller until it fits in its lines, down
// to `minSize`; past that it is cut with an ellipsis and the whole name shows on hover.
Item {
    id: root
    property string text: ""
    property int maxLines: 2
    property int maxSize: 172
    property int minSize: 96
    property real lineRatio: 150 / 172
    property int horizontalAlignment: Text.AlignLeft
    property real alignProgress: horizontalAlignment === Text.AlignRight ? 1.0 : 0.0
    property var fit: ({ size: root.minSize, lines: [], cut: false, maxWidth: 1 })
    function refit(): void { root.fit = root.arrange(root.text, root.width, root.maxLines, root.maxSize, root.minSize); }
    Timer { id: refitTimer; interval: 0; onTriggered: root.refit() }
    onTextChanged: root.refit()
    onWidthChanged: refitTimer.restart()
    onMaxLinesChanged: refitTimer.restart()
    onMaxSizeChanged: refitTimer.restart()
    onMinSizeChanged: refitTimer.restart()
    Component.onCompleted: root.refit()
    readonly property int size: fit.size
    readonly property int lineHeight: Math.round(size * lineRatio)
    readonly property bool cut: fit.cut
    readonly property real paintedMaxWidth: Math.min(root.width, Math.max(1, Number(fit.maxWidth || 1)))
    implicitHeight: lineHeight * fit.lines.length

    // One hidden Text measures (TextMetrics ignores the font axes).
    Text {
        id: probe
        visible: false
        textFormat: Text.PlainText
        font.family: MusicStyle.fontTitle
        font.pixelSize: 200
        font.letterSpacing: -6
        font.variableAxes: MusicStyle.axesReliefTitle
    }
    function measure(text: string): real {
        probe.text = text;
        return probe.implicitWidth / 200;
    }
    function arrange(text: string, width: real, maxLines: int, maxSize: int, minSize: int): var {
        const words = text.trim().split(/\s+/).filter(Boolean);
        if (words.length === 0 || width <= 0) return { size: maxSize, lines: [text], cut: false, maxWidth: 1 };
        const measureLines = (ls, sz) => {
            let widest = 0;
            for (let k = 0; k < ls.length; k++) {
                const lw = root.measure(ls[k]) * sz;
                if (lw > widest) widest = lw;
            }
            return Math.min(width, Math.max(1, widest));
        };
        const sizeOf = w => Math.min(maxSize, Math.floor(width / Math.max(0.01, w)));
        const whole = sizeOf(root.measure(words.join(" ")));
        let best = { size: whole, lines: [words.join(" ")], cut: false };
        if (whole < maxSize && maxLines > 1) {
            for (let i = 1; i < words.length; i++) {
                const lines = [words.slice(0, i).join(" "), words.slice(i).join(" ")];
                const size = Math.min(sizeOf(root.measure(lines[0])), sizeOf(root.measure(lines[1])));
                // Equal sizes: the first line takes as many words as it can.
                if (size >= best.size) best = { size: size, lines: lines, cut: false };
            }
        }
        if (best.size >= minSize) {
            best.maxWidth = measureLines(best.lines, best.size);
            return best;
        }
        // Too long even at the smallest: fill the first line, cut the last.
        let first = 1;
        if (maxLines > 1)
            while (first < words.length && root.measure(words.slice(0, first + 1).join(" ")) * minSize <= width) first++;
        const rest = words.slice(first).join(" ");
        const cutLines = maxLines > 1 && rest ? [words.slice(0, first).join(" "), rest] : [words.join(" ")];
        return { size: minSize, cut: true, lines: cutLines, maxWidth: measureLines(cutLines, minSize) };
    }

    Repeater {
        model: root.fit.lines
        Text {
            required property string modelData
            required property int index
            readonly property real leftX: -Math.round(root.size * 0.045)      // the first letter's own margin
            readonly property real lineSpan: Math.min(root.paintedMaxWidth, contentWidth > 0 ? contentWidth : implicitWidth)
            readonly property real rightX: root.paintedMaxWidth - lineSpan
            x: leftX + (rightX - leftX) * Math.max(0, Math.min(1, root.alignProgress))
            y: index * root.lineHeight + (root.lineHeight - implicitHeight) / 2
            width: root.width - leftX + 2
            horizontalAlignment: Text.AlignLeft
            text: modelData
            textFormat: Text.PlainText
            elide: root.cut ? Text.ElideRight : Text.ElideNone
            color: MusicStyle.reliefInk
            renderType: Text.QtRendering
            renderTypeQuality: Text.VeryHighRenderTypeQuality
            font.family: MusicStyle.fontTitle
            font.pixelSize: root.size
            font.letterSpacing: -root.size * 0.03
            font.variableAxes: MusicStyle.axesReliefTitle
        }
    }
    HoverHandler { id: hover }
    Loader {
        anchors.fill: parent
        active: hover.hovered && root.cut
        sourceComponent: MusicToolTip {
            requireOverlay: false
            text: root.text
            maxTextWidth: 420
        }
    }
    Accessible.role: Accessible.Heading
    Accessible.name: root.text
}
