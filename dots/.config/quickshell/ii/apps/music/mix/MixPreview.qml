pragma ComponentBehavior: Bound
import QtQml

QtObject {
    id: root
    required property var backend

    property bool playing: false
    property bool busy: false
    property int revision: 0
    property var status: ({})
    readonly property string phase: status.phase || "preroll"
    readonly property real timeline: Number(status.timelineT ?? status.transitionProgress ?? 0)

    // Only one decode/update may be in flight. Keep the latest drag sample.
    property bool updating: false
    property var queued: null
    readonly property Timer flush: Timer {
        interval: 33
        onTriggered: root.sendUpdate()
    }

    function start(fromTrack, toTrack, transition, cb): void {
        if (!fromTrack?.videoId || !toTrack?.videoId || root.busy) return;
        const ticket = ++root.revision;
        root.busy = true;
        root.backend.request({
            op: "startPreview",
            fromVideoId: String(fromTrack.videoId), toVideoId: String(toTrack.videoId),
            fromLocal: fromTrack.localPath || "", toLocal: toTrack.localPath || "",
            transition: transition
        }, res => {
            if (ticket !== root.revision) return;
            root.busy = false;
            root.playing = res.ok;
            if (!res.ok) root.queued = null;
            else if (root.queued) root.flush.start();
            if (cb) cb(res);
        });
    }

    function update(transition): void {
        if (!root.playing && !root.busy) return;
        root.queued = transition;
        if (root.playing && !root.flush.running && !root.updating) root.flush.start();
    }

    function sendUpdate(): void {
        if (!root.playing || root.updating || !root.queued) return;
        const ticket = root.revision;
        root.updating = true;
        const transition = root.queued;
        root.queued = null;
        root.backend.request({ op: "updatePreview", transition }, res => {
            if (ticket !== root.revision) return;
            root.updating = false;
            if (root.queued) root.flush.start();
        });
    }

    function reset(): void {
        ++root.revision;
        root.flush.stop();
        root.queued = null;
        root.updating = root.busy = root.playing = false;
        root.status = {};
    }

    function stop(): void {
        const pending = root.busy || root.playing;
        root.reset();
        if (pending) root.backend.request({ op: "stopPreview" }, null);
    }
}
