import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.iitools.components
import qs.monitor
import qs.monitor.components

/// What was copied on the phone, newest first; a tap copies it on this PC.
Item {
    id: root
    property int columns: 2
    property int rows: 2
    readonly property bool strip: root.rows === 1
    readonly property var items: PhoneLink.clip.items.slice(0, root.rows >= 3 ? 3 : 1)
    property bool pulling: false
    Follow { topics: ["clip"] }

    RoundButton {
        id: pull
        size: 36
        x: root.width - width - (root.strip ? 14 : 16)
        y: root.strip ? (root.height - height) / 2 : 14
        z: 1
        base: MonitorStyle.alpha(MonitorStyle.tx, 0.12)
        ink: MonitorStyle.tx
        icon: "sync"
        spinning: root.pulling
        text: Translation.tr("Get what is copied on the phone")
        onClicked: {
            root.pulling = true;
            rest.restart();
            PhoneLink.ask("clip.pull");
        }
        Timer { id: rest; interval: 1200; onTriggered: root.pulling = false }
    }
    CardTitle { id: title; visible: !root.strip; x: 16; y: 14; width: pull.x - x - 4; text: Translation.tr("Copied on the phone") }
    CardNote {
        visible: root.items.length === 0
        anchors { fill: parent; topMargin: root.strip ? 0 : 48; margins: 12; rightMargin: root.strip ? 56 : 12 }
        icon: "content_paste"
        text: PhoneLink.clip.enabled ? Translation.tr("What you copy on the phone shows here.") : Translation.tr("The clipboard is off in Settings → Modules.")
    }
    Column {
        id: list
        x: root.strip ? 12 : 16
        y: root.strip ? 12 : title.y + title.height + 10
        width: (root.strip ? pull.x - 10 : root.width - 16) - x
        readonly property real room: root.height - y - (root.strip ? 12 : 16)
        spacing: 4
        Repeater {
            model: root.items
            DynCard {
                id: row
                required property var modelData
                required property int index
                readonly property int last: root.items.length - 1
                readonly property bool picture: row.modelData.kind === "image" && row.modelData.path !== ""
                width: list.width
                height: (list.room - 4 * last) / (last + 1)
                radii: [index === 0 ? 23 : 8, index === 0 ? 23 : 8, index === last ? 23 : 8, index === last ? 23 : 8]
                clickable: true
                base: MonitorStyle.l2
                label: Translation.tr("Copy on this PC")
                onClicked: {
                    if (row.picture) {
                        PhoneLink.ask("clip.copyFile", row.modelData.path);
                        ToolsStore.say(Translation.tr("Copied on this PC"), true);
                    } else {
                        ToolsStore.copy(row.modelData.text, Translation.tr("Copied on this PC"));
                    }
                }
                ShapedImage {
                    id: thumb
                    visible: row.picture
                    x: 14
                    anchors.verticalCenter: parent.verticalCenter
                    width: row.picture ? 44 : 0
                    height: 44
                    radii: 14
                    source: row.picture ? row.modelData.path : ""
                }
                Column {
                    anchors { left: thumb.right; leftMargin: row.picture ? 12 : 0; right: glyph.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                    MText {
                        width: parent.width
                        text: row.picture ? row.modelData.text || Translation.tr("Image") : row.modelData.text.trim()
                        leading: 20
                        wrapMode: Text.Wrap
                        maximumLineCount: row.height >= 72 ? 2 : 1
                        tabular: false
                        axes: MonitorStyle.axesStrong
                    }
                    MText { width: parent.width; text: ToolsFormat.ago(row.modelData.at); size: 13; leading: 18; tabular: false; color: MonitorStyle.sub }
                }
                MaterialSymbol { id: glyph; anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter } text: "content_copy"; iconSize: 20; color: MonitorStyle.p }
            }
        }
    }
}
