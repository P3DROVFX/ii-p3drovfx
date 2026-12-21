pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common.widgets
import qs.texteditor

/**
 * Split button (Save + dropdown chevron) (§7.3).
 *
 * Primary button (padding 16/16 or icon-only in narrow tier) + menu button (width 40),
 * gap 4, chevron rotates 180° when menuOpen is true.
 */
Row {
    id: root

    property string icon: "save"
    property string label: ""
    property string tooltip: ""
    property string menuTooltip: ""
    property string variant: "primaryContainer"
    property bool iconsOnly: false
    property bool menuOpen: false
    property bool primaryEnabled: true

    signal primaryClicked()
    signal menuClicked()

    readonly property real rOuter: TeStyle.pill(TeStyle.controlHeight)
    readonly property real rInner: TeStyle.radiusGroupInner

    spacing: 4

    TeButton {
        id: mainBtn
        symbol: root.icon
        iconSize: 20
        iconFill: true
        label: root.iconsOnly ? "" : root.label
        sidePadding: root.iconsOnly ? 0 : 16
        variant: root.variant
        enabled: root.primaryEnabled
        interactiveScale: false
        implicitHeight: TeStyle.controlHeight
        implicitWidth: root.iconsOnly ? TeStyle.controlHeight : Math.round(contentRow.implicitWidth + 2 * sidePadding)

        topLeftRadius: root.rOuter
        bottomLeftRadius: root.rOuter
        topRightRadius: root.rInner
        bottomRightRadius: root.rInner

        onClicked: root.primaryClicked()

        StyledToolTip {
            requireOverlay: false
            extraVisibleCondition: root.iconsOnly && root.tooltip.length > 0
            text: root.tooltip
        }
    }

    TeIconButton {
        id: dropBtn
        symbol: "expand_more"
        iconSize: 20
        iconRotation: root.menuOpen ? 180 : 0
        tooltip: root.menuTooltip
        variant: root.variant
        interactiveScale: false
        implicitWidth: 40
        implicitHeight: TeStyle.controlHeight

        topLeftRadius: root.rInner
        bottomLeftRadius: root.rInner
        topRightRadius: root.rOuter
        bottomRightRadius: root.rOuter

        onClicked: root.menuClicked()
    }
}
