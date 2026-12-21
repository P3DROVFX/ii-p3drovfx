pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.popups.clock

/**
 * Default date widget — the classic fraction mark: day above the diagonal,
 * month below it.
 *
 * The original lived in `verticalBar/VerticalDateWidget.qml` and hardcoded the
 * vertical bar's width, so the horizontal bar rendered a 44px-wide slot around
 * a 24px glyph. This one measures itself per orientation and keeps the drawing
 * identical.
 */
Item {
    id: root

    property bool vertical: false

    readonly property string dayPart: DateTime.dayOfMonthPadded
    readonly property string monthPart: DateTime.monthNumberPadded

    // Tight: the side inset is the bar's (BarWidgetRegistry.widgetInset).
    implicitWidth: root.vertical ? Appearance.sizes.verticalBarWidth : content.implicitWidth
    implicitHeight: root.vertical ? content.implicitHeight : Appearance.sizes.baseBarHeight
    // Blank ends along a vertical bar (text line spacing above/below the ink).
    readonly property real barBearingTop: Appearance.font.pixelSize.small * 0.2
    readonly property real barBearingBottom: barBearingTop

    Item {
        // Boundaries for the date numbers. Kept slightly taller than wide so
        // the diagonal reads as a fraction bar and never as a square.
        id: content
        anchors.centerIn: parent
        implicitWidth: 24
        implicitHeight: 30

        Shape {
            id: diagonalLine
            property real padding: 4
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer

            ShapePath {
                strokeWidth: 1.2
                strokeColor: Appearance.colors.colSubtext
                fillColor: "transparent"
                startX: content.width - diagonalLine.padding
                startY: diagonalLine.padding

                PathLine {
                    x: diagonalLine.padding
                    y: content.height - diagonalLine.padding
                }
            }
        }

        StyledText {
            id: dayText
            anchors {
                top: parent.top
                left: parent.left
            }
            font.pixelSize: 13
            color: Appearance.colors.colOnLayer1
            text: root.dayPart
        }

        StyledText {
            id: monthText
            anchors {
                bottom: parent.bottom
                right: parent.right
            }
            font.pixelSize: 13
            color: Appearance.colors.colOnLayer1
            text: root.monthPart
        }
    }

    MouseArea {
        id: dateMouseArea
        anchors.fill: parent
        hoverEnabled: !BarInteraction.clickToShow

        // Lazy: popup controller is only built on approach (same as ExpressiveSports).
        PopupLoader {
            active: BarInteraction.enablePopups
                && (BarInteraction.clickToShow || dateMouseArea.containsMouse || held)
            sourceComponent: ClockWidgetPopup {
                compact: Config.options.bar.tooltips.compactPopups
                hoverTarget: dateMouseArea
            }
        }
    }
}
