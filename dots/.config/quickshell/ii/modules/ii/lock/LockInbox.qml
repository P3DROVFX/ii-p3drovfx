pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Services.Notifications
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * The notification list a lock style opens. It draws LockNotifications' items, so the filters,
 * the privacy mode and the limit are the ones of every other layout, and like there it is read
 * only: no actions, no dismissal.
 */
Flickable {
    id: root

    required property var notifications
    property real s: 1
    property real maxHeight: Infinity
    readonly property var items: root.notifications?.displayItems ?? []

    height: Math.min(root.maxHeight, contentHeight)
    contentWidth: width
    contentHeight: list.implicitHeight
    clip: contentHeight > height
    interactive: clip
    boundsBehavior: Flickable.StopAtBounds
    flickableDirection: Flickable.VerticalFlick

    function counted(count) {
        return count === 1 ? Translation.tr("1 new notification") : Translation.tr("%1 new notifications").arg(count);
    }
    function stamp(time) {
        const date = new Date(time);
        return date.toDateString() === DateTime.clock.date.toDateString()
            ? AtAGlanceService.formatTime(date) : NotificationUtils.getFriendlyNotifTimeString(time);
    }

    ColumnLayout {
        id: list
        width: root.width
        spacing: 6.4 * root.s

        Repeater {
            // By position: a new notification rewrites the cards instead of building them all again.
            model: ScriptModel { values: Array.from({ length: root.items.length }, (_, i) => i) }
            delegate: Rectangle {
                id: card
                required property int index
                readonly property var modelData: root.items[card.index] ?? ({})
                readonly property var notif: modelData.notif ?? null
                readonly property var group: modelData.group ?? null
                readonly property bool first: index === 0
                readonly property bool last: index === root.items.length - 1
                readonly property string title: notif ? (notif.summary || notif.appName)
                    : group ? group.appName
                    : modelData.kind === "countPill" ? root.counted(root.notifications.redactedRest.length)
                    : Translation.tr("+%1 more").arg(root.notifications.overflowCount)
                readonly property string detail: notif ? notif.body : group ? root.counted(group.count) : ""
                readonly property real outer: Math.min(Appearance.rounding.full, 32 * root.s)
                readonly property real inner: Math.min(Appearance.rounding.full, 8 * root.s)

                Layout.fillWidth: true
                implicitHeight: row.implicitHeight + 30.4 * root.s
                color: Appearance.m3colors.m3surfaceContainer
                // One after the other.
                property real born: Appearance.reducedMotion ? 1 : 0
                SequentialAnimation on born {
                    running: !Appearance.reducedMotion
                    PauseAnimation { duration: Math.min(card.index, 7) * 45 * Appearance.animMultiplier }
                    NumberAnimation {
                        to: 1
                        duration: Appearance.animation.elementMove.duration
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                    }
                }
                opacity: Math.min(1, card.born * 1.5)
                scale: 0.94 + 0.06 * card.born
                transform: Translate { y: (1 - card.born) * 36 * root.s }
                topLeftRadius: first ? outer : inner
                topRightRadius: topLeftRadius
                bottomLeftRadius: last ? outer : inner
                bottomRightRadius: bottomLeftRadius

                RowLayout {
                    id: row
                    anchors {
                        left: parent.left
                        right: parent.right
                        verticalCenter: parent.verticalCenter
                        leftMargin: 15.2 * root.s
                        rightMargin: 22.4 * root.s
                    }
                    spacing: 16 * root.s

                    NotificationAppIcon {
                        visible: card.notif !== null || card.group !== null
                        implicitSize: 56 * root.s
                        appIcon: card.notif?.appIcon ?? card.group?.appIcon ?? ""
                        summary: card.title
                        image: card.notif?.image ?? ""
                        urgency: card.notif?.urgency === NotificationUrgency.Critical.toString()
                            ? NotificationUrgency.Critical : NotificationUrgency.Normal
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.leftMargin: card.notif || card.group ? 0 : 12 * root.s
                        spacing: 0
                        StyledText {
                            Layout.fillWidth: true
                            text: card.title
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            color: Appearance.colors.colOnSurface
                            font.pixelSize: 22.4 * root.s
                            font.variableAxes: ({ "wght": 650, "ROND": 100 })
                        }
                        StyledText {
                            Layout.fillWidth: true
                            visible: text !== ""
                            text: card.detail
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            maximumLineCount: 1
                            color: Appearance.colors.colOnSurfaceVariant
                            font.pixelSize: 18.4 * root.s
                        }
                    }
                    StyledText {
                        readonly property double time: card.notif?.time ?? card.group?.time ?? 0
                        Layout.alignment: Qt.AlignVCenter
                        visible: time > 0
                        text: root.stamp(time)
                        color: Appearance.colors.colOnSurfaceVariant
                        font.pixelSize: 17.6 * root.s
                    }
                }
            }
        }
    }
}
