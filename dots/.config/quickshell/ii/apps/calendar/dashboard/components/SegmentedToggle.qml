pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/**
 * Connected segmented buttons (List | Board | By date): sc group, the current
 * one primary. 44 high, padding 0 20 0 16, 3 px gaps, outer corners full.
 */
ButtonGroup {
    id: root

    property var model: []          // [{ id, label, icon, shortcut }]
    property string currentId: ""
    property bool iconsOnly: false
    property bool showShortcutHints: false
    signal selected(string id)

    spacing: 3
    Accessible.role: Accessible.PageTabList

    Repeater {
        model: root.model

        GroupButton {
            id: seg
            required property var modelData
            required property int index
            readonly property bool current: root.currentId === seg.modelData.id
            readonly property real outer: DashboardStyle.controlHeight / 2
            readonly property bool first: seg.index === 0
            readonly property bool last: seg.index === root.model.length - 1

            toggled: seg.current
            implicitHeight: DashboardStyle.controlHeight
            baseHeight: DashboardStyle.controlHeight
            baseWidth: root.iconsOnly ? DashboardStyle.controlHeight + 8 : row.implicitWidth + 36
            enableImplicitHeightAnimation: false
            leftRadius: seg.first ? seg.outer : DashboardStyle.radiusGroupInner
            rightRadius: seg.last ? seg.outer : DashboardStyle.radiusGroupInner
            colBackground: DashboardStyle.sc
            colBackgroundHover: DashboardStyle.scHover
            colBackgroundActive: DashboardStyle.scActive
            colBackgroundToggled: DashboardStyle.p
            colBackgroundToggledHover: DashboardStyle.pHover
            colBackgroundToggledActive: DashboardStyle.pActive
            Accessible.role: Accessible.PageTab
            Accessible.name: seg.modelData.label
            Accessible.checked: seg.current
            onClicked: root.selected(seg.modelData.id)

            // The content lays itself out over the whole control (Button pads 8 px by default).
            padding: 0
            contentItem: Item {
                implicitWidth: row.implicitWidth
                implicitHeight: 20

                Row {
                    id: row
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: root.iconsOnly ? 0 : -2
                    spacing: 8
                    opacity: hintText.visible ? 0 : 1

                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: seg.modelData.icon
                        iconSize: 20
                        fill: seg.current ? 1 : 0
                        color: seg.current ? DashboardStyle.onp : DashboardStyle.onsc
                    }

                    DText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !root.iconsOnly
                        text: seg.modelData.label
                        size: DashboardStyle.bodySize
                        weight: DashboardStyle.weightSemi
                        elide: Text.ElideNone
                        color: seg.current ? DashboardStyle.onp : DashboardStyle.onsc
                    }
                }

                DText {
                    id: hintText
                    anchors.centerIn: parent
                    visible: root.showShortcutHints && (seg.modelData.shortcut ?? "").length > 0
                    text: seg.modelData.shortcut ?? ""
                    size: DashboardStyle.metaSize
                    weight: DashboardStyle.weightBold
                    elide: Text.ElideNone
                    color: seg.current ? DashboardStyle.onp : DashboardStyle.onsc
                }
            }

            StyledToolTip {
                extraVisibleCondition: seg.hovered && root.iconsOnly
                text: seg.modelData.label
            }
        }
    }
}
