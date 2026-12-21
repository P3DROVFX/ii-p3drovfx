pragma ComponentBehavior: Bound

import QtQuick
import qs.texteditor

/**
 * Filter / option chip (§7.3).
 *
 * Height 44, radius 17 (radiusNormal), padding 16/16.
 * Unselected = dashed outline; selected = colTonal + "check" icon (or custom icon).
 */
TeButton {
    id: root

    property bool selected: false
    property string leadingIcon: ""
    property bool showCheckWhenSelected: true

    variant: selected ? "tonal" : "dashed"
    symbol: (selected && showCheckWhenSelected) ? "check" : leadingIcon
    iconSize: 18
    sidePadding: 16
    contentSpacing: 8
    implicitHeight: TeStyle.controlHeight
    buttonRadius: TeStyle.radiusNormal
}
