pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.services
import qs.music

// Section 5 of Home C · Immersive: "Made for you" — 3 colorful mix cards
// (colPrimaryContainer, colSecondaryContainer, colTertiaryContainer), 260 px tall,
// each with eyebrow, display title, description, inverted 56 px play button,
// and a 128 px 2x2 cover mosaic with 18 px outer / 6 px inner corners.
ColumnLayout {
    id: root
    property string title: Translation.tr("Made for you")
    property string subtitle: Translation.tr("Mixes built from what you listen to")
    property var cards: [] // up to 3: [{ eyebrow, title, description, covers: [url..4], items: [...], item }]
    property bool narrow: false

    readonly property var shown: (cards || []).slice(0, 3)
    visible: shown.length > 0
    spacing: MusicStyle.gap

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 0
        MusicText {
            Layout.fillWidth: true
            text: root.title
            color: MusicStyle.colOnSurface
            font.pixelSize: MusicStyle.immersiveSectionTitle
            font.weight: MusicStyle.textSectionWeight
            lineHeightMode: Text.FixedHeight
            lineHeight: 32
        }
        MusicText {
            Layout.fillWidth: true
            visible: text.length > 0
            text: root.subtitle
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textSmallSize
            lineHeightMode: Text.FixedHeight
            lineHeight: MusicStyle.textSmallLineHeight
        }
    }

    GridLayout {
        Layout.fillWidth: true
        columns: root.narrow ? 1 : Math.min(3, root.shown.length)
        columnSpacing: MusicStyle.gap
        rowSpacing: MusicStyle.gap

        Repeater {
            model: root.shown
            Rectangle {
                id: mixCard
                required property var modelData
                required property int index
                readonly property color bg: index === 0 ? MusicStyle.colPrimaryContainer
                    : index === 1 ? MusicStyle.colSecondaryContainer
                    : MusicStyle.colTertiaryContainer
                readonly property color fg: index === 0 ? MusicStyle.colOnPrimaryContainer
                    : index === 1 ? MusicStyle.colOnSecondaryContainer
                    : MusicStyle.colOnTertiaryContainer
                readonly property var covers: modelData.covers || []

                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.preferredHeight: MusicStyle.immersiveMixHeight
                radius: MusicStyle.bannerRadius + (mixHover.hovered ? MusicStyle.hoverRadiusStep : 0)
                color: bg
                clip: true
                Behavior on radius {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: MusicStyle.motionFast.type; easing.bezierCurve: MusicStyle.motionFast.bezierCurve }
                }
                transform: Translate {
                    y: mixHover.hovered ? -4 : 0
                    Behavior on y {
                        enabled: MusicStyle.animate
                        NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: MusicStyle.motionFast.type; easing.bezierCurve: MusicStyle.motionFast.bezierCurve }
                    }
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 22
                    spacing: MusicStyle.gapLarge

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 0

                        MusicText {
                            Layout.fillWidth: true
                            text: mixCard.modelData.eyebrow || Translation.tr("Updated today")
                            color: mixCard.fg
                            opacity: 0.8
                            font.pixelSize: MusicStyle.textCaptionSize
                            font.weight: Font.Bold
                            font.letterSpacing: MusicStyle.textCaptionTracking
                            font.capitalization: Font.AllUppercase
                            elide: Text.ElideRight
                        }
                        MusicText {
                            Layout.fillWidth: true
                            Layout.topMargin: 8
                            text: mixCard.modelData.title || ""
                            color: mixCard.fg
                            axes: MusicStyle.axesHero
                            font.pixelSize: 32
                            font.weight: Font.ExtraBold
                            font.letterSpacing: -0.8
                            lineHeightMode: Text.FixedHeight
                            lineHeight: 34
                            elide: Text.ElideRight
                            maximumLineCount: 1
                        }
                        MusicText {
                            Layout.fillWidth: true
                            Layout.topMargin: 8
                            visible: text.length > 0
                            text: mixCard.modelData.description || ""
                            color: mixCard.fg
                            opacity: 0.85
                            font.pixelSize: MusicStyle.textBodySize
                            lineHeightMode: Text.FixedHeight
                            lineHeight: MusicStyle.textBodyLineHeight
                            wrapMode: Text.WordWrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                        }

                        Item { Layout.fillHeight: true }

                        // Inverted 56 px circular play button
                        MusicIconButton {
                            size: MusicStyle.iconButtonPlay
                            iconPx: MusicStyle.iconXL
                            symbol: "play_arrow"
                            label: Translation.tr("Play")
                            scale: mixHover.hovered ? 1.09 : 1.0
                            Behavior on scale {
                                enabled: MusicStyle.animate
                                NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: MusicStyle.motionFast.type; easing.bezierCurve: MusicStyle.motionFast.bezierCurve }
                            }
                            colBackground: mixCard.fg
                            colBackgroundHover: Qt.rgba(mixCard.fg.r, mixCard.fg.g, mixCard.fg.b, 0.88)
                            colRipple: Qt.rgba(mixCard.bg.r, mixCard.bg.g, mixCard.bg.b, 0.25)
                            colBackgroundActive: colRipple
                            customIconColor: mixCard.bg
                            onClicked: {
                                const m = mixCard.modelData;
                                if (m.items && m.items.length > 0) MusicPlayer.playCollection(m.items, 0, m.title || "");
                                else if (m.item) MusicStore.activate(m.item, [m.item], 0, m.title || "");
                            }
                        }
                    }

                    // Right 128 px 2x2 cover mosaic (outer radius 18, inner radius 6)
                    GridLayout {
                        Layout.preferredWidth: MusicStyle.immersiveMixMosaic
                        Layout.fillHeight: true
                        columns: 2
                        rowSpacing: 4
                        columnSpacing: 4

                        Repeater {
                            model: 4
                            ClippingRectangle {
                                id: tile
                                required property int index
                                readonly property string u: mixCard.covers[index] || mixCard.covers[0] || ""
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                topLeftRadius: index === 0 ? 18 : 6
                                topRightRadius: index === 1 ? 18 : 6
                                bottomLeftRadius: index === 2 ? 18 : 6
                                bottomRightRadius: index === 3 ? 18 : 6
                                color: Qt.rgba(mixCard.fg.r, mixCard.fg.g, mixCard.fg.b, 0.14)
                                Image {
                                    anchors.fill: parent
                                    source: tile.u ? MusicStyle.thumb(tile.u, 240) : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    cache: true
                                    sourceSize.width: 240
                                    scale: mixHover.hovered ? 1.07 : 1.0
                                    Behavior on scale {
                                        enabled: MusicStyle.animate
                                        NumberAnimation { duration: MusicStyle.motion.duration; easing.type: MusicStyle.motion.type; easing.bezierCurve: MusicStyle.motion.bezierCurve }
                                    }
                                }
                            }
                        }
                    }
                }

                HoverHandler { id: mixHover; cursorShape: Qt.PointingHandCursor }
                function play(): void {
                    const m = mixCard.modelData;
                    if (m.item) MusicStore.activate(m.item, [m.item], 0, m.title || "");
                    else if (m.items && m.items.length > 0) MusicPlayer.playCollection(m.items, 0, m.title || "");
                }
                TapHandler { onTapped: mixCard.play() }
                MusicTapTarget { label: mixCard.modelData.title || ""; radiusValue: mixCard.radius; onActivated: mixCard.play() }
            }
        }
    }
}
