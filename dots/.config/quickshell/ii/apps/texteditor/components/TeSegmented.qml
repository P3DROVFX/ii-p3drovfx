pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common.widgets
import qs.texteditor

/**
 * Connected segmented mode selector (Write / Split / Read, etc.) (§7.3).
 *
 * Height 44, padding 14/14, icon 18, gap 6.
 * Selected = colPrimary + pill; narrow/iconsOnly tier = icon-only 44 x 44 with tooltip.
 *
 * Model entries: [{ id, icon, label, tooltip }]
 */
Row {
    id: root

    property var items: []
    property string currentId: ""
    property bool iconsOnly: false

    signal selected(string id)

    spacing: 4

    Repeater {
        model: root.items

        delegate: TeButton {
            id: seg
            required property var modelData
            required property int index

            readonly property bool isFirst: index === 0
            readonly property bool isLast: index === (root.items.length - 1)
            readonly property bool isSelected: String(modelData.id ?? "") === root.currentId
            readonly property real rOuter: TeStyle.pill(height)
            readonly property real rInner: TeStyle.radiusGroupInner

            symbol: String(modelData.icon ?? "")
            iconFill: isSelected
            label: root.iconsOnly ? "" : String(modelData.label ?? "")
            iconSize: 18
            sidePadding: root.iconsOnly ? 0 : 14
            contentSpacing: 6
            implicitHeight: TeStyle.controlHeight
            implicitWidth: root.iconsOnly ? TeStyle.controlHeight : Math.round(contentRow.implicitWidth + 2 * sidePadding)
            variant: isSelected ? "filled" : "control"
            interactiveScale: false

            topLeftRadius: (isFirst || isSelected) ? rOuter : rInner
            bottomLeftRadius: topLeftRadius
            topRightRadius: (isLast || isSelected) ? rOuter : rInner
            bottomRightRadius: topRightRadius

            Behavior on topLeftRadius {
                enabled: !TeStyle.reducedMotion
                animation: TeStyle.motionSmall.numberAnimation.createObject(this)
            }
            Behavior on topRightRadius {
                enabled: !TeStyle.reducedMotion
                animation: TeStyle.motionSmall.numberAnimation.createObject(this)
            }

            onClicked: root.selected(String(modelData.id ?? ""))

            StyledToolTip {
                requireOverlay: false
                extraVisibleCondition: root.iconsOnly && String(seg.modelData.tooltip ?? seg.modelData.label ?? "").length > 0
                text: String(seg.modelData.tooltip ?? seg.modelData.label ?? "")
            }
        }
    }
}
