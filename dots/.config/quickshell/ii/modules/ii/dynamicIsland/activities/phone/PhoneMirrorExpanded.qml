pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.indicators
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * The phone on this screen: the three keys every phone has, recording it, and the way out.
 * The keys used less - its volume, its shade, its power - come out with "more".
 */
Item {
    id: root

    readonly property string deviceName: KdeConnectService.activeDeviceDisplayName || Translation.tr("Phone")
    readonly property bool recording: PhoneScrcpyService.recordingRunning
    readonly property bool flex: Boolean(Config.options?.phone?.scrcpy?.appMode?.flexDisplay)
    /** Only the shell's own mirror window counts its time; the sidebar's does not. */
    readonly property int elapsedMs: root.recording ? PhoneScrcpyService.recordingElapsedMs
        : PhoneScrcpyService.mirrorRunning ? PhoneScrcpyService.mirrorElapsedMs : 0
    property bool more: false
    readonly property var heroItems: [portrait]

    readonly property real margin: 22
    readonly property real inner: root.preferredExpandedWidth - 2 * root.margin
    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    readonly property real keysY: root.margin + portrait.size + 16
    readonly property real preferredExpandedHeight: root.keysY + 52 + 8 + (root.more ? 52 + 8 : 0) + 52 + root.margin
    implicitHeight: root.preferredExpandedHeight

    DevicePortrait {
        id: portrait
        x: root.margin
        y: root.margin
        size: 88
        source: BluetoothDeviceImages.sourceForPhone(KdeConnectService.activeDeviceDisplayName)
        symbol: "smartphone"
        Accessible.role: Accessible.Button
        Accessible.name: Translation.tr("Go to the phone's window")
        TapHandler {
            enabled: PhoneScrcpyService.mirrorRunning
            cursorShape: Qt.PointingHandCursor
            onTapped: {
                portrait.nudge();
                PhoneScrcpyService.focusMirror();
            }
        }
        StyledToolTip {
            text: Translation.tr("Go to the phone's window")
            extraVisibleCondition: PhoneScrcpyService.mirrorRunning
        }
    }
    Column {
        anchors.verticalCenter: portrait.verticalCenter
        x: portrait.x + portrait.size + 18
        width: root.margin + root.inner - x
        spacing: clock.visible ? -2 : 2
        CardTitle {
            width: parent.width
            text: root.recording ? Translation.tr("Recording") : root.deviceName
            color: root.recording ? Appearance.m3colors.m3error : Appearance.colors.colSubtext
        }
        RecordTimerText {
            id: clock
            visible: root.elapsedMs > 0
            value: PhoneScrcpyService._fmtDuration(root.elapsedMs)
            pixelSize: 40
            axes: ({ "wght": 760, "wdth": 108, "ROND": 100 })
            roll: 0.24
            colText: Appearance.colors.colOnLayer0
            animate: !Appearance.reducedMotion
        }
        StyledText {
            visible: !clock.visible
            text: root.flex ? Translation.tr("Flex Display") : Translation.tr("Mirroring")
            font.pixelSize: Appearance.font.pixelSize.large
            color: Appearance.colors.colOnLayer0
        }
    }

    component Key: NeuralButton {
        id: key
        property string hint: ""
        property int count: 3
        width: (root.inner - (key.count - 1) * 8) / key.count
        height: 52
        minimumWidth: 0
        horizontalPadding: 0
        iconSize: 24
        buttonRadius: height / 2
        Accessible.name: key.hint
        StyledToolTip {
            text: key.hint
        }
    }

    NeuralGroup {
        id: keys
        x: root.margin
        y: root.keysY
        width: root.inner
        height: root.preferredExpandedHeight - root.margin - y

        Row {
            spacing: 8
            Key {
                materialIcon: "arrow_back_ios_new"
                hint: Translation.tr("Back")
                onClicked: PhoneMirrorService.goBack()
            }
            Key {
                materialIcon: "circle"
                hint: Translation.tr("Home")
                onClicked: PhoneMirrorService.goHome()
            }
            Key {
                materialIcon: "square"
                hint: Translation.tr("Recents")
                onClicked: PhoneMirrorService.goRecents()
            }
        }
        Row {
            id: extras
            y: 60
            spacing: 8
            opacity: root.more ? 1 : 0
            visible: opacity > 0
            enabled: root.more
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(extras)
            }
            Key {
                count: 5
                materialIcon: "volume_down"
                hint: Translation.tr("Volume down")
                onClicked: PhoneMirrorService.volumeDown()
            }
            Key {
                count: 5
                materialIcon: "volume_up"
                hint: Translation.tr("Volume up")
                onClicked: PhoneMirrorService.volumeUp()
            }
            Key {
                count: 5
                materialIcon: "notifications"
                hint: Translation.tr("Notifications")
                onClicked: PhoneMirrorService.openNotifications()
            }
            Key {
                count: 5
                materialIcon: "power_settings_new"
                hint: Translation.tr("Power")
                onClicked: PhoneMirrorService.togglePower()
            }
            IconAction {
                width: (root.inner - 32) / 5
                materialIcon: "aspect_ratio"
                hint: Translation.tr("Flex Display")
                on: root.flex
                onClicked: {
                    Config.options.phone.scrcpy.appMode.flexDisplay = !root.flex;
                    if (PhoneScrcpyService.mirrorRunning)
                        PhoneScrcpyService.restartMirror();
                    else if (!PhoneScrcpyService.embedRunning)
                        PhoneScrcpyService.launchMirror();
                }
            }
        }

        Row {
            id: tools
            y: keys.height - 52
            spacing: 8
            IconAction {
                materialIcon: root.more ? "keyboard_arrow_up" : "more_horiz"
                hint: root.more ? Translation.tr("Less") : Translation.tr("More controls")
                on: root.more
                onClicked: root.more = !root.more
            }
            IconAction {
                materialIcon: root.recording ? "stop" : "radio_button_checked"
                hint: root.recording ? Translation.tr("Stop recording") : Translation.tr("Record the phone screen")
                on: root.recording
                onClicked: PhoneScrcpyService.toggleRecording()
            }
            NeuralButton {
                width: root.inner - 2 * 60
                height: 52
                minimumWidth: 0
                tone: NeuralButton.Tone.Danger
                materialIcon: "stop_screen_share"
                iconSize: 22
                mainText: Translation.tr("Stop")
                textSize: Appearance.font.pixelSize.large
                onClicked: PhoneScrcpyService.stopMirroring()
            }
        }
    }
}
