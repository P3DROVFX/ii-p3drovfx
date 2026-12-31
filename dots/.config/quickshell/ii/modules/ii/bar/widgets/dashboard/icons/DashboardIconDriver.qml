pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.models.hyprland
import Quickshell.Services.UPower

/**
 * Turns real service state into icon cues.
 *
 * There are three dashboard buttons (expressive, default, vertical) showing the
 * same indicators, so the mapping from "bluetooth just connected" to "play the
 * connected cue" lives here once. Each button hands the driver the icons it
 * actually built; anything it left out stays null and is skipped.
 *
 * The settings page fires the very same cues through DashboardIconCues, so the
 * test buttons exercise this path rather than a parallel one.
 */
Item {
    id: root

    property Item wifiIcon: null
    property Item ethernetIcon: null
    property Item hotspotIcon: null
    property Item bluetoothIcon: null
    property Item volumeIcon: null
    property Item micIcon: null
    property Item notificationIcon: null
    property Item caffeineIcon: null
    property Item vpnIcon: null
    property Item tailscaleIcon: null
    property Item pomodoroIcon: null
    property Item stopwatchIcon: null
    property Item easyEffectsIcon: null
    property Item dnsIcon: null
    property Item gameModeIcon: null
    property Item powerProfileIcon: null
    property Item songRecIcon: null
    property Item alarmIcon: null
    property Item countdownIcon: null

    visible: false

    /**
     * Whether the host surface is currently visible on screen. Auto-hidden bars
     * and hidden docks stay mapped while slid off-screen; setting this to false
     * stops continuous cues (such as Bluetooth scanning) and resumes active ones
     * when the surface returns.
     */
    property bool live: true

    // Every binding below evaluates once at load. Without this gate the bar
    // would play half a dozen animations at startup for states that never
    // changed.
    property bool driverReady: false

    function managedIcons(): var {
        return [
            root.wifiIcon,
            root.ethernetIcon,
            root.hotspotIcon,
            root.bluetoothIcon,
            root.volumeIcon,
            root.micIcon,
            root.notificationIcon,
            root.caffeineIcon,
            root.vpnIcon,
            root.tailscaleIcon,
            root.pomodoroIcon,
            root.stopwatchIcon,
            root.easyEffectsIcon,
            root.dnsIcon,
            root.gameModeIcon,
            root.powerProfileIcon,
            root.songRecIcon,
            root.alarmIcon,
            root.countdownIcon
        ];
    }

    function playIconCue(icon: Item, cue: string): void {
        if (!root.live || !icon || cue.length === 0)
            return;
        const controller = icon.presenceController;
        if (controller)
            controller.queueIconCue(icon, cue);
        else
            icon.play(cue);
    }

    function pauseAllIcons(): void {
        networkSwapTimer.stop();
        root.shownNetworkKind = root.networkKind;
        const icons = root.managedIcons();
        for (let i = 0; i < icons.length; i++) {
            const icon = icons[i];
            if (!icon)
                continue;
            if (icon.activeLoopCue !== undefined)
                icon.activeLoopCue = "";
            if (typeof icon.pauseAnimations === "function") {
                icon.pauseAnimations();
            } else {
                if (typeof icon.stopAll === "function")
                    icon.stopAll();
                if (typeof icon.applyRest === "function")
                    icon.applyRest();
            }
        }
    }

    function resumeOngoingActivities(): void {
        if (!root.driverReady || !root.live)
            return;
        networkSwapTimer.stop();
        root.shownNetworkKind = root.networkKind;
        if (root.shownNetworkKind === "wifi" && root.wifiCue === "searching" && root.wifiIcon)
            root.playIconCue(root.wifiIcon, "searching");
        else if (root.shownNetworkKind === "ethernet" && root.wiredConnecting && !Network.ethernet && root.ethernetIcon)
            root.playIconCue(root.ethernetIcon, "connecting");
        if (root.bluetoothCue === "scanning" && root.bluetoothIcon)
            root.playIconCue(root.bluetoothIcon, "scanning");
        if (root.dnsCue === "switching" && root.dnsIcon)
            root.playIconCue(root.dnsIcon, "switching");
        if (root.songRecRunning && root.songRecIcon)
            root.playIconCue(root.songRecIcon, "listening");
        if (root.alarmRinging && root.alarmIcon)
            root.playIconCue(root.alarmIcon, "ringing");
    }

    onLiveChanged: {
        if (!root.live)
            root.pauseAllIcons();
        else
            root.resumeOngoingActivities();
    }

    Timer {
        running: true
        interval: 1400
        repeat: false
        onTriggered: {
            root.refreshCountdownState(false);
            root.shownNetworkKind = root.networkKind;
            root.driverReady = true;
            if (root.live)
                root.resumeOngoingActivities();
        }
    }

    // ── Network ─────────────────────────────────────────────────────────────
    //
    // The network slot shows one of three glyphs. The Wi-Fi dialog always
    // wins (its search loop is the dialog's feedback), then a running hotspot,
    // then a cable that is connected or still negotiating, then Wi-Fi.
    readonly property bool wiredConnecting: NetworkState.wiredConnecting
    readonly property string networkKind: {
        if (GlobalStates.dashboardWifiDialogOpen)
            return "wifi";
        if (Hotspot.running)
            return "hotspot";
        if (Network.ethernet || root.wiredConnecting)
            return "ethernet";
        return "wifi";
    }
    // What the buttons draw. It trails networkKind by the outgoing glyph's
    // exit cue, so an unplugged cable is seen withdrawing before Wi-Fi takes
    // the slot, instead of being cut away mid-gesture.
    property string shownNetworkKind: "wifi"

    function networkIcon(kind: string): Item {
        return kind === "ethernet" ? root.ethernetIcon : kind === "hotspot" ? root.hotspotIcon : root.wifiIcon;
    }
    function networkEntryCue(kind: string): string {
        if (kind === "ethernet")
            return Network.ethernet ? "connected" : "connecting";
        if (kind === "hotspot")
            return "started";
        return root.wifiCue;
    }
    function networkExitCue(kind: string): string {
        return kind === "ethernet" ? "disconnected" : kind === "hotspot" ? "stopped" : "";
    }
    function swapNetworkKind(): void {
        root.shownNetworkKind = root.networkKind;
        root.playIconCue(root.networkIcon(root.networkKind), root.networkEntryCue(root.networkKind));
    }
    Timer {
        id: networkSwapTimer
        // The exit cues of EthernetIcon/HotspotIcon run for about this long.
        interval: 680
        onTriggered: root.swapNetworkKind()
    }
    onNetworkKindChanged: {
        if (!root.driverReady || !root.live) {
            networkSwapTimer.stop();
            root.shownNetworkKind = root.networkKind;
            return;
        }
        networkSwapTimer.stop();
        const shown = root.shownNetworkKind;
        if (root.networkKind === shown) {
            // Came back before the exit finished: replay the arrival from
            // wherever the exit had reached.
            root.playIconCue(root.networkIcon(shown), root.networkEntryCue(shown));
            return;
        }
        const exitCue = root.networkExitCue(shown);
        // Opening the dialog is not the cable going away; switch at once.
        if (exitCue.length === 0 || GlobalStates.dashboardWifiDialogOpen || !root.networkIcon(shown)) {
            root.swapNetworkKind();
            return;
        }
        root.playIconCue(root.networkIcon(shown), exitCue);
        networkSwapTimer.restart();
    }
    onWiredConnectingChanged: {
        if (root.driverReady && root.shownNetworkKind === "ethernet" && root.networkKind === "ethernet")
            root.playIconCue(root.ethernetIcon, root.wiredConnecting && !Network.ethernet ? "connecting" : "connected");
    }

    // ── Wi-Fi ───────────────────────────────────────────────────────────────
    readonly property string wifiCue: {
        if (GlobalStates.dashboardWifiDialogOpen)
            return "searching";
        if (Hotspot.running)
            return "hotspot";
        if (Network.ethernet)
            return "wired";
        switch (Network.wifiStatus) {
        case "connected":
            return "connected";
        case "connecting":
            return "searching";
        case "disabled":
            return "disabled";
        default:
            return "disconnected";
        }
    }
    onWifiCueChanged: {
        // Only while Wi-Fi owns the slot; a swap back plays the current cue.
        if (root.driverReady && root.wifiIcon && root.shownNetworkKind === "wifi" && root.networkKind === "wifi")
            root.playIconCue(root.wifiIcon, root.wifiCue);
    }

    // ── Bluetooth ───────────────────────────────────────────────────────────
    readonly property string bluetoothCue: {
        if (GlobalStates.dashboardBluetoothDialogOpen)
            return "scanning";
        if (!BluetoothStatus.enabled)
            return "disabled";
        if (BluetoothStatus.connected)
            return "connected";
        if (BluetoothStatus.discovering)
            return "scanning";
        return "idle";
    }
    property string previousBluetoothCue: "idle"
    onBluetoothCueChanged: {
        const previous = root.previousBluetoothCue;
        root.previousBluetoothCue = root.bluetoothCue;
        if (!root.driverReady || !root.bluetoothIcon)
            return;
        if (root.bluetoothCue === "idle") {
            // Leaving "connected" is a device walking away, and leaving
            // "disabled" is the adapter coming back — both are events. A scan
            // merely ending is not, so that one just settles.
            if (previous === "connected")
                root.playIconCue(root.bluetoothIcon, "disconnected");
            else if (previous === "disabled")
                root.playIconCue(root.bluetoothIcon, "enabled");
            else
                root.playIconCue(root.bluetoothIcon, "settle");
            return;
        }
        root.playIconCue(root.bluetoothIcon, root.bluetoothCue);
    }

    // ── Volume ──────────────────────────────────────────────────────────────
    //
    // Audio state is pushed, not bound. A declarative binding that reaches
    // `Audio.sink.audio.volume` throws while a PipeWire node exists with its
    // channel volumes still unpopulated, and a binding that throws evaluates to
    // undefined — which lands on a typed `real` as "Unable to assign
    // [undefined] to double" on every reload, no matter how it is guarded.
    property real sinkVolume: 0
    property bool sinkMuted: false
    property real previousSinkVolume: 0

    function refreshSinkState(): void {
        let volume = 0;
        let muted = false;
        try {
            const audio = Audio.sink ? Audio.sink.audio : null;
            if (audio) {
                muted = audio.muted === true;
                const value = audio.volume;
                if (typeof value === "number" && !isNaN(value))
                    volume = value;
            }
        } catch (error) {
            // The node is not ready yet; the defaults above stand.
        }
        root.sinkMuted = muted;
        root.sinkVolume = volume;
        if (root.volumeIcon)
            root.volumeIcon.waves = muted ? 0 : (volume > 0.45 ? 2 : 1);
    }

    onSinkMutedChanged: {
        if (root.driverReady && root.volumeIcon)
            root.playIconCue(root.volumeIcon, root.sinkMuted ? "mute" : "unmute");
    }

    onSinkVolumeChanged: {
        const previous = root.previousSinkVolume;
        root.previousSinkVolume = root.sinkVolume;
        if (!root.driverReady || root.sinkMuted || !root.volumeIcon)
            return;
        // Ignore the noise a slider produces while it is being dragged.
        if (Math.abs(root.sinkVolume - previous) < 0.005)
            return;
        root.playIconCue(root.volumeIcon, root.sinkVolume > previous ? "up" : "down");
    }

    Connections {
        target: Audio
        function onSinkChanged() {
            root.refreshSinkState();
        }
    }

    Connections {
        target: {
            const sink = Audio.sink;
            return sink ? sink.audio : null;
        }
        ignoreUnknownSignals: true
        function onVolumeChanged() {
            root.refreshSinkState();
        }
        function onMutedChanged() {
            root.refreshSinkState();
        }
    }

    Component.onCompleted: {
        root.shownNetworkKind = root.networkKind;
        root.refreshSinkState();
    }

    // ── Microphone ──────────────────────────────────────────────────────────
    readonly property bool sourceMuted: {
        const audio = Audio.source ? Audio.source.audio : null;
        return audio ? audio.muted === true : false;
    }
    onSourceMutedChanged: {
        if (root.driverReady && root.micIcon)
            root.playIconCue(root.micIcon, root.sourceMuted ? "mute" : "unmute");
    }

    // ── Keep awake ──────────────────────────────────────────────────────────
    readonly property bool caffeineOn: Idle.inhibit ?? false
    onCaffeineOnChanged: {
        if (root.driverReady && root.caffeineIcon)
            root.playIconCue(root.caffeineIcon, root.caffeineOn ? "on" : "off");
    }

    // ── VPN ─────────────────────────────────────────────────────────────────
    readonly property bool vpnOn: VpnService.active
    onVpnOnChanged: {
        if (root.driverReady && root.vpnIcon)
            root.playIconCue(root.vpnIcon, root.vpnOn ? "connected" : "disconnected");
    }

    // ── Tailscale ───────────────────────────────────────────────────────────
    readonly property bool tailscaleOn: TailscaleService.active
    onTailscaleOnChanged: {
        if (root.driverReady && root.tailscaleIcon)
            root.playIconCue(root.tailscaleIcon, root.tailscaleOn ? "connected" : "disconnected");
    }

    // ── Pomodoro ────────────────────────────────────────────────────────────
    readonly property bool pomodoroRunning: TimerService.pomodoroRunning
    onPomodoroRunningChanged: {
        if (root.driverReady && root.pomodoroIcon)
            root.playIconCue(root.pomodoroIcon, root.pomodoroRunning ? "start" : "pause");
    }

    // A lap boundary is the event worth animating, not the seconds ticking.
    readonly property bool pomodoroBreak: TimerService.pomodoroBreak
    onPomodoroBreakChanged: {
        if (root.driverReady && root.pomodoroIcon)
            root.playIconCue(root.pomodoroIcon, "complete");
    }

    // ── Stopwatch ───────────────────────────────────────────────────────────
    readonly property bool stopwatchRunning: TimerService.stopwatchRunning
    onStopwatchRunningChanged: {
        if (root.driverReady && root.stopwatchIcon)
            root.playIconCue(root.stopwatchIcon, root.stopwatchRunning ? "start" : "stop");
    }

    readonly property int stopwatchLapCount: (TimerService.stopwatchLaps ?? []).length
    property int previousLapCount: 0
    onStopwatchLapCountChanged: {
        const previous = root.previousLapCount;
        root.previousLapCount = root.stopwatchLapCount;
        if (!root.driverReady || !root.stopwatchIcon)
            return;
        root.playIconCue(root.stopwatchIcon, root.stopwatchLapCount > previous ? "lap" : "reset");
    }

    // ── Countdown timers ───────────────────────────────────────────────────
    // TimerService replaces the persisted list for every transition. Comparing
    // aggregate counts lets one handler distinguish create, pause, resume,
    // complete and remove without polling the individual timer objects.
    readonly property var countdownItems: Array.from(TimerService.countdowns ?? [])
    readonly property int countdownCount: root.countdownItems.length
    readonly property int countdownRunningCount: root.countdownItems.filter(item => !item?.paused && !item?.notified).length
    readonly property int countdownPausedCount: root.countdownItems.filter(item => item?.paused && !item?.notified).length
    readonly property int countdownFinishedCount: root.countdownItems.filter(item => item?.notified).length
    readonly property bool countdownRunning: root.countdownRunningCount > 0
    readonly property bool countdownPaused: !root.countdownRunning && root.countdownPausedCount > 0
    readonly property bool countdownFinished: !root.countdownRunning && !root.countdownPaused && root.countdownFinishedCount > 0
    // Elapsed fraction of the unfinished countdown that ends first, in twelfths:
    // the hourglass is a few pixels tall, so finer steps would only repaint the
    // bar without moving the sand. Reads the service's 1 s tick, which stops
    // while every countdown is paused or done.
    readonly property real countdownProgress: {
        TimerService.countdownTick;
        const pending = root.countdownItems.filter(item => !item?.notified);
        if (pending.length === 0)
            return 0;
        const next = pending.reduce((a, b) => TimerService.countdownSecondsLeft(b) < TimerService.countdownSecondsLeft(a) ? b : a);
        return Math.floor(TimerService.countdownProgress(next) * 12) / 12;
    }

    property int previousCountdownCount: 0
    property int previousCountdownRunningCount: 0
    property int previousCountdownPausedCount: 0
    property int previousCountdownFinishedCount: 0
    property bool countdownVisible: root.countdownCount > 0

    Timer {
        id: countdownHideTimer
        interval: 720
        repeat: false
        onTriggered: root.countdownVisible = root.countdownCount > 0
    }

    function refreshCountdownState(allowCue = true): void {
        const count = root.countdownCount;
        const running = root.countdownRunningCount;
        const paused = root.countdownPausedCount;
        const finished = root.countdownFinishedCount;
        const previousCount = root.previousCountdownCount;
        const previousRunning = root.previousCountdownRunningCount;
        const previousPaused = root.previousCountdownPausedCount;
        const previousFinished = root.previousCountdownFinishedCount;

        root.previousCountdownCount = count;
        root.previousCountdownRunningCount = running;
        root.previousCountdownPausedCount = paused;
        root.previousCountdownFinishedCount = finished;

        if (count > 0) {
            countdownHideTimer.stop();
            root.countdownVisible = true;
        } else if (previousCount > 0) {
            // removedAnim closes the hourglass before the Revealer takes its
            // space away; hiding immediately would cut that gesture in half.
            root.countdownVisible = true;
            countdownHideTimer.restart();
        } else {
            root.countdownVisible = false;
        }

        if (!allowCue || !root.driverReady || !root.countdownIcon)
            return;

        if (count > previousCount)
            root.playIconCue(root.countdownIcon, "start");
        else if (count < previousCount)
            root.playIconCue(root.countdownIcon, "removed");
        else if (finished > previousFinished)
            root.playIconCue(root.countdownIcon, "complete");
        else if (paused > previousPaused)
            root.playIconCue(root.countdownIcon, "pause");
        else if (running > previousRunning)
            root.playIconCue(root.countdownIcon, "resume");
    }

    onCountdownItemsChanged: root.refreshCountdownState()

    // ── EasyEffects ─────────────────────────────────────────────────────────
    readonly property bool easyEffectsActive: EasyEffects.active
    onEasyEffectsActiveChanged: {
        if (root.driverReady && root.easyEffectsIcon)
            root.playIconCue(root.easyEffectsIcon, root.easyEffectsActive ? "on" : "off");
    }

    // ── Encrypted DNS ───────────────────────────────────────────────────────
    readonly property string dnsCue: {
        if (DnsOverTls.busy)
            return "switching";
        return DnsOverTls.active ? "on" : "off";
    }
    onDnsCueChanged: {
        if (root.driverReady && root.dnsIcon)
            root.playIconCue(root.dnsIcon, root.dnsCue);
    }

    // ── Power profile ───────────────────────────────────────────────────────
    //
    // Three profiles, one scale. `balanced` is the resting value, so it doubles
    // as "the user turned the special profile off" — which is why the bar hides
    // the icon there rather than showing a needle parked in the middle.
    readonly property string powerProfileName: {
        switch (PowerProfiles.profile) {
        case PowerProfile.PowerSaver:
            return "saver";
        case PowerProfile.Performance:
            return "performance";
        default:
            return "balanced";
        }
    }
    readonly property bool powerProfileActive: root.powerProfileName !== "balanced"
    onPowerProfileNameChanged: {
        if (root.driverReady && root.powerProfileIcon)
            root.playIconCue(root.powerProfileIcon, root.powerProfileName);
    }

    // ── Game mode ───────────────────────────────────────────────────────────
    //
    // The quick toggle owns no shared state for this — it reads the same
    // Hyprland option, so the driver reads it too rather than inventing a
    // second source of truth.
    HyprlandConfigOption {
        id: animationsEnabled
        key: "animations:enabled"
    }
    readonly property bool gameModeOn: !animationsEnabled.value
    onGameModeOnChanged: {
        if (root.driverReady && root.gameModeIcon)
            root.playIconCue(root.gameModeIcon, root.gameModeOn ? "on" : "off");
    }

    // ── Identify Music ──────────────────────────────────────────────────────
    readonly property bool songRecRunning: SongRec.running
    onSongRecRunningChanged: {
        if (root.driverReady && root.songRecIcon)
            root.playIconCue(root.songRecIcon, root.songRecRunning ? "listening" : "found");
    }

    // ── System alarms ──────────────────────────────────────────────────────
    // The list length is intentionally separate from enabled/ringing state:
    // a disabled alarm is still a definition and keeps the indicator visible,
    // while removing any definition is an event even if others remain.
    readonly property int alarmCount: Persistent.ready ? Persistent.states.alarms.length : 0
    property int previousAlarmCount: 0
    property bool alarmVisible: root.alarmCount > 0

    Timer {
        id: alarmHideTimer
        interval: 620
        repeat: false
        onTriggered: root.alarmVisible = root.alarmCount > 0
    }

    onAlarmCountChanged: {
        const previous = root.previousAlarmCount;
        root.previousAlarmCount = root.alarmCount;

        if (root.alarmCount > 0) {
            alarmHideTimer.stop();
            root.alarmVisible = true;
        } else if (previous > 0) {
            // Keep the last icon alive until removedAnim has folded and
            // settled all of its parts (roughly 550 ms).
            root.alarmVisible = true;
            alarmHideTimer.restart();
        }

        if (!root.driverReady || !root.alarmIcon)
            return;
        if (root.alarmCount > previous)
            root.playIconCue(root.alarmIcon, "open");
        else if (root.alarmCount < previous)
            root.playIconCue(root.alarmIcon, "removed");
    }

    readonly property bool alarmRinging: GlobalStates.alarmRinging
    onAlarmRingingChanged: {
        if (!root.driverReady || !root.alarmIcon)
            return;
        if (root.alarmRinging)
            root.playIconCue(root.alarmIcon, "ringing");
        else
            root.playIconCue(root.alarmIcon, "stopped");
    }

    // ── Notifications ───────────────────────────────────────────────────────
    readonly property bool notificationsSilent: Notifications.silent
    onNotificationsSilentChanged: {
        if (root.driverReady && root.notificationIcon)
            root.playIconCue(root.notificationIcon, root.notificationsSilent ? "silence" : "unsilence");
    }

    readonly property int unreadCount: Notifications.unread
    property int previousUnreadCount: 0
    onUnreadCountChanged: {
        const previous = root.previousUnreadCount;
        root.previousUnreadCount = root.unreadCount;
        if (root.driverReady && root.notificationIcon && root.unreadCount > previous)
            root.playIconCue(root.notificationIcon, "arrive");
    }
}
