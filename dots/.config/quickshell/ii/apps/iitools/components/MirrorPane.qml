import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// What the mirror is doing, its switches and the shortcuts around it.
Pane {
    id: root
    readonly property var mirror: PhoneLink.mirror
    readonly property bool live: ToolsStore.mirrorState === "live"
    readonly property bool inside: root.mirror.embed === "live"
    readonly property string where: PhoneLink.device.adb || "USB"

    Row {
        width: parent.width
        spacing: 12
        ShapeIcon {
            text: "smart_display"
            shape: root.live ? MaterialShape.Shape.Cookie12Sided : ToolsStore.mirrorState === "busy" ? MaterialShape.Shape.Sunny : root.mirror.error ? MaterialShape.Shape.Cookie6Sided : MaterialShape.Shape.Cookie9Sided
            tone: root.live ? "primary" : "secondary"
        }
        Column {
            width: parent.width - 56 - (tag.visible ? tag.width + 12 : 0)
            MText { width: parent.width; text: Translation.tr("Mirror"); size: 18; leading: 24; axes: MonitorStyle.axesStrong }
            Elapsed {
                width: parent.width
                since: root.live ? root.mirror.since : 0
                write: clock => !root.mirror.available ? Translation.tr("scrcpy is not installed") : root.live ? Translation.tr("On for %1").arg(clock) : ToolsStore.mirrorState === "busy" ? Translation.tr("Connecting…")
                    : root.mirror.error ? Translation.tr("Disconnected") : PhoneLink.device.adb ? Translation.tr("ADB ready") : Translation.tr("ADB not found yet")
                size: 13
                leading: 18
                tabular: false
                color: MonitorStyle.sub
            }
        }
        Rectangle {
            id: tag
            visible: root.live
            anchors.verticalCenter: parent.verticalCenter
            width: tagText.implicitWidth + 20
            height: 28
            radius: 14
            color: MonitorStyle.tc
            MText { id: tagText; anchors.centerIn: parent; text: Translation.tr("Live"); size: 13; axes: MonitorStyle.axesStrong; color: MonitorStyle.ontc }
        }
    }
    Rectangle {
        visible: root.live
        width: parent.width
        height: detail.implicitHeight + 20
        radius: 17
        color: MonitorStyle.l2
        MText {
            id: detail
            x: 14
            y: 10
            width: parent.width - 28
            text: [root.inside ? Translation.tr("Inside the app") : Translation.tr("In a window"), root.where, ToolsOptions.on("phone.scrcpy.noAudio") ? Translation.tr("no audio") : Translation.tr("with audio"), root.mirror.width > 0 ? `${root.mirror.width} × ${root.mirror.height}` : ""].filter(Boolean).join(" · ")
            size: 13
            leading: 18
            wrapMode: Text.Wrap
            tabular: false
        }
    }
    TextButton {
        visible: ToolsStore.mirrorState !== "idle"
        width: parent.width
        tone: "danger"
        icon: "stop"
        text: root.inside ? Translation.tr("Stop the mirror") : Translation.tr("Close scrcpy")
        onClicked: ToolsStore.stopMirror()
    }
    Column {
        visible: root.live
        width: parent.width
        spacing: 8
        Section { text: Translation.tr("Phone controls") }
        Grid {
            width: parent.width
            columns: 4
            spacing: 6
            Repeater {
                model: [
                    ["arrow_back", Translation.tr("Back"), "back"],
                    ["circle", Translation.tr("Home"), "home"],
                    ["crop_square", Translation.tr("Recents"), "recents"],
                    ["power_settings_new", Translation.tr("Power"), "power"],
                    ["volume_down", Translation.tr("Volume down"), "down"],
                    ["volume_up", Translation.tr("Volume up"), "up"],
                    ["notifications", Translation.tr("Notifications"), "shade"],
                    ["open_in_new", Translation.tr("Open in a window"), ""]
                ]
                DynCard {
                    id: ctrl
                    required property var modelData
                    required property int index
                    width: (parent.width - 18) / 4
                    height: 44
                    radii: ctrl.hovered ? 22 : 14
                    base: MonitorStyle.l2
                    clickable: true
                    label: ctrl.modelData[1]
                    onClicked: ctrl.modelData[2] ? PhoneLink.ask("mirror.key", ctrl.modelData[2]) : ToolsStore.openMirrorWindow()
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: ctrl.modelData[0]
                        iconSize: 20
                        color: MonitorStyle.tx
                    }
                    Tip { text: ctrl.label; shown: ctrl.hovered }
                }
            }
        }
    }
    Grid {
        id: switches
        columns: 2
        spacing: 8
        component Flip: ToggleTile {
            property string path: ""
            property bool turned: false // shows the opposite
            width: (root.width - 48) / 2
            checked: ToolsOptions.on(path) !== turned
            onClicked: PhoneLink.setOption(path, !ToolsOptions.on(path))
        }
        ToggleTile {
            width: (root.width - 48) / 2
            icon: "picture_in_picture"
            text: Translation.tr("In the app")
            tip: Translation.tr("Mirror inside the app")
            checked: ToolsStore.settings.embed
            onClicked: ToolsStore.settings.embed = !ToolsStore.settings.embed
        }
        Flip { icon: "mobile_off"; text: Translation.tr("Screen off"); path: "phone.scrcpy.turnScreenOff" }
        Flip { icon: "coffee"; text: Translation.tr("Stay awake"); path: "phone.scrcpy.stayAwake" }
        Flip { icon: "volume_up"; text: Translation.tr("Audio"); path: "phone.scrcpy.noAudio"; turned: true }
        Flip { icon: "wifi"; text: Translation.tr("Wireless"); path: "phone.scrcpy.useWireless" }
        Flip { icon: "content_paste"; text: Translation.tr("Copy and paste"); path: "phone.scrcpy.clipboardSync" }
    }
    MText {
        visible: ToolsStore.mirrorState !== "idle"
        width: parent.width
        text: Translation.tr("Changes apply the next time the mirror starts.")
        size: 13
        leading: 18
        wrapMode: Text.Wrap
        color: MonitorStyle.sub
    }
    Section { text: Translation.tr("Shortcuts") }
    Column {
        width: parent.width
        spacing: 3
        Repeater {
            model: [
                root.live && !root.inside ? { icon: "center_focus_strong", name: Translation.tr("Focus the window"), run: () => PhoneLink.ask("mirror.focus") } : { icon: "open_in_new", name: Translation.tr("Open in a window"), run: () => ToolsStore.openMirrorWindow() },
                { icon: "keyboard", name: Translation.tr("Type on the phone"), run: () => ToolsStore.toggleSheet("keyboard") },
                { icon: "screenshot_monitor", name: Translation.tr("Screenshot"), run: () => PhoneLink.ask("device.screenshot") },
                { icon: root.mirror.recording ? "stop_circle" : "radio_button_checked", name: root.mirror.recording ? Translation.tr("Stop recording") : Translation.tr("Record the screen"), hot: root.mirror.recording, run: () => PhoneLink.ask("mirror.record") },
                { icon: "power_settings_new", name: Translation.tr("Turn the screen on or off"), run: () => PhoneLink.ask("device.power") },
                { icon: "wifi_tethering", name: Translation.tr("Connect ADB wirelessly"), run: () => PhoneLink.ask("device.connectWireless") }
            ]
            DynCard {
                id: row
                required property var modelData
                required property int index
                width: root.width - 40
                height: 50
                radii: [index === 0 ? 23 : 6, index === 0 ? 23 : 6, index === 5 ? 23 : 6, index === 5 ? 23 : 6]
                base: MonitorStyle.l2
                clickable: true
                label: row.modelData.name
                onClicked: row.modelData.run()
                MaterialSymbol { x: 16; anchors.verticalCenter: parent.verticalCenter; text: row.modelData.icon; iconSize: 20; color: row.modelData.hot ? MonitorStyle.er : MonitorStyle.tx }
                MText { x: 48; width: parent.width - 60; anchors.verticalCenter: parent.verticalCenter; text: row.modelData.name; size: 14.5; axes: MonitorStyle.axesStrong }
            }
        }
    }
    TextButton {
        width: parent.width
        tone: "dashed"
        icon: "tune"
        text: Translation.tr("Every option")
        onClicked: ToolsStore.toggleSheet("mirror")
    }
}
