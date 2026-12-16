import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.camera
import qs.camera.components

/**
 * Floating horizontal filter strip above the mode selector (§6.7).
 * Scrolls horizontally if narrower than all 7 tiles (§6.12).
 */
Rectangle {
    id: root

    property var store: null
    property Item previewSource: null
    property real maxWidth: 640

    readonly property real idealWidth: stripRow.implicitWidth + 16
    implicitWidth: Math.min(root.maxWidth, root.idealWidth)
    implicitHeight: stripRow.implicitHeight + 16
    radius: CameraStyle.radiusExtraLarge
    color: CameraStyle.colSurfaceHigh
    clip: true

    Flickable {
        anchors.fill: parent
        anchors.margins: 8
        contentWidth: stripRow.implicitWidth
        contentHeight: stripRow.implicitHeight
        interactive: contentWidth > width
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        RowLayout {
            id: stripRow
            spacing: 4

            Repeater {
                model: root.store ? root.store.filterPresets : []
                delegate: CamFilterTile {
                    required property var modelData
                    preset: modelData
                    inSheet: false
                    previewSource: root.previewSource
                    selected: root.store && root.store.filter === modelData.id
                    onClicked: if (root.store) root.store.setFilter(modelData.id)
                }
            }
        }
    }
}
