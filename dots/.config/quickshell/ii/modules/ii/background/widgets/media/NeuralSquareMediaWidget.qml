pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.background.widgets

/*
 * Neural Media (1x1). An asymmetric editorial square card: a rounded-square
 * cover anchors the top-left beside a compact time/player pill and skip pair;
 * bold rounded title and artist read across the quiet center; a wavy seek line
 * balances a hero Play/Pause pill in the lower-right wash.
 */
AbstractBackgroundWidget {
    id: root

    configEntryName: "media_neural_square"
    readonly property var options: Config.options.background.widgets.media_neural_square
    readonly property real contentScale: root.options.widgetSize / 100
    implicitWidth: 240 * contentScale
    implicitHeight: 240 * contentScale

    MediaPlayerSource {
        id: media
        active: root.visible && root.opacity > 0
        ignoreWindows: root.isPreview
        dynamicColors: root.options.dynamicAlbumColors
    }

    Item {
        anchors.centerIn: parent
        width: 240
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
            readonly property bool standard: !media.useAlbumColors && WidgetColorScheme.currentScheme === "default" && !root.options.useSchemeBackground
            readonly property color neuralSurface: Appearance.m3colors.darkmode
                ? ColorUtils.mix(Appearance.m3colors.m3surfaceContainerLow, media.colAccent, 0.90)
                : ColorUtils.mix(Appearance.m3colors.m3surfaceContainerLowest, media.colAccent, 0.94)
            colSurface: WidgetColorScheme.tintBackground(standard ? neuralSurface : media.colCard)
            colLight: Appearance.m3colors.darkmode ? ColorUtils.mix(media.colOnAccent, media.colAccent, 0.78) : media.colAccent
            colDots: Appearance.m3colors.darkmode ? media.colAccent : media.colOnAccent
            sideFade: 12

            // ── Top row: rounded-square cover (left) + pill & skip pair (right) ──
            Item {
                id: topRow
                x: 16
                y: 16
                width: 208
                height: 96

                Item {
                    id: coverBox
                    width: 96
                    height: 96
                    readonly property bool hasArt: media.artSource !== "" && coverImage.status === Image.Ready && GraphicsInfo.api !== GraphicsInfo.Software

                    Rectangle {
                        anchors.fill: parent
                        radius: 20
                        color: media.colTonal
                        opacity: coverBox.hasArt ? 0 : 1
                        visible: opacity > 0

                        Behavior on opacity {
                            enabled: !Appearance.reducedMotion
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }

                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "album"
                            iconSize: 44
                            fill: 1
                            color: ColorUtils.applyAlpha(media.colOnTonal, 0.72)
                        }
                    }

                    Image {
                        id: coverImage
                        anchors.fill: parent
                        source: GraphicsInfo.api === GraphicsInfo.Software ? "" : media.artSource
                        sourceSize: Qt.size(256, 256)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        cache: false
                        visible: false
                    }

                    Rectangle {
                        id: coverMask
                        anchors.fill: parent
                        radius: 20
                        color: "black"
                        visible: false
                        layer.enabled: true
                        layer.smooth: true
                    }

                    MultiEffect {
                        anchors.fill: parent
                        source: coverImage
                        maskEnabled: true
                        maskSource: coverMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                        opacity: coverBox.hasArt ? 1 : 0
                        visible: opacity > 0

                        Behavior on opacity {
                            enabled: !Appearance.reducedMotion
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                    }
                }

                Item {
                    id: topRight
                    anchors.left: coverBox.right
                    anchors.leftMargin: 10
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom

                    readonly property string pillText: {
                        if (root.options.showTimes && media.hasLength)
                            return media.positionText
                        if (root.options.showPlayerChip && media.playerName !== "")
                            return media.playerName
                        return ""
                    }

                    NeuralPill {
                        anchors.top: parent.top
                        anchors.right: parent.right
                        width: Math.min(implicitWidth, parent.width)
                        visible: topRight.pillText !== ""
                        label: topRight.pillText
                        icon: media.isPlaying ? "graphic_eq" : "music_note"
                        foreground: media.colOnTonal
                        color: media.colTonal
                    }

                    Item {
                        id: skipRow
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                        anchors.right: parent.right
                        height: 48

                        property real shift: previous.down ? 8 : next.down ? -8 : 0
                        Behavior on shift {
                            enabled: !Appearance.reducedMotion
                            NumberAnimation {
                                duration: Appearance.animation.elementMoveFast.duration
                                easing.type: Appearance.animation.elementMoveFast.type
                                easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
                            }
                        }

                        component SkipKey: NeuralButton {
                            height: 48
                            minimumWidth: 0
                            horizontalPadding: 0
                            interactionScale: 1
                            buttonRadius: 16
                            iconSize: 22
                            colBackground: media.colTonal
                            colText: media.colOnTonal
                            colLight: media.colAccent
                            colBackgroundHover: ColorUtils.mix(colBackground, colText, 0.90)
                            colBackgroundActive: ColorUtils.mix(colBackground, colText, 0.80)
                        }

                        SkipKey {
                            id: previous
                            x: 0
                            width: 47 + skipRow.shift
                            lightIndex: 0
                            materialIcon: "skip_previous"
                            Accessible.name: Translation.tr("Previous")
                            enabled: media.player?.canGoPrevious ?? false
                            onClicked: media.previous()
                        }

                        SkipKey {
                            id: next
                            anchors.right: parent.right
                            width: 47 - skipRow.shift
                            lightIndex: 2
                            materialIcon: "skip_next"
                            Accessible.name: Translation.tr("Next")
                            enabled: media.player?.canGoNext ?? false
                            onClicked: media.next()
                        }
                    }
                }
            }

            // ── Middle: quiet reading band ──
            Item {
                id: metaBlock
                x: 16
                y: 120
                width: 208
                height: 48

                StyledText {
                    id: title
                    width: parent.width
                    y: 0
                    text: media.title
                    textFormat: Text.PlainText
                    font.family: Appearance.font.family.title
                    font.variableAxes: Object.assign({}, Appearance.font.variableAxes.titleRounded, { wght: 900, wdth: 106 })
                    font.pixelSize: Appearance.font.pixelSize.large + 2
                    minimumPixelSize: Appearance.font.pixelSize.normal + 2
                    fontSizeMode: Text.Fit
                    maximumLineCount: 1
                    elide: Text.ElideRight
                    color: card.standard ? Appearance.colors.colOnSurface : media.colText
                }

                StyledText {
                    id: artist
                    width: parent.width
                    y: title.y + title.implicitHeight + 2
                    text: media.artist
                    textFormat: Text.PlainText
                    font.pixelSize: Appearance.font.pixelSize.small
                    elide: Text.ElideRight
                    color: card.standard ? Appearance.colors.colOnSurface : media.colText
                    opacity: 0.78
                }
            }

            // ── Bottom row: wavy seek line (left) + hero Play/Pause pill (right) ──
            RowLayout {
                x: 16
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 16
                width: 208
                height: 48
                spacing: 10

                MediaSeekBar {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 28
                    Layout.alignment: Qt.AlignVCenter
                    source: media
                    trackColor: ColorUtils.applyAlpha(media.colText, 0.19)
                }

                NeuralButton {
                    Layout.preferredWidth: 86
                    Layout.preferredHeight: 48
                    minimumWidth: 0
                    horizontalPadding: 0
                    interactionScale: 1
                    lightIndex: 1
                    tone: NeuralButton.Tone.Primary
                    buttonRadius: 24
                    materialIcon: media.isPlaying ? "pause" : "play_arrow"
                    colLight: media.colAccent
                    iconSize: 28
                    Accessible.name: media.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                    enabled: media.player?.canTogglePlaying ?? false
                    onClicked: media.togglePlaying()
                }
            }
        }
    }
}
