pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.video
import qs.modules.common.widgets

// Connected equal-width segmented button row (M3E grouped shape).
RowLayout {
    id: root

    property var options: []      // array of { value, label } or primitive strings/numbers
    property var currentValue: ""
    property real segmentHeight: 36

    signal selected(var value)

    spacing: 3

    Repeater {
        model: root.options

        AbstractButton {
            id: seg
            required property var modelData
            required property int index
            readonly property var itemVal: (modelData !== null && typeof modelData === "object" && modelData.value !== undefined)
                ? modelData.value
                : (modelData !== null && typeof modelData === "object" && modelData.id !== undefined ? modelData.id : modelData)
            readonly property string itemLabel: (modelData !== null && typeof modelData === "object" && modelData.label !== undefined)
                ? String(modelData.label)
                : String(modelData)
            readonly property bool isCurrent: {
                if (typeof itemVal === "number" && typeof root.currentValue === "number")
                    return Math.abs(itemVal - root.currentValue) < 0.02;
                return String(itemVal) === String(root.currentValue);
            }
            readonly property bool isFirst: index === 0
            readonly property bool isLast: index === root.options.length - 1

            Layout.fillWidth: true
            Layout.preferredWidth: 1
            Layout.minimumWidth: 0
            implicitHeight: root.segmentHeight
            hoverEnabled: true
            focusPolicy: Qt.TabFocus
            onClicked: root.selected(seg.itemVal)

            HoverHandler {
                cursorShape: seg.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            }

            background: Rectangle {
                readonly property real outerR: VideoStyle.pill(height)
                readonly property real innerR: VideoStyle.roundingScale === 0 ? 0 : 6
                topLeftRadius: seg.isCurrent || seg.isFirst ? outerR : innerR
                bottomLeftRadius: seg.isCurrent || seg.isFirst ? outerR : innerR
                topRightRadius: seg.isCurrent || seg.isLast ? outerR : innerR
                bottomRightRadius: seg.isCurrent || seg.isLast ? outerR : innerR
                color: seg.isCurrent
                    ? (seg.down ? VideoStyle.colSecondaryContainerActive : (seg.hovered ? VideoStyle.colSecondaryContainerHover : VideoStyle.colSecondaryContainer))
                    : (seg.down ? VideoStyle.colFieldHover : (seg.hovered ? VideoStyle.colFieldHover : VideoStyle.colField))
                scale: VideoStyle.reducedMotion ? 1.0 : (seg.down ? 0.96 : 1.0)

                Behavior on topLeftRadius {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationDefault
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveDefault
                    }
                }
                Behavior on bottomLeftRadius {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationDefault
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveDefault
                    }
                }
                Behavior on topRightRadius {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationDefault
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveDefault
                    }
                }
                Behavior on bottomRightRadius {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationDefault
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveDefault
                    }
                }
                Behavior on color {
                    enabled: !VideoStyle.reducedMotion
                    ColorAnimation {
                        duration: VideoStyle.durationFast
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveFast
                    }
                }
                Behavior on scale {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationSmall
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveSmall
                    }
                }
            }

            contentItem: StyledText {
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                leftPadding: 4
                rightPadding: 4
                elide: Text.ElideRight
                text: seg.itemLabel
                font.family: VideoStyle.family
                font.pixelSize: 12
                font.variableAxes: seg.isCurrent ? VideoStyle.axesStrong : VideoStyle.axesText
                color: seg.isCurrent ? VideoStyle.colOnSecondaryContainer : VideoStyle.colText
            }
        }
    }
}
