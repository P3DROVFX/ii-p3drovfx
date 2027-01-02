pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.ii.overlay

StyledOverlayWidget {
    id: root
    title: Translation.tr("Quick toggles")
    minimumWidth: 320
    minimumHeight: 160
    // Keep sliders, paging swipes, and subpage scrolling from dragging the widget.
    dragLocked: !root.dragging && contentHover.hovered

    contentItem: OverlayBackground {
        radius: root.contentRadius
        clip: true

        HoverHandler {
            id: contentHover
        }

        // Loaded by URL so AndroidQuickPanel / ClassicQuickPanel and their toggle
        // delegates are not compiled or instantiated while the widget stays disabled/closed.
        Loader {
            anchors.fill: parent
            source: Qt.resolvedUrl("QuickTogglesContent.qml")
        }
    }
}
