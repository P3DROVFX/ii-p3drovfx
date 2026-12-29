pragma ComponentBehavior: Bound
import QtQuick
import qs.services
import qs.music

// Coordinates the Mix full-page Now Playing surfaces inside MusicNowPlaying:
// - the live desk, beside the page. The passage from one song to the next is the page's own
//   (NowPlayingTurn), so nothing covers it.
// - NowPlayingMixQueue / NowPlayingMixLyrics replace Queue/Lyrics tabs when npFullPage && Mix active
//   (the lyrics only while MusicStore.mixLyricsPage; otherwise the style shows its own).
Item {
    id: root

    required property var np
    readonly property bool inTransition: MusicMix.playback.inTransition
    readonly property bool mixActive: MusicMix.playback.active
    readonly property bool fullPageStyle: MusicStore.npFullPage
    readonly property string tab: root.np?.shownTab || ""

    readonly property bool showMixQueue: root.fullPageStyle && !Boolean(root.np?.reliefStyle) && root.mixActive && root.tab === "queue"
    readonly property bool showMixLyrics: root.fullPageStyle && !Boolean(root.np?.reliefStyle) && root.mixActive && MusicStore.mixLyricsPage && root.tab === "lyrics"

    // Latch tracks so the title/cover never flashes on the transition end frame
    readonly property real progress: !inTransition ? 1 : MusicMix.playback.transitionProgress
    property var latchedFrom: null
    property var latchedTo: null
    property string preset: ""
    property int bars: 0
    readonly property string presetName: {
        if (!root.preset) return "";
        const macro = MusicMix.backend.catalog?.macros?.[root.preset];
        return Translation.tr(macro?.display_name || macro?.name
            || root.preset.replace(/_/g, " ").replace(/\b\w/g, c => c.toUpperCase()));
    }

    function syncPreset(): void {
        if (!inTransition) return;
        preset = MusicMix.playback.activeTransitionPreset;
        const tr = MusicMix.shownTransition(MusicMix.playback.activePlaylistId,
                                          latchedFrom?.videoId || "", latchedTo?.videoId || "");
        const macro = MusicMix.backend.catalog?.macros?.[preset];
        bars = Math.max(0, Number(tr?.bars ?? macro?.bars ?? 0));
    }

    function _findTrack(videoId: string): var {
        if (!videoId) return null;
        const q = MusicPlayer.queue;
        const n = q ? q.count : 0;
        for (let i = 0; i < n; i++) {
            const row = q.get(i);
            if (row && String(row.videoId || "") === videoId) {
                return {
                    videoId: String(row.videoId || ""),
                    title: String(row.title || ""),
                    artistsText: String(row.artistsText || ""),
                    coverUrl: String(row.coverUrl || row.thumbnail || ""),
                    thumbnail: String(row.thumbnail || ""),
                    duration: Number(row.durationMs || 0) > 0 ? Number(row.durationMs) / 1000 : Number(row.duration || 0),
                    bpm: Number(row.bpm || 0),
                    camelot: String(row.camelot || "")
                };
            }
        }
        return null;
    }

    function _syncLatched(): void {
        if (!root.inTransition) return;
        const f = root._findTrack(MusicMix.playback.activeFromId) || MusicPlayer.current;
        const t = root._findTrack(MusicMix.playback.activeToId) || root.np?.nextTrack;
        root.latchedFrom = f || null;
        root.latchedTo = t || null;
        root.syncPreset();
    }

    onInTransitionChanged: {
        root._syncLatched();
    }
    onMixActiveChanged: if (!root.mixActive) MusicMix.playback.npDeskOpen = false
    Component.onCompleted: root._syncLatched()

    Connections {
        target: MusicMix.playback
        function onActiveTransitionPresetChanged() { root.syncPreset(); }
        function onActiveFromIdChanged() { root._syncLatched(); }
        function onActiveToIdChanged() { root._syncLatched(); }
    }

    // The engine accepts Mix now only while deck A is playing solo. A different
    // preset for an active pair needs a cue before the outgoing transition.
    function mixNow(presetId: string): void {
        const live = MusicMix.playback;
        const selection = presetId === "auto" ? "" : presetId;
        if (!live.inTransition) {
            live.triggerMixNow(selection);
            return;
        }
        const id = live.activeFromId;
        const start = live.nextMixStartMs >= 0 ? live.nextMixStartMs
            : MusicPlayer.positionMs - live.transitionProgress * live.nextMixDurationMs;
        live.seekPlayback(Math.max(0, start - 1500), result => {
            if (result?.ok && live.active && MusicPlayer.current?.videoId === id && !result.data?.promoted)
                live.triggerMixNow(selection);
        });
    }

    function _pickTab(t: string): void {
        MusicStore.nowPlayingTab = t;
    }

    QtObject {
        id: solo
        readonly property var overlay: root
        readonly property var np: root.np
        readonly property var playback: MusicMix.playback
        readonly property bool terrain: false
        readonly property bool glass: false
        readonly property bool narrow: root.np?.deskCovers ?? false
        readonly property string preset: root.inTransition ? root.presetName : ""
        readonly property real bpm: {
            void MusicMix.analysis.analysisVersion;
            return Number(MusicMix.analysis.analysisOf(MusicPlayer.current?.videoId || "")?.bpm || 0);
        }
        readonly property color pc: MusicStyle.colPrimaryContainer
        readonly property color tc: MusicStyle.colTertiaryContainer
        readonly property color accent: MusicStyle.colPrimary
        readonly property color accentInk: MusicStyle.colOnPrimary
        readonly property color textColor: MusicStyle.colOnSurface
        readonly property color tone: MusicStyle.colSecondaryContainer
        readonly property color toneInk: MusicStyle.colOnSecondaryContainer
        readonly property color deskSurface: MusicStyle.colFieldOnSheet
        function toggleDesk(): void { MusicMix.playback.npDeskOpen = !MusicMix.playback.npDeskOpen; }
    }
    // Narrow-window scrim behind the overlaid live desk (matches the queue sheet overlay).
    Rectangle {
        anchors.fill: parent
        visible: solo.narrow && soloDesk.overlayReveal > 0
        opacity: soloDesk.overlayReveal * (root.np ? root.np.contentProgress : 1)
        color: MusicStyle.colScrim
        MouseArea {
            anchors.fill: parent
            enabled: solo.narrow && soloDesk.open
            onClicked: MusicMix.playback.npDeskOpen = false
        }
    }

    Loader {
        id: soloDesk
        readonly property bool open: root.mixActive && MusicMix.playback.npDeskOpen && !root.showMixQueue && !root.showMixLyrics
        readonly property real pad: MusicStyle.windowPadding
        // Wide mode shares MusicNowPlaying.deskReveal so the stage and desk move in exact lockstep
        // (including when cross-sliding with the Queue/Lyrics/Related panel). Narrow mode animates
        // its own overlay reveal with enter/exit motion.
        property real overlayReveal: (solo.narrow && open) ? 1 : 0
        Behavior on overlayReveal {
            enabled: MusicStyle.animate && solo.narrow && Boolean(root.np?.open && root.np?.progress >= 1)
            NumberAnimation {
                duration: soloDesk.open ? MusicStyle.motionEnter.duration : MusicStyle.motionExit.duration
                easing.type: soloDesk.open ? MusicStyle.motionEnter.type : MusicStyle.motionExit.type
                easing.bezierCurve: soloDesk.open ? MusicStyle.motionEnter.bezierCurve : MusicStyle.motionExit.bezierCurve
            }
        }
        readonly property real reveal: solo.narrow ? overlayReveal : (root.np ? root.np.deskReveal : (open ? 1 : 0))
        active: (open || reveal > 0) && Boolean(!root.np || root.np.open || root.np.progress > 0 || root.np.contentProgress > 0)
        visible: reveal > 0
        enabled: open
        opacity: Math.min(1, reveal * 1.25) * (root.np ? root.np.contentProgress : 1)
        sourceComponent: NowPlayingMixDeskPanel { stage: solo }
        width: solo.narrow ? Math.max(0, root.width - pad * 2) : (root.np?.deskWidth ?? 372)
        x: root.width - (width + pad) * reveal
        y: pad
        height: Math.max(0, root.height - pad * 2)
    }

    // Between queue and lyrics both pages are half transparent: same colour behind them.
    Rectangle {
        anchors.fill: parent
        visible: queueLoader.opacity > 0.01 && lyricsLoader.opacity > 0.01
        color: MusicStyle.colPrimaryContainer
    }

    // 2. Full-page Queue (MixFila)
    Loader {
        id: queueLoader
        anchors.fill: parent
        active: root.showMixQueue || opacity > 0.01
        opacity: root.showMixQueue ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic }
        }
        sourceComponent: NowPlayingMixQueue {
            np: root.np
            onTabPicked: tab => root._pickTab(tab)
        }
    }

    // 3. Full-page Lyrics (MixLetra)
    Loader {
        id: lyricsLoader
        anchors.fill: parent
        active: root.showMixLyrics || opacity > 0.01
        opacity: root.showMixLyrics ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity {
            enabled: MusicStyle.animate
            NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: Easing.OutCubic }
        }
        sourceComponent: NowPlayingMixLyrics {
            np: root.np
            onTabPicked: tab => root._pickTab(tab)
        }
    }
}
