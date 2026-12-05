pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common

/**
 * Installing one of the shell's Rust helpers from inside the shell: the CI's download
 * (`install()`), or a compile here.
 *
 * Both helpers — the on-screen keyboard's `osk_autoshow` and the touch gesture
 * daemon's `touch_gestures` — ship as source and are correctly kept out of git. On a
 * fresh install neither runs, and until this existed the only way out either offered
 * was a command to paste into a terminal.
 *
 * That is an acceptable answer on a desktop and a circular one on a tablet: the two
 * things standing between a device with no keyboard and a usable shell are the
 * keyboard that raises itself and the gestures that navigate, and the fix for both
 * required a keyboard to type it. So the build is a button, and this is the button's
 * machinery, shared because there are two of them and they differ only in a path.
 *
 * Not a singleton: one instance per helper.
 */
QtObject {
    id: root

    /// Absolute path of the cargo project. Only the lockfile is read from it: where the
    /// binary goes and how it gets there is rust-helpers.sh's business, by crate name.
    required property string sourceDir
    /// The helper's name, as rust-helpers.sh and cargo both know it.
    required property string crateName
    /// For log lines and for the Settings copy.
    property string label: "helper"

    property bool building: false
    /// "" until something is attempted, then "ok" or "failed".
    property string buildResult: ""
    /// Whatever cargo said when it failed. Empty on success: nobody reads a build log
    /// that worked, and keeping it only invites showing it.
    property string buildOutput: ""
    /// No toolchain, no button. Pointing someone at a build they cannot run is worse
    /// than telling them what is missing.
    property bool cargoAvailable: false

    // ── Live progress ───────────────────────────────────────────────────────
    /**
     * What cargo is doing right now, read off its own output.
     *
     * A build takes a minute on a cold cache, and a button that just says "Building…"
     * for a minute is indistinguishable from a button that hung. Cargo already narrates
     * itself — one `Compiling <crate>` line per unit — so the progress here is its
     * narration rather than a number invented to fill a bar.
     */
    property string currentUnit: ""
    property int unitsCompiled: 0

    /**
     * How many units a cold build will compile, from the lockfile.
     *
     * Cargo does not announce a total before it starts, which is why the first draft of
     * this was indeterminate. But `Cargo.lock` lists exactly the packages that will be
     * built: for the gesture daemon it holds 23 entries and a clean build reported
     * exactly 23 crates. So the bar has a real denominator rather than an invented one.
     *
     * A warm cache compiles fewer than that, so the bar can finish short of the end —
     * which is honest (the build genuinely skipped work) and is why `finished` snaps it
     * to full rather than leaving it hanging at four fifths.
     */
    property int totalUnits: 0

    readonly property real progress: {
        if (root.buildResult === "ok")
            return 1;
        if (!root.building || root.totalUnits <= 0)
            return 0;
        return Math.max(0, Math.min(1, root.unitsCompiled / root.totalUnits));
    }

    readonly property FileView _lockFile: FileView {
        path: root.sourceDir.length > 0 ? `${root.sourceDir}/Cargo.lock` : ""
        printErrors: false
        onLoaded: {
            const matches = text().match(/^\[\[package\]\]$/gm);
            root.totalUnits = matches ? matches.length : 0;
        }
        // A missing lockfile is not an error worth surfacing: the bar falls back to the
        // crate count beside it, which is true either way.
        onLoadFailed: root.totalUnits = 0
    }
    /// A short phrase for the current phase: "Downloading", "Compiling", "Linking".
    property string phase: ""
    /// How long this build has been running, in seconds — the other honest signal that
    /// something is still happening.
    property int elapsedSeconds: 0

    signal finished(bool ok)

    /// The tail of cargo's output, for a failure. Bounded: a build that fails with
    /// hundreds of errors should not grow a string until the shell notices.
    property var _outputTail: []

    function _remember(line) {
        const tail = root._outputTail.slice(-39);
        tail.push(line);
        root._outputTail = tail;
    }

    /**
     * One line of cargo's stderr.
     *
     * Cargo indents its status lines by a few spaces and puts the verb first, which is
     * the whole grammar this needs to read.
     */
    function _consume(line) {
        const text = String(line ?? "");
        root._remember(text);

        const status = text.trim().match(/^(Compiling|Downloading|Downloaded|Updating|Building|Installing|Fresh) (\S+)/);
        if (status) {
            root.phase = status[1];
            root.currentUnit = status[2];
            if (status[1] === "Compiling")
                root.unitsCompiled++;
            return;
        }
        if (text.trim().startsWith("Finished")) {
            root.phase = "Finished";
            root.currentUnit = "";
        }
    }

    readonly property Timer _elapsedTimer: Timer {
        interval: 1000
        repeat: true
        running: root.building
        onTriggered: root.elapsedSeconds++
    }

    // ── Is the binary still the sources ─────────────────────────────────────
    /**
     * "ok", "stale", "unknown", "missing" — or "" until the first check answers.
     *
     * An update replaces `*_src/` and carries the old binary across untouched, so
     * without this the shell has no way to tell a helper built this morning from one
     * built before three fixes landed, and neither has the user. `unknown` is a binary
     * with no stamp beside it: built by hand, or built before stamps existed. It may
     * well be current — nothing on disk says so, and claiming either way would be
     * inventing an answer.
     *
     * Never a reason to stop running the helper. A stale helper is one missing the
     * newest fixes, not a broken one, and refusing to start it would turn a nag into
     * an outage.
     */
    property string state: ""
    readonly property bool outdated: root.state === "stale" || root.state === "unknown"

    readonly property Process _stateCheck: Process {
        command: [Directories.rustHelpersScriptPath, "status", root.crateName]
        stdout: StdioCollector {
            onStreamFinished: {
                // "<name> <state>" — the name is already known.
                const parts = text.trim().split(/\s+/);
                root.state = parts.length > 1 ? parts[1] : "";
            }
        }
    }

    /// Re-reads the state. One sha256 over a few tens of kilobytes, so it is called when
    /// something is about to show it rather than on a timer.
    function refreshState() {
        if (root.crateName.length === 0 || root._stateCheck.running)
            return;
        root._stateCheck.running = true;
        root._builtHereCheck.running = true;
    }

    /// The stamp says the binary was compiled on this machine, not downloaded.
    property bool builtHere: false

    readonly property Process _builtHereCheck: Process {
        command: [Directories.rustHelpersScriptPath, "built-here", root.crateName]
        stdout: StdioCollector {
            onStreamFinished: root.builtHere = text.trim() === root.crateName
        }
    }

    Component.onCompleted: root.refreshState()

    readonly property Process _cargoCheck: Process {
        command: ["sh", "-c", "command -v cargo"]
        onExited: code => root.cargoAvailable = (code === 0)
        Component.onCompleted: running = true
    }

    readonly property Process _buildProcess: Process {
        id: buildProcess

        /**
         * Handed to `rust-helpers.sh` rather than spelled out here.
         *
         * The build is three steps and the last two are easy to get subtly wrong — the
         * install is a rename, because by the time anyone rebuilds the previous helper is
         * usually running and writing over a running executable is ETXTBSY, and it ends
         * by stamping the binary with a hash of the sources it came from, which is what
         * lets anything afterwards tell a current helper from a month-old one. The
         * updater needs all three too, so they live in one script instead of two copies.
         */
        command: [Directories.rustHelpersScriptPath, "build", root.crateName]
        // app_stats_net's installer needs root, and the shell has no terminal for sudo:
        // it asks through polkit instead (install-net-helper.sh). Ignored by the rest.
        environment: ({ "II_ROOT": "pkexec" })

        // Parsed line by line rather than collected: cargo's narration is only useful
        // while it is happening, and a collector hands it over after the fact.
        stdout: SplitParser { onRead: line => root._consume(line) }
        stderr: SplitParser { onRead: line => root._consume(line) }

        onExited: code => {
            root.building = false;
            root.buildResult = code === 0 ? "ok" : "failed";
            root.buildOutput = code === 0 ? "" : root._outputTail.join("\n").trim();
            root.currentUnit = "";
            root.phase = code === 0 ? "Finished" : "Failed";
            if (code !== 0)
                console.warn(`[${root.label}] build failed (${code}): ${root.buildOutput}`);
            root.refreshState();
            root.finished(code === 0);
        }
    }

    function build() {
        if (root.building || root.sourceDir.length === 0)
            return;
        root.building = true;
        root.buildResult = "";
        root.buildOutput = "";
        // Each attempt replaces the last one's verdict, whichever way it went: a box
        // still showing the failed download under a build that worked would be lying.
        // install() reads the download's result before it falls back to this.
        root.fetchResult = "";
        root.fetchOutput = "";
        root._outputTail = [];
        root.currentUnit = "";
        root.unitsCompiled = 0;
        root.elapsedSeconds = 0;
        root.phase = "Starting";
        buildProcess.running = false;
        Qt.callLater(() => buildProcess.running = true);
    }

    // ── The CI's prebuilt (rust-helpers.sh fetch) ───────────────────────────
    /**
     * Helpers the CI publishes (`rust-helpers.sh prebuilt`) can be downloaded instead
     * of compiled: the build of exactly the sources on disk, checked against the
     * release's SHA256SUMS. No toolchain needed; compiling stays as the fallback.
     */
    property bool prebuilt: false
    property bool fetching: false
    /// "" until a download is attempted, then "ok" or "failed".
    property string fetchResult: ""
    property string fetchOutput: ""

    readonly property Process _prebuiltCheck: Process {
        command: [Directories.rustHelpersScriptPath, "prebuilt"]
        stdout: StdioCollector {
            onStreamFinished: root.prebuilt = text.split("\n").map(s => s.trim()).includes(root.crateName)
        }
        Component.onCompleted: running = true
    }

    readonly property Process _fetchProcess: Process {
        id: fetchProcess
        command: [Directories.rustHelpersScriptPath, "fetch", root.crateName]
        environment: ({ "II_ROOT": "pkexec" })
        stderr: StdioCollector {
            id: fetchErr
        }
        onExited: code => {
            root.fetching = false;
            root.fetchResult = code === 0 ? "ok" : "failed";
            root.fetchOutput = code === 0 ? "" : fetchErr.text.trim().split("\n").slice(-2).join(" ");
            if (code !== 0)
                console.warn(`[${root.label}] download failed: ${root.fetchOutput}`);
            root.refreshState();
            // install(): no download for these sources (offline, a fork, no release yet)
            // falls back to a compile when cargo is here. Not when the root prompt was
            // cancelled (exit 3, install-net-helper.sh): the compile would ask again.
            if (code !== 0 && code !== 3 && root._installing && root.cargoAvailable) {
                root._installing = false;
                root.build();
                return;
            }
            root._installing = false;
            root.finished(code === 0);
        }
    }

    /// Downloads the prebuilt helper for the current sources.
    function fetch() {
        if (root.fetching || root.building || !root.prebuilt)
            return;
        root.fetching = true;
        root.fetchResult = "";
        root.fetchOutput = "";
        root.buildResult = "";
        root.buildOutput = "";
        fetchProcess.running = false;
        Qt.callLater(() => fetchProcess.running = true);
    }

    property bool _installing: false
    readonly property bool busy: root.fetching || root.building

    /// What the updater does (rust-helpers.sh install): the download, unless this helper
    /// was built here, and a build when there is no download and cargo is here.
    function install() {
        if (root.busy)
            return;
        if (root.prebuilt && !root.builtHere) {
            root._installing = true;
            root.fetch();
        } else {
            root.build();
        }
    }

    /// One line describing where the build has got to, or "" when nothing is running.
    readonly property string progressText: {
        if (!root.building)
            return "";
        if (root.currentUnit.length > 0)
            return `${root.phase} ${root.currentUnit}`;
        return root.phase.length > 0 ? root.phase : "Starting";
    }

    /// The last few lines of a failure, which is the part that says what went wrong.
    function failureSummary(lines) {
        const count = lines === undefined ? 3 : lines;
        return root.buildOutput.split("\n").slice(-count).join(" ").trim();
    }
}
