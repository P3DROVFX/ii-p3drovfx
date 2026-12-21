import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts

/**
 * In-window audio output device picker card for the Android-style OSD.
 * Lives inside the OSD PanelWindow so it shares the same Wayland layer,
 * exact input mask, hover tracking, and left/right anchoring without a
 * competing PanelWindow or HyprlandFocusGrab.
 */
Item {
    id: root

    property bool opened: false
    property bool isLeftPosition: false
    property real cardWidth: 320
    property real cardHeight: 460
    readonly property bool hovered: hoverHandler.hovered

    signal closeRequested()

    property real openProgress: opened ? 1.0 : 0.0
    Behavior on openProgress {
        NumberAnimation {
            duration: Math.round(220 * Appearance.animMultiplier)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
        }
    }

    width: cardWidth
    height: cardHeight
    opacity: openProgress
    visible: openProgress > 0.001

    HoverHandler {
        id: hoverHandler
        enabled: root.visible
    }

    StyledDropShadow {
        target: cardBackground
        radius: 24
        samples: 49
        color: Appearance.colors.colShadow
        transparentBorder: true
    }

    Rectangle {
        id: cardBackground
        anchors.fill: parent
        radius: Appearance.rounding.windowRounding
        color: Config.options.appearance.transparency.popups
            ? Appearance.colors.colLayer0
            : Appearance.m3colors.m3surfaceContainer
        border.width: 0

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 12
            spacing: 10

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                MaterialSymbol {
                    text: "headphones"
                    iconSize: 20
                    color: Appearance.colors.colOnLayer1
                    Layout.alignment: Qt.AlignVCenter
                }

                StyledText {
                    text: Translation.tr("Output devices")
                    font.pixelSize: Appearance.font.pixelSize.normal
                    font.bold: true
                    color: Appearance.colors.colOnLayer1
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    Layout.alignment: Qt.AlignVCenter
                }

                RippleButton {
                    Layout.preferredWidth: 32
                    Layout.preferredHeight: 32
                    buttonRadius: 16
                    colBackground: Appearance.colors.colLayer2
                    colBackgroundHover: Appearance.colors.colLayer2Hover
                    colRipple: Appearance.colors.colLayer2Active
                    onClicked: root.closeRequested()

                    contentItem: MaterialSymbol {
                        text: "close"
                        iconSize: 18
                        color: Appearance.colors.colOnLayer2
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                    }
                }
            }

            StyledFlickable {
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentHeight: deviceColumn.implicitHeight
                clip: true

                ColumnLayout {
                    id: deviceColumn
                    width: parent.width
                    spacing: 8

                    Repeater {
                        model: Audio.selectableOutputDevices
                        delegate: OsdDeviceOutputItem {
                            required property var modelData
                            node: modelData
                        }
                    }

                    StyledText {
                        visible: Audio.selectableOutputDevices.length === 0
                        text: Translation.tr("No output devices")
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.m3colors.m3outline
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        Layout.topMargin: 24
                    }
                }
            }
        }
    }
}
