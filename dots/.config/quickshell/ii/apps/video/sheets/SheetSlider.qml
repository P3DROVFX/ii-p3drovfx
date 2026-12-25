pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services

Rectangle {
    id: root

    property string iconName: ""
    property var iconShape: MaterialShape.Shape.Cookie6Sided
    property string label: ""
    property real from: 0
    property real to: 100
    property real stepSize: 1
    property real value: 0
    property real defaultValue: 0
    property string valueText: String(Math.round(value))
    property bool bipolar: root.from < 0 && root.to > 0

    signal valueEdited(real val)
    signal resetRequested()

    readonly property bool isModified: Math.abs(root.value - root.defaultValue) > 0.001
    readonly property real range: Math.max(0.0001, root.to - root.from)
    readonly property real frac: Math.max(0, Math.min(1, (root.value - root.from) / root.range))
    readonly property real zeroFrac: root.bipolar ? Math.max(0, Math.min(1, (0 - root.from) / root.range)) : 0

    implicitHeight: 80
    radius: VideoStyle.radiusSmall
    color: VideoStyle.colField

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton
        onDoubleClicked: root.resetRequested()
        onPressed: mouse => mouse.accepted = false
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 12
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            spacing: 8

            MaterialShape {
                visible: root.iconName.length > 0
                implicitSize: 28
                shape: root.iconShape
                color: VideoStyle.colPrimaryContainer

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: root.iconName
                    iconSize: 16
                    color: VideoStyle.colOnPrimaryContainer
                }
            }

            StyledText {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: root.label
                font.family: VideoStyle.family
                font.pixelSize: 12
                font.variableAxes: VideoStyle.axesStrong
                color: VideoStyle.colText
            }

            StyledText {
                text: root.valueText
                font.family: VideoStyle.family
                font.pixelSize: 14
                font.variableAxes: VideoStyle.axesDigits
                color: VideoStyle.colSubtext
            }

            VideoIconButton {
                visible: root.isModified
                size: 26
                iconSize: 16
                iconName: "restart_alt"
                tooltipText: Translation.tr("Reset")
                onClicked: root.resetRequested()
            }
        }

        // Custom slider matching VideoSeekBar / VideoVolume look, fully inside card padding
        Item {
            id: trackItem
            Layout.fillWidth: true
            Layout.preferredHeight: 22
            activeFocusOnTab: true

            readonly property real pad: 3
            readonly property real usableW: Math.max(1, width - pad * 2)
            readonly property real handleX: pad + root.frac * usableW
            readonly property real zeroX: pad + root.zeroFrac * usableW

            Accessible.role: Accessible.Slider
            Accessible.name: root.label

            Rectangle {
                id: trackBg
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.leftMargin: trackItem.pad
                anchors.rightMargin: trackItem.pad
                anchors.verticalCenter: parent.verticalCenter
                height: 6
                radius: 3
                color: VideoStyle.colCardTrack

                // Active fill: from neutral zero point when bipolar, otherwise from left
                Rectangle {
                    readonly property real startFrac: root.bipolar ? Math.min(root.zeroFrac, root.frac) : 0
                    readonly property real endFrac: root.bipolar ? Math.max(root.zeroFrac, root.frac) : root.frac
                    x: parent.width * startFrac
                    width: Math.max(0, parent.width * (endFrac - startFrac))
                    height: parent.height
                    radius: 3
                    color: VideoStyle.colPrimary
                }

                // Subtle neutral tick at 0 for bipolar sliders
                Rectangle {
                    visible: root.bipolar && Math.abs(root.value) > 0.001
                    x: Math.round(parent.width * root.zeroFrac - 1)
                    anchors.verticalCenter: parent.verticalCenter
                    width: 2
                    height: 10
                    radius: 1
                    color: VideoStyle.colSubtext
                }
            }

            // Handle kept inside the 22 px trackItem bounds
            Rectangle {
                x: Math.round(trackItem.handleX - width / 2)
                anchors.verticalCenter: parent.verticalCenter
                width: sliderArea.pressed ? 6 : 4
                height: sliderArea.pressed ? 20 : 16
                radius: width / 2
                color: VideoStyle.colPrimary
            }

            MouseArea {
                id: sliderArea
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                function applyAt(mx) {
                    const f = Math.max(0, Math.min(1, (mx - trackItem.pad) / trackItem.usableW));
                    let v = root.from + f * root.range;
                    if (root.stepSize > 0)
                        v = Math.round(v / root.stepSize) * root.stepSize;
                    v = Math.max(root.from, Math.min(root.to, v));
                    root.valueEdited(v);
                }
                onPressed: mouse => applyAt(mouse.x)
                onPositionChanged: mouse => {
                    if (pressed)
                        applyAt(mouse.x);
                }
            }

            Keys.onLeftPressed: event => {
                const v = Math.max(root.from, root.value - (root.stepSize || 1));
                root.valueEdited(v);
                event.accepted = true;
            }
            Keys.onRightPressed: event => {
                const v = Math.min(root.to, root.value + (root.stepSize || 1));
                root.valueEdited(v);
                event.accepted = true;
            }
        }
    }
}
