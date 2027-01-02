pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io

/**
 * Opening a game, and knowing when it is open and when it closed.
 *
 * Each game is followed by scripts/games/ii_games/watch.py, which goes on when this process
 * is replaced: entering or leaving the gaming mode with a game open loses nothing. What it
 * knows is in sessions.json, and this only reads that file when it changes.
 */
Singleton {
    id: root

    /// { key, id, title, source, state, asked, start, end (ms), paused, code, error, log }
    property var sessions: []
    /// The game that is open or on its way: state "starting", "updating" or "running".
    readonly property var current: root.newest(false)
    /// The last one that closed, for the summary after a game.
    readonly property var last: root.newest(true)
    readonly property bool playing: root.current?.state === "running" && !root.current.paused
    readonly property bool launching: launcher.running && launcher.command[2] === "launch"
    readonly property string launchingId: launcher.wanted
    /// What was last asked. `current.paused` comes a moment later.
    property bool pauseAsked: false

    signal opened(session: var)
    /// The game's own launcher is asking where to install it.
    signal installing(id: string)
    signal ended(session: var)
    /// `code` is for choosing what to say: notInstalled, offline, missing, noLauncher, noEmulator,
    /// noWine, notExecutable, closed, launcher, timeout. `error` is the program's own last words.
    signal failed(id: string, code: string, error: string)

    // Qt's JavaScript has no findLast().
    function newest(closed: bool): var {
        for (let i = root.sessions.length - 1; i >= 0; i--) {
            if (root.closed(root.sessions[i]) === closed)
                return root.sessions[i];
        }
        return null;
    }

    function closed(session: var): bool {
        return session.state === "ended" || session.state === "failed";
    }

    function launch(id: string): void {
        root.ask("launch", id);
    }

    /// Opens the launcher where the game is installed from. It is the one that asks where.
    function install(id: string): void {
        root.ask("install", id);
    }

    function ask(what: string, id: string): void {
        if (launcher.running)
            return;
        launcher.wanted = id;
        launcher.command = ["python3", GamesConfig.script, what, id];
        launcher.running = true;
    }

    function stop(force = false): void {
        root.tell(force ? "kill" : "stop");
    }

    function pause(): void {
        root.pauseAsked = true;
        root.tell("pause");
    }

    function resume(): void {
        root.pauseAsked = false;
        root.tell("resume");
    }

    function tell(what: string): void {
        if (!root.current)
            return;
        teller.waiting = teller.waiting.concat([["python3", GamesConfig.script, what, root.current.id]]);
        if (!teller.running)
            root.tellNext();
    }

    /// In the order they were asked: a pause that arrived after its resume would last for ever.
    function tellNext(): void {
        if (teller.waiting.length === 0)
            return;
        teller.command = teller.waiting[0];
        teller.waiting = teller.waiting.slice(1);
        teller.running = true;
    }

    Process {
        id: teller
        property var waiting: []
        command: []
        onRunningChanged: if (!teller.running)
            root.tellNext()
    }

    function read(text: string): void {
        let now;
        try {
            now = JSON.parse(text).sessions;
        } catch (e) {
            return;
        }
        const before = {};
        for (const s of root.sessions)
            before[s.key] = s.state;
        root.sessions = now;
        for (const s of now) {
            // What was there when this process started is not news.
            if (!file.known || s.state === before[s.key])
                continue;
            if (s.state === "running") {
                root.opened(s);
            } else if (s.state === "ended") {
                root.ended(s);
                // The launcher has just written the time played.
                GameLibrary.scan();
            } else if (s.state === "failed") {
                root.failed(s.id, s.code, s.error);
            }
        }
        file.known = true;
    }

    FileView {
        id: file
        property bool known: false
        path: `${GamesConfig.runtimeDir}/sessions.json`
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.read(file.text())
        onLoadFailed: file.known = true
    }

    // Forgets the games whose watcher was killed, which would be open for ever.
    Process {
        running: true
        command: ["python3", GamesConfig.script, "status"]
        onExited: file.reload()
    }

    Process {
        id: launcher
        property string wanted: ""
        command: []
        stdout: StdioCollector {
            onStreamFinished: {
                let answer = null;
                try {
                    answer = JSON.parse(text);
                } catch (e) {
                    answer = { ok: false, code: "script", error: "" };
                }
                // One that started and then failed is told by sessions.json.
                if (!answer.ok && !answer.session)
                    root.failed(launcher.wanted, answer.code, answer.error);
                else if (answer.ok && launcher.command[2] === "install")
                    root.installing(launcher.wanted);
                file.reload();
            }
        }
    }
}
