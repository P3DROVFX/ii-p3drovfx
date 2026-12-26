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
    property int jobId: 0

    function receive(msg): void {
        if (!root.exportActive || msg.jobId !== root.jobId) return;
        root.exportPercent = Number(msg.percent || 0);
        root.exportStage = String(msg.stage || "");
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
                        MusicStore.toast(Translation.tr("Mix exportado en %1").arg(res.data.path), "download_done", "success", "", null);
                    else
                        MusicStore.toast(Translation.tr("No se pudo exportar el Mix JSON"), "error", "error", "", null);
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
                root.exportActive = true;
                root.exportPercent = 2;
                root.exportStage = "preparing";
                MusicStore.toast(Translation.tr("Renderizando DJ Set (%1)…").arg(fmt.toUpperCase()), "album", "info", "", null);
                root.backend.request({
                    op: "exportAudioSet", jobId: ++root.jobId,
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
                    root.exportActive = false;
                    if (res.ok && res.data?.path)
                        MusicStore.toast(Translation.tr("DJ Set exportado: %1").arg(res.data.path), "album", "success", "", null);
                    else
                        MusicStore.toast(Translation.tr("Error al exportar DJ Set: %1").arg(res?.error || ""), "error", "error", "", null);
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
            "--title", Translation.tr("Elegí carpeta para exportar Mix JSON"),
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
            "--title", Translation.tr("Elegí carpeta para exportar DJ Set (%1)").arg((fmt || "mp3").toUpperCase()),
            "--directory"
        ];
        audioExportPicker.running = true;
    }

    function importMix(playlistId: string): void {
        if (!playlistId || importPicker.running) return;
        root._pendingImportPlaylistId = playlistId;
        importPicker.command = [
            "python3", Directories.scriptPath + "/portal_pick.py",
            "--title", Translation.tr("Importar Mix JSON"),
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
