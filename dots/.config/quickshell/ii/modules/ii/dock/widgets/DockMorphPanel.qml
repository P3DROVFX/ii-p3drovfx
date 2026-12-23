import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets

/**
 * What a DockMorphPopup holds when a widget opens its panel: a header naming
 * the widget and, under it, `body`. The header's badge is where the tile's own
 * drawing lands (DockMorphPopup.faceSlot).
 */
Item {
    id: root

    required property var popup
    property string title: ""
    property string subtitle: ""
    property string symbol: ""
    property real bodyWidth: 324
    property Component body: null

    readonly property real badgeSize: 44
    readonly property real headerGap: 12

    implicitWidth: root.bodyWidth
    implicitHeight: root.badgeSize + root.headerGap + (bodyLoader.item?.implicitHeight ?? 0)

    Binding {
        target: root.popup
        property: "faceSlot"
        value: {
            const face = root.popup?.faceItem ?? null;
            const pad = root.popup?.cardPadding ?? 0;
            const aspect = face && face.height > 0 ? face.width / face.height : 1;
            return Qt.rect(pad, pad, root.badgeSize * aspect, root.badgeSize);
        }
    }

    Rectangle {
        id: badge
        width: root.badgeSize
        height: root.badgeSize
        radius: Math.max(Appearance.rounding.verysmall, (root.popup?.cardRadius ?? 0) - (root.popup?.cardPadding ?? 0))
        color: Appearance.colors.colSurfaceContainerHigh
        MaterialSymbol {
            anchors.centerIn: parent
            text: root.symbol
            iconSize: 24
            color: Appearance.colors.colOnSurface
        }
    }
    Column {
        anchors.left: badge.right
        anchors.leftMargin: 12
        anchors.right: parent.right
        anchors.verticalCenter: badge.verticalCenter
        spacing: 1
        StyledText {
            width: parent.width
            text: root.title
            font.pixelSize: Appearance.font.pixelSize.normal
            font.weight: Font.Medium
            color: Appearance.colors.colOnSurface
            elide: Text.ElideRight
        }
        StyledText {
            width: parent.width
            visible: text.length > 0
            text: root.subtitle
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colSubtext
            elide: Text.ElideMiddle
        }
    }

    Loader {
        id: bodyLoader
        y: root.badgeSize + root.headerGap
        width: root.bodyWidth
        sourceComponent: root.body
    }
}
