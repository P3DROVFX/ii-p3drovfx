import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.services
import qs.camera
import qs.camera.components

/**
 * Top-left floating quick toolbar: Timer · Burst · Grid · Mirror (§6.3).
 */
Rectangle {
    id: root

    property var store: null
    property bool compact: false

    implicitHeight: CameraStyle.control + 8
    implicitWidth: row.implicitWidth + 8
    radius: CameraStyle.pill(implicitHeight)
    color: CameraStyle.colSurfaceHigh

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: 4

        CamQuickToggle {
            active: root.store && root.store.countdown > 0
            compact: root.compact
            symbol: active ? "timer" : "timer_off"
            label: active ? (root.store.countdown + "s") : ""
            tooltip: Translation.tr("Self-timer")
            onClicked: if (root.store) root.store.cycleTimer()
        }

        CamQuickToggle {
            active: root.store && root.store.burst
            compact: root.compact
            symbol: "burst_mode"
            label: active ? ("×" + root.store.burstCount) : ""
            tooltip: Translation.tr("Burst")
            onClicked: if (root.store) root.store.toggleBurst()
        }

        CamQuickToggle {
            active: root.store && root.store.grid
            compact: root.compact
            symbol: active ? "grid_on" : "grid_off"
            tooltip: Translation.tr("Composition grid")
            onClicked: if (root.store) root.store.toggleGrid()
        }

        CamQuickToggle {
            active: root.store && root.store.mirror
            compact: root.compact
            symbol: "flip"
            tooltip: Translation.tr("Mirror")
            onClicked: if (root.store) root.store.toggleMirror()
        }
    }
}
