pragma ComponentBehavior: Bound
import QtQuick
import qs.music

// The map of the relief Now Playing (shaders/relief.frag): a contour field in the theme colour
// that drifts and breathes with the music, and the cover on its summit. It is drawn into a
// texture that changes only on step(), so other animations of the page cost it nothing; the
// same texture, blurred once, is what every ReliefGlass shows.
Item {
    id: root
    property string coverUrl: ""
    property string coverBUrl: ""
    property bool playing: false
    property var bands: []               // MusicSpectrum, 0..1
    property bool heard: false
    // Where things are, in page pixels. The map takes them on the next step.
    property vector2d peak: Qt.vector2d(884, 330)
    property real peakRadius: 244
    property vector2d peakB: Qt.vector2d(0, 0)
    property real peakRadiusB: 1
    property real coverAAlpha: 1.0
    property real coverBAlpha: 0.0
    property real focusRadius: 340
    property vector4d calm: Qt.vector4d(270, 372, 430, 260)
    property vector4d calmB: Qt.vector4d(0, 0, 0, 0)
    property real footStart: height - 260
    property real grain: 1               // size of the land forms, grows with the page
    property bool ready: false
    property bool ticking: false         // step() is being called
    readonly property bool settling: root.pulse > 0.004 || root.beat > 0.004 || root.swells.y > 0 || root.swells.w > 0 || covers.fading
    readonly property alias blurred: blurSource
    property string _skipNextCoverFadeUrl: ""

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
        const rise = 0.75 * bass / low + 0.25 * rest / Math.max(1, now.length - low);
        root.usual += (rise - root.usual) * 0.02;
        root.strongest = Math.max(rise, root.strongest * 0.996, 0.06);
        const floor = root.usual * 1.4;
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
        const s = root.swells, on = MusicStyle.reliefSwellSpeed, fade = root.playing ? 0.94 : 0.88;
        const next = Qt.vector4d(s.x + on, s.y * fade, s.z + on, s.w * fade);
        root.sinceSwell++;
        if (hit > 0.45 && root.sinceSwell > 7) {
            root.sinceSwell = 0;
            root.nextSwell = !root.nextSwell;
            if (root.nextSwell) { next.x = 0.7; next.y = hit; }
            else { next.z = 0.7; next.w = hit; }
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
        field.peakB = root.peakB;
        field.peakRadiusB = root.peakRadiusB;
        field.coverAAlpha = root.coverAAlpha;
        field.coverBAlpha = root.coverBAlpha;
        field.focusRadius = root.focusRadius;
        field.calm = root.calm;
        field.calmB = root.calmB;
        field.footStart = root.footStart;
    }
    function swapCoverImmediate(url: string): void {
        const nextUrl = String(url || "");
        root._skipNextCoverFadeUrl = nextUrl;
        covers.showImmediate(nextUrl);
    }
    function moved(): void { if (!root.ticking) Qt.callLater(root.apply); }
    onPeakChanged: root.moved()
    onPeakRadiusChanged: root.moved()
    onPeakBChanged: root.moved()
    onPeakRadiusBChanged: root.moved()
    onCoverAAlphaChanged: root.moved()
    onCoverBAlphaChanged: root.moved()
    onFocusRadiusChanged: root.moved()
    onCalmChanged: root.moved()
    onCalmBChanged: root.moved()
    onFootStartChanged: root.moved()
    onTickingChanged: root.moved()
    Component.onCompleted: {
        first.url = root.coverUrl;
        root.ready = true;
        root.apply();
    }

    ShaderEffect {
        id: field
        anchors.fill: parent
        property var cover: coverSource
        property var coverB: coverBSource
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
        property vector2d peakB: Qt.vector2d(0, 0)
        property real peakRadiusB: 1
        property real coverAAlpha: 1
        property real coverBAlpha: 0
        property vector4d calm
        property vector4d calmB: Qt.vector4d(0, 0, 0, 0)
        property color baseColor: MusicStyle.reliefBase
        property color inkColor: MusicStyle.reliefInk
        fragmentShader: Qt.resolvedUrl("shaders/relief.frag.qsb")
        Behavior on baseColor { enabled: MusicStyle.animate; ColorAnimation { duration: 400 } }
        Behavior on inkColor { enabled: MusicStyle.animate; ColorAnimation { duration: 400 } }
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

    // The covers, one over the other while the new one comes in.
    Item {
        id: covers
        property int current: 0
        readonly property bool fading: fade.running
        width: 640
        height: 640
        function show(url: string): void {
            const below = covers.current === 0 ? first : second, above = covers.current === 0 ? second : first;
            // Changed again before it arrived: the one on screen stays below.
            if (!below.settled && above.settled) { below.url = url; return; }
            fade.stop();
            above.opacity = 0;
            above.z = 1;
            below.z = 0;
            below.opacity = 1;
            above.url = url;
            covers.current = 1 - covers.current;
            covers.reveal();
        }
        function showImmediate(url: string): void {
            fade.stop();
            const curSlot = covers.current === 0 ? first : second;
            const otherSlot = covers.current === 0 ? second : first;
            curSlot.url = url;
            curSlot.opacity = 1;
            curSlot.z = 1;
            otherSlot.opacity = 0;
            otherSlot.z = 0;
        }
        function reveal(): void {
            const above = covers.current === 0 ? first : second;
            if (!above.settled || above.opacity === 1) return;
            if (!MusicStyle.animate) { above.opacity = 1; return; }
            fade.target = above;
            fade.restart();
        }
        NumberAnimation {
            id: fade
            property: "opacity"
            to: 1
            duration: 300
            easing.type: Easing.OutCubic
        }
        Art { id: first }
        Art { id: second; opacity: 0 }
    }
    onCoverUrlChanged: {
        if (!root.ready) return;
        if (root._skipNextCoverFadeUrl.length > 0 && root.coverUrl === root._skipNextCoverFadeUrl) {
            root._skipNextCoverFadeUrl = "";
            return;
        }
        root._skipNextCoverFadeUrl = "";
        covers.show(root.coverUrl);
    }
    ShaderEffectSource {
        id: coverSource
        width: covers.width
        height: covers.height
        sourceItem: covers
        hideSource: true
        visible: false
    }
    // Incoming track cover B texture for dual-cover Mixer transitions (idle when coverBUrl is empty).
    Item {
        id: coverBItem
        width: 640
        height: 640
        Art {
            id: artB
            url: root.coverBUrl
            notifyCovers: false
        }
    }
    ShaderEffectSource {
        id: coverBSource
        width: coverBItem.width
        height: coverBItem.height
        sourceItem: coverBItem
        hideSource: true
        visible: false
        live: root.coverBAlpha > 0.001 || root.coverBUrl.length > 0
    }
    component Art: Item {
        id: art
        property string url: ""
        property bool notifyCovers: true
        property bool small: true          // the resized address; some servers only have the full one
        readonly property string full: MusicStyle.normalizeImageUrl(art.url)
        readonly property string sized: MusicStyle.thumb(art.url, 720)
        readonly property bool missing: art.full.length === 0 || (image.status === Image.Error && (!art.small || art.sized === art.full))
        readonly property bool settled: art.missing || image.status === Image.Ready
        anchors.fill: parent
        onUrlChanged: art.small = true
        onSettledChanged: if (art.notifyCovers) covers.reveal()
        Rectangle {
            anchors.fill: parent
            color: MusicStyle.colTertiaryContainer
            MusicIcon {
                anchors.centerIn: parent
                symbol: "music_note"
                size: 260
                color: MusicStyle.colOnTertiaryContainer
            }
        }
        Image {
            id: image
            anchors.fill: parent
            visible: status === Image.Ready
            source: art.small ? art.sized : art.full
            sourceSize: Qt.size(720, 720)
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            onStatusChanged: if (status === Image.Error && art.small && art.sized !== art.full) art.small = false
        }
    }
}
