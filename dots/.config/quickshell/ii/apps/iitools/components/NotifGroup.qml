import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// What one app has to say: the newest line closed, every one of them (with actions and reply) open.
Rectangle {
    id: root
    required property var group
    property bool open: false
    readonly property var first: root.group.items[0]
    signal toggled

    implicitHeight: column.height + 20
    radius: 20
    color: MonitorStyle.l2
    clip: true
    Behavior on implicitHeight { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.spatial; easing.type: Easing.OutCubic } }

    Column {
        id: column
        x: 12
        y: 10
        width: parent.width - 20
        spacing: 10
        Item {
            width: parent.width
            height: Math.max(42, lines.height)
            HoverHandler { cursorShape: Qt.PointingHandCursor }
            TapHandler { gesturePolicy: TapHandler.ReleaseWithinBounds; onTapped: root.toggled() }
            AppIcon {
                id: icon
                anchors.verticalCenter: parent.verticalCenter
                source: root.group.icon
                size: 42
                cut: false
            }
            Column {
                id: lines
                anchors { left: icon.right; leftMargin: 12; right: buttons.left; rightMargin: 4; verticalCenter: parent.verticalCenter }
                MText { width: parent.width; visible: !root.open; text: [root.group.app, ToolsFormat.ago(root.first.time)].filter(Boolean).join(" · "); size: 13; leading: 18; tabular: false; color: MonitorStyle.sub }
                MText { width: parent.width; text: root.open ? root.group.app : root.first.title || root.group.app; size: root.open ? 17 : 16; leading: 22; tabular: false; axes: MonitorStyle.axesStrong }
                MText { width: parent.width; visible: !root.open && text !== ""; text: root.first.body.replace(/\n/g, " "); size: 13; leading: 18; tabular: false }
            }
            Row {
                id: buttons
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                NeuralPill {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: root.group.items.length > 1
                    label: root.group.items.length
                }
                RoundButton { size: 36; quiet: true; icon: root.open ? "keyboard_arrow_up" : "keyboard_arrow_down"; text: root.open ? Translation.tr("Collapse %1").arg(root.group.app) : Translation.tr("Expand %1").arg(root.group.app); onClicked: root.toggled() }
                RoundButton {
                    visible: root.group.items.some(n => n.dismissable !== false)
                    size: 36
                    quiet: true
                    icon: "close"
                    text: Translation.tr("Dismiss notifications from %1").arg(root.group.app)
                    onClicked: {
                        for (const n of root.group.items)
                            if (n.dismissable !== false)
                                PhoneLink.ask("notifs.dismiss", n.id);
                    }
                }
            }
        }
        Column {
            visible: root.open
            opacity: root.open ? 1 : 0
            Behavior on opacity { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.fast; easing.type: Easing.OutCubic } }
            width: parent.width - 4
            spacing: 3
            Repeater {
                model: root.open ? root.group.items : []
                Rectangle {
                    id: item
                    required property var modelData
                    required property int index
                    readonly property bool last: item.index === root.group.items.length - 1
                    width: parent.width
                    height: body.height + 24
                    color: MonitorStyle.hi
                    radius: 6
                    topLeftRadius: item.index === 0 ? 17 : 6
                    topRightRadius: topLeftRadius
                    bottomLeftRadius: item.last ? 17 : 6
                    bottomRightRadius: bottomLeftRadius
                    Column {
                        id: body
                        x: 14
                        y: 12
                        width: parent.width - 28
                        spacing: 8
                        ShapedImage {
                            visible: item.modelData.image !== ""
                            source: item.modelData.image
                            width: parent.width
                            height: width * 7 / 16
                            radii: 17
                        }
                        Item {
                            width: parent.width
                            height: 22
                            ShapedImage {
                                id: face
                                visible: item.modelData.avatar !== ""
                                source: item.modelData.avatar
                                width: visible ? 22 : 0
                                height: 22
                                radii: 11
                            }
                            MText { anchors { left: face.right; leftMargin: face.visible ? 8 : 0; right: when.left; rightMargin: 8 } text: item.modelData.title; leading: 22; tabular: false; axes: MonitorStyle.axesStrong }
                            MText { id: when; anchors.right: parent.right; text: ToolsFormat.ago(item.modelData.time); size: 13; leading: 22; tabular: false; color: MonitorStyle.sub }
                        }
                        MText { width: parent.width; visible: text !== ""; text: item.modelData.body; size: 14.5; leading: 20; tabular: false; wrapMode: Text.Wrap; maximumLineCount: 12 }
                        Flow {
                            width: parent.width
                            spacing: 6
                            Repeater {
                                model: item.modelData.actions
                                TextButton {
                                    required property var modelData
                                    small: true
                                    text: modelData.label ?? modelData.title ?? String(modelData)
                                    onClicked: PhoneLink.ask("notifs.act", item.modelData.id, modelData.key ?? modelData.id ?? text)
                                }
                            }
                            TextButton { small: true; tone: "ghost"; icon: "content_copy"; text: Translation.tr("Copy"); onClicked: ToolsStore.copy([item.modelData.title, item.modelData.body].filter(Boolean).join("\n"), Translation.tr("Notification copied")) }
                            TextButton { small: true; tone: "ghost"; icon: "open_in_new"; text: Translation.tr("Open on phone"); onClicked: PhoneLink.ask("notifs.open", item.modelData.id) }
                            TextButton { visible: item.modelData.dismissable !== false; small: true; tone: "ghost"; icon: "close"; text: Translation.tr("Dismiss"); onClicked: PhoneLink.ask("notifs.dismiss", item.modelData.id) }
                        }
                        SearchField {
                            id: reply
                            visible: item.modelData.reply !== ""
                            width: parent.width
                            icon: ""
                            base: MonitorStyle.hst
                            placeholder: item.modelData.reply || Translation.tr("Reply")
                            function send(): void {
                                if (reply.text.trim() === "")
                                    return;
                                PhoneLink.ask("notifs.reply", item.modelData.id, reply.text.trim());
                                reply.text = "";
                            }
                            onAccepted: reply.send()
                            RoundButton {
                                anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                                size: 36
                                icon: "send"
                                base: MonitorStyle.p
                                ink: MonitorStyle.onp
                                enabled: reply.text.trim() !== ""
                                text: Translation.tr("Send reply")
                                onClicked: reply.send()
                            }
                        }
                    }
                }
            }
        }
    }
}
