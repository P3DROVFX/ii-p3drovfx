pragma Singleton
pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.functions
import qs.services
import qs
import QtQuick
import Quickshell
import Quickshell.Io

/**
 * KDE Connect bridge for the Sidebar Policies "Phone" tab.
 *
 * Spawns `scripts/kdeconnect/monitor.py` which listens to the
 * `org.kde.kdeconnect` DBus daemon and emits JSON events on stdout.
 * Each event updates the reactive list of devices, notifications,
 * battery / cellular signal state, etc.
 *
 * One-shot actions (find phone, ping, share URL, send clipboard,
 * sftp mount, dismiss notification) are dispatched via `qdbus-qt6`.
 *
 * The activeDeviceId is persisted in `Persistent.states.sidebar.
 * policies.phone.activeDeviceId`; if it is empty or points to a
 * device that disappeared, the first reachable paired device is
 * selected automatically.
 */
Singleton {
    id: root

    /// KDE Connect itself is installed (kdeconnect-cli found).
    property bool _kdeAvailable: false
    /// The one-shot `kdeconnect-cli` probe has answered (Settings greys KDE
    /// Connect out only after it has, never while it is still asking).
    property bool kdeChecked: false
    /// A phone to talk to: KDE Connect, or the ii tools app (IiLinkService).
    readonly property bool available: root._kdeAvailable || IiLinkService.phoneDevices.length > 0
    property bool ready: false
    readonly property bool hasDevices: devices.length > 0

    property string activeDeviceId: ""
    onActiveDeviceIdChanged: {
        if (root.activeDeviceId && root.notifications.length === 0) {
            const cached = root._getCachedNotifications(root.activeDeviceId)
            if (cached.length > 0) root.notifications = cached
        }
        // The adb serial follows the active device; the name probe runs after it.
        root._checkWirelessAdbLink()
        root._pickMdnsHost()
    }

    /// KDE Connect's own devices, as its monitor reports them.
    property var _kdeDevices: []
    /// Every phone: the ii tools ones first (it is what the shell is moving to), then KDE
    /// Connect's. Each ii tools device behaves like any other; its actions are routed to
    /// IiLinkService below (`_isIi`).
    readonly property var devices: IiLinkService.phoneDevices.concat(root._kdeDevices)
    Connections {
        target: IiLinkService
        function onPhoneDevicesChanged() {
            root._sanitiseActiveDevice()
        }
    }

    function _isIi(devId) {
        return String(devId ?? "").startsWith("iitools:")
    }
    /** The active ii tools phone's model as adb writes it, letters and digits only. */
    readonly property string _activeAdbModel: {
        if (!root._isIi(root.activeDeviceId)) return ""
        const id = root.activeDeviceId.substring("iitools:".length)
        const peer = IiLinkService.peers.find(p => p.id === id)
        return String(peer?.model ?? "").replace(/[^A-Za-z0-9]/g, "").toLowerCase()
    }
    readonly property var activeDevice: root._findDevice(root.activeDeviceId)

    /** Recent paired devices (excluding the active one) in MRU order.
     *  Backed by Persistent.states.sidebar.policies.phone.recentDeviceIds. */
    readonly property var recentDevices: root._computeRecentDevices()
    function _computeRecentDevices() {
        const phoneObj = Persistent.states.sidebar.policies.phone
        const ids = phoneObj ? (phoneObj.recentDeviceIds || []) : []
        const out = []
        for (let i = 0; i < ids.length; i++) {
            const id = ids[i]
            if (id === root.activeDeviceId) continue
            const d = root._findDevice(id)
            if (d && d.paired) out.push(d)
        }
        return out.slice(0, 4)
    }
    readonly property bool activeReachable: root.activeDevice
        ? (root.activeDevice.reachable === true)
        : false
    onActiveReachableChanged: {
        SoundService.playEvent("devices", root.activeReachable ? "device-added" : "device-removed")
        root._checkWirelessAdbLink()
    }
    readonly property bool activeHasNotifications: root.activeDeviceId !== ""
        && root._devicePlugins(root.activeDeviceId).indexOf("kdeconnect_notifications") >= 0
    readonly property bool scrcpyAvailable: root._scrcpyAvailable
    property bool scrcpyRunning: false

    /** True immediately when launchScrcpy() is called, stays true until the
     *  pgrep poller confirms the process is actually running (or until the
     *  fallback timer fires ~10s later if the process never appeared).
     *  Lets the UI give instant feedback while scrcpy is still starting up
     *  (the scrcpyStatusTimer only runs every 1.5s, which causes an
     *  8-second perceptual delay otherwise). */
    property bool scrcpyLaunching: false

    /** Milliseconds since scrcpy was first detected running by the
     *  pgrep poller. Updates every 1 second while running. Zero when
     *  not running. */
    property int scrcpyElapsedMs: 0

    /** Error message set when scrcpy launch fails (e.g. ADB not reachable).
     *  Cleared when scrcpy is actually running. The PhoneFooter reads this
     *  to show a hint on the card. */
    property string scrcpyLaunchError: ""

    /** True if `adb` is reachable on the active device (either wireless ADB
     *  via Config.options.phone.scrcpy.useWireless + configured IP, or via
     *  a USB-attached device). Cached for 30s — used to enable ADB-only
     *  quick actions (screenshot, power key, volume, am start). */
    property bool adbReachable: false
    property string resolvedAdbSerial: ""

    /** Android's user-set device name (Settings → About phone → Device name),
     *  read over ADB. KDE Connect reports the marketing model instead
     *  ("Galaxy S24 Ultra"), which is not what the user named the phone.
     *  Empty until the probe lands, and left in place when ADB drops so the
     *  header does not flip back to the model on every reconnect. */
    property string adbDeviceName: ""

    /** Device the cached adbDeviceName was read for. The ADB target follows
     *  the active device, so a name must never leak onto a different one. */
    property string _adbDeviceNameFor: ""
    property string _adbDeviceNameTarget: ""

    /** What the UI should call the active device: its own name when ADB
     *  could supply one, the KDE Connect model string otherwise. */
    readonly property string activeDeviceDisplayName: {
        // ii tools already reports the name the user gave the phone.
        if (root._isIi(root.activeDeviceId) && root.activeDevice)
            return root.activeDevice.name
        if (root.activeDeviceId !== "" && root._adbDeviceNameFor === root.activeDeviceId
            && root.adbDeviceName !== "")
            return root.adbDeviceName
        return root.activeDevice ? root.activeDevice.name : ""
    }

    /** How many devices `adb devices` reports in the "device" state. When
     *  there is exactly one, every consumer omits `-s` entirely: Android
     *  re-rolls its wireless-debugging port often enough that a serial can
     *  go stale between resolving it and the command reaching the phone,
     *  and "the only device" cannot go stale. */
    property int adbDeviceCount: 0

    /** Live wireless ADB target ("ip:port") the next scrcpy launch will use.
     *  In auto mode this tracks KDE Connect's reported reachable address so
     *  the user never has to type an IP that changes (VPN, DHCP, etc.).
     *  Empty when no host can be resolved. Bound reactively — reads the
     *  device list, active device id, and scrcpy config so it refreshes
     *  whenever any of them change. */
    /** "ip:port" discovered via mDNS (avahi) for the phone's Android 11+
     *  wireless-debugging service. Carries the CURRENT randomly-assigned
     *  port, which changes on every toggle/reboot. Empty when not found
     *  (avahi missing, wireless debugging off, or nothing on the network).
     *  Kept live by mdnsBrowseProc while wireless auto mode is active. */
    property string mdnsWirelessHost: ""

    readonly property string resolvedWirelessHost: {
        root.devices
        root.activeDeviceId
        root.mdnsWirelessHost
        const c = (Config.options.phone && Config.options.phone.scrcpy) ? Config.options.phone.scrcpy : null
        if (c) {
            c.autoWirelessIp
            c.wirelessIp
            c.wirelessPort
        }
        return root._resolveWirelessHost(root.activeDeviceId)
    }

    property var notifications: []
    readonly property int notificationCount: notifications.length

    // ── Live updates relayed by the ii tools Android app ────────────────────
    // KDE Connect drops ongoing notifications, so Android live notifications
    // (an order on its way, a ride arriving) never reach the desktop. The
    // optional ii tools app (~/Projects/ii-tools) re-posts each one as a plain
    // silent notification whose text is `iilive1:` + base64url(JSON); those
    // copies are lifted out of `notifications` into `liveUpdates` here and kept
    // out of the desktop popups by isIgnoredNotification(). Without the app no
    // notification carries the marker and nothing changes.
    readonly property string liveRelayMarker: "iilive1:"
    property var _liveRelays: []
    /** Newest first: {publicId, id, package, appName, title, text, lines[],
     *  progress (0..1 or -1), indeterminate, chrono, countdown, color, iconPath,
     *  posted}. Empty when the phone is unreachable. */
    readonly property var liveUpdates: {
        if (!(Config.options?.iiTools?.liveUpdates?.enable ?? true))
            return []
        // Over ii link while it is up (the app then posts no relay copy); a relay of the
        // same live update still in KDE Connect's list is the stale one.
        const linked = IiLinkService.linkLives.map(p => root._liveFromPayload(p, `ii:live:${p.id ?? ""}`,
            IiLinkService.iconFor(String(p.pkg ?? ""))))
        const ids = new Set(linked.map(l => l.id))
        const relayed = (root._enabled && root.activeReachable) ? root._liveRelays.filter(l => !ids.has(l.id)) : []
        return linked.concat(relayed)
            .filter(u => u.title !== "" || u.text !== "" || u.critical !== "" || u.lines.length > 0 || u.chrono > 0 || u.progress >= 0 || u.indeterminate)
            .sort((a, b) => b.posted - a.posted)
    }

    function isLiveRelay(n) {
        if (!n) return false
        const body = String(n.body ?? n.text ?? "")
        return body.indexOf(root.liveRelayMarker) !== -1
    }

    function _decodeLiveRelay(n) {
        const body = String(n.body ?? n.text ?? "")
        const at = body.indexOf(root.liveRelayMarker)
        const b64 = body.slice(at + root.liveRelayMarker.length).trim().split(/[^A-Za-z0-9_\-+\/=]/)[0]
        try {
            const p = JSON.parse(root._base64UrlToUtf8(b64))
            return root._liveFromPayload(p, String(n.publicId ?? n.key ?? ""), String(n.iconPath ?? ""))
        } catch (e) {
            console.warn("[KdeConnect] Bad live relay payload:", e)
            return null
        }
    }

    /** A live update from its payload: an `iilive1:` relay's, or one sent over ii link. */
    function _liveFromPayload(p, publicId, iconPath) {
        const max = Number(p.max ?? 0)
        return {
            publicId: publicId,
            id: String(p.id ?? ""),
            package: String(p.pkg ?? ""),
            appName: String(p.app ?? p.pkg ?? ""),
            title: String(p.title ?? ""),
            text: String(p.text ?? ""),
            sub: String(p.sub ?? ""),
            critical: String(p.crit ?? ""),
            lines: Array.isArray(p.lines) ? p.lines.map(String) : [],
            progress: max > 0 ? Math.max(0, Math.min(1, Number(p.progress ?? 0) / max)) : -1,
            indeterminate: p.indeterminate === true,
            chrono: Number(p.chrono ?? 0),
            countdown: p.countdown === true,
            color: String(p.color ?? ""),
            iconPath: iconPath,
            posted: Number(p.posted ?? 0),
            match: (p.match && typeof p.match === "object") ? p.match : null,
        }
    }

    /** base64url → UTF-8 text, without leaning on Qt.atob's Latin-1 string. */
    function _base64UrlToUtf8(b64) {
        const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
        const clean = b64.replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "")
        let bits = 0, acc = 0, hex = ""
        for (let i = 0; i < clean.length; i++) {
            const v = alphabet.indexOf(clean[i])
            if (v < 0) throw new Error("not base64")
            acc = (acc << 6) | v
            bits += 6
            if (bits >= 8) {
                bits -= 8
                hex += "%" + ((acc >> bits) & 0xff).toString(16).padStart(2, "0")
            }
        }
        return decodeURIComponent(hex)
    }

    // Each live update is one shell notification, kept in step with the phone:
    // a new status pops it up again; a change of numbers only (an ETA, a
    // countdown) rewrites it in place; it is withdrawn when the phone's ends.
    // Dismissing it holds until the status changes. Follows the "phone
    // notifications on the desktop" switch like any phone notification.
    property var _livePopups: ({})   // live id → { nid, sig }
    onLiveUpdatesChanged: root._syncLivePopups()
    // Live updates seen in the first sync after a start/reload are not news.
    readonly property double _liveBornAt: Date.now()

    /** Text that only labels a value ("20:46 - 20:56", "5 min", "12h30"). */
    function _isValueText(s) {
        return /\d/.test(s) && String(s).replace(/[\d\s:\-–—\/.,]|min|h|s\b/gi, "").length <= 2
    }

    /** How a live update reads: what is happening (status), its key value as a chip
     *  ("Previsão de entrega" · "20:46 - 20:56") and one supporting line. Apps put the
     *  status in different places; a title over a bare value (iFood) is a chip, and the
     *  status is then the first free line. */
    function liveView(u) {
        const lines = (u.lines ?? []).slice()
        let status = "", detail = "", chipLabel = "", chipValue = ""
        if (u.text && root._isValueText(u.text)) {
            chipLabel = u.title
            chipValue = u.text
            status = lines.shift() || u.title
        } else {
            status = u.title || lines.shift() || u.text
            detail = u.title ? u.text : ""
        }
        if (!chipValue && u.critical && u.critical !== status) chipValue = u.critical
        const rest = lines.filter(l => l !== status && l !== detail && l !== chipValue && l !== chipLabel)
        if (!detail) detail = rest.shift() || u.sub || ""
        return {
            publicId: u.publicId,
            appName: u.appName,
            iconPath: u.iconPath,
            status: status,
            detail: detail,
            chipLabel: chipValue ? chipLabel : "",
            chipValue: chipValue,
            progress: u.progress,
            indeterminate: u.indeterminate,
            match: u.match ?? null,
        }
    }

    /** The clock a live update runs by ("4:32"), counting down or up; "" when it has none. */
    function liveClock(u, now): string {
        if (!((u?.chrono ?? 0) > 0))
            return ""
        const s = Math.max(0, Math.floor((u.countdown ? u.chrono - now : now - u.chrono) / 1000))
        const tail = String(s % 60).padStart(2, "0")
        return s >= 3600 ? `${Math.floor(s / 3600)}:${String(Math.floor((s % 3600) / 60)).padStart(2, "0")}:${tail}`
            : `${Math.floor(s / 60)}:${tail}`
    }

    /** The live updates still worth a place on screen: one put away by hand is back as soon
     *  as it says something new (a change of numbers only is not). */
    property var _livesAway: ({})   // live id → status signature
    property string selectedLiveId: ""
    readonly property var shownLives: root.liveUpdates.filter(u => root._livesAway[u.id] !== root._liveStatusSignature(u))
    readonly property var activeLive: root.shownLives.find(u => u.id === root.selectedLiveId) ?? root.shownLives[0] ?? null
    function selectLive(id) {
        root.selectedLiveId = String(id ?? "")
    }
    function putLiveAway(u) {
        root._livesAway = Object.assign({}, root._livesAway, { [u.id]: root._liveStatusSignature(u) })
        if (root.selectedLiveId === u.id)
            root.selectedLiveId = ""
    }

    function _liveSummary(u) {
        return root.liveView(u).status || u.appName
    }
    function _liveBody(u) {
        const v = root.liveView(u)
        const chip = v.chipValue ? (v.chipLabel ? v.chipLabel + ": " : "") + v.chipValue : ""
        return [chip, v.detail].filter(s => s).join("\n")
    }
    function _liveStatusSignature(u) {
        return (root._liveSummary(u) + "\n" + root._liveBody(u)).replace(/\d+/g, "#")
    }

    // Each live update is one shell notification (a LiveNotificationCard), kept in
    // step with the phone: a new status pops it up again; a change of numbers only
    // (an ETA, a countdown) rewrites it in place; it is withdrawn when the phone's
    // ends. Dismissing it holds until the status changes; "clear all" keeps it.
    // Follows the "phone notifications on the desktop" switch.
    function _syncLivePopups() {
        const mirror = Config.options?.phone?.mirrorNotificationsToDesktop ?? true
        const booting = Date.now() - root._liveBornAt < 15000
        const map = Object.assign({}, root._livePopups)
        const alive = {}
        for (const u of root.liveUpdates) {
            alive[u.id] = true
            const sig = root._liveStatusSignature(u)
            const view = root.liveView(u)
            const summary = root._liveSummary(u)
            const body = root._liveBody(u)
            const prev = map[u.id]
            const existing = prev ? Notifications.findTrackedNotification(prev.nid) : null
            if (prev && prev.sig === sig) {
                if (existing) {
                    existing.summary = summary
                    existing.body = body
                    existing.liveData = view
                }
                continue
            }
            if (existing) Notifications.discardNotification(prev.nid)
            delete map[u.id]
            if (!mirror) continue
            const nid = Notifications.publishInternalNotification({
                appName: u.appName,
                summary: summary,
                body: body,
                live: true,
                liveData: view,
                quiet: booting,
                actions: [{ identifier: "__qs_phonelive_open", text: Translation.tr("Open on phone") }],
                actionPayload: { publicId: u.publicId },
            })
            if (nid === null || nid === undefined) continue
            const obj = Notifications.findTrackedNotification(nid)
            if (obj && u.iconPath) obj.image = "file://" + u.iconPath
            map[u.id] = { nid: nid, sig: sig }
        }
        for (const id of Object.keys(map)) {
            if (alive[id]) continue
            if (Notifications.findTrackedNotification(map[id].nid))
                Notifications.discardNotification(map[id].nid)
            delete map[id]
        }
        root._livePopups = map
    }

    /** A relay copy as the Phone tab shows it: the source app's name, title and lines;
     *  opening it opens the source app. Dismissing it dismisses the copy, which the
     *  app re-posts only when the live notification says something new. */
    function _liveAsNotification(n) {
        const u = root._decodeLiveRelay(n)
        if (!u) return n
        return Object.assign({}, n, {
            appName: u.appName,
            title: root._liveSummary(u),
            summary: root._liveSummary(u),
            text: root._liveBody(u),
            body: root._liveBody(u),
            ticker: "",
            package: u.package,
            time: u.posted || Date.now(),
            live: true,
        })
    }

    function _setLiveRelays(list) {
        const next = list.filter(n => root.isLiveRelay(n))
            .map(n => root._decodeLiveRelay(n))
            .filter(l => l !== null)
            .sort((a, b) => b.posted - a.posted)
        // Every sync re-sends the whole list; only a real change may notify.
        if (JSON.stringify(next) !== JSON.stringify(root._liveRelays))
            root._liveRelays = next
    }
    onNotificationsChanged: {
        if (root.ready) cacheSaveTimer.restart()
    }

    /** Pending incoming pair requests from the KDE Connect daemon.
     *  Each entry is `{id, name}`. Managed by the monitor.py events and
     *  cleaned up once the device reports itself paired or disappears. */
    property var pendingPairRequests: []

    // Remote notification persistence cache. Stored as a JSON object keyed
    // by device ID in Persistent.states.sidebar.policies.phone.
    // Kept in memory so the Phone tab is not empty after a shell reload
    // while the monitor is still handshaking.
    property var _notificationsCache: ({})

    // Ticks every 30s to force the friendly time string ("2m", "1h") in
    // RemoteNotificationGroup to re-evaluate. Without this, the binding
    // `getFriendlyNotifTimeString(time)` only re-evaluates when `time`
    // changes — but since the DBus doesn't expose a real timestamp, we
    // store Date.now() at fetch time and the display would freeze on
    // "Now" forever.
    property real _timeTick: 0
    Timer {
        interval: 30000
        repeat: true
        running: root.ready && root._enabled
        onTriggered: root._timeTick = Date.now()
    }

    readonly property var groupsByAppName: {
        const groups = {}
        notifications.forEach(n => {
            const key = n.appName || n.summary || Translation.tr("Unknown")
            if (!groups[key]) {
                groups[key] = {
                    appName: key,
                    appIcon: n.iconPath || "",
                    notifications: [],
                    time: 0
                }
            }
            groups[key].notifications.push(n)
            if (n.time > groups[key].time)
                groups[key].time = n.time
        })
        // Sort notifications within each group by time descending so the
        // newest notification is always first when the group renders its
        // preview (slice(0, 2)). Without this, the order depends on the
        // DBus iteration order, which may not match arrival time.
        for (const key in groups) {
            groups[key].notifications.sort((a, b) => (b.time || 0) - (a.time || 0))
            // ii tools sends the sender's photo apart: the newest one heads the group.
            groups[key].image = groups[key].notifications[0].avatar || ""
        }
        return groups
    }
    readonly property list<string> appNameList: {
        return Object.keys(groupsByAppName).sort((a, b) => {
            return groupsByAppName[b].time - groupsByAppName[a].time
        })
    }

    signal devicePairingRequested(string devId, string name)
    signal deviceShareReceived(string devId, string url)
    /** Telephony: state is "ringing", "talking" or "missedCall"; see PhoneCallService. */
    signal callEvent(string devId, string state, string number, string contact)
    signal actionFeedback(string message, bool ok)
    // Emitted when the active device transitions from reachable→offline
    // while a phone feature (webcam/mic/scrcpy) is running — shell UI
    // surfaces an inline warning inside the active card.
    signal activeDeviceLostDuringUse(string devId)
    // Emitted when the active device battery crosses below 20%.
    // Connected once in Phone.qml to fire a desktop notification.
    signal activeDeviceBatteryLow(string devId, int charge)
    // Emitted when the active device battery recovers (≥25% or plugged in).
    signal activeDeviceBatteryRecovered(string devId, int charge)
    // Emitted when critical dependencies are missing (kdeconnect-cli, pactl,
    // dbus python module, etc). Phone.qml shows a toast warning the user.
    signal criticalDepMissing(string depName, string message)

    property int _previousBattery: -1
    property bool _lowBatteryNotified: false

    readonly property string _scriptPath: FileUtils.trimFileProtocol(Directories.scriptPath + "/kdeconnect/monitor")
    readonly property string _fetchNotifsScriptPath: FileUtils.trimFileProtocol(Directories.scriptPath + "/kdeconnect/fetch_notifications.py")

    IpcHandler {
        target: "kdeconnect"

        function status(): string {
            const dev = KdeConnectService.activeDevice
            return JSON.stringify({
                available: KdeConnectService.available,
                ready: KdeConnectService.ready,
                persistentReady: Persistent.ready,
                persistedActiveDeviceId: (Persistent.states.sidebar
                                            && Persistent.states.sidebar.policies
                                            && Persistent.states.sidebar.policies.phone)
                                        ? Persistent.states.sidebar.policies.phone.activeDeviceId
                                        : "(null-phone)",
                scrcpyAvailable: KdeConnectService.scrcpyAvailable,
                devicesCount: KdeConnectService.devices.length,
                activeDeviceId: KdeConnectService.activeDeviceId,
                activeReachable: KdeConnectService.activeReachable,
                activeName: dev ? dev.name : "(none)",
                activeBattery: dev ? dev.charge : -1,
                notificationsCount: KdeConnectService.notificationCount,
                monitorRunning: monitorProc.running,
            })
        }

        function ping(devId: string): void {
            KdeConnectService.sendPing(devId || KdeConnectService.activeDeviceId, "ping via ipc")
        }

        function shareFile(devId: string, path: string): void {
            KdeConnectService.shareUrl(devId || KdeConnectService.activeDeviceId, root._fileUrl(path))
        }
    }

    Component.onCompleted: {
        // Respect the Phone tab toggle. If the user has disabled the Phone
        // tab in SidebarsConfig, we don't start the DBus monitor or any
        // polling process — keeps memory/CPU at zero for users who don't
        // use phone integration.
        if (root.serviceEnabled) {
            detectDistroProc.running = true
            checkScrcpyProc.running = true
            checkAdbProc.running = true
        }
        if (root._enabled)
            checkPythonDbusProc.running = true
        // Always: Settings shows KDE Connect as unavailable without it, and the
        // unchosen default only falls back to it when it is installed.
        checkAvailabilityProc.running = true
    }

    // Unified mutually-exclusive phone integration service: "iiTools" | "kdeconnect" | "off".
    readonly property string activePhoneService: {
        if (Config.options.policies.phone === 0)
            return "off"
        const svc = Config.options.phone.service ?? ""
        const kdeCfg = Config.options.phone.kdeconnectEnabled === undefined || Config.options.phone.kdeconnectEnabled
        const iiCfg = Config.options.iiTools?.enable ?? true
        if (svc === "iiTools")
            return iiCfg ? "iiTools" : "off"
        if (svc === "kdeconnect")
            return kdeCfg ? "kdeconnect" : "off"
        if (svc === "off")
            return "off"
        if (IiLinkService.serviceSelected)
            return "iiTools"
        // Nothing chosen yet: KDE Connect only when it is installed.
        return kdeCfg && root._kdeAvailable ? "kdeconnect" : "off"
    }

    // Reflects whether the KDE Connect backend specifically should run background daemons.
    readonly property bool _enabled: Config.options.policies.phone !== 0
        && root.activePhoneService === "kdeconnect"

    // Public read-only view for toggle models and dialogs that mirror the active service state.
    readonly property bool serviceEnabled: Config.options.policies.phone !== 0
        && root.activePhoneService !== "off"
    /// The picked phone is the ii tools one.
    readonly property bool activeIsIi: root.activePhoneService === "iiTools" || root._isIi(root.activeDeviceId)
    /// Human-readable active backend name.
    readonly property string backendName: root.activePhoneService === "iiTools"
        ? "ii tools"
        : (root.activePhoneService === "kdeconnect" ? "KDE Connect" : Translation.tr("Off"))

    onActivePhoneServiceChanged: root._sanitiseActiveDevice()

    /// Switch the single active phone integration backend ("iiTools", "kdeconnect", or "off").
    function selectPhoneService(mode) {
        // Picking a bridge is meaningless with the Phone policy off.
        if (mode !== "off" && Config.options.policies.phone === 0)
            Config.options.policies.phone = 1
        if (mode === "iiTools") {
            Config.options.phone.service = "iiTools"
            Config.options.iiTools.enable = true
            Config.options.iiTools.primary = true
            Config.options.phone.kdeconnectEnabled = false
        } else if (mode === "kdeconnect") {
            Config.options.phone.service = "kdeconnect"
            Config.options.phone.kdeconnectEnabled = true
            Config.options.iiTools.enable = false
            Config.options.iiTools.primary = false
        } else {
            Config.options.phone.service = "off"
            Config.options.phone.kdeconnectEnabled = false
            Config.options.iiTools.enable = false
        }
    }

    /// Toggle between off and the preferred/last-used phone backend.
    function togglePhoneService() {
        if (root.serviceEnabled) {
            root._lastPhoneService = root.activePhoneService
            root.selectPhoneService("off")
        } else {
            const target = (root._lastPhoneService === "iiTools" || IiLinkService.hasPeers)
                ? "iiTools"
                : "kdeconnect"
            root.selectPhoneService(target)
        }
    }

    property string _lastPhoneService: ""

    // Stop all background activity when the Phone tab is toggled off at runtime.
    // Restart when toggled back on. This lets users enable/disable Phone
    // integration without reloading the shell.
    onServiceEnabledChanged: {
        if (root.serviceEnabled) {
            detectDistroProc.running = true
            checkScrcpyProc.running = true
            checkAdbProc.running = true
        } else {
            checkScrcpyProc.running = false
            adbProbeProc.running = false
            adbProber.running = false
            scrcpyStatusTimer.running = false
            scrcpyLaunchFallbackTimer.running = false
            scrcpyElapsedTicker.running = false
            root.scrcpyRunning = false
            root.scrcpyLaunching = false
            root.adbReachable = false
        }
    }

    on_EnabledChanged: {
        if (root._enabled) {
            // Re-enabled: spin the KDE Connect workers back up.
            checkAvailabilityProc.running = true
            checkPythonDbusProc.running = true
        } else {
            // Disabled: stop everything that consumes CPU/IPC.
            monitorProc.running = false
            // Reset user-facing state so UI doesn't show stale data.
            root._kdeDevices = []
            root.notifications = []
            root._liveRelays = []
            root.pendingPairRequests = []
        }
    }

    Process {
        id: checkAvailabilityProc
        running: false
        command: ["bash", "-c", "command -v kdeconnect-cli >/dev/null"]
        onExited: (code, status) => {
            root._kdeAvailable = (code === 0)
            root.kdeChecked = true
            if (root._kdeAvailable) {
                if (root._enabled)
                    root.startMonitor()
            } else {
                // Optional now: the ii tools app is a phone backend of its own.
                console.info("[KdeConnect] kdeconnect-cli not found; phones only through ii tools")
            }
        }
    }

    /** Looks again for scrcpy and adb, for whoever just installed them. */
    function recheckTools() {
        checkScrcpyProc.running = true
        checkAdbProc.running = true
    }

    Process {
        id: checkScrcpyProc
        running: false
        command: ["bash", "-c", "command -v scrcpy >/dev/null"]
        onExited: (code, status) => {
            root._scrcpyAvailable = (code === 0)
        }
    }
    property bool _scrcpyAvailable: false

    // ─── Granular dependency flags (for the install guide UI) ───
    property bool adbPresent: false
    property bool pythonDbusPresent: true
    property string detectedDistro: "unknown"

    /** Array of missing dependency descriptors for the scrcpy card install
     *  guide popup. Each entry: { key, name, description, present, installCommands } */
    readonly property var scrcpyMissingDeps: {
        const deps = []
        if (!root._scrcpyAvailable)
            deps.push({
                key: "scrcpy",
                name: Translation.tr("scrcpy"),
                description: Translation.tr("Mirrors your phone screen in a floating SDL window. The main binary for screen mirroring."),
                present: false,
                installCommands: ({
                    arch: "sudo pacman -S scrcpy",
                    fedora: "sudo dnf install scrcpy",
                    debian: "sudo apt install scrcpy",
                })
            })
        if (!root.adbPresent)
            deps.push({
                key: "android-tools",
                name: Translation.tr("android-tools (adb)"),
                description: Translation.tr("Required for USB connection, quick actions (screenshot, power button) and opening apps from notifications."),
                present: false,
                installCommands: ({
                    arch: "sudo pacman -S android-tools",
                    fedora: "sudo dnf install android-tools",
                    debian: "sudo apt install android-tools-adb",
                })
            })
        if (!root.pythonDbusPresent)
            deps.push({
                key: "python-dbus",
                name: Translation.tr("python-dbus"),
                description: Translation.tr("Python D-Bus bindings — required for the KDE Connect monitor to read notifications, battery, and connectivity."),
                present: false,
                installCommands: ({
                    arch: "sudo pacman -S python-dbus",
                    fedora: "sudo dnf install python3-dbus",
                    debian: "sudo apt install python3-dbus",
                })
            })
        return deps
    }

    // ─── Distro detection (runs once on startup) ──────────
    Process {
        id: detectDistroProc
        running: false
        command: ["bash", "-c",
            "if [ -f /etc/arch-release ]; then echo arch; " +
            "elif [ -f /etc/fedora-release ]; then echo fedora; " +
            "elif [ -f /etc/debian_version ]; then echo debian; " +
            "else echo unknown; fi"]
        stdout: StdioCollector {
            onStreamFinished: {
                const d = String(this.text).trim()
                if (d.length > 0) root.detectedDistro = d
            }
        }
    }

    // ─── ADB presence check ────────────────────────────────
    Process {
        id: checkAdbProc
        running: false
        command: ["bash", "-c", "command -v adb >/dev/null 2>&1"]
        onExited: (code, status) => {
            root.adbPresent = (code === 0)
            if (root.adbPresent && root.serviceEnabled) root._probeAdb()
        }
    }

    // ─── Python dbus / Native monitor presence check ─────────
    Process {
        id: checkPythonDbusProc
        running: false
        command: ["bash", "-c", "{ " + ProcUtils.nativeProbeCommand(root._scriptPath) + " || python3 -c 'import dbus'; } >/dev/null 2>&1 && echo 'ok'"]
        stdout: SplitParser {
            onRead: line => {
                root.pythonDbusPresent = (String(line).trim() === "ok")
            }
        }
        onExited: (code, status) => {
            if (code !== 0)
                root.pythonDbusPresent = false
        }
    }

    Process {
        id: cleanupProc
        running: false
        command: ["pkill", "-f", "kdeconnect/monitor"]
        onExited: (code, status) => {
            monitorProc.command = ProcUtils.pdeath(ProcUtils.nativeHelper(root._scriptPath))
            monitorProc.running = true
        }
    }

    function startMonitor() {
        // Also reached by timers and probes that outlive the phone being switched off.
        if (!root._enabled || monitorProc.running) return
        cleanupProc.running = true
    }

    Process {
        id: monitorProc
        running: false

        stdout: SplitParser {
            onRead: line => {
                if (!line || line.length === 0) return
                let ev
                try {
                    ev = JSON.parse(line)
                } catch (e) {
                    console.warn("[KdeConnect] Bad JSON:", e.message,
                        "len:", line.length,
                        "first:", line.substring(0, 60),
                        "last:", line.substring(Math.max(0, line.length - 60)))
                    return
                }
                try {
                    root._handleEvent(ev)
                } catch (e) {
                    console.warn("[KdeConnect] Handler error for event",
                                 JSON.stringify(ev.event),
                                 "msg:", e.message,
                                 "stack:", (e.stack || "").split("\n")[1] || "(no stack)")
                }
            }
        }

        stderr: SplitParser {
            onRead: line => {
                // Carry on. Most stderr noise is from D-Bus introspect
                // failures for inaccessible plugin paths on offline devices.
                if (String(line).indexOf("Introspect error") < 0
                    && String(line).indexOf("UnknownObject") < 0)
                    console.warn("[KdeConnect] monitor stderr:", line)
            }
        }

        onExited: (code, status) => {
            root.ready = false
            if (code === 0) {
                // Likely fatal (no daemon). Try to restart after backoff.
                restartTimer.restart()
            } else {
                restartTimer.restart()
            }
        }
    }

    Timer {
        id: restartTimer
        interval: 4000
        repeat: false
        onTriggered: {
            if (root._kdeAvailable && Persistent.ready) root.startMonitor()
        }
    }

    function _handleEvent(ev) {
        switch (ev.event) {
        case "ready":
            root.ready = true
            break
        case "fatal":
            root.ready = false
            console.warn("[KdeConnect] monitor fatal:", ev.error, ev.message ?? "", ev.detail ?? "")
            if (ev.error === "missing_deps") {
                const msg = ev.message || Translation.tr("Missing Python dependency")
                const detail = ev.detail || ""
                const label = detail.length > 0 ? msg + "\n" + detail : msg
                root.criticalDepMissing("python-deps", label)
            }
            break
        case "device_added_signal":
            // Marker before `device_added`. Swallow.
            break
        case "device_added":
            root._mergeDevice(ev)
            root._sanitiseActiveDevice()
            break
        case "device_removed":
            root._removeDevice(ev.id)
            root._sanitiseActiveDevice()
            break
        case "device_props":
            root._applyDeviceProps(ev.id, ev.changed ?? {})
            break
        case "device_visibility":
            root._patchDevice(ev.id, {"reachable": ev.reachable})
            root._sanitiseActiveDevice()
            break
        case "battery":
            root._patchDevice(ev.id, {"charge": ev.charge, "charging": ev.charging})
            // Also emit low / recovered signals directly — _patchDevice
            // takes the merged dict path but may not see charge changes
            // coming via the inline "battery" event in some scenarios
            // (e.g., first event after shell boot, when _previousBattery
            // is still -1 and the merge path's comparison is skipped).
            if (ev.id === root.activeDeviceId) {
                const charge = ev.charge ?? -1
                const charging = !!ev.charging
                if (charge >= 0 && charge < 20 && !charging
                    && !root._lowBatteryNotified
                    && root._previousBattery >= 20) {
                    root.activeDeviceBatteryLow(ev.id, charge)
                    root._lowBatteryNotified = true
                } else if ((charge >= 25 || charging)
                           && root._lowBatteryNotified) {
                    root.activeDeviceBatteryRecovered(ev.id, charge)
                    root._lowBatteryNotified = false
                }
                root._previousBattery = charge
            }
            break
        case "connectivity":
            root._patchDevice(ev.id, {"signalType": ev.type, "signalStrength": ev.strength})
            break
        case "sync_notifications":
            if (ev.id === root.activeDeviceId) {
                root.notifications = root._withLink(root._normaliseNotifications(ev.notifications ?? []))
            }
            break
        case "notif_cleared":
            if (ev.id === root.activeDeviceId) {
                root.notifications = []
                root._liveRelays = []
            }
            break
        case "notif_posted":
        case "notif_updated":
        case "notif_removed":
            // sync_notifications event always follows; nothing more to do.
            break
        case "share_received":
            root.deviceShareReceived(ev.id, ev.url)
            break
        case "remote_keyboard": {
            const map = Object.assign({}, root._remoteKeyboardStates)
            map[ev.id] = !!ev.active
            root._remoteKeyboardStates = map
            break
        }
        case "call":
            root.callEvent(ev.id, ev.state ?? "", ev.number ?? "", ev.contact ?? "")
            break
        case "pairing_request":
            root._addPairingRequest(ev.id, ev.name ?? "")
            break
        case "debug":
            // Best-effort: keep log only when env var set
            if (typeof Qt !== "undefined" && Qt.application)
                console.log("[KdeConnect] debug",
                    ev.what ?? "", ev.error ?? "", ev.raw ?? "")
            break
        }
    }

    function _mergeDevice(ev) {
        const devices = root._kdeDevices.slice()
        const idx = devices.findIndex(d => d.id === ev.id)
        const normalized = {
            id: ev.id,
            name: ev.name ?? "",
            type: ev.type ?? "phone",
            icon: ev.icon ?? "phone",
            reachable: !!ev.reachable,
            paired: !!ev.paired,
            charge: ev.charge ?? -1,
            charging: !!ev.charging,
            signalType: ev.signalType ?? "",
            signalStrength: ev.signalStrength ?? 0,
            supportedPlugins: ev.supported_plugins ?? [],
            loadedPlugins: ev.loaded_plugins ?? [],
            reachableAddresses: ev.reachableAddresses ?? [],
        }
        if (idx < 0) devices.push(normalized)
        else devices[idx] = Object.assign({}, devices[idx], normalized)
        root._kdeDevices = devices
        if (normalized.paired) root._removePairingRequest(ev.id)
    }

    function _patchDevice(id, patch) {
        const devices = root._kdeDevices.slice()
        const idx = devices.findIndex(d => d.id === id)
        if (idx < 0) return
        const prev = devices[idx]
        const merged = Object.assign({}, devices[idx], patch)

        // Phase 6 — detect "device lost during use".
        // If we just transitioned reachable=true → false AND this is the
        // active device AND a phone feature is currently running, emit
        // signal so the UI can show an inline warning instead of looking
        // like a silent state change.
        if (id === root.activeDeviceId
            && prev.reachable === true
            && merged.reachable === false) {
            const anyFeatureRunning = GlobalStates.phoneCameraRunning
                || GlobalStates.phoneMicRunning
                || root.scrcpyRunning
            if (anyFeatureRunning) {
                root.activeDeviceLostDuringUse(id)
            }
        }

        // Phase 7.4 — low battery notification (cross 20% threshold).
        if (id === root.activeDeviceId && merged.charge !== undefined) {
            const newCharge = merged.charge
            if (newCharge >= 0 && newCharge < 20
                && !merged.charging
                && !root._lowBatteryNotified
                && root._previousBattery >= 20) {
                root.activeDeviceBatteryLow(id, newCharge)
                root._lowBatteryNotified = true
            } else if ((newCharge >= 25 || merged.charging)
                       && root._lowBatteryNotified) {
                root.activeDeviceBatteryRecovered(id, newCharge)
                root._lowBatteryNotified = false
            }
            root._previousBattery = newCharge
        }

        devices[idx] = merged
        root._kdeDevices = devices
        if (patch.paired === true) root._removePairingRequest(id)
    }

    function _addPairingRequest(id, name) {
        if (!id) return
        const list = root.pendingPairRequests.slice()
        if (!list.find(p => p.id === id)) {
            list.push({ id: id, name: name })
            root.pendingPairRequests = list
            root.devicePairingRequested(id, name)
        }
    }

    function _removePairingRequest(id) {
        if (!id) return
        const list = root.pendingPairRequests.filter(p => p.id !== id)
        if (list.length !== root.pendingPairRequests.length)
            root.pendingPairRequests = list
    }

    function _applyDeviceProps(id, changed) {
        if (!changed) return
        const patch = {}
        if ("name" in changed) patch.name = String(changed.name)
        if ("type" in changed) patch.type = String(changed.type)
        if ("iconName" in changed) patch.icon = String(changed.iconName)
        if ("isReachable" in changed) patch.reachable = !!changed.isReachable
        if ("isPaired" in changed) patch.paired = !!changed.isPaired
        if ("pairState" in changed) {
            // pairState: 0 = unpaired, 1 = paired, 2 = requested
            const ps = changed.pairState
            if (patch.paired === undefined) {
                patch.paired = (ps === 1)
            }
        }
        if ("loadedPlugins" in changed) patch.loadedPlugins = changed.loadedPlugins.slice(0)
        if ("supportedPlugins" in changed) patch.supportedPlugins = changed.supportedPlugins.slice(0)
        if ("reachableAddresses" in changed && changed.reachableAddresses)
            patch.reachableAddresses = changed.reachableAddresses.slice(0)
        root._patchDevice(id, patch)
    }

    function _removeDevice(id) {
        root._kdeDevices = root._kdeDevices.filter(d => d.id !== id)
        root._removePairingRequest(id)
    }

    /// What an ii tools action says: done, or the phone is away.
    function _iiFeedback(ok, message) {
        root.actionFeedback(ok ? message : Translation.tr("The phone is not connected"), ok)
    }

    function _feedback(message, ok) {
        KdeConnectService.dispatchActionFeedback(message, ok)
    }

    function dispatchActionFeedback(message, ok) {
        root.actionFeedback(message, ok)
    }

    function _findDevice(id) {
        if (!id) return null
        return root.devices.find(d => d.id === id) || null
    }

    function _devicePlugins(id) {
        const d = root._findDevice(id)
        return d ? (d.supportedPlugins || []) : []
    }

    function _sanitiseActiveDevice() {
        const current = root._findDevice(root.activeDeviceId)
        // Keep whichever reachable paired ii tools phone the user already picked.
        if (current && root._isIi(current.id) && current.reachable && current.paired) return
        // The same phone paired both ways: the ii tools side takes over (Settings →
        // ii tools → "Use ii tools for this phone"); another phone stays as picked.
        const iiList = IiLinkService.phoneDevices
        const preferIi = iiList.length > 0 && (Config.options?.iiTools?.primary ?? true)
        if (preferIi) {
            const sameName = current
                ? iiList.find(d => String(d.name).toLowerCase() === String(current.name).toLowerCase())
                : null
            const target = sameName || ((!current || !current.reachable) ? (iiList.find(d => d.reachable) || iiList[0]) : null)
            if (target && current?.id !== target.id) {
                root.activeDeviceId = target.id
                root._persistActiveDeviceId(target.id)
                requestNotificationsRefresh()
                return
            }
        }
        if (current && current.reachable && current.paired) return
        const fallback = root.devices.find(d => d.reachable && d.paired)
            || root.devices.find(d => d.paired)
            || null
        const nextId = fallback ? fallback.id : ""
        if (nextId !== root.activeDeviceId) {
            root.activeDeviceId = nextId
            root._persistActiveDeviceId(nextId)
            requestNotificationsRefresh()
        }
    }

    function selectDevice(id) {
        if (!id || id === root.activeDeviceId) return
        root.activeDeviceId = id
        root._persistActiveDeviceId(id)
        requestNotificationsRefresh()
    }

    function _persistActiveDeviceId(id) {
        if (!Persistent.ready) return
        try {
            const phoneObj = Persistent.states.sidebar.policies.phone
            if (phoneObj && phoneObj.activeDeviceId !== undefined) {
                phoneObj.activeDeviceId = id
            }
            if (id && phoneObj && phoneObj.recentDeviceIds !== undefined) {
                const list = phoneObj.recentDeviceIds || []
                const idx = list.indexOf(id)
                if (idx !== -1) list.splice(idx, 1)
                list.unshift(id)
                if (list.length > 5) list.length = 5
                phoneObj.recentDeviceIds = list
            }
        } catch (e) {
            console.warn("[KdeConnect] Could not persist activeDeviceId:",
                         e.message)
        }
    }

    // ── Notifications mirrored over ii link ─────────────────────────────────
    // With the ii tools app the phone's notifications also arrive over ii link, with
    // their actions and replies. They join this list as `ii:<key>`, and KDE Connect's
    // copy of the same text is left out; without the link nothing changes.
    Connections {
        target: IiLinkService
        function onLinkNotificationsChanged() {
            if (root._isIi(root.activeDeviceId))
                root.notifications = root._withLink([])
            else
                root.notifications = root._withLink(root.notifications)
        }
    }

    function _isLinkId(publicId) {
        return String(publicId ?? "").startsWith("ii:")
    }

    function _withLink(list) {
        const base = list.filter(n => !root._isLinkId(n.publicId))
        const linked = root._isIi(root.activeDeviceId)
            ? IiLinkService.notificationsFor(root.activeDeviceId)
            : []
        if (linked.length === 0)
            return base
        const sigs = new Set(linked.map(n => root._phoneSignature(n.title, n.text)))
        const kept = base.filter(n => n.live === true || !sigs.has(root._phoneSignature(n.summary, n.body)))
        return kept.concat(linked.map(n => {
            const reply = n.actions.find(a => a.reply)
            return {
                publicId: `ii:${n.key}`,
                appName: n.app,
                summary: n.title || n.app,
                body: n.text,
                ticker: "",
                time: n.time,
                dismissable: true,
                iconPath: IiLinkService.iconFor(n.pkg),
                image: n.image,
                avatar: n.avatar,
                actions: n.actions.filter(a => !a.reply).map(a => ({ key: String(a.i), label: a.label })),
                replyId: reply ? String(reply.i) : "",
                replyPlaceholder: reply?.hint || Translation.tr("Reply"),
                package: n.pkg,
                live: false,
            }
        }))
    }

    function _normaliseNotifications(list) {
        const existing = {}
        for (let i = 0; i < root.notifications.length; i++) {
            const n = root.notifications[i]
            if (n.publicId) {
                existing[n.publicId] = {
                    time: n.time,
                    ticker: n.ticker || "",
                    body: n.body || "",
                }
            }
        }
        root._setLiveRelays(list)
        // Relay copies stay in the Phone tab as their decoded selves.
        list = list.map(n => root.isLiveRelay(n) ? root._liveAsNotification(n) : n)
        // The same app can hold several copies of one notification (re-posts
        // under new keys); the Phone tab shows each text once, newest key wins.
        const seenText = new Set()
        list = list.slice().reverse().filter(n => {
            if (n.live === true) return true
            const sig = (n.appName ?? "") + "\u0002"
                + root._phoneSignature(n.summary ?? n.title, n.body ?? n.text ?? n.ticker)
            if (seenText.has(sig)) return false
            seenText.add(sig)
            return true
        }).reverse()
        return list.filter(n => !root.isIgnoredNotification(n)).map(n => {
            const ticker = n.ticker ?? ""
            const appName = n.appName ?? ""
            const title = n.summary ?? n.title ?? ""
            const body = n.body ?? n.text ?? ""
            const publicId = n.publicId ?? n.key ?? ""

            let time
            const prev = existing[publicId]
            if (prev) {
                const contentChanged = (ticker !== prev.ticker)
                    || (body !== prev.body)
                if (contentChanged) {
                    time = Date.now()
                } else {
                    time = prev.time
                }
            } else if (typeof n.time === "number") {
                time = n.time
            } else if (n.time) {
                time = parseInt(n.time, 10)
            } else {
                time = Date.now()
            }
            const image = root._extractNotificationImage(n)
            return {
                publicId: publicId,
                appName: appName,
                summary: title || appName,
                body: body || ticker,
                ticker: ticker,
                time: time,
                dismissable: n.dismissable !== undefined
                    ? Boolean(n.dismissable)
                    : (n.isCancel !== false),
                iconPath: n.iconPath ?? "",
                image: image,
                actions: (n.actions ?? []).map(a => ({
                    key: a.key ?? "",
                    label: a.label ?? a.text ?? "",
                })),
                replyId: n.replyId ?? "",
                replyPlaceholder: n.replyPlaceholder ?? Translation.tr("Reply"),
                package: n.package ?? "",
                live: n.live === true,
            }
        })
    }

    function _extractNotificationImage(n) {
        const internalId = n.internalId ?? ""
        if (internalId.indexOf("com.google.android.youtube") >= 0) {
            const segments = internalId.split("|")
            if (segments.length >= 4) {
                const videoIdPart = segments[3]
                const videoId = videoIdPart.split("::")[0]
                if (videoId && videoId.length === 11) {
                    return "https://i.ytimg.com/vi/" + videoId + "/hqdefault.jpg"
                }
            }
        }
        return ""
    }

    function requestNotificationsRefresh() {
        // The ii tools phone's notifications arrive over the link, nothing to fetch.
        if (root._isIi(root.activeDeviceId)) {
            root.notifications = root._withLink([])
            return
        }
        if (!root.activeDeviceId) {
            root.notifications = []
            root._liveRelays = []
            return
        }
        // Invoke the Python one-shot fetcher instead of `qdbus-qt6`.
        // The qdbus-qt6 wrapping (`[Variant(QString): "..."]`) made every
        // notification line fail JSON.parse, so the manual refresh button
        // at the bottom of the Phone tab silently returned [] even when
        // the device actually had active notifications. The fetcher uses
        // the same DBus path as monitor.py and emits a single JSON array
        // line that StdioCollector parses cleanly.
        refresher.command = ["python3", root._fetchNotifsScriptPath,
                             root.activeDeviceId]
        refresher.running = true
    }

    Process {
        id: refresher
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const text = this.text
                if (!text || text.trim().length === 0) return
                try {
                    const parsed = JSON.parse(text.trim())
                    if (!Array.isArray(parsed)) {
                        console.warn("[KdeConnect] fetch_notifications: unexpected non-array response")
                        return
                    }
                    // Always overwrite — even with [] — so the UI matches
                    // the device's actual state after a manual refresh.
                    root.notifications = root._normaliseNotifications(parsed)
                } catch (e) {
                    console.warn("[KdeConnect] Failed to parse notifications:", e)
                }
            }
        }
        onExited: (code, status) => {
            // no-op
        }
    }

    function discardAllNotifications() {
        // Live updates only go when dismissed one by one.
        const list = root.notifications.filter(n => !n.live)
        for (const notif of list) {
            if (notif.dismissable !== false && notif.publicId) {
                // Use dismiss() on the per-notification leaf interface so the
                // notification is actually removed on the phone — see
                // discardNotification() for the full rationale. The previous
                // sendAction(devId, publicId, "cancel") was a no-op because
                // "cancel" isn't a registered action button on Android
                // notifications, so dismissing all from the sidebar left all
                // notifications still active in the phone's notification shade.
                const leafPath = "/modules/kdeconnect/devices/" + root.activeDeviceId +
                                 "/notifications/" + notif.publicId
                Quickshell.execDetached([
                    "bash", "-c",
                    "QDBUS=$(command -v qdbus-qt6 || command -v qdbus6 || command -v qdbus); " +
                    "$QDBUS org.kde.kdeconnect " + leafPath +
                    " org.kde.kdeconnect.device.notifications.notification.dismiss" +
                    " >/dev/null 2>&1 || true"
                ])
            }
        }
        root.notifications = root.notifications.filter(n => n.live)
    }

    function discardNotification(publicId) {
        if (!publicId) return
        if (root._isLinkId(publicId)) {
            IiLinkService.notifDismiss(publicId.slice(3))
            return
        }
        // Calls `dismiss()` on the per-notification leaf interface at
        // `/modules/kdeconnect/devices/<dev>/notifications/<publicId>`.
        // This is the *correct* way to dismiss a notification on the phone:
        // the dismiss() method sends an `isCancel=true` network packet to the
        // Android device, which calls NotificationManager.cancel(id) for the
        // matching notification.
        //
        // The previous implementation used
        //   sendAction(devId, publicId, "cancel")
        // which calls `org.kde.kdeconnect.device.notifications.sendAction(key, action)`
        // — but that method invokes a named ACTION button on the notification
        // (e.g. "Reply", "Mark as read") and treats "cancel" as just another
        // action_key. Since Android notifications don't expose a "cancel"
        // action button, the dismiss never reached the phone: the sidebar
        // removed the card from its local list, but the phone's notification
        // shade kept showing it. Using dismiss() actually cancels it on the
        // phone.
        const devId = root.activeDeviceId
        const leafPath = "/modules/kdeconnect/devices/" + devId +
                         "/notifications/" + publicId
        Quickshell.execDetached([
            "bash", "-c",
            "QDBUS=$(command -v qdbus-qt6 || command -v qdbus6 || command -v qdbus); " +
            "$QDBUS org.kde.kdeconnect " + leafPath +
            " org.kde.kdeconnect.device.notifications.notification.dismiss" +
            " >/dev/null 2>&1 || true"
        ])
        const idx = root.notifications.findIndex(n => n.publicId === publicId)
        if (idx >= 0) {
            const next = root.notifications.slice()
            next.splice(idx, 1)
            root.notifications = next
        }
    }

    function sendAction(devId, key, action) {
        if (root._isLinkId(key)) {
            IiLinkService.notifAction(key.slice(3), Number(action))
            return
        }
        if (!devId || !key) return
        const identity = root._shellQuote(key)
        const actionArg = root._shellQuote(action ?? "")
        root._call(devId, "notifications",
                   "org.kde.kdeconnect.device.notifications.sendAction",
                   [identity, actionArg])
    }

    function replyNotification(publicId, message) {
        if (!publicId || !message) return
        if (root._isLinkId(publicId)) {
            const n = root.notifications.find(x => x.publicId === publicId)
            if (!n || n.replyId === "") return
            IiLinkService.notifReply(publicId.slice(3), Number(n.replyId), message)
            root.actionFeedback(Translation.tr("Reply sent"), true)
            return
        }
        const devId = root.activeDeviceId
        const notif = root.notifications.find(n => n.publicId === publicId)
        if (!notif || !notif.replyId) return
        const replyId = root._shellQuote(notif.replyId)
        const msg = root._shellQuote(message)
        root._call(devId, "notifications",
                   "org.kde.kdeconnect.device.notifications.sendReply",
                   [replyId, msg])
        // KDE Connect emits `notificationUpdated` on the Android side after a
        // reply, but the daemon's IPC timing is racy — the monitor.py sync
        // sometimes fires before the phone has updated the body, so the QML
        // would keep showing the stale text. Force a delayed re-fetch so the
        // updated body (e.g. "You: hi") replaces the old one reliably.
        replyRefreshTimer.publicId = publicId
        replyRefreshTimer.restart()
        root.actionFeedback(Translation.tr("Reply sent"), true)
    }

    Timer {
        id: replyRefreshTimer
        interval: 800
        repeat: false
        property string publicId: ""
        onTriggered: root.requestNotificationsRefresh()
    }

    function isRinging(devId) {
        return root._isIi(devId) && IiLinkService.isRinging(devId)
    }

    readonly property bool activeRinging: root.isRinging(root.activeDeviceId)

    function findMyPhone(devId) {
        if (root._isIi(devId))
            return root._iiFeedback(IiLinkService.phoneAct(devId, "ring"), Translation.tr("Ringing the phone"))
        root._call(devId, "findmyphone",
                   "org.kde.kdeconnect.device.findmyphone.ring", [])
    }

    function stopRinging(devId) {
        if (root._isIi(devId))
            return root._iiFeedback(IiLinkService.phoneAct(devId, "ring", { on: false }), Translation.tr("Stopped ringing"))
    }

    function sendPing(devId, message) {
        if (root._isIi(devId))
            return root._iiFeedback(IiLinkService.phoneAct(devId, "ping", { text: message || "" }), Translation.tr("Ping sent"))
        const args = message ? [root._shellQuote(message)] : []
        root._call(devId, "ping",
                   "org.kde.kdeconnect.device.ping.sendPing", args)
    }

    function shareUrl(devId, url) {
        if (!url) return
        url = root._normalizeFileUrl(url)
        if (root._isIi(devId)) {
            if (String(url).startsWith("file://"))
                return root._iiFeedback(IiLinkService.sendFileToPhone(devId, FileUtils.trimFileProtocol(decodeURIComponent(url))),
                    Translation.tr("Sending to the phone"))
            return root._iiFeedback(IiLinkService.phoneAct(devId, "url", { url: String(url) }), Translation.tr("Sent to the phone"))
        }
        if (String(url).startsWith("file://")) {
            // Track the outgoing transfer so the daemon's own "transfer
            // finished/failed" notification (which the shell swallows) can be
            // re-published as a proper shell notification on completion.
            root._registerOutgoingShare(devId, String(url))
        }
        root._call(devId, "share",
                   "org.kde.kdeconnect.device.share.shareUrl",
                   [root._shellQuote(url)])
    }

    function shareText(devId, text) {
        if (!text) return
        if (root._isIi(devId))
            return root._iiFeedback(IiLinkService.phoneAct(devId, "text", { text: String(text) }), Translation.tr("Sent to the phone"))
        root._call(devId, "share",
                   "org.kde.kdeconnect.device.share.shareText",
                   [root._shellQuote(text)])
    }

    function sendClipboard(devId) {
        if (!devId) return
        if (root._isIi(devId))
            return root._iiFeedback(IiLinkService.sendClipboardToPhone(), Translation.tr("Clipboard sent to the phone"))
        root._call(devId, "clipboard",
                   "org.kde.kdeconnect.device.clipboard.sendClipboard", [])
    }

    /** Accepts an incoming pair request for a device (daemon method
     *  acceptPairing on the device object path). */
    function acceptPairing(devId) {
        if (!devId) return
        Quickshell.execDetached([
            "bash", "-c",
            "QDBUS=$(command -v qdbus-qt6 || command -v qdbus6 || command -v qdbus); " +
            "$QDBUS org.kde.kdeconnect /modules/kdeconnect/devices/" +
            devId + " org.kde.kdeconnect.device.acceptPairing " +
            ">/dev/null 2>&1 || true"
        ])
        root._removePairingRequest(devId)
        root.actionFeedback(Translation.tr("Pairing accepted"), true)
    }

    /** Cancels/declines an incoming pair request (daemon method
     *  cancelPairing on the device object path). */
    function declinePairing(devId) {
        if (!devId) return
        Quickshell.execDetached([
            "bash", "-c",
            "QDBUS=$(command -v qdbus-qt6 || command -v qdbus6 || command -v qdbus); " +
            "$QDBUS org.kde.kdeconnect /modules/kdeconnect/devices/" +
            devId + " org.kde.kdeconnect.device.cancelPairing " +
            ">/dev/null 2>&1 || true"
        ])
        root._removePairingRequest(devId)
        root.actionFeedback(Translation.tr("Pairing declined"), false)
    }

    /** Restarts the KDE Connect DBus monitor process. This triggers a fresh
     *  device enumeration and notification sync without reloading the shell. */
    function refreshDevices() {
        monitorProc.running = false
        root.ready = false
        Qt.callLater(() => root.startMonitor())
        root.actionFeedback(Translation.tr("Refreshing devices…"), true)
    }

    function mountSftp(devId) {
        if (!devId) return
        root._call(devId, "sftp",
                   "org.kde.kdeconnect.device.sftp.mount", [])
    }

    function unmountSftp(devId) {
        if (!devId) return
        root._call(devId, "sftp",
                   "org.kde.kdeconnect.device.sftp.unmount", [])
    }

    function browseFiles(devId) {
        if (!devId) return
        if (root._isIi(devId)) {
            if (!IiLinkService.browsePhoneFiles(devId.slice(8)))
                root.actionFeedback(Translation.tr("The phone is not sharing its files"), false)
            return
        }
        mountSftp(devId)
        sftpOpenTimer.devId = devId
        sftpOpenTimer.restart()
    }

    // ─── ADB reachability + intent dispatch (Phase 4 features) ────

    /** False while an external keeper owns the adb link: the shell then
     *  never connects, disconnects, pins or pings the phone; it only reads `adb devices`. */
    readonly property bool manageAdbConnection: Config.options.phone?.scrcpy?.manageAdbConnection ?? true

    /**
     * Checks whether ADB is reachable on the active device. Updates
     * `adbReachable` asynchronously. Called once on shell boot and
     * re-checked periodically (every 30s) for sticky state. The cache
     * avoids spawning `adb get-state` for every quick action.
     */
    Timer {
        id: adbProber
        interval: 30000
        repeat: true
        running: root.serviceEnabled && root.adbPresent
        onTriggered: root._probeAdb()
    }

    Process {
        id: adbProbeProc
        running: false
        command: {
            const c = (Config.options.phone && Config.options.phone.scrcpy) ? Config.options.phone.scrcpy : null
            const keep = root.manageAdbConnection
            const useWl = c && c.useWireless
            const wantIp = useWl ? root._kdeConnectIp(root.activeDeviceId) : ""
            const fallback = useWl ? root._resolveWirelessHost(root.activeDeviceId) : ""
            const fb = fallback ? root._shellQuote(fallback) : "''"
            const resolveIp = useWl
                ? "IP=$(" + root._mdnsDiscoverSnippet(wantIp) + "); "
                    + "if [ -n \"$IP\" ]; then echo \"MDNS:$IP\"; else IP=" + fb + "; fi; "
                : "IP=''; "
            return ["bash", "-c",
                "echo \"GEN:" + root._adbProbeGen + "\"; " +
                "if ! command -v adb >/dev/null 2>&1; then exit 1; fi; " +
                // With ADB_TCP_KEEPALIVE_INTERVAL=60 (hypr env.lua) the kernel
                // needs ~10 min to give up on a phone that dropped off Wi-Fi,
                // and until then `adb devices` keeps listing it and `adb
                // connect` answers "already connected". One trivial command
                // per network device finds a dead link within a probe; at two
                // a minute it still costs a locked phone a fraction of the
                // ~30 wakes a minute the default 1 s keepalive did.
                (keep ? "for S in $(adb devices | awk '$2==\"device\" && index($1, \":\") {print $1}'); do " +
                "  timeout 3 adb -s \"$S\" shell true >/dev/null 2>&1 || adb disconnect \"$S\" >/dev/null 2>&1; " +
                "done; " +
                resolveIp +
                "if [ -n \"$IP\" ]; then " +
                "  BASE=${IP%:*}; " +
                "  PIN=\"$BASE:5555\"; " +
                // A classic-TCP port pinned with `adb tcpip 5555` keeps
                // answering across the random TLS re-rolls, so it is tried
                // first and never torn down.
                "  adb connect \"$PIN\" >/dev/null 2>&1; " +
                "  PINOK=$(adb devices | awk -v p=\"$PIN\" '$1==p && $2==\"device\" {print p}'); " +
                // Android re-rolls the wireless-debugging port on every toggle,
                // leaving adb holding a dead `ip:oldport` entry that would keep
                // answering `adb devices`. Drop same-IP/other-port entries first.
                "  for S in $(adb devices | awk 'NF>1 && $1!=\"List\" {print $1}' | grep \"^${BASE}:\"); do " +
                "    [ \"$S\" = \"$IP\" ] || [ \"$S\" = \"$PIN\" ] || adb disconnect \"$S\" >/dev/null 2>&1; " +
                "  done; " +
                "  if [ -n \"$PINOK\" ]; then echo \"PINNED:$PIN\"; else adb connect \"$IP\" >/dev/null 2>&1; fi; " +
                "fi; " : "") +
                // A USB serial never contains a colon; prefer it over any
                // network target so a plugged-in phone always wins. The pinned
                // port comes next: it outlives the TLS port it was found with.
                // An external keeper may hold the pinned port too: it still
                // outranks a TLS port that dies with the next adbd restart.
                (keep ? "" : "PINOK=$(adb devices | awk '$2==\"device\" && $1 ~ /:5555$/ {print $1}' | head -n1); ") +
                // With several phones attached, the active one is found by its model, USB first.
                "SERIAL=$(adb devices -l | awk -v w=" + root._shellQuote(root._activeAdbModel) + " 'w != \"\" && $2==\"device\" { m = \"\"; u = 0; for (i = 3; i <= NF; i++) { if ($i ~ /^model:/) { m = tolower(substr($i, 7)); gsub(/[^a-z0-9]/, \"\", m) } if ($i ~ /^usb:/) u = 1 } if (m != w) next; if (u) { usb = $1; exit } if (net == \"\") net = $1 } END { print (usb != \"\" ? usb : net) }'); " +
                "if [ -z \"$SERIAL\" ]; then SERIAL=$(adb devices | awk '$2==\"device\" {print $1}' | grep -v ':' | head -n1); fi; " +
                "if [ -z \"$SERIAL\" ]; then SERIAL=\"$PINOK\"; fi; " +
                "if [ -z \"$SERIAL\" ]; then SERIAL=$(adb devices | awk '$2==\"device\" {print $1}' | head -n1); fi; " +
                "echo \"COUNT:$(adb devices | awk '$2==\"device\"' | wc -l)\"; " +
                "if [ -n \"$SERIAL\" ]; then echo \"SERIAL:$SERIAL\"; exit 0; fi; " +
                "exit 1"]
        }
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = this.text.split("\n")
                // A superseded run still finishes later, with the previous phone's state.
                if (lines[0].trim() !== "GEN:" + root._adbProbeGen) return
                let serial = ""
                let mdns = ""
                let pinned = ""
                let count = 0
                for (let i = 0; i < lines.length; i++) {
                    const line = lines[i].trim()
                    if (line.startsWith("SERIAL:")) serial = line.substring(7).trim()
                    else if (line.startsWith("MDNS:")) mdns = line.substring(5).trim()
                    else if (line.startsWith("PINNED:")) pinned = line.substring(7).trim()
                    else if (line.startsWith("COUNT:")) count = parseInt(line.substring(6).trim()) || 0
                }
                root.adbDeviceCount = count
                root.pinnedAdbHost = pinned
                // Assign unconditionally: leaving the previous serial in place
                // when the probe finds nothing is what made a changed port
                // stick forever, since adbTargetArgs() prefers it over the
                // freshly discovered mDNS host.
                root.resolvedAdbSerial = serial
                if (mdns.indexOf(":") > 0) root.mdnsWirelessHost = mdns
                // The probe exits 0 exactly when it prints a serial.
                const now = serial !== ""
                if (now !== root.adbReachable) {
                    root.adbReachable = now
                    if (root.stateChanged) root.stateChanged()
                }
                if (now && root._adbDeviceNameFor !== root.activeDeviceId) root._probeAdbDeviceName()
                root._flushAdbTargetCallbacks()
            }
        }
    }

    /** Bumped by every _probeAdb(); the probe echoes it so the output of a
     *  killed run is told apart from the current one. */
    property int _adbProbeGen: 0

    function _probeAdb() {
        root._adbProbeGen++
        adbProbeProc.running = false
        adbProbeProc.running = true
    }

    onAdbReachableChanged: if (root.adbReachable) root._probeAdbDeviceName()

    // When KDE Connect loses or regains the phone, or reaches it on another
    // address, the adb link most likely changed too: probe now (the probe
    // drops a dead link) instead of on the next 30 s tick. It is only a
    // shortcut: over Tailscale KDE Connect can stay up while the phone is
    // off Wi-Fi, so the probe's own check is what catches that case.
    readonly property string _activeKdeConnectIp: root._kdeConnectIp(root.activeDeviceId)
    on_ActiveKdeConnectIpChanged: root._checkWirelessAdbLink()

    function _checkWirelessAdbLink() {
        if (!root.serviceEnabled || !root.adbPresent) return
        if (root._adbTargetResolving) return
        root._probeAdb()
    }

    function _sanitizeAdbDeviceName(raw) {
        const text = String(raw ?? "").trim()
        // Devices that never had the setting written answer "null".
        if (text === "" || text === "null" || text === "undefined")
            return ""
        // Real device names are a single short line; stack traces (e.g.
        // "Error while accessing settings provider\njava.lang.NullPointerException...")
        // and shell diagnostics are multi-line or carry error markers.
        if (/[\r\n]/.test(text) || text.length > 64)
            return ""
        if (/^(error|failure|exception|java\.|cmd:|sh:|\/system\/bin\/|adb:)/i.test(text))
            return ""
        if (/\b(error while accessing settings provider|exception|nullpointerexception|securityexception|permission denied|can't find service|not found)\b/i.test(text))
            return ""
        return text
    }

    // KDE Connect only ever hands out the marketing model, so the phone's
    // real name has to come from Android itself.
    Process {
        id: adbDeviceNameProc
        running: false
        command: ["adb"].concat(root.adbTargetArgs())
            .concat(["shell", "settings", "get", "global", "device_name"])
        stdout: StdioCollector { id: adbDeviceNameOut }
        onExited: (code, status) => {
            if (code !== 0) return
            const name = root._sanitizeAdbDeviceName(adbDeviceNameOut.text)
            if (name === "") return
            root.adbDeviceName = name
            root._adbDeviceNameFor = root._adbDeviceNameTarget
        }
    }

    function _probeAdbDeviceName() {
        // ii tools names the phone itself.
        if (!root.adbReachable || root.activeDeviceId === "" || root._isIi(root.activeDeviceId)) return
        root._adbDeviceNameTarget = root.activeDeviceId
        adbDeviceNameProc.running = false
        adbDeviceNameProc.running = true
    }

    // ─── On-demand ADB target resolution ──────────────────────────
    // The 30s adbProber keeps state warm, but a wireless-debugging port
    // can change between two polls. Callers that are about to spawn an
    // adb/scrcpy command go through withAdbTarget() so the port is
    // rediscovered at use time instead of read from a stale cache.

    property var _adbTargetCallbacks: []
    property bool _adbTargetResolving: false

    /** Re-resolves the live ADB target, then invokes `callback(targetArgs)`
     *  with the same shape `adbTargetArgs()` returns. Concurrent calls are
     *  coalesced into a single probe. */
    function withAdbTarget(callback) {
        if (typeof callback !== "function") return
        root._adbTargetCallbacks = root._adbTargetCallbacks.concat([callback])
        if (root._adbTargetResolving) return
        root._adbTargetResolving = true
        adbTargetWatchdog.restart()
        root._probeAdb()
    }

    // adb and avahi-browse can both block; never leave a caller waiting on a
    // probe that will not come back — fall through to the cached target.
    Timer {
        id: adbTargetWatchdog
        interval: 6000
        repeat: false
        onTriggered: root._flushAdbTargetCallbacks()
    }

    function _flushAdbTargetCallbacks() {
        adbTargetWatchdog.stop()
        if (root._adbTargetCallbacks.length === 0) {
            root._adbTargetResolving = false
            return
        }
        const pending = root._adbTargetCallbacks
        root._adbTargetCallbacks = []
        root._adbTargetResolving = false
        const args = root.adbTargetArgs()
        for (let i = 0; i < pending.length; i++) pending[i](args)
    }

    // ─── mDNS discovery of the phone's wireless-debugging port ────
    // Android 11+ wireless debugging listens on a RANDOM port that changes
    // on every toggle/reboot. One long-lived avahi browse reports every
    // announce and goodbye as it happens, so a new port shows up within a
    // second instead of on the next poll. Only runs while wireless auto
    // mode is on.
    readonly property bool _mdnsBrowseWanted: root.serviceEnabled
        && root.manageAdbConnection
        && !!Config.options.phone && !!Config.options.phone.scrcpy
        && Config.options.phone.scrcpy.useWireless
        && Config.options.phone.scrcpy.autoWirelessIp
    // "iface;proto;name" -> "ip:port" for every resolved IPv4 service.
    property var _mdnsServices: ({})

    on_MdnsBrowseWantedChanged: {
        mdnsBrowseRestart.stop()
        mdnsBrowseProc.running = root._mdnsBrowseWanted
    }

    Process {
        id: mdnsBrowseProc
        running: false
        command: ["avahi-browse", "-rp", "_adb-tls-connect._tcp"]
        stdout: SplitParser {
            onRead: data => {
                const lines = String(data).split("\n")
                for (let i = 0; i < lines.length; i++) root._onMdnsLine(lines[i])
            }
        }
        onRunningChanged: {
            if (running) return
            root._mdnsServices = ({})
            root._pickMdnsHost()
        }
        // avahi-daemon restarts or a missing binary end the browse; retry
        // slowly rather than leaving discovery dead until the next reload.
        onExited: if (root._mdnsBrowseWanted) mdnsBrowseRestart.restart()
    }

    Timer {
        id: mdnsBrowseRestart
        interval: 15000
        onTriggered: mdnsBrowseProc.running = root._mdnsBrowseWanted
    }

    function _onMdnsLine(line) {
        const f = String(line).trim().split(";")
        if (f.length < 4) return
        const key = f[1] + ";" + f[2] + ";" + f[3]
        if (f[0] === "=" && f.length >= 9) {
            // IPv6 hosts can't be written as "ip:port" for adb.
            if (f[2] !== "IPv4" || !f[7] || !f[8]) return
            root._mdnsServices[key] = f[7] + ":" + f[8]
        } else if (f[0] === "-") {
            if (!(key in root._mdnsServices)) return
            delete root._mdnsServices[key]
        } else {
            return
        }
        root._pickMdnsHost()
    }

    /** Prefers the service on the active device's KDE Connect address, so
     *  a second phone on the network doesn't win. */
    function _pickMdnsHost() {
        const want = root._kdeConnectIp(root.activeDeviceId)
        let first = ""
        for (const k in root._mdnsServices) {
            const host = root._mdnsServices[k]
            if (want && host.split(":")[0] === want) {
                root.mdnsWirelessHost = host
                return
            }
            if (!first) first = host
        }
        root.mdnsWirelessHost = first
    }

    /** Host the last reconnect probe was fired for, so re-announces of the
     *  same service don't spawn a probe each time. */
    property string _lastMdnsProbedHost: ""

    // adbd restarts whenever the phone unlocks (and on every toggle/reboot),
    // and comes back on a fresh random port — the old one is dead the moment
    // the browse reports a new announce. Reconnect right there instead of
    // leaving ADB pointed at a dead port until the next 30 s poll.
    onMdnsWirelessHostChanged: {
        if (root.mdnsWirelessHost === "" || root.mdnsWirelessHost === root._lastMdnsProbedHost) return
        mdnsReconnectTimer.restart()
    }

    Timer {
        id: mdnsReconnectTimer
        interval: 400
        repeat: false
        onTriggered: {
            // A probe already in flight may have started before this port
            // was announced; come back once it is done rather than let the
            // announce go unanswered until the next poll.
            if (root._adbTargetResolving) {
                mdnsReconnectTimer.restart()
                return
            }
            root._lastMdnsProbedHost = root.mdnsWirelessHost
            root._probeAdb()
        }
    }

    // ─── Pinning ADB to a port that survives adbd restarts ────────
    // The random TLS port is not just inconvenient: every re-roll kills the
    // live adb connection, and with it any scrcpy window. `adb tcpip 5555`
    // puts adbd back on a fixed classic-TCP port that keeps answering across
    // those restarts, until the phone reboots.

    /** "ip:5555" while the pinned port is answering, empty otherwise. */
    property string pinnedAdbHost: ""

    /** IP the pin was last attempted for. A phone that refuses to pin must
     *  not be sent an adbd restart every 30 s. Cleared once a pin takes, so
     *  a reboot gets a fresh attempt. */
    property string _pinAttemptedFor: ""

    // Pinning restarts adbd, which drops whatever is connected right then —
    // so it only ever runs while nothing is mirroring.
    readonly property bool _wantsAdbPin: root.adbReachable
        && root.manageAdbConnection
        && !!Config.options.phone?.scrcpy?.useWireless
        && !!Config.options.phone?.scrcpy?.pinAdbPort
        && root.pinnedAdbHost === ""
        && !root.scrcpyRunning
        && root.resolvedAdbSerial.indexOf(":") > 0

    on_WantsAdbPinChanged: if (root._wantsAdbPin) adbPinTimer.restart()

    Timer {
        id: adbPinTimer
        interval: 1500
        repeat: false
        onTriggered: {
            if (!root._wantsAdbPin) return
            const serial = root.resolvedAdbSerial
            const ip = serial.split(":")[0]
            if (!ip || ip === root._pinAttemptedFor) return
            root._pinAttemptedFor = ip
            adbPinProc.command = ["bash", "-c",
                "S=" + root._shellQuote(serial) + "; IP=${S%:*}; "
                + "adb -s \"$S\" tcpip 5555 >/dev/null 2>&1 || exit 1; "
                // adbd needs a moment to come back up on the new port.
                + "for i in 1 2 3 4 5 6; do sleep 1; "
                + "  adb connect \"$IP:5555\" >/dev/null 2>&1; "
                + "  adb devices | grep -q \"^$IP:5555[[:space:]]\\+device\" && exit 0; "
                + "done; exit 1"]
            adbPinProc.running = false
            adbPinProc.running = true
        }
    }

    Process {
        id: adbPinProc
        running: false
        onExited: (code, status) => {
            if (code === 0) root._pinAttemptedFor = ""
            root._probeAdb()
        }
    }

    /**
     * Opens the Android app that originated a remote notification on the
     * phone. Launches scrcpy to mirror the phone screen AND uses ADB to
     * open the specific app, so the user sees the app opening in the
     * scrcpy window.
     *
     * The KDE Connect DBus does NOT expose the original Android Intent —
     * only the notification text, appName, and internalId. However, the
     * internalId contains the package name (format: "0|<package>|..."),
     * which we extracted in the Python scripts into the `package` field.
     *
     * Launch strategy:
     *   1. Always launch scrcpy to mirror the phone screen (so the user
     *      sees the app opening). scrcpy works even when the phone is
     *      locked — it mirrors the lock screen and the user can unlock
     *      by tapping on the scrcpy window.
     *   2. If we have a package name, run `adb shell monkey -p <pkg>` to
     *      open the app on the phone. Delayed by 1s to give scrcpy time
     *      to start mirroring first.
     *   3. If no package name, scrcpy is still launched — the user can
     *      open the app manually by tapping on the mirrored screen.
     */
    function openNotificationIntent(publicId) {
        const notif = root.notifications.find(n => n.publicId === publicId)
            ?? root.liveUpdates.find(n => n.publicId === publicId)
        if (!notif) return

        const pkg = notif.package || ""
        const appName = notif.appName || notif.summary || Translation.tr("the app")

        // Step 1: Always launch scrcpy so the user can see the phone screen.
        root.launchScrcpy(root.activeDeviceId)

        // Step 2: If we have a package, open the app via ADB.
        if (!pkg) {
            root.actionFeedback(
                Translation.tr("Opening scrcpy - tap the app on the mirrored screen"),
                true)
            return
        }

        const scrcpyConf = Config.options.phone ? Config.options.phone.scrcpy : null
        const useWireless = scrcpyConf ? scrcpyConf.useWireless : false
        const wirelessHost = useWireless ? root._resolveWirelessHost(root.activeDeviceId) : ""

        // Build shell command — delay monkey by 1s so scrcpy starts first.
        let cmd = ""
        if (wirelessHost.length > 0 && root.manageAdbConnection) {
            cmd += "adb connect " + root._shellQuote(wirelessHost) + " >/dev/null 2>&1; "
        }
        cmd += "sleep 1; "
        cmd += "adb shell monkey -p " + root._shellQuote(pkg) +
               " -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1"
        cmd += " && notify-send -i smartphone 'ii' " +
               root._shellQuote(Translation.tr("Opened %1 on phone").arg(appName)) +
               " || notify-send -i smartphone 'ii' " +
               root._shellQuote(Translation.tr("Could not open %1 - ADB unreachable").arg(appName))

        Quickshell.execDetached(["bash", "-c", cmd])
        root.actionFeedback(
            Translation.tr("Opening scrcpy + %1...").arg(appName),
            true)
    }

    // - ADB quick actions (Phase 5) -

    /** Screenshots the phone screen via `adb exec-out screencap`. Saves
     *  to ~/Pictures/PhoneScreenshots/<timestamp>.png. Returns void —
     *  completion is async via notify-send. */
    function adbScreenshot() {
        const ts = new Date().toISOString().replace(/[:.]/g, "-").slice(0, 19)
        Quickshell.execDetached(["bash", "-c",
            "DIR=\"$HOME/Pictures/PhoneScreenshots\"; " +
            "mkdir -p \"$DIR\"; " +
            "FILE=\"$DIR/screen-${ts}.png\"; " +
            "if command -v adb >/dev/null 2>&1 && " +
            "   adb get-state 2>/dev/null | grep -q device; then " +
            "  adb exec-out screencap -p > \"$FILE\" 2>/dev/null; " +
            "  if [ -s \"$FILE\" ]; then " +
            "    notify-send -i smartphone 'ii' 'Saved phone screenshot to ' \"$FILE\"; " +
            "  else " +
            "    rm -f \"$FILE\"; " +
            "    notify-send -i smartphone 'ii' 'Phone screenshot failed'; " +
            "  fi; " +
            "else " +
            "  notify-send -i smartphone 'ii' 'ADB was not reachable'; " +
            "fi"
        ])
        root.actionFeedback(Translation.tr("Screenshotting phone…"), true)
    }

    /** Enables TCP/IP mode on a USB-connected device so it can later be
     *  reached wirelessly on port 5555. Requires `adb` and a USB connection.
     *  Completion is reported via notify-send. */
    function enableWirelessAdb() {
        Quickshell.execDetached(["bash", "-c",
            "if command -v adb >/dev/null 2>&1 && " +
            "   adb get-state 2>/dev/null | grep -q device; then " +
            "  if adb tcpip 5555 >/dev/null 2>&1; then " +
            "    notify-send -i smartphone 'ii' " +
            "      '" + Translation.tr("Wireless ADB enabled on port 5555") + "'; " +
            "  else " +
            "    notify-send -i smartphone 'ii' " +
            "      '" + Translation.tr("Could not enable wireless ADB") + "'; " +
            "  fi; " +
            "else " +
            "  notify-send -i smartphone 'ii' " +
            "    '" + Translation.tr("ADB not connected via USB") + "'; " +
            "fi"
        ])
        root.actionFeedback(Translation.tr("Enabling wireless ADB…"), true)
    }

    /** Toggles phone screen power. Uses `adb shell input keyevent 26`
     *  (KEYCODE_POWER). Best-effort; silently ignored if ADB isn't ready. */
    function adbTogglePower() {
        Quickshell.execDetached(["bash", "-c",
            "adb shell input keyevent 26 >/dev/null 2>&1 || " +
            "notify-send -i smartphone 'ii' 'Could not toggle power on phone'"])
        root.actionFeedback(Translation.tr("Toggled phone power"), true)
    }

    /** Adjusts phone media volume via ADB. direction: +1 = up, -1 = down. */
    function adbChangeVolume(direction) {
        const key = direction > 0 ? "24" : "25"  // KEYCODE_VOLUME_UP / _DOWN
        Quickshell.execDetached(["bash", "-c",
            "adb shell input keyevent " + key + " >/dev/null 2>&1 || true"])
    }

    /** Mutes/unmutes phone ringer via ADB. */
    function adbToggleMute() {
        Quickshell.execDetached(["bash", "-c",
            "adb shell input keyevent 91 >/dev/null 2>&1 || true"])
    }

    /** Presses the Home button via ADB. */
    function adbHome() {
        Quickshell.execDetached(["bash", "-c",
            "adb shell input keyevent 3 >/dev/null 2>&1 || true"])
    }

    /** Presses the Back button via ADB. */
    function adbBack() {
        Quickshell.execDetached(["bash", "-c",
            "adb shell input keyevent 4 >/dev/null 2>&1 || true"])
    }

    /** Presses the Recents button via ADB. */
    function adbRecents() {
        Quickshell.execDetached(["bash", "-c",
            "adb shell input keyevent 187 >/dev/null 2>&1 || true"])
    }

    Timer {
        id: sftpOpenTimer
        property string devId: ""
        interval: 600
        repeat: false
        onTriggered: {
            if (!devId) return
            Quickshell.execDetached([
                "bash", "-c",
                "QDBUS=$(command -v qdbus-qt6 || command -v qdbus6 || command -v qdbus); "
                + "MOUNT=$($QDBUS org.kde.kdeconnect /modules/kdeconnect/devices/"
                + devId + "/sftp org.kde.kdeconnect.device.sftp.mountPoint 2>/dev/null); "
                + "if [ -z \"$MOUNT\" ]; then MOUNT=$($QDBUS org.kde.kdeconnect /modules/kdeconnect/devices/"
                + devId + "/sftp org.freedesktop.DBus.Properties.Get "
                + "org.kde.kdeconnect.device.sftp mountPoint 2>/dev/null "
                + " | sed 's/^.*: \"\\(.*\\)\"/\\1/'); fi; "
                + "if [ -n \"$MOUNT\" ]; then "
                + "  TARGET=\"$MOUNT\"; "
                + "  if [ -d \"$MOUNT/storage/emulated/0\" ]; then TARGET=\"$MOUNT/storage/emulated/0\"; fi; "
                // Prioritize the shell's standalone File Manager before gio/xdg-open.
                + "  FM=\"$HOME/.config/quickshell/ii/apps/filemanager.qml\"; "
                + "  if [ -f \"$FM\" ] && command -v qs >/dev/null 2>&1; then "
                + "    if qs -p \"$FM\" ipc call filemanager open \"$TARGET\" >/dev/null 2>&1; then exit 0; fi; "
                + "    qs -p \"$FM\" >/dev/null 2>&1 & "
                + "    for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do "
                + "      sleep 0.25; "
                + "      if qs -p \"$FM\" ipc call filemanager open \"$TARGET\" >/dev/null 2>&1; then exit 0; fi; "
                + "    done; "
                + "    exit 0; "
                + "  fi; "
                + "  if command -v gio >/dev/null 2>&1; then "
                + "    gio open \"$TARGET\" >/dev/null 2>&1 & exit 0; "
                + "  fi; "
                + "  xdg-open \"$TARGET\" >/dev/null 2>&1 & "
                + "fi"
            ])
        }
    }

    function sendFile(devId) {
        if (!devId) return
        filePicker.command = [
            "bash", "-c",
            "if command -v kdialog >/dev/null 2>&1; then "
            + "kdialog --getopenfilename \"$HOME\" --multiple 2>/dev/null | tr '\\n' '|'; "
            + "elif command -v zenity >/dev/null 2>&1; then "
            + "zenity --file-selection --multiple --separator '|' 2>/dev/null; "
            + "fi"
        ]
        filePicker.running = true
    }

    Process {
        id: filePicker
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const txt = this.text.trim()
                if (!txt) return
                const paths = txt.split("|").map(s => s.trim()).filter(s => s.length > 0)
                for (const p of paths) {
                    root.shareUrl(root.activeDeviceId, root._fileUrl(p))
                }
            }
        }
    }

    // ── Outgoing file transfer tracking ─────────────────────────────────
    // kdeconnectd posts a KNotification ("File transfer finished." /
    // "File transfer failed.") when an outgoing share job ends, but the
    // shell's notification server swallows everything from KDE Connect.
    // Every outgoing file:// share is registered here so that result
    // notification can be consumed (Notifications.qml hands it over) and
    // re-published as a real shell notification with translated text.

    // Pending entries older than this are dropped: the daemon can go silent
    // (device offline mid-transfer) and a stale entry would otherwise eat an
    // unrelated KDE Connect notification later.
    readonly property int outgoingTransferTimeoutMs: 10 * 60 * 1000
    property var pendingOutgoingTransfers: []

    function _fileUrl(path) {
        const clean = String(path).replace(/^file:\/\//, "").replace(/\/+$/, "");
        return "file:///" + clean.replace(/^\/+/, "")
            .split("/")
            .map(seg => encodeURIComponent(seg))
            .join("/");
    }

    function _normalizeFileUrl(url) {
        const raw = String(url);
        if (!raw.startsWith("file://"))
            return raw;
        const body = raw.slice(7);
        // Already percent-encoded (file manager URI lists): leave untouched.
        if (/%[0-9A-Fa-f]{2}/.test(body))
            return raw;
        if (!/[\s#?]|[^\x21-\x7E]/.test(body))
            return raw;
        return root._fileUrl(body);
    }

    function _registerOutgoingShare(devId, url) {
        root._reapOutgoingTransfers();
        const path = String(url).slice("file://".length);
        let fileName = "";
        try {
            fileName = decodeURIComponent(path.split("/").pop() || "");
        } catch (e) {
            fileName = path.split("/").pop() || "";
        }
        const queue = root.pendingOutgoingTransfers.slice();
        queue.push({
            devId: String(devId ?? ""),
            fileName: fileName || Translation.tr("a file"),
            startedAt: Date.now(),
        });
        root.pendingOutgoingTransfers = queue;
    }

    function _reapOutgoingTransfers() {
        const now = Date.now();
        const alive = root.pendingOutgoingTransfers.filter(t => now - t.startedAt < root.outgoingTransferTimeoutMs);
        if (alive.length !== root.pendingOutgoingTransfers.length)
            root.pendingOutgoingTransfers = alive;
    }

    // Anti-spam for desktop popups of phone notifications. Messaging apps
    // (Telegram forks above all) re-post every active chat notification on each
    // new message or when the app is opened, so the same text arrives over and
    // over. A popup whose normalised title + text was already shown in the
    // last `_phoneRepeatWindowMs` is dropped; each repeat extends the window.
    // Only exact repeats match, so a new message (different text) always shows.
    readonly property int _phoneRepeatWindowMs: 30 * 60 * 1000
    property var _recentPhonePopups: ({})

    function _phoneSignature(summary, body) {
        const norm = s => String(s ?? "").replace(/<[^>]*>/g, "").replace(/\s+/g, " ").trim().toLowerCase()
        return norm(summary) + "\u0001" + norm(body)
    }

    function isRepeatedPhoneNotification(summary, body) {
        const now = Date.now()
        const seen = root._recentPhonePopups
        for (const key in seen) {
            if (now - seen[key] > root._phoneRepeatWindowMs)
                delete seen[key]
        }
        const sig = root._phoneSignature(summary, body)
        const repeated = seen[sig] !== undefined
        seen[sig] = now
        return repeated
    }

    /**
     * Identifies junk / internal Android OS notifications (like System UI lockscreen
     * placeholders, keyguard counts, empty notifications) forwarded by KDE Connect
     * so they can be dropped rather than popping up noisy blank toasts on unlock.
     */
    function isIgnoredNotification(notification) {
        if (!notification) return true;

        const summary = String(notification.summary ?? notification.title ?? "").trim();
        const body = String(notification.body ?? notification.text ?? "").trim();
        const ticker = String(notification.ticker ?? "").trim();
        const pkg = String(notification.package ?? "").trim().toLowerCase();

        // ii tools relay copies live in liveUpdates, never as plain notifications.
        if (root.isLiveRelay(notification)) {
            return true;
        }

        // Android System UI package / Android internal framework notifications
        if (pkg === "com.android.systemui" || pkg === "android") {
            return true;
        }

        const summaryLower = summary.toLowerCase();
        const bodyLower = body.toLowerCase();
        const tickerLower = ticker.toLowerCase();

        // System UI / Android System titles in various languages
        const isSystemUiTitle = summaryLower === "system ui"
            || summaryLower === "systemui"
            || summaryLower === "com.android.systemui"
            || summaryLower === "android system"
            || summaryLower === "sistema android"
            || summaryLower === "iu do sistema"
            || summaryLower === "interface do sistema"
            || summaryLower === "system-ui"
            || summaryLower === "android-system"
            || summaryLower === "system"
            || summaryLower === "android";

        if (isSystemUiTitle) {
            return true;
        }

        // Lockscreen notification group count / placeholder summaries
        // Examples: "1 more notification", "2 more notifications", "1 notificação a mais", "1 outra notificação", etc.
        const placeholderRegex = /^\d+\s+(?:more\s+notifications?|notificaç(?:ão|ões)\s+a\s+mais|outras?\s+notificaç(?:ão|ões)|weitere\s+benachrichtigung(?:en)?|nouvelles?\s+notifications?|notificaciones?\s+más|notifications?\s+de\s+plus)/i;
        if (placeholderRegex.test(body) || placeholderRegex.test(summary) || placeholderRegex.test(ticker)) {
            return true;
        }

        // Keyguard unlock prompts
        const unlockRegex = /^(?:unlock\s+to\s+view|desbloqueie\s+para\s+ver|desbloquear\s+para\s+ver|zum\s+anzeigen\s+entsperren|déverrouiller\s+pour\s+afficher)/i;
        if (unlockRegex.test(body) || unlockRegex.test(summary) || unlockRegex.test(ticker)) {
            return true;
        }

        // Empty notifications (no summary, body, or ticker)
        if (!summary && !body && !ticker) {
            return true;
        }

        return false;
    }

    /** Called by Notifications.qml for every KDE Connect notification just
     *  before it would be swallowed. Returns true when this was the daemon's
     *  outgoing-transfer result; the transfer is then resolved and published
     *  as a shell notification, and the raw English one stays hidden. */
    function considerTransferNotification(notification) {
        if (root.pendingOutgoingTransfers.length === 0)
            return false;
        const appName = String(notification?.appName ?? "");
        if (!/kdeconnect/i.test(appName))
            return false;
        const text = String(notification?.summary ?? "") + " " + String(notification?.body ?? "");
        // Locale-tolerant: the share plugin titles the result "File transfer"
        // ("Transferência de arquivo" in pt) — the shared "transfer" stem is
        // what both have in common. Gated by the pending queue, so unrelated
        // KDE Connect notifications never match.
        if (!/transfer/i.test(text))
            return false;
        root._reapOutgoingTransfers();
        const queue = root.pendingOutgoingTransfers.slice();
        const transfer = queue.shift();
        root.pendingOutgoingTransfers = queue;
        root._publishTransferResult(transfer, /fail|falh|error|erro/i.test(text));
        return true;
    }

    function _publishTransferResult(transfer, failed) {
        const device = root._findDevice(transfer.devId);
        const deviceName = device?.name ?? Translation.tr("your device");
        Notifications.publishInternalNotification({
            appName: "KDE Connect",
            appIcon: "phonelink",
            summary: failed
                ? Translation.tr("File transfer failed")
                : Translation.tr("File sent"),
            body: failed
                ? Translation.tr("Could not send %1 to %2").arg(transfer.fileName).arg(deviceName)
                : Translation.tr("%1 was sent to %2").arg(transfer.fileName).arg(deviceName),
            urgency: failed ? "critical" : "normal",
            expireTimeout: failed ? -1 : 6000,
        });
    }

    function _call(devId, plugin, fullMethod, args) {
        if (!devId) return
        const path = "/modules/kdeconnect/devices/" + devId + "/" + plugin
        const argString = (args || []).join(" ")
        Quickshell.execDetached([
            "bash", "-c",
            "QDBUS=$(command -v qdbus-qt6 || command -v qdbus6 || command -v qdbus); " +
            "$QDBUS org.kde.kdeconnect " + path + " " + fullMethod
                + (argString.length > 0 ? " " + argString : "")
                + " >/dev/null 2>&1 || true"
        ])
    }

    property string _wirelessPromptDevId: ""

    function promptWirelessConnect(devId) {
        // Auto mode: skip the IP:port dialog entirely — resolve the host
        // live from KDE Connect and connect straight away.
        const c = (Config.options.phone && Config.options.phone.scrcpy) ? Config.options.phone.scrcpy : null
        if (c && c.autoWirelessIp && root._resolveWirelessHost(devId)) {
            c.useWireless = true
            root.launchScrcpy(devId, "wireless")
            return
        }

        root._wirelessPromptDevId = devId || ""
        wirelessPromptProc.command = [
            "bash", "-c",
            "PREV_IP=$(jq -r '.phone.scrcpy.wirelessIp' " + root._shellQuote(Directories.shellConfigPath) + " 2>/dev/null || echo ''); "
            + "PREV_PORT=$(jq -r '.phone.scrcpy.wirelessPort' " + root._shellQuote(Directories.shellConfigPath) + " 2>/dev/null || echo '5555'); "
            + "if [ -z \"$PREV_PORT\" ] || [ \"$PREV_PORT\" = \"null\" ]; then PREV_PORT='5555'; fi; "
            + "if [ -z \"$PREV_IP\" ] || [ \"$PREV_IP\" = \"null\" ]; then PREV_VAL='192.168.1.50:5555'; else PREV_VAL=\"${PREV_IP}:${PREV_PORT}\"; fi; "
            + "if command -v kdialog >/dev/null 2>&1; then "
            + "  kdialog --inputbox \"Enter Device IP and Port:\" \"$PREV_VAL\" 2>/dev/null; "
            + "elif command -v zenity >/dev/null 2>&1; then "
            + "  zenity --entry --title=\"scrcpy Wireless\" --text=\"Enter Device IP and Port (IP:PORT):\" --entry-text=\"$PREV_VAL\" 2>/dev/null; "
            + "fi"
        ]
        wirelessPromptProc.running = true
    }

    Process {
        id: wirelessPromptProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                const txt = this.text.trim()
                if (!txt || txt === "") return
                
                let ip = txt
                let port = "5555"
                const colonIdx = txt.indexOf(":")
                if (colonIdx >= 0) {
                    ip = txt.substring(0, colonIdx).trim()
                    port = txt.substring(colonIdx + 1).trim()
                }
                
                if (ip !== "") {
                    if (Config.options.phone && Config.options.phone.scrcpy) {
                        Config.options.phone.scrcpy.wirelessIp = ip
                        Config.options.phone.scrcpy.wirelessPort = port
                        Config.options.phone.scrcpy.useWireless = true
                        // User typed an explicit IP — respect it over auto.
                        Config.options.phone.scrcpy.autoWirelessIp = false
                    }
                    root.launchScrcpy(root._wirelessPromptDevId, "wireless")
                }
            }
        }
    }

    function _shellQuote(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'"
    }

    /** Bash pipeline that prints "ip:port" for the phone's Android 11+
     *  wireless-debugging endpoint (_adb-tls-connect._tcp), discovered via
     *  mDNS with avahi. This is how we learn the CURRENT random port. When
     *  `wantIp` is given, the line whose address matches it wins (so the
     *  right phone is picked with several on the LAN); otherwise the first
     *  discovered service is used. Prints nothing if avahi is missing or no
     *  service is advertised. */
    function _mdnsDiscoverSnippet(wantIp) {
        const want = root._shellQuote(wantIp || "")
        return "avahi-browse -rpt _adb-tls-connect._tcp 2>/dev/null | "
            + "awk -F';' -v want=" + want + " '"
            + "/^=/ { if (want != \"\" && $8 == want) { print $8\":\"$9; found = 1; exit } "
            + "if (f == \"\") f = $8\":\"$9 } "
            + "END { if (!found && f != \"\") print f }'"
    }

    /** First non-empty LAN address KDE Connect currently reports for the
     *  device — the address it is actively using, so it stays correct
     *  across DHCP/VPN changes. Empty string if none is known yet. */
    function _kdeConnectIp(devId) {
        const dev = root._findDevice(devId || root.activeDeviceId)
        if (!dev) return ""
        const addrs = dev.reachableAddresses || []
        for (let i = 0; i < addrs.length; i++) {
            const a = String(addrs[i]).trim()
            if (a.length > 0) return a
        }
        return ""
    }

    /** Resolves the wireless ADB target as "ip:port". In auto mode the IP
     *  comes from KDE Connect (falling back to the manual field if KDE
     *  Connect has nothing yet); in manual mode it's the configured field.
     *  Returns "" when no IP is available. */
    function _resolveWirelessHost(devId) {
        const c = (Config.options.phone && Config.options.phone.scrcpy) ? Config.options.phone.scrcpy : null
        if (!c) return ""
        // Auto mode: prefer the mDNS-discovered host — it carries the phone's
        // current wireless-debugging port. Only trust the cache when its IP
        // matches this device (or the device's IP is unknown).
        if (c.autoWirelessIp && root.mdnsWirelessHost.indexOf(":") > 0) {
            const mip = root.mdnsWirelessHost.split(":")[0]
            const kip = root._kdeConnectIp(devId)
            if (!kip || mip === kip) return root.mdnsWirelessHost
        }
        const port = (c.wirelessPort && String(c.wirelessPort).trim() !== "")
            ? String(c.wirelessPort).trim() : "5555"
        let ip = ""
        if (c.autoWirelessIp) ip = root._kdeConnectIp(devId)
        if (!ip) ip = (c.wirelessIp || "").trim()
        if (!ip) return ""
        return (ip.indexOf(":") < 0) ? (ip + ":" + port) : ip
    }

    /**
     * Shared ADB/scrcpy selector arguments for the PhoneScrcpyService.
     *
     * USB mode intentionally leaves the target implicit: adb selects the
     * connected device, while wireless mode must select KDE Connect's live
     * ip:port target. The short `-s` form is accepted by both adb and scrcpy.
     */
    function adbTargetArgs() {
        // With a single attached device, naming it is pure downside: adb
        // already targets it implicitly, and a wireless serial resolved a
        // moment ago may point at a port the phone has since re-rolled.
        if (root.adbDeviceCount === 1)
            return []
        if (root.resolvedAdbSerial)
            return ["-s", root.resolvedAdbSerial]
        const scrcpyConfig = Config.options?.phone?.scrcpy
        if (!scrcpyConfig?.useWireless)
            return []

        const host = root.resolvedWirelessHost
        return host ? ["-s", host] : []
    }

    /** True when the device adb will use is reached over the network: an
     *  `ip:port` serial, or the name adb gives a phone it joined by mDNS. */
    readonly property bool adbOverNetwork: root.resolvedAdbSerial.indexOf(":") > 0
        || root.resolvedAdbSerial.indexOf("._adb-tls-connect") > 0

    /** Frame rate, bit rate and size for a scrcpy session. Over the network
     *  `phone.scrcpy.wireless` caps them; it never loosens what the user set.
     *  `baseMaxSize` overrides `maxSize` (the sidebar sizes its own stream). */
    function scrcpyStreamCaps(baseMaxSize, overNetwork, weakLink) {
        const opts = Config.options?.phone?.scrcpy
        const caps = {
            "maxFps": opts?.maxFps ?? 0,
            "bitRate": String(opts?.bitRate ?? "").trim(),
            "maxSize": baseMaxSize !== undefined ? baseMaxSize : (opts?.maxSize ?? 0)
        }
        const wl = opts?.wireless
        const network = overNetwork !== undefined ? overNetwork : root.adbOverNetwork
        if (!network || !(wl?.limit ?? true)) return caps

        const effFps = weakLink ? 60 : (wl?.maxFps ?? 60)
        const effSize = weakLink ? 1600 : (wl?.maxSize ?? 0)
        const effRate = weakLink ? "4M" : String(wl?.bitRate ?? "14M").trim()

        caps.maxFps = root._tighterCap(caps.maxFps, effFps)
        caps.maxSize = root._tighterCap(caps.maxSize, effSize)
        const userBps = root._bitRateBps(caps.bitRate)
        const wlBps = root._bitRateBps(effRate)
        const rawBitRate = String(opts?.bitRate ?? "").trim()
        const userLoweredBase = rawBitRate !== "" && rawBitRate !== "8M" && rawBitRate !== "20M"
        if (wlBps > 0 && (userBps <= 0 || wlBps < userBps || (!weakLink && !userLoweredBase))) {
            caps.bitRate = effRate
        }
        return caps
    }

    // 0 means "no cap", so the tighter of two caps is the smaller nonzero one.
    function _tighterCap(a, b) {
        if (!(a > 0)) return b > 0 ? b : 0
        if (!(b > 0)) return a
        return Math.min(a, b)
    }

    // scrcpy's bit-rate syntax: a number with an optional K/M suffix.
    function _bitRateBps(text) {
        const m = /^(\d+(?:\.\d+)?)\s*([kKmMgG]?)$/.exec(String(text ?? "").trim())
        if (!m) return 0
        const mult = { "": 1, "k": 1e3, "m": 1e6, "g": 1e9 }[m[2].toLowerCase()]
        return parseFloat(m[1]) * mult
    }

    function launchScrcpy(devId, mode, deepLink) {
        if (!devId) return

        // Pre-flight check: ADB must be reachable (USB debugging or wireless).
        // Without it, scrcpy has no device to connect to and the error is
        // just "unknown" — unhelpful. Early return with a descriptive message.
        if (!root.adbReachable) {
            const wirelessHostPreflight = root._resolveWirelessHost(devId)
            // Without the shell's own `adb connect` below, a known host is no way in.
            if (!wirelessHostPreflight || mode === "usb" || !root.manageAdbConnection) {
                root.scrcpyLaunchError = Translation.tr("Phone not connected via ADB.\n\n"
                    + "To mirror your screen you need ADB access:\n"
                    + "  • USB: plug your phone AND enable USB debugging\n"
                    + "    (Settings → Developer options → USB debugging)\n"
                    + "  • Wireless: enable Wireless debugging in\n"
                    + "    Developer options, pair via ADB, then set\n"
                    + "    the IP in Phone → scrcpy settings.\n\n"
                    + "Scrcpy launches once ADB detects your phone.")
                root.actionFeedback(Translation.tr("scrcpy needs ADB — connect via USB or configure wireless"), false)
                return
            }
        }

        root.scrcpyLaunchError = ""
        // Instant UI feedback: turn on the launching flag before the
        // scrcpyStatusTimer has had a chance to poll pgrep. The flag is
        // cleared by checkScrcpyRunningProc.onExited once the process
        // is confirmed, or by scrcpyLaunchFallbackTimer after 10s.
        root.scrcpyLaunching = true
        scrcpyLaunchFallbackTimer.restart()
        const dev = root._findDevice(devId)
        const name = dev ? dev.name : ""
        const nick = "ii scrcpy - " + (name || devId)

        let scrcpyArgs = [
            "scrcpy",
            "--window-title=" + root._shellQuote(nick)
        ]

        // If a deep link is provided (from a notification intent), pass it as
        // --start-app=<package> when possible. scrcpy 3.0+ supports the
        // `--start-app=<package>` shorthand. For older versions we fall back
        // to adb am start BEFORE launching scrcpy (in the bash command).
        if (deepLink) {
            if (deepLink.package) {
                scrcpyArgs.push("--start-app=" + root._shellQuote(deepLink.package))
            } else if (deepLink.action) {
                // Will be dispatched via adb before scrcpy launches.
            }
        }

        let stayAwake = true
        let turnScreenOff = true
        let noPowerOn = true
        let noAudio = false
        let showTouches = false
        let fullscreen = false
        let alwaysOnTop = false
        let maxFps = 60
        let bitRate = "8M"
        let maxSize = 0
        let videoBuffer = 80
        let useWireless = false
        let wirelessIp = ""
        let wirelessPort = "5555"
        let showTerminal = false

        if (Config.options.phone && Config.options.phone.scrcpy) {
            const scrcpyConf = Config.options.phone.scrcpy
            stayAwake = scrcpyConf.stayAwake
            turnScreenOff = scrcpyConf.turnScreenOff
            noPowerOn = scrcpyConf.noPowerOn
            noAudio = scrcpyConf.noAudio
            showTouches = scrcpyConf.showTouches
            fullscreen = scrcpyConf.fullscreen
            alwaysOnTop = scrcpyConf.alwaysOnTop
            maxFps = scrcpyConf.maxFps
            bitRate = scrcpyConf.bitRate
            maxSize = scrcpyConf.maxSize
            videoBuffer = scrcpyConf.videoBuffer
            showTerminal = scrcpyConf.showTerminal

            if (mode === "wireless") {
                useWireless = true
                wirelessIp = scrcpyConf.wirelessIp
                wirelessPort = scrcpyConf.wirelessPort
            } else if (mode === "usb") {
                useWireless = false
            } else {
                useWireless = scrcpyConf.useWireless
                wirelessIp = scrcpyConf.wirelessIp
                wirelessPort = scrcpyConf.wirelessPort
            }
        }

        if (stayAwake) scrcpyArgs.push("--stay-awake")
        if (turnScreenOff) scrcpyArgs.push("--turn-screen-off")
        if (noPowerOn) scrcpyArgs.push("--no-power-on")
        if (noAudio) scrcpyArgs.push("--no-audio")
        if (showTouches) scrcpyArgs.push("--show-touches")
        if (fullscreen) scrcpyArgs.push("--fullscreen")
        if (alwaysOnTop) scrcpyArgs.push("--always-on-top")

        // Network sessions get the wireless caps: the resolved serial says how
        // adb will reach the phone; without one, the mode picked above does.
        const caps = root.scrcpyStreamCaps(maxSize, root.resolvedAdbSerial ? root.adbOverNetwork : useWireless)
        if (caps.maxFps > 0) scrcpyArgs.push("--max-fps=" + caps.maxFps)
        if (caps.bitRate !== "") scrcpyArgs.push("--video-bit-rate=" + caps.bitRate)
        if (caps.maxSize > 0) scrcpyArgs.push("--max-size=" + caps.maxSize)
        if (videoBuffer > 0) scrcpyArgs.push("--video-buffer=" + videoBuffer)

        let baseCmd = ""
        if (root.resolvedAdbSerial) {
            scrcpyArgs.push("-s", root._shellQuote(root.resolvedAdbSerial))
        } else if (useWireless && root.manageAdbConnection) {
            // Android 11+ wireless debugging uses a RANDOM port that changes
            // on every toggle/reboot, so resolve the live ip:port via mDNS
            // (avahi) at launch time. Fall back to the KDE Connect / manual
            // host (e.g. legacy `adb tcpip 5555`) when mDNS finds nothing.
            const wantIp = root._kdeConnectIp(devId)
            const fallback = root._resolveWirelessHost(devId)
            const fb = fallback ? root._shellQuote(fallback) : "''"
            baseCmd = "HOST=$(" + root._mdnsDiscoverSnippet(wantIp) + "); "
                + "[ -z \"$HOST\" ] && HOST=" + fb + "; "
                + "adb connect \"$HOST\" && "
            // Unquoted so the shell expands $HOST inside the same bash -c.
            scrcpyArgs.push("--serial=\"$HOST\"")
        }

        // Deep-link pre-launch: if we got an `am start` intent from a
        // notification action, dispatch it BEFORE scrcpy so the target
        // activity is in the foreground when the mirror window opens.
        let deepLinkCmd = ""
        if (deepLink && deepLink.action) {
            const actionArg = root._shellQuote(deepLink.action)
            const dataArg = deepLink.data ? " -d " + root._shellQuote(deepLink.data) : ""
            deepLinkCmd = "adb shell am start -a " + actionArg + dataArg + " >/dev/null 2>&1; "
        }

        const terminal = Config.options.apps.terminal || "kitty -1"
        const fullScrcpyCmd = deepLinkCmd + baseCmd + scrcpyArgs.join(" ")

        if (showTerminal) {
            const shellCmd = fullScrcpyCmd + " || { echo ''; echo 'scrcpy exited with error.'; echo 'Press Enter to close...'; read -r; }"
            Quickshell.execDetached([
                "bash", "-c",
                terminal + " -e sh -c " + root._shellQuote(shellCmd) + " &"
            ])
        } else {
            // Capture stderr so the notify-send shows the REAL error instead
            // of a generic "Failed to start" message. The previous generic
            // message made it impossible to diagnose why scrcpy was failing
            // (e.g., "device not found", "unknown option", ADB auth issues).
            // Enhanced: also check adb devices when stderr is empty, so the
            // user gets a human-readable hint instead of "unknown error".
            const shellCmd = "ERRFILE=$(mktemp); (" + fullScrcpyCmd + ") 2>\"$ERRFILE\" || { ERR=$(head -5 \"$ERRFILE\"); if [ -z \"$ERR\" ]; then ADB_DEVICES=$(adb devices 2>/dev/null | grep -v 'List of devices' | grep -v '^$' | wc -l); if [ \"$ADB_DEVICES\" = \"0\" ]; then HINT='No device detected via ADB.\nConnect via USB (USB debugging) or configure\nwireless debugging in Phone → scrcpy settings.'; else HINT='scrcpy exited but ADB is connected.\nCheck that the phone screen is unlocked and\nthe ADB authorization is accepted.'; fi; notify-send 'scrcpy Mirror' \"$HINT\" -i smartphone; else notify-send 'scrcpy Mirror' \"scrcpy failed:\n${ERR}\" -i smartphone; fi; }; rm -f \"$ERRFILE\""
            Quickshell.execDetached([
                "bash", "-c",
                shellCmd + " &"
            ])
        }
    }

    Connections {
        target: Persistent
        ignoreUnknownSignals: true
        function onReadyChanged() {
            if (Persistent.ready) {
                root._initNotificationsCache()
                if (Persistent.states.sidebar.policies.phone
                        && Persistent.states.sidebar.policies.phone.activeDeviceId) {
                    root.activeDeviceId =
                        Persistent.states.sidebar.policies.phone.activeDeviceId
                }
                root._sanitiseActiveDevice()
                // Restore the last seen notifications for the active device
                // while the DBus monitor is still handshaking.
                const cached = root._getCachedNotifications(root.activeDeviceId)
                if (cached.length > 0 && root.notifications.length === 0) {
                    root.notifications = cached
                }
            }
        }
    }

    Timer {
        id: cacheSaveTimer
        interval: 2000
        repeat: false
        onTriggered: root._saveNotificationsCache()
    }

    function _initNotificationsCache() {
        try {
            const raw = Persistent.states.sidebar.policies.phone
                            ? Persistent.states.sidebar.policies.phone.cachedNotificationsJson
                            : ""
            root._notificationsCache = raw ? JSON.parse(raw) : {}
        } catch (e) {
            root._notificationsCache = {}
        }
    }

    function _saveNotificationsCache() {
        if (!root.activeDeviceId) return
        // A live update is only true while the phone keeps sending it.
        const slim = root.notifications.filter(n => !n.live).map(n => ({
            publicId: n.publicId,
            appName: n.appName,
            summary: n.summary,
            body: n.body,
            ticker: n.ticker,
            time: n.time,
            package: n.package,
            replyId: n.replyId,
            replyPlaceholder: n.replyPlaceholder,
            dismissable: n.dismissable,
            iconPath: n.iconPath,
            image: n.image,
            actions: (n.actions || []).map(a => ({ key: a.key, label: a.label }))
        }))
        root._notificationsCache[root.activeDeviceId] = {
            timestamp: Date.now(),
            notifications: slim
        }
        if (Persistent.states.sidebar.policies.phone) {
            Persistent.states.sidebar.policies.phone.cachedNotificationsJson =
                JSON.stringify(root._notificationsCache)
        }
    }

    function _getCachedNotifications(devId) {
        if (!devId) return []
        const entry = root._notificationsCache[devId]
        return entry && Array.isArray(entry.notifications)
            ? root._normaliseNotifications(entry.notifications)
            : []
    }

    /** Opens the phone's Extended unlock (Smart Lock) screen.
     *
     *  Android gives a desktop no way to register itself as trusted — the
     *  phone has to be told once, and only the phone can be told. All this
     *  does is put the user on the right screen with the phone awake.
     */
    // ─── Typing on the phone from the PC (Remote Keyboard) ───
    // Once "KDE Connect Remote Keyboard" is the phone's input method and a
    // text field has it, anything sent here is typed there — no mirror needed.
    property var _remoteKeyboardStates: ({})
    readonly property bool remoteKeyboardActive: root.activeDeviceId.length > 0
        && root._remoteKeyboardStates[root.activeDeviceId] === true

    /** KDE Connect's special key codes (the mousepad protocol's). */
    readonly property var remoteSpecialKeys: ({
        "backspace": 1, "tab": 2, "left": 4, "up": 5, "right": 6, "down": 7,
        "pageup": 8, "pagedown": 9, "home": 10, "end": 11, "enter": 12,
        "delete": 13, "escape": 14
    })

    /** Types `text` into the phone's focused field. */
    function sendRemoteText(text: string): void {
        if (!text || root.activeDeviceId.length === 0) return
        root._sendRemoteKey(text, 0, false, false, false)
    }

    /** A named key from `remoteSpecialKeys`, or one character with modifiers
     *  (Ctrl+A, Ctrl+C...). */
    function sendRemoteKey(key: string, shift: bool, ctrl: bool, alt: bool): void {
        const special = root.remoteSpecialKeys[key] ?? 0
        root._sendRemoteKey(special > 0 ? "" : key, special, shift, ctrl, alt)
    }

    function _sendRemoteKey(key, special, shift, ctrl, alt) {
        if (root.activeDeviceId.length === 0) return
        // "--" so a key that starts with "-" is not read as an option.
        Quickshell.execDetached(["busctl", "--user", "--", "call", "org.kde.kdeconnect",
            "/modules/kdeconnect/devices/" + root.activeDeviceId + "/remotekeyboard",
            "org.kde.kdeconnect.device.remotekeyboard", "sendKeyPress", "sibbbb",
            key, String(special), String(shift), String(ctrl), String(alt), "false"])
    }

    // ─── Shell actions on the phone (Run Command plugin) ─────
    // The phone lists these under KDE Connect → Run command: mirror, record,
    // media, mute, lock. Written into kdeconnect's own config for the active
    // device; the user's own commands there are left alone.
    readonly property string _runCommandsKey: root.ready && root._enabled && root.activeDeviceId.length > 0
        ? root.activeDeviceId + ":" + ((Config.options?.phone?.remoteCommands ?? true) ? "enable" : "disable")
        : ""
    on_RunCommandsKeyChanged: if (root._runCommandsKey.length > 0) runCommandsDebounce.restart()

    Timer {
        id: runCommandsDebounce
        interval: 1500
        repeat: false
        onTriggered: {
            if (root._runCommandsKey.length === 0) return
            const parts = root._runCommandsKey.split(":")
            runCommandsProc.running = false
            runCommandsProc.command = ["python3", Quickshell.shellPath("scripts/phone/kdeconnect_runcommands.py"), parts[0], parts[1]]
            runCommandsProc.running = true
        }
    }

    Process {
        id: runCommandsProc
        running: false
        stderr: SplitParser {
            onRead: line => console.warn("[KdeConnectService] run commands:", line)
        }
    }

    function openExtendedUnlockSettings() {
        const target = root.adbTargetArgs().map(a => root._shellQuote(a)).join(" ")
        trustSettingsProc.command = ["bash", "-c",
            "adb " + target + " shell input keyevent 224 >/dev/null 2>&1; " +
            "adb " + target + " shell am start -n " +
            "com.google.android.gms/.trustagent.TrustAgentSearchEntryPointActivity >/dev/null 2>&1 " +
            "|| adb " + target + " shell am start -a android.settings.SECURITY_SETTINGS >/dev/null 2>&1"]
        trustSettingsProc.running = false
        trustSettingsProc.running = true
    }

    Process {
        id: trustSettingsProc
        running: false
    }

    function killScrcpy() {
        // Only kill scrcpy MIRROR processes (ones with --window-title).
        // The PhoneMicService also uses scrcpy with --audio-source=mic and
        // --no-window; killing it here would silently stop the phone
        // microphone while the mic card still shows "running".
        //
        // Uses `for pid in $(pgrep ...)` instead of `pgrep | while read`
        // for the same reason as checkScrcpyRunningProc — the pipe form
        // runs in a subshell (though `kill $pid` works in a subshell,
        // we keep the pattern consistent).
        // The sidebar's embedded session and the app windows are not the
        // mirror: PhoneMirrorService and the app list own those.
        Quickshell.execDetached(["bash", "-c",
            "for pid in $(pgrep -x scrcpy 2>/dev/null); do " +
            "  CMD=$(tr '\\0' ' ' < /proc/$pid/cmdline 2>/dev/null); " +
            "  case \"$CMD\" in " +
            "    *ii-phone-embed-*|*ii-phone-app-*) ;; " +
            "    *--window-title*) kill $pid 2>/dev/null ;; " +
            "  esac; " +
            "done"])
        root.scrcpyRunning = false
        root.scrcpyLaunching = false
        root.scrcpyLaunchError = ""
        scrcpyLaunchFallbackTimer.stop()
    }

    /**
     * Raises the existing scrcpy SDL window on top of the Z stack without
     * relaunching the process. Falls back to launching scrcpy if the window
     * vanished (e.g., user closed it manually between poll and click).
     *
     * Uses `wmctrl` if available; otherwise falls back to
     * `hyprctl dispatch focuswindow` regex.
     */
    function focusScrcpyWindow() {
        // Hyprland evaluates `hyprctl dispatch` as Lua when the config is a
        // Lua file, where the classic `focuswindow <selector>` form is a
        // syntax error — and hyprctl still exits 0, so the reply body is the
        // only thing that says whether it took.
        Quickshell.execDetached(["bash", "-c",
            "if command -v wmctrl >/dev/null 2>&1; then " +
            "  wmctrl -a 'ii scrcpy' 2>/dev/null && exit 0; " +
            "fi; " +
            "command -v hyprctl >/dev/null 2>&1 || exit 0; " +
            "hyprctl dispatch focuswindow 'class:^(scrcpy)$' 2>/dev/null | grep -qi '^ok' && exit 0; " +
            "hyprctl dispatch 'hl.dsp.focus{window=\"class:^(scrcpy)$\"}' >/dev/null 2>&1"
        ])
    }

    Timer {
        id: scrcpyStatusTimer
        interval: 10000
        running: root.serviceEnabled
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            checkScrcpyRunningProc.running = false
            checkScrcpyRunningProc.running = true
        }
    }

    // 1s tick for the scrcpy elapsed counter.
    Timer {
        id: scrcpyElapsedTicker
        interval: 1000
        repeat: true
        running: root.scrcpyRunning
        onTriggered: root.scrcpyElapsedMs += 1000
    }

    // Safety net: if 10s pass and the pgrep poller never detected scrcpy
    // running, drop the launching flag so the UI doesn't stay stuck in the
    // "active" state forever (happens if scrcpy failed to start, e.g.,
    // missing binary or ADB auth rejected).
    Timer {
        id: scrcpyLaunchFallbackTimer
        interval: 10000
        repeat: false
        onTriggered: root.scrcpyLaunching = false
    }

    Process {
        id: checkScrcpyRunningProc
        running: false
        // Detect scrcpy MIRROR processes only (have --window-title).
        // Skip scrcpy mic processes (have --no-window --audio-source=mic),
        // which are managed by PhoneMicService and must NOT set
        // scrcpyRunning=true (otherwise the mirror card shows as "active"
        // when the user only started the microphone).
        //
        // CRITICAL: use `for pid in $(pgrep ...)` instead of
        // `pgrep ... | while read pid`. The pipe form runs the while loop
        // in a SUBSHELL — `exit 0` inside it only exits the subshell, and
        // the main bash process always falls through to `exit 1`. This was
        // the root cause of scrcpy never being detected as running: the
        // check ALWAYS returned exit code 1, so `scrcpyRunning` never
        // became true and the card stayed stuck in "connecting" until the
        // 10s fallback timer cleared `scrcpyLaunching`.
        command: ["bash", "-c",
            "for pid in $(pgrep -x scrcpy 2>/dev/null); do " +
            "  CMD=$(tr '\\0' ' ' < /proc/$pid/cmdline 2>/dev/null); " +
            "  case \"$CMD\" in " +
            // The throwaway mirror opened only so the keyguard can be
            // dismissed is not a session; counting it lights up the mirror
            // card for a window the user is about to lose.
            "    *ii-phone-unlock*) ;; " +
            // Nor is the sidebar's embedded session, which is kept warm for
            // minutes after the sidebar closes, nor an app window: counting
            // them kept "mirror running" lit after the mirror itself stopped.
            "    *ii-phone-embed-*|*ii-phone-app-*) ;; " +
            "    *--window-title*) exit 0 ;; " +
            "  esac; " +
            "done; " +
            "exit 1"]
        onExited: (code, status) => {
            const now = (code === 0)
            if (now) {
                // scrcpy found — transition to "running". Clear the
                // launching flag and stop the fallback timer.
                if (!root.scrcpyRunning)
                    root.scrcpyElapsedMs = 0
                root.scrcpyRunning = true
                root.scrcpyLaunching = false
                root.scrcpyLaunchError = ""
                scrcpyLaunchFallbackTimer.stop()
            } else {
                // scrcpy NOT found. This could mean:
                //   a) scrcpy never started (failed, not installed, ADB auth
                //      rejected) — the scrcpyLaunchFallbackTimer (10s) will
                //      eventually clear scrcpyLaunching.
                //   b) scrcpy is still starting up (bash -c "..." & takes
                //      ~200-500ms before scrcpy appears in pgrep).
                //
                // Previously, this branch unconditionally cleared
                // scrcpyLaunching=false and STOPPED the fallback timer.
                // That caused a race: if the first pgrep fired within 1.5s
                // of launch (before scrcpy had appeared), the card would
                // immediately go from "connecting" back to "ready" — even
                // though scrcpy was about to start. The user saw the card
                // "lose its connection" while the scrcpy window was fine.
                //
                // Fix: do NOT clear scrcpyLaunching here. Only update
                // scrcpyRunning. The scrcpyLaunchFallbackTimer will clear
                // scrcpyLaunching after 10s if no pgrep ever succeeds.
                if (root.scrcpyRunning)
                    root.scrcpyElapsedMs = 0
                root.scrcpyRunning = false
            }
        }
    }
}
