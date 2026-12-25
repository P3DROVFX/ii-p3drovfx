import QtQuick
import qs.monitor

/**
 * A surface with a radius per corner that moves: every card, row and button of the app.
 * `radii` is [topLeft, topRight, bottomRight, bottomLeft] or one number (MonitorShapes.columnRadii
 * and rowRadii make the dynamic ones). With `clickable` it reacts to the pointer and the keyboard and emits
 * clicked(); a list row turns into a pill while pressed, a big card (`lift`) rounds more on hover.
 */
Rectangle {
    id: root
    property var radii: MonitorStyle.radiusCard
    property color base: MonitorStyle.l1
    property bool clickable: false
    // Ranked delegates may change owner between press and release.
    property int activationPid: 0
    property bool lift: false
    property bool tinted: true // changes colour under the pointer
    property string label: ""  // for screen readers
    readonly property bool hovered: hover.hovered
    readonly property bool pressed: tap.pressed
    signal clicked

    function corner(i: int): real {
        if (root.clickable && root.lift && (root.hovered || root.pressed))
            return MonitorStyle.radiusHero;
        if (root.clickable && !root.lift && root.pressed)
            return Math.min(23, root.height / 2);
        const r = Array.isArray(root.radii) || typeof root.radii === "object" ? root.radii[i] : root.radii;
        return Math.min(r, root.height / 2);
    }
    topLeftRadius: root.corner(0)
    topRightRadius: root.corner(1)
    bottomRightRadius: root.corner(2)
    bottomLeftRadius: root.corner(3)
    color: root.clickable && root.tinted && root.hovered ? MonitorStyle.hover(root.base) : root.base
    activeFocusOnTab: root.clickable

    Accessible.role: root.clickable ? Accessible.Button : Accessible.Pane
    Accessible.name: root.label
    Accessible.onPressAction: root.clicked()
    Keys.onEnterPressed: if (root.clickable) root.clicked()
    Keys.onReturnPressed: if (root.clickable) root.clicked()
    Keys.onSpacePressed: if (root.clickable) root.clicked()

    component Corner: NumberAnimation {
        duration: MonitorStyle.fast
        easing.type: Easing.OutBack
        easing.overshoot: 1.4
    }
    Behavior on topLeftRadius { enabled: !MonitorStyle.still; Corner {} }
    Behavior on topRightRadius { enabled: !MonitorStyle.still; Corner {} }
    Behavior on bottomRightRadius { enabled: !MonitorStyle.still; Corner {} }
    Behavior on bottomLeftRadius { enabled: !MonitorStyle.still; Corner {} }
    Behavior on color { enabled: !MonitorStyle.still; ColorAnimation { duration: MonitorStyle.fast } }

    HoverHandler {
        id: hover
        enabled: root.clickable
        cursorShape: root.clickable ? Qt.PointingHandCursor : Qt.ArrowCursor
    }
    TapHandler {
        id: tap
        enabled: root.clickable
        gesturePolicy: TapHandler.ReleaseWithinBounds
        property int pressedPid: 0
        onPressedChanged: if (pressed) pressedPid = root.activationPid
        onTapped: if (pressedPid === root.activationPid) root.clicked()
    }
    // Keyboard focus only: a click does not leave a ring behind.
    Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        z: 1 // above what a row draws in it
        visible: root.activeFocus && root.focusReason !== Qt.MouseFocusReason
        color: "transparent"
        border.width: 3
        border.color: MonitorStyle.t
        topLeftRadius: root.topLeftRadius
        topRightRadius: root.topRightRadius
        bottomRightRadius: root.bottomRightRadius
        bottomLeftRadius: root.bottomLeftRadius
    }
}
