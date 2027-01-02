pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * The games of this machine, as scripts/games last read them.
 *
 * The reading is done by a process that ends, and what stays here is index.json: a row per
 * game with what a list draws. The rest of a game comes with `open()`, one game at a time.
 */
Singleton {
    id: root

    /// Rows of { id, title, source, platform, runner, state, playtime (min), last (ms), added (ms),
    /// progress, needsUpdate, fav, hidden, icon, art: { cover, hero, logo, header, snap } }, the last played first.
    /// A field that is empty is not in the row.
    property var games: []
    /// The same, for the launchers and the emulators themselves: { id, title, icon, platform, count }.
    property var launchers: []
    property var sources: ({})
    property string user: ""
    /// The library was read at least once, now or another day.
    property bool ready: false
    readonly property bool scanning: scanner.running
    readonly property bool fetchingArt: artist.running
    /// Why there is nothing to install: "noAccount", "unread" or "allHere". Empty when there is something.
    readonly property string why: root.sources.steam?.note ?? ""
    readonly property var shown: root.games.filter(g => !g.hidden)

    /// What was decided about a game could not be written. `error` is why.
    signal notSaved(error: string)

    /// All of one game, asked for with open().
    property var current: null

    function scan(): void {
        // One that is half way may have read what has just changed before it did.
        if (scanner.running)
            scanner.again = true;
        else
            scanner.running = true;
    }

    function fetchArt(): void {
        if (GamesConfig.options.downloadArt && !artist.running)
            artist.running = true;
    }

    function find(id: string): var {
        return root.games.find(g => g.id === id) ?? root.launchers.find(l => l.id === id) ?? null;
    }

    function search(text: string): var {
        const words = root.plain(text).split(" ").filter(w => w);
        if (words.length === 0)
            return [];
        return root.shown.filter(g => {
            const name = root.plain(`${g.title} ${g.platform ?? ""}`);
            return words.every(w => name.includes(w));
        });
    }

    function plain(text: string): string {
        return text.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase();
    }

    /// The lists of the home, by the names GamesConfig.options.lists uses.
    function list(name: string): var {
        const here = root.shown.filter(g => g.state !== "available");
        switch (name) {
        case "all":
            // An account may have hundreds of games that are not here.
            return here.concat(root.shown.filter(g => g.state === "available"));
        case "launchers":
            return root.launchers;
        case "downloads":
            return HubDownloads.ids.map(id => root.find(id) ?? { id: id, title: HubDownloads.of(id)?.title ?? "", source: id.split(":")[0], state: "downloading" });
        case "hidden":
            return root.games.filter(g => g.hidden);
        case "continue":
            return here.filter(g => g.last > 0);
        case "favorites":
            return root.shown.filter(g => g.fav);
        case "new": {
            const month = Date.now() - 30 * 86400000;
            return here.filter(g => g.added > month).sort((a, b) => b.added - a.added);
        }
        case "stores":
            return here.filter(g => g.source !== "steam" && g.source !== "emu");
        case "emulators":
            return here.filter(g => g.source === "emu");
        case "available": {
            const away = root.shown.filter(g => g.state === "available");
            // An empty list would not be there, and nobody would know whether it was looked for.
            return away.length > 0 || root.why === "" ? away : [Object.assign({ id: "launcher:steam", title: "Steam", source: "launcher", state: "launcher", icon: "steam" }, root.find("launcher:steam"), { why: root.why })];
        }
        default:
            return here.filter(g => g.source === name);
        }
    }

    /// Opens a launcher by itself. `page` is nothing or one that `games.py open` knows: "downloads", "store/ID".
    function openLauncher(key: string, page = ""): void {
        Quickshell.execDetached(["python3", GamesConfig.script, "open", key].concat(page ? [page] : []));
    }

    function open(id: string): void {
        root.current = null;
        reader.wanted = id;
        reader.running = false;
        reader.running = true;
    }

    /// Keys as `games.py set` takes them: fav, hidden, title, options, emulator, gamemode, mangohud.
    function change(id: string, key: string, value: string): void {
        writer.waiting = writer.waiting.concat([[id, `${key}=${value}`]]);
        if (!writer.running)
            root.writeNext();
    }

    /// One at a time: each reads the file, changes it and writes all of it.
    function writeNext(): void {
        if (writer.waiting.length === 0)
            return;
        writer.command = ["python3", GamesConfig.script, "set"].concat(writer.waiting[0]);
        writer.waiting = writer.waiting.slice(1);
        writer.running = true;
    }

    /// Shown at once, and written after. If it cannot be written, index.json has how it was.
    function mark(id: string, key: string, on: bool): void {
        root.games = root.games.map(g => g.id === id ? Object.assign({}, g, { [key]: on }) : g);
        root.change(id, key, on ? "true" : "false");
    }

    function setFavorite(id: string, on: bool): void {
        root.mark(id, "fav", on);
    }

    function setHidden(id: string, on: bool): void {
        root.mark(id, "hidden", on);
    }

    Connections {
        target: GamesConfig
        function onEmulatorChosen(): void {
            root.scan();
        }
    }

    FileView {
        id: index
        path: `${GamesConfig.cacheDir}/index.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            try {
                const read = JSON.parse(index.text());
                root.sources = read.sources;
                root.user = read.user;
                root.launchers = read.launchers ?? [];
                root.games = read.games;
                root.ready = true;
            } catch (e) {
                console.warn("[GameLibrary] index.json:", e);
            }
        }
    }

    Process {
        id: writer
        property var waiting: []
        command: []
        stderr: StdioCollector {
            id: complaint
        }
        onExited: code => {
            if (code !== 0) {
                console.warn("[GameLibrary] set ended with", code, complaint.text);
                root.notSaved(complaint.text.trim().split("\n").pop());
            }
            if (writer.waiting.length > 0)
                Qt.callLater(root.writeNext);
            else
                index.reload();
        }
    }

    Process {
        id: scanner
        property bool again: false
        command: ["python3", GamesConfig.script, "scan"]
        onExited: code => {
            if (code !== 0)
                console.warn("[GameLibrary] scan ended with", code);
            // A file that did not exist when this started is not being watched.
            index.reload();
            if (scanner.again) {
                scanner.again = false;
                Qt.callLater(root.scan);
            } else {
                root.fetchArt();
            }
        }
    }

    Process {
        id: artist
        command: ["python3", GamesConfig.script, "art"]
        onExited: index.reload()
    }

    Process {
        id: reader
        property string wanted: ""
        command: ["python3", GamesConfig.script, "show", reader.wanted]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const read = JSON.parse(text);
                    if (read.ok && reader.wanted === read.game.id)
                        root.current = read.game;
                } catch (e) {}
            }
        }
    }
}
