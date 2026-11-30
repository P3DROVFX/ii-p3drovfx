pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import ".."

/**
 * CI status pill matching Expressive File Manager's Repos.tsx:CiChip.
 */
Rectangle {
    id: root

    property string ci: "unknown" // "passing" | "failing" | "running" | "unknown"

    visible: ci === "passing" || ci === "failing" || ci === "running"
    implicitHeight: 28
    implicitWidth: row.implicitWidth + 18
    radius: 14
    color: ci === "passing" ? FileManagerStyle.colTertiaryContainer
         : ci === "failing" ? FileManagerStyle.colErrorContainer
         : FileManagerStyle.colAmberContainer

    readonly property color colFg: ci === "passing" ? FileManagerStyle.colOnTertiaryContainer
         : ci === "failing" ? FileManagerStyle.colOnErrorContainer
         : FileManagerStyle.colOnAmberContainer

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: 4

        MaterialSymbol {
            text: root.ci === "passing" ? "check_circle"
                : root.ci === "failing" ? "cancel" : "pending"
            iconSize: 16
            color: root.colFg
        }

        StyledText {
            text: root.ci === "passing" ? Translation.tr("Checks passing")
                : root.ci === "failing" ? Translation.tr("Checks failing")
                : Translation.tr("Checks running")
            font.pixelSize: 12
            font.weight: Font.Bold
            color: root.colFg
        }
    }
}
