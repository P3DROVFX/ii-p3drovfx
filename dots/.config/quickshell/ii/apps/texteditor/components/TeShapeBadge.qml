pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common.widgets
import qs.texteditor

/**
 * Icon badge (§7.3).
 *
 * Icon size is always half the badge size (36 -> 18, 48 -> 24, 120 -> 48), FILL 1.
 * Supports either a simple circular/rounded container or a MaterialShape (e.g. Cookie12Sided).
 */
Item {
    id: root

    property string icon: "article"
    property int badgeSize: 36
    property int iconSize: badgeSize >= 96 ? 48 : (badgeSize >= 48 ? 24 : 18)
    property color colBackground: TeStyle.colPrimaryContainer
    property color colIcon: TeStyle.colOnPrimaryContainer
    property int shape: -1  // -1 = circle Rectangle; >= 0 = MaterialShape.Shape.*

    implicitWidth: badgeSize
    implicitHeight: badgeSize

    Rectangle {
        visible: root.shape < 0
        anchors.fill: parent
        radius: TeStyle.roundingScale > 0 ? Math.round(root.badgeSize / 2) : 0
        color: root.colBackground

        MaterialSymbol {
            x: Math.round((parent.width - width) / 2)
            y: Math.round((parent.height - height) / 2)
            width: root.iconSize
            height: root.iconSize
            iconSize: root.iconSize
            text: root.icon
            fill: 1
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: root.colIcon
        }
    }

    Loader {
        active: root.shape >= 0
        anchors.fill: parent
        sourceComponent: MaterialShapeWrappedMaterialSymbol {
            anchors.fill: parent
            shape: root.shape
            color: root.colBackground
            colSymbol: root.colIcon
            text: root.icon
            iconSize: root.iconSize
            fill: 1
            padding: Math.round((root.badgeSize - root.iconSize) / 2)
        }
    }
}
