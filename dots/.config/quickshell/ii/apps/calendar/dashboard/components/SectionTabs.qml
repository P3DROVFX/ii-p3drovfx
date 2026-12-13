pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/**
 * Calendar | Dashboard: two connected buttons in the centre of the top bar.
 * Outer corners full, inner 6; the selected one is primary. The ButtonGroup
 * gives the M3 press bounce. Only colours move when the section changes.
 */
ButtonGroup {
    id: root

    property string section: "calendar"
    property bool compact: false
    property bool showShortcutHints: false
    signal sectionRequested(string section)

    readonly property var tabs: [
        { id: "calendar", icon: "calendar_month", label: Translation.tr("Calendar"), shortcut: "Ctrl 1" },
        { id: "dashboard", icon: "space_dashboard", label: Translation.tr("Dashboard"), shortcut: "Ctrl 2" }
    ]

    spacing: 3
    Accessible.role: Accessible.PageTabList

    Repeater {
        model: root.tabs

        GroupButton {
            id: tab
            required property var modelData
            required property int index
            readonly property bool selected: root.section === tab.modelData.id
            readonly property real outer: DashboardStyle.controlHeight / 2

            toggled: tab.selected
            implicitHeight: DashboardStyle.controlHeight
            baseHeight: DashboardStyle.controlHeight
            baseWidth: root.compact ? DashboardStyle.controlHeight + 12 : content.implicitWidth + 40
            enableImplicitHeightAnimation: false
            leftRadius: tab.index === 0 ? tab.outer : DashboardStyle.radiusGroupInner
            rightRadius: tab.index === 0 ? DashboardStyle.radiusGroupInner : tab.outer
            colBackground: DashboardStyle.sc
            colBackgroundHover: DashboardStyle.scHover
            colBackgroundActive: DashboardStyle.scActive
            colBackgroundToggled: DashboardStyle.p
            colBackgroundToggledHover: DashboardStyle.pHover
            colBackgroundToggledActive: DashboardStyle.pActive
            Accessible.role: Accessible.PageTab
            Accessible.name: tab.modelData.label
            Accessible.checkable: true
            Accessible.checked: tab.selected
            onClicked: root.sectionRequested(tab.modelData.id)

            // The content lays itself out over the whole control (Button pads 8 px by default).
            padding: 0
            contentItem: Item {
                implicitWidth: content.implicitWidth
                implicitHeight: 20

                Row {
                    id: content
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: root.compact ? 0 : -2
                    spacing: 8
                    opacity: hint.visible ? 0 : 1

                    MaterialSymbol {
                        anchors.verticalCenter: parent.verticalCenter
                        text: tab.modelData.icon
                        iconSize: 20
                        fill: tab.selected ? 1 : 0
                        color: tab.selected ? DashboardStyle.onp : DashboardStyle.onsc
                        Behavior on color {
                            animation: DashboardStyle.motionFast.colorAnimation.createObject(this)
                        }
                    }

                    DText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !root.compact
                        text: tab.modelData.label
                        size: DashboardStyle.bodySize
                        weight: DashboardStyle.weightSemi
                        elide: Text.ElideNone
                        color: tab.selected ? DashboardStyle.onp : DashboardStyle.onsc
                        Behavior on color {
                            animation: DashboardStyle.motionFast.colorAnimation.createObject(this)
                        }
                    }
                }

                DText {
                    id: hint
                    anchors.centerIn: parent
                    visible: root.showShortcutHints
                    text: tab.modelData.shortcut
                    size: DashboardStyle.metaSize
                    weight: DashboardStyle.weightBold
                    elide: Text.ElideNone
                    color: tab.selected ? DashboardStyle.onp : DashboardStyle.onsc
                }
            }

            StyledToolTip {
                extraVisibleCondition: tab.hovered && root.compact
                text: tab.modelData.label + " (" + tab.modelData.shortcut + ")"
            }
        }
    }
}
