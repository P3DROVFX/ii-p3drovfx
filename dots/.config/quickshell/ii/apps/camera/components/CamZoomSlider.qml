import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import qs.camera

/**
 * M3E Zoom slider card inside CameraSettingsSheet (IMPLEMENTATION_PLAN.md §6.10).
 * 28 px split track (filled p / 4×40 handle with 4 px gaps / remainder sc) + ticks 1×..4×.
 */
Rectangle {
    id: root

    property real zoom: 1.0
    readonly property var steps: [1.0, 1.5, 2.0, 3.0, 4.0]
    signal zoomChangedRequested(real value)

    readonly property real fraction: {
        // Map zoom across the 5 tick positions (piecewise linear) so 1×, 1.5×, 2×, 3×, 4× align with ticks.
        const s = root.steps;
        const z = Math.max(s[0], Math.min(s[s.length - 1], root.zoom));
        for (let i = 0; i < s.length - 1; i++) {
            if (z <= s[i + 1]) {
                const seg = (z - s[i]) / (s[i + 1] - s[i]);
                return (i + seg) / (s.length - 1);
            }
        }
        return 1.0;
    }

    function zoomFromFraction(frac): real {
        const s = root.steps;
        const f = Math.max(0, Math.min(1, frac));
        const pos = f * (s.length - 1);
        const idx = Math.min(s.length - 2, Math.floor(pos));
        const rem = pos - idx;
        const raw = s[idx] + rem * (s[idx + 1] - s[idx]);
        // Snap lightly to ticks when very close
        for (let i = 0; i < s.length; i++) {
            if (Math.abs(raw - s[i]) < 0.08)
                return s[i];
        }
        return Math.round(raw * 10) / 10;
    }

    Layout.fillWidth: true
    implicitHeight: col.implicitHeight + 26
    radius: CameraStyle.radiusSmall
    color: CameraStyle.colSurfaceHighest

    ColumnLayout {
        id: col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.leftMargin: 12
        anchors.rightMargin: 14
        anchors.topMargin: 12
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 12

            Item {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: CameraStyle.zoomShape
                implicitHeight: CameraStyle.zoomShape

                MaterialShape {
                    id: zShape
                    anchors.centerIn: parent
                    implicitSize: CameraStyle.zoomShape
                    shape: MaterialShape.Shape.SoftBurst
                    color: CameraStyle.colPrimaryContainer
                }

                MaterialSymbol {
                    anchors.centerIn: zShape
                    text: "zoom_in"
                    iconSize: CameraStyle.chipIcon
                    color: CameraStyle.colOnPrimaryContainer
                }
            }

            StyledText {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                text: Translation.tr("Zoom")
                font.family: CameraStyle.fontMain
                font.pixelSize: CameraStyle.textFormCaption
                font.weight: Font.Bold
                font.letterSpacing: 0.2
                color: CameraStyle.colOnSecondaryContainer
            }

            StyledText {
                Layout.alignment: Qt.AlignVCenter
                text: Math.round(root.zoom * 100) + "%"
                font.family: CameraStyle.fontNumbers
                font.pixelSize: CameraStyle.textValue
                font.weight: Font.Bold
                color: CameraStyle.colOnSurface
            }
        }

        // Split M3E slider track
        Item {
            id: trackBox
            Layout.fillWidth: true
            implicitHeight: CameraStyle.sliderHandleHeight

            readonly property real handleSpace: CameraStyle.sliderHandleWidth + CameraStyle.sliderHandleGap * 2
            readonly property real availWidth: Math.max(0, width - handleSpace)
            readonly property real fillWidth: Math.max(8, availWidth * root.fraction)

            Rectangle {
                id: fillBar
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(trackBox.availWidth, trackBox.fillWidth)
                height: CameraStyle.sliderTrackHeight
                topLeftRadius: CameraStyle.pill(CameraStyle.sliderTrackHeight)
                bottomLeftRadius: CameraStyle.pill(CameraStyle.sliderTrackHeight)
                topRightRadius: CameraStyle.radiusVerySmall
                bottomRightRadius: CameraStyle.radiusVerySmall
                color: CameraStyle.colPrimary
            }

            Rectangle {
                id: handle
                anchors.verticalCenter: parent.verticalCenter
                x: fillBar.width + CameraStyle.sliderHandleGap
                width: CameraStyle.sliderHandleWidth
                height: CameraStyle.sliderHandleHeight
                radius: 2
                color: CameraStyle.colPrimary
            }

            Rectangle {
                anchors.left: handle.right
                anchors.leftMargin: CameraStyle.sliderHandleGap
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                height: CameraStyle.sliderTrackHeight
                visible: width > 2
                topLeftRadius: CameraStyle.radiusVerySmall
                bottomLeftRadius: CameraStyle.radiusVerySmall
                topRightRadius: CameraStyle.pill(CameraStyle.sliderTrackHeight)
                bottomRightRadius: CameraStyle.pill(CameraStyle.sliderTrackHeight)
                color: CameraStyle.colSecondaryContainer
            }

            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                function applyAt(mx): void {
                    const frac = Math.max(0, Math.min(1, mx / Math.max(1, width)));
                    root.zoomChangedRequested(root.zoomFromFraction(frac));
                }
                onPressed: mouse => applyAt(mouse.x)
                onPositionChanged: mouse => {
                    if (pressed)
                        applyAt(mouse.x);
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 0
            Repeater {
                model: ["1×", "1.5×", "2×", "3×", "4×"]
                delegate: StyledText {
                    required property string modelData
                    required property int index
                    Layout.fillWidth: index < 4
                    text: modelData
                    font.family: CameraStyle.fontNumbers
                    font.pixelSize: CameraStyle.textFormCaption
                    font.weight: Font.Bold
                    color: CameraStyle.colSubtext
                }
            }
        }
    }
}
