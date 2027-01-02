pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.ii.overlay

StyledOverlayWidget {
    id: root
    title: Translation.tr("Notifications")
    minimumWidth: 320
    minimumHeight: 260
    // Keep scrolling and swipe-to-dismiss inside the list from dragging the widget.
    dragLocked: !root.dragging && contentHover.hovered

    contentItem: OverlayBackground {
        radius: root.contentRadius
        clip: true

        HoverHandler {
            id: contentHover
        }

        // Loaded by URL so NotificationList and the Notifications service are not
        // compiled or instantiated while the widget stays disabled/closed.
        Loader {
            anchors.fill: parent
            source: Qt.resolvedUrl("NotificationsContent.qml")
        }
    }
}
