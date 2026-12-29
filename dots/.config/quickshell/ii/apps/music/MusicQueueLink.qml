pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.music
import "MusicMixLogic.js" as MixLogic

// The play queue (and remote mixer editor bridge) for the shell, which passes it on to
// the phone (ii tools). MPRIS has no room for it: MusicMpris only publishes this socket's
// path (`ii:queue`), and what goes through it stays between two processes of the same user.
// JSON lines, both ways:
//   in   {"op":"watch","before":n,"after":n}   rows wanted around the current one
//        {"op":"select","id":uid}              play that row
//        {"op":"mixOpen","fromId","toId","wantCatalog"}  load transition data for a pair
//        {"op":"mixAuto","fromId","toId"}      recompute Auto transition
//        {"op":"mixPreview","action":"start"|"update"|"stop"|"seek", ...}
//        {"op":"mixSave","fromId","toId","playlistId","draft"}
//        {"op":"mixBpm","deck":"A"|"B","id":uid,"bpm":n}
//        {"op":"mixClose"}                     stop remote preview
//   out  {"index","total","start","more","mix","rows":[...]}
//        {"mixEvent":"data"|"auto"|"preview"|"saved"|"bpm"|"error", ...}
Scope {
    id: root
    property bool open: false
    // A new name every time: a server going away removes the file by name, and must not take the
    // one its successor (a reload, the process in the tray) has just made.
    property string address: ""
    onOpenChanged: {
        const folder = Quickshell.env("XDG_RUNTIME_DIR") || "";
        root.address = root.open && folder
            ? `${folder}/ii-music-queue-${Quickshell.processId}-${Date.now().toString(36)}.sock` : "";
    }

    signal changed()
    // A new track moves the index, the rows and the window in turn: one message for all.
    readonly property string stamp: `${MusicPlayer.queueVersion} ${MusicPlayer.currentIndex} ${MusicPlayer.queueTotalCount} ${MusicPlayer.queueHasMore} ${MusicMix.enabled} ${MusicMix.playback.active} ${MusicMix.stateVersion}`
    onStampChanged: if (root.address) settle.restart()
    Timer { id: settle; interval: 60; onTriggered: root.changed() }

    readonly property int maxRows: 400
    property int mixReqSerial: 0

    // The player holds a window of a long queue; rows before and after it wait in plain arrays.
    function rowAt(i: int): var {
        const head = MusicPlayer.windowHead.length;
        if (i < head) return MusicPlayer.windowHead[i];
        if (i < head + MusicPlayer.queue.count) return MusicPlayer.queue.get(i - head);
        return MusicPlayer.windowTail[i - head - MusicPlayer.queue.count];
    }
    function total(): int {
        return MusicPlayer.windowHead.length + MusicPlayer.queue.count + MusicPlayer.windowTail.length;
    }
    function rowByUid(uid: string): var {
        if (!uid) return null;
        const n = root.total();
        for (let i = 0; i < n; i++) {
            const r = root.rowAt(i);
            if (r?.uid === uid) return r;
        }
        return null;
    }
    function plainTrack(row): var {
        if (!row) return null;
        const pick = k => { try { const v = row[k]; return v === undefined || v === null ? "" : v; } catch (_) { return ""; } };
        return {
            uid: String(pick("uid")),
            videoId: String(pick("videoId")),
            title: String(pick("title")),
            artistsText: String(pick("artistsText")),
            coverUrl: MusicStyle.thumb(String(pick("coverUrl") || pick("thumbnail")), 180),
            duration: Number(pick("duration") || 0),
            localPath: String(pick("localPath") || pick("path"))
        };
    }
    function activePlaylistId(): string {
        return String(MusicMix.playback.activePlaylistId || MusicPlayer.activePlaylistId || "queue");
    }
    function snapshot(before: int, after: int): var {
        const total = root.total();
        const index = MusicPlayer.currentIndex < 0 ? -1 : MusicPlayer.windowHead.length + MusicPlayer.currentIndex;
        const start = Math.max(0, index - before);
        const end = Math.min(total, Math.max(0, index) + after + 1, start + root.maxRows);
        const mixOn = Boolean(MusicMix.enabled && MusicMix.available);
        const pid = mixOn ? root.activePlaylistId() : "";
        const rows = [];
        for (let i = start; i < end; i++) {
            const row = root.rowAt(i);
            const entry = {
                id: String(row?.uid || ""),
                title: String(row?.title || ""),
                artist: String(row?.artistsText || ""),
                length: Math.round(Number(row?.durationMs || 0)),
                cover: MusicStyle.thumb(String(row?.coverUrl || ""), 180)
            };
            if (mixOn && i + 1 < end) {
                const nextRow = root.rowAt(i + 1);
                const fromVid = String(row?.videoId || "");
                const toVid = String(nextRow?.videoId || "");
                if (fromVid && toVid) {
                    const tr = MusicMix.shownTransition(pid, fromVid, toVid);
                    const disp = MixLogic.transitionDisplay(tr);
                    const seam = MixLogic.seamCurves(tr, MusicMix.backend.catalog);
                    entry.tr = {
                        style: String(disp?.style || disp?.preset || "auto"),
                        bars: Number(seam?.bars ?? 8),
                        kind: String(seam?.kind || "mix")
                    };
                }
            }
            rows.push(entry);
        }
        return {
            index: index,
            total: total,
            start: start,
            more: Boolean(MusicPlayer.queueHasMore),
            mix: mixOn,
            playlistId: pid,
            rows: rows
        };
    }

    // By uid: the queue may have moved since the list was drawn.
    function select(uid: string): void {
        if (!uid) return;
        const total = root.total();
        for (let i = 0; i < total; i++) {
            if (root.rowAt(i)?.uid !== uid) continue;
            const local = i - MusicPlayer.windowHead.length;
            if (local === MusicPlayer.currentIndex) {
                if (!MusicPlayer.isPlaying && !MusicPlayer.isLoading) MusicPlayer.togglePlay();
            } else if (local >= 0 && local < MusicPlayer.queue.count) MusicPlayer.selectTrack(local);
            else MusicPlayer.rewindowAndPlay(i);
            return;
        }
    }

    SocketServer {
        active: root.address !== ""
        path: root.address
        handler: Socket {
            id: client
            property int before: 0
            property int after: -1      // nothing asked yet
            property string sent: ""
            property bool mixSession: false

            function sendObj(obj): void {
                if (!client.connected) return;
                client.write(JSON.stringify(obj) + "\n");
                client.flush();
            }
            function push(): void {
                if (!client.connected || client.after < 0) return;
                const text = JSON.stringify(root.snapshot(client.before, client.after));
                if (text === client.sent) return;
                client.sent = text;
                client.write(text + "\n");
                client.flush();
            }
            function pushPreviewStatus(): void {
                if (!client.connected || !client.mixSession) return;
                client.sendObj({
                    mixEvent: "preview",
                    playing: Boolean(MusicMix.preview.playing),
                    busy: Boolean(MusicMix.preview.busy),
                    phase: String(MusicMix.preview.phase || "preroll"),
                    timeline: Number(MusicMix.preview.timeline || 0),
                    prerollSec: Number(MusicMix.preview.prerollSec || 0),
                    postrollSec: Number(MusicMix.preview.postrollSec || 0)
                });
            }
            function handleMix(msg): void {
                if (!MusicMix.enabled || !MusicMix.available) {
                    client.sendObj({ mixEvent: "error", code: "unavailable" });
                    return;
                }
                const op = String(msg.op || "");
                if (op === "mixClose") {
                    client.mixSession = false;
                    MusicMix.preview.stop();
                    return;
                }
                if (op === "mixOpen" || op === "mixAuto") {
                    const fromId = String(msg.fromId || "");
                    const toId = String(msg.toId || "");
                    const a = root.plainTrack(root.rowByUid(fromId));
                    const b = root.plainTrack(root.rowByUid(toId));
                    if (!a?.videoId || !b?.videoId) {
                        client.sendObj({ mixEvent: "error", code: "not_found" });
                        return;
                    }
                    const pid = root.activePlaylistId();
                    const existing = (op === "mixAuto") ? null : MusicMix.transitionFor(pid, a.videoId, b.videoId);
                    const ticket = ++root.mixReqSerial;
                    client.mixSession = true;
                    MusicMix.backend.request({
                        op: "getTransitionData",
                        fromVideoId: a.videoId,
                        toVideoId: b.videoId,
                        fromLocal: a.localPath || "",
                        toLocal: b.localPath || "",
                        transition: existing ? Object.assign({}, existing) : null,
                        points: 96
                    }, res => {
                        if (ticket !== root.mixReqSerial || !client.connected) return;
                        if (!res?.ok || !res.data?.transition) {
                            client.sendObj({ mixEvent: "error", code: String(res?.error || "load_failed") });
                            return;
                        }
                        if (op === "mixAuto") {
                            client.sendObj({
                                mixEvent: "auto",
                                fromId: fromId,
                                toId: toId,
                                draft: res.data.transition,
                                autoInfo: res.data.autoInfo || {}
                            });
                        } else {
                            const out = {
                                mixEvent: "data",
                                fromId: fromId,
                                toId: toId,
                                playlistId: pid,
                                fromTrack: a,
                                toTrack: b,
                                analysisA: res.data.analysisA || null,
                                analysisB: res.data.analysisB || null,
                                draft: res.data.transition,
                                autoInfo: res.data.autoInfo || {}
                            };
                            if (msg.wantCatalog && MusicMix.backend.catalog)
                                out.catalog = MusicMix.backend.catalog;
                            client.sendObj(out);
                        }
                    });
                    return;
                }
                if (op === "mixPreview") {
                    const act = String(msg.action || "");
                    if (act === "stop") {
                        MusicMix.preview.stop();
                        client.pushPreviewStatus();
                    } else if (act === "start") {
                        const a = root.plainTrack(root.rowByUid(String(msg.fromId || "")));
                        const b = root.plainTrack(root.rowByUid(String(msg.toId || "")));
                        if (!a?.videoId || !b?.videoId || !msg.draft) return;
                        if (!MusicMix.playback.active && MusicPlayer.isPlaying) MusicPlayer.pause();
                        MusicMix.playback.setVolume(MusicStore.volume);
                        MusicMix.playback.setMuted(MusicStore.muted);
                        client.mixSession = true;
                        MusicMix.preview.start(a, b, msg.draft, () => client.pushPreviewStatus());
                        client.pushPreviewStatus();
                    } else if (act === "update" && msg.draft) {
                        MusicMix.preview.update(msg.draft);
                    } else if (act === "seek") {
                        MusicMix.preview.seek(Number(msg.timeline || 0), Boolean(msg.immediate));
                    }
                    return;
                }
                if (op === "mixSave") {
                    const pid = String(msg.playlistId || root.activePlaylistId());
                    if (!msg.draft) {
                        client.sendObj({ mixEvent: "saved", ok: false, error: "bad_arg" });
                        return;
                    }
                    MusicMix.saveTransition(pid, msg.draft, res => {
                        if (!client.connected) return;
                        client.sendObj({ mixEvent: "saved", ok: Boolean(res?.ok), error: String(res?.error || "") });
                        if (res?.ok) {
                            MusicMix.preview.stop();
                            client.mixSession = false;
                        }
                    });
                    return;
                }
                if (op === "mixBpm") {
                    const deck = String(msg.deck || "A");
                    const row = root.plainTrack(root.rowByUid(String(msg.id || "")));
                    const bpm = Number(msg.bpm || 0);
                    if (!row?.videoId || bpm < 30 || bpm > 300) return;
                    MusicMix.analysis.overrideTrackBpm(row.videoId, row.localPath || "", bpm, res => {
                        if (!client.connected || !res?.ok || !res.data?.analysis) return;
                        client.sendObj({ mixEvent: "bpm", deck: deck, analysis: res.data.analysis });
                    });
                    return;
                }
            }

            onConnectedChanged: {
                if (!client.connected && client.mixSession) {
                    client.mixSession = false;
                    MusicMix.preview.stop();
                }
            }

            parser: SplitParser {
                onRead: line => {
                    let msg = null;
                    try { msg = JSON.parse(line); } catch (e) { return; }
                    const op = String(msg?.op || "");
                    if (op === "select") root.select(String(msg.id || ""));
                    else if (op === "watch") {
                        client.before = Math.max(0, Math.min(root.maxRows, Number(msg.before) || 0));
                        client.after = Math.max(0, Math.min(root.maxRows, Number(msg.after) || 0));
                        client.sent = "";
                        client.push();
                    } else if (op.startsWith("mix")) {
                        client.handleMix(msg);
                    }
                }
            }
            property Connections watcher: Connections {
                target: root
                function onChanged() { client.push(); }
            }
            property Connections previewWatcher: Connections {
                target: MusicMix.preview
                enabled: client.mixSession
                function onPlayingChanged() { client.pushPreviewStatus(); }
                function onBusyChanged() { client.pushPreviewStatus(); }
                function onStatusChanged() { client.pushPreviewStatus(); }
            }
        }
    }
}
