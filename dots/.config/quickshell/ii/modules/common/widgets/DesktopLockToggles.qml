import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * The desktop's two locks, side by side: one for the widgets' positions, one
 * for the icons'. They used to live in three different places (Settings, the
 * icons page of the desktop menu, each widget's menu); this pair is the one
 * place to find both, shown in the desktop menu and in the edit mode's widget
 * drawer. Chosen = filled + lock glyph, no ring.
 *
 * Edit mode suppresses the widget lock while it is open (it subtracts the
 * preference rather than writing it), so toggling it there takes effect on
 * the way out.
 */
ButtonGroup {
    id: root

    property real contentScale: 1

    readonly property bool widgetsLocked: Config.options.background.widgets.lockWidgetPositions ?? false
    readonly property bool iconsLocked: Config.options.background.desktopIconsLocked ?? false

    uniformCellSizes: true

    GroupButtonWithIcon {
        Layout.fillWidth: true
        contentScale: root.contentScale
        toggled: root.widgetsLocked
        buttonIcon: root.widgetsLocked ? "lock" : "lock_open"
        buttonText: Translation.tr("Widgets")
        onClicked: Config.options.background.widgets.lockWidgetPositions = !root.widgetsLocked

        StyledToolTip {
            text: root.widgetsLocked ? Translation.tr("Widget positions are locked")
                : Translation.tr("Lock widget positions")
        }
    }

    GroupButtonWithIcon {
        Layout.fillWidth: true
        contentScale: root.contentScale
        toggled: root.iconsLocked
        buttonIcon: root.iconsLocked ? "lock" : "lock_open"
        buttonText: Translation.tr("Icons")
        onClicked: Config.options.background.desktopIconsLocked = !root.iconsLocked

        StyledToolTip {
            text: root.iconsLocked ? Translation.tr("Desktop icons are locked")
                : Translation.tr("Lock desktop icons")
        }
    }
}
