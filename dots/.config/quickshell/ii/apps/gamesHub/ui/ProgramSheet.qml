import QtQuick
import Quickshell.Io
import qs.services

/**
 * The program that opens the games of a system: one that was found, or any file somebody points at.
 * With the folders in rows, a controller reaches them too, which a file dialog does not allow.
 */
HubSheet {
    id: root

    readonly property string system: GameLibrary.current?.id === HubState.sheetGame ? GameLibrary.current.system ?? "" : ""
    /// Empty is what was found by itself.
    property string folder: ""
    /// As `games.py programs` gives it.
    property var found: null
    property string chosen: ""
    readonly property string now: GameLibrary.current?.emulator ?? GamesConfig.options.emulators[root.system] ?? ""

    title: HubText.tr("Choose the program")
    subtitle: reader.running || !root.found ? HubText.tr("Looking…") : root.folder !== "" ? root.found.label : HubText.fill("It will open the games of %1", root.found.label)

    onSystemChanged: root.look("")

    function look(folder: string): void {
        if (root.system === "")
            return;
        root.folder = folder;
        root.index = 0;
        reader.running = false;
        reader.command = ["python3", GamesConfig.script, "programs", root.system].concat(folder ? [folder] : []);
        reader.running = true;
    }

    function choose(value: string): void {
        if (judge.running)
            return;
        root.chosen = value;
        judge.command = ["python3", GamesConfig.script, "use", root.system, value];
        judge.running = true;
    }

    rows: {
        const all = root.found;
        if (!all)
            return [];
        const out = [];
        if (root.folder !== "")
            out.push({ icon: "arrow_upward", text: HubText.tr(all.up ? "Up one folder" : "What was found"), act: () => root.look(all.up) });
        for (const one of all.choices) {
            const key = one.core ? `${one.key}:${one.core}` : one.key;
            out.push({ icon: "videogame_asset", text: one.label, value: root.now === key ? HubText.tr("In use") : "", act: () => root.choose(key) });
        }
        for (const one of all.folders)
            out.push({ icon: "folder", text: one.name, act: () => root.look(one.file) });
        for (const one of all.files)
            out.push({ icon: "deployed_code", text: one.name, value: root.now === one.file ? HubText.tr("In use") : one.label, act: () => root.choose(one.file) });
        if (root.folder === "")
            out.push({ icon: "folder_open", text: HubText.tr("Look in the folders"), act: () => root.look(all.home) });
        return out;
    }

    facts: root.found && root.folder === "" && root.rows.length === 1 ? [["", HubText.tr("No emulator and no AppImage was found. Point at the file of yours.")]] : []

    Process {
        id: reader
        command: []
        stdout: StdioCollector {
            onStreamFinished: {
                let read = null;
                try {
                    read = JSON.parse(text);
                } catch (e) {
                    return;
                }
                if (read.ok)
                    root.found = read;
                else
                    HubState.say(read.error);
            }
        }
    }

    Process {
        id: judge
        command: []
        stdout: StdioCollector {
            onStreamFinished: {
                let read = null;
                try {
                    read = JSON.parse(text);
                } catch (e) {
                    return;
                }
                if (!read.ok) {
                    HubState.say(HubText.fill("It cannot be used: %1", read.error));
                    return;
                }
                // For all of the system, and not only for this game.
                GameLibrary.change(HubState.sheetGame, "emulator", "");
                GamesConfig.chooseEmulator(root.system, root.chosen);
                HubState.say(HubText.fill("%1 opens these games now", read.label));
                root.closed();
            }
        }
    }
}
