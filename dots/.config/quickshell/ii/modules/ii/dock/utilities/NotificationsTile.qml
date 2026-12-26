import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.functions
import qs.modules.ii.bar.widgets.notifications
import qs.modules.ii.clock.components

/**
 * Notifications. Square: a bell on a cookie; with something unread the shape bursts, turns
 * primary and holds how many (or the glyph of the app that wrote last, with the count on a
 * pip). Wide: that app's glyph, its last notification and when it came. The panel is the
 * bar's notification center; opening it marks everything read, as in the bar.
 */
UtilityTile {
    id: tile

    plated: true

    readonly property var cfg: Config.options.dock.utilities.notifications
    readonly property bool silent: Notifications.silent
    readonly property int unread: Notifications.unread
    readonly property bool fresh: tile.unread > 0 && !tile.silent
    readonly property int count: Notifications.list?.length ?? 0
    readonly property string unreadText: tile.unread > 99 ? "99+" : String(tile.unread)
    readonly property var latest: tile.count > 0
        ? (Notifications.groupsByAppName[Notifications.appNameList[0]]?.notifications.slice(-1)[0] ?? null) : null
    readonly property string bell: tile.silent ? "notifications_paused" : "notifications"
    // Not in the previews of Settings: the glyph's effects outlive a destroyed window.
    readonly property bool showApp: tile.live && tile.latest !== null && !tile.silent
        && (tile.wide || (tile.fresh && tile.cfg.appIcon))
    readonly property string age: {
        DateTime.clock.minutes; // the text ages with the clock
        return tile.latest ? NotificationUtils.getFriendlyNotifTimeString(tile.latest.time) : "";
    }

    readonly property bool panelOpen: tile.host?.panelOpen ?? false
    // What arrives while the panel shows is read too; a timer, since `unread` cannot be
    // written from its own change.
    Timer {
        interval: 0
        running: tile.panelOpen && tile.unread > 0
        onTriggered: Notifications.markAllRead()
    }

    tooltipText: tile.silent ? Translation.tr("Notifications · Do Not Disturb")
        : tile.unread > 0 ? Translation.tr("Notifications · %1 unread").arg(tile.unread)
        : Translation.tr("Notifications")
    panelSubtitle: tile.silent ? Translation.tr("Do Not Disturb")
        : tile.count > 0 ? "" : Translation.tr("Nothing new") // the list says how many
    // The list's own width, plus the card's padding (DockUtilityWidget takes it back).
    panelWidth: Appearance.sizes.sidebarWidth - Appearance.sizes.hyprlandGapsOut * 2 - 20 + 16
    menuActions: [
        {
            id: "silent",
            icon: tile.silent ? "notifications_active" : "notifications_paused",
            text: tile.silent ? Translation.tr("Turn off Do Not Disturb") : Translation.tr("Do Not Disturb")
        },
        { id: "read", icon: "done_all", text: Translation.tr("Mark all as read"), visible: tile.unread > 0 },
        { id: "clear", icon: "delete_sweep", text: Translation.tr("Clear all"), visible: tile.count > 0 }
    ]
    function menuAction(actionId) {
        if (actionId === "silent")
            Notifications.silent = !Notifications.silent;
        else if (actionId === "read")
            Notifications.markAllRead();
        else if (actionId === "clear")
            Notifications.discardAllNotifications();
    }

    // The shape with what it holds; both faces use it.
    component Badge: Item {
        id: badge
        property bool outlined: false
        property bool counts: false
        readonly property color ink: tile.fresh ? tile.primaryInk : tile.theme.ink(ClockStyle.colOnSecondaryContainer)

        TileBadge {
            anchors.fill: parent
            outlined: badge.outlined
            renderScale: tile.renderScale
            shapeName: tile.widgetShape
            shape: tile.fresh ? MaterialShape.Shape.SoftBurst : MaterialShape.Shape.Cookie7Sided
            color: tile.fresh ? tile.primary : tile.theme.plate(ClockStyle.colSecondaryContainer)
            colSymbol: badge.ink
            text: tile.showApp || number.visible ? "" : tile.bell
            iconScale: 0.52
        }
        TileValue {
            id: number
            anchors.centerIn: parent
            visible: badge.counts && tile.fresh && !tile.showApp
            text: tile.unreadText
            color: badge.ink
            font.pixelSize: Math.round(badge.height * (text.length > 2 ? 0.34 : 0.46))
        }
        // Drawn at the lens's size and scaled back, as the shapes are.
        Loader {
            anchors.centerIn: parent
            active: tile.showApp
            scale: 1 / tile.renderScale
            sourceComponent: NotificationGlyph {
                notif: tile.latest
                iconSize: Math.round(badge.height * 0.5 * tile.renderScale)
                color: badge.ink
            }
        }
    }

    // ── Square ──────────────────────────────────────────────────────────
    Badge {
        id: squareBadge
        anchors.centerIn: parent
        visible: !tile.wide
        width: tile.plateSize(0.84)
        outlined: tile.outlined
        height: width
        counts: true
    }

    // ── Wide ────────────────────────────────────────────────────────────
    RowLayout {
        anchors.fill: parent
        anchors.margins: tile.pad
        anchors.rightMargin: tile.pad * 2
        visible: tile.wide
        spacing: tile.pad * 1.5

        Badge {
            implicitWidth: tile.badgeSize
            implicitHeight: tile.badgeSize
        }
        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 0
            TileText {
                Layout.fillWidth: true
                text: tile.silent ? Translation.tr("Do Not Disturb")
                    : tile.latest ? (tile.latest.summary || tile.latest.appName) : Translation.tr("Nothing new")
                textFormat: Text.PlainText
                color: tile.contentColor
                font.pixelSize: Math.round(tile.height * 0.27)
                font.weight: Font.DemiBold
                elide: Text.ElideRight
                maximumLineCount: 1
            }
            TileCaption {
                Layout.fillWidth: true
                text: tile.silent || !tile.latest ? Translation.tr("%1 notifications").arg(tile.count)
                    : [tile.latest.appName, tile.age].filter(part => part).join(" · ")
                textFormat: Text.PlainText
                color: tile.captionColor
                font.pixelSize: tile.captionSize
            }
        }
        TileValue {
            visible: tile.fresh
            text: tile.unreadText
            color: tile.primary
            font.pixelSize: tile.valueSize
        }
    }

    // How many, when the square shows the app instead.
    Rectangle {
        visible: !tile.wide && tile.showApp
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Math.round(tile.side * 0.04)
        height: Math.round(tile.side * 0.34)
        width: Math.max(height, pip.implicitWidth + Math.round(height * 0.5))
        radius: height / 2
        color: tile.tertiary
        TileValue {
            id: pip
            anchors.centerIn: parent
            text: tile.unreadText
            color: tile.tertiaryInk
            font.pixelSize: Math.round(parent.height * 0.72)
        }
    }
}
