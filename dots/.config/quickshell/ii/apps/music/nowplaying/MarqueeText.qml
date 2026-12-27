pragma ComponentBehavior: Bound
import QtQuick
import qs.music
import "MarqueeLayout.js" as Layout

// Text set as large as its box allows: broken into lines, each stretched to fill its row.
// It is lit up to a point: `ratio` cuts through the letters in reading order (the marquee
// title is the seek bar), or `litWords` lights whole words (a sung verse).
Item {
    id: root
    property string text: ""
    property int maxLines: 3
    property real maxSize: 100000
    property real boxHeight: 100
    // Room for a cover at the end of the first line: a share of the cap height, or fixed.
    property real coverRatio: 0
    property real coverMin: 0
    property real coverMax: 100000
    property real coverWidth: 0
    property real coverGap: 24
    property color ink: MusicStyle.marqueeInk
    property color dim: MusicStyle.marqueeDim
    property bool byWord: false
    property int litWords: 0
    property real ratio: 0
    property real cut: 9                    // clear on each side of the handle
    // A stretch of the text underlined, 0…1 in reading order (where the next song is mixed in).
    property real markFrom: -1
    property real markTo: -1
    readonly property var marks: {
        if (!root.layout || root.markFrom < 0) return [];
        const a = Layout.locate(root.layout, root.markFrom), b = Layout.locate(root.layout, Math.max(root.markFrom, root.markTo)), out = [];
        for (let i = a.line; i <= b.line; i++) {
            const line = root.layout.lines[i], from = i === a.line ? a.x : 0, to = i === b.line ? b.x : line.ink;
            out.push({ x: from, width: Math.max(6, to - from), y: line.baseline });
        }
        return out;
    }

    readonly property var tokens: Layout.tokenize(root.text)
    property var layout: null
    readonly property real size: layout ? layout.size : 0
    readonly property real cap: layout ? layout.cap : 0
    readonly property real coverSize: layout ? layout.cover : 0
    // Where the light ends: line, x inside it.
    readonly property var at: root.layout ? Layout.locate(root.layout, root.ratio) : ({ line: 0, x: 0 })
    readonly property real atCapTop: (root.layout?.lines[root.at.line]?.baseline ?? root.cap) - root.cap
    readonly property real capTop: (root.layout?.lines[0]?.baseline ?? root.cap) - root.cap
    function ratioAt(x: real, y: real): real { return root.layout ? Layout.ratioAt(root.layout, x, y) : 0; }

    implicitHeight: root.layout ? root.layout.height : 0

    // One hidden Text per width step measures the words (TextMetrics ignores the font axes).
    readonly property int probePx: 200
    Repeater {
        id: probes
        model: MusicStyle.axesMarquee
        Text {
            required property var modelData
            visible: false
            textFormat: Text.PlainText
            font.family: MusicStyle.fontMain
            font.pixelSize: root.probePx
            font.letterSpacing: root.probePx * MusicStyle.marqueeTracking
            font.variableAxes: modelData
        }
    }
    function measure(): void {
        const tokens = root.tokens;
        if (!tokens.length || root.width <= 0 || root.boxHeight <= 0 || probes.count < MusicStyle.axesMarquee.length) {
            root.layout = null;
            return;
        }
        const widths = [], spaces = [];
        for (let s = 0; s < probes.count; s++) {
            const probe = probes.itemAt(s);
            const adv = t => { probe.text = t; return probe.implicitWidth / root.probePx; };
            widths.push(tokens.map(t => adv(t.text)));
            spaces.push(adv("n n") - adv("nn"));
        }
        root.layout = Layout.fit(tokens, widths, spaces, {
            width: root.width, height: root.boxHeight, maxLines: root.maxLines, maxSize: root.maxSize,
            coverRatio: root.coverRatio, coverMin: root.coverMin, coverMax: root.coverMax,
            coverWidth: root.coverWidth, coverGap: root.coverGap
        });
    }
    function relayout(): void { Qt.callLater(root.measure); }
    Component.onCompleted: root.measure()
    onTokensChanged: root.measure()
    onWidthChanged: root.relayout()
    onBoxHeightChanged: root.relayout()
    onMaxLinesChanged: root.relayout()
    onMaxSizeChanged: root.relayout()
    onCoverRatioChanged: root.relayout()
    onCoverMaxChanged: root.relayout()
    onCoverWidthChanged: root.relayout()

    component Glyphs: Text {
        property int step: 0
        property real stretch: 1
        textFormat: Text.PlainText
        // Curve rendering leaves seams where this font's strokes overlap; the distance field at
        // its best quality stays smooth at hundreds of pixels.
        renderType: Text.QtRendering
        renderTypeQuality: Text.VeryHighRenderTypeQuality
        font.family: MusicStyle.fontMain
        font.pixelSize: Math.max(1, Math.round(root.size))
        font.letterSpacing: root.size * MusicStyle.marqueeTracking
        font.variableAxes: MusicStyle.axesMarquee[step]
        transform: Scale { xScale: stretch }
    }

    Repeater {
        model: root.marks
        Rectangle {
            required property var modelData
            readonly property real space: root.layout ? root.layout.pitch - root.layout.cap : 0
            x: modelData.x
            y: modelData.y + Math.max(2, (space - height) / 2)
            width: modelData.width
            height: Math.max(4, Math.min(10, space * 0.5))
            radius: height / 2
            color: root.ink
        }
    }
    Repeater {
        model: root.layout ? root.layout.lines : []
        Item {
            id: row
            required property var modelData
            required property int index
            // x inside this line where the light ends (whole line on either side of it).
            readonly property real edge: index < root.at.line ? 1e6 : index > root.at.line ? -1e6 : root.at.x
            readonly property real bleed: root.size * 0.5
            width: root.width
            height: root.height

            Loader {
                active: !root.byWord
                sourceComponent: Item {
                    Item {
                        x: -row.bleed
                        y: -row.bleed
                        width: Math.max(0, Math.min(root.width, row.edge - root.cut) + row.bleed)
                        height: root.height + row.bleed * 2
                        visible: width > 0 && row.edge > root.cut
                        clip: row.index === root.at.line
                        Glyphs {
                            x: row.bleed + row.modelData.x
                            y: row.bleed + row.modelData.baseline - baselineOffset
                            step: row.modelData.step
                            stretch: row.modelData.stretch
                            text: row.modelData.text
                            color: root.ink
                        }
                    }
                    Item {
                        readonly property real from: Math.max(-row.bleed, row.edge + root.cut)
                        x: from
                        y: -row.bleed
                        width: Math.max(0, root.width + row.bleed - from)
                        height: root.height + row.bleed * 2
                        visible: row.index >= root.at.line
                        clip: row.index === root.at.line
                        Glyphs {
                            x: row.modelData.x - parent.from
                            y: row.bleed + row.modelData.baseline - baselineOffset
                            step: row.modelData.step
                            stretch: row.modelData.stretch
                            text: row.modelData.text
                            color: root.dim
                        }
                    }
                }
            }
            Repeater {
                model: root.byWord ? row.modelData.words : []
                Glyphs {
                    required property var modelData
                    x: row.modelData.x + modelData.x
                    y: row.modelData.baseline - baselineOffset
                    step: row.modelData.step
                    stretch: row.modelData.stretch
                    text: modelData.text
                    color: modelData.index < root.litWords ? root.ink : root.dim
                    Behavior on color {
                        enabled: MusicStyle.animate
                        ColorAnimation { duration: 180 }
                    }
                }
            }
        }
    }
}
