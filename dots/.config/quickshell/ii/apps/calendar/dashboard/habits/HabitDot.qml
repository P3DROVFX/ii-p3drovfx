import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.calendar.dashboard

/**
 * One day of a habit: done (p), missed (hst), pending (sc), off / future
 * (outline only on the track). Today's dot is a button that checks in.
 */
Item {
    id: root

    property string dotState: "pending"   // done | missed | pending | off | future
    property bool interactive: false
    property real size: 14
    property string dayLabel: ""
    // Rounded square (rows, heatmap) instead of a circle when >= 0.
    property real cornerRadius: -1
    property color colDone: DashboardStyle.p
    property color colMissed: DashboardStyle.hst
    property color colPending: DashboardStyle.sc
    property color colOff: DashboardStyle.tint(DashboardStyle.sc, root.dotState === "future" ? 70 : 40)
    signal toggled()

    implicitWidth: root.size
    implicitHeight: root.size
    Accessible.role: root.interactive ? Accessible.CheckBox : Accessible.Indicator
    Accessible.checkable: root.interactive
    Accessible.checked: root.dotState === "done"
    Accessible.name: root.dayLabel + ": " + (root.dotState === "done" ? Translation.tr("Done")
        : root.dotState === "missed" ? Translation.tr("Missed")
        : root.dotState === "pending" ? Translation.tr("Pending") : Translation.tr("Not scheduled"))

    Rectangle {
        anchors.centerIn: parent
        width: root.size * (mouse.containsMouse && root.interactive ? 1.15 : 1)
        height: width
        radius: root.cornerRadius >= 0 ? root.cornerRadius : width / 2
        color: root.dotState === "done" ? root.colDone
            : root.dotState === "missed" ? root.colMissed
            : root.dotState === "pending" ? root.colPending
            : "transparent"
        opacity: root.dotState === "future" ? 0.55 : 1

        Rectangle {
            anchors.centerIn: parent
            visible: root.dotState === "off" || root.dotState === "future"
            width: root.size - 2
            height: width
            radius: root.cornerRadius >= 0 ? Math.max(0, root.cornerRadius - 1) : width / 2
            color: root.colOff
        }

        Behavior on width {

            enabled: !DashboardStyle.reducedMotion
            animation: DashboardStyle.motionFast.numberAnimation.createObject(this)
        }
        Behavior on color {
            animation: DashboardStyle.motionFast.colorAnimation.createObject(this)
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        anchors.margins: -4
        enabled: root.interactive
        hoverEnabled: root.interactive
        cursorShape: root.interactive ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: root.toggled()
    }

    StyledToolTip {
        extraVisibleCondition: mouse.containsMouse && root.interactive
        text: root.dotState === "done" ? Translation.tr("Undo check-in") : Translation.tr("Check in today")
    }
}
