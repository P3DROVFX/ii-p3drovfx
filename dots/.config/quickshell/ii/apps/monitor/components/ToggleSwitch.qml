import QtQuick
import qs.monitor

/// The 52x32 toggle switch from the prototype, padded to a 44 px tap target.
Item {
    id: root
    property bool checked: false
    property string label: ""
    property color trackOn: MonitorStyle.p
    property color trackOff: MonitorStyle.hst
    property color thumbOn: MonitorStyle.onp
    property color thumbOff: MonitorStyle.sub
    signal toggled(bool checked)

    implicitWidth: 52
    implicitHeight: 44
    activeFocusOnTab: true

    Accessible.role: Accessible.CheckBox
    Accessible.name: root.label
    Accessible.checked: root.checked
    Accessible.onToggleAction: root.toggled(!root.checked)
    Keys.onReturnPressed: root.toggled(!root.checked)
    Keys.onSpacePressed: root.toggled(!root.checked)

    Rectangle {
        id: track
        anchors.centerIn: parent
        width: 52
        height: 32
        radius: 16
        color: root.checked ? root.trackOn : root.trackOff

        Behavior on color {
            enabled: !MonitorStyle.still
            ColorAnimation { duration: MonitorStyle.fast }
        }

        Rectangle {
            id: thumb
            anchors.verticalCenter: parent.verticalCenter
            width: root.checked ? 24 : 16
            height: root.checked ? 24 : 16
            radius: width / 2
            x: root.checked ? parent.width - 4 - width : 8
            color: root.checked ? root.thumbOn : root.thumbOff

            Behavior on x {
                enabled: !MonitorStyle.still
                NumberAnimation {
                    duration: MonitorStyle.fast
                    easing.type: Easing.OutBack
                    easing.overshoot: 1.2
                }
            }
            Behavior on width {
                enabled: !MonitorStyle.still
                NumberAnimation {
                    duration: MonitorStyle.fast
                    easing.type: Easing.OutBack
                    easing.overshoot: 1.2
                }
            }
            Behavior on height {
                enabled: !MonitorStyle.still
                NumberAnimation {
                    duration: MonitorStyle.fast
                    easing.type: Easing.OutBack
                    easing.overshoot: 1.2
                }
            }
            Behavior on color {
                enabled: !MonitorStyle.still
                ColorAnimation { duration: MonitorStyle.fast }
            }
        }
    }

    // Keyboard focus only: a click does not leave a ring behind.
    Rectangle {
        anchors.fill: track
        anchors.margins: -3
        visible: root.activeFocus && root.focusReason !== Qt.MouseFocusReason
        color: "transparent"
        border.width: 3
        border.color: MonitorStyle.t
        radius: 19
    }

    HoverHandler {
        cursorShape: Qt.PointingHandCursor
    }
    TapHandler {
        gesturePolicy: TapHandler.ReleaseWithinBounds
        onTapped: root.toggled(!root.checked)
    }
}
