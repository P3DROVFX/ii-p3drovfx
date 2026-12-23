pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * One shortcut in the list: what it does, and its keys, drawn the way the cheatsheet draws them.
 *
 * Nothing about where a bind comes from is flagged here. The stock config deliberately pairs most
 * shell actions with a fallback command on the same key, so a "something else is on this key"
 * marker would be on every row; the editor says it where it matters, which is while you are about
 * to take a key over. The one mark left is the pencil on a shortcut changed from this page.
 */
RippleButton {
    id: root

    required property var row

    implicitHeight: 52
    colBackground: Appearance.colors.colLayer1
    colBackgroundHover: Appearance.colors.colLayer1Hover
    colRipple: Appearance.colors.colLayer1Active

    contentItem: RowLayout {
        spacing: 4

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: 8
            text: HyprlandBinds.titleOf(root.row)
            font.pixelSize: Appearance.font.pixelSize.small
            color: Appearance.colors.colOnLayer1
            elide: Text.ElideRight
        }

        MaterialSymbol {
            Layout.rightMargin: 4
            visible: root.row.managed === true
            text: "edit"
            fill: 1
            iconSize: Appearance.font.pixelSize.normal
            color: Appearance.colors.colPrimary
        }

        Repeater {
            model: HyprlandBinds.sortMods(root.row.mods ?? [])

            delegate: HyprKeyChip {
                required property var modelData

                subdued: true
                symbolKey: modelData
                text: HyprlandBinds.modLabels[modelData] ?? modelData
            }
        }

        HyprKeyChip {
            symbolKey: root.row.resolved ? root.row.key : ""
            text: root.row.resolved ? HyprlandBinds.keyLabel(root.row.key) : Translation.tr("In a loop")
        }
    }
}
