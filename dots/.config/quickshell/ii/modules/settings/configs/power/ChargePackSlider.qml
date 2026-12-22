import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * The pack lying on its side, cut in two by the charge limit: what the charger fills on the
 * left (with the live level in it), what stays spare on the right, and the M3E slider bar
 * between them. Press anywhere or drag; `committed` fires once, on release.
 */
Item {
    id: root

    property int limit: 100     // 100 = no limit
    property int level: 0       // live charge, %
    property int resumeAt: -1   // recharge point, -1 hides it
    property bool editable: true
    property var snap: value => Math.round(value)

    signal committed(int value)

    // the value under the hand, for the pane's subtitle and the digits
    property int dragValue: -1
    readonly property bool dragging: root.dragValue >= 0
    readonly property int shown: root.dragging ? root.dragValue : root.limit
    readonly property bool engaged: root.editable && (hover.hovered || root.dragging || root.activeFocus)

    readonly property real packW: width - nub.width - 4
    readonly property real packH: 132
    readonly property real gapW: 6
    readonly property real barW: 6
    // Follows the hand directly; eases to values that come from elsewhere
    property real cut: root.packW * root.shown / 100
    Behavior on cut {
        enabled: !root.dragging
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    implicitHeight: 34 + root.packH + 24
    opacity: root.editable ? 1 : 0.6
    activeFocusOnTab: root.editable

    function nudge(by) {
        const next = root.snap(Math.max(0, Math.min(100, root.shown + by)));
        if (next !== root.shown)
            root.dragValue = next;
        keyCommit.restart();
    }
    Keys.onLeftPressed: root.nudge(-5)
    Keys.onRightPressed: root.nudge(5)
    Timer {
        id: keyCommit
        interval: 500
        onTriggered: root.release()
    }

    function release() {
        const value = root.dragValue;
        if (value >= 0 && value !== root.limit)
            root.committed(value);
        root.dragValue = -1;
    }

    Item {
        id: pack
        y: 34
        width: root.packW
        height: root.packH

        readonly property bool whole: root.shown >= 100
        readonly property real leftW: pack.whole ? width : Math.max(0, root.cut - root.gapW - root.barW / 2)

        // ── what the charger fills ──
        Rectangle {
            id: usable
            width: pack.leftW
            height: parent.height
            radius: Appearance.rounding.large
            topRightRadius: pack.whole ? Appearance.rounding.large : Appearance.rounding.verysmall
            bottomRightRadius: topRightRadius
            color: Appearance.colors.colLayer2

            Rectangle {
                readonly property real wanted: root.packW * root.level / 100
                width: Math.max(Math.min(parent.radius, parent.width), Math.min(parent.width, wanted))
                height: parent.height
                radius: Appearance.rounding.large
                topRightRadius: wanted >= parent.width ? parent.topRightRadius : Appearance.rounding.verysmall
                bottomRightRadius: topRightRadius
                color: Appearance.colors.colPrimaryContainer
            }
        }

        // ── what stays spare; charge already above the limit shows through ──
        Rectangle {
            x: root.cut + root.barW / 2 + root.gapW
            width: Math.max(0, parent.width - x)
            height: parent.height
            visible: !pack.whole && width > 0
            radius: Math.min(Appearance.rounding.large, width / 2)
            topLeftRadius: Appearance.rounding.verysmall
            bottomLeftRadius: Appearance.rounding.verysmall
            color: Appearance.colors.colSecondaryContainer

            Rectangle {
                width: Math.max(0, Math.min(parent.width, root.packW * root.level / 100 - parent.x))
                height: parent.height
                visible: width > 0
                radius: Math.min(width, parent.radius)
                topLeftRadius: parent.topLeftRadius
                bottomLeftRadius: parent.bottomLeftRadius
                topRightRadius: root.level >= 100 ? parent.radius : Appearance.rounding.verysmall
                bottomRightRadius: topRightRadius
                color: Appearance.colors.colTertiaryContainer
            }

            MaterialSymbol {
                anchors.centerIn: parent
                visible: parent.width >= 48
                text: "eco"
                fill: 1
                iconSize: Appearance.font.pixelSize.huge
                color: root.level > (root.shown + 100) / 2 ? Appearance.colors.colOnTertiaryContainer : Appearance.colors.colOnSecondaryContainer
            }
        }

        // ── recharge point ──
        Rectangle {
            visible: root.resumeAt > 0 && !pack.whole && !root.dragging && x + width < pack.leftW
            x: root.packW * root.resumeAt / 100
            anchors.verticalCenter: parent.verticalCenter
            width: 4
            height: parent.height * 0.36
            radius: 2
            color: Appearance.colors.colTertiary
        }

        // ── live level ──
        Rectangle {
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.margins: 14
            visible: pack.leftW > width + 28
            height: 30
            width: levelRow.implicitWidth + 20
            radius: height / 2
            color: Appearance.colors.colSurfaceContainerHigh
            Row {
                id: levelRow
                anchors.centerIn: parent
                spacing: 4
                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Battery.isCharging ? "bolt" : (Battery.onAc ? "power" : "battery_android_full")
                    fill: 1
                    iconSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnSurface
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Translation.tr("%1 % now").arg(root.level)
                    font.pixelSize: Appearance.font.pixelSize.smaller
                    font.weight: Font.DemiBold
                    color: Appearance.colors.colOnSurface
                }
            }
        }
    }

    // the terminal
    Rectangle {
        id: nub
        anchors.right: parent.right
        y: pack.y + (pack.height - height) / 2
        width: 10
        height: pack.height * 0.4
        radius: Appearance.rounding.verysmall
        topLeftRadius: 2
        bottomLeftRadius: 2
        color: pack.whole && root.level >= 100 ? Appearance.colors.colPrimaryContainer
            : pack.whole ? Appearance.colors.colLayer2 : Appearance.colors.colSecondaryContainer
    }

    // ── the bar between the two halves, taller than the pack ──
    Rectangle {
        id: bar
        width: dragArea.pressed ? 4 : root.barW
        height: pack.height + 16
        x: Math.min(root.packW - width, root.cut - width / 2)
        y: pack.y - 8
        radius: width / 2
        color: Appearance.colors.colPrimary
        Behavior on width { animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this) }
    }

    // value pill on top of the bar
    Rectangle {
        height: 26
        width: pillText.implicitWidth + 18
        radius: height / 2
        x: Math.max(0, Math.min(root.width - width, root.cut - width / 2))
        y: 0
        color: root.engaged ? Appearance.colors.colPrimary : Appearance.colors.colPrimaryContainer
        Behavior on color { animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this) }
        StyledText {
            id: pillText
            anchors.centerIn: parent
            text: root.shown >= 100 ? Translation.tr("No limit") : Translation.tr("Stops at %1 %").arg(root.shown)
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.Bold
            color: root.engaged ? Appearance.colors.colOnPrimary : Appearance.colors.colOnPrimaryContainer
        }
    }

    // ── scale ──
    Repeater {
        model: [0, 25, 50, 75, 100]
        delegate: StyledText {
            required property int modelData
            x: Math.max(0, Math.min(root.packW - width, root.packW * modelData / 100 - width / 2))
            y: root.height - height
            text: `${modelData}`
            font.pixelSize: Appearance.font.pixelSize.smallest
            color: Appearance.colors.colSubtext
        }
    }

    HoverHandler {
        id: hover
        enabled: root.editable
        cursorShape: Qt.SizeHorCursor
    }
    MouseArea {
        id: dragArea
        x: 0
        y: pack.y - 8
        width: root.packW
        height: pack.height + 16
        enabled: root.editable
        preventStealing: true
        function follow(px) {
            root.dragValue = root.snap(Math.max(0, Math.min(100, px / root.packW * 100)));
        }
        onPressed: mouse => {
            keyCommit.stop();
            follow(mouse.x);
        }
        onPositionChanged: mouse => { if (pressed) follow(mouse.x); }
        onReleased: root.release()
        onCanceled: root.dragValue = -1
    }
}
