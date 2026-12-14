pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.clock.components
import qs.modules.common
import qs.modules.common.widgets

/**
 * Connected segmented button group (M3 Expressive):
 * 4 px gap, 6 px inner joins, pill outer ends, selected segment morphs into a full pill
 * in colPrimary / colOnPrimary while unselected segments sit in colSecondaryContainer.
 * Every segment centers its [icon + label] group strictly per section 7.
 */
Item {
    id: root

    /// [{ id: string, label: string, icon?: string }]
    property var items: []
    property string currentId: ""
    property bool iconOnly: false
    property real segmentHeight: 44
    property bool fillWidth: false
    property bool showCheck: false
    property bool pillItems: false
    property color colUnselected: WeatherStyle.colSecondaryContainer
    property color colUnselectedHover: WeatherStyle.colSecondaryContainerHover
    property color colUnselectedActive: WeatherStyle.colSecondaryContainerActive
    property color colOnUnselected: WeatherStyle.colOnSecondaryContainer

    signal selected(string itemId)

    implicitWidth: group.implicitWidth
    implicitHeight: root.segmentHeight

    ButtonGroup {
        id: group
        anchors.fill: root.fillWidth ? parent : undefined
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4
        uniformCellSizes: root.fillWidth

        Repeater {
            model: root.items

            delegate: GroupButton {
                id: seg
                required property var modelData
                required property int index

                readonly property bool isCurrent: modelData.id === root.currentId
                readonly property bool isFirst: index === 0
                readonly property bool isLast: index === (root.items.length - 1)
                readonly property real pillR: WeatherStyle.pill(root.segmentHeight)
                readonly property real joinR: WeatherStyle.radiusJoin

                toggled: isCurrent
                bounce: false
                enableImplicitWidthAnimation: false
                enableImplicitHeightAnimation: false
                Layout.fillWidth: root.fillWidth
                Layout.preferredHeight: root.segmentHeight
                implicitHeight: root.segmentHeight
                baseHeight: root.segmentHeight
                horizontalPadding: root.iconOnly ? 12 : 16
                verticalPadding: 0
                baseWidth: root.iconOnly ? root.segmentHeight : (segRow.implicitWidth + 32)

                leftRadius: (root.pillItems || isCurrent || isFirst || seg.isPressed) ? (seg.isPressed ? WeatherStyle.radiusSmall : pillR) : joinR
                rightRadius: (root.pillItems || isCurrent || isLast || seg.isPressed) ? (seg.isPressed ? WeatherStyle.radiusSmall : pillR) : joinR

                colBackground: root.colUnselected
                colBackgroundHover: root.colUnselectedHover
                colBackgroundActive: root.colUnselectedActive
                colBackgroundToggled: WeatherStyle.colPrimary
                colBackgroundToggledHover: WeatherStyle.colPrimaryHover
                colBackgroundToggledActive: WeatherStyle.colPrimaryActive

                onClicked: root.selected(modelData.id)

                contentItem: Item {
                    implicitWidth: segRow.implicitWidth
                    implicitHeight: root.segmentHeight

                    RowLayout {
                        id: segRow
                        anchors.centerIn: parent
                        spacing: 6

                        MaterialSymbol {
                            readonly property string effIcon: (seg.modelData.icon ?? "").length > 0
                                ? (seg.modelData.icon ?? "")
                                : (root.showCheck && seg.isCurrent ? "check" : "")
                            visible: effIcon.length > 0
                            Layout.alignment: Qt.AlignVCenter
                            Layout.preferredWidth: 18
                            Layout.preferredHeight: 18
                            verticalAlignment: Text.AlignVCenter
                            horizontalAlignment: Text.AlignHCenter
                            iconSize: 18
                            fill: seg.isCurrent ? 1 : 0
                            text: effIcon
                            color: seg.isCurrent ? WeatherStyle.colOnPrimary : root.colOnUnselected
                        }

                        StyledText {
                            visible: !root.iconOnly && (seg.modelData.label ?? "").length > 0
                            Layout.alignment: Qt.AlignVCenter
                            verticalAlignment: Text.AlignVCenter
                            text: seg.modelData.label ?? ""
                            font.family: WeatherStyle.fontMain
                            font.pixelSize: WeatherStyle.textBody
                            font.weight: seg.isCurrent ? Font.DemiBold : Font.Medium
                            color: seg.isCurrent ? WeatherStyle.colOnPrimary : root.colOnUnselected
                        }
                    }
                }

                StyledToolTip {
                    text: seg.modelData.label ?? ""
                    extraVisibleCondition: root.iconOnly && (seg.modelData.label ?? "").length > 0
                }
            }
        }
    }
}
