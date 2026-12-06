import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

RowLayout {
    id: root

    required property string tab
    property bool loading: false
    readonly property int currentPage: EmailService.pageIndex(tab)
    readonly property bool hasNextPage: EmailService.hasNextPage(tab, currentPage)

    visible: root.currentPage > 0 || root.hasNextPage
    spacing: 4

    // Previous Page
    RippleButton {
        Layout.preferredWidth: 64
        Layout.preferredHeight: 64
        padding: 0
        topLeftRadius: Appearance.rounding.large
        bottomLeftRadius: Appearance.rounding.large
        topRightRadius: 8
        bottomRightRadius: 8
        colBackground: Appearance.colors.colSurfaceContainerHigh
        Accessible.name: Translation.tr("Previous")
        enabled: root.currentPage > 0 && !root.loading
        onClicked: EmailService.syncLabel(root.tab, root.currentPage - 1)
        contentItem: MaterialSymbol {
            text: "chevron_left"
            iconSize: 28
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: root.currentPage > 0 ? Appearance.colors.colOnSurface : Appearance.colors.colOnSurfaceVariant
            opacity: root.currentPage > 0 ? 1 : 0.4
        }
    }

    // Current Page Indicator
    RippleButton {
        Layout.preferredWidth: 64
        Layout.preferredHeight: 64
        padding: 0
        topLeftRadius: 8
        bottomLeftRadius: 8
        topRightRadius: 8
        bottomRightRadius: 8
        colBackground: Appearance.colors.colSurfaceContainerHigh
        rippleEnabled: false
        focusPolicy: Qt.NoFocus
        Accessible.name: Translation.tr("Page %1").arg(root.currentPage + 1)
        contentItem: StyledText {
            text: (root.currentPage + 1).toString()
            font.pixelSize: 24
            font.weight: Font.Bold
            color: Appearance.colors.colOnSurface
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
    }

    // Next Page
    RippleButton {
        Layout.preferredWidth: 64
        Layout.preferredHeight: 64
        padding: 0
        topRightRadius: Appearance.rounding.large
        bottomRightRadius: Appearance.rounding.large
        topLeftRadius: 8
        bottomLeftRadius: 8
        colBackground: Appearance.colors.colSurfaceContainerHigh
        Accessible.name: Translation.tr("Next")
        enabled: root.hasNextPage && !root.loading
        onClicked: EmailService.syncLabel(root.tab, root.currentPage + 1)
        contentItem: MaterialSymbol {
            text: "chevron_right"
            iconSize: 28
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: root.hasNextPage ? Appearance.colors.colOnSurface : Appearance.colors.colOnSurfaceVariant
            opacity: root.hasNextPage ? 1 : 0.4
        }
    }
}
