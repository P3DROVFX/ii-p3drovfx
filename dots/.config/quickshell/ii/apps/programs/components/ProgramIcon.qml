import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.clock.components
import qs.modules.common
import qs.modules.common.widgets

/** A program's own icon, or its install type in a shape when the theme has none. */
Item {
    id: root

    required property var program
    property real size: ProgramsStyle.rowIcon

    readonly property string source: {
        const icon = String(root.program?.icon ?? "");
        if (icon.length === 0)
            return "";
        return icon.startsWith("/") ? `file://${icon}` : Quickshell.iconPath(icon, true);
    }
    readonly property bool missing: root.source.length === 0 || image.status === Image.Error

    implicitWidth: root.size
    implicitHeight: root.size

    IconImage {
        id: image
        anchors.fill: parent
        visible: !root.missing
        asynchronous: !Appearance.kdePlatformTheme || !source.toString().startsWith("image://")
        source: root.source
    }

    Loader {
        anchors.fill: parent
        active: root.missing
        sourceComponent: MaterialShape {
            shape: MaterialShape.Shape.Cookie9Sided
            color: ClockStyle.colSecondaryContainer

            MaterialSymbol {
                anchors.centerIn: parent
                text: ProgramsStyle.kindOf(root.program).icon
                iconSize: Math.round(root.size * 0.46)
                fill: 1
                color: ClockStyle.colOnSecondaryContainer
            }
        }
    }
}
