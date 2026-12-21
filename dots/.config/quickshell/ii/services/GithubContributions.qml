pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.functions

/*
 * Lazy GitHub contributions calendar service for desktop widgets and Settings.
 *
 * Reuses `scripts/filemanager/contrib_helper.py` (30-min cache + `gh api graphql`
 * + local git fallback). Does zero background work until a widget or the
 * Settings page calls `hold()` or `refresh()`.
 */
Singleton {
    id: root

    readonly property string scriptPath: `${Directories.scriptPath}/filemanager/contrib_helper.py`

    property int _holders: 0
    property bool loading: false
    property bool loaded: false
    property bool available: false
    property bool ghInstalled: false
    property bool ghAuthenticated: false
    property string source: ""
    property string login: ""
    property var days: _emptyDays()
    property int total: 0
    property int maxCount: 0
    property int currentStreak: 0
    property int longestStreak: 0
    property int generated: 0
    property string error: ""
    property bool waitingOnTerminal: false

    // Shared widget display options live under background.widgets.github_contributions.
    readonly property var sharedOptions: Config.options?.background?.widgets?.github_contributions ?? ({})
    readonly property string colorMode: String(root.sharedOptions?.colorMode ?? "github")
    readonly property bool showStats: root.sharedOptions?.showStats ?? true
    readonly property bool showLegend: root.sharedOptions?.showLegend ?? true
    readonly property bool showLabels: root.sharedOptions?.showLabels ?? true
    readonly property bool highlightToday: root.sharedOptions?.highlightToday ?? true

    function _emptyDays(): var {
        const out = [];
        for (let i = 0; i < 371; i++)
            out.push(0);
        return out;
    }

    function hold(): void {
        root._holders = Math.max(0, root._holders) + 1;
        if (!root.loaded && !root.loading)
            root.refresh(false);
    }

    function release(): void {
        root._holders = Math.max(0, root._holders - 1);
    }

    function refresh(force = false): void {
        if (fetchProc.running)
            return;
        root.loading = true;
        root.error = "";
        const cmd = ["python3", root.scriptPath];
        if (force)
            cmd.push("--force");
        fetchProc.command = cmd;
        fetchProc.running = true;
    }

    function connectInTerminal(): void {
        const terminal = (Config.options.apps && Config.options.apps.terminal) || "kitty -1";
        Quickshell.execDetached([
            "bash", "-c",
            terminal + " -e bash " + Directories.scriptPath + "/preset_store_signin.sh &"
        ]);
        root.waitingOnTerminal = true;
        authPoll.ticks = 0;
        authPoll.restart();
    }

    // Exact relative 4-band intensity mapping from FileManagerStyle.ghLevel.
    function ghLevel(count: int, maxCount: int): int {
        const n = Math.max(0, Number(count || 0));
        if (n <= 0)
            return 0;
        const m = Math.max(1, Number(maxCount || 0));
        const ratio = n / m;
        if (ratio <= 0.25)
            return 1;
        if (ratio <= 0.50)
            return 2;
        if (ratio <= 0.75)
            return 3;
        return 4;
    }

    // 5-level heatmap palette: level 0 = empty cell, levels 1..4 = intensity.
    // "github" uses the classic GitHub greens from FileManagerStyle.ghColors;
    // "theme" ramps smoothly from colSecondaryContainer up to colPrimary.
    function paletteColors(mode: string, emptyColor: color): var {
        const c0 = emptyColor;
        if (mode === "theme") {
            const cPrimary = Appearance.colors.colPrimary;
            const cSecCont = Appearance.colors.colSecondaryContainer;
            return [
                c0,
                cSecCont,
                ColorUtils.mix(cPrimary, cSecCont, 0.35),
                ColorUtils.mix(cPrimary, cSecCont, 0.68),
                cPrimary
            ];
        }
        return [
            c0,
            Qt.color("#0e4429"),
            Qt.color("#006d32"),
            Qt.color("#26a641"),
            Qt.color("#39d353")
        ];
    }

    function prettyDate(d: var): string {
        if (!d)
            return "";
        const daysNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
        const months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
        return `${daysNames[d.getDay()]}, ${months[d.getMonth()]} ${d.getDate()}`;
    }

    Timer {
        id: periodicRefresh
        interval: 30 * 60 * 1000
        repeat: true
        running: root._holders > 0
        onTriggered: root.refresh(true)
    }

    Timer {
        id: authPoll
        property int ticks: 0
        interval: 3000
        repeat: true
        onTriggered: {
            authPoll.ticks++;
            if (root.ghAuthenticated || authPoll.ticks > 200) {
                authPoll.stop();
                root.waitingOnTerminal = false;
                return;
            }
            root.refresh(true);
        }
    }

    Process {
        id: fetchProc
        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false;
                root.loaded = true;
                const raw = (text ?? "").trim();
                if (!raw) {
                    root.error = Translation.tr("No response from contribution helper");
                    return;
                }
                try {
                    const obj = JSON.parse(raw);
                    if (obj && obj.ok) {
                        const arr = Array.isArray(obj.days) && obj.days.length === 371
                            ? obj.days : root._emptyDays();
                        root.days = arr;
                        root.source = String(obj.source ?? "");
                        root.login = String(obj.login ?? "");
                        root.ghInstalled = obj.ghInstalled === true;
                        root.ghAuthenticated = obj.ghAuthenticated === true;
                        root.total = Number(obj.total ?? 0);
                        root.maxCount = Number(obj.maxCount ?? 0);
                        root.currentStreak = Number(obj.currentStreak ?? 0);
                        root.longestStreak = Number(obj.longestStreak ?? 0);
                        root.generated = Number(obj.generated ?? 0);
                        root.available = root.source === "github" || root.source === "cache" || root.total > 0;
                        root.error = "";
                        if (root.ghAuthenticated && root.waitingOnTerminal) {
                            authPoll.stop();
                            root.waitingOnTerminal = false;
                        }
                    } else {
                        root.error = String(obj?.error ?? Translation.tr("Failed to load contributions"));
                    }
                } catch (e) {
                    root.error = String(e);
                }
            }
        }
        onExited: exitCode => {
            if (exitCode !== 0 && root.loading) {
                root.loading = false;
                root.loaded = true;
                if (!root.error)
                    root.error = Translation.tr("Contribution helper exited with code %1").arg(exitCode);
            }
        }
    }
}
