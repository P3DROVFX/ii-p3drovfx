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

    configEntryName: "media_neural_tall"
    readonly property var options: Config.options.background.widgets.media_neural_tall
    readonly property real contentScale: root.options.widgetSize / 100
    implicitWidth: 240 * contentScale
    implicitHeight: 492 * contentScale

    MediaPlayerSource {
        id: media
        active: root.visible && root.opacity > 0
        ignoreWindows: root.isPreview
        dynamicColors: root.options.dynamicAlbumColors
    }

    Item {
        anchors.centerIn: parent
        width: 240
        height: 492
        scale: root.contentScale

        StyledRectangularShadow {
            target: card
            visible: Config.options.background.widgets.enableShadows && card.colSurface.a >= 0.99
            opacity: card.colSurface.a
        }

        NeuralCard {
            id: card
            anchors.fill: parent
            readonly property bool standard: !media.useAlbumColors && WidgetColorScheme.currentScheme === "default" && !root.options.useSchemeBackground
            readonly property color neuralSurface: Appearance.m3colors.darkmode
                ? ColorUtils.mix(Appearance.m3colors.m3surfaceContainerLow, media.colAccent, 0.90)
                : ColorUtils.mix(Appearance.m3colors.m3surfaceContainerLowest, media.colAccent, 0.94)
            colSurface: WidgetColorScheme.tintBackground(standard ? neuralSurface : media.colCard)
            colLight: Appearance.m3colors.darkmode ? ColorUtils.mix(media.colOnAccent, media.colAccent, 0.78) : media.colAccent
            colDots: Appearance.m3colors.darkmode ? media.colAccent : media.colOnAccent
            sideFade: 12

            Image {
                id: cover
                visible: false
                source: media.artSource
                sourceSize: Qt.size(640, 640)
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
                cache: false
            }

            ShaderEffect {
                id: artwork
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: 256
                readonly property bool ready: cover.status === Image.Ready && GraphicsInfo.api !== GraphicsInfo.Software && status !== ShaderEffect.Error
                visible: ready
                property var source: cover
                property vector2d extent: Qt.vector2d(width, height)
                property real aspect: Math.max(1, cover.implicitWidth) / Math.max(1, cover.implicitHeight)
                property real radius: card.radius
                property color accent: media.colAccent
                property vector2d pointer: Qt.vector2d(card.hoverPosition.x, card.hoverPosition.y)
                property real heat: card.hovered && !card.hoveredButton && !Appearance.reducedMotion ? 1 : 0
                Behavior on heat {
                    enabled: !Appearance.reducedMotion
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
                fragmentShader: Qt.resolvedUrl("shaders/neuralCoverVertical.frag.qsb")
            }

            MaterialSymbol {
                anchors.horizontalCenter: parent.horizontalCenter
                y: 66
                visible: !artwork.ready
                text: "album"
                iconSize: 112
                fill: 1
                color: ColorUtils.applyAlpha(media.colAccent, 0.30)
            }

            NeuralPill {
                x: 16
                y: 16
                width: Math.min(implicitWidth, parent.width - 32)
                visible: root.options.showPlayerChip && label !== ""
                label: media.playerName
                icon: media.isPlaying ? "graphic_eq" : "music_note"
                foreground: media.colOnTonal
                color: ColorUtils.applyAlpha(media.colTonal, artwork.ready ? 0.86 : 1.0)
            }

            ColumnLayout {
                anchors.left: parent.left
                anchors.leftMargin: 18
                anchors.right: parent.right
                anchors.rightMargin: 18
                anchors.top: parent.top
                anchors.topMargin: 234
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 22
                spacing: 0

                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 92

                    StyledText {
                        id: title
                        width: parent.width
                        height: parent.height - artist.height - 4
                        verticalAlignment: Text.AlignTop
                        y: Math.max(0, (height - contentHeight) / 2)
                        text: media.title
                        textFormat: Text.PlainText
                        font.family: Appearance.font.family.title
                        font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 900, wdth: 110 })
                        font.pixelSize: Appearance.font.pixelSize.huge + 12
                        minimumPixelSize: Appearance.font.pixelSize.larger
                        fontSizeMode: Text.Fit
                        lineHeight: 0.96
                        maximumLineCount: 2
                        wrapMode: Text.WordWrap
                        elide: Text.ElideRight
                        color: card.standard ? Appearance.colors.colOnSurface : media.colText
                    }

                    StyledText {
                        id: artist
                        width: parent.width
                        y: title.y + Math.min(title.height, title.contentHeight) + 5
                        text: media.artist
                        textFormat: Text.PlainText
                        elide: Text.ElideRight
                        font.pixelSize: Appearance.font.pixelSize.normal
                        color: card.standard ? Appearance.colors.colOnSurfaceVariant : media.colSubtext
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 6
                    spacing: 2

                    MediaSeekBar {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 28
                        source: media
                        trackColor: ColorUtils.applyAlpha(media.colText, 0.19)
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        visible: root.options.showTimes && media.hasLength
                        spacing: 4

                        component TimeLabel: StyledText {
                            font.family: Appearance.font.family.monospace
                            font.pixelSize: Appearance.font.pixelSize.smaller
                            color: card.standard ? Appearance.colors.colOnSurface : media.colText
                            opacity: 0.86
                        }

                        TimeLabel { text: media.positionText }
                        Item { Layout.fillWidth: true }
                        TimeLabel { text: media.lengthText }
                    }
                }

                Item { Layout.fillHeight: true }

                NeuralMediaControls {
                    Layout.fillWidth: true
                    compact: true
                    source: media
                }
            }
        }
    }
}
