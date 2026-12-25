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
 * With `recentIcons` the bell gives way to the apps that notified last.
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
    // Android-like: the recent apps' glyphs stand in for the bell while there are any.
    readonly property bool showRecent: Config.options.bar.notificationButton.recentIcons
        && Notifications.appNameList.length > 0
    readonly property bool showBell: !root.showRecent || Notifications.silent
    readonly property bool showCount: !root.showRecent && !Notifications.silent && root.unread > 0

    readonly property color contentColor: Appearance.colors.colOnLayer1
    // Blank sides at rest, for the bar to space the ink (BarComponent bearings).
    // A glyph's ink keeps about 2 of its 24 units clear on each side.
    readonly property real glyphBearing: Appearance.font.pixelSize.larger / 12
    readonly property real recentBearingEnd: recentLoader.item?.overflowing ? 0 : root.glyphBearing
    readonly property real barBearingLeft: root.showBell ? bell.inkLeft * bell.unit : root.glyphBearing
    readonly property real barBearingRight: root.showRecent ? root.recentBearingEnd
        : root.showCount ? 0 : (24 - bell.inkRight) * bell.unit
    readonly property real barBearingTop: root.showBell ? 2 * bell.unit : root.glyphBearing
    readonly property real barBearingBottom: root.showRecent ? root.recentBearingEnd
        : root.showCount ? 0 : 1 * bell.unit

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
        rowSpacing: root.showRecent ? 4 : 0

        // The drawn bell, not the font glyph: a MaterialSymbol's box is the font's line
        // height, so it sat a few pixels low against the count and the bar's other icons.
        BellIcon {
            id: bell
            visible: root.showBell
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

        Loader {
            id: recentLoader
            visible: active
            active: root.showRecent
            Layout.alignment: Qt.AlignCenter
            sourceComponent: NotificationStatusIcons {
                vertical: root.vertical
                iconSize: Appearance.font.pixelSize.larger
                color: root.contentColor
            }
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
