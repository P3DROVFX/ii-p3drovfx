import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard
import qs.calendar.dashboard.components

/**
 * A linked item as a chip. variant "tinted" sits on a coloured surface (onpc
 * 16 %), "neutral" on a layer (l2). A broken link is struck through in sub,
 * with a tooltip; right click offers "Remove link" through `removeRequested`.
 */
Pill {
    id: root

    property var link: null
    property string variant: "tinted"
    property color tintColor: DashboardStyle.onpc
    signal removeRequested()

    readonly property var info: LinkResolver.resolve(root.link)
    readonly property bool broken: root.info.exists === false

    symbol: root.info.icon
    label: root.info.chipTitle ?? root.info.title
    interactive: true
    struck: root.broken
    bg: root.variant === "tinted" ? DashboardStyle.tint(root.tintColor, 16) : DashboardStyle.l2
    fg: root.broken ? (root.variant === "tinted" ? DashboardStyle.tint(root.tintColor, 60) : DashboardStyle.sub)
        : (root.variant === "tinted" ? root.tintColor : DashboardStyle.tx)
    Accessible.name: LinkResolver.typeLabel(root.info.type) + ": " + root.label
    onClicked: {
        if (!root.broken)
            LinkOpener.open(root.link);
    }
    altAction: () => root.removeRequested()

    StyledToolTip {
        extraVisibleCondition: root.hovered && root.broken
        text: Translation.tr("Item not found")
    }
}
