pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.video
import qs.modules.common.widgets
import qs.services

FocusScope {
    id: root

    signal closeRequested()
    signal openRequested(string url, bool enqueue)

    readonly property bool isValidUrl: {
        const s = urlInput.text.trim();
        return s.length > 0 && (/^[a-zA-Z][a-zA-Z0-9+.-]*:\/\//.test(s) || s.indexOf("/") === 0);
    }

    property bool _entered: false

    focus: true
    Component.onCompleted: {
        urlInput.forceActiveFocus();
        if (VideoStyle.reducedMotion) {
            root._entered = true;
        } else {
            Qt.callLater(function () { root._entered = true; });
        }
    }
    Keys.onEscapePressed: root.closeRequested()

    // Same floating card as the player's side sheet.
    Rectangle {
        anchors.fill: parent
        radius: VideoStyle.radiusVeryLarge
        color: VideoStyle.colPill

        // Keeps the pointer from reaching the page underneath.
        MouseArea {
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.AllButtons
            onWheel: wheel => wheel.accepted = true
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: 20
            spacing: 16
            opacity: root._entered ? 1.0 : 0.0
            transform: Translate {
                y: root._entered ? 0 : VideoStyle.pageShift
                Behavior on y {
                    enabled: !VideoStyle.reducedMotion
                    NumberAnimation {
                        duration: VideoStyle.durationEnter
                        easing.type: Easing.BezierSpline
                        easing.bezierCurve: VideoStyle.curveEnter
                    }
                }
            }
            Behavior on opacity {
                enabled: !VideoStyle.reducedMotion
                NumberAnimation {
                    duration: VideoStyle.durationEnter
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: VideoStyle.curveEnter
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                MaterialShapeWrappedMaterialSymbol {
                    shape: MaterialShape.Shape.Cookie7Sided
                    text: "link"
                    iconSize: 18
                    padding: 8
                    color: VideoStyle.colPrimaryContainer
                    colSymbol: VideoStyle.colOnPrimaryContainer
                }

                StyledText {
                    Layout.fillWidth: true
                    text: Translation.tr("Open URL")
                    font.family: Appearance.font.family.title
                    font.pixelSize: 20
                    font.variableAxes: VideoStyle.axesTitle
                    color: VideoStyle.colText
                }

                VideoIconButton {
                    size: 36
                    iconName: "close"
                    tooltipText: Translation.tr("Close")
                    onClicked: root.closeRequested()
                }
            }

            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 54
                radius: VideoStyle.radiusSmall
                color: VideoStyle.colField

                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 14
                    anchors.rightMargin: 14
                    anchors.topMargin: 7
                    anchors.bottomMargin: 7
                    spacing: 2

                    StyledText {
                        text: Translation.tr("Stream or file URL")
                        font.family: VideoStyle.family
                        font.pixelSize: 11
                        font.variableAxes: VideoStyle.axesStrong
                        color: VideoStyle.colSubtext
                    }

                    TextInput {
                        id: urlInput
                        Layout.fillWidth: true
                        color: VideoStyle.colText
                        selectionColor: VideoStyle.colPrimaryContainer
                        selectedTextColor: VideoStyle.colOnPrimaryContainer
                        font.family: VideoStyle.family
                        font.pixelSize: 14
                        font.variableAxes: VideoStyle.axesText
                        clip: true
                        onAccepted: {
                            if (root.isValidUrl)
                                root.openRequested(urlInput.text.trim(), false);
                        }

                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: !urlInput.text
                            text: "https://..."
                            font.family: VideoStyle.family
                            font.pixelSize: 14
                            font.variableAxes: VideoStyle.axesText
                            color: VideoStyle.colSubtext
                        }
                    }
                }
            }

            StyledText {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: Translation.tr("URLs with tokens or passwords are never saved in history.")
                font.family: VideoStyle.family
                font.pixelSize: 12
                font.variableAxes: VideoStyle.axesText
                color: VideoStyle.colSubtext
            }

            Item { Layout.fillHeight: true }

            AbstractButton {
                id: enqueueBtn
                Layout.fillWidth: true
                Layout.preferredHeight: 44
                enabled: root.isValidUrl
                hoverEnabled: true
                opacity: enabled ? 1.0 : 0.45
                onClicked: root.openRequested(urlInput.text.trim(), true)

                background: Rectangle {
                    radius: VideoStyle.pill(height)
                    color: enqueueBtn.down ? VideoStyle.colSecondaryContainerActive
                        : enqueueBtn.hovered ? VideoStyle.colSecondaryContainerHover
                        : VideoStyle.colSecondaryContainer
                }

                contentItem: StyledText {
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: Translation.tr("Add to queue")
                    font.family: VideoStyle.family
                    font.pixelSize: 14
                    font.variableAxes: VideoStyle.axesStrong
                    color: VideoStyle.colOnSecondaryContainer
                }
                HoverHandler { cursorShape: enqueueBtn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
            }

            AbstractButton {
                id: playBtn
                Layout.fillWidth: true
                Layout.preferredHeight: 46
                enabled: root.isValidUrl
                hoverEnabled: true
                opacity: enabled ? 1.0 : 0.45
                onClicked: root.openRequested(urlInput.text.trim(), false)

                background: Rectangle {
                    radius: VideoStyle.pill(height)
                    color: playBtn.down ? VideoStyle.colPrimaryActive
                        : playBtn.hovered ? VideoStyle.colPrimaryHover
                        : VideoStyle.colPrimary
                }

                contentItem: StyledText {
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    text: Translation.tr("Play")
                    font.family: VideoStyle.family
                    font.pixelSize: 14
                    font.variableAxes: VideoStyle.axesStrong
                    color: VideoStyle.colOnPrimary
                }
                HoverHandler { cursorShape: playBtn.enabled ? Qt.PointingHandCursor : Qt.ArrowCursor }
            }
        }
    }
}
