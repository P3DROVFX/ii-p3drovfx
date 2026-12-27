pragma ComponentBehavior: Bound
import QtQuick
import qs.music

// Coordinates the Mix full-page Now Playing surfaces inside MusicNowPlaying:
// - NowPlayingMixStage sweeps in from the right edge during any live transition (EVERY npStyle)
//   and crossfades out cleanly when the transition finishes (already showing the new song).
// - NowPlayingMixQueue / NowPlayingMixLyrics replace Queue/Lyrics tabs when npFullPage && Mix active.
Item {
    id: root

    required property var np
    readonly property bool inTransition: MusicMix.playback.inTransition
    readonly property bool mixActive: MusicMix.playback.active
    readonly property bool fullPageStyle: MusicStore.npFullPage
    readonly property string tab: root.np?.shownTab || MusicStore.nowPlayingTab || ""

    readonly property bool showMixQueue: root.fullPageStyle && root.mixActive && root.tab === "queue"
    readonly property bool showMixLyrics: root.fullPageStyle && root.mixActive && root.tab === "lyrics"
    readonly property bool showMixStage: root.inTransition && !root.showMixQueue && !root.showMixLyrics
    readonly property bool stageCovering: root.showMixStage || stageHost.exiting
    readonly property bool active: root.showMixStage || root.showMixQueue || root.showMixLyrics || stageHost.exiting

    // Latch tracks so the title/cover never flashes on the transition end frame
    property var latchedFrom: null
    property var latchedTo: null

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
        if (f) root.latchedFrom = f;
        if (t) root.latchedTo = t;
    }

    onInTransitionChanged: {
        root._syncLatched();
        if (root.showMixStage) {
            stageHost.startEnter();
        } else if (stageHost.shown) {
            stageHost.startExit();
        }
    }
    onShowMixStageChanged: {
        if (root.showMixStage) {
            stageHost.startEnter();
        } else if (stageHost.shown) {
            stageHost.startExit();
        }
    }
    Component.onCompleted: {
        root._syncLatched();
        if (root.showMixStage) {
            stageHost.shown = true;
            stageHost.exiting = false;
            stageHost.sweepX = 0;
            stageHost.opacity = 1;
        }
    }

    Connections {
        target: MusicMix.playback
        function onActiveFromIdChanged() { root._syncLatched(); }
        function onActiveToIdChanged() { root._syncLatched(); }
    }

    function _pickTab(t: string): void {
        MusicStore.nowPlayingTab = t;
    }

    // 1. Live split stage: fades in place (no straight edge!) while the wavy seam sweeps from the right
    Item {
        id: stageHost
        anchors.fill: parent
        property bool shown: false
        property bool exiting: false
        property real sweepX: 0
        visible: stageHost.shown || stageHost.exiting

        // A full page (queue, lyrics) fades over the stage; the stage itself waits whole below it,
        // so the regular Now Playing never shows through halfway.
        readonly property bool covered: queueLoader.opacity > 0.5 || lyricsLoader.opacity > 0.5
        Timer {
            id: coverTimer
            interval: MusicStyle.motionFast.duration + 60
            onTriggered: { stageHost.exiting = false; stageHost.shown = false; }
        }

        function startEnter(): void {
            if (stageHost.shown && !stageHost.exiting) return;
            const whole = stageHost.covered || coverTimer.running;
            coverTimer.stop();
            exitAnim.stop();
            stageHost.exiting = false;
            stageHost.sweepX = 0;
            stageHost.shown = true;
            if (MusicStyle.animate && !whole) {
                stageHost.opacity = 0;
                enterAnim.restart();
            } else {
                stageHost.opacity = 1;
            }
        }

        function startExit(): void {
            enterAnim.stop();
            stageHost.sweepX = 0;
            if (!stageHost.shown || stageHost.exiting) return;
            if (MusicStyle.animate && (root.showMixQueue || root.showMixLyrics)) {
                stageHost.opacity = 1;
                stageHost.exiting = true;
                coverTimer.restart();
                return;
            }
            if (MusicStyle.animate) {
                stageHost.exiting = true;
                exitAnim.restart();
            } else {
                stageHost.shown = false;
                stageHost.exiting = false;
                stageHost.opacity = 0;
            }
        }

        NumberAnimation {
            id: enterAnim
            target: stageHost
            property: "opacity"
            from: 0
            to: 1
            duration: Math.max(220, MusicStyle.motionEnter.duration)
            easing.type: Easing.OutCubic
        }

        NumberAnimation {
            id: exitAnim
            target: stageHost
            property: "opacity"
            from: 1
            to: 0
            duration: Math.max(220, MusicStyle.motionExit.duration)
            easing.type: Easing.InOutCubic
            onFinished: {
                stageHost.exiting = false;
                stageHost.shown = false;
                stageHost.opacity = 1;
            }
        }

        Loader {
            id: stageLoader
            anchors.fill: parent
            active: stageHost.shown || stageHost.exiting
            sourceComponent: NowPlayingMixStage {
                np: root.np
                fromTrack: root.latchedFrom || MusicPlayer.current
                toTrack: root.latchedTo || root.np?.nextTrack
                mixProgress: stageHost.exiting && !root.inTransition ? 1.0 : MusicMix.playback.transitionProgress
                onTabPicked: tab => root._pickTab(tab)
            }
        }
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
