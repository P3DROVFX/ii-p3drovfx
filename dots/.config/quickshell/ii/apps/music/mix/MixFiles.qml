pragma ComponentBehavior: Bound
import QtQml
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
import qs.music

QtObject {
    id: root
    required property var backend
    required property var playlists

    property bool exportActive: false
    property real exportPercent: 0.0
    property string exportStage: ""
    property string exportError: ""
    property string lastExportPath: ""
    property string exportPlaylistId: ""
    property int jobId: 0
    property bool exportWatched: false   // The project sheet is open and already shows the result.
    readonly property bool choosingAudioFolder: audioExportPicker.running

    // The toast is one line: the file and its folder are enough to find it.
    function _shortPath(path): string {
        return String(path || "").split("/").slice(-2).join("/");
    }

    function receive(msg): void {
        if (!root.exportActive || msg.jobId !== root.jobId) return;
        root.exportPercent = Number(msg.percent || 0);
        root.exportStage = String(msg.stage || "");
    }

    // The last file made (or its error) was already seen.
    function forgetResult(): void {
        if (root.exportActive) return;
        root.exportStage = "";
        root.exportError = "";
        root.lastExportPath = "";
        root.exportPlaylistId = "";
    }

    // Give up on the folder window: it closes, and its answer no longer counts.
    function cancelFolderChoice(): void {
        root._pendingAudioPlaylistId = "";
        root._pendingAudioTracks = [];
        audioExportPicker.running = false;
    }

    function cancelExport(): void {
        if (!root.exportActive) return;
        const cancellingId = root.jobId;
        root.jobId = cancellingId + 1;
        root.backend.request({ op: "cancelExport", jobId: cancellingId }, null);
        root.exportActive = false;
        root.exportStage = "cancelled";
        root.exportError = "";
    }

    // ── Export / Import Mix JSON & Export Continuous DJ Set Audio (MP3/WAV) ──

    property string _pendingImportPlaylistId: ""
    property string _pendingExportPlaylistId: ""
    property string _pendingExportTitle: ""
    property string _pendingAudioPlaylistId: ""
    property string _pendingAudioTitle: ""
    property var _pendingAudioTracks: []
    property string _pendingAudioFormat: "mp3"

    readonly property Process _exportPicker: Process {
        id: exportPicker
        stdout: StdioCollector {
            onStreamFinished: {
                const picked = (text || "").trim().split("\n")[0].trim();
                const pid = root._pendingExportPlaylistId;
                const title = root._pendingExportTitle;
                root._pendingExportPlaylistId = "";
                if (!pid || !picked) return;
                root.backend.request({ op: "exportPlaylistMix", playlistId: pid, title: title, targetDir: picked }, res => {
                    if (res.ok && res.data?.path)
                        MusicStore.toast(Translation.tr("Project saved in %1").arg(root._shortPath(res.data.path)), "download_done", "success", "", null);
                    else
                        MusicStore.toast(Translation.tr("Could not save the project"), "error", "error", Translation.tr("Try again"), () => root.exportMix(pid, title));
                });
            }
        }
    }

    readonly property Process _audioExportPicker: Process {
        id: audioExportPicker
        stdout: StdioCollector {
            onStreamFinished: {
                const picked = (text || "").trim().split("\n")[0].trim();
                const pid = root._pendingAudioPlaylistId;
                const title = root._pendingAudioTitle;
                const tracks = root._pendingAudioTracks;
                const fmt = root._pendingAudioFormat;
                root._pendingAudioPlaylistId = "";
                root._pendingAudioTracks = [];
                if (!pid || !picked || !tracks.length) return;
                const st = root.playlists.stateOf(pid);
                root.exportPlaylistId = pid;
                root.exportActive = true;
                root.exportPercent = 2;
                root.exportStage = "preparing";
                root.exportError = "";
                root.lastExportPath = "";
                const myJobId = ++root.jobId;
                root.backend.request({
                    op: "exportAudioSet", jobId: myJobId,
                    playlistId: pid,
                    title: title,
                    tracks: tracks.map(t => ({
                        videoId: String(t?.videoId || ""),
                        title: String(t?.title || ""),
                        localPath: t?.localPath || t?.path || ""
                    })).filter(t => t.videoId.length > 0),
                    transitions: st.transitions || [],
                    targetDir: picked,
                    format: fmt
                }, res => {
                    if (myJobId !== root.jobId) return;
                    root.exportActive = false;
                    if (res.error === "cancelled") {
                        root.exportStage = "cancelled";
                        if (!root.exportWatched) MusicStore.toast(Translation.tr("Export cancelled"), "cancel", "info", "", null);
                        return;
                    }
                    if (res.ok && res.data?.path) {
                        root.exportStage = "done";
                        root.exportError = "";
                        root.lastExportPath = String(res.data.path);
                        if (!root.exportWatched) MusicStore.toast(Translation.tr("Set saved in %1").arg(root._shortPath(res.data.path)), "album", "success", "", null);
                    } else {
                        root.exportStage = "error";
                        root.exportError = String(res?.error || "");
                        if (!root.exportWatched) MusicStore.toast(Translation.tr("Could not export the set"), "error", "error", "", null);
                    }
                });
            }
        }
    }

    readonly property Process _importPicker: Process {
        id: importPicker
        stdout: StdioCollector {
            onStreamFinished: {
                const picked = (text || "").trim().split("\n")[0].trim();
                const pid = root._pendingImportPlaylistId;
                root._pendingImportPlaylistId = "";
                if (!pid || !picked) return;
                root.playlists.importFromPath(pid, picked);
            }
        }
    }

    function exportMix(playlistId: string, title: string): void {
        if (!playlistId || exportPicker.running) return;
        root._pendingExportPlaylistId = playlistId;
        root._pendingExportTitle = title || playlistId;
        exportPicker.command = [
            "python3", Directories.scriptPath + "/portal_pick.py",
            "--title", Translation.tr("Choose folder to export Mix JSON"),
            "--directory"
        ];
        exportPicker.running = true;
    }

    function exportAudioSet(playlistId: string, title: string, tracks, fmt: string): void {
        if (!playlistId || !Array.isArray(tracks) || tracks.length < 2 || root.exportActive || audioExportPicker.running) return;
        root._pendingAudioPlaylistId = playlistId;
        root._pendingAudioTitle = title || playlistId;
        root._pendingAudioTracks = tracks.slice();
        root._pendingAudioFormat = fmt || "mp3";
        audioExportPicker.command = [
            "python3", Directories.scriptPath + "/portal_pick.py",
            "--title", Translation.tr("Choose folder to export DJ Set (%1)").arg((fmt || "mp3").toUpperCase()),
            "--directory"
        ];
        audioExportPicker.running = true;
    }

    function importMix(playlistId: string): void {
        if (!playlistId || importPicker.running) return;
        root._pendingImportPlaylistId = playlistId;
        importPicker.command = [
            "python3", Directories.scriptPath + "/portal_pick.py",
            "--title", Translation.tr("Import Mix JSON"),
            "--filter", "JSON (*.json)|*.json"
        ];
        importPicker.running = true;
    }

    function shutdown(): void {
        root._pendingImportPlaylistId = "";
        root._pendingExportPlaylistId = "";
        root._pendingAudioPlaylistId = "";
        root._pendingAudioTracks = [];
        exportPicker.running = audioExportPicker.running = importPicker.running = false;
    }
}
