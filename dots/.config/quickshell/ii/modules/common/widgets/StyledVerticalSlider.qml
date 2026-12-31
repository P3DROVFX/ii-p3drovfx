pragma ComponentBehavior: Bound
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

/**
 * Material 3 Expressive vertical slider: a thick track cut in two by a bar-shaped handle.
 * See https://m3.material.io/components/sliders/overview
 *
 * The icon stays at the top of the track and the number at the bottom, so neither chases the
 * handle: each one only swaps to the other half of the track, and to its colour, when the
 * handle needs the room.
 */
Slider {
    id: root

    property real trackWidth: 40
    property real trackRadius: Appearance.rounding.small
    property real innerRadius: Appearance.rounding.unsharpen
    property real handleLength: trackWidth + 12
    property real handleThickness: 4
    property real handleGap: 6

    /** Fraction the slider stands for. Above 1 (boosted volume) it takes the error colours. */
    property real rawValue: position
    property string materialSymbol: ""
    property real iconSize: 20
    property bool showValueLabel: true
    property string valueText: `${Math.round(root.rawValue * 100)}`
    /** Glide to values set from outside; dragging always follows the pointer. */
    property bool animateValue: true

    readonly property bool over: rawValue > 1.001
    property color highlightColor: over ? Appearance.colors.colErrorContainer : Appearance.colors.colPrimary
    property color highlightContentColor: over ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnPrimary
    property color trackColor: Appearance.colors.colSecondaryContainer
    property color trackContentColor: Appearance.colors.colOnSecondaryContainer
    property color handleColor: over ? Appearance.colors.colError : Appearance.colors.colPrimary

    // The one animated number; both halves, the handle, the icon and the label derive from it.
    property real shownPosition: root.position
    Behavior on shownPosition {
        enabled: root.animateValue && !root.pressed && !Appearance.reducedMotion
        NumberAnimation {
            duration: Appearance.animation.elementMoveFast.duration
            easing.type: Easing.OutCubic
        }
    }

    readonly property real handleY: (1 - shownPosition) * (height - handleThickness)
    readonly property real restHeight: Math.max(0, handleY - handleGap)
    readonly property real fillY: handleY + handleThickness + handleGap
    readonly property real fillHeight: Math.max(0, height - fillY)
    readonly property real contentInset: (trackWidth - iconSize) / 2

    orientation: Qt.Vertical
    from: 0
    to: 1
    padding: 0
    implicitWidth: handleLength
    implicitHeight: 254
    Layout.fillHeight: true

    HoverHandler {
        cursorShape: root.pressed ? Qt.ClosedHandCursor : Qt.PointingHandCursor
    }

    background: Item {
        Rectangle {
            id: rest
            anchors.horizontalCenter: parent.horizontalCenter
            width: root.trackWidth
            height: root.restHeight
            color: root.trackColor
            topLeftRadius: Math.min(root.trackRadius, height)
            topRightRadius: topLeftRadius
            bottomLeftRadius: Math.min(root.innerRadius, height)
            bottomRightRadius: bottomLeftRadius
        }

        Rectangle {
            id: fill
            anchors.horizontalCenter: parent.horizontalCenter
            y: root.fillY
            width: root.trackWidth
            height: root.fillHeight
            color: root.highlightColor
            topLeftRadius: Math.min(root.innerRadius, height)
            topRightRadius: topLeftRadius
            bottomLeftRadius: Math.min(root.trackRadius, height)
            bottomRightRadius: bottomLeftRadius

            Behavior on color {
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
        }

        component TrackContent: Item {
            property bool shown
            anchors.horizontalCenter: parent.horizontalCenter
            opacity: shown ? 1 : 0
            visible: opacity > 0
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
        }

        // ── Icon: top of the free track, or right under the handle once that is too short ──
        readonly property bool iconOnRest: root.restHeight >= root.iconSize + root.contentInset * 1.5

        TrackContent {
            shown: parent.iconOnRest
            y: root.contentInset
            MaterialSymbol {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.materialSymbol
                iconSize: root.iconSize
                fill: 1
                color: root.trackContentColor
            }
        }

        TrackContent {
            shown: !parent.iconOnRest
            y: root.fillY + root.contentInset
            MaterialSymbol {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.materialSymbol
                iconSize: root.iconSize
                fill: 1
                color: root.highlightContentColor
            }
        }

        // ── Number: bottom of the filled track, or right over the handle near zero ──
        readonly property bool labelOnFill: root.fillHeight >= valueOnFill.height + root.contentInset * 1.5

        TrackContent {
            shown: root.showValueLabel && parent.labelOnFill
            y: root.height - root.contentInset - valueOnFill.height
            StyledText {
                id: valueOnFill
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.valueText
                font.family: Appearance.font.family.numbers
                font.pixelSize: Appearance.font.pixelSize.smallie
                font.weight: Font.DemiBold
                color: root.highlightContentColor
            }
        }

        TrackContent {
            shown: root.showValueLabel && !parent.labelOnFill
            y: root.restHeight - root.contentInset - valueOnRest.height
            StyledText {
                id: valueOnRest
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.valueText
                font.family: Appearance.font.family.numbers
                font.pixelSize: Appearance.font.pixelSize.smallie
                font.weight: Font.DemiBold
                color: root.trackContentColor
            }
        }
    }

    // The item keeps its size while the bar inside it thins, so a press never shifts the value.
    handle: Item {
        x: (root.width - width) / 2
        y: root.handleY
        implicitWidth: root.handleLength
        implicitHeight: root.handleThickness

        Rectangle {
            anchors.centerIn: parent
            width: parent.width
            height: root.pressed ? root.handleThickness / 2 : root.handleThickness
            radius: Appearance.rounding.full
            color: root.handleColor

            Behavior on height {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
        }

        StyledToolTip {
            extraVisibleCondition: root.pressed && !root.showValueLabel
            text: root.valueText
            font {
                family: Appearance.font.family.numbers
                variableAxes: Appearance.font.variableAxes.numbers
            }
        }
    }
}
