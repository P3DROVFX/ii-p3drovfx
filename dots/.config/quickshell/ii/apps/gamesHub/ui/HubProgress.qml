import QtQuick
import qs.modules.common
import qs.services

/**
 * How far a download is. While it is not known how much there is, or it waits, it is a full
 * line that does not stand out.
 */
Rectangle {
    id: root

    /// A row of HubDownloads.
    property var transfer: null
    readonly property bool moving: root.transfer !== null && root.transfer.phase !== "waiting" && root.transfer.total > 0

    implicitHeight: Math.round(10 * HubTheme.u)
    radius: height / 2
    color: HubTheme.alpha(HubTheme.m3onSurface, 0.24)

    Rectangle {
        visible: root.transfer?.total > 0
        width: Math.max(height, parent.width * (root.transfer?.total > 0 ? root.transfer.done / root.transfer.total : 0))
        height: parent.height
        radius: height / 2
        color: root.moving ? HubTheme.m3primary : HubTheme.m3outline
        Behavior on width {
            HubMove {
                motion: Appearance.animation.elementMoveEnter
            }
        }
    }
}
