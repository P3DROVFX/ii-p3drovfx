pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.models
import qs.modules.common.widgets
import qs.modules.common.functions
import ".."

Item {
    required property var host
    required property var rowDelegate
    required property var results
    required property var searchField
    readonly property real topGap: rowDelegate.rowData?.isFirst
        ? 0
        : Appearance.sizes.elevationMargin * (host.expressiveResults ? 1.4 : 1)
    // Expressive: the pane's own padding above the heading.
    readonly property real innerTop: host.expressiveResults ? 14 : 0
    readonly property real bottomGap: Appearance.sizes.elevationMargin * (host.expressiveResults ? 0.8 : 0.4)

    /**
     * The caption's height must be right in the frame
     * the row is created, not in the one after it.
     *
     * A `RowLayout` reports `implicitHeight: 0` until
     * the layout engine polishes it, which is a frame
     * later. Deriving the row height from `captionRow`
     * therefore handed the view 6px for the first
     * caption (`topGap` 0) and 21px for the others, and
     * the view laid every row below out against that.
     * When the layout then polished and the caption grew
     * ~19px, the rows kept the positions they were given
     * and sat on top of it — the group label vanishing
     * under the first result.
     *
     * The label is a `Text`: its `implicitHeight` is
     * correct immediately. Every result row already
     * sizes itself this way — `SearchItem.implicitHeight`
     * is a constant — which is why rows never drifted
     * and only captions did.
     */
    readonly property real contentHeight: Math.max(captionIcon.implicitHeight, captionLabel.implicitHeight)
    implicitHeight: contentHeight + topGap + innerTop + bottomGap

    RowLayout {
        id: captionRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: host.expressiveResults ? host.rowInset + 10 : Appearance.sizes.elevationMargin + 6
        anchors.rightMargin: host.expressiveResults ? host.rowInset + 10 : Appearance.sizes.elevationMargin + 6
        anchors.topMargin: parent.topGap + parent.innerTop
        // Given, not asked for: the layout is free to
        // report its own implicit size a frame late as
        // long as nothing sizes the row from it.
        height: parent.contentHeight
        spacing: 7

        MaterialSymbol {
            id: captionIcon
            text: host.sectionPresentation(rowDelegate.rowData?.sectionId ?? "").icon
            iconSize: host.expressiveResults ? Appearance.font.pixelSize.larger : Appearance.font.pixelSize.small
            fill: host.expressiveResults ? 1 : 0
            color: host.expressiveResults ? Appearance.colors.colPrimary : Appearance.colors.colOutline
        }

        // Expressive: the group name in the rounded
        // title face, wide and heavy, so captions read
        // as headings over the rows' lighter names.
        StyledText {
            id: captionLabel
            Layout.fillWidth: true
            text: host.sectionPresentation(rowDelegate.rowData?.sectionId ?? "").label
            color: host.expressiveResults ? Appearance.m3colors.m3onSurface : Appearance.colors.colOnSurfaceVariant
            font.pixelSize: host.expressiveResults ? Appearance.font.pixelSize.larger : Appearance.font.pixelSize.small
            font.family: Appearance.font.family.main
            font.weight: host.expressiveResults ? Font.Bold : Font.Medium
            font.variableAxes: host.expressiveResults
                ? Appearance.font.variableAxes.titleRounded
                : Appearance.font.variableAxes.main
        }

        // Category hint inline on first section caption
        RowLayout {
            visible: host.showNormalCategoryFilter && rowDelegate.rowData?.isFirst === true
            spacing: 4

            StyledText {
                text: host.activeResultCategory.label
                color: Appearance.colors.colOutline
                font.pixelSize: Appearance.font.pixelSize.small
                font.weight: Font.Medium
            }

            KeyHint {
                visible: Config.options.search.appearance.showKeyHints
                keys: ["Tab"]
                surface: "transparent"
                onSurface: Appearance.colors.colOutline
            }
        }
    }
}
