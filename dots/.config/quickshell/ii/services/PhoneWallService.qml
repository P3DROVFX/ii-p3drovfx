pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services

/**
 * The phones' own wallpapers over ii link (PROTOCOL.md, "Phone wallpaper"), for whatever
 * draws a phone. A phone that shares it names its home and lock images by their md5; this
 * asks for the ones it lacks and files them under `<state>/phonewall/<dev>/`, where
 * index.json says which are in use. Readers watch that file: they can be another process,
 * and it stays right while the phone is away.
 *
 * Nothing runs for a phone that does not share it.
 */
Singleton {
    id: root

    readonly property bool enabled: Config.options?.iiTools?.phoneWall?.enable ?? true
    readonly property string dir: `${IiLinkService.stateDir}/phonewall`
    readonly property string _script: `${IiLinkService.helperDir}/phone_wall.sh`
    /// The paired phones' ids, as one string: the list itself is rebuilt on every connection.
    readonly property string _paired: IiLinkService.peers.map(p => p.id).join(" ")

    /// dev -> { home, lock, why }: what the phone last named, "" for no image.
    property var _named: ({})
    /// Phones without the wallpaper to share whose folder was already cleared.
    property var _cleared: ({})
    property var _jobs: []

    onEnabledChanged: {
        if (!root.enabled) {
            root._named = ({});
            if (IiLinkService._inShell)
                root._run(["drop", root.dir]);
            return;
        }
        root._cleared = ({});
        for (const dev of Object.keys(IiLinkService.connections)) {
            if ((IiLinkService.phoneCaps[dev] ?? []).includes("phoneWall"))
                root._ask(dev);
        }
    }

    // Also covers a phone unpaired while the shell was not running.
    on_PairedChanged: {
        if (!IiLinkService._inShell)
            return;
        const ids = IiLinkService.peers.map(p => p.id);
        for (const dev of Object.keys(root._named)) {
            if (!ids.includes(dev))
                delete root._named[dev];
        }
        root._run(["keep", root.dir].concat(ids));
    }

    function _ask(dev): void {
        delete root._cleared[dev];
        IiLinkService.sendTo(dev, { t: "get", what: "phoneWall" });
    }

    /// The phone's caps, on connect and on each change: with the option off there, its images go.
    function handleCaps(dev, before, now): void {
        if (!root.enabled || !root._validDev(dev))
            return;
        if (now.includes("phoneWall")) {
            if (!before.includes("phoneWall"))
                root._ask(dev);
        } else if (!root._cleared[dev]) {
            root._cleared[dev] = true;
            delete root._named[dev];
            root._run(["drop", `${root.dir}/${dev}`]);
        }
    }

    /// `{"t":"phoneWall","home":"<md5>","lock":"<md5>","why":""}`
    function handleMessage(dev, m): void {
        const home = String(m.home ?? "");
        const lock = String(m.lock ?? "");
        const why = String(m.why ?? "");
        if (!root.enabled || !root._validDev(dev) || ![home, lock].every(k => k === "" || root._validKey(k)))
            return;
        root._named[dev] = { home: home, lock: lock, why: ["permission", "live"].includes(why) ? why : "" };
        root._settle(dev, missing => IiLinkService.sendTo(dev, { t: "get", what: "phoneWallImage", keys: missing }));
    }

    /// An image asked for (`purpose: "phoneWall"`); `refuse(code)` deletes it and tells the phone.
    function handleFile(dev, id, path, name, refuse): void {
        const key = name.replace(/\.jpg$/, "");
        const named = root._named[dev];
        if (!root.enabled)
            return refuse("disabled");
        if (!root._validKey(key) || (key !== named?.home && key !== named?.lock))
            return refuse("bad_arg");
        root._run(["add", `${root.dir}/${dev}`, path, key], code => {
            if (code !== 0)
                return refuse(code === 2 ? "too_large" : "bad_arg");
            IiLinkService.sendTo(dev, { t: "ok", id: id });
            root._settle(dev, null);
        });
    }

    /// Points index.json at what the phone named once it is all here, else reports what is not.
    function _settle(dev, onMissing): void {
        const named = root._named[dev];
        if (!named)
            return;
        root._run(["set", `${root.dir}/${dev}`, named.home, named.lock, named.why], (code, out) => {
            if (code === 0 && out !== "" && onMissing)
                onMissing(out.split(" "));
        });
    }

    function _validDev(dev): bool {
        return /^[0-9a-fA-F]{12}$/.test(dev);
    }
    function _validKey(key): bool {
        return /^[0-9a-f]{32}$/.test(key);
    }

    // One at a time and in order: they share the folders.
    function _run(args, done = null): void {
        root._jobs.push({ args: args, done: done });
        root._next();
    }
    function _next(): void {
        if (worker.job !== null || root._jobs.length === 0)
            return;
        worker.job = root._jobs.shift();
        worker.command = [root._script].concat(worker.job.args);
        worker.running = true;
    }
    Process {
        id: worker
        property var job: null
        stdout: StdioCollector { id: workerOut }
        onExited: code => {
            const job = worker.job;
            worker.job = null;
            job.done?.(code, workerOut.text.trim());
            root._next();
        }
    }
}
