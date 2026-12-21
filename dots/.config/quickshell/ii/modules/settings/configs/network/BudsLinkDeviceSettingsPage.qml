pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Bluetooth
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.common.widgets.bluetooth
import qs.modules.common.widgets.bluetooth.budslink
import "../../../../services/budslink/GalaxyBudsModels.js" as GalaxyBudsModels

/**
 * Native Settings sub-page for BudsLink Galaxy Buds hardware controls.
 *
 * Reads and writes the device's BudsLink configuration live through
 * EarbudsControlService -> BudsLinkService -> scripts/budslink/bridge.js,
 * adapting visible controls to the connected model's capability flags.
 */
ContentPage {
    id: root

    property bool showBackButton: false
    signal goBack()

    forceWidth: false

    readonly property string mac: EarbudsControlService.activeSettingsMac
    readonly property BluetoothDevice device: EarbudsControlService.findDeviceByMac(root.mac)
    readonly property var hw: EarbudsControlService.deviceSettingsForMac(root.mac)
    readonly property bool hwAvailable: Boolean(root.hw && root.hw.available)
    readonly property var features: (root.hw && root.hw.features) ? root.hw.features : ({})
    readonly property var rawSettings: (root.hw && root.hw.settings) ? root.hw.settings : ({})
    readonly property bool isPinch: Boolean(root.features.advancedTouchIsPinch)

    readonly property var batteryData: root.device ? EarbudsControlService.batteryInfo(root.device) : null
    readonly property var noiseData: root.device ? EarbudsControlService.noiseControl(root.device) : null
    readonly property var caData: root.device ? EarbudsControlService.conversationAwareness(root.device) : null

    readonly property string deviceTitle: {
        if (root.device && root.device.name && root.device.name.length > 0)
            return root.device.name;
        if (root.rawSettings && root.rawSettings.alias && root.rawSettings.alias.length > 0)
            return root.rawSettings.alias;
        if (root.hw && root.hw.modelName)
            return root.hw.modelName;
        return Translation.tr("Earbud settings");
    }

    function setSetting(key: string, value: var): void {
        if (!root.mac || !key)
            return;
        EarbudsControlService.setDeviceSetting(root.mac, key, value);
    }

    function clampInt(val: var, minVal: int, maxVal: int, fallback: int): int {
        const n = Number(val);
        if (!Number.isFinite(n))
            return fallback;
        return Math.max(minVal, Math.min(maxVal, Math.round(n)));
    }

    function stereoBalanceLabel(val: int): string {
        if (val === 16)
            return Translation.tr("Center");
        if (val < 16)
            return Translation.tr("Left %1").arg(16 - val);
        return Translation.tr("Right %1").arg(val - 16);
    }

    function ambientToneLabel(val: int): string {
        switch (val) {
            case 0: return Translation.tr("Softest");
            case 1: return Translation.tr("Soft");
            case 2: return Translation.tr("Normal");
            case 3: return Translation.tr("Clear");
            case 4: return Translation.tr("Clearest");
            default: return String(val);
        }
    }

    // Stop ringing if the user leaves the page while Find My Earbuds is active.
    Component.onDestruction: {
        if (root.hwAvailable && root.rawSettings["ring-state"] === "playing") {
            root.setSetting("ring-state", "stopped");
        }
    }

    component HardwareSwitch: ConfigSwitch {
        id: hwSwitch
        required property string settingKey
        readonly property bool currentValue: Boolean(root.rawSettings[hwSwitch.settingKey])
        checked: hwSwitch.currentValue
        onCheckedChanged: {
            if (checked === hwSwitch.currentValue)
                return;
            root.setSetting(hwSwitch.settingKey, checked);
            checked = Qt.binding(() => hwSwitch.currentValue);
        }
    }

    component CycleMaskRow: ColumnLayout {
        id: cycleRow
        required property string title
        required property string settingKey
        readonly property int currentMask: Number(root.rawSettings[cycleRow.settingKey]) || 0
        readonly property var optionsList: (root.hw && root.hw.ncCycleOptions) ? root.hw.ncCycleOptions : []

        Layout.fillWidth: true
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            StyledText {
                Layout.fillWidth: true
                text: cycleRow.title
                font.pixelSize: Appearance.font.pixelSize.small
                color: Appearance.colors.colOnLayer1
            }

            StyledText {
                text: Translation.tr("Select at least 2")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }
        }

        Flow {
            Layout.fillWidth: true
            spacing: 6

            Repeater {
                model: cycleRow.optionsList

                delegate: RippleButton {
                    id: modeChip
                    required property var modelData
                    readonly property int bit: Number(modelData.bit) || 0
                    readonly property bool active: (cycleRow.currentMask & modeChip.bit) !== 0
                    readonly property bool canDisable: GalaxyBudsModels.countBits(cycleRow.currentMask) > 2

                    implicitHeight: 34
                    implicitWidth: chipRow.implicitWidth + 24
                    buttonRadius: Appearance.rounding.full
                    colBackground: modeChip.active
                        ? Appearance.colors.colPrimary
                        : Appearance.colors.colLayer2
                    colBackgroundHover: modeChip.active
                        ? Appearance.colors.colPrimaryHover
                        : Appearance.colors.colLayer2Hover
                    colRipple: modeChip.active
                        ? Appearance.colors.colPrimaryActive
                        : Appearance.colors.colLayer2Active
                    opacity: (modeChip.active && !modeChip.canDisable) ? 0.85 : 1.0

                    onClicked: {
                        if (modeChip.active && !modeChip.canDisable)
                            return;
                        const nextMask = modeChip.active
                            ? (cycleRow.currentMask & ~modeChip.bit)
                            : (cycleRow.currentMask | modeChip.bit);
                        root.setSetting(cycleRow.settingKey, nextMask);
                    }

                    RowLayout {
                        id: chipRow
                        anchors.centerIn: parent
                        spacing: 6

                        MaterialSymbol {
                            text: modeChip.active ? "check" : (modeChip.modelData.icon || "tune")
                            iconSize: 16
                            color: modeChip.active
                                ? Appearance.colors.colOnPrimary
                                : Appearance.colors.colOnLayer2
                        }

                        StyledText {
                            text: Translation.tr(modeChip.modelData.label || "")
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            font.weight: modeChip.active ? Font.DemiBold : Font.Normal
                            color: modeChip.active
                                ? Appearance.colors.colOnPrimary
                                : Appearance.colors.colOnLayer2
                        }
                    }
                }
            }
        }
    }

    ConfigSubPageHeader {
        Layout.fillWidth: true
        visible: root.showBackButton
        title: root.deviceTitle
        onBack: root.goBack()
    }

    NoticeBox {
        Layout.fillWidth: true
        visible: !root.hwAvailable
        materialIcon: "bluetooth_disabled"
        text: Translation.tr("These earbuds are disconnected or their BudsLink settings are currently unavailable.")
    }

    // 1. Live Status, Battery & Noise Control
    ContentSection {
        visible: root.hwAvailable
        icon: "earbuds"
        title: (root.hw && root.hw.modelName) ? root.hw.modelName : Translation.tr("Status")

        BluetoothBatteryBreakdown {
            visible: Boolean(root.batteryData && root.batteryData.available)
            batteryInfo: root.batteryData
            compact: false
            showLabels: true
            showCase: true
            horizontal: true
            Layout.fillWidth: true
        }

        ColumnLayout {
            visible: Boolean(root.noiseData && root.noiseData.available && root.noiseData.modes.length > 0)
            Layout.fillWidth: true
            spacing: 6

            StyledText {
                text: Translation.tr("Noise Control")
                font.pixelSize: Appearance.font.pixelSize.smaller
                font.weight: Font.DemiBold
                color: Appearance.colors.colSubtext
            }

            EarbudsNoiseControlSelector {
                Layout.fillWidth: true
                modes: root.noiseData ? root.noiseData.modes : []
                currentMode: root.noiseData ? root.noiseData.currentMode : "off"
                onModeRequested: modeKey => {
                    if (root.device)
                        EarbudsControlService.setNoiseMode(root.device, modeKey);
                }
            }
        }

        EarbudsConversationAwareness {
            visible: Boolean(root.caData && root.caData.available)
            enabled: root.caData ? root.caData.enabled : false
            available: root.caData ? root.caData.available : false
            title: (root.caData && root.caData.title) ? root.caData.title : Translation.tr("Conversation Awareness")
            onToggled: en => {
                if (root.device)
                    EarbudsControlService.setConversationAwareness(root.device, en);
            }
        }

        BudsLinkDynamicControls {
            visible: root.device !== null
            device: root.device
        }
    }

    // 2. Playback Behavior (In-Ear Detection)
    ContentSection {
        visible: root.hwAvailable
        icon: "hearing"
        title: Translation.tr("Playback behavior")

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: Translation.tr("Automatically pause or resume playback based on wearing detection.")
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
        }

        ConfigSelectionArray {
            currentValue: Number(root.rawSettings["wear-detection-mode"]) || 0
            options: GalaxyBudsModels.WEAR_DETECTION_OPTIONS.map(opt => ({
                displayName: Translation.tr(opt.label),
                value: opt.value
            }))
            onSelected: newValue => root.setSetting("wear-detection-mode", Number(newValue))
        }

        StyledText {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: {
                const mode = Number(root.rawSettings["wear-detection-mode"]) || 0;
                const match = GalaxyBudsModels.WEAR_DETECTION_OPTIONS.find(o => o.value === mode);
                return match ? Translation.tr(match.description) : "";
            }
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
        }
    }

    // 3. Voice Detection (Conversation Detect duration, when supported)
    ContentSection {
        visible: root.hwAvailable && Boolean(root.features.detectConversations)
        icon: "record_voice_over"
        title: Translation.tr("Voice detection")

        StyledText {
            Layout.fillWidth: true
            text: Translation.tr("Duration before resuming previous noise control mode")
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
        }

        ConfigSelectionArray {
            currentValue: Number(root.rawSettings["s2c-time"]) || 0
            options: GalaxyBudsModels.VOICE_DURATION_OPTIONS.map(opt => ({
                displayName: Translation.tr(opt.label),
                value: opt.value
            }))
            onSelected: newValue => root.setSetting("s2c-time", Number(newValue))
        }
    }

    // 4. Equalizer & Sound Balance
    ContentSection {
        visible: root.hwAvailable
        icon: "equalizer"
        title: Translation.tr("Equalizer")

        StyledText {
            Layout.fillWidth: true
            text: Translation.tr("Equalizer preset")
            font.pixelSize: Appearance.font.pixelSize.smaller
            color: Appearance.colors.colSubtext
        }

        ConfigSelectionArray {
            currentValue: root.rawSettings["eq-preset"] !== undefined ? Number(root.rawSettings["eq-preset"]) : 255
            options: GalaxyBudsModels.EQ_PRESETS.map(opt => ({
                displayName: Translation.tr(opt.label),
                value: opt.value
            }))
            onSelected: newValue => root.setSetting("eq-preset", Number(newValue))
        }

        ConfigSlider {
            visible: Boolean(root.features.stereoPan)
            buttonIcon: "balance"
            text: Translation.tr("Stereo balance")
            from: 0
            to: 32
            stepSize: 1
            snapMode: Slider.SnapAlways
            usePercentTooltip: false
            badgeText: root.stereoBalanceLabel(Math.round(value))
            tooltipContent: root.stereoBalanceLabel(Math.round(value))
            value: pressed ? value : root.clampInt(root.rawSettings["stereo-bal"], 0, 32, 16)
            onMoved: root.setSetting("stereo-bal", Math.round(value))
        }
    }

    // 5. Earbuds Controls (Touch / Pinch & Call Gestures)
    ContentSection {
        visible: root.hwAvailable
        icon: "touch_app"
        title: Translation.tr("Earbuds controls")

        HardwareSwitch {
            settingKey: "tp-enabled"
            buttonIcon: "touch_app"
            text: root.isPinch
                ? Translation.tr("Media controls (pinch and swipe)")
                : Translation.tr("Enable touch controls")
        }

        HardwareSwitch {
            visible: Boolean(root.features.advancedTouchLock)
            enabled: Boolean(root.rawSettings["tp-enabled"])
            settingKey: "tp-adv-single"
            buttonIcon: "looks_one"
            text: Translation.tr("Single tap")
        }

        HardwareSwitch {
            visible: Boolean(root.features.advancedTouchLock)
            enabled: Boolean(root.rawSettings["tp-enabled"])
            settingKey: "tp-adv-double"
            buttonIcon: "looks_two"
            text: Translation.tr("Double tap")
        }

        HardwareSwitch {
            visible: Boolean(root.features.advancedTouchLock)
            enabled: Boolean(root.rawSettings["tp-enabled"])
            settingKey: "tp-adv-triple"
            buttonIcon: "looks_3"
            text: Translation.tr("Triple tap")
        }

        HardwareSwitch {
            visible: Boolean(root.features.advancedTouchLock)
            enabled: Boolean(root.rawSettings["tp-enabled"])
            settingKey: "tp-adv-hold"
            buttonIcon: "pan_tool_alt"
            text: Translation.tr("Touch and hold")
        }

        HardwareSwitch {
            visible: Boolean(root.features.advancedTouchLockForCalls)
            enabled: Boolean(root.rawSettings["tp-enabled"])
            settingKey: "tp-adv-call-double"
            buttonIcon: "call"
            text: root.isPinch
                ? Translation.tr("Pinch to answer or end call")
                : Translation.tr("Double tap to answer or end call")
        }

        HardwareSwitch {
            visible: Boolean(root.features.advancedTouchLockForCalls)
            enabled: Boolean(root.rawSettings["tp-enabled"])
            settingKey: "tp-adv-call-hold"
            buttonIcon: "call_end"
            text: root.isPinch
                ? Translation.tr("Pinch and hold to decline call")
                : Translation.tr("Touch and hold to decline call")
        }

        ColumnLayout {
            visible: Boolean(root.features.lightingControl)
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 4

            StyledText {
                text: Translation.tr("Earbuds lighting controls")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }

            ConfigSelectionArray {
                currentValue: Number(root.rawSettings["tp-lighting"]) || 2
                options: GalaxyBudsModels.LIGHTING_OPTIONS.map(opt => ({
                    displayName: Translation.tr(opt.label),
                    value: opt.value
                }))
                onSelected: newValue => root.setSetting("tp-lighting", Number(newValue))
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: 6
            spacing: 4

            StyledText {
                text: root.isPinch
                    ? Translation.tr("Left earbud pinch and hold function")
                    : Translation.tr("Left earbud touch and hold function")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }

            ConfigSelectionArray {
                currentValue: Number(root.rawSettings["th-left"])
                options: ((root.hw && root.hw.touchHoldOptions) ? root.hw.touchHoldOptions : []).map(opt => ({
                    displayName: Translation.tr(opt.label),
                    value: opt.value
                }))
                onSelected: newValue => root.setSetting("th-left", Number(newValue))
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 4

            StyledText {
                text: root.isPinch
                    ? Translation.tr("Right earbud pinch and hold function")
                    : Translation.tr("Right earbud touch and hold function")
                font.pixelSize: Appearance.font.pixelSize.smaller
                color: Appearance.colors.colSubtext
            }

            ConfigSelectionArray {
                currentValue: Number(root.rawSettings["th-right"])
                options: ((root.hw && root.hw.touchHoldOptions) ? root.hw.touchHoldOptions : []).map(opt => ({
                    displayName: Translation.tr(opt.label),
                    value: opt.value
                }))
                onSelected: newValue => root.setSetting("th-right", Number(newValue))
            }
        }
    }

    // 6. Touch and Hold Noise Control Cycle
    ContentSection {
        visible: root.hwAvailable && Boolean(root.features.noiseControl)
        icon: "sync"
        title: root.isPinch
            ? Translation.tr("Pinch and hold noise control cycle")
            : Translation.tr("Touch and hold noise control cycle")

        CycleMaskRow {
            visible: Boolean(root.features.noiseControlModeDualSide)
            title: Translation.tr("Left earbud")
            settingKey: "nc-cycle-left"
        }

        CycleMaskRow {
            title: Boolean(root.features.noiseControlModeDualSide)
                ? Translation.tr("Right earbud")
                : Translation.tr("Modes to cycle through")
            settingKey: "nc-cycle-right"
        }
    }

    // 7. Customize Ambient Sound
    ContentSection {
        visible: root.hwAvailable && Boolean(root.features.ambientCustomize)
        icon: "surround_sound"
        title: Translation.tr("Customize ambient sound")

        HardwareSwitch {
            settingKey: "amb-enable"
            buttonIcon: "tune"
            text: Translation.tr("Customize ambient sound")
        }

        ConfigSlider {
            readonly property int maxVol: Number(root.features.ambientCustomizeVolume) || 2
            enabled: Boolean(root.rawSettings["amb-enable"])
            opacity: enabled ? 1.0 : 0.55
            buttonIcon: "volume_up"
            text: Translation.tr("Left ambient sound volume")
            from: 0
            to: maxVol
            stepSize: 1
            snapMode: Slider.SnapAlways
            usePercentTooltip: false
            badgeText: String(Math.round(value))
            tooltipContent: String(Math.round(value))
            value: pressed ? value : root.clampInt(root.rawSettings["amb-left"], 0, maxVol, 0)
            onMoved: root.setSetting("amb-left", Math.round(value))
        }

        ConfigSlider {
            readonly property int maxVol: Number(root.features.ambientCustomizeVolume) || 2
            enabled: Boolean(root.rawSettings["amb-enable"])
            opacity: enabled ? 1.0 : 0.55
            buttonIcon: "volume_up"
            text: Translation.tr("Right ambient sound volume")
            from: 0
            to: maxVol
            stepSize: 1
            snapMode: Slider.SnapAlways
            usePercentTooltip: false
            badgeText: String(Math.round(value))
            tooltipContent: String(Math.round(value))
            value: pressed ? value : root.clampInt(root.rawSettings["amb-right"], 0, maxVol, 0)
            onMoved: root.setSetting("amb-right", Math.round(value))
        }

        ConfigSlider {
            enabled: Boolean(root.rawSettings["amb-enable"])
            opacity: enabled ? 1.0 : 0.55
            buttonIcon: "graphic_eq"
            text: Translation.tr("Ambient sound tone")
            from: 0
            to: 4
            stepSize: 1
            snapMode: Slider.SnapAlways
            usePercentTooltip: false
            badgeText: root.ambientToneLabel(Math.round(value))
            tooltipContent: root.ambientToneLabel(Math.round(value))
            value: pressed ? value : root.clampInt(root.rawSettings["amb-tone"], 0, 4, 2)
            onMoved: root.setSetting("amb-tone", Math.round(value))
        }
    }

    // 8. Additional Settings & Find My Earbuds
    ContentSection {
        visible: root.hwAvailable
        icon: "settings"
        title: Translation.tr("Additional settings")

        HardwareSwitch {
            visible: Boolean(root.features.ambientSidetone)
            settingKey: "sidetone"
            buttonIcon: "phone_in_talk"
            text: Translation.tr("Ambient sound during calls")
            description: Translation.tr("Hear your own voice more clearly during phone calls.")
        }

        HardwareSwitch {
            visible: Boolean(root.features.noiseControlsWithOneEarbud)
            settingKey: "nc-one"
            buttonIcon: "noise_control_on"
            text: Translation.tr("Noise controls with one earbud")
            description: Translation.tr("Allow ANC and ambient sound when wearing only a single earbud.")
        }

        HardwareSwitch {
            visible: Boolean(root.features.doubleTapVolume)
            settingKey: "2tap-vol"
            buttonIcon: "volume_down"
            text: Translation.tr("Double tap outside edge for volume")
        }

        // Find My Earbuds row
        Rectangle {
            Layout.fillWidth: true
            implicitHeight: ringRow.implicitHeight + 20
            radius: Appearance.rounding.large
            color: Appearance.colors.colLayer2

            RowLayout {
                id: ringRow
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 12
                anchors.topMargin: 10
                anchors.bottomMargin: 10
                spacing: 12

                MaterialSymbol {
                    text: root.rawSettings["ring-state"] === "playing" ? "notifications_active" : "location_searching"
                    iconSize: Appearance.font.pixelSize.larger
                    color: root.rawSettings["ring-state"] === "playing"
                        ? Appearance.colors.colPrimary
                        : Appearance.colors.colOnLayer2
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2

                    StyledText {
                        Layout.fillWidth: true
                        text: Translation.tr("Find my earbuds")
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colOnLayer2
                    }

                    StyledText {
                        Layout.fillWidth: true
                        text: root.rawSettings["ring-state"] === "playing"
                            ? Translation.tr("Ringing earbuds… Make sure you are not wearing them.")
                            : Translation.tr("Play a loud chirp to locate your earbuds.")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                    }
                }

                RippleButtonWithIcon {
                    readonly property bool ringing: root.rawSettings["ring-state"] === "playing"
                    materialIcon: ringing ? "stop" : "play_arrow"
                    mainText: ringing ? Translation.tr("Stop") : Translation.tr("Ring")
                    colBackground: ringing ? Appearance.colors.colErrorContainer : Appearance.colors.colPrimary
                    colBackgroundHover: ringing ? Appearance.colors.colErrorContainerHover : Appearance.colors.colPrimaryHover
                    colText: ringing ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnPrimary
                    onClicked: root.setSetting("ring-state", ringing ? "stopped" : "playing")
                }
            }
        }

        RowLayout {
            visible: root.device !== null && EarbudsControlService.supports(root.device, "deviceSettings")
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 8

            Item { Layout.fillWidth: true }

            RippleButtonWithIcon {
                materialIcon: "open_in_new"
                mainText: Translation.tr("Open BudsLink app")
                colBackground: Appearance.colors.colLayer2
                colBackgroundHover: Appearance.colors.colLayer2Hover
                colText: Appearance.colors.colOnLayer2
                onClicked: EarbudsControlService.openDeviceSettings(root.mac)
            }
        }
    }
}
