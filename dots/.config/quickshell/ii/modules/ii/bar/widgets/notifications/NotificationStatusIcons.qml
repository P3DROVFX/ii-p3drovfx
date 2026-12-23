pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common
import qs.services

/**
 * The apps with the most recent notifications, newest first, one glyph each — what Android
 * keeps in its status bar. A dot follows when more apps are waiting than fit.
 */
Grid {
    id: root

    property bool vertical: false
    property real iconSize: 18
    property color color: Appearance.colors.colOnLayer1

    readonly property int maximum: Config.options.bar.notificationButton.recentCount

    columns: root.vertical ? 1 : root.maximum + 1
    spacing: Math.round(root.iconSize * 0.35)
    horizontalItemAlignment: Grid.AlignHCenter
    verticalItemAlignment: Grid.AlignVCenter

    move: Transition {
        animations: [Appearance.animation.elementMoveFast.numberAnimation.createObject(this, { properties: "x,y" })]
    }

    Repeater {
        // Names, not notifications: an app that posts again keeps its glyph and only moves.
        model: ScriptModel {
            values: Notifications.appNameList.slice(0, root.maximum)
        }

        delegate: NotificationGlyph {
            id: glyph
            required property string modelData
            notif: Notifications.groupsByAppName[glyph.modelData]?.notifications.slice(-1)[0] ?? null
            iconSize: root.iconSize
            color: root.color

            property real appear: 0
            scale: glyph.appear
            opacity: Math.min(1, glyph.appear)
            Component.onCompleted: glyph.appear = 1
            Behavior on appear {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
        }
    }

    Rectangle {
        visible: Notifications.appNameList.length > root.maximum
        width: Math.max(3, Math.round(root.iconSize * 0.22))
        height: width
        radius: width / 2
        color: root.color
    }
}
