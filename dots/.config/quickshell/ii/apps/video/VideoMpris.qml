pragma ComponentBehavior: Bound

import QtQuick
import MpvPlayer
import qs.services
import "logic/VideoUtils.js" as Utils

Item {
    id: root

    property var engine: null

    signal raise()
    signal quit()

    readonly property bool isPlaying: Boolean(root.engine && root.engine.playing)
    readonly property bool privateMode: Boolean(VideoStore.opt("privateMode"))
    readonly property bool mprisEnabled: Boolean(VideoStore.opt("mpris"))
    readonly property bool inhibitEnabled: Boolean(VideoStore.opt("inhibitIdle")) && root.isPlaying
    readonly property string statusText: {
        if (!VideoStore.current || !root.engine)
            return "Stopped";
        if (root.engine.playing)
            return "Playing";
        if (root.engine.paused)
            return "Paused";
        return "Stopped";
    }
    readonly property string currentArtUrl: {
        if (root.privateMode || !VideoStore.current || !VideoStore.current.path)
            return "";
        const tp = VideoLibrary.thumb(String(VideoStore.current.path));
        if (!tp)
            return "";
        return Utils.isUrl(tp) ? tp : Utils.encodeFileUrl(tp);
    }

    visible: false
    width: 0
    height: 0

    Connections {
        target: root.engine
        function onSeeked() {
            if (root.engine)
                mpris.emitSeeked(Number(root.engine.position || 0));
        }
    }

    MprisPlayer {
        id: mpris
        enabled: root.mprisEnabled
        identity: "ii Video"
        desktopEntry: "ii-video"
        playbackStatus: root.statusText
        engine: root.engine
        canGoNext: VideoQueue.canNext
        canGoPrevious: VideoQueue.canPrevious
        canSeek: Boolean(root.engine && root.engine.seekable)
        length: root.engine ? Number(root.engine.duration || 0) : 0
        volume: root.engine ? Number(root.engine.volume || 0) / 100.0 : 0
        rate: root.engine ? Number(root.engine.speed || 1.0) : 1.0
        loopStatus: VideoStore.opt("loopFile") ? "Track" : (VideoStore.opt("loopQueue") ? "Playlist" : "None")
        shuffle: Boolean(VideoStore.opt("shuffle"))
        title: root.privateMode ? Translation.tr("Private video") : (VideoStore.current ? String(VideoStore.current.title || "") : "")
        url: (!root.privateMode && VideoStore.current) ? VideoStore.publicUrl(String(VideoStore.current.path || "")) : ""
        artUrl: root.currentArtUrl

        onRaiseRequested: root.raise()
        onQuitRequested: root.quit()
        onPlayRequested: if (root.engine) root.engine.play()
        onPauseRequested: if (root.engine) root.engine.pause()
        onPlayPauseRequested: if (root.engine) root.engine.togglePause()
        onStopRequested: VideoStore.closePlayer()
        onNextRequested: {
            const idx = VideoQueue.next();
            if (idx >= 0)
                VideoStore.switchToQueueItem(idx);
        }
        onPreviousRequested: {
            const idx = VideoQueue.previous();
            if (idx >= 0)
                VideoStore.switchToQueueItem(idx);
        }
        onSeekRequested: offset => {
            if (root.engine)
                root.engine.seekRelative(offset);
        }
        onSetPositionRequested: pos => {
            if (root.engine)
                root.engine.seek(pos);
        }
        onVolumeRequested: vol => {
            const pct = Math.max(0, Math.min(100, Math.round(vol * 100)));
            VideoStore.set("volume", pct);
            if (root.engine)
                root.engine.volume = pct;
        }
        onRateRequested: rate => {
            const clamped = Math.max(0.25, Math.min(4.0, Number(rate || 1.0)));
            VideoStore.set("speed", clamped);
            if (root.engine)
                root.engine.speed = clamped;
        }
        onLoopStatusRequested: status => {
            if (status === "Track") {
                VideoStore.set("loopFile", true);
                VideoStore.set("loopQueue", false);
            } else if (status === "Playlist") {
                VideoStore.set("loopFile", false);
                VideoStore.set("loopQueue", true);
            } else {
                VideoStore.set("loopFile", false);
                VideoStore.set("loopQueue", false);
            }
        }
        onShuffleRequested: shuffle => {
            VideoStore.set("shuffle", Boolean(shuffle));
        }
        onOpenUriRequested: uri => {
            if (uri)
                VideoStore.open([uri], { play: true });
        }
    }

    IdleGuard {
        id: idleGuard
        active: root.inhibitEnabled
        reason: "ii Video playback"
    }
}
