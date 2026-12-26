pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// Relief Now Playing (Tocando agora — relevo): the page is a contour map in the theme colour
// that moves with the music, and the cover is the ground above a certain altitude, so its
// outline is a contour line. Lyrics, queue and related open at the right while the island
// slides aside and gets smaller. Measures are those of the 1280×800 prototype; the rest of the
// sizes follow from the edges they hang from.
Item {
    id: root
    required property var np               // MusicNowPlaying
    readonly property var cur: np.cur
    readonly property string mode: np.shownTab       // "" (title) | lyrics | queue | related
    readonly property bool narrow: width < 1100      // the panel takes the whole width
    readonly property bool tiny: width < 760         // the island sits above the title
    readonly property bool stacked: width < 600      // the two rows of controls, one over the other
    readonly property real foot: height - (stacked ? 60 : 0)     // the controls hang from here
    readonly property int side: stacked ? 16 : 32
    readonly property color ink: MusicStyle.reliefInk
    readonly property bool shown: np.open && MusicPlayer.windowVisible
    readonly property bool going: MusicPlayer.isPlaying || MusicPlayer.isLoading

    // ── Clock ───────────────────────────────────────────────────────────────
    NowPlayingClock {
        id: ticker
        active: root.np.open
    }
    NowPlayingSuggestions {
        id: suggested
        active: root.shown
    }
    MusicSpectrum {
        id: spectrum
        active: MusicStyle.animate && MusicPlayer.isPlaying && root.shown
    }
    ReliefOutput { id: output }
    property real dragRatio: -1
    readonly property bool endless: MusicPlayer.durationMs <= 0 && MusicPlayer.isPlaying
    readonly property real playedMs: root.dragRatio >= 0 ? root.dragRatio * MusicPlayer.durationMs : ticker.ms
    // The map, the wave and the marker share one beat of 30 frames a second, so a frame of the
    // window is drawn once for all of them. Nothing moves, nothing ticks.
    property real shownRatio: 0
    function takeRatio(): void {
        root.shownRatio = MusicPlayer.durationMs > 0 ? Math.max(0, Math.min(1, root.playedMs / MusicPlayer.durationMs)) : 0;
    }
    onPlayedMsChanged: if (!beat.running || root.dragRatio >= 0) root.takeRatio()
    Connections {
        target: MusicPlayer
        function onDurationMsChanged() { root.takeRatio(); }
    }
    Component.onCompleted: {
        root._prevCurVid = root._curVid;
        root.takeRatio();
        root.refreshIncomingTrack();
    }
    Timer {
        id: beat
        interval: MusicStyle.reliefTick
        repeat: true
        running: MusicStyle.animate && root.shown
            && (root.going || terrain.settling || seek.settling || slide.running
                || root.mixActive || root.handoffSettle > 0.001
                || root._handoffAwaitingCur || root.manualSwapSettle > 0.001)
        onRunningChanged: root.takeRatio()
        onTriggered: {
            terrain.step();
            seek.step();
            root.takeRatio();
        }
    }

    // ── Where the island goes ───────────────────────────────────────────────
    property real aside: root.mode !== "" ? 1 : 0        // 0 title page → 1 panel open
    onAsideChanged: if (root.mixActive) root._recordMixSnapshot()
    Behavior on aside {
        enabled: MusicStyle.animate && root.np.progress >= 1
        NumberAnimation { id: slide; duration: MusicStyle.reliefMove; easing.type: Easing.OutCubic }
    }
    function between(a: real, b: real): real { return a + (b - a) * root.aside; }
    readonly property real progressY: foot - 154
    readonly property real roomTop: 84
    readonly property real room: foot - 178 - roomTop          // between head and progress
    readonly property real grown: Math.min(304 / 244, Math.max(1, Math.min(width / 1280, height / 800)))
    readonly property real peakR: tiny ? Math.min(170, width * 0.3, room * 0.25)
        : (narrow ? 190 : 244 * grown) * Math.min(1, room / 538)
    readonly property real peakX: tiny ? width / 2 : narrow ? width - peakR - 60 : width - 396
    readonly property real peakY: tiny ? roomTop + peakR * 1.05 : 330 + (height - 800) * 0.48
    readonly property real titleY: tiny ? peakY + peakR * 1.15 : 373 + (height - 800) * 0.5
    readonly property real titleWidth: tiny ? width - side * 2
        : Math.max(200, Math.min(640 * Math.max(1, width / 1280), peakX - peakR * 0.88 - side))

    readonly property real panelWidth: narrow ? width - side * 2 : MusicStyle.reliefPanel
    readonly property real panelX: width - side - panelWidth
    // Under a full-width panel the song is one small line above the progress.
    readonly property real panelBottom: foot - 190 - (narrow ? 74 : 0)
    readonly property real nameY: narrow ? foot - 254 : foot - 312
    readonly property real asideR: narrow ? peakR : Math.min(184 * Math.max(1, grown * 1.1), (nameY - 68) * 0.438, panelX * 0.305)
    readonly property real asideX: narrow ? -peakR * 2 : panelX * 0.45
    readonly property real asideY: narrow ? peakY : 68 + (nameY - 68) * 0.486

    // ── Dual-Cover Mixer Transition State (zero frame-1 jump at t=0.0, C1 continuous curves) ──
    function smoothstep(e0: real, e1: real, x: real): real {
        const span = e1 - e0;
        if (Math.abs(span) < 0.0001) return x >= e0 ? 1 : 0;
        const u = Math.max(0, Math.min(1, (x - e0) / span));
        return u * u * (3 - 2 * u);
    }
    function easeInOutCubic(x: real): real {
        const u = Math.max(0, Math.min(1, x));
        return u < 0.5 ? 4 * u * u * u : 1 - Math.pow(-2 * u + 2, 3) / 2;
    }
    function lerp(a: real, b: real, f: real): real { return a + (b - a) * f; }

    property var incomingTrack: null
    function _copyTrackObj(t): var {
        if (!t || !t.videoId) return null;
        return {
            videoId: String(t.videoId || ""),
            title: String(t.title || ""),
            coverUrl: String(t.coverUrl || t.thumbnail || ""),
            artist: String(t.artist || ""),
            artistNames: String(t.artistNames || ""),
            artistIds: String(t.artistIds || ""),
            artists: Array.isArray(t.artists) ? t.artists : (t.artistNames ? String(t.artistNames).split("\n") : []),
            artistsText: String(t.artistsText || "")
        };
    }
    function refreshIncomingTrack(): void {
        if (!MusicMix.playback.active || !MusicMix.playback.inTransition || root.handoffActive || root._handoffAwaitingCur) {
            root.incomingTrack = null;
            return;
        }
        const toId = String(MusicMix.playback.activeToId || "");
        const curId = String(root.cur?.videoId || "");
        if (toId.length > 0 && toId !== curId) {
            for (let i = 0; i < MusicPlayer.queue.count; i++) {
                const row = MusicPlayer.queue.get(i);
                if (row && String(row.videoId || "") === toId) {
                    root.incomingTrack = root._copyTrackObj(row);
                    return;
                }
            }
        }
        const nxt = root.np.nextTrack;
        if (nxt && String(nxt.videoId || "") !== curId) {
            root.incomingTrack = root._copyTrackObj(nxt);
            return;
        }
        root.incomingTrack = null;
    }
    Connections {
        target: MusicMix.playback
        function onActiveChanged() {
            root.refreshIncomingTrack();
            if (!MusicMix.playback.active) root.cancelMixVisuals();
        }
        function onInTransitionChanged() {
            if (MusicMix.playback.inTransition) {
                handoffWaitTimer.stop();
                root._handoffAwaitingCur = false;
                root.refreshIncomingTrack();
                root._recordMixSnapshot();
                return;
            }
            if (root.handoffActive) {
                root.incomingTrack = null;
                return;
            }
            const completedMix = MusicMix.playback.active && MusicPlayer.isPlaying && !root.tiny
                && root._lastMixToId.length > 0
                && (root._lastMixProgress >= 0.55 || Number(MusicMix.playback.transitionProgress || 0) >= 0.95);
            if (completedMix) {
                if (root._curVid === root._lastMixToId) {
                    root._beginMixerHandoff();
                } else {
                    root._handoffAwaitingCur = true;
                    root.incomingTrack = null;
                    handoffWaitTimer.restart();
                }
                return;
            }
            root._handoffAwaitingCur = false;
            root.refreshIncomingTrack();
        }
        function onActiveToIdChanged() { root.refreshIncomingTrack(); }
        function onTransitionProgressChanged() {
            if (root.mixActive) root._recordMixSnapshot();
        }
    }
    Connections {
        target: MusicPlayer
        function onIsPlayingChanged() {
            if (!MusicPlayer.isPlaying) root.cancelMixVisuals();
        }
        function onCurrentIndexChanged() { Qt.callLater(root.refreshIncomingTrack); }
    }
    Connections {
        target: root.np
        function onNextTrackChanged() { root.refreshIncomingTrack(); }
    }
    property string _prevCurVid: ""
    property bool _handoffAwaitingCur: false
    property real manualSwapSettle: 0.0
    readonly property real manualTrackAlpha: 1.0 - root.manualSwapSettle
    NumberAnimation {
        id: manualTrackAnim
        target: root
        property: "manualSwapSettle"
        from: 1.0
        to: 0.0
        duration: 240
        easing.type: Easing.OutCubic
    }
    Timer {
        id: handoffWaitTimer
        interval: 260
        repeat: false
        onTriggered: {
            root._handoffAwaitingCur = false;
            root.refreshIncomingTrack();
        }
    }
    function _beginMixerHandoff(): void {
        handoffWaitTimer.stop();
        manualTrackAnim.stop();
        root.manualSwapSettle = 0.0;
        root._handoffAwaitingCur = false;
        terrain.swapCoverImmediate(root.cur?.coverUrl || "");
        root._handoffFromX = root._lastMixFromX;
        root._handoffFromY = root._lastMixFromY;
        root._handoffFromR = root._lastMixFromR;
        root._handoffTrack = root._lastMixTrack;
        root._lastMixProgress = 0.0;
        root._lastMixToId = "";
        root._lastMixTrack = null;
        root.incomingTrack = null;
        if (MusicStyle.animate) {
            root.handoffSettle = 1.0;
            handoffAnim.restart();
        } else {
            handoffAnim.stop();
            root.handoffSettle = 0.0;
            root._handoffTrack = null;
        }
    }
    readonly property string _curVid: String(root.cur?.videoId || "")
    on_CurVidChanged: {
        const prevVid = root._prevCurVid;
        root._prevCurVid = root._curVid;
        const isMixerHandoff = root._curVid.length > 0 && root._curVid === root._lastMixToId
            && (root._handoffAwaitingCur || root._lastMixProgress >= 0.55)
            && MusicMix.playback.active && MusicPlayer.isPlaying && !root.tiny;
        if (isMixerHandoff) {
            root._beginMixerHandoff();
            return;
        }
        handoffWaitTimer.stop();
        root._handoffAwaitingCur = false;
        handoffAnim.stop();
        root.handoffSettle = 0.0;
        root._handoffTrack = null;
        root._lastMixProgress = 0.0;
        root._lastMixToId = "";
        root._lastMixTrack = null;
        if (prevVid.length > 0 && root._curVid.length > 0 && prevVid !== root._curVid
                && MusicStyle.animate && root.shown) {
            root.manualSwapSettle = 1.0;
            manualTrackAnim.restart();
        } else {
            manualTrackAnim.stop();
            root.manualSwapSettle = 0.0;
        }
        root.refreshIncomingTrack();
    }

    readonly property bool handoffActive: root.handoffSettle > 0.001
    readonly property bool mixActive: MusicMix.playback.active && MusicMix.playback.inTransition && MusicPlayer.isPlaying
        && !root.tiny && !root.handoffActive && !root._handoffAwaitingCur
        && root.incomingTrack !== null && String(root.incomingTrack?.videoId || "") !== root._curVid
    // Purely coupled to real progress t: at t=0.0, slideA===0.0 (exact pixel match to normal state!)
    readonly property real mixT: root.mixActive ? Math.max(0, Math.min(1, MusicMix.playback.transitionProgress)) : 0
    readonly property real slideA: root.mixActive ? root.easeInOutCubic(Math.min(1.0, root.mixT / 0.34)) : 0.0
    readonly property real mixCoverBAlpha: root._handoffAwaitingCur ? 1.0 : (root.mixActive ? root.smoothstep(0.06, 0.50, root.mixT) : 0.0)
    readonly property real mixScaleB: root._handoffAwaitingCur ? 1.0 : (0.68 + 0.32 * root.smoothstep(0.04, 0.54, root.mixT))
    readonly property real mixTextBAlpha: root._handoffAwaitingCur ? 1.0 : (root.mixActive ? root.smoothstep(0.10, 0.54, root.mixT) : 0.0)
    readonly property real mixFadeOutA: root._handoffAwaitingCur ? 0.0 : (root.mixActive ? (1.0 - root.smoothstep(0.76, 0.96, root.mixT)) : 1.0)
    readonly property real mixCoverAAlpha: root._handoffAwaitingCur ? 0.0 : (root.mixActive ? root.mixFadeOutA : 1.0)
    readonly property real mixTextAAlpha: root._handoffAwaitingCur ? 0.0 : (root.mixActive ? root.mixFadeOutA : 1.0)
    readonly property real mixIndicatorAlpha: root.mixActive
        ? root.smoothstep(0.0, 0.06, root.mixT) * (1.0 - root.smoothstep(0.95, 1.0, root.mixT))
        : 0.0
    readonly property string mixBadgeText: {
        void MusicMix.stateVersion;
        if (!root.mixActive) return "";
        const tr = MusicMix.playback.activePlaylistId
            ? MusicMix.transitionFor(MusicMix.playback.activePlaylistId, MusicMix.playback.activeFromId, MusicMix.playback.activeToId)
            : null;
        const b = Number(tr?.bars || 0);
        return b > 0 ? ("MIX · " + b + (b === 1 ? " BAR" : " BARS")) : "MIX";
    }

    // Balanced dual-cover geometry for 1280×800, 1920×1080, 2560×1440 (both panel closed & open)
    readonly property real mixR: Math.min(root.peakR * (root.width >= 1800 ? 0.88 : 0.74), root.width * 0.125, root.room * 0.34)
    readonly property real mixPairHalf: root.mixR * 1.12
    readonly property real mixAX: root.width * 0.5 - root.mixPairHalf
    readonly property real mixBX: root.width * 0.5 + root.mixPairHalf
    readonly property real mixY: root.peakY
    readonly property real mixTextW: Math.max(170, Math.min(560, root.width * 0.5 - root.mixR * 2.06 - root.side - 24))
    readonly property int mixTitleMax: Math.max(28, Math.min(92, Math.floor(root.mixTextW * 0.24)))
    readonly property int mixTitleMin: Math.max(22, Math.min(48, Math.floor(root.mixTextW * 0.14)))

    readonly property real asideSafeW: Math.max(200, root.panelX - root.side * 2 - 20)
    readonly property real asideMixR: root.narrow ? root.peakR : Math.min(root.asideR * 0.84, root.asideSafeW / 4.25, (root.nameY - 84) * 0.36)
    readonly property real asideMixCenterX: root.narrow ? -root.peakR * 2 : root.side + root.asideSafeW * 0.5
    readonly property real asideMixAX: root.narrow ? -root.peakR * 2 : root.asideMixCenterX - root.asideMixR * 1.10
    readonly property real asideMixBX: root.narrow ? -root.peakR * 2 : root.asideMixCenterX + root.asideMixR * 1.10
    readonly property real asideMixY: root.asideY

    readonly property real normPeakX: root.between(root.peakX, root.asideX)
    readonly property real normPeakY: root.between(root.peakY, root.asideY)
    readonly property real normPeakR: root.between(root.peakR, root.asideR)
    readonly property real curMixAX: root.between(root.mixAX, root.asideMixAX)
    readonly property real curMixBX: root.between(root.mixBX, root.asideMixBX)
    readonly property real curMixY: root.between(root.mixY, root.asideMixY)
    readonly property real curMixR: root.between(root.mixR, root.asideMixR)

    // Smooth post-mix handoff: when Track B takes over at t -> 1.0, cover AND single title glide continuously!
    property real handoffSettle: 0.0
    property real _handoffFromX: 0.0
    property real _handoffFromY: 0.0
    property real _handoffFromR: 200.0
    property var _handoffTrack: null
    property real _lastMixProgress: 0.0
    property string _lastMixToId: ""
    property var _lastMixTrack: null
    property real _lastMixFromX: 0.0
    property real _lastMixFromY: 0.0
    property real _lastMixFromR: 200.0
    readonly property real handoffCurve: root.easeInOutCubic(root.handoffSettle)
    readonly property var activeIncomingTrackB: root._handoffAwaitingCur
        ? root._lastMixTrack
        : (root.mixActive ? root.incomingTrack : null)
    NumberAnimation {
        id: handoffAnim
        target: root
        property: "handoffSettle"
        from: 1.0
        to: 0.0
        duration: 620
        easing.type: Easing.Linear
        onStopped: if (root.handoffSettle <= 0.001) root._handoffTrack = null
    }
    function _recordMixSnapshot(): void {
        if (!root.incomingTrack?.videoId) return;
        root._lastMixProgress = Math.max(root._lastMixProgress, Math.max(0, Math.min(1, MusicMix.playback.transitionProgress)));
        root._lastMixToId = String(root.incomingTrack.videoId);
        root._lastMixTrack = root._copyTrackObj(root.incomingTrack);
        root._lastMixFromX = root.curMixBX;
        root._lastMixFromY = root.curMixY;
        root._lastMixFromR = root.curMixR * root.mixScaleB;
    }
    function cancelMixVisuals(): void {
        handoffWaitTimer.stop();
        root._handoffAwaitingCur = false;
        handoffAnim.stop();
        root.handoffSettle = 0.0;
        root._handoffTrack = null;
        root._lastMixProgress = 0.0;
        root._lastMixToId = "";
        root._lastMixTrack = null;
        root.incomingTrack = null;
    }

    ReliefMap {
        id: terrain
        anchors.fill: parent
        coverUrl: root.cur?.coverUrl || ""
        coverBUrl: root.activeIncomingTrackB?.coverUrl || ""
        playing: root.going
        bands: spectrum.bands
        heard: spectrum.heard
        ticking: beat.running
        peak: root.handoffActive
            ? Qt.vector2d(root.lerp(root.normPeakX, root._handoffFromX, root.handoffCurve),
                          root.lerp(root.normPeakY, root._handoffFromY, root.handoffCurve))
            : Qt.vector2d(root.lerp(root.normPeakX, root.curMixAX, root.slideA),
                          root.lerp(root.normPeakY, root.curMixY, root.slideA))
        peakRadius: root.handoffActive
            ? root.lerp(root.normPeakR, root._handoffFromR, root.handoffCurve)
            : root.lerp(root.normPeakR, root.curMixR, root.slideA)
        peakB: Qt.vector2d(root.curMixBX, root.curMixY)
        peakRadiusB: Math.max(1, root.curMixR * root.mixScaleB)
        coverAAlpha: root.mixCoverAAlpha
        coverBAlpha: root.mixCoverBAlpha
        footStart: root.foot - 260
        grain: root.grown
        focusRadius: peakRadius * root.between(340 / 244, 262 / 184)
        calm: root.tiny && root.mode === ""
            ? Qt.vector4d(root.width / 2, root.titleY + 80, root.width * 0.8, 180)
            : Qt.vector4d(
                root.between(
                    root.handoffActive
                        ? root.lerp(root.titleWidth * 0.424, root.width - root.side - root.mixTextW * 0.5, root.handoffCurve)
                        : root.lerp(root.titleWidth, root.mixTextW, root.slideA) * 0.424,
                    root.panelX + root.panelWidth * 0.52
                ),
                root.between(root.titleY, (92 + root.panelBottom) / 2 - 11),
                root.between(
                    root.handoffActive
                        ? root.lerp(root.titleWidth * 0.675, root.mixTextW * 0.72, root.handoffCurve)
                        : root.lerp(root.titleWidth, root.mixTextW, root.slideA) * 0.675,
                    root.panelWidth * 0.776
                ),
                root.between(260, 370 + (root.height - 800) / 2)
            )
        calmB: root.mixTextBAlpha > 0.001 && !root.handoffActive && root.aside < 0.5 && !root.tiny
            ? Qt.vector4d(root.width - root.side - root.mixTextW * 0.5, root.titleY, root.mixTextW * 0.72, 240)
            : Qt.vector4d(0, 0, 0, 0)
    }

    component Block: ReliefButton { map: terrain }

    // The cover opens its album.
    MouseArea {
        readonly property real r: terrain.peakRadius * 0.62
        x: terrain.peak.x - r
        y: terrain.peak.y - r
        width: r * 2
        height: r * 2
        enabled: root.np.sameSource && String(root.cur?.albumId || "").length > 0
        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: MusicNav.openAlbum(root.np.albumName, root.cur?.albumId || "")
        Accessible.role: Accessible.Button
        Accessible.name: Translation.tr("Open album")
    }

    // ── Head ────────────────────────────────────────────────────────────────
    Row {
        id: head
        x: root.side
        y: 20
        spacing: 8
        Block {
            symbol: "expand_more"
            iconPx: 24
            label: Translation.tr("Close")
            onClicked: MusicStore.nowPlayingOpen = false
        }
        Fact {
            symbol: "queue_music"
            text: root.np.originLabel
            label: (root.np.originAway ? Translation.tr("Playing from another source") : Translation.tr("Playing from")) + " " + root.np.originLabel
            enabled: root.np.canOpenOrigin
            onClicked: MusicNav.openPlayingSource()
        }
        Fact {
            id: outputPill
            visible: output.name.length > 0 && root.width >= 480
            symbol: output.symbol
            text: output.name
            label: Translation.tr("Audio output") + ": " + output.name
            onClicked: output.openMenu(outputPill)
        }
    }
    // Where the music comes from and where it goes: icon and words, only the icon when narrow.
    component Fact: Block {
        id: fact
        readonly property bool wordy: !root.narrow && text.length > 0
        property string words: text
        readonly property real most: Math.max(120, (tabs.x - 32 - 48 - 24) / 2 - 8)
        opacity: 1             // not a button when there is nowhere to go, but never dimmed
        implicitWidth: wordy ? Math.min(most, 20 + 8 + name.implicitWidth + 36) : 48
        contentItem: Item {
            Row {
                anchors.centerIn: parent
                spacing: 8
                MusicIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    symbol: fact.symbol
                    size: 20
                    color: fact.content
                }
                MusicText {
                    id: name
                    anchors.verticalCenter: parent.verticalCenter
                    visible: fact.wordy
                    width: Math.min(implicitWidth, fact.width - 64)
                    text: fact.text
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    color: fact.content
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                }
            }
        }
    }
    Row {
        id: tabs
        anchors.right: more.left
        anchors.rightMargin: 8
        y: 20
        spacing: 3
        Repeater {
            model: [
                { id: "lyrics", label: Translation.tr("Lyrics"), symbol: "lyrics" },
                { id: "queue", label: Translation.tr("Queue"), symbol: "queue_music" },
                { id: "related", label: Translation.tr("Related"), symbol: "auto_awesome_motion" }
            ]
            Block {
                required property var modelData
                required property int index
                symbol: modelData.symbol
                label: modelData.label
                text: root.narrow ? "" : modelData.label
                iconPx: 20
                pad: 20
                selected: root.mode === modelData.id
                corners: selected ? 24 : index === 0 ? [24, 8, 8, 24] : index === 2 ? [8, 24, 24, 8] : 8
                Accessible.checkable: true
                Accessible.checked: selected
                onClicked: root.np.showTab(modelData.id)
            }
        }
    }
    Block {
        id: more
        anchors.right: parent.right
        anchors.rightMargin: root.side
        y: 20
        symbol: "more_vert"
        iconPx: 24
        label: Translation.tr("More options")
        onClicked: MusicStore.openMenu("player", root.cur, more, 0, 0)
    }

    // ── Title ───────────────────────────────────────────────────────────────
    component Artist: MusicArtistLinks {
        property var trackData: root.cur
        artists: MusicNav.artistsOf(trackData)
        fallbackText: MusicStore.subtitle(trackData)
        color: root.ink
        hoverColor: root.ink
        weight: MusicStyle.textTitleRowWeight
    }
    // Shared title typography & mix scale helpers so Track B matches page pixel-for-pixel at handoff!
    readonly property real mainTitleSpace: root.tiny ? root.foot - 190 - root.titleY - 30 : root.room - 70
    readonly property int mainTitleMaxSize: Math.max(24, Math.min(root.tiny ? 72 : root.narrow ? 120 : 172, Math.floor(mainTitleSpace / 2 / (150 / 172))))
    readonly property int mainTitleMinSize: Math.min(mainTitleMaxSize, root.tiny ? 34 : root.narrow ? 64 : 96)
    function calcMixTitleScale(paintedW: real, fontSz: real): real {
        return Math.min(0.86, root.mixTextW / Math.max(1, paintedW), root.mixTitleMax / Math.max(1, fontSz));
    }

    // Primary Track title: fixed layout width + GPU Scale + continuous alignProgress.
    // On Mixer handoff, glides as ONE single 100%-opaque element from Track B's right mix slot to the left!
    Item {
        id: page
        readonly property real h: root.handoffActive ? root.handoffCurve : 0.0
        readonly property real mixScale: root.calcMixTitleScale(title.paintedMaxWidth, title.size)
        readonly property real titleScaleA: root.tiny ? 1.0 : (h > 0.0001 ? root.lerp(1.0, mixScale, h) : root.lerp(1.0, mixScale, root.slideA))
        readonly property real artistBasePx: root.tiny ? 18 : 22
        readonly property real artistMixRatio: 18.0 / artistBasePx
        readonly property real artistScaleA: root.tiny ? 1.0 : (h > 0.0001 ? root.lerp(1.0, artistMixRatio, h) : root.lerp(1.0, artistMixRatio, root.slideA))
        readonly property real restBlockH: 30 + title.implicitHeight
        readonly property real restTopY: root.tiny ? root.titleY : Math.max(root.roomTop, root.titleY - restBlockH * 0.5)
        readonly property real mixBlockH: 26 + title.implicitHeight * mixScale
        readonly property real mixTopY: Math.max(root.roomTop, root.titleY - mixBlockH * 0.5)
        readonly property real mixLeftX: (root.width - root.side) - title.paintedMaxWidth * mixScale
        readonly property real visualRightEdge: x + title.paintedMaxWidth * titleScaleA
        x: h > 0.0001 ? root.lerp(root.side, mixLeftX, h) : root.side
        y: (h > 0.0001 ? root.lerp(restTopY, mixTopY, h) : (root.tiny ? restTopY : root.lerp(restTopY, mixTopY, root.slideA)))
            + (root.handoffActive ? 0.0 : root.manualSwapSettle * 10.0)
        width: root.titleWidth
        height: restBlockH
        opacity: root._handoffAwaitingCur
            ? 0.0
            : Math.max(0, 1 - root.aside * 2.4) * (root.handoffActive ? 1.0 : (root.mixTextAAlpha * root.manualTrackAlpha))
        visible: opacity > 0.005
        Artist {
            id: artistMain
            readonly property real maxUnscaledW: root.tiny
                ? parent.width
                : (page.h > 0.0001
                    ? root.lerp(root.titleWidth, root.mixTextW / page.artistMixRatio, page.h)
                    : root.lerp(root.titleWidth, root.mixTextW / page.artistMixRatio, root.slideA))
            readonly property real visW: width * page.artistScaleA
            x: page.h > 0.0001 ? root.lerp(0.0, title.paintedMaxWidth * page.mixScale - visW, page.h) : 0.0
            y: 0
            width: Math.min(implicitWidth, maxUnscaledW)
            pixelSize: Math.round(page.artistBasePx)
            lineHeight: 28
            transform: Scale {
                origin.x: 0
                origin.y: 0
                xScale: page.artistScaleA
                yScale: page.artistScaleA
            }
        }
        ReliefTitle {
            id: title
            y: page.h > 0.0001 ? root.lerp(30, 26, page.h) : (root.tiny ? 30 : root.lerp(30, 26, root.slideA))
            width: parent.width
            alignProgress: page.h
            text: root.cur?.title || Translation.tr("Nothing playing")
            maxSize: root.mainTitleMaxSize
            minSize: root.mainTitleMinSize
            transform: Scale {
                origin.x: 0
                origin.y: 0
                xScale: page.titleScaleA
                yScale: page.titleScaleA
            }
        }
    }
    // Incoming Track B artist & title on the right ONLY during active Mixer transition (immediately yields to `page` on handoff!).
    Item {
        id: pageB
        readonly property real effectiveAlpha: root.mixTextBAlpha
        readonly property real scaleB: root.calcMixTitleScale(titleB.paintedMaxWidth, titleB.size)
        readonly property real artistRatioB: 18.0 / 22.0
        readonly property real mixBlockHB: 26 + titleB.implicitHeight * scaleB
        width: root.titleWidth
        height: 30 + titleB.implicitHeight
        x: (root.width - root.side) - titleB.paintedMaxWidth * scaleB + (1.0 - effectiveAlpha) * 20
        y: Math.max(root.roomTop, root.titleY - mixBlockHB * 0.5)
        opacity: Math.max(0, 1 - root.aside * 2.4) * effectiveAlpha
        visible: opacity > 0.005 && !root.tiny && !root.handoffActive && root.activeIncomingTrackB !== null
        Artist {
            id: artistB
            trackData: root.activeIncomingTrackB
            readonly property real visW: width * pageB.artistRatioB
            x: titleB.paintedMaxWidth * pageB.scaleB - visW
            y: 0
            width: Math.min(implicitWidth, root.mixTextW / pageB.artistRatioB)
            pixelSize: 22
            lineHeight: 28
            transform: Scale {
                origin.x: 0
                origin.y: 0
                xScale: pageB.artistRatioB
                yScale: pageB.artistRatioB
            }
        }
        ReliefTitle {
            id: titleB
            y: 26
            width: parent.width
            alignProgress: 1.0
            text: root.activeIncomingTrackB?.title || ""
            maxSize: root.mainTitleMaxSize
            minSize: root.mainTitleMinSize
            transform: Scale {
                origin.x: 0
                origin.y: 0
                xScale: pageB.scaleB
                yScale: pageB.scaleB
            }
        }
    }
    // Panel-open (Lyrics / Queue / Related) compact song title: continuous single-title glide on handoff!
    Item {
        id: asideNameA
        readonly property real fullW: root.narrow ? root.width - root.side * 2 : Math.max(200, root.panelX - root.side * 2)
        readonly property real splitW: Math.max(120, (fullW - 18) * 0.5)
        readonly property real h: (!root.narrow && root.handoffActive) ? root.handoffCurve : 0.0
        function calcAsideScale(paintedW: real, fontSz: real): real {
            return Math.min(0.75, splitW / Math.max(1, paintedW), 42 / Math.max(1, fontSz));
        }
        readonly property real mixScale: calcAsideScale(name.paintedMaxWidth, name.size)
        readonly property real scaleAsideA: root.narrow ? 1.0 : (h > 0.0001 ? root.lerp(1.0, mixScale, h) : root.lerp(1.0, mixScale, root.slideA))
        readonly property real artistRatioAside: 16.0 / 19.0
        readonly property real artistScaleAside: root.narrow ? 1.0 : (h > 0.0001 ? root.lerp(1.0, artistRatioAside, h) : root.lerp(1.0, artistRatioAside, root.slideA))
        readonly property real mixLeftX: (root.side + fullW) - name.paintedMaxWidth * mixScale
        x: h > 0.0001 ? root.lerp(root.side, mixLeftX, h) : root.side
        y: root.nameY + name.implicitHeight * (1.0 - scaleAsideA)
            + (root.handoffActive ? 0.0 : root.manualSwapSettle * 8.0)
        width: fullW
        opacity: (!root.narrow && root._handoffAwaitingCur)
            ? 0.0
            : Math.max(0, (root.aside - 0.45) / 0.55)
                * (root.narrow
                    ? (root.handoffActive ? 1.0 : root.manualTrackAlpha)
                    : (root.handoffActive ? 1.0 : (root.mixTextAAlpha * root.manualTrackAlpha)))
        visible: opacity > 0.005
        ReliefTitle {
            id: name
            width: parent.width
            alignProgress: asideNameA.h
            text: title.text
            maxLines: 1
            maxSize: root.narrow ? 32 : 72
            minSize: root.narrow ? 24 : 44
            lineRatio: 74 / 72
            transform: Scale {
                origin.x: 0
                origin.y: 0
                xScale: asideNameA.scaleAsideA
                yScale: asideNameA.scaleAsideA
            }
        }
        Artist {
            id: artistAsideA
            readonly property real maxUnscaledW: root.narrow
                ? parent.width
                : (asideNameA.h > 0.0001
                    ? root.lerp(asideNameA.fullW, asideNameA.splitW / asideNameA.artistRatioAside, asideNameA.h)
                    : root.lerp(asideNameA.fullW, asideNameA.splitW / asideNameA.artistRatioAside, root.slideA))
            readonly property real visW: width * asideNameA.artistScaleAside
            x: asideNameA.h > 0.0001 ? root.lerp(0.0, name.paintedMaxWidth * asideNameA.mixScale - visW, asideNameA.h) : 0.0
            y: name.implicitHeight * asideNameA.scaleAsideA
            width: Math.min(implicitWidth, maxUnscaledW)
            pixelSize: root.narrow ? 16 : 19
            lineHeight: root.narrow ? 22 : 26
            transform: Scale {
                origin.x: 0
                origin.y: 0
                xScale: asideNameA.artistScaleAside
                yScale: asideNameA.artistScaleAside
            }
        }
    }
    Item {
        id: asideNameB
        readonly property real fullW: Math.max(200, root.panelX - root.side * 2)
        readonly property real splitW: Math.max(120, (fullW - 18) * 0.5)
        readonly property real effectiveAlpha: root.mixTextBAlpha
        readonly property real scaleB: asideNameA.calcAsideScale(nameB.paintedMaxWidth, nameB.size)
        readonly property real artistRatioB: 16.0 / 19.0
        x: (root.side + fullW) - nameB.paintedMaxWidth * scaleB + (1.0 - effectiveAlpha) * 14
        y: root.nameY + nameB.implicitHeight * (1.0 - scaleB)
        width: fullW
        opacity: Math.max(0, (root.aside - 0.45) / 0.55) * effectiveAlpha
        visible: opacity > 0.005 && !root.narrow && !root.handoffActive && root.activeIncomingTrackB !== null
        ReliefTitle {
            id: nameB
            width: parent.width
            alignProgress: 1.0
            text: root.activeIncomingTrackB?.title || ""
            maxLines: 1
            maxSize: 72
            minSize: 44
            lineRatio: 74 / 72
            transform: Scale {
                origin.x: 0
                origin.y: 0
                xScale: asideNameB.scaleB
                yScale: asideNameB.scaleB
            }
        }
        Artist {
            id: artistAsideB
            trackData: root.activeIncomingTrackB
            readonly property real visW: width * asideNameB.artistRatioB
            x: nameB.paintedMaxWidth * asideNameB.scaleB - visW
            y: nameB.implicitHeight * asideNameB.scaleB
            width: Math.min(implicitWidth, asideNameB.splitW / asideNameB.artistRatioB)
            pixelSize: 19
            lineHeight: 26
            transform: Scale {
                origin.x: 0
                origin.y: 0
                xScale: asideNameB.artistRatioB
                yScale: asideNameB.artistRatioB
            }
        }
    }

    // ── Panels ──────────────────────────────────────────────────────────────
    // The last panel stays while it leaves.
    property string panel: ""
    onModeChanged: if (root.mode !== "") root.panel = root.mode
    Item {
        id: panels
        readonly property real enter: (1 - root.aside) * 24
        x: root.panelX + enter
        y: root.panel === "lyrics" && !root.narrow ? 122 : 92
        width: root.panelWidth
        height: root.panelBottom - y
        opacity: root.aside
        visible: opacity > 0
        enabled: root.mode !== ""
        Loader {
            anchors.fill: parent
            active: root.panel === "lyrics" && panels.visible
            sourceComponent: ReliefLyrics { clock: ticker; map: terrain }
        }
        Loader {
            anchors.fill: parent
            active: root.panel === "queue" && panels.visible
            sourceComponent: ReliefQueue {
                map: terrain
                suggestions: suggested
                origin: Qt.point(panels.x, panels.y)
            }
        }
        Loader {
            anchors.fill: parent
            active: root.panel === "related" && panels.visible
            sourceComponent: ReliefRelated {
                map: terrain
                origin: Qt.point(panels.x, panels.y)
            }
        }
    }

    // ── Progress ────────────────────────────────────────────────────────────
    MusicText {
        x: root.side
        y: root.progressY - 12
        height: 24
        verticalAlignment: Text.AlignVCenter
        text: MusicStyle.formatTime(root.playedMs)
        color: root.ink
        font.pixelSize: 16
        font.weight: Font.ExtraBold
        font.features: MusicStyle.tabular
    }
    MusicText {
        anchors.right: parent.right
        anchors.rightMargin: root.side
        y: root.progressY - 12
        height: 24
        verticalAlignment: Text.AlignVCenter
        visible: MusicPlayer.durationMs > 0
        text: MusicStyle.formatTime(MusicPlayer.durationMs)
        color: root.ink
        font.pixelSize: 16
        font.weight: Font.ExtraBold
        font.features: MusicStyle.tabular
    }
    ReliefSeekBar {
        id: seek
        readonly property int inset: MusicPlayer.durationMs >= 3600000 || root.playedMs >= 3600000 ? 88 : 64
        x: root.side + inset
        y: root.progressY - 24
        width: root.width - x - root.side - (root.endless ? 0 : inset)
        ratio: root.shownRatio
        playing: root.going
        endless: root.endless
        onScrubbed: r => root.dragRatio = r
        onReleased: {
            const ms = root.dragRatio * MusicPlayer.durationMs;
            if (root.dragRatio >= 0) MusicPlayer.seek(ms);
            root.dragRatio = -1;
            root.takeRatio();
        }
        onCanceled: root.dragRatio = -1
    }

    // ── Controls ────────────────────────────────────────────────────────────
    Row {
        id: transport
        x: root.stacked ? (root.width - width) / 2 : root.side
        y: root.foot - 96
        spacing: 4
        Block {
            implicitWidth: 80
            implicitHeight: 72
            corners: [36, 14, 14, 36]
            symbol: "skip_previous"
            iconPx: 32
            label: Translation.tr("Previous")
            enabled: MusicPlayer.canPrevious
            onClicked: MusicPlayer.previous()
        }
        Block {
            implicitWidth: 128
            implicitHeight: 72
            corners: MusicPlayer.isPlaying || MusicPlayer.isLoading ? 26 : 36
            selected: true
            symbol: MusicPlayer.isPlaying || MusicPlayer.isLoading ? "pause" : "play_arrow"
            busy: MusicPlayer.isLoading
            iconPx: 38
            label: MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
            onClicked: MusicPlayer.togglePlay()
        }
        Block {
            implicitWidth: 80
            implicitHeight: 72
            corners: [14, 36, 36, 14]
            symbol: "skip_next"
            iconPx: 32
            label: Translation.tr("Next")
            enabled: MusicPlayer.canNext
            onClicked: MusicPlayer.next()
        }
    }
    Row {
        id: modes
        x: root.stacked ? (root.width - width) / 2 : root.width - root.side - width
        y: root.stacked ? root.height - 72 : root.height - 86
        spacing: 3
        component Mode: Block {
            implicitWidth: 52
            implicitHeight: 52
            iconPx: 24
        }
        Mode {
            readonly property string state_: MusicStore.likeState(root.cur)
            readonly property bool liked: state_ === "yes"
            corners: [26, 8, 8, 26]
            enabled: root.np.canLike && MusicSources.canRemoteMutate(MusicSources.sourceKindOf(root.np.playingId))
            busy: state_ === "pending"
            symbol: "favorite"
            filled: liked
            label: liked ? Translation.tr("Remove like") : Translation.tr("Like")
            Accessible.checkable: true
            Accessible.checked: liked
            onClicked: MusicStore.toggleLike(root.cur)
        }
        Mode {
            corners: 8
            symbol: "shuffle"
            selected: Boolean(MusicPlayer.shuffled)
            enabled: MusicPlayer.queue.count > 1
            label: selected ? Translation.tr("Shuffle on · restore original order") : Translation.tr("Shuffle queue")
            Accessible.checkable: true
            Accessible.checked: selected
            onClicked: MusicPlayer.toggleShuffle()
        }
        Mode {
            readonly property string mode: MusicPlayer.repeatMode || "off"
            corners: 8
            symbol: mode === "one" ? "repeat_one" : "repeat"
            selected: mode !== "off"
            label: mode === "one" ? Translation.tr("Repeat one song") : mode === "all" ? Translation.tr("Repeat queue") : Translation.tr("Repeat off")
            Accessible.checkable: true
            Accessible.checked: selected
            onClicked: MusicPlayer.cycleRepeat()
        }
        Mode {
            corners: [8, 26, 26, 8]
            symbol: root.np.volumeSymbol
            label: root.np.volumeLabel
            wheelVolume: true
            onClicked: MusicPlayer.toggleMute()
        }
    }

    // ── Subtle "MIX" indicator pill above the wavy progress bar during active transition ──
    Item {
        id: mixBadge
        objectName: "npMixBadge"
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.progressY - 48 + (1 - root.mixIndicatorAlpha) * 6
        width: mixBadgeRow.implicitWidth + 24
        height: 26
        opacity: MusicPlayer.state === "error" ? 0 : root.mixIndicatorAlpha
        visible: opacity > 0.01 && root.mixBadgeText.length > 0

        ReliefGlass {
            anchors.fill: parent
            map: terrain
            topLeft: 13
        }
        Rectangle {
            anchors.fill: parent
            radius: 13
            color: "transparent"
            border.width: 1
            border.color: Qt.rgba(root.ink.r, root.ink.g, root.ink.b, 0.22)
        }
        Row {
            id: mixBadgeRow
            anchors.centerIn: parent
            spacing: 6
            MusicIcon {
                anchors.verticalCenter: parent.verticalCenter
                symbol: "auto_awesome"
                size: 13
                color: root.ink
            }
            MusicText {
                anchors.verticalCenter: parent.verticalCenter
                text: root.mixBadgeText
                color: root.ink
                font.pixelSize: 11
                font.weight: Font.ExtraBold
                font.letterSpacing: 1.4
            }
        }
    }

    NowPlayingErrorBar {
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.progressY - 34 - height
        width: Math.min(560, root.width - root.side * 2)
    }
}
