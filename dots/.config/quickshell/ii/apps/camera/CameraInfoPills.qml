import QtQuick
import QtQuick.Layouts
import qs.services
import qs.camera
import qs.camera.components

/**
 * Top-right floating info pills: resolution (opens settings) + filter (toggles strip) (§6.4).
 */
RowLayout {
    id: root

    property var store: null

    spacing: 8

    CamButton {
        symbol: "high_quality"
        label: root.store ? root.store.resolutionShort : "720p · MJPG"
        variant: "onHi"
        padLeft: 14
        padRight: 18
        tooltip: Translation.tr("Camera Settings")
        onClicked: if (root.store) root.store.openSheet()
    }

    CamButton {
        readonly property bool stripOpen: root.store ? root.store.filterStripOpen : false
        readonly property bool filtered: root.store ? root.store.filter !== "none" : false
        symbol: "photo_filter"
        symbolFilled: stripOpen || filtered
        label: root.store ? root.store.activeFilter.name : Translation.tr("Original")
        variant: stripOpen ? "tonal" : "onHi"
        padLeft: 14
        padRight: 18
        tooltip: Translation.tr("Filters")
        onClicked: if (root.store) root.store.toggleFilterStrip()
    }
}
