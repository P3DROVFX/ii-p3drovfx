pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.monitor
import "../MonitorShapes.js" as Shapes

/// Power profile selector for the battery page.
Item {
    id: root
    property var part: null

    readonly property var profiles: MonitorStore.profiles
    readonly property string currentId: MonitorStore.profile
    readonly property int selectedIndex: {
        for (let i = 0; i < root.profiles.length; i++)
            if (root.profiles[i].id === root.currentId)
                return i;
        return -1;
    }

    implicitWidth: MonitorStyle.aside
    implicitHeight: 292

    Column {
        anchors.fill: parent
        spacing: 3

        Repeater {
            model: root.profiles.length

            DynCard {
                id: card
                required property int index
                readonly property var prof: root.profiles[index] ?? ({ id: "", name: "", icon: "", seconds: null })
                readonly property bool on: prof.id === root.currentId
                readonly property bool hasTime: prof.seconds !== null && prof.seconds !== undefined && isFinite(prof.seconds)
                readonly property real totalWeight: root.selectedIndex >= 0 ? (root.profiles.length + 0.25) : Math.max(1, root.profiles.length)
                readonly property real availH: 292 - Math.max(0, root.profiles.length - 1) * 3

                width: parent.width
                height: availH * (card.on ? 1.25 : 1) / totalWeight
                base: card.on ? MonitorStyle.p : MonitorStyle.l1
                radii: Shapes.columnRadii(index, root.profiles.length, root.selectedIndex, 94, 28)
                clickable: true
                tinted: !card.on
                label: card.prof.name
                onClicked: MonitorStore.setProfile(card.prof.id)

                Behavior on height {
                    enabled: !MonitorStyle.still
                    NumberAnimation { duration: 450; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 18
                    anchors.rightMargin: 20
                    spacing: 14

                    ShapeBadge {
                        Layout.fillWidth: false
                        Layout.fillHeight: false
                        size: 58
                        iconSize: 26
                        shape: card.on ? MonitorStyle.shapes.cookie9 : MonitorStyle.shapes.circle
                        icon: card.prof.icon ?? ""
                        color: card.on ? MonitorStyle.onp : MonitorStyle.sc
                        iconColor: card.on ? MonitorStyle.p : MonitorStyle.onsc
                        filled: true
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: false
                        spacing: 5

                        MText {
                            Layout.fillWidth: true
                            text: card.prof.name ?? ""
                            size: 21
                            leading: 23.1
                            axes: MonitorStyle.axesWide
                            font.letterSpacing: 21 * -0.03
                            color: card.on ? MonitorStyle.onp : MonitorStyle.tx
                        }

                        MText {
                            visible: card.hasTime
                            Layout.fillWidth: true
                            text: card.hasTime ? Translation.tr("Lasts %1").arg(MonitorFormat.duration(card.prof.seconds)) : ""
                            size: 14
                            leading: 18
                            axes: MonitorStyle.axesStrong
                            color: card.on ? MonitorStyle.onp : MonitorStyle.tx
                        }
                    }
                }
            }
        }
    }
}
