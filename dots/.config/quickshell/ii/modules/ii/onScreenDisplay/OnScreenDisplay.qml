import qs
import qs.services
import qs.modules.common
import qs.modules.ii.dynamicIsland.core
import qs.modules.common.widgets
import qs.modules.ii.topLayer.osd
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import "components"
import "popups"
import "tuner"

Scope {
    id: root

    property string protectionMessage: ""
    property var focusedScreen: Quickshell.screens.find(s => s.name === (Hyprland.focusedMonitor ? Hyprland.focusedMonitor.name : "")) || Quickshell.screens[0] || null

    // Reactive count of Pipewire program playback nodes (output apps with audio)
    property int programPlaybackCount: Audio.outputAppNodes.length

    Connections {
        target: Audio
        ignoreUnknownSignals: true
        function onOutputAppNodesChanged() {
            root.programPlaybackCount = Audio.outputAppNodes.length;
        }
    }

    property bool isStartup: true
    Timer {
        running: true
        interval: 500
        onTriggered: root.isStartup = false
    }

    property string currentIndicator: "volume"
    readonly property bool isDisplayIndicator: currentIndicator === "brightness" || currentIndicator === "gamma"

    readonly property real currentValue: {
        if (currentIndicator === "volume") {
            if (Audio.sink && Audio.sink.audio)
                return Audio.sink.audio.muted ? 0 : Audio.sink.audio.volume;
            return 0;
        } else if (currentIndicator === "brightness") {
            const brightnessMonitor = Brightness.getTargetMonitor();
            return brightnessMonitor ? brightnessMonitor.brightness : 0.5;
        } else if (currentIndicator === "playerVolume") {
            return MprisController.activePlayer ? MprisController.activePlayer.volume : 0;
        } else if (currentIndicator === "gamma") {
            const from = Hyprsunset.gammaLowerLimit / 100;
            return (Hyprsunset.gamma / 100 - from) / (1.0 - from);
        } else if (currentIndicator === "keyboardBrightness") {
            return KeyboardBacklight.percentage / 100;
        }
        return 0.5;
    }

    readonly property string currentIcon: {
        if (currentIndicator === "volume") {
            const muted = (Audio.sink && Audio.sink.audio) ? Audio.sink.audio.muted : false;
            const vol = root.currentValue;
            if (muted)
                return "volume_off";
            if (vol <= 0.33)
                return "volume_mute";
            if (vol <= 0.66)
                return "volume_down";
            return "volume_up";
        } else if (currentIndicator === "brightness") {
            if (Hyprsunset.temperatureActive)
                return "routine";
            const val = root.currentValue;
            if (val <= 0.33)
                return "brightness_low";
            if (val <= 0.66)
                return "brightness_medium";
            return "brightness_high";
        } else if (currentIndicator === "playerVolume") {
            return "music_note";
        } else if (currentIndicator === "gamma") {
            return "wb_twilight";
        } else if (currentIndicator === "keyboardBrightness") {
            return "keyboard";
        }
        return "volume_up";
    }

    function updateIndicatorValue(newValue) {
        if (currentIndicator === "volume") {
            if (Audio.sink && Audio.sink.audio) {
                Audio.sink.audio.volume = newValue;
                if (Audio.sink.audio.muted && newValue > 0) {
                    Audio.sink.audio.muted = false;
                }
            }
        } else if (currentIndicator === "brightness") {
            const brightnessMonitor = Brightness.getTargetMonitor();
            if (brightnessMonitor) {
                brightnessMonitor.setBrightness(newValue);
            }
        } else if (currentIndicator === "playerVolume") {
            if (MprisController.activePlayer) {
                MprisController.activePlayer.volume = newValue;
            }
        } else if (currentIndicator === "gamma") {
            const from = Hyprsunset.gammaLowerLimit / 100;
            const actualValue = newValue * (1.0 - from) + from;
            Hyprsunset.setGamma(Math.round(actualValue * 100));
        } else if (currentIndicator === "keyboardBrightness") {
            if (KeyboardBacklight.available && KeyboardBacklight.ready) {
                const step = Math.round(newValue * KeyboardBacklight.maxValue);
                KeyboardBacklight.setValue(step);
            }
        }
    }

    function resetTimeout() {
        if (GlobalStates.osdVolumeOpen && !(osdLoader.item && (osdLoader.item.isHovered || osdLoader.item.isDragging))) {
            osdTimeout.restart();
        }
    }

    function triggerOsd() {
        if (!root.currentIndicator)
            root.currentIndicator = "volume";
        if (!Config.osdIndicatorEnabled(root.currentIndicator))
            return;
        if (Config.ready && Config.options.osd && Config.options.osd.hideWhenFullscreen && Notifications.focusedWindowFullscreen)
            return;
        if (osdLoader.item) {
            osdLoader.item.openedProgress = 1.0;
            if (!GlobalStates.osdVolumeOpen) {
                osdLoader.item.isExpanded = false;
                osdLoader.item.expandedProgress = 0.0;
                osdLoader.item.deviceOutputOpen = false;
            }
        }
        GlobalStates.osdVolumeOpen = true;
        root._closingByTimeout = false;
        osdTimeout.restart();
    }

    property bool _closingByTimeout: false

    Timer {
        id: osdTimeout
        interval: Config.options.osd.timeout
        repeat: false
        running: false
        onTriggered: {
            if (osdLoader.item && (osdLoader.item.isHovered || osdLoader.item.isDragging))
                return;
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

    // ── Android-style OSD slide-out latch ─────────────────────────────────────────
    // Keep the PanelWindow alive for the full slide-out animation before destroying it.
    property bool osdWindowAlive: false

    Timer {
        id: osdCloseTimer
        interval: Math.round(300 * Appearance.animMultiplier) + 50
        onTriggered: {
            root._closingByTimeout = false;
            root.osdWindowAlive = false;
        }
    }

    Connections {
        target: GlobalStates
        function onOsdVolumeOpenChanged() {
            if (GlobalStates.osdVolumeOpen) {
                osdCloseTimer.stop();
                root._closingByTimeout = false;
                root.osdWindowAlive = true;
            } else {
                osdCloseTimer.restart();
            }
        }
    }

    Binding {
        target: GlobalStates
        property: "osdInteractiveActive"
        value: osdLoader.active
        restoreMode: Binding.RestoreBindingOrValue
    }

    Loader {
        id: osdLoader
        active: root.osdWindowAlive && !GlobalStates.osdConnectActive && !IslandPolicy.ownsOsd && !root.tunerStyle

        sourceComponent: PanelWindow {
            id: osdRoot

            screen: root.focusedScreen
            color: "transparent"

            // === SIZING TOKENS ===
            readonly property bool isLeftPosition: Config.ready && Config.options.osd && Config.options.osd.position === "left"
            readonly property real osdBaseHeight: (Config.ready && Config.options.osd && Config.options.osd.height) ? Config.options.osd.height : 500
            readonly property real osdMargin: 12
            readonly property real osdItemSpacing: 10
            readonly property real osdRowSpacing: 8
            readonly property real osdGroupSpacing: 28
            readonly property real osdButtonHeight: 56
            readonly property real osdSliderTrackWidth: 38
            readonly property real popupWidth: 320
            readonly property real popupGap: 12

            readonly property real osdContractedWidth: 2 * osdMargin + osdButtonHeight
            readonly property real extrasExpandedWidth: {
                if (root.currentIndicator === "volume") {
                    const count = root.programPlaybackCount;
                    if (count > 0)
                        return (2 + count) * osdButtonHeight + 2 * osdGroupSpacing + (count - 1) * osdRowSpacing;
                    return 2 * osdButtonHeight + osdGroupSpacing;
                } else if (root.isDisplayIndicator) {
                    return KeyboardBacklight.available
                        ? (3 * osdButtonHeight + 2 * osdGroupSpacing)
                        : (2 * osdButtonHeight + osdGroupSpacing);
                }
                return 0;
            }
            readonly property real osdExpandedWidth: osdContractedWidth + (extrasExpandedWidth > 0 ? osdRowSpacing + extrasExpandedWidth : 0)

            // Wide enough for the expanded OSD plus the output device card or protection banner.
            // Everything outside the explicit Region mask passes clicks straight through.
            implicitWidth: Math.min(osdRoot.screen ? osdRoot.screen.width : 1920,
                Math.max(800, osdExpandedWidth + popupWidth + popupGap + 3 * osdMargin))

            WlrLayershell.namespace: "quickshell:onScreenDisplay"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            anchors {
                top: true
                bottom: true
                right: !osdRoot.isLeftPosition
                left: osdRoot.isLeftPosition
            }
            exclusionMode: ExclusionMode.Ignore
            exclusiveZone: 0

            // Exact click-through mask: bind window-relative coordinates directly so
            // parent slide animations (osdGroupWrapper.x) always update the Wayland input region.
            mask: Region {
                regions: [osdCardRegion, musicCircleRegion, deviceOutputRegion, protectionMessageRegion]
            }

            Region {
                id: osdCardRegion
                x: Math.round(osdGroupWrapper.x + osdContainer.x)
                y: Math.round(osdGroupWrapper.y + osdContainer.y)
                width: osdRoot.openedProgress > 0.01 ? Math.round(osdContainer.width) : 0
                height: osdRoot.openedProgress > 0.01 ? Math.round(osdContainer.height) : 0
            }
            Region {
                id: musicCircleRegion
                x: Math.round(osdGroupWrapper.x + musicCircleContainer.x)
                y: Math.round(osdGroupWrapper.y + musicCircleContainer.y)
                width: musicCircleContainer.visible ? Math.round(musicCircleContainer.width) : 0
                height: musicCircleContainer.visible ? Math.round(musicCircleContainer.height) : 0
            }
            Region {
                id: deviceOutputRegion
                x: Math.round(deviceOutputPopup.x)
                y: Math.round(deviceOutputPopup.y)
                width: deviceOutputPopup.visible ? Math.round(deviceOutputPopup.width) : 0
                height: deviceOutputPopup.visible ? Math.round(deviceOutputPopup.height) : 0
            }
            Region {
                id: protectionMessageRegion
                x: Math.round(protectionMessageWrapper.x)
                y: Math.round(protectionMessageWrapper.y)
                width: protectionMessageWrapper.visible ? Math.round(protectionMessageWrapper.width) : 0
                height: protectionMessageWrapper.visible ? Math.round(protectionMessageWrapper.height) : 0
            }

            readonly property real maxLimit: (root.currentIndicator === "volume")
                ? ((Config.options.audio && Config.options.audio.protection && Config.options.audio.protection.enable)
                    ? Config.options.audio.protection.maxAllowed / 100 : 1.5)
                : 1.0

            property bool isExpanded: false
            property bool deviceOutputOpen: false
            property real openedProgress: 0.0
            property real expandedProgress: 0.0

            Behavior on openedProgress {
                NumberAnimation {
                    duration: Math.round(300 * Appearance.animMultiplier)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
                }
            }

            NumberAnimation {
                id: expandAnim
                target: osdRoot
                property: "expandedProgress"
                to: 1.0
                duration: Math.round(250 * Appearance.animMultiplier)
                easing.type: Easing.OutCubic
            }

            NumberAnimation {
                id: collapseAnim
                target: osdRoot
                property: "expandedProgress"
                to: 0.0
                duration: Math.round(250 * Appearance.animMultiplier)
                easing.type: Easing.OutCubic
            }

            onIsExpandedChanged: {
                if (isExpanded) {
                    collapseAnim.stop();
                    expandAnim.start();
                    root.resetTimeout();
                } else {
                    deviceOutputOpen = false;
                    expandAnim.stop();
                    collapseAnim.start();
                }
            }

            Connections {
                target: root
                function onCurrentIndicatorChanged() {
                    if (root.currentIndicator !== "volume") {
                        osdRoot.deviceOutputOpen = false;
                    }
                }
            }

            Connections {
                target: GlobalStates
                function onOsdVolumeOpenChanged() {
                    if (GlobalStates.osdVolumeOpen) {
                        osdRoot.openedProgress = 1.0;
                        osdRoot.isExpanded = false;
                        osdRoot.expandedProgress = 0.0;
                        osdRoot.deviceOutputOpen = false;
                    } else {
                        osdRoot.deviceOutputOpen = false;
                        osdRoot.openedProgress = 0.0;
                    }
                }
            }

            Component.onCompleted: {
                openedProgress = GlobalStates.osdVolumeOpen ? 1.0 : 0.0;
            }

            readonly property bool isDragging: slidersRow.isDragging
            onIsDraggingChanged: {
                if (!isDragging && !isHovered && GlobalStates.osdVolumeOpen) {
                    osdTimeout.restart();
                }
            }

            property real displayValue: root.currentValue
            Behavior on displayValue {
                enabled: !osdRoot.isDragging
                SmoothedAnimation {
                    velocity: 4.0
                }
            }

            // Unified reactive hover across all visible OSD surfaces
            readonly property bool isHovered: osdHoverHandler.hovered
                || musicCircleHoverHandler.hovered
                || protectionHoverHandler.hovered
                || deviceOutputPopup.hovered

            onIsHoveredChanged: {
                if (isHovered) {
                    osdTimeout.stop();
                    osdHoverGraceTimer.stop();
                    if (!GlobalStates.osdVolumeOpen && root._closingByTimeout && osdRoot.openedProgress > 0.1) {
                        root._closingByTimeout = false;
                        GlobalStates.osdVolumeOpen = true;
                    }
                } else {
                    osdHoverGraceTimer.restart();
                }
            }

            Timer {
                id: osdHoverGraceTimer
                interval: 150
                repeat: false
                onTriggered: {
                    if (!osdRoot.isHovered && !osdRoot.isDragging && GlobalStates.osdVolumeOpen) {
                        osdTimeout.restart();
                    }
                }
            }

            Item {
                id: windowWrapper
                anchors.fill: parent

                // Protection warning banner
                Item {
                    id: protectionMessageWrapper
                    anchors.left: osdRoot.isLeftPosition ? osdGroupWrapper.right : undefined
                    anchors.right: !osdRoot.isLeftPosition ? osdGroupWrapper.left : undefined
                    y: osdGroupWrapper.y + osdRoot.osdMargin + (osdContainer.height - height) / 2
                    implicitHeight: protectionMessageBackground.implicitHeight
                    implicitWidth: protectionMessageBackground.implicitWidth
                    opacity: (root.protectionMessage !== "" && !deviceOutputPopup.visible) ? osdRoot.openedProgress : 0
                    visible: opacity > 0.01

                    HoverHandler {
                        id: protectionHoverHandler
                        enabled: protectionMessageWrapper.visible
                    }

                    Rectangle {
                        id: protectionMessageBackground
                        anchors.centerIn: parent
                        color: Appearance.m3colors.m3error
                        property real padding: 10
                        implicitHeight: protectionMessageRowLayout.implicitHeight + padding * 2
                        implicitWidth: protectionMessageRowLayout.implicitWidth + padding * 2
                        radius: Appearance.rounding.normal
                        border.width: 0

                        RowLayout {
                            id: protectionMessageRowLayout
                            anchors.centerIn: parent
                            MaterialSymbol {
                                text: "dangerous"
                                iconSize: Appearance.font.pixelSize.hugeass
                                color: Appearance.m3colors.m3onError
                            }
                            StyledText {
                                horizontalAlignment: Text.AlignHCenter
                                color: Appearance.m3colors.m3onError
                                wrapMode: Text.Wrap
                                text: root.protectionMessage
                            }
                        }
                    }
                }

                // In-window Output Devices picker card
                OsdDeviceOutputPopup {
                    id: deviceOutputPopup
                    opened: osdRoot.deviceOutputOpen && osdRoot.isExpanded && GlobalStates.osdVolumeOpen && root.currentIndicator === "volume"
                    isLeftPosition: osdRoot.isLeftPosition
                    cardWidth: osdRoot.popupWidth
                    cardHeight: osdContainer.height
                    anchors.top: osdGroupWrapper.top
                    anchors.topMargin: osdRoot.osdMargin
                    anchors.left: osdRoot.isLeftPosition ? osdGroupWrapper.right : undefined
                    anchors.right: !osdRoot.isLeftPosition ? osdGroupWrapper.left : undefined
                    onCloseRequested: {
                        osdRoot.deviceOutputOpen = false;
                        root.resetTimeout();
                    }
                }

                // Main OSD container (slides in/out from the screen edge)
                Item {
                    id: osdGroupWrapper
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: osdRoot.isLeftPosition ? parent.left : undefined
                    anchors.right: !osdRoot.isLeftPosition ? parent.right : undefined
                    anchors.leftMargin: osdRoot.isLeftPosition ? (-width + width * osdRoot.openedProgress) : undefined
                    anchors.rightMargin: !osdRoot.isLeftPosition ? (-width + width * osdRoot.openedProgress) : undefined
                    width: osdContainer.width + 2 * osdMargin
                    height: osdBaseHeight + 2 * osdMargin + (hasExpandableIndicator ? osdContractedWidth + osdMargin : 0)
                    opacity: osdRoot.openedProgress

                    readonly property bool hasExpandableIndicator: root.currentIndicator === "volume" || root.isDisplayIndicator

                    StyledDropShadow {
                        target: osdContainer
                        radius: 24
                        samples: 49
                        color: Appearance.colors.colShadow
                        transparentBorder: true
                    }

                    Rectangle {
                        id: osdContainer
                        anchors.top: parent.top
                        anchors.topMargin: osdMargin
                        anchors.left: osdRoot.isLeftPosition ? parent.left : undefined
                        anchors.leftMargin: osdRoot.isLeftPosition ? osdMargin : undefined
                        anchors.right: !osdRoot.isLeftPosition ? parent.right : undefined
                        anchors.rightMargin: !osdRoot.isLeftPosition ? osdMargin : undefined

                        width: osdContractedWidth + (osdExpandedWidth - osdContractedWidth) * osdRoot.expandedProgress
                        height: osdBaseHeight
                        radius: (Appearance.rounding.windowRounding - osdContractedWidth / 2) * osdRoot.expandedProgress + osdContractedWidth / 2
                        color: Config.options.appearance.transparency.popups
                            ? Appearance.colors.colLayer0
                            : Appearance.m3colors.m3surfaceContainer
                        border.width: 0

                        HoverHandler {
                            id: osdHoverHandler
                            enabled: osdRoot.openedProgress > 0.01
                        }

                        ColumnLayout {
                            id: osdLayout
                            anchors.fill: parent
                            anchors.margins: osdMargin
                            spacing: osdItemSpacing

                            // (1) Volume Top Row (Mute, System Sounds, Output Devices)
                            RowLayout {
                                id: volumeTopRow
                                visible: root.currentIndicator === "volume"
                                spacing: 4 * osdRoot.expandedProgress
                                Layout.fillWidth: true
                                Layout.preferredHeight: osdButtonHeight
                                Layout.fillHeight: false
                                layoutDirection: osdRoot.isLeftPosition ? Qt.LeftToRight : Qt.RightToLeft

                                RippleButton {
                                    id: muteSoundBtn
                                    Layout.preferredHeight: osdButtonHeight
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: osdButtonHeight + (200 - osdButtonHeight) * osdRoot.expandedProgress
                                    buttonRadius: toggledState ? Appearance.rounding.normal : osdButtonHeight / 2

                                    property bool toggledState: (Audio.sink && Audio.sink.audio) ? Audio.sink.audio.muted : false
                                    colBackground: toggledState ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
                                    colBackgroundHover: toggledState ? Appearance.colors.colPrimaryHover : Appearance.colors.colSecondaryContainerHover
                                    colRipple: toggledState ? Appearance.colors.colPrimaryActive : Appearance.colors.colSecondaryContainerActive
                                    readonly property color contentColor: toggledState ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer

                                    contentItem: RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: osdRoot.expandedProgress > 0.01 ? 16 : 0
                                        anchors.rightMargin: osdRoot.expandedProgress > 0.01 ? 16 : 0
                                        spacing: (muteSoundBtnText.visible ? 8 : 0) * osdRoot.expandedProgress

                                        Item { Layout.fillWidth: true }
                                        MaterialSymbol {
                                            text: muteSoundBtn.toggledState ? "volume_off" : "volume_up"
                                            iconSize: 20
                                            color: muteSoundBtn.contentColor
                                            Layout.alignment: Qt.AlignVCenter | (osdRoot.expandedProgress > 0.01 ? Qt.AlignLeft : Qt.AlignHCenter)
                                            fill: muteSoundBtn.toggledState ? 1.0 : 0.0
                                        }
                                        StyledText {
                                            id: muteSoundBtnText
                                            text: muteSoundBtn.toggledState ? Translation.tr("Unmute sound") : Translation.tr("Mute sound")
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            color: muteSoundBtn.contentColor
                                            visible: osdRoot.expandedProgress > 0.5
                                            opacity: (osdRoot.expandedProgress - 0.5) * 2
                                            elide: Text.ElideRight
                                            wrapMode: Text.NoWrap
                                            Layout.fillWidth: true
                                            Layout.alignment: Qt.AlignVCenter
                                        }
                                        Item { Layout.fillWidth: true }
                                    }

                                    onClicked: {
                                        if (Audio.sink && Audio.sink.audio) {
                                            Audio.sink.audio.muted = !Audio.sink.audio.muted;
                                        }
                                        root.triggerOsd();
                                    }

                                    StyledToolTip {
                                        text: muteSoundBtn.toggledState ? Translation.tr("Unmute sound") : Translation.tr("Mute sound")
                                        extraVisibleCondition: !muteSoundBtnText.visible || muteSoundBtnText.truncated
                                    }
                                }

                                Item {
                                    Layout.fillHeight: true
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: (200 + 4 + osdButtonHeight) * osdRoot.expandedProgress
                                    visible: osdRoot.expandedProgress > 0.001
                                    clip: true

                                    RowLayout {
                                        anchors.fill: parent
                                        spacing: 4
                                        layoutDirection: osdRoot.isLeftPosition ? Qt.LeftToRight : Qt.RightToLeft

                                        OsdMorphToggle {
                                            id: disableSystemSoundsBtn
                                            isLeftPosition: osdRoot.isLeftPosition
                                            isFirstInGroup: true
                                            isLastInGroup: false
                                            rightNeighbor: outputDevicesBtn
                                            iconName: Config.options.sounds.enable ? "volume_up" : "volume_off"
                                            label: Config.options.sounds.enable ? Translation.tr("Disable system sounds") : Translation.tr("Enable system sounds")
                                            toggledState: !Config.options.sounds.enable
                                            onClicked: {
                                                Config.options.sounds.enable = !Config.options.sounds.enable;
                                                root.triggerOsd();
                                            }
                                        }

                                        OsdMorphToggle {
                                            id: outputDevicesBtn
                                            isLeftPosition: osdRoot.isLeftPosition
                                            isFirstInGroup: false
                                            isLastInGroup: true
                                            leftNeighbor: disableSystemSoundsBtn
                                            iconOnly: true
                                            useTertiary: true
                                            baseWidth: osdButtonHeight
                                            Layout.preferredHeight: osdButtonHeight
                                            iconName: "headphones"
                                            tooltipText: Translation.tr("Output devices")
                                            toggledState: osdRoot.deviceOutputOpen
                                            onClicked: {
                                                osdRoot.deviceOutputOpen = !osdRoot.deviceOutputOpen;
                                                root.resetTimeout();
                                            }
                                        }
                                    }
                                }
                            }

                            // (1b) Display Top Row (Dark Mode, Nightlight, Auto Nightlight)
                            RowLayout {
                                id: brightnessTopRow
                                visible: root.isDisplayIndicator
                                spacing: 4 * osdRoot.expandedProgress
                                Layout.fillWidth: true
                                Layout.preferredHeight: osdButtonHeight
                                Layout.fillHeight: false
                                layoutDirection: osdRoot.isLeftPosition ? Qt.LeftToRight : Qt.RightToLeft

                                RippleButton {
                                    id: darkModeBtn
                                    Layout.preferredHeight: osdButtonHeight
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: osdButtonHeight + (200 - osdButtonHeight) * osdRoot.expandedProgress
                                    buttonRadius: toggledState ? Appearance.rounding.normal : osdButtonHeight / 2

                                    property bool toggledState: Appearance.m3colors.darkmode
                                    colBackground: toggledState ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
                                    colBackgroundHover: toggledState ? Appearance.colors.colPrimaryHover : Appearance.colors.colSecondaryContainerHover
                                    colRipple: toggledState ? Appearance.colors.colPrimaryActive : Appearance.colors.colSecondaryContainerActive
                                    readonly property color contentColor: toggledState ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer

                                    contentItem: RowLayout {
                                        anchors.fill: parent
                                        anchors.leftMargin: osdRoot.expandedProgress > 0.01 ? 16 : 0
                                        anchors.rightMargin: osdRoot.expandedProgress > 0.01 ? 16 : 0
                                        spacing: (darkModeBtnText.visible ? 8 : 0) * osdRoot.expandedProgress

                                        Item { Layout.fillWidth: true }
                                        MaterialSymbol {
                                            text: darkModeBtn.toggledState ? "dark_mode" : "light_mode"
                                            iconSize: 20
                                            color: darkModeBtn.contentColor
                                            Layout.alignment: Qt.AlignVCenter | (osdRoot.expandedProgress > 0.01 ? Qt.AlignLeft : Qt.AlignHCenter)
                                            fill: darkModeBtn.toggledState ? 1.0 : 0.0
                                        }
                                        StyledText {
                                            id: darkModeBtnText
                                            text: darkModeBtn.toggledState ? Translation.tr("Dark mode") : Translation.tr("Light mode")
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            color: darkModeBtn.contentColor
                                            visible: osdRoot.expandedProgress > 0.5
                                            opacity: (osdRoot.expandedProgress - 0.5) * 2
                                            elide: Text.ElideRight
                                            wrapMode: Text.NoWrap
                                            Layout.fillWidth: true
                                            Layout.alignment: Qt.AlignVCenter
                                        }
                                        Item { Layout.fillWidth: true }
                                    }

                                    onClicked: {
                                        if (Appearance.m3colors.darkmode)
                                            DarkModeService.disableDarkMode();
                                        else
                                            DarkModeService.enableDarkMode();
                                        root.triggerOsd();
                                    }

                                    StyledToolTip {
                                        text: darkModeBtn.toggledState ? Translation.tr("Dark mode") : Translation.tr("Light mode")
                                        extraVisibleCondition: !darkModeBtnText.visible || darkModeBtnText.truncated
                                    }
                                }

                                Item {
                                    Layout.fillHeight: true
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: (200 + 4 + osdButtonHeight) * osdRoot.expandedProgress
                                    visible: osdRoot.expandedProgress > 0.001
                                    clip: true

                                    RowLayout {
                                        anchors.fill: parent
                                        spacing: 4
                                        layoutDirection: osdRoot.isLeftPosition ? Qt.LeftToRight : Qt.RightToLeft

                                        OsdMorphToggle {
                                            id: nightlightBtn
                                            isLeftPosition: osdRoot.isLeftPosition
                                            isFirstInGroup: true
                                            isLastInGroup: false
                                            rightNeighbor: autoNightlightBtn
                                            iconName: "wb_twilight"
                                            label: toggledState ? Translation.tr("Disable nightlight") : Translation.tr("Enable nightlight")
                                            toggledState: Hyprsunset.temperatureActive
                                            onClicked: {
                                                Hyprsunset.toggleTemperature();
                                                root.triggerOsd();
                                            }
                                        }

                                        OsdMorphToggle {
                                            id: autoNightlightBtn
                                            isLeftPosition: osdRoot.isLeftPosition
                                            isFirstInGroup: false
                                            isLastInGroup: true
                                            leftNeighbor: nightlightBtn
                                            iconOnly: true
                                            baseWidth: osdButtonHeight
                                            Layout.preferredHeight: osdButtonHeight
                                            iconName: "schedule"
                                            tooltipText: toggledState ? Translation.tr("Auto nightlight on") : Translation.tr("Auto nightlight off")
                                            toggledState: Config.options.light.night.automatic
                                            onClicked: {
                                                Config.options.light.night.automatic = !Config.options.light.night.automatic;
                                                root.triggerOsd();
                                            }
                                        }
                                    }
                                }
                            }

                            // (1c) Top button for non-volume/display indicators (playerVolume, keyboardBrightness)
                            OsdTopButton {
                                visible: root.currentIndicator !== "volume" && !root.isDisplayIndicator
                                currentIndicator: root.currentIndicator
                                expandedProgress: osdRoot.expandedProgress
                                buttonHeight: osdButtonHeight
                                Layout.fillWidth: false
                                Layout.alignment: osdRoot.isLeftPosition ? Qt.AlignLeft : Qt.AlignRight
                                Layout.preferredHeight: buttonHeight
                                Layout.preferredWidth: osdButtonHeight + (parent.width - osdButtonHeight) * osdRoot.expandedProgress
                                onClicked: root.triggerOsd()
                            }

                            // (2) Sliders Row
                            OsdSlidersRow {
                                id: slidersRow
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                currentIndicator: root.currentIndicator
                                expandedProgress: osdRoot.expandedProgress
                                sliderTrackWidth: osdRoot.osdSliderTrackWidth
                                displayValue: osdRoot.displayValue
                                maxLimit: osdRoot.maxLimit
                                currentIcon: root.currentIcon
                                isLeftPosition: osdRoot.isLeftPosition
                                buttonWidth: osdRoot.osdButtonHeight
                                extrasExpandedWidth: osdRoot.extrasExpandedWidth
                                rootOsd: root
                                osdRowSpacing: osdRoot.osdRowSpacing
                                osdGroupSpacing: osdRoot.osdGroupSpacing
                            }

                            // (3) Volume Bottom Row (Collapse, Stereo/Mono, EasyEffects, Mute Mic)
                            RowLayout {
                                id: volumeBottomRow
                                visible: root.currentIndicator === "volume"
                                spacing: 4 * osdRoot.expandedProgress
                                Layout.fillWidth: true
                                Layout.preferredHeight: osdButtonHeight
                                Layout.fillHeight: false
                                layoutDirection: osdRoot.isLeftPosition ? Qt.LeftToRight : Qt.RightToLeft

                                OsdCollapseButton {
                                    isExpanded: osdRoot.isExpanded
                                    hasExpandableIndicator: osdGroupWrapper.hasExpandableIndicator
                                    isLeftPosition: osdRoot.isLeftPosition
                                    buttonHeight: osdButtonHeight
                                    expandedProgress: osdRoot.expandedProgress
                                    buttonRadius: osdButtonHeight / 2
                                    showText: false
                                    Layout.fillWidth: false
                                    Layout.preferredHeight: osdButtonHeight
                                    Layout.preferredWidth: osdButtonHeight
                                    onClicked: {
                                        osdRoot.isExpanded = !osdRoot.isExpanded;
                                        root.resetTimeout();
                                    }
                                }

                                Item {
                                    Layout.fillHeight: true
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: osdRoot.extrasExpandedWidth * osdRoot.expandedProgress
                                    visible: osdRoot.expandedProgress > 0.001
                                    clip: true

                                    RowLayout {
                                        anchors.fill: parent
                                        spacing: 4
                                        layoutDirection: osdRoot.isLeftPosition ? Qt.LeftToRight : Qt.RightToLeft

                                        OsdMorphToggle {
                                            id: stereoMonoBtn
                                            isLeftPosition: osdRoot.isLeftPosition
                                            isFirstInGroup: true
                                            isLastInGroup: false
                                            rightNeighbor: easyEffectsBtn
                                            iconName: Config.options.sounds.monoAudio ? "hearing_disabled" : "surround_sound"
                                            label: Config.options.sounds.monoAudio ? Translation.tr("Mono") : Translation.tr("Stereo")
                                            toggledState: Config.options.sounds.monoAudio
                                            onClicked: {
                                                MonoAudioService.toggle();
                                                root.triggerOsd();
                                            }
                                        }

                                        OsdMorphToggle {
                                            id: easyEffectsBtn
                                            isLeftPosition: osdRoot.isLeftPosition
                                            isFirstInGroup: false
                                            isLastInGroup: false
                                            leftNeighbor: stereoMonoBtn
                                            rightNeighbor: muteMicBtn
                                            iconName: "graphic_eq"
                                            label: EasyEffects.active ? Translation.tr("EasyEffects On") : Translation.tr("EasyEffects Off")
                                            toggledState: EasyEffects.active
                                            onClicked: {
                                                EasyEffects.toggle();
                                                root.triggerOsd();
                                            }
                                        }

                                        OsdMorphToggle {
                                            id: muteMicBtn
                                            isLeftPosition: osdRoot.isLeftPosition
                                            isFirstInGroup: false
                                            isLastInGroup: true
                                            leftNeighbor: easyEffectsBtn
                                            iconName: toggledState ? "mic_off" : "mic"
                                            label: toggledState ? Translation.tr("Unmute Mic") : Translation.tr("Mute Mic")
                                            toggledState: (Audio.source && Audio.source.audio && Audio.source.audio.muted) ? true : false
                                            onClicked: {
                                                Audio.toggleMicMute();
                                                root.triggerOsd();
                                            }
                                        }
                                    }
                                }
                            }

                            // (3b) Display Bottom Row (Collapse, Keyboard Backlight, Gamma Reset)
                            RowLayout {
                                id: brightnessBottomRow
                                visible: root.isDisplayIndicator
                                spacing: 4 * osdRoot.expandedProgress
                                Layout.fillWidth: true
                                Layout.preferredHeight: osdButtonHeight
                                Layout.fillHeight: false
                                layoutDirection: osdRoot.isLeftPosition ? Qt.LeftToRight : Qt.RightToLeft

                                OsdCollapseButton {
                                    isExpanded: osdRoot.isExpanded
                                    hasExpandableIndicator: osdGroupWrapper.hasExpandableIndicator
                                    isLeftPosition: osdRoot.isLeftPosition
                                    buttonHeight: osdButtonHeight
                                    expandedProgress: osdRoot.expandedProgress
                                    buttonRadius: osdButtonHeight / 2
                                    showText: false
                                    Layout.fillWidth: false
                                    Layout.preferredHeight: osdButtonHeight
                                    Layout.preferredWidth: osdButtonHeight
                                    onClicked: {
                                        osdRoot.isExpanded = !osdRoot.isExpanded;
                                        root.resetTimeout();
                                    }
                                }

                                Item {
                                    Layout.fillHeight: true
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: osdRoot.extrasExpandedWidth * osdRoot.expandedProgress
                                    visible: osdRoot.expandedProgress > 0.001
                                    clip: true

                                    RowLayout {
                                        anchors.fill: parent
                                        spacing: 4
                                        layoutDirection: osdRoot.isLeftPosition ? Qt.LeftToRight : Qt.RightToLeft

                                        OsdMorphToggle {
                                            id: keyboardBacklightBtn
                                            visible: KeyboardBacklight.available
                                            isLeftPosition: osdRoot.isLeftPosition
                                            isFirstInGroup: true
                                            isLastInGroup: false
                                            rightNeighbor: gammaResetBtn
                                            iconName: "keyboard"
                                            label: toggledState ? Translation.tr("Kbd Backlight On") : Translation.tr("Kbd Backlight Off")
                                            toggledState: KeyboardBacklight.currentValue > 0
                                            onClicked: {
                                                if (KeyboardBacklight.available && KeyboardBacklight.ready) {
                                                    KeyboardBacklight.setValue(KeyboardBacklight.currentValue > 0 ? 0 : KeyboardBacklight.maxValue);
                                                }
                                                root.triggerOsd();
                                            }
                                        }

                                        OsdMorphToggle {
                                            id: gammaResetBtn
                                            isLeftPosition: osdRoot.isLeftPosition
                                            isFirstInGroup: !KeyboardBacklight.available
                                            isLastInGroup: true
                                            leftNeighbor: KeyboardBacklight.available ? keyboardBacklightBtn : null
                                            Layout.minimumWidth: osdButtonHeight
                                            iconName: "wb_sunny"
                                            label: toggledState ? Translation.tr("Low Gamma") : Translation.tr("Normal Gamma")
                                            toggledState: Hyprsunset.gamma !== 100
                                            onClicked: {
                                                Hyprsunset.setGamma(Hyprsunset.gamma === 100 ? Hyprsunset.gammaLowerLimit : 100);
                                                root.triggerOsd();
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Quick action circle below the contracted OSD (SongRec for volume, Nightlight for display)
                    Rectangle {
                        id: musicCircleContainer
                        width: osdRoot.osdContractedWidth
                        height: osdRoot.osdContractedWidth
                        radius: width / 2
                        anchors.top: osdContainer.bottom
                        anchors.topMargin: osdMargin
                        anchors.horizontalCenter: osdContainer.horizontalCenter
                        opacity: (root.currentIndicator === "volume" || root.isDisplayIndicator) && !osdRoot.isExpanded ? osdRoot.openedProgress : 0.0
                        scale: opacity
                        visible: osdGroupWrapper.hasExpandableIndicator && opacity > 0.001
                        color: Config.options.appearance.transparency.popups
                            ? Appearance.colors.colLayer0
                            : Appearance.m3colors.m3surfaceContainer

                        HoverHandler {
                            id: musicCircleHoverHandler
                            enabled: musicCircleContainer.visible
                        }

                        RippleButton {
                            id: musicCircle
                            anchors.centerIn: parent
                            width: osdButtonHeight
                            height: osdButtonHeight
                            buttonRadius: width / 2
                            rippleEnabled: true

                            toggled: root.isDisplayIndicator ? Hyprsunset.temperatureActive : SongRec.running
                            colBackground: Appearance.colors.colSecondaryContainer
                            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
                            colBackgroundToggled: Appearance.colors.colPrimary
                            colBackgroundToggledHover: Appearance.colors.colPrimaryHover
                            colRipple: Appearance.colors.colSecondaryContainerActive
                            colRippleToggled: Appearance.colors.colPrimaryActive

                            readonly property color contentColor: toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer

                            contentItem: MaterialSymbol {
                                text: root.isDisplayIndicator ? "wb_twilight" : "music_note"
                                color: musicCircle.contentColor
                                iconSize: 24
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }

                            onClicked: {
                                if (root.isDisplayIndicator)
                                    Hyprsunset.toggleTemperature();
                                else
                                    SongRec.toggleRunning();
                                root.triggerOsd();
                            }

                            StyledToolTip {
                                text: root.isDisplayIndicator
                                    ? (Hyprsunset.temperatureActive ? Translation.tr("Disable nightlight") : Translation.tr("Enable nightlight"))
                                    : (SongRec.running ? Translation.tr("Stop music recognition") : Translation.tr("Start music recognition"))
                                extraVisibleCondition: musicCircle.hovered
                            }
                        }
                    }
                }
            }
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
            if (osdLoader.item)
                osdLoader.item.isExpanded = true;
            root.triggerOsd();
        }

        function collapse() {
            if (osdLoader.item)
                osdLoader.item.isExpanded = false;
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

    onCurrentIndicatorChanged: GlobalStates.osdCurrentIndicator = currentIndicator
    onProtectionMessageChanged: GlobalStates.osdProtectionMessage = protectionMessage

    Component.onCompleted: {
        GlobalStates.osdCurrentIndicator = currentIndicator;
        GlobalStates.osdProtectionMessage = protectionMessage;
        root.osdWindowAlive = GlobalStates.osdVolumeOpen;
    }
}
