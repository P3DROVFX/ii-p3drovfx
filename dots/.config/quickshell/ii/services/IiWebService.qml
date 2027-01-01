pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.modules.common
import qs.modules.common.functions

/**
 * Web access for iPhone and iPad (/web/v1): owns web peers, active web connections,
 * the pairing window, pending approval requests, and the Tailscale Serve HTTPS proxy.
 *
 * Kept separate from IiLinkService.peers/connections so web devices never feed into
 * phone-only features (calls, notifications, contacts, gallery, files, vitals).
 */
Singleton {
    id: root

    // Settings runs in its own process (apps/settingsApp) and loads this singleton too.
    // Only the shell owns Tailscale Serve, the helper lifecycle and webpeers.json; Settings
    // mirrors state from webstatus.json and forwards actions over IPC.
    readonly property bool inShell: Quickshell.env("II_SETTINGS_APP") !== "1"
    readonly property double _startedAt: Date.now()

    readonly property var opts: Config.options?.iiTools?.web ?? null
    readonly property bool enabled: Config.ready
        && (Config.options?.policies?.phone ?? 1) !== 0
        && (Config.options?.iiTools?.enable ?? true)
        && (root.opts?.enable ?? false)
    readonly property bool unlockEnabled: root.opts?.unlock ?? false
    readonly property int port: root.opts?.port ?? 47211
    readonly property int setupPort: root.opts?.setupPort ?? 47212
    /// This PC's own certificate at https://<name>.local, or Tailscale Serve's.
    readonly property bool local: (root.opts?.mode ?? "local") !== "tailscale"
    /// Always usable as a host name, whatever was typed into the config.
    readonly property string name: root.slug(root.opts?.name ?? "")
    readonly property bool needsName: root.local && root.name === ""

    /// "PC do Pedro" -> "pc-do-pedro": the only names the helper takes.
    function slug(text): string {
        return String(text ?? "").normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase()
            .replace(/[^a-z0-9]+/g, "-").replace(/^-+/, "").slice(0, 32).replace(/-+$/, "");
    }

    readonly property string stateDir: FileUtils.trimFileProtocol(`${Directories.state}/user/iilink`)
    readonly property string statusPath: `${root.stateDir}/webstatus.json`
    readonly property string webDir: `${Directories.scriptPath}/iiLink/web`

    // ── Peers (known without running the helper) ────────────────────────
    /// [{ id: "web:<id>", name, model, pairedAt, lastSeen }]
    property var peers: []
    readonly property bool hasPeers: root.peers.length > 0

    // Shell-only signals: end active web media sessions immediately on revoke or teardown.
    signal peerRevoked(string dev)
    signal webStopped()

    FileView {
        id: webPeersFile
        path: root.inShell ? `${root.stateDir}/webpeers.json` : ""
        watchChanges: root.inShell
        printErrors: false
        onFileChanged: {
            if (root.inShell)
                webPeersFile.reload();
        }
        onLoaded: {
            if (root.inShell)
                root._setPeersFromText(webPeersFile.text());
        }
        onLoadFailed: {
            if (root.inShell)
                root._updatePeers([]);
        }
    }

    function _normalizeId(raw): string {
        const s = String(raw ?? "");
        if (s === "")
            return "";
        return s.startsWith("web:") ? s : ("web:" + s);
    }

    function _normalizePeers(list): var {
        if (!Array.isArray(list))
            return [];
        return list.map(p => ({
            id: root._normalizeId(p?.id),
            name: String(p?.name ?? ""),
            model: String(p?.model ?? ""),
            pairedAt: Number(p?.pairedAt ?? 0),
            lastSeen: Number(p?.lastSeen ?? 0)
        })).filter(p => p.id !== "");
    }

    function _updatePeers(list): void {
        const prev = root.peers;
        const next = root._normalizePeers(list);
        root.peers = next;
        if (!root.inShell || prev.length === 0)
            return;
        const present = {};
        for (const p of next)
            present[p.id] = true;
        for (const p of prev) {
            if (p.id !== "" && !present[p.id])
                root.peerRevoked(p.id);
        }
    }

    function _setPeersFromText(text): void {
        try {
            root._updatePeers(JSON.parse(text));
        } catch (e) {
            root._updatePeers([]);
        }
    }

    // ── Connections & pairing state ─────────────────────────────────────
    /// "web:<id>" -> { id, name, model, since }
    property var connections: ({})
    readonly property var connectedList: Object.values(root.connections)
    readonly property bool webConnected: root.connectedList.length > 0
    /// "web:<id>" -> [cap, ...]
    property var webCaps: ({})
    /// "web:<id>" -> { kind: [names] }
    property var webHave: ({})

    /// { expires: ms } while the pairing window is open, null otherwise.
    property var pairing: null
    property bool pairingRequested: false
    /// [{ req, name, model, code }]
    property var requests: []

    /// "off" | "starting" | "up" | "error"
    property string state: "off"
    property string lastError: ""
    /// Where the app opens: "https://<name>.local:47211" or Tailscale Serve's address.
    property string origin: ""
    /// "" | "noTailscale" | "stopped" | "needsLogin" | "operator" | "https" | "portsTaken" | "funnel"
    /// | "nameTaken" | "nameOff" | "certBroken" | "portBusy" | "setupPort" (own certificate)
    property string problem: ""
    /// URL to open in a browser when Tailscale needs login or HTTPS cert enablement.
    property string fixUrl: ""
    /// HTTPS port where Tailscale Funnel is exposing our proxy; 0 otherwise.
    property int funnelPort: 0
    /// SHA-256 of the certificate an iPhone installs, to compare on both screens.
    property string fingerprint: ""
    /// Where the installation guide opens while a pairing window is open.
    property var setupUrls: []
    /// How far the device being paired got: "" | "opened" | "profile" | "trusted".
    property string deviceStep: ""
    /// The address already answering for our name, with problem "nameTaken".
    property string nameTakenBy: ""

    // Do not leave a failed pairing request armed forever if the user walks away.
    Timer {
        id: pairingFailTimer
        interval: 300000
        running: root.inShell && root.pairingRequested && root.state === "error"
        onTriggered: root.pairingRequested = false
    }

    // Pairing requested right after Settings toggled web.enable on, before shell Config reloads.
    property bool _deferredPairing: false
    Timer {
        id: deferredPairingTimer
        interval: 5000
        onTriggered: root._deferredPairing = false
    }

    // Set when startTailscale() is called before TailscaleService has probed availability.
    property bool _pendingStartTailscale: false

    // Up for as long as web access is on, not only while pairing: outside that window the app
    // still opens and says what to do, where Tailscale Serve would answer a bare 502.
    readonly property bool wanted: root.inShell && root.enabled && !root.needsName

    // ── Shell ↔ Settings status bridge ──────────────────────────────────
    property int _statusRev: 0
    property bool _dirEnsured: false
    property bool _freshSnapshotSeen: false

    function _callShell(fn, args): void {
        const extra = Array.isArray(args) ? args.map(String) : [];
        Quickshell.execDetached(["qs", "-c", "ii", "ipc", "call", "iiLink", fn].concat(extra));
    }

    function _scheduleStatusWrite(): void {
        // Not only while `settingsOpen`: a shell that restarts under an open Settings window does
        // not know it is there, and it would keep showing the old shell's pairing.
        if (!root.inShell)
            return;
        statusWriteTimer.restart();
    }

    function _writeStatusSnapshot(includeTransient): void {
        if (!root.inShell)
            return;
        root._statusRev += 1;
        const payload = {
            rev: root._statusRev,
            shellStartedAt: root._startedAt,
            writtenAt: Date.now(),
            state: root.state,
            problem: root.problem,
            fixUrl: root.fixUrl,
            funnelPort: root.funnelPort,
            lastError: root.lastError,
            origin: root.origin,
            fingerprint: root.fingerprint,
            setupUrls: root.setupUrls,
            deviceStep: root.deviceStep,
            nameTakenBy: root.nameTakenBy,
            peers: root.peers,
            connected: root.connectedList,
            pairing: includeTransient ? root.pairing : null,
            pairingRequested: includeTransient ? root.pairingRequested : false,
            requests: includeTransient ? root.requests : [],
            phone: IiLinkService.settingsStatus(includeTransient)
        };
        statusFile.setText(JSON.stringify(payload));
    }

    function publishStatus(): void {
        if (!root.inShell)
            return;
        statusWriteTimer.stop();
        root._writeStatusSnapshot(true);
    }

    function _applyStatusSnapshot(text): void {
        if (root.inShell)
            return;
        let data = null;
        try {
            data = JSON.parse(String(text ?? ""));
        } catch (e) {
            return;
        }
        if (!data || typeof data !== "object" || Array.isArray(data))
            return;

        const writtenAt = Number(data.writtenAt ?? 0);
        if (writtenAt >= root._startedAt)
            root._freshSnapshotSeen = true;
        IiLinkService.applySettingsStatus(data.phone, root._freshSnapshotSeen);

        root.state = String(data.state ?? "off");
        root.problem = String(data.problem ?? "");
        root.fixUrl = String(data.fixUrl ?? "");
        root.funnelPort = Number(data.funnelPort ?? 0);
        root.lastError = String(data.lastError ?? "");
        root.origin = String(data.origin ?? "");
        root.fingerprint = String(data.fingerprint ?? "");
        root.setupUrls = Array.isArray(data.setupUrls) ? data.setupUrls.map(String) : [];
        root.nameTakenBy = String(data.nameTakenBy ?? "");
        root.deviceStep = String(data.deviceStep ?? "");
        root.peers = root._normalizePeers(data.peers);

        const connMap = {};
        if (Array.isArray(data.connected)) {
            for (const item of data.connected) {
                const dev = root._normalizeId(item?.id);
                if (dev === "")
                    continue;
                connMap[dev] = {
                    id: dev,
                    name: String(item?.name ?? ""),
                    model: String(item?.model ?? ""),
                    since: Number(item?.since ?? 0)
                };
            }
        }
        root.connections = connMap;

        if (root._freshSnapshotSeen) {
            root.pairing = (data.pairing && typeof data.pairing === "object")
                ? { expires: Number(data.pairing.expires ?? 0) }
                : null;
            root.pairingRequested = Boolean(data.pairingRequested);
            root.requests = Array.isArray(data.requests)
                ? data.requests
                    .filter(r => r && typeof r === "object" && String(r.req ?? "") !== "")
                    .map(r => ({
                        req: String(r.req ?? ""),
                        name: String(r.name ?? ""),
                        model: String(r.model ?? ""),
                        code: String(r.code ?? "")
                    }))
                : [];
        } else {
            root.pairing = null;
            root.pairingRequested = false;
            root.requests = [];
        }
    }

    onStateChanged: root._scheduleStatusWrite()
    onProblemChanged: root._scheduleStatusWrite()
    onFixUrlChanged: root._scheduleStatusWrite()
    onFunnelPortChanged: root._scheduleStatusWrite()
    onLastErrorChanged: root._scheduleStatusWrite()
    onOriginChanged: root._scheduleStatusWrite()
    onFingerprintChanged: root._scheduleStatusWrite()
    onSetupUrlsChanged: root._scheduleStatusWrite()
    onPeersChanged: root._scheduleStatusWrite()
    onConnectionsChanged: root._scheduleStatusWrite()
    onDeviceStepChanged: root._scheduleStatusWrite()
    onPairingChanged: root._scheduleStatusWrite()
    onPairingRequestedChanged: root._scheduleStatusWrite()
    onRequestsChanged: root._scheduleStatusWrite()

    Timer {
        id: statusWriteTimer
        interval: 100
        onTriggered: {
            if (root.inShell)
                root._writeStatusSnapshot(true);
        }
    }

    // The phone's pairing and connection state go to Settings with the same snapshot.
    Connections {
        target: root.inShell ? IiLinkService : null
        function onRunningChanged() { root._scheduleStatusWrite(); }
        function onConnectionsChanged() { root._scheduleStatusWrite(); }
        function onPhoneStatusChanged() { root._scheduleStatusWrite(); }
        function onPairingChanged() { root._scheduleStatusWrite(); }
        function onPairingRequestedChanged() { root._scheduleStatusWrite(); }
        function onLastPairedChanged() { root._scheduleStatusWrite(); }
        function onLastErrorChanged() { root._scheduleStatusWrite(); }
    }

    // Ask the shell once for a fresh snapshot and reload statusFile right after it
    // finishes (needed if webstatus.json did not exist yet when FileView mounted).
    Process {
        id: settingsSyncProc
        command: ["qs", "-c", "ii", "ipc", "call", "iiLink", "webStatus"]
        onExited: (code, status) => {
            if (!root.inShell && code === 0)
                statusFile.reload();
        }
    }

    Timer {
        id: settingsSyncNudgeTimer
        interval: 200
        running: !root.inShell && !root._freshSnapshotSeen
        onTriggered: {
            if (!root.inShell && !root._freshSnapshotSeen && !settingsSyncProc.running)
                settingsSyncProc.running = true;
        }
    }

    Connections {
        target: root.inShell ? GlobalStates : null
        function onSettingsOpenChanged() {
            if (!root.inShell)
                return;
            statusWriteTimer.stop();
            root._writeStatusSnapshot(GlobalStates.settingsOpen);
        }
    }

    Process {
        id: ensureStateDirProc
        running: false
        command: ["mkdir", "-p", root.stateDir]
        onExited: (code, status) => {
            if (root.inShell && code === 0)
                root._writeStatusSnapshot(GlobalStates.settingsOpen);
        }
    }

    FileView {
        id: statusFile
        path: root.statusPath
        atomicWrites: true
        watchChanges: !root.inShell
        printErrors: false
        onFileChanged: {
            if (!root.inShell)
                statusFile.reload();
        }
        onLoaded: {
            if (!root.inShell)
                root._applyStatusSnapshot(statusFile.text());
        }
        onSaveFailed: error => {
            if (!root.inShell)
                return;
            if (!root._dirEnsured) {
                root._dirEnsured = true;
                ensureStateDirProc.running = true;
            } else {
                console.warn(`[IiWeb] can't write ${root.statusPath}: ${error}`);
            }
        }
    }

    // ── Tailscale Serve lifecycle ───────────────────────────────────────
    /// HTTPS port we configured (or reused) in Tailscale Serve; 0 when none.
    property int _servePort: 0
    /// True only when this session itself ran `tailscale serve` to add `_servePort`.
    property bool _serveAddedByUs: false
    /// True when `_servePort` has other path handlers alongside `/`.
    property bool _serveHasOtherPaths: false
    property int _pendingPort: 0
    property string _dnsName: ""
    property string _tsPhase: ""
    property string _tsOut: ""
    property string _tsErr: ""
    property bool _tsTimedOut: false
    property bool _tsAborted: false
    property var _tsQueued: null
    property var _pendingOffArgs: null

    onEnabledChanged: {
        if (!root.inShell)
            return;
        if (root.enabled)
            return;
        root._deferredPairing = false;
        deferredPairingTimer.stop();
        root.pairingRequested = false;
        root.webStopped();
        // Remove a reused proxy from an earlier session only when the user turns web access off.
        if (root._servePort > 0) {
            const p = root._servePort;
            const pathOnly = root._serveHasOtherPaths;
            root._servePort = 0;
            root._serveAddedByUs = false;
            root._serveHasOtherPaths = false;
            root._removeServeHandler(p, pathOnly);
        }
    }

    onWantedChanged: {
        if (!root.inShell)
            return;
        if (!root.wanted) {
            root._teardown();
            return;
        }
        root._beginSetup();
        if (root._deferredPairing)
            root.startPairing();
    }

    // Another mode or name is another address: what is up now has to go first.
    readonly property string _addressKey: [root.local, root.name, root.setupPort].join("|")
    on_AddressKeyChanged: {
        if (root.inShell && root.state !== "off")
            root._startOver();
    }

    function _startOver(): void {
        const pairing = root.pairingRequested;
        root._teardown();
        if (!root.wanted)
            return;
        root._beginSetup();
        if (pairing)
            root.startPairing();
    }

    onPortChanged: {
        if (!root.inShell)
            return;
        if (root.wanted) {
            root._beginSetup();
        }
    }

    Component.onCompleted: {
        if (!root.inShell)
            return;
        if (root.wanted)
            root._beginSetup();
        if (root.enabled || IiLinkService.wanted || GlobalStates.settingsOpen)
            root._writeStatusSnapshot(true);
    }

    Connections {
        target: root.inShell ? TailscaleService : null
        enabled: root.inShell && ((root.wanted && root.problem === "stopped") || root._pendingStartTailscale)
        function onStatusUpdated() {
            if (!root.inShell || !root.wanted || root.problem !== "stopped")
                return;
            if (TailscaleService.active) {
                root._beginSetup();
            } else if (TailscaleService.backendState === "NeedsLogin") {
                root.problem = "needsLogin";
                root.fixUrl = TailscaleService.loginUrl;
                root.state = "error";
            } else if (TailscaleService.permissionState === "permission-denied") {
                root.problem = "operator";
                root.state = "error";
            }
        }
        function onLoadingChanged() {
            if (!root.inShell || !root._pendingStartTailscale || TailscaleService.loading)
                return;
            root._pendingStartTailscale = false;
            if (root.enabled && root.problem === "stopped"
                    && TailscaleService.available && !TailscaleService.active
                    && TailscaleService.backendState !== "NeedsLogin") {
                TailscaleService.connectTailscale();
            }
        }
    }

    function _buildOrigin(dnsName, httpsPort): string {
        if (!dnsName)
            return "";
        return httpsPort === 443 ? `https://${dnsName}` : `https://${dnsName}:${httpsPort}`;
    }

    function _extractUrl(text): string {
        const match = String(text ?? "").match(/https?:\/\/[^\s"'<>]+/);
        return match ? match[0].replace(/[).,;]+$/, "") : "";
    }

    function _extractPort(hostPort): int {
        const s = String(hostPort ?? "");
        const idx = s.lastIndexOf(":");
        const p = idx >= 0 ? Number(s.slice(idx + 1)) : Number(s);
        return (Number.isInteger(p) && p > 0) ? p : 0;
    }

    function _runTs(phase, args): void {
        if (!root.inShell)
            return;
        serveTimeoutTimer.stop();
        if (tsProc.running) {
            // Wait for the killed process to exit before starting the next run so its onExited cannot race.
            root._tsAborted = true;
            root._tsQueued = { phase: phase, args: args };
            tsProc.running = false;
            return;
        }
        if ((phase === "serveAdd" || phase === "serveStatus") && serveOffProc.running) {
            // Do not read or add handlers while a previous `serve ... off` is still in flight.
            root._tsQueued = { phase: phase, args: args };
            return;
        }
        root._tsQueued = null;
        root._tsAborted = false;
        root._tsPhase = phase;
        root._tsOut = "";
        root._tsErr = "";
        root._tsTimedOut = false;
        tsProc.command = args;
        tsProc.running = true;
        if (phase === "serveAdd")
            serveTimeoutTimer.restart();
    }

    function _beginSetup(): void {
        if (!root.inShell || !root.wanted)
            return;
        root._pendingStartTailscale = false;
        root.state = "starting";
        root.lastError = "";
        root.problem = "";
        root.fixUrl = "";
        root.funnelPort = 0;
        if (root.local) {
            root._startHelperWeb();
            return;
        }
        root._runTs("probe", ["which", "tailscale"]);
    }

    function _teardown(): void {
        if (!root.inShell)
            return;
        serveTimeoutTimer.stop();
        root._pendingStartTailscale = false;
        root._tsQueued = null;
        if (tsProc.running) {
            root._tsAborted = true;
            tsProc.running = false;
        }
        root.pairingRequested = false;
        root.pairing = null;
        root.requests = [];
        root.connections = ({});
        root.webCaps = ({});
        root.webHave = ({});
        root.origin = "";
        root.lastError = "";
        root.problem = "";
        root.fixUrl = "";
        root.funnelPort = 0;
        root.fingerprint = "";
        root.setupUrls = [];
        root.nameTakenBy = "";
        root.state = "off";
        root.webStopped();
        if (IiLinkService.running)
            IiLinkService.send({ op: "web", a: "stop" });
        // Remove handlers we added this session immediately; reused ones only when web.enable is turned off.
        if (root._servePort > 0 && (root._serveAddedByUs || !root.enabled || root.local)) {
            const p = root._servePort;
            const pathOnly = root._serveHasOtherPaths;
            root._servePort = 0;
            root._serveAddedByUs = false;
            root._serveHasOtherPaths = false;
            root._removeServeHandler(p, pathOnly);
        }
    }

    function _removeServeHandler(httpsPort, pathOnly): void {
        if (!root.inShell)
            return;
        const args = pathOnly
            ? ["tailscale", "serve", `--https=${httpsPort}`, "--set-path=/", "off"]
            : ["tailscale", "serve", `--https=${httpsPort}`, "off"];
        if (serveOffProc.running) {
            root._pendingOffArgs = args;
            return;
        }
        serveOffProc.command = args;
        serveOffProc.running = true;
    }

    function _startHelperWeb(): void {
        if (!root.inShell || !root.wanted || !IiLinkService.running)
            return;
        if (root.local) {
            IiLinkService.send({
                op: "web",
                a: "start",
                mode: "local",
                name: root.name,
                port: root.port,
                setupPort: root.setupPort,
                dir: root.webDir
            });
            return;
        }
        if (root.origin === "")
            return;
        IiLinkService.send({
            op: "web",
            a: "start",
            port: root.port,
            dir: root.webDir,
            origins: [root.origin]
        });
    }

    function _parseServeStatus(raw): void {
        let data = {};
        const trimmed = String(raw ?? "").trim();
        if (trimmed !== "" && trimmed !== "null" && trimmed !== "{}") {
            try {
                const parsed = JSON.parse(trimmed);
                if (parsed === null) {
                    data = {};
                } else if (typeof parsed === "object" && !Array.isArray(parsed)) {
                    data = parsed;
                } else {
                    root.lastError = Translation.tr("Could not parse Tailscale Serve status");
                    root.state = "error";
                    return;
                }
            } catch (e) {
                root.lastError = Translation.tr("Could not parse Tailscale Serve status");
                root.state = "error";
                return;
            }
        }

        const target = `http://127.0.0.1:${root.port}`;
        const taken = {};
        const funnelledPorts = {};
        const funnelledHostPorts = {};

        const collectPorts = cfg => {
            if (!cfg || typeof cfg !== "object")
                return;
            if (cfg.TCP && typeof cfg.TCP === "object") {
                for (const key of Object.keys(cfg.TCP)) {
                    const p = root._extractPort(key);
                    if (p > 0)
                        taken[p] = true;
                }
            }
            if (cfg.Web && typeof cfg.Web === "object") {
                for (const hostPort of Object.keys(cfg.Web)) {
                    const p = root._extractPort(hostPort);
                    if (p > 0)
                        taken[p] = true;
                }
            }
            if (cfg.AllowFunnel && typeof cfg.AllowFunnel === "object") {
                for (const hostPort of Object.keys(cfg.AllowFunnel)) {
                    if (cfg.AllowFunnel[hostPort] === true) {
                        const p = root._extractPort(hostPort);
                        if (p > 0) {
                            taken[p] = true;
                            funnelledPorts[p] = true;
                        }
                        funnelledHostPorts[hostPort] = true;
                    }
                }
            }
        };

        collectPorts(data);
        if (data.Foreground && typeof data.Foreground === "object") {
            for (const sess of Object.values(data.Foreground))
                collectPorts(sess);
        }
        if (data.Services && typeof data.Services === "object") {
            for (const svc of Object.values(data.Services))
                collectPorts(svc);
        }

        const checkFunnelOnWeb = webMap => {
            if (!webMap || typeof webMap !== "object")
                return 0;
            for (const hostPort of Object.keys(webMap)) {
                const p = root._extractPort(hostPort);
                const rootProxy = String(webMap[hostPort]?.Handlers?.["/"]?.Proxy ?? "").replace(/\/$/, "");
                if (rootProxy === target && p > 0 && (funnelledHostPorts[hostPort] || funnelledPorts[p]))
                    return p;
            }
            return 0;
        };

        let funnelledOurPort = checkFunnelOnWeb(data.Web);
        if (funnelledOurPort === 0 && data.Foreground && typeof data.Foreground === "object") {
            for (const sess of Object.values(data.Foreground)) {
                funnelledOurPort = checkFunnelOnWeb(sess?.Web);
                if (funnelledOurPort > 0)
                    break;
            }
        }
        if (funnelledOurPort > 0) {
            // Never serve our web app on a port exposed to the public internet via Funnel.
            root.funnelPort = funnelledOurPort;
            root.problem = "funnel";
            root.origin = "";
            root.state = "error";
            return;
        }

        const web = data.Web;
        if (web && typeof web === "object") {
            for (const hostPort of Object.keys(web)) {
                const p = root._extractPort(hostPort);
                const handlers = web[hostPort]?.Handlers;
                const rootProxy = String(handlers?.["/"]?.Proxy ?? "").replace(/\/$/, "");
                if (rootProxy === target && p > 0) {
                    // Our own proxy already exists: reuse it without disturbing sibling path handlers.
                    const handlerKeys = (handlers && typeof handlers === "object") ? Object.keys(handlers) : [];
                    root._servePort = p;
                    root._serveAddedByUs = false;
                    root._serveHasOtherPaths = handlerKeys.some(k => k !== "/");
                    root.problem = "";
                    root.fixUrl = "";
                    root.funnelPort = 0;
                    root.origin = root._buildOrigin(root._dnsName, p);
                    root._startHelperWeb();
                    return;
                }
            }
        }

        const candidates = [443, 8443, 10443];
        let chosen = 0;
        for (const c of candidates) {
            if (!taken[c]) {
                chosen = c;
                break;
            }
        }
        if (chosen === 0) {
            root.problem = "portsTaken";
            root.state = "error";
            return;
        }
        root._pendingPort = chosen;
        root._runTs("serveAdd", ["tailscale", "serve", "--bg", `--https=${chosen}`, target]);
    }

    Timer {
        id: serveTimeoutTimer
        interval: 20000
        onTriggered: {
            if (!tsProc.running || root._tsPhase !== "serveAdd")
                return;
            root._tsTimedOut = true;
            tsProc.running = false;
            const url = root._extractUrl(root._tsOut + "\n" + root._tsErr);
            root.fixUrl = url || "https://login.tailscale.com/admin/dns";
            root.problem = "https";
            root.state = "error";
        }
    }

    Process {
        id: tsProc
        running: false
        environment: root.inShell ? ({ "PATH": TailscaleService.envPath }) : ({})
        stdout: SplitParser {
            onRead: line => { root._tsOut += (root._tsOut.length > 0 ? "\n" : "") + line; }
        }
        stderr: SplitParser {
            onRead: line => { root._tsErr += (root._tsErr.length > 0 ? "\n" : "") + line; }
        }
        onExited: (code, status) => {
            serveTimeoutTimer.stop();
            const phase = root._tsPhase;
            const out = root._tsOut;
            const err = root._tsErr;
            const timedOut = root._tsTimedOut;
            const aborted = root._tsAborted;
            const queued = root._tsQueued;
            root._tsPhase = "";
            root._tsOut = "";
            root._tsErr = "";
            root._tsTimedOut = false;
            root._tsAborted = false;

            if (queued) {
                root._tsQueued = null;
                if (root.wanted)
                    root._runTs(queued.phase, queued.args);
                return;
            }

            if (aborted || timedOut || !root.wanted)
                return;

            if (phase === "probe") {
                if (code !== 0 || out.trim() === "") {
                    root.problem = "noTailscale";
                    root.state = "error";
                    return;
                }
                root._runTs("status", ["tailscale", "status", "--json"]);
                return;
            }

            if (phase === "status") {
                let data = null;
                try {
                    if (out.trim() !== "")
                        data = JSON.parse(out);
                } catch (e) {
                    data = null;
                }
                if (!data) {
                    const combined = out + "\n" + err;
                    const url = root._extractUrl(combined);
                    if (url !== "") {
                        root.problem = "needsLogin";
                        root.fixUrl = url;
                    } else if (/access denied|permission|operator|root/i.test(combined)) {
                        root.problem = "operator";
                    } else {
                        root.problem = "stopped";
                    }
                    root.state = "error";
                    return;
                }
                const backend = String(data.BackendState ?? "NoState");
                if (backend === "NeedsLogin" || backend === "NeedsMachineAuth") {
                    root.problem = "needsLogin";
                    root.fixUrl = String(data.AuthURL ?? "") || TailscaleService.loginUrl;
                    root.state = "error";
                    return;
                }
                if (backend === "Stopped" || backend !== "Running") {
                    root.problem = "stopped";
                    root.state = "error";
                    return;
                }
                const dnsName = String(data.Self?.DNSName ?? "").replace(/\.$/, "") || TailscaleService.dnsName;
                const certDomains = data.CertDomains;
                if (!Array.isArray(certDomains) || certDomains.length === 0 || dnsName === "") {
                    root.problem = "https";
                    root.fixUrl = "https://login.tailscale.com/admin/dns";
                    root.state = "error";
                    return;
                }
                root._dnsName = dnsName;
                root._runTs("serveStatus", ["tailscale", "serve", "status", "--json"]);
                return;
            }

            if (phase === "serveStatus") {
                if (code !== 0) {
                    const combined = err + "\n" + out;
                    if (/access denied|permission|operator|root/i.test(combined)) {
                        root.problem = "operator";
                    } else if (/https|cert|not enabled|serve is not enabled/i.test(combined)) {
                        root.problem = "https";
                        root.fixUrl = root._extractUrl(combined) || "https://login.tailscale.com/admin/dns";
                    } else {
                        root.lastError = err.trim() || Translation.tr("Could not inspect Tailscale Serve");
                    }
                    root.state = "error";
                    return;
                }
                root._parseServeStatus(out);
                return;
            }

            if (phase === "serveAdd") {
                if (code === 0) {
                    root._servePort = root._pendingPort;
                    root._pendingPort = 0;
                    root._serveAddedByUs = true;
                    root._serveHasOtherPaths = false;
                    root.problem = "";
                    root.fixUrl = "";
                    root.funnelPort = 0;
                    root.origin = root._buildOrigin(root._dnsName, root._servePort);
                    root._startHelperWeb();
                    return;
                }
                const combined = err + "\n" + out;
                const url = root._extractUrl(combined);
                if (/access denied|permission|operator|root/i.test(combined)) {
                    root.problem = "operator";
                } else if (url !== "" || /https|cert|not enabled|serve is not enabled/i.test(combined)) {
                    root.problem = "https";
                    root.fixUrl = url || "https://login.tailscale.com/admin/dns";
                } else {
                    root.lastError = err.trim() || out.trim() || Translation.tr("Could not configure Tailscale Serve");
                }
                root.state = "error";
            }
        }
    }

    Process {
        id: serveOffProc
        running: false
        environment: root.inShell ? ({ "PATH": TailscaleService.envPath }) : ({})
        onExited: () => {
            if (root._pendingOffArgs) {
                const nextArgs = root._pendingOffArgs;
                root._pendingOffArgs = null;
                serveOffProc.command = nextArgs;
                serveOffProc.running = true;
                return;
            }
            if (root._tsQueued && !tsProc.running && root.wanted) {
                const queued = root._tsQueued;
                root._tsQueued = null;
                root._runTs(queued.phase, queued.args);
            }
        }
    }

    // ── Helper lifecycle hooks (called by IiLinkService) ────────────────
    function onHelperReady(): void {
        if (!root.inShell)
            return;
        if (root.wanted)
            root._startHelperWeb();
    }

    function onHelperExited(): void {
        if (!root.inShell)
            return;
        root.connections = ({});
        root.webCaps = ({});
        root.webHave = ({});
        root.pairing = null;
        root.requests = [];
        root.setupUrls = [];
        root.webStopped();
        if (root.wanted)
            root.state = (root.problem !== "" || root.lastError !== "") ? "error" : "starting";
        else
            root.state = "off";
    }

    // ── Public API ──────────────────────────────────────────────────────
    function retry(): void {
        if (!root.inShell) {
            root._callShell("webRetry");
            return;
        }
        if (!root.wanted)
            return;
        // The name and the ports are only tried when the listener comes up.
        if (root.local)
            root._startOver();
        else
            root._beginSetup();
    }

    /// Makes another certificate for this name. Every iPhone has to install it again.
    function resetCertificate(): void {
        if (!root.inShell) {
            root._callShell("webCertReset");
            return;
        }
        if (!root.wanted || !root.local || !IiLinkService.running)
            return;
        IiLinkService.send({ op: "web", a: "certReset", name: root.name });
        root._startOver();
    }

    function startTailscale(): void {
        if (!root.inShell) {
            root._callShell("webStartTailscale");
            return;
        }
        if (!root.enabled || root.problem !== "stopped")
            return;
        if (TailscaleService.available) {
            TailscaleService.connectTailscale();
            return;
        }
        root._pendingStartTailscale = true;
        TailscaleService.refresh();
        if (!TailscaleService.loading)
            root._pendingStartTailscale = false;
    }

    function startPairing(): void {
        if (!root.inShell) {
            root._callShell("webPair");
            return;
        }
        if (!root.wanted) {
            root._deferredPairing = true;
            deferredPairingTimer.restart();
            return;
        }
        root._deferredPairing = false;
        deferredPairingTimer.stop();
        root.pairingRequested = true;
        if (root.state === "up" && IiLinkService.running)
            IiLinkService.send({ op: "web", a: "pair" });
        else if (root.state === "error")
            root.retry();
    }

    function cancelPairing(): void {
        if (!root.inShell) {
            root._callShell("webCancelPairing");
            return;
        }
        root._deferredPairing = false;
        deferredPairingTimer.stop();
        root.pairingRequested = false;
        root.pairing = null;
        root.requests = [];
        if (IiLinkService.running)
            IiLinkService.send({ op: "web", a: "pairCancel" });
    }

    function approve(req): void {
        if (!root.inShell) {
            root._callShell("webApprove", [req]);
            return;
        }
        if (IiLinkService.running)
            IiLinkService.send({ op: "web", a: "approve", req: String(req) });
    }

    function refuse(req): void {
        if (!root.inShell) {
            root._callShell("webRefuse", [req]);
            return;
        }
        if (IiLinkService.running)
            IiLinkService.send({ op: "web", a: "refuse", req: String(req) });
    }

    function revoke(id): void {
        const wid = root._normalizeId(id);
        if (wid === "")
            return;
        if (!root.inShell) {
            root._callShell("webRevoke", [wid]);
            return;
        }
        root.peerRevoked(wid);
        if (IiLinkService.running) {
            IiLinkService.send({ op: "web", a: "revoke", id: wid });
        } else {
            Quickshell.execDetached([IiLinkService.binaryPath, "web-unpair", "--state-dir", root.stateDir, "--id", wid]);
        }
    }

    function sendTo(dev, m): void {
        if (!root.inShell)
            return;
        IiLinkService.send({ op: "send", dev: String(dev), m: m });
    }

    function setCaps(dev, caps, have): void {
        if (!root.inShell)
            return;
        const d = String(dev);
        const nextCaps = Object.assign({}, root.webCaps);
        nextCaps[d] = Array.isArray(caps) ? caps.map(String) : [];
        root.webCaps = nextCaps;
        const nextHave = Object.assign({}, root.webHave);
        nextHave[d] = (have && typeof have === "object") ? have : {};
        root.webHave = nextHave;
    }

    function handleEvent(ev): void {
        if (!root.inShell)
            return;
        switch (ev.ev) {
        case "web":
            if (ev.state === "up") {
                root.state = "up";
                root.lastError = "";
                if (root.local) {
                    root.origin = String(ev.origin ?? "");
                    root.fingerprint = String(ev.fingerprint ?? "");
                }
                if (root.pairingRequested && !root.pairing)
                    IiLinkService.send({ op: "web", a: "pair" });
            } else if (ev.state === "down") {
                root.connections = ({});
                root.webCaps = ({});
                root.webHave = ({});
                root.pairing = null;
                root.requests = [];
                root.state = root.wanted ? "starting" : "off";
                root.webStopped();
            } else if (ev.state === "error") {
                root.state = "error";
                root.lastError = String(ev.msg ?? "");
                if (root.local)
                    root.problem = ({ certBroken: "certBroken", port: "portBusy" })[ev.code] ?? "";
            }
            break;
        case "webName":
            if (!root.local || root.state !== "up")
                break;
            root.nameTakenBy = String(ev.by ?? "");
            root.problem = ({ taken: "nameTaken", off: "nameOff" })[ev.state] ?? "";
            break;
        case "webSetup":
            root.setupUrls = Array.isArray(ev.urls) ? ev.urls.map(String) : [];
            if (ev.err) {
                root.problem = "setupPort";
                root.lastError = String(ev.err);
            } else if (root.problem === "setupPort") {
                root.problem = "";
                root.lastError = "";
            }
            break;
        case "webStep":
            root.deviceStep = String(ev.step ?? "");
            break;
        case "webPeers":
            root._updatePeers(ev.list);
            break;
        case "webPairing":
            root.deviceStep = "";
            root.pairing = { expires: Number(ev.expires ?? 0) };
            break;
        case "webPairingEnd":
            root.pairing = null;
            root.pairingRequested = false;
            root.requests = [];
            break;
        case "webRequest": {
            const reqId = String(ev.req ?? "");
            if (reqId === "")
                break;
            const entry = {
                req: reqId,
                name: String(ev.name ?? ""),
                model: String(ev.model ?? ""),
                code: String(ev.code ?? "")
            };
            root.requests = root.requests.filter(r => r.req !== reqId).concat([entry]);
            break;
        }
        case "webRequestGone": {
            const reqId = String(ev.req ?? "");
            root.requests = root.requests.filter(r => r.req !== reqId);
            break;
        }
        case "webConnected": {
            const dev = String(ev.dev ?? "");
            if (dev === "")
                break;
            const next = Object.assign({}, root.connections);
            next[dev] = {
                id: dev,
                name: String(ev.name ?? ""),
                model: String(ev.model ?? ""),
                since: Date.now()
            };
            root.connections = next;
            // Drop caps/have from a replaced socket so the new page's caps decide art resends.
            if (dev in root.webCaps) {
                const caps = Object.assign({}, root.webCaps);
                delete caps[dev];
                root.webCaps = caps;
            }
            if (dev in root.webHave) {
                const have = Object.assign({}, root.webHave);
                delete have[dev];
                root.webHave = have;
            }
            break;
        }
        case "webDisconnected": {
            const dev = String(ev.dev ?? "");
            if (dev === "")
                break;
            const next = Object.assign({}, root.connections);
            delete next[dev];
            root.connections = next;
            const caps = Object.assign({}, root.webCaps);
            delete caps[dev];
            root.webCaps = caps;
            const have = Object.assign({}, root.webHave);
            delete have[dev];
            root.webHave = have;
            break;
        }
        }
    }
}
