pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import ".."
import "../FileManagerFormat.js" as Fmt

/**
 * Numbered (t-digits) progress-bar rows for top space consumers,
 * matching Details.tsx:Ranked.
 */
ColumnLayout {
    id: root

    // Array of { id: string, name: string, size: real, hue: string, icon: string }
    property var rows: []

    signal rowClicked(string rowId)

    readonly property real maxBytes: {
        let m = 1;
        const list = root.rows ?? [];
        for (let i = 0; i < list.length; i++) {
            const s = Number(list[i]?.size ?? 0);
            if (s > m) m = s;
        }
        return m;
    }

    Layout.fillWidth: true
    spacing: 6

    Repeater {
        model: root.rows ?? []

        delegate: RippleButton {
            id: rkBtn
            required property var modelData
            required property int index

            readonly property color accentCol: modelData.hue === "outline"
                ? FileManagerStyle.colOutline
                : FileManagerStyle.hueTokens(String(modelData.hue ?? "primary")).accent

            Layout.fillWidth: true
            implicitHeight: 44
            buttonRadius: 14
            padding: 0
            colBackground: "transparent"
            colBackgroundHover: Qt.alpha(FileManagerStyle.colOnSurface, 0.06)
            onClicked: root.rowClicked(String(modelData.id ?? ""))

            contentItem: Item {
                anchors.fill: parent

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 6
                    anchors.rightMargin: 6
                    spacing: 10

                    StyledText {
                        Layout.preferredWidth: 24
                        horizontalAlignment: Text.AlignHCenter
                        text: String(rkBtn.index + 1)
                        font.family: FileManagerStyle.fontDigits
                        font.pixelSize: 22
                        font.weight: Font.Bold
                        font.variableAxes: FileManagerStyle.axesDigits
                        color: FileManagerStyle.colSubtext
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 5

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            MaterialSymbol {
                                text: String(rkBtn.modelData?.icon ?? "folder")
                                iconSize: 16
                                fill: 1
                                color: rkBtn.accentCol
                            }

                            StyledText {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: String(rkBtn.modelData?.name ?? "")
                                font.pixelSize: 13
                                font.weight: Font.DemiBold
                                color: FileManagerStyle.colOnSurface
                            }

                            StyledText {
                                text: Fmt.fmtSize(rkBtn.modelData?.size ?? 0, 0)
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                font.variableAxes: FileManagerStyle.axesCondensed
                                color: FileManagerStyle.colOnSurface
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 7
                            radius: 4
                            clip: true
                            color: Qt.alpha(FileManagerStyle.colOnSurface, 0.09)

                            Rectangle {
                                id: fillBar
                                property bool grown: FileManagerStyle.reducedMotion
                                Component.onCompleted: {
                                    if (!FileManagerStyle.reducedMotion)
                                        Qt.callLater(() => { fillBar.grown = true; });
                                }
                                height: parent.height
                                width: grown ? Math.max(6, parent.width * Math.min(1, Number(rkBtn.modelData?.size ?? 0) / root.maxBytes)) : 0
                                radius: 4
                                color: rkBtn.accentCol

                                Behavior on width {
                                    enabled: !FileManagerStyle.reducedMotion
                                    NumberAnimation {
                                        duration: 500
                                        easing.type: Easing.BezierSpline
                                        easing.bezierCurve: Appearance.animationCurves.emphasizedDecel
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
