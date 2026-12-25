pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import "logic/VideoUtils.js" as Utils
import "logic/VideoPlaylist.js" as Playlist
import "logic/VideoShuffle.js" as Shuffle

Singleton {
    id: root

    property var items: []
    property int index: -1
    property int rev: 0
    property var playlists: []

    property var _shuffleOrder: []
    property int _shuffleSeed: 1337
    property var _historyStack: []
    property bool _playlistsLoaded: false
    property string _siblingsTarget: ""

    readonly property var currentItem: (root.index >= 0 && root.index < root.items.length) ? root.items[root.index] : null

    readonly property real totalDuration: {
        const _ = root.rev;
        let total = 0;
        for (let i = 0; i < root.items.length; i++) {
            const d = Number(root.items[i].dur || 0);
            if (d > 0)
                total += d;
        }
        return total;
    }

    readonly property bool canNext: {
        const _ = root.rev;
        if (root.items.length === 0)
            return false;
        if (VideoStore.opt("loopQueue"))
            return root.items.length > 0;
        if (VideoStore.opt("shuffle")) {
            const pos = root._shuffleOrder.indexOf(root.index);
            return (root._shuffleOrder.length === root.items.length && pos >= 0) ? (pos + 1 < root._shuffleOrder.length) : (root.items.length > 1);
        }
        return root.index + 1 < root.items.length;
    }

    readonly property bool canPrevious: {
        const _ = root.rev;
        if (root.items.length === 0)
            return false;
        if (VideoStore.opt("shuffle") && root._historyStack.length > 0)
            return true;
        if (VideoStore.opt("loopQueue"))
            return root.items.length > 0;
        return root.index > 0;
    }

    function _normalizeEntry(e: var): var {
        if (typeof e === "string") {
            const p = Utils.normalizePath(e);
            return p ? { path: p, title: Utils.titleFromPath(p), dur: 0 } : null;
        }
        if (!e || !e.path)
            return null;
        const p2 = Utils.normalizePath(String(e.path));
        if (!p2)
            return null;
        return {
            path: p2,
            title: String(e.title || Utils.titleFromPath(p2)),
            dur: Math.max(0, Number(e.dur || 0))
        };
    }

    function _resetShuffle(anchor: int): void {
        root._shuffleSeed = (root._shuffleSeed * 1664525 + 1013904223) >>> 0;
        root._shuffleOrder = Shuffle.buildOrder(root.items.length, anchor >= 0 ? anchor : 0, root._shuffleSeed);
    }

    function _touch(): void {
        root.rev = root.rev + 1;
    }

    function setItems(entries: var, startIndex: int): void {
        const next = [];
        const arr = Utils.toArray(entries);
        for (let i = 0; i < arr.length; i++) {
            const e = root._normalizeEntry(arr[i]);
            if (e)
                next.push(e);
        }
        root.items = next;
        root.index = next.length > 0 ? Math.max(0, Math.min(next.length - 1, startIndex >= 0 ? startIndex : 0)) : -1;
        root._historyStack = [];
        root._resetShuffle(root.index);
        root._touch();
    }

    function append(entries: var): void {
        const arr = Utils.toArray(entries);
        const next = root.items.slice();
        for (let i = 0; i < arr.length; i++) {
            const e = root._normalizeEntry(arr[i]);
            if (e)
                next.push(e);
        }
        root.items = next;
        if (root.index < 0 && next.length > 0)
            root.index = 0;
        root._resetShuffle(root.index);
        root._touch();
    }

    function insertNext(entries: var): void {
        const arr = Utils.toArray(entries);
        const normalized = [];
        for (let i = 0; i < arr.length; i++) {
            const e = root._normalizeEntry(arr[i]);
            if (e)
                normalized.push(e);
        }
        if (normalized.length === 0)
            return;
        const next = root.items.slice();
        const at = root.index >= 0 ? root.index + 1 : 0;
        next.splice.apply(next, [at, 0].concat(normalized));
        root.items = next;
        if (root.index < 0)
            root.index = 0;
        root._resetShuffle(root.index);
        root._touch();
    }

    function remove(i: int): void {
        if (i < 0 || i >= root.items.length)
            return;
        const next = root.items.slice();
        next.splice(i, 1);
        root.items = next;
        if (next.length === 0) {
            root.index = -1;
            root._historyStack = [];
            root._shuffleOrder = [];
        } else if (i < root.index) {
            root.index = root.index - 1;
            root._resetShuffle(root.index);
        } else if (i === root.index) {
            root.index = Math.min(root.index, next.length - 1);
            root._resetShuffle(root.index);
        } else {
            root._resetShuffle(root.index);
        }
        root._touch();
    }

    function move(from: int, to: int): void {
        if (from === to || from < 0 || to < 0 || from >= root.items.length || to >= root.items.length)
            return;
        const next = root.items.slice();
        const moved = next.splice(from, 1)[0];
        next.splice(to, 0, moved);
        root.items = next;
        if (root.index === from)
            root.index = to;
        else if (from < root.index && to >= root.index)
            root.index = root.index - 1;
        else if (from > root.index && to <= root.index)
            root.index = root.index + 1;
        root._resetShuffle(root.index);
        root._touch();
    }

    function clear(): void {
        root.items = [];
        root.index = -1;
        root._historyStack = [];
        root._shuffleOrder = [];
        root._touch();
    }

    function jump(i: int): bool {
        if (i < 0 || i >= root.items.length)
            return false;
        if (root.index >= 0 && root.index !== i) {
            root._historyStack.push(root.index);
            if (root._historyStack.length > 200)
                root._historyStack.shift();
        }
        root.index = i;
        root._touch();
        return true;
    }

    function next(): int {
        const n = root.items.length;
        if (n === 0)
            return -1;
        const loop = Boolean(VideoStore.opt("loopQueue"));
        if (VideoStore.opt("shuffle")) {
            const res = Shuffle.nextIndex({ order: root._shuffleOrder, seed: root._shuffleSeed }, n, root.index, loop);
            root._shuffleOrder = res.order;
            if (res.index >= 0) {
                root.jump(res.index);
                return res.index;
            }
            return -1;
        }
        if (root.index + 1 < n) {
            root.jump(root.index + 1);
            return root.index;
        }
        if (loop) {
            root.jump(0);
            return 0;
        }
        return -1;
    }

    function previous(): int {
        const n = root.items.length;
        if (n === 0)
            return -1;
        if (VideoStore.opt("shuffle") && root._historyStack.length > 0) {
            const prev = root._historyStack.pop();
            if (prev >= 0 && prev < n) {
                root.index = prev;
                root._touch();
                return prev;
            }
        }
        if (root.index > 0) {
            root.index = root.index - 1;
            root._touch();
            return root.index;
        }
        if (VideoStore.opt("loopQueue")) {
            root.index = n - 1;
            root._touch();
            return root.index;
        }
        return -1;
    }

    function updateDuration(path: string, dur: real): void {
        const p = Utils.normalizePath(path);
        const d = Math.max(0, Number(dur || 0));
        if (!p || d <= 0)
            return;
        for (let i = 0; i < root.items.length; i++) {
            if (root.items[i].path === p && Math.abs(root.items[i].dur - d) > 0.5) {
                root.items[i].dur = d;
                root._touch();
                return;
            }
        }
    }

    function loadSiblings(path: string): void {
        const p = Utils.normalizePath(path);
        if (!p || Utils.isUrl(p))
            return;
        root._siblingsTarget = p;
        if (siblingsProc.running)
            siblingsProc.running = false;
        siblingsProc.command = ["python3", VideoStore.libraryScriptPath, "siblings", "--path", p];
        siblingsProc.running = true;
    }

    function listPlaylists(): void {
        root._playlistsLoaded = true;
        const script = "import json, os, sys\nd = sys.argv[1]\nout = []\nif os.path.isdir(d):\n  for name in sorted(os.listdir(d)):\n    if not name.lower().endswith(('.m3u8', '.m3u')):\n      continue\n    full = os.path.join(d, name)\n    if not os.path.isfile(full):\n      continue\n    cnt = 0\n    try:\n      with open(full, 'r', encoding='utf-8-sig', errors='ignore') as f:\n        for line in f:\n          s = line.strip()\n          if s and not s.startswith('#'):\n            cnt += 1\n    except OSError:\n      pass\n    stem = os.path.splitext(name)[0]\n    out.append({'name': stem, 'path': full, 'count': cnt})\nprint(json.dumps(out, ensure_ascii=False))\n";
        if (playlistListProc.running)
            return;
        playlistListProc.command = ["python3", "-c", script, VideoStore.playlistsDir];
        playlistListProc.running = true;
    }

    function savePlaylist(name: string, entries: var): bool {
        const safe = Playlist.safePlaylistName(name);
        if (!safe)
            return false;
        const list = (entries !== undefined && entries !== null) ? Utils.toArray(entries) : root.items;
        const target = `${VideoStore.playlistsDir}/${safe}.m3u8`;
        const content = Playlist.serializeM3u(list, VideoStore.playlistsDir);
        const script = "import os, sys\np = sys.argv[1]\nos.makedirs(os.path.dirname(p), exist_ok=True)\ntmp = p + '.tmp'\nwith open(tmp, 'w', encoding='utf-8') as f:\n  f.write(sys.stdin.read())\nos.replace(tmp, p)\n";
        playlistWriteProc.command = ["python3", "-c", script, target];
        playlistWriteProc.payload = content;
        playlistWriteProc.running = true;
        return true;
    }

    function _readPlaylistFile(filePath: string): var {
        const p = Utils.normalizePath(filePath);
        if (!p)
            return [];
        playlistReadFile.path = p;
        const raw = playlistReadFile.text();
        playlistReadFile.path = "";
        if (!raw)
            return [];
        return Playlist.parseM3u(raw, Utils.folderFromPath(p));
    }

    function readPlaylist(name: string, callback: var): void {
        const safe = Playlist.safePlaylistName(name);
        if (!safe) {
            if (typeof callback === "function")
                callback([]);
            return;
        }
        let entries = root._readPlaylistFile(`${VideoStore.playlistsDir}/${safe}.m3u8`);
        if (entries.length === 0)
            entries = root._readPlaylistFile(`${VideoStore.playlistsDir}/${safe}.m3u`);
        if (typeof callback === "function")
            callback(entries);
    }

    function loadPlaylist(name: string): void {
        root.readPlaylist(name, function (parsed) {
            if (parsed.length > 0) {
                VideoStore.open(parsed, { play: true });
            } else {
                VideoStore.toast(Translation.tr("Playlist is empty"), "playlist_remove", "", null);
            }
        });
    }

    function importPlaylist(filePath: string): bool {
        const p = Utils.normalizePath(filePath);
        if (!p)
            return false;
        const slash = p.lastIndexOf("/");
        const base = slash >= 0 ? p.slice(slash + 1) : p;
        const safe = Playlist.safePlaylistName(base);
        if (!safe)
            return false;
        const dst = `${VideoStore.playlistsDir}/${safe}.m3u8`;
        const script = "import os, shutil, sys\nsrc, dst = sys.argv[1], sys.argv[2]\nif not os.path.isfile(src):\n  sys.exit(1)\nos.makedirs(os.path.dirname(dst), exist_ok=True)\ntmp = dst + '.tmp'\nshutil.copyfile(src, tmp)\nos.replace(tmp, dst)\n";
        playlistOpProc.command = ["python3", "-c", script, p, dst];
        playlistOpProc.running = true;
        return true;
    }

    function deletePlaylist(name: string): void {
        const safe = Playlist.safePlaylistName(name);
        if (!safe)
            return;
        const target = `${VideoStore.playlistsDir}/${safe}.m3u8`;
        const script = "import os, sys\np = sys.argv[1]\nif os.path.isfile(p):\n  os.unlink(p)\n";
        playlistOpProc.command = ["python3", "-c", script, target];
        playlistOpProc.running = true;
    }

    function renamePlaylist(oldName: string, newName: string): void {
        const sOld = Playlist.safePlaylistName(oldName);
        const sNew = Playlist.safePlaylistName(newName);
        if (!sOld || !sNew || sOld === sNew)
            return;
        const src = `${VideoStore.playlistsDir}/${sOld}.m3u8`;
        const dst = `${VideoStore.playlistsDir}/${sNew}.m3u8`;
        const script = "import os, sys\nif os.path.isfile(sys.argv[1]) and not os.path.exists(sys.argv[2]):\n  os.rename(sys.argv[1], sys.argv[2])\n";
        playlistOpProc.command = ["python3", "-c", script, src, dst];
        playlistOpProc.running = true;
    }

    function exportM3u(filePath: string, entries: var): void {
        const p = Utils.normalizePath(filePath);
        if (!p)
            return;
        const list = (entries !== undefined && entries !== null) ? Utils.toArray(entries) : root.items;
        const baseDir = Utils.folderFromPath(p);
        const content = Playlist.serializeM3u(list, baseDir);
        const script = "import os, sys\np = sys.argv[1]\nos.makedirs(os.path.dirname(p) or '.', exist_ok=True)\ntmp = p + '.tmp'\nwith open(tmp, 'w', encoding='utf-8') as f:\n  f.write(sys.stdin.read())\nos.replace(tmp, p)\n";
        playlistWriteProc.command = ["python3", "-c", script, p];
        playlistWriteProc.payload = content;
        playlistWriteProc.running = true;
    }

    function importM3u(filePath: string): void {
        const parsed = root._readPlaylistFile(filePath);
        if (parsed.length > 0) {
            VideoStore.open(parsed, { play: true });
        } else {
            VideoStore.toast(Translation.tr("Playlist is empty"), "playlist_remove", "", null);
        }
    }

    Process {
        id: siblingsProc
        stdout: StdioCollector {
            onStreamFinished: {
                const raw = String(this.text || "").trim();
                if (!raw)
                    return;
                try {
                    const res = JSON.parse(raw);
                    const list = Array.isArray(res.items) ? res.items : [];
                    if (list.length <= 1)
                        return;
                    // Only merge if the user is still playing the file we asked siblings for.
                    if (!root.currentItem || root.currentItem.path !== root._siblingsTarget)
                        return;
                    const idx = list.findIndex(x => x.path === root._siblingsTarget);
                    if (idx < 0)
                        return;
                    const normalized = [];
                    for (let i = 0; i < list.length; i++) {
                        const e = root._normalizeEntry(list[i]);
                        if (e)
                            normalized.push(e);
                    }
                    root.items = normalized;
                    root.index = idx;
                    root._resetShuffle(idx);
                    root._touch();
                } catch (e) {}
            }
        }
    }

    Process {
        id: playlistListProc
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const list = JSON.parse(String(this.text || "[]"));
                    root.playlists = Array.isArray(list) ? list : [];
                } catch (e) {
                    root.playlists = [];
                }
            }
        }
    }

    Process {
        id: playlistWriteProc
        property string payload: ""
        stdinEnabled: true
        onStarted: {
            if (payload.length > 0)
                write(payload);
            stdinEnabled = false;
        }
        onExited: code => {
            payload = "";
            stdinEnabled = true;
            if (code === 0 && root._playlistsLoaded)
                root.listPlaylists();
        }
    }

    Process {
        id: playlistOpProc
        onExited: code => {
            if (code === 0)
                root.listPlaylists();
        }
    }

    FileView {
        id: playlistReadFile
        path: ""
        printErrors: false
        blockLoading: true
    }
}
