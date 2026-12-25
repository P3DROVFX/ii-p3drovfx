import QtQuick
import qs.monitor
import "../MonitorArt.js" as Art

/**
 * The drawing of a part of the machine, in the colours of the theme. Fits the box it is given,
 * keeping its proportions and never past `limit`. `art` is a key of MonitorArt.js (cpu, gpu2,
 * ram2, ssd...); `surface` the card it lies on. `cores` (eight 0..1 loads) lights the cores of the
 * processor drawings, `level` (0..100) fills the battery ones.
 */
Item {
    id: root
    property string art: ""
    property color surface: MonitorStyle.sc
    property var cores: []
    property real level: 100
    property real limit: 0
    readonly property var drawing: Art.ART[root.art] ?? null
    readonly property real boxW: root.drawing?.[0] ?? 1
    readonly property real boxH: root.drawing?.[1] ?? 1
    readonly property real fit: Math.min(root.width / root.boxW, root.height / root.boxH, (root.limit > 0 ? root.limit : root.drawing?.[2] || 1e6) / root.boxW)

    // The palette may be translucent; the drawing is made of flat pieces lying over each other.
    function _hex(c: color): string {
        return Qt.rgba(c.r, c.g, c.b, 1).toString();
    }
    function _colour(token: string): string {
        const S = MonitorStyle, pick = n => n === "s" ? root.surface : S[n], p = token.split(":");
        if (/^k\d$/.test(token)) {
            const load = root.cores[Number(token[1])] ?? 0;
            return root._hex(S.mix(S.p, S.onp, Math.max(0.18, Math.min(1, load))));
        }
        if (token === "e") // the pins, on whichever card
            return root._hex(S.mix(S.p, root.surface, Qt.colorEqual(root.surface, S.l1) ? 0.38 : 0.62));
        if (/^[hy]\d$/.test(token)) {
            const f = Math.max(0, Math.min(1, root.level / 100 * 3 - Number(token[1]))), h = Math.max(f > 0 ? 26 : 0, 106 * f);
            return (token[0] === "h" ? h : 132 - h).toFixed(1);
        }
        return root._hex(p.length === 3 ? S.mix(pick(p[0]), pick(p[2]), Number(p[1]) / 100) : pick(p[0]));
    }
    readonly property string source: root.drawing ? `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${root.boxW} ${root.boxH}">${root.drawing[3].replace(/\{([a-z0-9:]+)\}/g, (all, t) => root._colour(t))}</svg>` : ""

    Image {
        anchors.centerIn: parent
        width: Math.max(1, Math.round(root.boxW * root.fit))
        height: Math.max(1, Math.round(root.boxH * root.fit))
        sourceSize: Qt.size(width * 2, height * 2)
        source: root.source.length ? "data:image/svg+xml;utf8," + encodeURIComponent(root.source) : ""
        cache: false
        // The drawing is a new address at every reading (the cores light up in it) and Qt loads
        // those asynchronously: without this the image is empty for the frames in between.
        retainWhileLoading: true
        smooth: true
        mipmap: true
    }
}
