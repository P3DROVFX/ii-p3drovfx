pragma ComponentBehavior: Bound

import QtQuick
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

    readonly property bool expanded: !root.compact && (root.forceExpanded || hoverHandler.hovered || muteBtn.activeFocus || sliderFocus.activeFocus || sliderArea.pressed)
    property real unfold: root.expanded ? 1.0 : 0.0
    Behavior on unfold {
        enabled: !VideoStyle.reducedMotion
        NumberAnimation {
            duration: VideoStyle.durationFast
            easing.type: VideoStyle.motionFast.type
            easing.bezierCurve: VideoStyle.curveFast
        }
    }

    readonly property real effectiveVolume: root.muted ? 0 : Math.max(0, Math.min(root.volumeMax, root.volume))
    readonly property bool boosted: !root.muted && root.effectiveVolume > 100
    readonly property real baseFrac: Math.min(1.0, root.effectiveVolume / 100.0)
    readonly property real totalFrac: root.volumeMax > 0 ? Math.min(1.0, root.effectiveVolume / root.volumeMax) : 0
    readonly property real hundredFrac: root.volumeMax > 100 ? (100.0 / root.volumeMax) : 1.0
    readonly property real maxSlotWidth: root.sliderWidth + (root.boosted ? 36 : 8)

    implicitWidth: root.buttonSize + (root.compact ? 0 : Math.round(root.unfold * root.maxSlotWidth))
    implicitHeight: root.buttonSize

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
            clip: true
            opacity: root.unfold

            Item {
                id: sliderFocus
                anchors.left: parent.left
                anchors.leftMargin: 4
                anchors.verticalCenter: parent.verticalCenter
                width: root.sliderWidth
                height: 28
                activeFocusOnTab: !root.compact

                Accessible.role: Accessible.Slider
                Accessible.name: Translation.tr("Volume")

                Rectangle {
                    id: track
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: 6
                    radius: 3
                    color: VideoStyle.colTrack

                    // 0..100% fill (primary)
                    Rectangle {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(0, parent.width * Math.min(root.totalFrac, root.hundredFrac))
                        height: parent.height
                        radius: 3
                        color: VideoStyle.colPrimary
                    }

                    // >100% boost fill (tertiary)
                    Rectangle {
                        visible: root.boosted
                        x: parent.width * root.hundredFrac
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.max(0, parent.width * (root.totalFrac - root.hundredFrac))
                        height: parent.height
                        radius: 3
                        color: VideoStyle.colTertiary
                    }
                }

                Rectangle {
                    x: Math.round(track.width * root.totalFrac - width / 2)
                    anchors.verticalCenter: parent.verticalCenter
                    width: sliderArea.pressed ? 6 : 4
                    height: sliderArea.pressed ? 20 : 16
                    radius: width / 2
                    color: root.boosted ? VideoStyle.colTertiary : VideoStyle.colPrimary
                }

                MouseArea {
                    id: sliderArea
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    function setAt(mx) {
                        if (sliderFocus.width <= 0)
                            return;
                        const frac = Math.max(0, Math.min(1, mx / sliderFocus.width));
                        const next = Math.round(frac * root.volumeMax);
                        if (root.muted && next > 0)
                            root.mutedEdited(false);
                        root.volumeEdited(next);
                    }
                    onPressed: mouse => setAt(mouse.x)
                    onPositionChanged: mouse => {
                        if (pressed)
                            setAt(mouse.x);
                    }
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
                visible: root.boosted
                anchors.left: sliderFocus.right
                anchors.leftMargin: 6
                anchors.verticalCenter: parent.verticalCenter
                text: String(Math.round(root.effectiveVolume))
                font.family: VideoStyle.family
                font.pixelSize: 13
                font.variableAxes: VideoStyle.axesDigits
                color: VideoStyle.colTertiary
            }
        }
    }
}
