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
    readonly property real prerollSec: Number(status.prerollSec ?? 0)
    readonly property real transitionSec: Number(status.transitionSec ?? 0)
    readonly property real postrollSec: Number(status.postrollSec ?? 0)

    // Only one decode/update may be in flight. Keep the latest drag sample.
    property bool updating: false
    property var queued: null
    readonly property Timer flush: Timer {
        interval: 33
        onTriggered: root.sendUpdate()
    }

    // Coalesce preview playhead drags cleanly without queueing stale seeks.
    property bool seeking: false
    property var queuedSeek: null
    readonly property Timer seekFlush: Timer {
        interval: 33
        onTriggered: root.sendSeek()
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

    function seek(timelineT: real, immediate: bool): void {
        if (!root.playing) return;
        const t = Number(timelineT);
        root.queuedSeek = t;
        root.status = Object.assign({}, root.status, { timelineT: t });
        if (immediate) {
            root.seekFlush.stop();
            if (!root.seeking) root.sendSeek();
        } else if (!root.seekFlush.running && !root.seeking) {
            root.seekFlush.start();
        }
    }

    function sendSeek(): void {
        if (!root.playing || root.seeking || root.queuedSeek === null) return;
        const ticket = root.revision;
        root.seeking = true;
        const targetT = Number(root.queuedSeek);
        root.queuedSeek = null;
        root.backend.request({ op: "seekPreview", timelineT: targetT }, res => {
            if (ticket !== root.revision) return;
            root.seeking = false;
            if (res?.ok && res.data && typeof res.data.timelineT === "number") {
                root.status = Object.assign({}, root.status, res.data);
            }
            if (root.queuedSeek !== null) root.seekFlush.start();
        });
    }

    function reset(): void {
        ++root.revision;
        root.flush.stop();
        root.seekFlush.stop();
        root.queued = null;
        root.queuedSeek = null;
        root.seeking = root.updating = root.busy = root.playing = false;
        root.status = {};
    }

    function stop(): void {
        const pending = root.busy || root.playing;
        root.reset();
        if (pending) root.backend.request({ op: "stopPreview" }, null);
    }
}
