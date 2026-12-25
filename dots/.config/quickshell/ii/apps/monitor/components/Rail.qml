import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.monitor
import "../MonitorShapes.js" as Shapes

/// Navigation rail with three dynamic-radius groups and Settings pinned at the bottom.
Rectangle {
    id: root
    readonly property bool expanded: MonitorStore.railOpen
    readonly property var groups: MonitorStore.rail

    width: root.expanded ? MonitorStyle.railOpen : MonitorStyle.railClosed
    radius: MonitorStyle.radiusCard
    color: MonitorStyle.l1
    clip: true

    Behavior on width {
        enabled: !MonitorStyle.still
        NumberAnimation {
            duration: MonitorStyle.spatial
            easing.type: Easing.InOutCubic
        }
    }

    Flickable {
        id: railFlick
        anchors.fill: parent
        anchors.margins: 12
        contentWidth: width
        contentHeight: Math.max(height, railCol.implicitHeight)
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: railCol
            width: railFlick.width
            height: Math.max(railFlick.height, implicitHeight)
            spacing: 14

            Repeater {
                model: root.groups.length
                ColumnLayout {
                    id: groupCol
                    required property int index
                    readonly property var items: root.groups[index] ?? []
                    readonly property int activeIndex: groupCol.items.findIndex(x => x.id === MonitorStore.page)
                    Layout.fillWidth: true
                    Layout.fillHeight: false
                    spacing: MonitorStyle.tight

                    Repeater {
                        model: groupCol.items.length
                        DynCard {
                            id: navBtn
                            required property int index
                            readonly property var entry: groupCol.items[index] ?? ({ id: "", label: "", icon: "", value: "" })
                            readonly property bool on: navBtn.index === groupCol.activeIndex
                            Layout.fillWidth: true
                            Layout.fillHeight: false
                            Layout.preferredHeight: MonitorStyle.railItem
                            radii: Shapes.columnRadii(navBtn.index, groupCol.items.length, groupCol.activeIndex, MonitorStyle.railItem)
                            base: navBtn.on ? MonitorStyle.p : MonitorStyle.l2
                            clickable: true
                            label: navBtn.entry.label
                            onClicked: MonitorStore.go(navBtn.entry.id)

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: root.expanded ? 16 : 14
                                anchors.rightMargin: 16
                                spacing: 12

                                MaterialSymbol {
                                    Layout.fillWidth: false
                                    text: navBtn.entry.icon
                                    iconSize: 24
                                    fill: navBtn.on ? 1 : 0
                                    color: navBtn.on ? MonitorStyle.onp : MonitorStyle.tx
                                }
                                MText {
                                    visible: root.expanded
                                    Layout.fillWidth: true
                                    text: navBtn.entry.label
                                    size: 15
                                    axes: navBtn.on ? MonitorStyle.axesStrong : MonitorStyle.axesText
                                    color: navBtn.on ? MonitorStyle.onp : MonitorStyle.tx
                                }
                                Reading {
                                    visible: root.expanded && navBtn.entry.value.length > 0
                                    Layout.fillWidth: false
                                    text: navBtn.entry.value
                                    size: 13
                                    axes: MonitorStyle.axesStrong
                                    color: navBtn.on ? MonitorStyle.onp : MonitorStyle.tx
                                }
                            }
                        }
                    }
                }
            }

            Item { Layout.fillHeight: true }

            DynCard {
                id: settingsBtn
                readonly property bool on: MonitorStore.sheet === "settings"
                Layout.fillWidth: true
                Layout.fillHeight: false
                Layout.preferredHeight: MonitorStyle.railItem
                radii: 23
                base: settingsBtn.on ? MonitorStyle.sc : MonitorStyle.l2
                clickable: true
                label: Translation.tr("Monitor settings")
                onClicked: MonitorStore.toggleSheet("settings")

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: root.expanded ? 16 : 14
                    anchors.rightMargin: 16
                    spacing: 12

                    MaterialSymbol {
                        Layout.fillWidth: false
                        text: "settings"
                        iconSize: 24
                        color: settingsBtn.on ? MonitorStyle.onsc : MonitorStyle.tx
                    }
                    MText {
                        visible: root.expanded
                        Layout.fillWidth: true
                        text: Translation.tr("Monitor settings")
                        size: 15
                        axes: MonitorStyle.axesText
                        color: settingsBtn.on ? MonitorStyle.onsc : MonitorStyle.tx
                    }
                }
            }
        }
    }
}
