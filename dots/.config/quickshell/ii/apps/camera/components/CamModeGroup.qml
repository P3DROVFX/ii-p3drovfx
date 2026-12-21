import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.camera

/**
 * Photo | Video mode switcher using the shell's native Toolbar + ToolbarTabBar widget.
 */
Toolbar {
    id: root

    property string mode: "photo"
    signal modeSelected(string mode)

    enableShadow: false
    colBackground: CameraStyle.colSurfaceHigh

    ToolbarTabBar {
        id: tabBar
        requestOnly: true
        currentIndex: root.mode === "video" ? 1 : 0
        tabButtonList: [
            { icon: "photo_camera", name: Translation.tr("Photo") },
            { icon: "videocam", name: Translation.tr("Video") }
        ]
        onIndexSelected: index => root.modeSelected(index === 1 ? "video" : "photo")
    }
}
