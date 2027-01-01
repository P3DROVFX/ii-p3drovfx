import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/**
 * The phone itself: whose it is, how it is doing, and what is asked of it most. The one neural
 * surface of Home. `form` says how the room is dealt:
 *   tall   beside the cards, as high as the window: the phone runs from the top to the actions
 *   side   beside the cards on a smaller window: the name takes the whole width
 *   band   over the cards: the phone stands at the right of name and buttons
 *   stack  a phone-wide window
 */
NeuralCard {
    id: root
    property string form: "tall"
    property real pageWidth: 1400
    /// Room the floating bar takes from the bottom.
    property bool underBar: false
    readonly property var phone: ToolsStore.phone

    readonly property bool big: root.pageWidth >= 1700
    readonly property bool tight: root.form === "tall" && root.pageWidth < 1421
    readonly property int pad: root.form === "tall" && !root.tight ? 24 : 20
    readonly property int rows: root.form === "tall" || root.form === "band" ? 1 : 2
    readonly property real blockBottom: root.height - (root.underBar ? 98 : root.pad)
    // On a wide window the buttons go last, in the corner the bar leaves free.
    readonly property bool buttonsLast: root.form === "tall" && !root.underBar
    readonly property real nameSize: root.big ? 56 : root.form !== "tall" ? 40 : root.tight ? 36 : 42

    radius: MonitorStyle.radiusCard
    busy: ToolsStore.mirrorState === "busy" || ToolsStore.absence === "starting"

    function can(plugin: string): bool {
        return (root.phone?.can ?? []).includes(`kdeconnect_${plugin}`);
    }
    readonly property var quick: [
        { icon: PhoneLink.device.ringing ? "notifications_off" : "phone_in_talk", label: PhoneLink.device.ringing ? Translation.tr("Stop ringing") : Translation.tr("Ring it"), tip: Translation.tr("Make the phone ring"), on: PhoneLink.device.ringing, ok: root.can("findmyphone"), run: () => PhoneLink.ask("device.ring") },
        { icon: "notifications_active", label: Translation.tr("Ping"), tip: Translation.tr("Send a ping"), ok: root.can("ping"), run: () => PhoneLink.ask("device.ping") },
        { icon: "content_paste", label: Translation.tr("Send copy"), tip: Translation.tr("Send what is copied on this PC to the phone"), ok: root.can("clipboard"), run: () => PhoneLink.ask("device.sendClipboard") },
        { icon: "upload_file", label: Translation.tr("Send file"), tip: Translation.tr("Choose a file, or drop one on this window"), ok: root.can("share"), run: () => PhoneLink.ask("device.pickFile") },
        { icon: "link", label: Translation.tr("Link or text"), tip: Translation.tr("Share what is copied as a link or text"), ok: root.can("share"), run: () => PhoneLink.ask("device.shareClipboard") },
        { icon: "folder_shared", label: Translation.tr("Files"), tip: Translation.tr("Browse the phone's files"), ok: root.can("sftp"), run: () => PhoneLink.ask("device.files") }
    ]

    // ── Who ──
    Flow {
        id: pills
        x: root.pad
        y: root.pad
        width: root.form === "side" || root.form === "stack" ? root.width - 2 * root.pad : words.width
        spacing: 6
        NeuralPill {
            accented: true
            icon: ToolsStore.route.icon
            label: ToolsStore.linkLabel
        }
        NeuralPill {
            visible: (root.phone?.network ?? "") !== ""
            icon: ["signal_cellular_0_bar", "signal_cellular_1_bar", "signal_cellular_2_bar", "signal_cellular_3_bar", "signal_cellular_4_bar"][Math.max(0, Math.min(4, root.phone?.signal ?? 0))]
            label: root.phone?.network ?? ""
        }
    }
    Column {
        id: words
        x: root.pad
        anchors.top: pills.bottom
        anchors.topMargin: root.form === "side" ? 12 : 18
        width: (root.form === "side" || root.form === "stack" ? root.width - root.pad : phoneBox.x - 12) - root.pad
        spacing: 8
        MText {
            width: parent.width
            text: ToolsStore.phoneName
            size: root.nameSize
            leading: Math.round(root.nameSize * 1.0)
            wrapMode: Text.Wrap
            maximumLineCount: 3
            axes: MonitorStyle.axesWide
        }
        DynCard {
            x: -10
            width: Math.min(more.implicitWidth + 20, parent.width + 10)
            height: 34
            radii: 14
            clickable: true
            base: "transparent"
            color: hovered ? MonitorStyle.alpha(MonitorStyle.tx, 0.12) : "transparent"
            label: Translation.tr("Memory, storage, temperature and battery")
            onClicked: ToolsStore.toggleSheet("stats")
            Row {
                id: more
                x: 10
                anchors.verticalCenter: parent.verticalCenter
                spacing: 6
                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "monitoring"; iconSize: 19; color: MonitorStyle.tx }
                MText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: PhoneLink.perf.sample?.uptime ? Translation.tr("Up for %1").arg(ToolsFormat.uptime(PhoneLink.perf.sample.uptime)) : Translation.tr("Performance")
                    size: 13
                    tabular: false
                }
                MaterialSymbol { anchors.verticalCenter: parent.verticalCenter; text: "chevron_right"; iconSize: 19; color: MonitorStyle.tx }
            }
        }
    }

    // ── How it is doing ──
    Column {
        x: root.pad
        y: (root.form === "band" ? buttons.y - 14 : phoneBox.y + phoneBox.height) - height
        spacing: 6
        Row {
            visible: (root.phone?.charge ?? -1) >= 0
            spacing: 2
            MText {
                id: digits
                text: root.phone?.charge ?? ""
                size: root.big ? 176 : root.tight ? 100 : root.form === "band" ? 88 : root.form === "side" ? 104 : 132
                leading: size * 0.9
                axes: MonitorStyle.axesDigits
            }
            MText {
                anchors.top: parent.top
                anchors.topMargin: digits.size * 0.06
                text: "%"
                size: digits.size / 3
                leading: size
                axes: MonitorStyle.axesDigits
            }
        }
        NeuralPill {
            visible: (root.phone?.charge ?? -1) >= 0
            icon: root.phone?.charging ? "bolt" : "battery_android_full"
            label: root.phone?.charging ? Translation.tr("Charging") : Translation.tr("On battery")
            tip: PhoneLink.device.adb ? Translation.tr("ADB ready on %1").arg(PhoneLink.device.adb) : Translation.tr("Check ADB now")
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            TapHandler { onTapped: PhoneLink.ask("device.probe") }
        }
        Flow {
            width: Math.max(120, phoneBox.x - 12 - root.pad)
            spacing: 6
            Repeater {
                model: (root.phone?.peripherals ?? []).filter(p => p.level >= 0).slice(0, 3)
                NeuralPill {
                    required property var modelData
                    icon: modelData.icon
                    tip: `${modelData.name} · ${modelData.level}%`
                    label: root.underBar ? `${modelData.level}%` : tip
                    width: Math.min(implicitWidth, parent.width)
                }
            }
        }
    }

    // ── The phone ──
    Item {
        id: phoneBox
        readonly property real from: root.form === "side" || root.form === "stack" ? words.y + words.height + 14 : root.pad
        readonly property real to: root.form === "band" ? actions.y - 14 : Math.min(actions.y, buttons.y) - 14
        readonly property real maxPhoneWidth: root.form === "band" ? root.width * 0.36
            : root.form === "side" || root.form === "stack" ? root.width * 0.44
            : Math.min(230, root.width * 0.44)
        y: from
        height: Math.max(80, to - from)
        width: Math.min(maxPhoneWidth, phone.implicitWidth)
        x: root.width - width - root.pad - (root.form === "band" ? root.width * 0.04 : 0)
        PhoneMockup {
            id: phone
            anchors.verticalCenter: parent.verticalCenter
            anchors.right: parent.right
            height: Math.min(parent.height, root.big ? 560 : 440)
            maxWidth: parent.maxPhoneWidth
            width: Math.min(parent.maxPhoneWidth, implicitWidth)
            mockupOnly: true
            picture: root.phone?.picture ?? ""
            device: ToolsStore.phoneKey
            locked: ToolsStore.mirrorState !== "live"
            LockScreen {
                anchors.fill: parent
                visible: phone.locked
                unit: phone.unit
            }
            Grid { // awake while mirrored: its home screen
                visible: !phone.locked
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 6 * phone.unit
                columns: 4
                columnSpacing: 3 * phone.unit
                rowSpacing: 3.4 * phone.unit
                Repeater {
                    model: phone.locked ? [] : PhoneLink.apps.list.slice(0, 8)
                    AppIcon {
                        required property var modelData
                        source: modelData.icon
                        size: 7.6 * phone.unit
                    }
                }
            }
        }
    }

    // ── What is asked of it ──
    Row {
        id: buttons
        x: root.pad
        y: root.blockBottom - height - (root.buttonsLast ? 0 : actions.height + 14)
        width: root.form === "band" ? Math.min(360, phoneBox.x - 12 - root.pad)
            : root.buttonsLast ? Math.min(root.width - 2 * root.pad, root.pageWidth / 2 - 458) : root.width - 2 * root.pad
        height: 50
        spacing: 8
        NeuralButton {
            tone: NeuralButton.Tone.Primary
            minimumWidth: 0
            width: parent.width - 8 - write.width
            horizontalPadding: 16
            textWidth: root.form === "side" || (root.buttonsLast && root.pageWidth < 1640) ? 110 : 125
            mainText: ToolsStore.mirrorState === "live" ? Translation.tr("See the screen") : Translation.tr("Mirror screen")
            onClicked: ToolsStore.mirrorState === "live" ? ToolsStore.go("screen") : ToolsStore.startMirror()
        }
        NeuralButton {
            id: write
            lightIndex: 3
            horizontalPadding: 16
            materialIcon: "keyboard"
            mainText: Translation.tr("Write")
            onClicked: ToolsStore.toggleSheet("keyboard")
        }
    }
    Grid {
        id: actions
        x: root.pad
        y: root.blockBottom - height - (root.buttonsLast ? buttons.height + 14 : 0)
        width: root.width - 2 * root.pad
        columns: root.quick.length / root.rows
        spacing: 3
        Repeater {
            model: root.quick.length
            DynCard {
                id: act
                required property int index
                readonly property var spec: root.quick[act.index]
                readonly property int row: Math.floor(act.index / actions.columns)
                readonly property int column: act.index % actions.columns
                readonly property color ink: act.spec.on ? MonitorStyle.onp : MonitorStyle.onsc
                function round(r: int, c: int): int {
                    return act.row === r && act.column === c ? 23 : 6;
                }
                width: (actions.width - 3 * (actions.columns - 1)) / actions.columns
                height: root.big ? 78 : root.rows === 2 ? 58 : 70
                radii: [round(0, 0), round(0, actions.columns - 1), round(root.rows - 1, actions.columns - 1), round(root.rows - 1, 0)]
                base: act.spec.on ? MonitorStyle.p : MonitorStyle.alpha(MonitorStyle.sc, hovered ? 1 : 0.84)
                clickable: act.spec.ok
                opacity: act.spec.ok ? 1 : 0.4
                label: act.spec.label
                onClicked: act.spec.run()
                Item {
                    anchors.fill: parent
                    anchors.leftMargin: 4
                    anchors.rightMargin: 4
                    MaterialSymbol {
                        id: actIcon
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: root.rows === 2 ? 7 : 10
                        text: act.spec.icon
                        iconSize: 21
                        fill: act.spec.on ? 1 : 0
                        color: act.ink
                    }
                    MText {
                        anchors {
                            top: actIcon.bottom
                            topMargin: 2
                            bottom: parent.bottom
                            bottomMargin: 4
                            left: parent.left
                            right: parent.right
                        }
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: act.spec.label
                        size: root.tight ? 11.5 : 12
                        leading: 13
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        axes: MonitorStyle.axesStrong
                        color: act.ink
                    }
                }
                Tip {
                    text: act.spec.tip
                    shown: act.hovered
                }
            }
        }
    }
}
