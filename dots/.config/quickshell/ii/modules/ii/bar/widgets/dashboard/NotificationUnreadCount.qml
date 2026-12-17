import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.dashboard.icons

/**
 * The default style's notification slot: the drawn bell every other style uses.
 * It was a MaterialSymbol, whose box is the font's line height, not the glyph: in a
 * row of square drawn icons the bell sat a few pixels low.
 */
BellWithBadge {
    iconSize: rightSidebarButton.iconPixelSize
    color: rightSidebarButton.colText
    silent: Notifications.silent
}
