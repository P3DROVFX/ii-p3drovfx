import qs
import qs.services
import qs.modules.common
import qs.modules.ii.dynamicIsland.core
import qs.modules.common.widgets
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import "android"
import "tuner"

Scope {
    id: root

    property string protectionMessage: ""
    property var focusedScreen: Quickshell.screens.find(s => s.name === (Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "")) || Quickshell.screens[0] || null

    property bool isStartup: true
    Timer {
        running: true
        interval: 500
        onTriggered: root.isStartup = false
    }

    property string currentIndicator: "volume"
    readonly property bool isAudioIndicator: currentIndicator === "volume" || currentIndicator === "playerVolume"
    readonly property var brightnessMonitor: Brightness.getTargetMonitor()
    readonly property real gammaFraction: {
        const from = Hyprsunset.gammaLowerLimit;
        return (Hyprsunset.gamma - from) / (100 - from);
    }

    readonly property real currentValue: {
        switch (currentIndicator) {
        case "volume":
            return Audio.sink?.audio?.muted ? 0 : (Audio.sink?.audio?.volume ?? 0);
        case "brightness":
            return brightnessMonitor?.brightness ?? 0.5;
        case "playerVolume":
            return MprisController.activePlayer?.volume ?? 0;
        case "gamma":
            return gammaFraction;
        case "keyboardBrightness":
            return KeyboardBacklight.percentage / 100;
        }
        return 0.5;
    }

    readonly property string currentIcon: {
        const value = root.currentValue;
        switch (currentIndicator) {
        case "volume":
            if (value <= 0)
                return "music_off";
            return Audio.outputDeviceIcon(Audio.sink) === "headphones" ? "headphones" : "music_note";
        case "brightness":
            if (Hyprsunset.temperatureActive)
                return "routine";
            return value <= 0.33 ? "brightness_low" : value <= 0.66 ? "brightness_medium" : "brightness_high";
        case "playerVolume":
            return "play_circle";
        case "gamma":
            return "wb_twilight";
        case "keyboardBrightness":
            return "keyboard";
        }
        return "volume_up";
    }

    function setSinkVolume(value: real): void {
        if (!Audio.sink?.audio)
            return;
        Audio.sink.audio.volume = value;
        if (Audio.sink.audio.muted && value > 0)
            Audio.sink.audio.muted = false;
    }

    function setGammaFraction(value: real): void {
        const from = Hyprsunset.gammaLowerLimit;
        Hyprsunset.setGamma(Math.round(from + value * (100 - from)));
    }

    function setKeyboardFraction(value: real): void {
        if (KeyboardBacklight.available && KeyboardBacklight.ready)
            KeyboardBacklight.setValue(Math.round(value * KeyboardBacklight.maxValue));
    }

    function updateIndicatorValue(value: real): void {
        switch (currentIndicator) {
        case "volume":
            root.setSinkVolume(value);
            break;
        case "brightness":
            root.brightnessMonitor?.setBrightness(value);
            break;
        case "playerVolume":
            if (MprisController.activePlayer)
                MprisController.activePlayer.volume = value;
            break;
        case "gamma":
            root.setGammaFraction(value);
            break;
        case "keyboardBrightness":
            root.setKeyboardFraction(value);
            break;
        }
    }

    // ── Open, expanded and timing out ─────────────────────────────────────────────
    property bool expanded: false
    /** The pointer is on the OSD, or holding one of its sliders. */
    property bool engaged: false
    property bool _closingByTimeout: false
    /**
     * The screen the OSD opened on. Following the focus while it is up would tear the window
     * down and rebuild it on the other monitor halfway through a drag.
     */
    property var openScreen: null
    /** False for the moment the indicator changes, so the slider jumps to the new value. */
    property bool indicatorSettled: true

    function triggerOsd() {
        if (!root.currentIndicator)
            root.currentIndicator = "volume";
        if (!Config.osdIndicatorEnabled(root.currentIndicator))
            return;
        if (Config.ready && Config.options.osd && Config.options.osd.hideWhenFullscreen && Notifications.focusedWindowFullscreen)
            return;
        GlobalStates.osdVolumeOpen = true;
        root._closingByTimeout = false;
        root.keepOpen();
    }

    /** Starts the timeout over; it only runs while nothing holds the OSD. */
    function keepOpen(): void {
        if (GlobalStates.osdVolumeOpen && !root.engaged)
            osdTimeout.restart();
        else
            osdTimeout.stop();
    }

    function close(): void {
        osdTimeout.stop();
        GlobalStates.osdVolumeOpen = false;
        root.protectionMessage = "";
    }

    function setEngaged(engaged: bool): void {
        root.engaged = engaged;
        // Reaching for an OSD that has just started to leave brings it back.
        if (engaged && !GlobalStates.osdVolumeOpen && root._closingByTimeout)
            GlobalStates.osdVolumeOpen = true;
        root.keepOpen();
    }

    // Settings, the IPC calls and the shortcuts all open it by the global state alone.
    Connections {
        target: GlobalStates
        function onOsdVolumeOpenChanged() {
            if (!GlobalStates.osdVolumeOpen)
                return;
            if (!root._closingByTimeout || !root.engaged) {
                root.expanded = false;
                root.openScreen = root.focusedScreen;
            }
            root._closingByTimeout = false;
            root.keepOpen();
        }
    }

    Timer {
        id: osdTimeout
        interval: Config.options.osd.timeout
        onTriggered: {
            root._closingByTimeout = true;
            GlobalStates.osdVolumeOpen = false;
            root.protectionMessage = "";
        }
    }

    Connections {
        target: GlobalStates
        ignoreUnknownSignals: true
        function onOsdInteraction() {
            root.triggerOsd();
        }
    }

    Connections {
        target: Brightness
        function onBrightnessChanged() {
            if (GlobalStates.dashboardPanelOpen)
                return;
            root.protectionMessage = "";
            root.currentIndicator = "brightness";
            root.triggerOsd();
        }
    }

    Connections {
        target: Hyprsunset
        function onGammaChangeAttempt() {
            if (GlobalStates.dashboardPanelOpen)
                return;
            root.protectionMessage = "";
            root.currentIndicator = "gamma";
            root.triggerOsd();
        }
    }

    Connections {
        target: KeyboardBacklight
        function onCurrentValueChanged() {
            if (root.isStartup || GlobalStates.dashboardPanelOpen || KeyboardBacklight.suppressOsd || KeyboardBacklight.keysOnly)
                return;
            if (!KeyboardBacklight.initialValueLoaded) {
                KeyboardBacklight.initialValueLoaded = true;
                return;
            }
            root.protectionMessage = "";
            root.currentIndicator = "keyboardBrightness";
            root.triggerOsd();
        }
        function onKeyChanged() {
            if (root.isStartup || GlobalStates.dashboardPanelOpen)
                return;
            root.protectionMessage = "";
            root.currentIndicator = "keyboardBrightness";
            root.triggerOsd();
        }
    }

    // ── On/off pills ──────────────────────────────────────────────────────────────
    readonly property bool tunerStyle: Config.ready && Config.options.osd.style === "tuner"
    readonly property bool pillsDrawn: IslandPolicy.ownsOsd || GlobalStates.osdConnectActive || root.tunerStyle

    function showPill(gateId: string, icon: string, label: string, state: string, caption: string): void {
        if (!root.pillsDrawn || !Config.osdIndicatorEnabled(gateId))
            return;
        GlobalStates.osdPill = {
            icon: icon,
            label: label,
            state: (state === "on" || state === "off") ? state : "",
            caption: caption
        };
        root.protectionMessage = "";
        root.currentIndicator = "toggle";
        GlobalStates.osdCurrentIndicator = "toggle";
        root.triggerOsd();
    }

    Connections {
        target: GlobalStates
        function onOsdPillRequested(icon, label, state) {
            root.showPill("pills", icon, label, state, "");
        }
        function onOsdNoticeRequested(icon, caption, label) {
            root.showPill("pills", icon, label, "", caption);
        }
    }

    Connections {
        target: Audio.source?.audio ?? null
        function onMutedChanged() {
            if (!Audio.ready || root.isStartup || GlobalStates.dashboardPanelOpen)
                return;
            const muted = Audio.source.audio.muted;
            root.showPill("microphone", muted ? "mic_off" : "mic",
                muted ? Translation.tr("Microphone muted") : Translation.tr("Microphone on"),
                muted ? "off" : "on", "");
        }
    }

    GlobalShortcut {
        name: "osdCapsLock"
        description: "Caps Lock pill (bind the Caps_Lock release to it, non-consuming)"
        onReleased: lockKeyProc.probe("capsLock")
    }

    GlobalShortcut {
        name: "osdNumLock"
        description: "Num Lock pill (bind the Num_Lock release to it, non-consuming)"
        onReleased: lockKeyProc.probe("numLock")
    }

    Process {
        id: lockKeyProc
        property string key: ""

        function probe(key: string): void {
            if (!root.pillsDrawn || !Config.osdIndicatorEnabled(key))
                return;
            lockKeyProc.key = key;
            lockKeyProc.running = true;
        }

        command: ["hyprctl", "devices", "-j"]
        stdout: StdioCollector {
            id: lockKeyOutput
            onStreamFinished: {
                let keyboards = [];
                try {
                    keyboards = JSON.parse(lockKeyOutput.text).keyboards ?? [];
                } catch (e) {
                    return;
                }
                const main = keyboards.find(k => k.main) ?? keyboards[0];
                if (!main)
                    return;
                const caps = lockKeyProc.key === "capsLock";
                const on = caps ? main.capsLock : main.numLock;
                root.showPill(lockKeyProc.key, caps ? "keyboard_capslock" : "numbers",
                    caps ? Translation.tr("Caps Lock") : Translation.tr("Num Lock"), on ? "on" : "off", "");
            }
        }
    }

    Connections {
        target: Audio
        function onValueChanged() {
            if (!Audio.ready || root.isStartup || GlobalStates.blockVolumeOsdForBluetooth || GlobalStates.dashboardPanelOpen)
                return;
            root.currentIndicator = "volume";
            root.triggerOsd();
        }
        function onMutedChanged() {
            if (!Audio.ready || root.isStartup || GlobalStates.blockVolumeOsdForBluetooth || GlobalStates.dashboardPanelOpen)
                return;
            root.currentIndicator = "volume";
            root.triggerOsd();
        }
        function onSinkProtectionTriggered(reason) {
            root.protectionMessage = reason;
            root.currentIndicator = "volume";
            root.triggerOsd();
        }
    }

    Connections {
        target: MprisController.activePlayer ?? null
        function onVolumeChanged() {
            if (MprisController.canChangeVolume) {
                root.currentIndicator = "playerVolume";
                root.triggerOsd();
            }
        }
    }

    Connections {
        target: Config.ready ? Config.options.osd : null
        ignoreUnknownSignals: true
        function onEnableChanged() {
            if (!Config.options.osd.enable) {
                GlobalStates.osdVolumeOpen = false;
            }
        }
    }

    // ── Tuner style without the island ────────────────────────────────────────────
    Timer {
        id: tunerCloseTimer
        interval: 250
    }

    Connections {
        target: GlobalStates
        function onOsdVolumeOpenChanged() {
            if (!GlobalStates.osdVolumeOpen)
                tunerCloseTimer.restart();
        }
    }

    Loader {
        id: tunerLoader
        active: root.tunerStyle && !IslandPolicy.ownsOsd && (GlobalStates.osdVolumeOpen || tunerCloseTimer.running)

        sourceComponent: TunerOsdWindow {
            screen: root.focusedScreen
            shown: GlobalStates.osdVolumeOpen
            visible: Quickshell.screens.length > 0
        }
    }

    // ── Android style ─────────────────────────────────────────────────────────────
    readonly property bool androidStyle: !GlobalStates.osdConnectActive && !IslandPolicy.ownsOsd && !root.tunerStyle

    Binding {
        target: GlobalStates
        property: "osdInteractiveActive"
        value: androidLoader.item?.visible ?? false
        restoreMode: Binding.RestoreBindingOrValue
    }

    // Kept for a while after closing: volume keys come in bursts, and building the window again
    // for each one delayed the pill behind the change it reports. Hidden, it holds no surface.
    RetainedLoader {
        id: androidLoader
        asynchronous: false
        requested: root.androidStyle && GlobalStates.osdVolumeOpen
        retainFor: 30000

        sourceComponent: AndroidOsdWindow {
            osd: root
            screen: root.openScreen ?? root.focusedScreen
            shown: root.androidStyle && GlobalStates.osdVolumeOpen
        }
    }

    IpcHandler {
        target: "osdVolume"

        function trigger() {
            root.triggerOsd();
        }

        function hide() {
            GlobalStates.osdVolumeOpen = false;
        }

        function toggle() {
            GlobalStates.osdVolumeOpen = !GlobalStates.osdVolumeOpen;
        }

        function expand() {
            root.triggerOsd();
            root.expanded = GlobalStates.osdVolumeOpen;
        }

        function collapse() {
            root.expanded = false;
            root.triggerOsd();
        }
    }

    GlobalShortcut {
        name: "osdVolumeTrigger"
        description: "Triggers volume OSD on press"
        onPressed: root.triggerOsd()
    }

    GlobalShortcut {
        name: "osdVolumeHide"
        description: "Hides volume OSD on press"
        onPressed: GlobalStates.osdVolumeOpen = false
    }

    onCurrentIndicatorChanged: {
        GlobalStates.osdCurrentIndicator = currentIndicator;
        root.indicatorSettled = false;
        Qt.callLater(() => root.indicatorSettled = true);
    }
    onProtectionMessageChanged: GlobalStates.osdProtectionMessage = protectionMessage

    Component.onCompleted: {
        GlobalStates.osdCurrentIndicator = currentIndicator;
        GlobalStates.osdProtectionMessage = protectionMessage;
    }
}
