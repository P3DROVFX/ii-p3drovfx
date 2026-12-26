pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import qs.modules.common.video
import qs.modules.common.widgets

// M3 pill button: icon and label form one centered group, 8 px apart, 16 px side padding.
AbstractButton {
    id: root

    property string label: ""
    property string iconName: ""
    property int iconSize: 18
    property int iconFill: 0
    property int pixelSize: 13
    property int sidePad: 16
    property int iconSpacing: 8
    // "primary" | "tonal" | "field" | "danger"
    property string kind: "tonal"
    property bool morphOnPress: false
    property bool _ready: false

    implicitHeight: 38
    implicitWidth: Math.max(implicitHeight, group.implicitWidth + root.sidePad * 2)
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    scale: root.down ? 0.95 : (root.hovered ? 1.02 : 1.0)

    Component.onCompleted: Qt.callLater(function () { root._ready = true; })

    Behavior on scale {
        enabled: root._ready && !VideoStyle.reducedMotion
        NumberAnimation {
            duration: VideoStyle.durationSmall
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveSmall
        }
    }

    readonly property color fgColor: {
        if (root.kind === "primary")
            return VideoStyle.colOnPrimary;
        if (root.kind === "danger")
            return root.hovered ? VideoStyle.colOnError : VideoStyle.colOnErrorContainer;
        if (root.kind === "field")
            return VideoStyle.colText;
        return VideoStyle.colOnSecondaryContainer;
    }

    background: Rectangle {
        radius: (root.down || (root.morphOnPress && root.kind === "tonal"))
            ? VideoStyle.activeSquare(height)
            : VideoStyle.pill(height)
        color: {
            if (root.kind === "primary") {
                if (root.down) return VideoStyle.colPrimaryActive;
                if (root.hovered || root.activeFocus) return VideoStyle.colPrimaryHover;
                return VideoStyle.colPrimary;
            }
            if (root.kind === "danger")
                return root.hovered ? VideoStyle.colError : VideoStyle.colErrorContainer;
            if (root.kind === "field")
                return (root.down || root.hovered || root.activeFocus) ? VideoStyle.colFieldHover : VideoStyle.colField;
            if (root.down) return VideoStyle.colSecondaryContainerActive;
            if (root.hovered || root.activeFocus) return VideoStyle.colSecondaryContainerHover;
            return VideoStyle.colSecondaryContainer;
        }

        Behavior on color {
            enabled: root._ready && !VideoStyle.reducedMotion
            ColorAnimation {
                duration: VideoStyle.durationFast
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveFast
            }
        }
        Behavior on radius {
            enabled: root._ready && !VideoStyle.reducedMotion
            NumberAnimation {
                duration: VideoStyle.durationSmall
                easing.type: Easing.BezierSpline
                easing.bezierCurve: VideoStyle.curveSmall
            }
        }
    }

    contentItem: Item {
        implicitWidth: group.implicitWidth
        implicitHeight: group.implicitHeight

        Row {
            id: group
            anchors.centerIn: parent
            spacing: root.iconName.length > 0 && root.label.length > 0 ? root.iconSpacing : 0

            MaterialSymbol {
                visible: root.iconName.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: root.iconName
                iconSize: root.iconSize
                fill: root.iconFill
                color: root.fgColor
            }

            StyledText {
                visible: root.label.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: root.label
                font.family: VideoStyle.family
                font.pixelSize: root.pixelSize
                font.variableAxes: VideoStyle.axesStrong
                color: root.fgColor
            }
        }
    }

    HoverHandler {
        cursorShape: root.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
    }
}
