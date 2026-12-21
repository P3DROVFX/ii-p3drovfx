import qs
import Quickshell
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.popups.notifications
import qs.modules.ii.bar.widgets.dashboard.icons
import qs.services
import QtQuick
import QtQuick.Layouts

/**
 * Notifications — default bar style: the bell and, while something is unread, how many.
 * The BarGroup supplies the background. Hover (or click, per the bar setting) opens the notification center, right click
 * toggles Do Not Disturb.
 */
MouseArea {
    id: root

    property bool vertical: false
    // Keeps the right press away from the popup's click toggle.
    readonly property bool rightClickCycles: true
    // A block, not a bare `??` chain: while the bar window is torn down the attached
    // QsWindow can vanish mid-evaluation and the chain handed the string `undefined`.
    readonly property string screenName: {
        const name = root.QsWindow?.window?.screen?.name;
        return typeof name === "string" ? name : "";
    }
    readonly property int unread: Notifications.unread
    readonly property bool showCount: !Notifications.silent && root.unread > 0

    readonly property color contentColor: Appearance.colors.colOnLayer1
    // Blank sides at rest, for the bar to space the ink (BarComponent bearings).
    readonly property real barBearingLeft: bell.inkLeft * bell.unit
    readonly property real barBearingRight: root.showCount ? 0 : (24 - bell.inkRight) * bell.unit
    readonly property real barBearingTop: 2 * bell.unit
    readonly property real barBearingBottom: root.showCount ? 0 : 1 * bell.unit

    // Tight: the side inset is the bar's (BarWidgetRegistry.widgetInset).
    implicitWidth: root.vertical ? Appearance.sizes.verticalBarWidth : content.implicitWidth
    implicitHeight: root.vertical ? content.implicitHeight : Appearance.sizes.baseBarHeight
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton

    Behavior on implicitWidth {
        animation: Appearance.animation.barResize.numberAnimation.createObject(this)
    }

    onClicked: mouse => {
        if (mouse.button === Qt.RightButton)
            Notifications.silent = !Notifications.silent;
    }

    GridLayout {
        id: content
        anchors.centerIn: parent
        columns: root.vertical ? 1 : 2
        columnSpacing: 4
        rowSpacing: 0

        // The drawn bell, not the font glyph: a MaterialSymbol's box is the font's line
        // height, so it sat a few pixels low against the count and the bar's other icons.
        BellIcon {
            id: bell
            Layout.alignment: Qt.AlignCenter
            iconSize: Appearance.font.pixelSize.larger
            color: root.contentColor
            silent: Notifications.silent
        }

        StyledText {
            visible: root.showCount
            Layout.alignment: Qt.AlignCenter
            text: root.unread > 99 ? "99+" : String(root.unread)
            font.pixelSize: root.vertical ? Appearance.font.pixelSize.smaller : Appearance.font.pixelSize.small
            font.weight: Font.Bold
            color: root.contentColor
        }
    }

    PopupLoader {
        active: BarInteraction.enablePopups
            && (BarInteraction.clickToShow || root.containsMouse || held
                || GlobalStates.isBarPopupOpen("notifications", root.screenName))
        sourceComponent: NotificationsPopup {
            hoverTarget: root
        }
    }
}
