pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.background.widgets

AbstractBackgroundWidget {
    id: root

    configEntryName: "media_neural_fade"
    readonly property var options: Config.options.background.widgets.media_neural_fade
    readonly property real contentScale: root.options.widgetSize / 100
    implicitWidth: 492 * contentScale
    implicitHeight: 240 * contentScale

    MediaPlayerSource {
        id: media
        // Only metadata and transport are needed. Leave the position clock off.
        active: false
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
            colSurface: WidgetColorScheme.tintBackground(media.colCard)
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
                anchors.right: parent.right
                width: 288
                height: parent.height
                readonly property bool ready: cover.status === Image.Ready && GraphicsInfo.api !== GraphicsInfo.Software && status !== ShaderEffect.Error
                visible: ready
                property var source: cover
                property vector2d extent: Qt.vector2d(width, height)
                property real aspect: Math.max(1, cover.implicitWidth) / Math.max(1, cover.implicitHeight)
                property real radius: card.radius
                property color accent: media.colAccent
                property vector2d pointer: Qt.vector2d(card.hoverPosition.x - x, card.hoverPosition.y)
                property real heat: card.hovered && !card.hoveredButton && !Appearance.reducedMotion ? 1 : 0
                Behavior on heat {
                    enabled: !Appearance.reducedMotion
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
                fragmentShader: Qt.resolvedUrl("shaders/neuralCover.frag.qsb")
            }

            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right
                anchors.rightMargin: 32
                visible: !artwork.ready
                text: "album"
                iconSize: 136
                fill: 1
                color: ColorUtils.applyAlpha(media.colAccent, 0.30)
            }

            Item {
                x: 26
                y: 18
                width: 272
                height: 126

                StyledText {
                    id: title
                    width: parent.width
                    height: parent.height - artist.height - 4
                    y: Math.max(0, (height - contentHeight) / 2)
                    verticalAlignment: Text.AlignTop
                    text: media.title
                    textFormat: Text.PlainText
                    font.family: Appearance.font.family.title
                    font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 930, wdth: 108 })
                    font.pixelSize: Appearance.font.pixelSize.huge + 26
                    minimumPixelSize: Appearance.font.pixelSize.huge + 2
                    fontSizeMode: Text.Fit
                    wrapMode: Text.WordWrap
                    elide: Text.ElideRight
                    color: !media.useAlbumColors && WidgetColorScheme.currentScheme === "default" ? Appearance.colors.colOnSurface : media.colText
                }

                StyledText {
                    id: artist
                    width: parent.width
                    y: title.y + Math.min(title.height, title.contentHeight) + 4
                    text: media.artist
                    textFormat: Text.PlainText
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.font.pixelSize.larger
                    font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 590, wdth: 98 })
                    color: media.colText
                }
            }

            NeuralMediaControls {
                x: 26
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 24
                source: media
                playFirst: true
            }
        }
    }
}
