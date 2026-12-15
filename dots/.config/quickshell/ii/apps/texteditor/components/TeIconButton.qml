pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common.widgets
import qs.texteditor

/**
 * Icon-only button derived from TeButton (§7.3).
 *
 * Standard sizes:
 *   - 44 x 44 (toolbar), iconSize 22
 *   - 40 x 44 (formatting), iconSize 22
 *   - 28 x 28 (close tab), iconSize 16
 * Always carries a StyledToolTip (with requireOverlay: false for standalone apps).
 */
TeButton {
    id: root

    property string tooltip: ""

    label: ""
    variant: "control"
    iconSize: 22
    sidePadding: 0
    implicitWidth: TeStyle.controlHeight
    implicitHeight: TeStyle.controlHeight

    StyledToolTip {
        requireOverlay: false
        extraVisibleCondition: root.tooltip.length > 0 && root.enabled
        text: root.tooltip
    }
}
