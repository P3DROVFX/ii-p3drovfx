pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs
import qs.modules.common
import qs.modules.common.functions

/**
 * Per-app usage and energy history: screen time, watt-hours, CPU and GPU time,
 * memory, launches, sessions and TCP data.
 *
 * Runs the `app_stats` sampler and reads back what it writes. The daemon owns every
 * measurement — /proc, DRM fdinfo, RAPL and Hyprland's event socket — and knows only
 * window classes and pids. Names and icons are resolved here instead, where the
 * desktop-entry index already lives; that split is what keeps the daemon at ~3.5 MB.
 *
 * Two views of the same data, deliberately separate:
 *   - `lastSample` is live, one object per sample interval straight off stdout.
 *   - `history` is durable, one parsed file per local day, read back from disk.
 *
 * Screen state flows the other way: the daemon cannot see the lock screen or the
 * idle timer, so foreground time only stops accruing because this tells it to.
 */
Singleton {
    id: root

    /// The device rather than any one app. Holds the energy attributed to nothing —
    /// idle draw, kernel threads, backlight, radios — reported alongside the apps
    /// rather than spread over them, and screen time counted once however many
    /// windows were on screen for it.
    readonly property string systemKey: "__system"
    /// Layout of a stored hour tuple. Must match `store.rs`; a file written by a
    /// newer sampler is skipped rather than misread.
    readonly property int schema: 1
    readonly property var field: ({
            fg: 0,
            bg: 1,
            focus: 2,
            cpu: 3,
            gpu: 4,
            ramAvg: 5,
            ramPeak: 6,
            mjFg: 7,
            mjBg: 8,
            launches: 9,
            sessions: 10,
            // KiB of TCP payload. Absent from rows that moved none, and from every file
            // written before the sampler counted it; both read as zero.
            netRx: 11,
            netTx: 12,
            netBg: 13
        })

    readonly property var opts: Config.options?.appStats ?? null
    // IdleMonitor creates its native ext-idle-notify object from onPostReload.
    // Keep the whole service disabled until the async config load has completed,
    // otherwise it can ask Wayland for a notification while the seat is not ready.
    readonly property bool enabled: Config.ready && (root.opts?.enable ?? false)
    readonly property bool trackHeadless: root.opts?.trackHeadless ?? true
    readonly property bool showHeadless: root.opts?.showHeadless ?? false
    readonly property int intervalMs: root.opts?.sampleIntervalMs ?? 10000
    readonly property int flushMs: root.opts?.flushIntervalMs ?? 60000
    readonly property int retentionDays: root.opts?.retentionDays ?? 31
    readonly property string retentionMode: root.opts?.retentionMode ?? "previousMonth"
    readonly property string energySource: root.opts?.energySource ?? "auto"
    readonly property int gpuFullEvery: root.opts?.gpuFullEvery ?? 30
    readonly property bool trackNetwork: root.opts?.trackNetwork ?? true
    readonly property bool weekStartsMonday: root.opts?.weekStartsMonday ?? true
    /// Seconds of no input before foreground time is paused. 0 disables the monitor.
    readonly property int idleTimeout: root.opts?.idleTimeoutSec ?? 300
    /// Whether the idle monitor currently holds foreground time. Read by the
    /// screen-time limits, which count the same focused time live between flushes.
    readonly property bool userIdle: idleMonitor.enabled && idleMonitor.isIdle

    readonly property string stateDir: Directories.appStats
    readonly property string binaryPath: `${Directories.scriptPath}/appStats/app_stats`
    /// The sampler is built rather than shipped, so a fresh config has the QML and no
    /// daemon. Assumed present until the probe says otherwise — the overlay would
    /// otherwise flash its install screen on every start.
    property bool binaryPresent: true
    /// Whether the install probe has answered yet. The sampler waits for it so a
    /// config without a daemon never execs a path that isn't there, while the overlay
    /// keeps reading `binaryPresent` and so still doesn't flash its install screen.
    property bool probed: false
    /// 1 readable, 0 present but root-only, 2 no intel-rapl on this machine.
    property int raplState: 1
    /// True once the sampler has announced itself, not merely once it was spawned.
    property bool running: false
    /// Energy source actually in use: "rapl", "battery" or "none".
    property string source: ""
    property var lastSample: null
    /// Whether the running sampler reports data at all; true until a sample says
    /// otherwise, so the Network page does not flash its rebuild notice on open.
    property bool samplerCountsNetwork: true
    /// How the running sampler counts data: "exact" through the eBPF helper (every
    /// packet, per socket owner), "sockets" on the TCP socket counters (no UDP, no
    /// connection shorter than a sample), "off", or "" before it has said.
    property string netMode: ""
    /// Why the helper is installed but not in use, when it is.
    property string netError: ""
    /// Whether the helper binary exists, from the install probe.
    property bool netHelperInstalled: false
    readonly property string netHelperPath: "/usr/local/lib/ii/app_stats_net"
    readonly property string netHelperScript: `${Directories.scriptPath}/appStats/install-net-helper.sh`

    /// The sampler, downloaded or built from the setup page. Here rather than on the
    /// page so a download outlives the page that started it.
    readonly property RustHelperBuild helperBuild: RustHelperBuild {
        /// The setup page downloads the sampler by itself once per shell start, so a
        /// failed download stays failed on screen instead of retrying on every open.
        property bool autoInstalled: false
        label: "AppStats"
        sourceDir: `${Directories.scriptPath}/appStats/app_stats_src`
        crateName: "app_stats"
        // A new binary over a running sampler is only picked up by a relaunch.
        onFinished: ok => {
            root.checkInstall();
            if (ok)
                root.restart();
        }
    }

    /// The exact network counter. Its install asks for a password through polkit every
    /// time, so it only ever runs from a click, never by itself.
    readonly property RustHelperBuild netHelperBuild: RustHelperBuild {
        label: "AppStatsNet"
        sourceDir: `${Directories.scriptPath}/appStats/app_stats_net_src`
        crateName: "app_stats_net"
        // A first install flips netHelperInstalled, which relaunches the sampler through
        // launchKey; a reinstall changes nothing it watches, hence the restart.
        onFinished: ok => {
            root.checkInstall();
            if (ok)
                root.restart();
        }
    }

    /// "YYYY-MM-DD" -> parsed day document, or null for a day with no data. The null
    /// matters: it is what stops a missing day from being requested forever.
    property var history: ({})
    /// Dates currently being read, one FileView each. Assigned as a whole batch —
    /// the Instantiator rebuilds every delegate when this changes, so it must not be
    /// trimmed as individual days arrive.
    property var loadBatch: []
    property bool restarting: false

    readonly property bool phoneUsageEnabled: IiLinkService.usageEnabled && IiLinkService.hasPeers
    readonly property string phonePrefix: "phone:"
    property var phoneHistory: ({})
    property var phoneLoadBatch: []
    property var pendingPhoneDays: ({})
    property var phoneAppNames: ({})
    property var phoneIconPaths: ({})
    property bool _phoneIconsScanned: false
    property string _phoneIconsScanDir: ""
    property var _requestedPhoneIcons: ({})

    function isPhoneKey(key): bool {
        return String(key ?? "").startsWith(root.phonePrefix);
    }

    function phonePackage(key): string {
        return root.isPhoneKey(key) ? String(key).slice(root.phonePrefix.length) : "";
    }

    onPhoneUsageEnabledChanged: {
        if (!root.phoneUsageEnabled) {
            phoneCommitTimer.stop();
            root.pendingPhoneDays = ({});
            root.phoneLoadBatch = [];
            root.phoneHistory = ({});
            root.phoneAppNames = ({});
            root._requestedPhoneIcons = ({});
        }
    }

    readonly property string todayDate: root.dateKey(clock.date)

    function pad(n) {
        return n < 10 ? `0${n}` : `${n}`;
    }

    function dateKey(d) {
        return `${d.getFullYear()}-${root.pad(d.getMonth() + 1)}-${root.pad(d.getDate())}`;
    }

    /// The last `days` local dates, oldest first, ending today.
    function recentDates(days) {
        const base = clock.date;
        const out = [];
        for (let i = days - 1; i >= 0; i--) {
            out.push(root.dateKey(new Date(base.getFullYear(), base.getMonth(), base.getDate() - i)));
        }
        return out;
    }

    /**
     * Calendar periods, the unit the overlay navigates in.
     *
     * `granularity` is "day", "week" or "month" and `offset` counts backwards from
     * the current one: 0 is today / this week / this month, -1 the one before it.
     * Weeks and months are real calendar periods rather than a rolling window, so
     * that "the previous one" is the same seven days or the same month however long
     * ago it is asked about — which is what makes two periods comparable at all.
     */
    function periodStart(granularity, offset) {
        const base = clock.date;
        if (granularity === "week") {
            const dayOfWeek = base.getDay();
            const back = root.weekStartsMonday ? (dayOfWeek + 6) % 7 : dayOfWeek;
            return new Date(base.getFullYear(), base.getMonth(), base.getDate() - back + offset * 7);
        }
        if (granularity === "month") return new Date(base.getFullYear(), base.getMonth() + offset, 1);
        return new Date(base.getFullYear(), base.getMonth(), base.getDate() + offset);
    }

    function periodLength(granularity, start) {
        if (granularity === "week") return 7;
        if (granularity === "month") return new Date(start.getFullYear(), start.getMonth() + 1, 0).getDate();
        return 1;
    }

    /// The dates of a period, oldest first. Never runs past today: the month in
    /// progress ends where the data does rather than trailing empty columns for
    /// days that have not happened.
    function periodDates(granularity, offset) {
        const start = root.periodStart(granularity, offset);
        const length = root.periodLength(granularity, start);
        const out = [];
        for (let i = 0; i < length; i++) {
            const key = root.dateKey(new Date(start.getFullYear(), start.getMonth(), start.getDate() + i));
            if (key > root.todayDate) break;
            out.push(key);
        }
        return out;
    }

    /// Oldest date still on disk, mirroring the daemon's own cutoff so navigation
    /// stops where the files do instead of walking into a run of empty periods.
    function oldestDate() {
        const base = clock.date;
        const days = Math.max(1, root.retentionDays);
        const byDays = root.dateKey(new Date(base.getFullYear(), base.getMonth(), base.getDate() - days));
        if (root.retentionMode !== "previousMonth") return byDays;
        const firstOfPrevious = root.dateKey(new Date(base.getFullYear(), base.getMonth() - 1, 1));
        return byDays < firstOfPrevious ? byDays : firstOfPrevious;
    }

    /// Whether stepping one period further back would land on anything retention
    /// still holds.
    function hasEarlierPeriod(granularity, offset) {
        const dates = root.periodDates(granularity, offset - 1);
        if (dates.length === 0) return false;
        return dates[dates.length - 1] >= root.oldestDate();
    }

    /// "Today", "Last week", "August 2026" — what the period is called. The two
    /// most recent of each get a name rather than a date, since that is how they
    /// are asked for; anything older is spelled out.
    function periodLabel(granularity, offset) {
        const start = root.periodStart(granularity, offset);
        if (granularity === "day") {
            if (offset === 0) return Translation.tr("Today");
            if (offset === -1) return Translation.tr("Yesterday");
            return start.toLocaleDateString(Qt.locale(), "ddd d MMM");
        }
        if (granularity === "week") {
            if (offset === 0) return Translation.tr("This week");
            if (offset === -1) return Translation.tr("Last week");
            return Translation.tr("Week of %1").arg(start.toLocaleDateString(Qt.locale(), "d MMM"));
        }
        return start.toLocaleDateString(Qt.locale(), "MMMM yyyy");
    }

    /// The dates a period actually covers, for the line under its name. A named
    /// period says nothing about where it sits, and the current one is shorter than
    /// it looks — half of today is not in it yet.
    function periodRangeLabel(granularity, offset) {
        const dates = root.periodDates(granularity, offset);
        if (dates.length === 0) return "";
        const start = root.periodStart(granularity, offset);
        if (granularity === "day") return start.toLocaleDateString(Qt.locale(), "d MMMM yyyy");

        const last = dates[dates.length - 1].split("-");
        const end = new Date(parseInt(last[0]), parseInt(last[1]) - 1, parseInt(last[2]));
        const sameMonth = start.getMonth() === end.getMonth();
        const from = sameMonth ? `${start.getDate()}` : start.toLocaleDateString(Qt.locale(), "d MMM");
        return `${from} – ${end.toLocaleDateString(Qt.locale(), "d MMM")}`;
    }

    function parseDoc(text) {
        if (!text || text.length === 0) return null;
        try {
            const doc = JSON.parse(text);
            if (doc.v !== root.schema) {
                console.warn(`[AppStats] day file has schema ${doc.v}, expected ${root.schema}`);
                return null;
            }
            return doc;
        } catch (e) {
            console.warn("[AppStats] malformed day file:", e);
            return null;
        }
    }

    /// Parsed days not yet in `history`. Every assignment to `history` recomputes
    /// each summary and chart of the overlay, so a month opening one file at a time
    /// redid the whole month about thirty times over. Days are held here until the
    /// batch is in (or briefly, for a straggler) and land in one assignment.
    /// Mutated in place: nothing binds to it.
    property var pendingDays: ({})

    function storeDay(date, doc) {
        root.pendingDays[date] = doc;
        const outstanding = root.loadBatch.some(d => root.history[d] === undefined && !(d in root.pendingDays));
        if (!outstanding)
            root.commitDays();
        else if (!commitTimer.running)
            commitTimer.start();
    }

    function commitDays() {
        commitTimer.stop();
        const pending = root.pendingDays;
        if (Object.keys(pending).length === 0)
            return;
        root.pendingDays = ({});
        root.history = Object.assign({}, root.history, pending);
    }

    /// Fingerprint of the last today file stored, so an unchanged reread is dropped.
    property real todayHash: -1

    function textHash(text) {
        let hash = text.length;
        for (let i = 0; i < text.length; i++)
            hash = (hash * 31 + text.charCodeAt(i)) % 2147483647;
        return hash;
    }

    function isKnownDay(date) {
        return root.history[date] !== undefined || date in root.pendingDays;
    }

    /// Request whichever of `dates` is not cached yet. Today is excluded: it belongs
    /// to the watched view, which the sampler keeps current on its own.
    function ensureDates(dates) {
        if (root.phoneUsageEnabled)
            root.ensurePhoneDates(dates);
        const wanted = [];
        for (const date of dates) {
            if (date === root.todayDate) continue;
            if (root.isKnownDay(date)) continue;
            if (wanted.includes(date)) continue;
            wanted.push(date);
        }
        if (wanted.length === 0) return;
        // Days still in flight stay in the batch; dropping one cancels its read.
        for (const date of root.loadBatch) {
            if (!root.isKnownDay(date) && !wanted.includes(date)) wanted.push(date);
        }
        if (wanted.length === root.loadBatch.length && wanted.every(d => root.loadBatch.includes(d))) return;
        root.loadBatch = wanted;
    }

    function parsePhoneDoc(text) {
        if (!text || text.length === 0) return null;
        try {
            const doc = JSON.parse(text);
            if (!doc || !Array.isArray(doc.apps)) return null;
            return doc;
        } catch (e) {
            return null;
        }
    }

    function isKnownPhoneDay(date) {
        return root.phoneHistory[date] !== undefined || date in root.pendingPhoneDays;
    }

    function storePhoneDay(date, doc) {
        root.pendingPhoneDays[date] = doc;
        const outstanding = root.phoneLoadBatch.some(d => root.phoneHistory[d] === undefined && !(d in root.pendingPhoneDays));
        if (!outstanding)
            root.commitPhoneDays();
        else if (!phoneCommitTimer.running)
            phoneCommitTimer.start();
    }

    function commitPhoneDays() {
        phoneCommitTimer.stop();
        const pending = root.pendingPhoneDays;
        const keys = Object.keys(pending);
        if (keys.length === 0)
            return;
        root.pendingPhoneDays = ({});
        const nextNames = Object.assign({}, root.phoneAppNames);
        let namesChanged = false;
        for (const k of keys) {
            const doc = pending[k];
            if (!doc || !Array.isArray(doc.apps)) continue;
            for (const a of doc.apps) {
                if (a?.pkg && a?.name && nextNames[a.pkg] !== a.name) {
                    nextNames[a.pkg] = a.name;
                    namesChanged = true;
                }
            }
        }
        if (namesChanged)
            root.phoneAppNames = nextNames;
        root.phoneHistory = Object.assign({}, root.phoneHistory, pending);
        root._syncPhoneIcons();
    }

    function ensurePhoneDates(dates) {
        if (!root.phoneUsageEnabled) return;
        const wanted = [];
        for (const date of dates) {
            if (date === root.todayDate) continue;
            if (root.isKnownPhoneDay(date)) continue;
            if (wanted.includes(date)) continue;
            wanted.push(date);
        }
        if (wanted.length === 0) return;
        for (const date of root.phoneLoadBatch) {
            if (!root.isKnownPhoneDay(date) && !wanted.includes(date)) wanted.push(date);
        }
        if (wanted.length === root.phoneLoadBatch.length && wanted.every(d => root.phoneLoadBatch.includes(d))) return;
        root.phoneLoadBatch = wanted;
    }

    function _syncPhoneIcons() {
        if (!root.phoneUsageEnabled) return;
        const dir = IiLinkService.activeLauncherIconDir();
        if (dir === "") return;
        if (!root._phoneIconsScanned || root._phoneIconsScanDir !== dir) {
            if (!phoneIconScan.running) {
                root._phoneIconsScanDir = dir;
                phoneIconScan.command = ["sh", "-c", 'ls -1 -- "$1" 2>/dev/null || true', "sh", dir];
                phoneIconScan.running = true;
            }
            return;
        }
        const missing = [];
        for (const pkg of Object.keys(root.phoneAppNames)) {
            if (root.phoneIconPaths[pkg] || PhoneAppIconService.iconFor(pkg) || root._requestedPhoneIcons[pkg])
                continue;
            root._requestedPhoneIcons[pkg] = true;
            missing.push(pkg);
        }
        if (missing.length > 0)
            IiLinkService.requestLauncherIcons(missing);
    }

    /// Ask the sampler to write the day file now, so the overlay opens on data that
    /// is seconds old rather than up to `flushMs` old.
    function refresh() {
        if (root.phoneUsageEnabled) {
            IiLinkService.requestPhoneUsage();
            phoneTodayView.reload();
        }
        if (sampler.running) {
            sampler.write(`${JSON.stringify({
                t: "flush"
            })}\n`);
            // On a cold shell the day file did not exist when the view was set up, and
            // FileView cannot watch a path that is not there — nothing would tell us the
            // flush landed, and the overlay would sit empty until the retry came round.
            reloadTimer.restart();
            return;
        }
        todayView.reload();
    }

    /// Days on disk and the bytes they take, or -1 until asked for. Measured with a
    /// shell rather than a FolderListModel: the settings page wants a size as well
    /// as a count, and nothing else in the shell needs either.
    property int storedDays: -1
    property real storedBytes: -1

    function measureStorage() {
        storageProcess.running = false;
        storageProcess.running = true;
    }

    /// Delete every day file, keeping whatever the sampler has in memory — the next
    /// flush writes today's again. Nothing here asks for confirmation; the caller does.
    function clearHistory() {
        Quickshell.execDetached(["sh", "-c", `rm -f -- "${root.stateDir}"/*.json`]);
        commitTimer.stop();
        root.pendingDays = ({});
        root.todayHash = -1;
        root.history = ({});
        root.loadBatch = [];
        clearTimer.restart();
    }

    /// Releases memory cached for historical day files back to the JS garbage collector.
    function releaseCache() {
        commitTimer.stop();
        root.deviceHoursCache.owner = null;
        root.deviceHoursCache.table = ({});
        root.pendingDays = ({});
        root.loadBatch = [];
        // Today stays: the screen-time limits read it continuously, and dropping it
        // would zero every limit until the next flush came round.
        const today = root.history[root.todayDate];
        const kept = ({});
        if (today !== undefined)
            kept[root.todayDate] = today;
        else
            root.todayHash = -1;
        root.history = kept;

        phoneCommitTimer.stop();
        root.pendingPhoneDays = ({});
        root.phoneLoadBatch = [];
        const phoneToday = root.phoneHistory[root.todayDate];
        const keptPhone = ({});
        if (phoneToday !== undefined)
            keptPhone[root.todayDate] = phoneToday;
        root.phoneHistory = keptPhone;
    }

    function openStateDir() {
        Quickshell.execDetached(["xdg-open", root.stateDir]);
    }

    /// What the install screen is answering: is there a binary to run, and can this
    /// user read the energy counters. Both are one-shot filesystem tests, run at
    /// startup and again whenever the overlay opens, so building the daemon while the
    /// shell is up is picked up without a reload.
    function checkInstall() {
        installProbe.running = false;
        installProbe.running = true;
    }

    function pushState() {
        if (!sampler.running) return;
        sampler.write(`${JSON.stringify({
            t: "state",
            locked: GlobalStates.screenLocked,
            idle: idleMonitor.enabled && idleMonitor.isIdle
        })}\n`);
    }

    /// Sampler flags are read once at startup, so a settings change has to relaunch it.
    function restart() {
        root.restarting = true;
        restartTimer.restart();
    }

    function handleLine(line) {
        if (!line || line.length === 0) return;
        let msg;
        try {
            msg = JSON.parse(line);
        } catch (e) {
            console.warn("[AppStats] unparseable line:", line);
            return;
        }

        switch (msg.t) {
        case "ready":
            root.source = msg.src ?? "";
            root.netMode = msg.netMode ?? "";
            root.netError = msg.netError ?? "";
            root.running = true;
            root.pushState();
            break;
        case "sample":
            root.lastSample = msg;
            // A sampler built before it counted data never sends these, which is the
            // only way to tell "no traffic" apart from "not looking".
            root.samplerCountsNetwork = msg.sysRx !== undefined;
            if (msg.netMode !== undefined) {
                root.netMode = msg.netMode;
                root.netError = msg.netError ?? "";
            }
            break;
        case "flush":
            todayView.reload();
            break;
        }
    }

    function blankRecord(key, exe, headless) {
        return {
            key: key,
            exe: exe ?? "",
            headless: headless ?? false,
            fg: 0,
            bg: 0,
            focus: 0,
            cpu: 0,
            gpu: 0,
            ramAvg: 0,
            ramPeak: 0,
            mjFg: 0,
            mjBg: 0,
            launches: 0,
            sessions: 0,
            netRx: 0,
            netTx: 0,
            netBg: 0,
            hourCount: 0
        };
    }

    function addTuple(rec, t, fields) {
        const f = fields ?? root.field;
        rec.fg += t[f.fg] ?? 0;
        rec.bg += t[f.bg] ?? 0;
        rec.focus += t[f.focus] ?? 0;
        rec.cpu += t[f.cpu] ?? 0;
        rec.gpu += t[f.gpu] ?? 0;
        rec.mjFg += t[f.mjFg] ?? 0;
        rec.mjBg += t[f.mjBg] ?? 0;
        rec.launches += t[f.launches] ?? 0;
        rec.sessions += t[f.sessions] ?? 0;
        rec.netRx += t[f.netRx] ?? 0;
        rec.netTx += t[f.netTx] ?? 0;
        rec.netBg += t[f.netBg] ?? 0;
        rec.ramPeak = Math.max(rec.ramPeak, t[f.ramPeak] ?? 0);
        // Each stored hour already holds a mean; averaging those means weights every
        // hour equally, so a partial hour counts as much as a full one. Close enough
        // for a memory figure, and far cheaper than keeping per-sample counts on disk.
        const avg = t[f.ramAvg] ?? 0;
        if (avg > 0) {
            rec.ramAvg += avg;
            rec.hourCount += 1;
        }
    }

    /**
     * Sum stored hours into one record per app across `dates`.
     *
     * `opts`: `{ headless: bool, hourFrom: int, hourTo: int }` — `headless` defaults
     * to the `showHeadless` setting, the hour bounds to the whole day.
     *
     * Returns `{ apps, system, totals }`, apps sorted by foreground time descending.
     * The unattributed remainder is kept out of `apps` and returned as `system`;
     * it is not an application and would otherwise top every chart.
     */
    function summarize(dates, opts) {
        const o = opts ?? {};
        const from = o.hourFrom ?? 0;
        const to = o.hourTo ?? 23;
        const wantHeadless = o.headless ?? root.showHeadless;
        const source = o.source ?? "pc";
        const includePc = source === "pc" || source === "all";
        const includePhone = root.phoneUsageEnabled && (source === "phone" || source === "all");

        const byKey = ({});
        const systemKey = root.systemKey;
        const system = root.blankRecord(systemKey, systemKey, true);
        // A month is tens of thousands of stored hours, and this runs on every
        // history update of an open overlay: property reads are hoisted out of the
        // loop, and the hour key is only parsed when a range was actually asked for.
        const history = root.history;
        const phoneHistory = root.phoneHistory;
        const f = root.field;
        const wholeDay = from <= 0 && to >= 23;
        const clampFrom = Math.max(0, from);
        const clampTo = Math.min(23, to);

        for (const date of dates) {
            if (includePc) {
                const apps = history[date]?.apps;
                if (apps) {
                    for (const key in apps) {
                        const rec = apps[key];
                        let target = system;
                        if (key !== systemKey) {
                            target = byKey[key];
                            if (!target)
                                target = byKey[key] = root.blankRecord(key, rec.exe, rec.headless);
                        }
                        const hours = rec.h;
                        for (const hour in hours) {
                            if (!wholeDay) {
                                const h = parseInt(hour);
                                if (h < from || h > to) continue;
                            }
                            root.addTuple(target, hours[hour], f);
                        }
                    }
                }
            }
            if (includePhone) {
                const phoneApps = phoneHistory[date]?.apps;
                if (phoneApps) {
                    for (const a of phoneApps) {
                        if (!a?.pkg) continue;
                        const key = `${root.phonePrefix}${a.pkg}`;
                        let target = byKey[key];
                        if (!target) {
                            target = byKey[key] = root.blankRecord(key, "", false);
                            target.isPhone = true;
                        }
                        const hArr = a.h ?? [];
                        for (let hr = clampFrom; hr <= clampTo; hr++) {
                            const sec = hArr[hr] ?? 0;
                            if (sec > 0) {
                                target.fg += sec;
                                target.focus += sec;
                            }
                        }
                    }
                }
            }
        }

        const totals = root.blankRecord("", "", false);
        const list = [];
        for (const key in byKey) {
            const rec = byKey[key];
            rec.ramAvg = rec.hourCount > 0 ? Math.round(rec.ramAvg / rec.hourCount) : 0;
            rec.wh = root.wh(rec.mjFg + rec.mjBg);
            if (rec.headless && !wantHeadless) {
                // Hiding services hides their rows, not the power they drew. Their
                // energy joins the unattributed remainder so the total stays equal
                // to what the package meter actually measured, and equal to the sum
                // of the rows on screen.
                system.mjFg += rec.mjFg;
                system.mjBg += rec.mjBg;
                // Their data likewise, so the device total does not shrink with the filter.
                system.netRx += rec.netRx;
                system.netTx += rec.netTx;
                continue;
            }
            list.push(rec);
            root.addTotals(totals, rec);
        }
        system.ramAvg = 0;
        system.wh = root.wh(system.mjFg + system.mjBg);

        list.sort((a, b) => b.fg - a.fg || b.bg - a.bg);
        return {
            apps: list,
            system: system,
            totals: totals
        };
    }

    function addTotals(totals, rec) {
        totals.fg += rec.fg;
        totals.bg += rec.bg;
        totals.focus += rec.focus;
        totals.cpu += rec.cpu;
        totals.gpu += rec.gpu;
        totals.mjFg += rec.mjFg;
        totals.mjBg += rec.mjBg;
        totals.launches += rec.launches;
        totals.sessions += rec.sessions;
        totals.netRx += rec.netRx;
        totals.netTx += rec.netTx;
        totals.netBg += rec.netBg;
        totals.ramPeak = Math.max(totals.ramPeak, rec.ramPeak);
        totals.wh = root.wh(totals.mjFg + totals.mjBg);
    }

    /// Whether an app key contributes to a series asked for `key`. A null `key` sums
    /// the apps and leaves out the unattributed remainder; naming `systemKey` asks
    /// for that row alone, which is how screen time is read without counting two
    /// windows visible at once twice.
    function inSeries(appKey, rec, key) {
        if (key) return appKey === key;
        if (appKey === root.systemKey) return false;
        return !rec.headless || root.showHeadless;
    }

    /**
     * One field per hour of day (24 entries) for a single date, read off the device
     * row rather than summed over the apps — two windows on screen at once are two
     * apps' worth of foreground time but still only one hour of screen time.
     *
     * Hours the sampler recorded before it counted device time hold nothing there,
     * and fall back to the app sum. That overstates any such hour that had two
     * windows up, but a hole in the middle of the day would be worse. The fallback
     * is decided per hour and not per day, so one hour of real device time cannot
     * blank out the rest of the day around it.
     */
    /// deviceHours() results for the `history` object they were computed from. The
    /// chart, the screen-time card and the comparison each ask for the same days;
    /// a new `history` (or headless setting) discards the whole table. Mutated in
    /// place, never reassigned: the bindings that call this must not be notified.
    readonly property var deviceHoursCache: ({ owner: null, ownerPhone: null, table: ({}) })

    function deviceHours(date, fieldName, source) {
        const effSource = (root.phoneUsageEnabled && source) ? source : "pc";
        const history = root.history;
        const phoneHistory = root.phoneHistory;
        const cacheKey = `${date}|${fieldName}|${root.showHeadless}|${effSource}`;
        const cache = root.deviceHoursCache;
        if (cache.owner !== history || cache.ownerPhone !== phoneHistory) {
            cache.owner = history;
            cache.ownerPhone = phoneHistory;
            cache.table = ({});
        }
        let hours = cache.table[cacheKey];
        if (!hours) {
            hours = root.computeDeviceHours(date, fieldName, effSource);
            cache.table[cacheKey] = hours;
        }
        // Callers may keep or reshape the series; the cached one stays untouched.
        return hours.slice();
    }

    function computePhoneDeviceHours(date, fieldName) {
        const out = new Array(24).fill(0);
        if (fieldName !== "fg" && fieldName !== "focus")
            return out;
        const doc = root.phoneHistory[date];
        if (!doc)
            return out;
        const rawSessions = Array.isArray(doc.sessions) ? doc.sessions : [];
        if (rawSessions.length > 0) {
            const parts = date.split("-");
            const y = parseInt(parts[0]);
            const m = parseInt(parts[1]) - 1;
            const d = parseInt(parts[2]);
            const sorted = rawSessions
                .filter(s => Array.isArray(s) && s.length >= 2 && s[1] > s[0])
                .map(s => [Number(s[0]), Number(s[1])])
                .sort((a, b) => a[0] - b[0]);
            const merged = [];
            for (const iv of sorted) {
                if (merged.length > 0 && iv[0] <= merged[merged.length - 1][1])
                    merged[merged.length - 1][1] = Math.max(merged[merged.length - 1][1], iv[1]);
                else
                    merged.push([iv[0], iv[1]]);
            }
            for (let hr = 0; hr < 24; hr++) {
                const hrStart = new Date(y, m, d, hr, 0, 0, 0).getTime();
                const hrEnd = new Date(y, m, d, hr + 1, 0, 0, 0).getTime();
                let ms = 0;
                for (const iv of merged) {
                    if (iv[1] <= hrStart) continue;
                    if (iv[0] >= hrEnd) break;
                    ms += Math.min(hrEnd, iv[1]) - Math.max(hrStart, iv[0]);
                }
                out[hr] = Math.min(3600, Math.round(ms / 1000));
            }
        }
        const fallback = new Array(24).fill(0);
        for (const a of (doc.apps ?? [])) {
            const hArr = a.h ?? [];
            for (let hr = 0; hr < 24; hr++)
                fallback[hr] += hArr[hr] ?? 0;
        }
        return out.map((value, hour) => value > 0 ? value : Math.min(3600, fallback[hour]));
    }

    function computeDeviceHours(date, fieldName, source) {
        const effSource = source ?? "pc";
        const idx = root.field[fieldName];
        const pcHours = new Array(24).fill(0);
        if (effSource === "pc" || effSource === "all") {
            const apps = root.history[date]?.apps;
            if (apps) {
                const fallback = new Array(24).fill(0);
                for (const appKey in apps) {
                    const rec = apps[appKey];
                    const isSystem = appKey === root.systemKey;
                    if (!isSystem && rec.headless && !root.showHeadless) continue;
                    const target = isSystem ? pcHours : fallback;
                    for (const hour in rec.h) target[parseInt(hour)] += rec.h[hour][idx] ?? 0;
                }
                for (let hr = 0; hr < 24; hr++) {
                    if (pcHours[hr] <= 0) pcHours[hr] = fallback[hr];
                }
            }
        }
        if (effSource === "phone")
            return root.computePhoneDeviceHours(date, fieldName);
        if (effSource === "all" && root.phoneUsageEnabled) {
            const phone = root.computePhoneDeviceHours(date, fieldName);
            for (let hr = 0; hr < 24; hr++)
                pcHours[hr] += phone[hr];
        }
        return pcHours;
    }

    /// Package energy per hour of `date` in mWh (24 entries): every row's watt-hours,
    /// headless or not, which together are the RAPL package counter for that hour.
    /// Shares `deviceHoursCache`, so a month of battery buckets walks each day once.
    function packageHours(date) {
        const history = root.history;
        const cacheKey = `${date}|pkg`;
        const cache = root.deviceHoursCache;
        if (cache.owner !== history) {
            cache.owner = history;
            cache.table = ({});
        }
        let hours = cache.table[cacheKey];
        if (!hours) {
            hours = new Array(24).fill(0);
            const apps = history[date]?.apps;
            const f = root.field;
            for (const appKey in apps ?? {}) {
                const rec = apps[appKey];
                for (const hour in rec.h) {
                    const t = rec.h[hour];
                    // Millijoules to milliwatt-hours.
                    hours[parseInt(hour)] += ((t[f.mjFg] ?? 0) + (t[f.mjBg] ?? 0)) / 3600;
                }
            }
            cache.table[cacheKey] = hours;
        }
        return hours;
    }

    /**
     * The device's TCP data per hour of `date` in KiB: `{ rx, tx, matched }`, 24
     * entries each. `rx`/`tx` are every row together — apps, hidden services and the
     * unattributed remainder — which is what the physical interfaces carried;
     * `matched` is the part (both directions) some process was credited with.
     * Shares `deviceHoursCache`.
     */
    function networkHours(date) {
        const history = root.history;
        const cacheKey = `${date}|net`;
        const cache = root.deviceHoursCache;
        if (cache.owner !== history) {
            cache.owner = history;
            cache.table = ({});
        }
        let hours = cache.table[cacheKey];
        if (!hours) {
            hours = {
                rx: new Array(24).fill(0),
                tx: new Array(24).fill(0),
                matched: new Array(24).fill(0)
            };
            const apps = history[date]?.apps;
            const f = root.field;
            for (const appKey in apps ?? {}) {
                const rec = apps[appKey];
                const isSystem = appKey === root.systemKey;
                for (const hour in rec.h) {
                    const t = rec.h[hour];
                    const rx = t[f.netRx] ?? 0;
                    const tx = t[f.netTx] ?? 0;
                    if (rx + tx === 0) continue;
                    const index = parseInt(hour);
                    hours.rx[index] += rx;
                    hours.tx[index] += tx;
                    if (!isSystem) hours.matched[index] += rx + tx;
                }
            }
            cache.table[cacheKey] = hours;
        }
        return hours;
    }

    /// `networkHours` rolled into one `{ rx, tx, matched }` per date, parallel to `dates`.
    function networkDaily(dates) {
        return dates.map(date => {
            const hours = root.networkHours(date);
            const sum = values => values.reduce((total, value) => total + value, 0);
            return {
                rx: sum(hours.rx),
                tx: sum(hours.tx),
                matched: sum(hours.matched)
            };
        });
    }

    /// One field summed per hour of day (24 entries) across `dates`.
    function hourlySeries(dates, fieldName, key, source) {
        const idx = root.field[fieldName];
        const out = new Array(24).fill(0);
        const effSource = (root.phoneUsageEnabled && source) ? source : "pc";
        const isPhoneTarget = root.isPhoneKey(key);
        const wantPc = !isPhoneTarget && (key ? true : effSource !== "phone");
        const wantPhone = root.phoneUsageEnabled
            && (fieldName === "fg" || fieldName === "focus")
            && (isPhoneTarget || (!key && effSource !== "pc"));
        const targetPkg = isPhoneTarget ? root.phonePackage(key) : "";

        for (const date of dates) {
            if (wantPc) {
                const apps = root.history[date]?.apps;
                if (apps) {
                    for (const appKey in apps) {
                        const rec = apps[appKey];
                        if (!root.inSeries(appKey, rec, key)) continue;
                        for (const hour in rec.h) out[parseInt(hour)] += rec.h[hour][idx] ?? 0;
                    }
                }
            }
            if (wantPhone) {
                const phoneApps = root.phoneHistory[date]?.apps;
                if (phoneApps) {
                    for (const a of phoneApps) {
                        if (isPhoneTarget && a.pkg !== targetPkg) continue;
                        const hArr = a.h ?? [];
                        for (let hr = 0; hr < 24; hr++) out[hr] += hArr[hr] ?? 0;
                    }
                }
            }
        }
        return out;
    }

    /// One field summed per date, parallel to `dates`. Same selection as above.
    function dailySeries(dates, fieldName, key, source) {
        const idx = root.field[fieldName];
        const effSource = (root.phoneUsageEnabled && source) ? source : "pc";
        const isPhoneTarget = root.isPhoneKey(key);
        const wantPc = !isPhoneTarget && (key ? true : effSource !== "phone");
        const wantPhone = root.phoneUsageEnabled
            && (fieldName === "fg" || fieldName === "focus")
            && (isPhoneTarget || (!key && effSource !== "pc"));
        const targetPkg = isPhoneTarget ? root.phonePackage(key) : "";

        return dates.map(date => {
            let sum = 0;
            if (wantPc) {
                const apps = root.history[date]?.apps;
                if (apps) {
                    for (const appKey in apps) {
                        const rec = apps[appKey];
                        if (!root.inSeries(appKey, rec, key)) continue;
                        for (const hour in rec.h) sum += rec.h[hour][idx] ?? 0;
                    }
                }
            }
            if (wantPhone) {
                const phoneApps = root.phoneHistory[date]?.apps;
                if (phoneApps) {
                    for (const a of phoneApps) {
                        if (isPhoneTarget && a.pkg !== targetPkg) continue;
                        const hArr = a.h ?? [];
                        for (let hr = 0; hr < 24; hr++) sum += hArr[hr] ?? 0;
                    }
                }
            }
            return sum;
        });
    }

    /**
     * The battery's own hours for one date: 24 entries, null where nothing was
     * recorded.
     *
     * Kept in a section of its own rather than as another app row, because it is a
     * level as well as an amount — the day view has to know where each hour opened
     * and closed, which no tuple of totals can say. A day file written before the
     * sampler knew about batteries simply has no section, and reads as a day with
     * no battery history rather than as a day at zero percent.
     */
    function batteryHours(date) {
        const stored = root.history[date]?.bat?.h;
        const out = new Array(24).fill(null);
        if (!stored) return out;
        const pkg = root.packageHours(date);
        for (const hour in stored) {
            const index = parseInt(hour);
            const t = stored[hour];
            if (!t || !(index >= 0 && index < 24)) continue;
            const offAc = t[6] ?? 0;
            const charging = t[7] ?? 0;
            const onAc = t[8] ?? 0;
            const awake = offAc + charging + onAc;
            out[index] = {
                // Tenths of a percent on disk; percent everywhere above this line.
                start: (t[0] ?? 0) / 10,
                end: (t[1] ?? 0) / 10,
                low: (t[2] ?? 0) / 10,
                high: (t[3] ?? 0) / 10,
                outMwh: t[4] ?? 0,
                inMwh: t[5] ?? 0,
                offAc: offAc,
                charging: charging,
                onAc: onAc,
                pkgMwh: pkg[index],
                // The package energy that fell in the plugged-in part of the hour, split
                // by time: the pack says nothing about draw there, the package still does.
                acPkgMwh: awake > 0 ? pkg[index] * (charging + onAc) / awake : 0
            };
        }
        return out;
    }

    /// The fortnight the plugged-in draw estimate learns from, whichever period is on
    /// screen; the battery page loads it alongside its own.
    readonly property var calibrationDates: {
        const today = new Date(`${root.todayDate}T12:00:00`);
        const out = [];
        for (let i = 13; i >= 0; i--)
            out.push(root.dateKey(new Date(today.getFullYear(), today.getMonth(), today.getDate() - i)));
        return out;
    }

    /**
     * What the machine draws beyond the RAPL package — screen, radios, SSD — in
     * watts, learned from hours spent wholly on battery, where the pack measures the
     * whole and RAPL the package. The median, so one hour at full brightness or with
     * the radios asleep does not set it.
     *
     * On AC nothing measures the whole: the pack reads zero and the adapter exposes
     * only whether it is plugged in. This is what turns the package draw there into
     * an estimate of the machine's. NaN without RAPL (the package figures would then
     * be battery drain themselves, zero on AC) or without a battery hour to learn from.
     */
    readonly property real platformWatts: {
        root.history;
        if (root.source !== "rapl")
            return NaN;
        const samples = [];
        for (const date of root.calibrationDates) {
            for (const bucket of root.batteryHours(date)) {
                if (!bucket || bucket.outMwh <= 0) continue;
                const awake = bucket.offAc + bucket.charging + bucket.onAc;
                if (bucket.offAc < 900 || bucket.offAc < awake * 0.9) continue;
                // Milliwatt-hours over seconds, into watts.
                samples.push(bucket.outMwh * 3.6 / bucket.offAc - bucket.pkgMwh * 3.6 / awake);
            }
        }
        if (samples.length === 0)
            return NaN;
        samples.sort((a, b) => a - b);
        const mid = Math.floor(samples.length / 2);
        const median = samples.length % 2 ? samples[mid] : (samples[mid - 1] + samples[mid]) / 2;
        return Math.max(0, median);
    }

    /**
     * Mean draw over a battery bucket (an hour, or a rollup of them), in watts:
     * `{ watts, estimated }`, watts NaN when nothing can be said. Time on battery is
     * the pack's own measurement; time plugged in is the package draw plus
     * `platformWatts`, which is what `estimated` flags once it is the larger share.
     */
    function drawWatts(bucket) {
        const none = { watts: NaN, estimated: false };
        if (!bucket)
            return none;
        const acSecs = (bucket.charging ?? 0) + (bucket.onAc ?? 0);
        const awake = (bucket.offAc ?? 0) + acSecs;
        if (awake <= 0)
            return none;
        let mwh = bucket.outMwh ?? 0;
        if (acSecs > 0) {
            if (isNaN(root.platformWatts)) {
                if (bucket.offAc <= 0)
                    return none;
                // No estimate to offer: the battery part alone.
                return { watts: mwh * 3.6 / bucket.offAc, estimated: false };
            }
            mwh += (bucket.acPkgMwh ?? 0) + root.platformWatts * acSecs / 3.6;
        }
        return { watts: mwh * 3.6 / awake, estimated: acSecs > bucket.offAc };
    }

    /// Capacity of a full pack in mWh, as measured on `date`. Zero for a day with
    /// no battery section.
    function batteryFull(date) {
        return root.history[date]?.bat?.full ?? 0;
    }

    /**
     * Every recorded battery hour across `dates`, rolled into one figure set.
     * `opts.hourFrom` / `opts.hourTo` narrow it to part of a single day.
     *
     * `hours` is the count of hours that hold anything at all: it is what tells a
     * period the sampler never watched from one where the machine sat untouched,
     * and both look identical in the totals.
     */
    function batteryRollup(dates, opts) {
        const from = opts?.hourFrom ?? 0;
        const to = opts?.hourTo ?? 23;
        const acc = {
            outMwh: 0,
            inMwh: 0,
            offAc: 0,
            charging: 0,
            onAc: 0,
            pkgMwh: 0,
            acPkgMwh: 0,
            low: NaN,
            high: NaN,
            first: NaN,
            last: NaN,
            hours: 0,
            fullMwh: 0
        };
        for (const date of dates) {
            const hours = root.batteryHours(date);
            acc.fullMwh = Math.max(acc.fullMwh, root.batteryFull(date));
            for (let hour = from; hour <= to; hour++) {
                const bucket = hours[hour];
                if (!bucket) continue;
                acc.outMwh += bucket.outMwh;
                acc.inMwh += bucket.inMwh;
                acc.offAc += bucket.offAc;
                acc.charging += bucket.charging;
                acc.onAc += bucket.onAc;
                acc.pkgMwh += bucket.pkgMwh;
                acc.acPkgMwh += bucket.acPkgMwh;
                acc.low = isNaN(acc.low) ? bucket.low : Math.min(acc.low, bucket.low);
                acc.high = isNaN(acc.high) ? bucket.high : Math.max(acc.high, bucket.high);
                if (isNaN(acc.first)) acc.first = bucket.start;
                acc.last = bucket.end;
                acc.hours++;
            }
        }
        return acc;
    }

    /// One rollup per date, parallel to `dates`, for the week and month views.
    function batteryDaily(dates) {
        return dates.map(date => root.batteryRollup([date]));
    }

    function wh(mj) {
        return mj / 3600000;
    }

    readonly property QtObject _desktopEntries: PanelSchedule.afterFirstPaint ? DesktopEntries : null
    property int _desktopEntryRevision: 0

    Connections {
        target: root._desktopEntries
        function onApplicationsChanged() {
            root._desktopEntryRevision++;
        }
    }

    function entryFor(key) {
        // Rules may need a fallback label before the bar paints. Bindings
        // then update when the gate opens and when Quickshell publishes the
        // index, since the first lookup can still see an empty index.
        if (!key || key === root.systemKey || !root._desktopEntries)
            return null;
        root._desktopEntryRevision;
        return root._desktopEntries.heuristicLookup(key) ?? root._desktopEntries.byId(key) ?? null;
    }

    function displayName(key) {
        if (key === root.systemKey) return Translation.tr("System");
        if (root.isPhoneKey(key)) {
            const pkg = root.phonePackage(key);
            return root.phoneAppNames[pkg] || pkg.split(".").pop() || pkg;
        }
        const name = root.entryFor(key)?.name;
        if (name) return name;
        // A headless daemon, or a window class matching no desktop entry. Its own
        // name still reads better than the raw class string.
        return key.replace(/[-_.]+/g, " ").replace(/\b\w/g, c => c.toUpperCase());
    }

    /// Icon theme name for an app key, or "" when nothing matches — headless daemons
    /// and the system row have no desktop entry, and the caller should fall back to
    /// a material symbol rather than showing a broken image.
    ///
    /// The desktop entry is asked first, so an app resolves its icon through the same
    /// lookup that gave it its name. The heuristic guess alone disagrees with that
    /// lookup often enough to matter: it finds no icon for `brave-browser` while the
    /// entry it takes its name from sits right there.
    function iconFor(key) {
        if (key === root.systemKey) return "";
        if (root.isPhoneKey(key)) {
            const pkg = root.phonePackage(key);
            return root.phoneIconPaths[pkg] || PhoneAppIconService.iconFor(pkg) || "";
        }
        const entryIcon = root.entryFor(key)?.icon;
        if (entryIcon) return entryIcon;
        const icon = AppSearch.guessIcon(key);
        return (icon === "application-x-executable" || icon === "image-missing") ? "" : icon;
    }

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    // Wayland reports idleness; nothing else in the shell does. Without this the
    // daemon would keep crediting foreground time to whatever was left on screen.
    IdleMonitor {
        id: idleMonitor
        enabled: root.enabled && root.idleTimeout > 0
        timeout: root.idleTimeout
        respectInhibitors: true
        onIsIdleChanged: root.pushState()
    }

    Connections {
        target: GlobalStates

        function onScreenLockedChanged() {
            root.pushState();
        }
    }

    Timer {
        id: restartTimer
        interval: 200
        onTriggered: root.restarting = false
    }

    // The sampler writes its first day file one flush interval after launch, and
    // FileView cannot watch a path that does not exist yet. Only worth retrying while
    // there is a sampler that could still write it — without a binary the file is
    // never coming, and the retry would otherwise run for the life of the session.
    // The interval backs off so a sampler that keeps failing does not poll at full rate
    // forever, but stays short enough that a first flush is picked up soon after it lands.
    Timer {
        id: todayRetryTimer
        interval: 5000
        repeat: true
        running: root.enabled && root.binaryPresent && root.history[root.todayDate] === null
        onRunningChanged: if (running) interval = 5000
        onTriggered: {
            todayView.reload();
            interval = Math.min(interval * 2, 30000);
        }
    }

    Timer {
        id: commitTimer
        interval: 100
        onTriggered: root.commitDays()
    }

    Timer {
        id: phoneCommitTimer
        interval: 100
        onTriggered: root.commitPhoneDays()
    }

    Connections {
        target: IiLinkService

        function onPhoneUsageUpdated(dates, _sessionsByDate) {
            if (!root.phoneUsageEnabled) return;
            const list = Array.isArray(dates) ? dates : [];
            if (list.includes(root.todayDate))
                phoneTodayView.reload();
            const reload = [];
            let evicted = false;
            const next = Object.assign({}, root.phoneHistory);
            for (const d of list) {
                if (d === root.todayDate) continue;
                if (next[d] !== undefined) {
                    delete next[d];
                    evicted = true;
                    reload.push(d);
                }
            }
            if (evicted) {
                root.phoneHistory = next;
                root.ensurePhoneDates(reload);
            }
        }

        function onLauncherIconReady(pkg, path) {
            if (!root.phoneUsageEnabled || !pkg || !path) return;
            const next = Object.assign({}, root.phoneIconPaths);
            next[pkg] = path;
            root.phoneIconPaths = next;
        }

        function onLauncherIconDevChanged() {
            if (root.phoneUsageEnabled && IiLinkService.launcherIconDev !== "")
                root._syncPhoneIcons();
        }
    }

    Process {
        id: phoneIconScan
        stdout: StdioCollector {
            onStreamFinished: {
                const dir = root._phoneIconsScanDir;
                const next = Object.assign({}, root.phoneIconPaths);
                for (const line of String(this.text ?? "").split("\n")) {
                    const name = line.trim();
                    if (!name.endsWith(".png")) continue;
                    const pkg = name.slice(0, -4);
                    if (pkg !== "")
                        next[pkg] = `${dir}/${name}`;
                }
                root._phoneIconsScanned = true;
                root.phoneIconPaths = next;
                root._syncPhoneIcons();
            }
        }
    }

    // Long enough for the flush asked for by refresh() to land inside it: its
    // file change then restarts this instead of costing a second reload, and
    // each reload of today recomputes every figure of an open overlay.
    Timer {
        id: reloadTimer
        interval: 500
        onTriggered: todayView.reload()
    }

    // The unlink is detached, so the count that follows it has to wait for the
    // filesystem rather than for the call to return.
    Timer {
        id: clearTimer
        interval: 400
        onTriggered: {
            todayView.reload();
            root.measureStorage();
        }
    }

    Component.onCompleted: root.checkInstall()

    Process {
        id: installProbe
        command: ["sh", "-c", `b=0; [ -x "${root.binaryPath}" ] && b=1; r=2; for f in /sys/class/powercap/intel-rapl:*/energy_uj; do [ -e "$f" ] || continue; if head -c1 "$f" >/dev/null 2>&1; then r=1; else r=0; fi; break; done; n=0; [ -e "${root.netHelperPath}" ] && n=1; printf '%s %s %s' "$b" "$r" "$n"`]

        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split(/\s+/);
                // The sampler launches off this, so a binary that appeared while the
                // shell was up — one just built — starts collecting on its own.
                root.binaryPresent = parts[0] === "1";
                root.raplState = parseInt(parts[1]);
                root.netHelperInstalled = parts[2] === "1";
                root.probed = true;
            }
        }
    }

    Process {
        id: storageProcess
        command: ["sh", "-c", `printf '%s %s' "$(ls -1 "${root.stateDir}"/*.json 2>/dev/null | wc -l)" "$(du -sb "${root.stateDir}" 2>/dev/null | cut -f1)"`]

        stdout: StdioCollector {
            onStreamFinished: {
                const parts = text.trim().split(/\s+/);
                root.storedDays = parseInt(parts[0]) || 0;
                root.storedBytes = parseInt(parts[1]) || 0;
            }
        }
    }

    FileView {
        id: todayView
        path: `${root.stateDir}/${root.todayDate}.json`
        watchChanges: true
        // A day file that does not exist yet is the normal state before the first
        // flush, and the permanent state where the sampler was never built. Neither
        // is worth a warning per retry.
        printErrors: false

        onFileChanged: reloadTimer.restart()
        onLoaded: {
            // The sampler's flush reply and the watcher both reload the same
            // write; a second identical copy would still recompute every figure.
            const text = todayView.text();
            const hash = root.textHash(text);
            if (hash === root.todayHash && root.history[root.todayDate] !== undefined)
                return;
            root.todayHash = hash;
            root.storeDay(root.todayDate, root.parseDoc(text));
        }
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound) root.storeDay(root.todayDate, null);
        }
    }

    // One reader per requested day, in parallel. Day files are small and immutable
    // once the date has passed, so there is nothing to serialise them for.
    Instantiator {
        model: root.loadBatch

        delegate: FileView {
            required property string modelData
            path: `${root.stateDir}/${modelData}.json`
            printErrors: false

            onLoaded: root.storeDay(modelData, root.parseDoc(text()))
            onLoadFailed: root.storeDay(modelData, null)
        }
    }

    FileView {
        id: phoneTodayView
        path: root.phoneUsageEnabled ? `${IiLinkService.phoneUsageDir}/${root.todayDate}.json` : ""
        watchChanges: root.phoneUsageEnabled
        printErrors: false

        onFileChanged: phoneTodayView.reload()
        onLoaded: {
            if (!root.phoneUsageEnabled) return;
            root.storePhoneDay(root.todayDate, root.parsePhoneDoc(phoneTodayView.text()));
        }
        onLoadFailed: error => {
            if (root.phoneUsageEnabled && error === FileViewError.FileNotFound)
                root.storePhoneDay(root.todayDate, null);
        }
    }

    Instantiator {
        model: root.phoneUsageEnabled ? root.phoneLoadBatch : []

        delegate: FileView {
            required property string modelData
            path: `${IiLinkService.phoneUsageDir}/${modelData}.json`
            printErrors: false

            onLoaded: root.storePhoneDay(modelData, root.parsePhoneDoc(text()))
            onLoadFailed: root.storePhoneDay(modelData, null)
        }
    }

    // The helper is looked for once per sampler start, so installing or removing it
    // relaunches the sampler; the install probe runs each time App usage opens.
    readonly property string launchKey: [root.intervalMs, root.flushMs, root.retentionDays, root.retentionMode, root.energySource, root.gpuFullEvery, root.trackHeadless, root.trackNetwork, root.netHelperInstalled].join("|")
    onLaunchKeyChanged: root.restart()

    Process {
        id: sampler
        running: root.enabled && root.probed && root.binaryPresent && !root.restarting
        stdinEnabled: true
        command: {
            const args = [root.binaryPath, "--state-dir", root.stateDir, "--interval-ms", `${root.intervalMs}`, "--flush-ms", `${root.flushMs}`, "--retention-days", `${root.retentionDays}`, "--retention-mode", root.retentionMode === "previousMonth" ? "previous-month" : "fixed", "--energy", root.energySource, "--gpu-full-every", `${root.gpuFullEvery}`];
            if (!root.trackHeadless) args.push("--no-headless");
            if (!root.trackNetwork) args.push("--no-network");
            return args;
        }

        stdout: SplitParser {
            onRead: data => root.handleLine(data)
        }

        stderr: SplitParser {
            onRead: data => console.warn("[AppStats]", data)
        }

        onExited: (code, status) => {
            root.running = false;
            root.lastSample = null;
            root.netMode = "";
            if (code !== 0 && !root.restarting) console.warn(`[AppStats] sampler exited with code ${code}`);
        }
    }
}
