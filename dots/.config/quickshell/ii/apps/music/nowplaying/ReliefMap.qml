pragma ComponentBehavior: Bound
import QtQuick
import qs.music

// The map of the relief Now Playing (shaders/relief.frag): a contour field in the theme colour
// that drifts and breathes with the music, and the cover on its summit. While one song gives way
// to another there are two summits, and the colours of the second spread like ink from a corner
// (`spread`). It is drawn into a
// texture that changes only on step(), so other animations of the page cost it nothing; the
// same texture, blurred once, is what every ReliefGlass shows.
Item {
    id: root
    property var cover: null             // ReliefCover.texture
    property var cover2: root.cover
    property color baseColor2: root.baseColor
    property color inkColor2: root.inkColor
    property bool loading: false         // a cover is fading in
    property vector2d peak2: Qt.vector2d(0, 0)
    property real peakRadius2: 1
    property real focusRadius2: 1
    property real rise: 1                // height of each summit, 0 under the ground
    property real rise2: 0
    property real spread: 0
    property vector2d origin: Qt.vector2d(width, 0)
    property color baseColor: MusicStyle.reliefBase
    property color inkColor: MusicStyle.reliefInk
    property bool playing: false
    property var bands: []               // MusicSpectrum, 0..1
    property bool heard: false
    // Where things are, in page pixels. The map takes them on the next step.
    property vector2d peak: Qt.vector2d(884, 330)
    property real peakRadius: 244
    property real focusRadius: 340
    property vector4d calm: Qt.vector4d(270, 372, 430, 260)
    property real footStart: height - 260
    property real grain: 1               // size of the land forms, grows with the page
    property bool ready: false
    property bool ticking: false         // step() is being called
    readonly property bool settling: root.pulse > 0.004 || root.beat > 0.004 || root.swells.y > 0 || root.swells.w > 0 || root.loading
    readonly property alias blurred: blurSource
    // How far the ink is over a place of the page (0..1), for what stands there.
    function wetAt(at: point): real {
        if (root.spread <= 0) return 0;
        const way = Math.hypot(at.x - root.origin.x, at.y - root.origin.y) / Math.max(1, Math.hypot(root.width, root.height));
        const x = Math.max(0, Math.min(1, (root.spread * 1.8 - 0.4 - way + 0.07) / 0.14));
        return x * x * (3 - 2 * x);
    }
    function blend(a: color, b: color, t: real): color {
        return t <= 0 ? a : t >= 1 ? b : Qt.rgba(a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t, 1);
    }

    // What the map hears: `level` and `pulse` (bass) are slow, `beat` is each hit, up at once
    // and gone before the next. A strong hit also sends a swell outwards from the cover.
    property real level: 0
    property real pulse: 0
    property real beat: 0
    property real time: 4.2
    property vector4d swells: Qt.vector4d(0, 0, 0, 0)   // radius, height; radius, height
    property bool nextSwell: false
    property int sinceSwell: 99
    function follow(from: real, to: real): real {
        return from + (to - from) * (to > from ? MusicStyle.reliefAttack : MusicStyle.reliefRelease);
    }
    // Hits are looked for in every frame of the spectrum (60 a second), not only in the ones
    // the map is drawn in: how much the bands rose in 50 ms, mostly the low ones, over the
    // song's usual rise and up to its strongest.
    property var past: []
    property real hit: 0
    property real usual: 0
    property real strongest: 0.06
    onBandsChanged: {
        if (!root.playing || !root.heard) return;
        const now = root.bands, low = Math.min(now.length, MusicStyle.reliefBassBands);
        const before = root.past.length > 2 ? root.past[0] : null;
        root.past = root.past.slice(-2).concat([now]);
        if (!before || before.length !== now.length || low === 0) return;
        let bass = 0, rest = 0;
        for (let i = 0; i < now.length; i++) {
            const rise = Math.max(0, now[i] - before[i]);
            if (i < low) bass += rise;
            else rest += rise;
        }
        const rise = 0.85 * bass / low + 0.15 * rest / Math.max(1, now.length - low);
        root.usual += (rise - root.usual) * 0.02;
        root.strongest = Math.max(rise, root.strongest * 0.996, 0.05);
        const floor = root.usual * 1.25;
        root.hit = Math.max(root.hit, Math.min(1, Math.max(0, (rise - floor) / Math.max(0.02, root.strongest - floor))));
    }
    function step(): void {
        const heard = root.playing && root.heard ? root.bands : [];
        const low = Math.min(heard.length, MusicStyle.reliefBassBands);
        let bass = 0, all = 0;
        for (let i = 0; i < heard.length; i++) {
            all += heard[i];
            if (i < low) bass += heard[i];
        }
        bass = low > 0 ? Math.min(1, bass / low) : 0;
        all = heard.length > 0 ? Math.min(1, all / heard.length) : 0;
        const hit = heard.length > 0 ? root.hit : 0;
        root.hit = 0;
        root.beat = hit > root.beat ? root.beat + (hit - root.beat) * MusicStyle.reliefHitAttack : root.beat * MusicStyle.reliefHitDecay;
        root.level = root.follow(root.level, Math.sqrt(all));
        root.pulse = root.follow(root.pulse, Math.sqrt(bass));
        root.swell(hit);
        if (root.playing)
            root.time += MusicStyle.reliefTick / 1000 * MusicStyle.reliefSpeed
                * (1 + MusicStyle.reliefLevelBoost * root.level + MusicStyle.reliefBeatBoost * root.beat * root.beat);
        else {
            root.pulse *= 0.92;         // the song stopped: settle within a second or so
            if (root.pulse < 0.004) root.pulse = 0;
            if (root.beat < 0.004) root.beat = 0;
        }
        root.apply();
    }
    function swell(hit: real): void {
        const s = root.swells, on = MusicStyle.reliefSwellSpeed * 1.15, fade = root.playing ? 0.96 : 0.88;
        const next = Qt.vector4d(s.x + on, s.y * fade, s.z + on, s.w * fade);
        root.sinceSwell++;
        if (hit > 0.26 && root.sinceSwell > 5) {
            root.sinceSwell = 0;
            root.nextSwell = !root.nextSwell;
            if (root.nextSwell) { next.x = 0.75; next.y = Math.min(1.0, hit * 1.15); }
            else { next.z = 0.75; next.w = Math.min(1.0, hit * 1.15); }
        }
        if (next.y < 0.01) next.y = 0;
        if (next.w < 0.01) next.w = 0;
        root.swells = next;
    }
    // Everything that moves reaches the shader here, so one step is one drawing of the map.
    function apply(): void {
        field.time = root.time;
        field.pulse = root.pulse;
        field.beat = root.beat;
        field.swells = root.swells;
        field.peak = root.peak;
        field.peakRadius = root.peakRadius;
        field.focusRadius = root.focusRadius;
        field.calm = root.calm;
        field.footStart = root.footStart;
        field.peak2 = root.peak2;
        field.peakRadius2 = Math.max(1, root.peakRadius2);
        field.focusRadius2 = Math.max(1, root.focusRadius2);
        field.rise = root.rise;
        field.rise2 = root.rise2;
        field.spread = root.spread;
        field.origin = root.origin;
        field.cover = root.cover;
        field.cover2 = root.cover2;
        field.baseColor = root.baseColor;
        field.inkColor = root.inkColor;
        field.baseColor2 = root.baseColor2;
        field.inkColor2 = root.inkColor2;
    }
    function moved(): void { if (!root.ticking) Qt.callLater(root.apply); }
    onPeakChanged: root.moved()
    onPeakRadiusChanged: root.moved()
    onFocusRadiusChanged: root.moved()
    onCalmChanged: root.moved()
    onFootStartChanged: root.moved()
    onSpreadChanged: root.moved()
    onRiseChanged: root.moved()
    onCoverChanged: root.moved()
    onBaseColorChanged: root.moved()
    onInkColorChanged: root.moved()
    onTickingChanged: root.moved()
    Component.onCompleted: {
        root.ready = true;
        root.apply();
    }

    ShaderEffect {
        id: field
        anchors.fill: parent
        property var cover: null
        property var cover2: null
        property real time: 0
        property real pulse: 0
        property real beat: 0
        property vector4d swells
        property real peakRadius: 1
        property real focusRadius: 1
        property real footStart: 0
        readonly property real grain: root.grain
        property vector2d resolution: Qt.vector2d(width, height)
        property vector2d peak
        property vector4d calm
        property color baseColor
        property color inkColor
        property color baseColor2
        property color inkColor2
        property vector2d peak2
        property vector2d origin
        property real peakRadius2: 1
        property real focusRadius2: 1
        property real rise: 1
        property real rise2: 0
        property real spread: 0
        fragmentShader: Qt.resolvedUrl("shaders/relief.frag.qsb")
    }
    ShaderEffectSource {
        id: page
        anchors.fill: parent
        sourceItem: field
        hideSource: true
        mipmap: true
        textureSize: Qt.size(Math.max(1, Math.ceil(root.width * Screen.devicePixelRatio * MusicStyle.reliefMapScale)),
            Math.max(1, Math.ceil(root.height * Screen.devicePixelRatio * MusicStyle.reliefMapScale)))
    }

    ShaderEffect {
        id: blur
        width: Math.max(1, Math.ceil(root.width / 8))
        height: Math.max(1, Math.ceil(root.height / 8))
        property var source: page
        property vector2d tap: Qt.vector2d(8 / Math.max(1, root.width), 8 / Math.max(1, root.height))
        fragmentShader: Qt.resolvedUrl("shaders/reliefBlur.frag.qsb")
    }
    ShaderEffectSource {
        id: blurSource
        width: blur.width
        height: blur.height
        sourceItem: blur
        hideSource: true
        visible: false
    }
}
