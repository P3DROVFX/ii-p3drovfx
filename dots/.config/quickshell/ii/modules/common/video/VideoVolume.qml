pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services

Item {
    id: root

    property real volume: 100
    property real volumeMax: 150
    property bool muted: false
    property bool compact: false
    property bool forceExpanded: false
    property int buttonSize: 40
    property int sliderWidth: 96

    signal volumeEdited(real volume)
    signal mutedEdited(bool muted)

    readonly property bool expanded: !root.compact && (root.forceExpanded || hoverHandler.hovered || muteBtn.activeFocus || volSlider.activeFocus || volSlider.pressed)
    property real unfold: root.expanded ? 1.0 : 0.0
    Behavior on unfold {
        enabled: !VideoStyle.reducedMotion
        NumberAnimation {
            duration: VideoStyle.durationDefault
            easing.type: Easing.BezierSpline
            easing.bezierCurve: VideoStyle.curveDefault
        }
    }

    readonly property real effectiveVolume: root.muted ? 0 : Math.max(0, Math.min(root.volumeMax, root.volume))
    readonly property bool boosted: !root.muted && root.effectiveVolume > 100
    readonly property real maxSlotWidth: root.sliderWidth + (root.boosted ? 36 : 8)

    implicitWidth: root.buttonSize + (root.compact ? 0 : Math.round(root.unfold * root.maxSlotWidth))
    implicitHeight: Math.max(root.buttonSize, 36)

    HoverHandler {
        id: hoverHandler
    }

    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => {
            const delta = event.angleDelta.y > 0 ? 5 : -5;
            const next = Math.max(0, Math.min(root.volumeMax, Math.round(root.volume + delta)));
            if (root.muted && delta > 0)
                root.mutedEdited(false);
            root.volumeEdited(next);
            event.accepted = true;
        }
    }

    RowLayout {
        anchors.fill: parent
        spacing: 2

        VideoIconButton {
            id: muteBtn
            size: root.buttonSize
            iconName: (root.muted || root.effectiveVolume <= 0.5)
                ? "volume_off"
                : (root.effectiveVolume < 50 ? "volume_down" : "volume_up")
            tooltipText: (root.muted || root.effectiveVolume <= 0.5)
                ? Translation.tr("Unmute (M)")
                : Translation.tr("Mute (M)")
            onClicked: root.mutedEdited(!root.muted)
        }

        Item {
            id: sliderSlot
            visible: !root.compact
            Layout.preferredWidth: Math.round(root.unfold * root.maxSlotWidth)
            Layout.fillHeight: true
            clip: root.unfold < 0.999
            opacity: root.unfold

            StyledSlider {
                id: volSlider
                anchors.left: parent.left
                anchors.leftMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                width: root.sliderWidth
                height: Math.max(34, parent.height)
                configuration: StyledSlider.Configuration.XS
                from: 0
                to: Math.max(1, root.volumeMax)
                stepSize: 1
                stopIndicatorValues: []
                dividerValues: root.volumeMax > 100 ? [100] : []
                highlightColor: root.boosted ? VideoStyle.colTertiary : VideoStyle.colPrimary
                trackColor: VideoStyle.colTrack
                handleColor: root.boosted ? VideoStyle.colTertiary : VideoStyle.colPrimary
                usePercentTooltip: false
                tooltipContent: Math.round(volSlider.value) + "%"

                Accessible.role: Accessible.Slider
                Accessible.name: Translation.tr("Volume")

                Binding {
                    target: volSlider
                    property: "value"
                    value: root.effectiveVolume
                    when: !volSlider.pressed
                }

                onMoved: {
                    const next = Math.round(volSlider.value);
                    if (root.muted && next > 0)
                        root.mutedEdited(false);
                    root.volumeEdited(next);
                }

                Keys.onLeftPressed: event => {
                    root.volumeEdited(Math.max(0, Math.round(root.volume - 5)));
                    event.accepted = true;
                }
                Keys.onRightPressed: event => {
                    if (root.muted)
                        root.mutedEdited(false);
                    root.volumeEdited(Math.min(root.volumeMax, Math.round(root.volume + 5)));
                    event.accepted = true;
                }
            }

            StyledText {
                visible: opacity > 0.01
                opacity: root.boosted ? 1.0 : 0.0
                scale: VideoStyle.reducedMotion ? 1.0 : (root.boosted ? 1.0 : 0.85)
                anchors.left: volSlider.right
                anchors.leftMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                text: String(Math.round(root.effectiveVolume))
                font.family: VideoStyle.family
                font.pixelSize: 13
                font.variableAxes: VideoStyle.axesDigits
                color: VideoStyle.colTertiary

                Behavior on opacity {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation {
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
        }
    }
}
