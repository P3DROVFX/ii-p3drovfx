pragma ComponentBehavior: Bound

import QtQuick
import QtMultimedia
import qs.modules.common

Item {
    id: root

    // Read/write contract properties
    property string source: ""
    property bool paused: false
    property real volume: 100
    property real volumeMax: 100
    property bool muted: false
    property real speed: 1.0
    property bool loopFile: false
    property real audioDelay: 0
    property real subtitleDelay: 0
    property real subtitleScale: 1.0
    property real subtitlePosition: 100
    property string subtitleFont: ""
    property color subtitleColor: Appearance.colors.colOnSurface
    property real subtitleOutline: 0
    property color subtitleBackground: "transparent"
    property bool subtitleKeepAss: true
    property bool subtitlesVisible: true
    property string aspect: ""
    property string fillMode: "fit"
    property int rotation90: 0
    property real zoom: 0
    property real panX: 0
    property real panY: 0
    property real brightness: 0
    property real contrast: 0
    property real saturation: 0
    property real gamma: 0
    property bool deinterlace: false
    property string hwdec: "auto"
    property string quality: "balanced"
    property bool normalize: false
    property string audioDevice: "auto"
    property string preferredAudioLanguage: ""
    property string preferredSubtitleLanguage: ""
    property bool autoLoadSubtitles: false
    property real startAt: 0
    property int positionInterval: 100

    // Read-only contract properties
    readonly property string backendName: "QtMultimedia"
    readonly property string backendVersion: "Qt6"
    readonly property bool ready: true
    readonly property bool failed: false
    readonly property string status: {
        if (!root.source)
            return "idle";
        switch (player.mediaStatus) {
        case MediaPlayer.NoMedia:
            return "idle";
        case MediaPlayer.LoadingMedia:
            return "loading";
        case MediaPlayer.BufferingMedia:
            return "buffering";
        case MediaPlayer.EndOfMedia:
            return "ended";
        case MediaPlayer.InvalidMedia:
            return "error";
        case MediaPlayer.LoadedMedia:
        case MediaPlayer.BufferedMedia:
            return "ready";
        default:
            return "idle";
        }
    }
    readonly property string errorString: player.error === MediaPlayer.NoError ? "" : player.errorString
    readonly property bool playing: player.playbackState === MediaPlayer.PlayingState
    property real position: 0
    readonly property real duration: player.duration > 0 ? player.duration / 1000.0 : 0
    readonly property real buffered: root.duration * player.bufferProgress
    readonly property bool seekable: player.seekable
    readonly property string title: {
        const t = player.metaData.value(MediaMetaData.Title);
        if (t !== undefined && t !== null && String(t).length > 0)
            return String(t);
        if (!root.source)
            return "";
        // A plain path is already decoded, and may hold "?" or "%" as they are.
        if (root.source.indexOf("://") < 0)
            return root.source.slice(root.source.lastIndexOf("/") + 1);
        const name = root.source.split("?")[0].split("/").pop();
        try {
            return decodeURIComponent(name);
        } catch (e) {
            return name;
        }
    }
    readonly property int videoWidth: {
        const w = videoOutput.sourceRect.width;
        const h = videoOutput.sourceRect.height;
        const swapped = (Math.abs(root.rotation90) % 180) === 90;
        return Math.round(swapped ? h : w);
    }
    readonly property int videoHeight: {
        const w = videoOutput.sourceRect.width;
        const h = videoOutput.sourceRect.height;
        const swapped = (Math.abs(root.rotation90) % 180) === 90;
        return Math.round(swapped ? w : h);
    }
    readonly property var audioTracks: root._mapTracks(player.audioTracks, player.activeAudioTrack)
    readonly property var subtitleTracks: root._mapTracks(player.subtitleTracks, player.activeSubtitleTrack)
    readonly property var videoTracks: root._mapTracks(player.videoTracks, player.activeVideoTrack)
    readonly property int audioTrack: player.activeAudioTrack >= 0 ? player.activeAudioTrack + 1 : 0
    readonly property int subtitleTrack: (root.subtitlesVisible && player.activeSubtitleTrack >= 0) ? player.activeSubtitleTrack + 1 : 0
    readonly property var chapters: []
    readonly property int chapter: -1
    property var audioDevices: []
    property real loopA: -1
    property real loopB: -1
    readonly property string hwdecCurrent: ""
    readonly property var metadata: root._readMetadata()
    readonly property var caps: ({
        tracks: true,
        chapters: false,
        subtitleStyle: false,
        externalSubtitles: false,
        abLoop: true,
        frameStep: false,
        picture: false,
        zoom: false,
        deinterlace: false,
        audioDevices: true,
        audioDelay: false,
        normalize: false,
        boost: false,
        stats: false,
        hwdec: false,
        network: true
    })

    // Contract signals
    signal loaded()
    signal ended()
    signal errorOccurred(string message)
    signal seeked()

    // Internal state
    property real _pendingStartAt: 0
    property real _lastPositionEmitMs: 0
    property int _lastSubtitleIndex: -1
    property var _mediaDevices: null

    function _toUrl(src) {
        if (!src)
            return "";
        if (src.indexOf("://") !== -1)
            return src;
        return "file://" + src.split("/").map(encodeURIComponent).join("/");
    }

    function _mapTracks(list, activeIdx) {
        const out = [];
        if (!list)
            return out;
        for (let i = 0; i < list.length; i++) {
            const md = list[i];
            const lang = md ? String(md.value(MediaMetaData.Language) ?? "") : "";
            const title = md ? String(md.value(MediaMetaData.Title) ?? "") : "";
            const codec = md ? String(md.value(MediaMetaData.AudioCodec) ?? md.value(MediaMetaData.VideoCodec) ?? "") : "";
            out.push({
                id: i + 1,
                title: title,
                lang: lang,
                codec: codec,
                channels: 0,
                external: false,
                isDefault: i === 0,
                forced: false,
                selected: i === activeIdx
            });
        }
        return out;
    }

    function _readMetadata() {
        const map = {};
        const md = player.metaData;
        if (!md)
            return map;
        const keys = md.keys();
        for (let i = 0; i < keys.length; i++) {
            const k = keys[i];
            const label = md.metaDataKeyToString(k);
            const v = md.value(k);
            if (v !== undefined && v !== null && String(v).length > 0)
                map[label] = String(v);
        }
        return map;
    }

    function _syncVolume() {
        const clamped = Math.max(0, Math.min(100, root.volume));
        audioOutput.muted = root.muted;
        audioOutput.volume = root.muted ? 0 : Math.pow(clamped / 100.0, 2.0);
    }

    function _applyAudioDevice() {
        if (root.audioDevice === "auto" || !root.audioDevice || !root._mediaDevices) {
            if (root._mediaDevices)
                audioOutput.device = root._mediaDevices.defaultAudioOutput;
            return;
        }
        const outputs = root._mediaDevices.audioOutputs;
        for (let i = 0; i < outputs.length; i++) {
            if (outputs[i].id === root.audioDevice || outputs[i].description === root.audioDevice) {
                audioOutput.device = outputs[i];
                return;
            }
        }
    }

    onVolumeChanged: root._syncVolume()
    onMutedChanged: root._syncVolume()
    onSpeedChanged: player.playbackRate = Math.max(0.1, Math.min(8.0, root.speed))
    onLoopFileChanged: player.loops = root.loopFile ? MediaPlayer.Infinite : 1
    onAudioDeviceChanged: root._applyAudioDevice()
    onSubtitlesVisibleChanged: {
        if (!root.subtitlesVisible) {
            if (player.activeSubtitleTrack >= 0)
                root._lastSubtitleIndex = player.activeSubtitleTrack;
            player.activeSubtitleTrack = -1;
        } else if (player.activeSubtitleTrack < 0 && root._lastSubtitleIndex >= 0 && root._lastSubtitleIndex < player.subtitleTracks.length) {
            player.activeSubtitleTrack = root._lastSubtitleIndex;
        }
    }
    onPausedChanged: {
        if (!root.source)
            return;
        if (root.paused)
            player.pause();
        else
            player.play();
    }
    onSourceChanged: {
        root._pendingStartAt = root.startAt > 0 ? root.startAt : 0;
        root.position = 0;
        root.loopA = -1;
        root.loopB = -1;
        root._lastSubtitleIndex = -1;
        player.source = root._toUrl(root.source);
        if (root.source && !root.paused)
            player.play();
    }

    // Contract methods
    function play(): void {
        root.paused = false;
        if (root.source)
            player.play();
    }

    function pause(): void {
        root.paused = true;
        player.pause();
    }

    function togglePause(): void {
        if (root.playing)
            root.pause();
        else
            root.play();
    }

    function stop(): void {
        root.paused = true;
        player.stop();
        root.position = 0;
    }

    function seek(s: real): void {
        if (!root.source)
            return;
        const maxMs = player.duration > 0 ? player.duration : Math.max(0, s * 1000);
        const targetMs = Math.round(Math.max(0, Math.min(maxMs, s * 1000)));
        player.position = targetMs;
        root.position = targetMs / 1000.0;
        root.seeked();
    }

    function seekKeyframe(s: real): void {
        root.seek(s);
    }

    function seekRelative(ds: real): void {
        root.seek((player.position / 1000.0) + ds);
    }

    function frameStep(): void {}
    function frameBackStep(): void {}

    function selectAudioTrack(id: int): void {
        player.activeAudioTrack = (id > 0 && id <= player.audioTracks.length) ? id - 1 : -1;
    }

    function selectSubtitleTrack(id: int): void {
        if (id > 0 && id <= player.subtitleTracks.length) {
            root._lastSubtitleIndex = id - 1;
            root.subtitlesVisible = true;
            player.activeSubtitleTrack = id - 1;
        } else {
            player.activeSubtitleTrack = -1;
            root.subtitlesVisible = false;
        }
    }

    function loadSubtitle(path: string): void {}
    function loadAudio(path: string): void {}
    function selectChapter(i: int): void {}

    function setABLoop(a: real, b: real): void {
        if (a >= 0 && b > a) {
            root.loopA = a;
            root.loopB = b;
        }
    }

    function clearABLoop(): void {
        root.loopA = -1;
        root.loopB = -1;
    }

    function resetPicture(): void {
        root.brightness = 0;
        root.contrast = 0;
        root.saturation = 0;
        root.gamma = 0;
    }

    function refreshAudioDevices(): void {
        if (!root._mediaDevices) {
            const obj = mediaDevicesComponent.createObject(root);
            if (!obj)
                return;
            root._mediaDevices = obj;
        }
        const out = [{ name: "auto", description: "Default" }];
        const outputs = root._mediaDevices.audioOutputs;
        for (let i = 0; i < outputs.length; i++) {
            out.push({
                name: String(outputs[i].id),
                description: String(outputs[i].description)
            });
        }
        root.audioDevices = out;
    }

    function mediaInfo() {
        const info = {
            backend: root.backendName,
            width: root.videoWidth,
            height: root.videoHeight,
            duration: root.duration
        };
        const vCodec = player.metaData.value(MediaMetaData.VideoCodec);
        if (vCodec !== undefined && vCodec !== null && String(vCodec).length > 0)
            info.videoCodec = String(vCodec);
        const aCodec = player.metaData.value(MediaMetaData.AudioCodec);
        if (aCodec !== undefined && aCodec !== null && String(aCodec).length > 0)
            info.audioCodec = String(aCodec);
        const vBitRate = player.metaData.value(MediaMetaData.VideoBitRate);
        if (vBitRate !== undefined && vBitRate !== null)
            info.videoBitRate = Number(vBitRate);
        const aBitRate = player.metaData.value(MediaMetaData.AudioBitRate);
        if (aBitRate !== undefined && aBitRate !== null)
            info.audioBitRate = Number(aBitRate);
        const fps = player.metaData.value(MediaMetaData.VideoFrameRate);
        if (fps !== undefined && fps !== null)
            info.fps = Number(fps);
        return info;
    }

    Component {
        id: mediaDevicesComponent
        MediaDevices {}
    }

    Rectangle {
        anchors.fill: parent
        color: Appearance.m3colors.m3scrim
    }

    VideoOutput {
        id: videoOutput
        anchors.fill: parent
        fillMode: {
            if (root.fillMode === "fill")
                return VideoOutput.PreserveAspectCrop;
            if (root.fillMode === "stretch")
                return VideoOutput.Stretch;
            return VideoOutput.PreserveAspectFit;
        }
        orientation: ((root.rotation90 % 360) + 360) % 360
    }

    AudioOutput {
        id: audioOutput
    }

    MediaPlayer {
        id: player
        audioOutput: audioOutput
        videoOutput: videoOutput
        playbackRate: Math.max(0.1, Math.min(8.0, root.speed))
        loops: root.loopFile ? MediaPlayer.Infinite : 1

        onPositionChanged: pos => {
            const sec = pos / 1000.0;
            if (root.loopA >= 0 && root.loopB > root.loopA && sec >= root.loopB) {
                root.seek(root.loopA);
                return;
            }
            if (root.positionInterval <= 0)
                return;
            const now = Date.now();
            if (now - root._lastPositionEmitMs >= root.positionInterval || sec === 0 || (root.duration > 0 && sec >= root.duration)) {
                root._lastPositionEmitMs = now;
                root.position = sec;
            }
        }

        onMediaStatusChanged: {
            if (player.mediaStatus === MediaPlayer.LoadedMedia || player.mediaStatus === MediaPlayer.BufferedMedia) {
                if (root._pendingStartAt > 0 && player.seekable) {
                    const target = root._pendingStartAt;
                    root._pendingStartAt = 0;
                    root.seek(target);
                }
                if (root.source && !root.paused && player.playbackState !== MediaPlayer.PlayingState)
                    player.play();
                root.loaded();
            } else if (player.mediaStatus === MediaPlayer.EndOfMedia) {
                root.ended();
            }
        }

        onErrorOccurred: (error, errorString) => {
            if (error !== MediaPlayer.NoError)
                root.errorOccurred(errorString);
        }
    }

    Component.onCompleted: {
        root._syncVolume();
        if (root.source) {
            root._pendingStartAt = root.startAt > 0 ? root.startAt : 0;
            player.source = root._toUrl(root.source);
            if (!root.paused)
                player.play();
        }
    }
}
