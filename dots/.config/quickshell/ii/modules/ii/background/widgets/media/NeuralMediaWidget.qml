pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.background.widgets

AbstractBackgroundWidget {
    id: root

    configEntryName: "media_neural"
    readonly property var options: Config.options.background.widgets.media_neural
    readonly property real contentScale: root.options.widgetSize / 100
    implicitWidth: 492 * contentScale
    implicitHeight: 240 * contentScale

    MediaPlayerSource {
        id: media
        active: root.visible && root.opacity > 0
        ignoreWindows: root.isPreview
        dynamicColors: root.options.dynamicAlbumColors
    }

    Item {
        anchors.centerIn: parent
        width: 492
        height: 240
        scale: root.contentScale

        StyledRectangularShadow {
            target: card
            visible: Config.options.background.widgets.enableShadows && card.colSurface.a >= 0.99
            opacity: card.colSurface.a
        }

        NeuralCard {
            id: card
            anchors.fill: parent
            readonly property bool standard: !media.useAlbumColors && WidgetColorScheme.currentScheme === "default"
            colSurface: WidgetColorScheme.tintBackground(standard ? defaultSurface : media.colCard)
            colLight: Appearance.m3colors.darkmode ? ColorUtils.mix(media.colOnAccent, media.colAccent, 0.78) : media.colAccent
            colDots: Appearance.m3colors.darkmode ? media.colAccent : media.colOnAccent
            sideFade: 12

            ColumnLayout {
                anchors.left: parent.left
                anchors.leftMargin: 24
                anchors.right: artColumn.left
                anchors.rightMargin: 20
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0

                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 100

                    StyledText {
                        id: title
                        width: parent.width
                        height: parent.height - artist.height - 4
                        verticalAlignment: Text.AlignTop
                        y: Math.max(0, (height - contentHeight) / 2)
                        text: media.title
                        textFormat: Text.PlainText
                        font.family: Appearance.font.family.title
                        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 880, wdth: 112 })
                        font.pixelSize: Appearance.font.pixelSize.huge + 14
                        minimumPixelSize: Appearance.font.pixelSize.huge
                        fontSizeMode: Text.Fit
                        maximumLineCount: 2
                        wrapMode: Text.WordWrap
                        elide: Text.ElideRight
                        color: card.standard ? Appearance.colors.colOnSurface : media.colText
                    }

                    StyledText {
                        id: artist
                        width: parent.width
                        y: title.y + Math.min(title.height, title.contentHeight) + 4
                        text: media.artist
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.normal
                        color: card.standard ? Appearance.colors.colOnSurfaceVariant : media.colSubtext
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 54
                    spacing: 8

                    component TimeLabel: StyledText {
                        visible: root.options.showTimes && media.hasLength
                        font.family: Appearance.font.family.monospace
                        font.pixelSize: Appearance.font.pixelSize.smallie
                        color: media.colText
                    }

                    TimeLabel { text: media.positionText }
                    MediaSeekBar {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 32
                        source: media
                        trackColor: ColorUtils.applyAlpha(media.colText, 0.19)
                    }
                    TimeLabel { text: media.lengthText }
                }

                NeuralMediaControls {
                    Layout.fillWidth: true
                    source: media
                }
            }

            Column {
                id: artColumn
                anchors.right: parent.right
                anchors.rightMargin: 24
                anchors.verticalCenter: parent.verticalCenter
                width: 156
                spacing: 12

                MediaShapedArt {
                    width: parent.width
                    height: width
                    source: GraphicsInfo.api === GraphicsInfo.Software ? "" : media.artSource
                    shape: MaterialShape.Shape.Circle
                    placeholderColor: media.colTonal
                    placeholderIconColor: media.colOnTonal
                }
                NeuralPill {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(implicitWidth, parent.width)
                    visible: root.options.showPlayerChip && label !== ""
                    label: media.playerName
                    icon: media.isPlaying ? "graphic_eq" : "music_note"
                    foreground: media.colOnTonal
                    color: media.colTonal
                }
            }
        }
    }
}
