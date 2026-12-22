pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// Shared dock row 5: secondary-container releases/albums card + tertiary-container ranked card.
GridLayout {
    id: root
    property bool narrow: false
    property bool linkArtists: false

    property string leftCaption: ""
    property string leftTitle: ""
    property string leftActionLabel: ""
    property var leftItems: []

    property string rightCaption: ""
    property string rightTitle: ""
    property string rightActionLabel: ""
    property var rightItems: []
    property bool showPlayCount: false

    signal leftAction()
    signal leftItemActivated(var item, int index)
    signal rightAction()
    signal rightItemActivated(var item, int index)

    columns: narrow ? 1 : 2
    columnSpacing: MusicStyle.gap
    rowSpacing: MusicStyle.gap

    Rectangle {
        visible: (root.leftItems || []).length > 0
        Layout.fillWidth: true
        Layout.fillHeight: true
        implicitHeight: relCol.implicitHeight + MusicStyle.dockCardPad * 2
        radius: MusicStyle.bannerRadius
        color: MusicStyle.colSecondaryContainer

        ColumnLayout {
            id: relCol
            anchors.fill: parent
            anchors.margins: MusicStyle.dockCardPad
            spacing: MusicStyle.gapLarge

            RowLayout {
                Layout.fillWidth: true
                spacing: MusicStyle.gap
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    MusicDockCaption {
                        Layout.fillWidth: true
                        text: root.leftCaption
                        tint: MusicStyle.colOnSecondaryContainer
                    }
                    MusicText {
                        Layout.fillWidth: true
                        text: root.leftTitle
                        elide: Text.ElideRight
                        color: MusicStyle.colOnSecondaryContainer
                        font.pixelSize: MusicStyle.dockReleasesTitleSize
                        font.weight: MusicStyle.dockReleasesTitleWeight
                        lineHeightMode: Text.FixedHeight
                        lineHeight: MusicStyle.dockReleasesTitleLineHeight
                    }
                }
                MusicButton {
                    visible: root.leftActionLabel.length > 0
                    symbol: "arrow_forward"
                    label: root.leftActionLabel
                    kind: "high"
                    onClicked: root.leftAction()
                }
            }

            // The covers grow with the card (up to dockReleaseCoverMax) and sit on its foot:
            // the card is as tall as the ranking beside it, so a fixed cover size left a hole.
            Item { Layout.fillHeight: true }
            RowLayout {
                Layout.fillWidth: true
                spacing: MusicStyle.gapLarge
                Repeater {
                    model: root.leftItems || []
                    AbstractButton {
                        id: rel
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        Layout.maximumWidth: MusicStyle.dockReleaseCoverMax
                        Layout.alignment: Qt.AlignBottom
                        hoverEnabled: true
                        Accessible.name: modelData?.title || ""
                        onClicked: root.leftItemActivated(modelData, index)
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        background: null
                        contentItem: ColumnLayout {
                            spacing: MusicStyle.gapTiny
                            MusicCover {
                                id: relCover
                                Layout.fillWidth: true
                                Layout.preferredHeight: width
                                size: width
                                radius: MusicStyle.cardCoverRadius
                                shape: MusicStyle.dockReleaseShapes[rel.index % MusicStyle.dockReleaseShapes.length]
                                url: rel.modelData?.thumbnail || ""
                                scale: rel.down ? 0.97 : (rel.hovered || rel.visualFocus ? 1.03 : 1)
                                Behavior on scale {
                                    enabled: MusicStyle.animate
                                    NumberAnimation {
                                        duration: MusicStyle.motionFast.duration
                                        easing.type: MusicStyle.motionFast.type
                                        easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                                    }
                                }
                                MusicFocusRing {
                                    active: rel.visualFocus
                                    radiusValue: relCover.radius
                                }
                            }
                            MusicText {
                                id: relTitle
                                Layout.fillWidth: true
                                Layout.topMargin: MusicStyle.gapTiny
                                text: rel.modelData?.title || ""
                                elide: Text.ElideRight
                                color: MusicStyle.colOnSecondaryContainer
                                opacity: rel.down ? 0.72 : (rel.hovered || rel.visualFocus ? 0.92 : 1)
                                Behavior on opacity {
                                    enabled: MusicStyle.animate
                                    NumberAnimation { duration: MusicStyle.motionFast.duration }
                                }
                                font.pixelSize: MusicStyle.textLabelSize
                                font.weight: MusicStyle.textLabelWeight

                                MusicLinkUnderline {
                                    anchors.left: parent.left
                                    anchors.bottom: parent.bottom
                                    active: rel.hovered || rel.visualFocus
                                    activeOpacity: 0.85
                                    lineWidth: Math.min(relTitle.paintedWidth, relTitle.width)
                                    thickness: 1
                                    color: MusicStyle.colOnSecondaryContainer
                                }
                            }
                            MusicArtistLinks {
                                visible: root.linkArtists && (hasLinks || fallbackText.length > 0)
                                Layout.fillWidth: true
                                artists: root.linkArtists && rel.modelData?.type !== "artist" ? MusicNav.artistsOf(rel.modelData) : []
                                prefixText: rel.modelData?.type === "album" ? Translation.tr("Album") + " · "
                                    : rel.modelData?.type === "playlist" ? Translation.tr("Playlist") + " · " : ""
                                fallbackText: root.linkArtists ? MusicStore.cardSubtitle(rel.modelData) : ""
                                color: MusicStyle.colOnSecondaryContainer
                                hoverColor: MusicStyle.colOnSecondaryContainer
                                baseOpacity: 0.8
                                hoverOpacity: 1.0
                                pixelSize: MusicStyle.textSmallSize
                                weight: MusicStyle.textSmallWeight
                                lineHeightMode: Text.FixedHeight
                                lineHeight: MusicStyle.textSmallLineHeight
                            }
                            MusicText {
                                visible: !root.linkArtists && text.length > 0
                                Layout.fillWidth: true
                                text: rel.modelData?.artist || ""
                                elide: Text.ElideRight
                                color: MusicStyle.colOnSecondaryContainer
                                opacity: 0.8
                                font.pixelSize: MusicStyle.textSmallSize
                                font.weight: MusicStyle.textSmallWeight
                            }
                        }
                    }
                }
            }
            Item { Layout.fillHeight: true }
        }
    }

    Rectangle {
        visible: (root.rightItems || []).length > 0
        Layout.preferredWidth: root.narrow ? -1 : MusicStyle.dockChartWidth
        Layout.fillWidth: root.narrow || (root.leftItems || []).length === 0
        Layout.fillHeight: true
        implicitHeight: chartCol.implicitHeight + MusicStyle.dockCardPad * 2
        radius: MusicStyle.bannerRadius
        color: MusicStyle.colTertiaryContainer

        ColumnLayout {
            id: chartCol
            anchors.fill: parent
            anchors.margins: MusicStyle.dockCardPad
            spacing: MusicStyle.gapSmall

            RowLayout {
                Layout.fillWidth: true
                MusicDockCaption {
                    Layout.fillWidth: true
                    text: root.rightCaption
                    tint: MusicStyle.colOnTertiaryContainer
                }
                MusicIconButton {
                    visible: root.rightActionLabel.length > 0
                    symbol: "arrow_forward"
                    label: root.rightActionLabel
                    kind: "ontc-soft"
                    size: MusicStyle.dockArrow
                    iconPx: MusicStyle.iconSmall
                    onClicked: root.rightAction()
                }
            }
            MusicText {
                Layout.fillWidth: true
                Layout.bottomMargin: MusicStyle.gapTiny
                text: root.rightTitle
                elide: Text.ElideRight
                color: MusicStyle.colOnTertiaryContainer
                font.pixelSize: MusicStyle.textCardTitleLargeSize
                font.weight: MusicStyle.textCardTitleWeight
            }
            Repeater {
                model: root.rightItems || []
                AbstractButton {
                    id: rank
                    required property var modelData
                    required property int index
                    Layout.fillWidth: true
                    implicitHeight: MusicStyle.dockChartCover + MusicStyle.gap
                    hoverEnabled: true
                    Accessible.name: modelData?.title || ""
                    onClicked: root.rightItemActivated(modelData, index)
                    HoverHandler { cursorShape: Qt.PointingHandCursor }
                    background: Rectangle {
                        radius: MusicStyle.radiusSmall
                        color: rank.down ? MusicStyle.colOnTertiaryContainerSoftActive
                            : rank.hovered || rank.visualFocus ? MusicStyle.colOnTertiaryContainerSoft
                            : Qt.rgba(MusicStyle.colOnTertiaryContainerSoft.r, MusicStyle.colOnTertiaryContainerSoft.g, MusicStyle.colOnTertiaryContainerSoft.b, 0)
                        Behavior on color {
                            enabled: MusicStyle.animate
                            ColorAnimation { duration: MusicStyle.motionFast.duration }
                        }
                        MusicFocusRing {
                            active: rank.visualFocus
                            radiusValue: parent.radius
                            ringColor: MusicStyle.colOnTertiaryContainer
                        }
                    }
                    contentItem: RowLayout {
                        spacing: MusicStyle.gap
                        MusicText {
                            Layout.preferredWidth: MusicStyle.dockChartRankSize
                            text: String(rank.index + 1)
                            horizontalAlignment: Text.AlignHCenter
                            color: MusicStyle.colOnTertiaryContainer
                            font.pixelSize: MusicStyle.dockChartRankSize
                            font.weight: Font.ExtraBold
                            font.features: MusicStyle.tabular
                        }
                        MusicCover {
                            size: MusicStyle.dockChartCover
                            radius: MusicStyle.radiusCoverSmall
                            url: rank.modelData?.thumbnail || ""
                            scale: rank.down ? 0.96 : (rank.hovered || rank.visualFocus ? 1.04 : 1)
                            Behavior on scale {
                                enabled: MusicStyle.animate
                                NumberAnimation {
                                    duration: MusicStyle.motionFast.duration
                                    easing.type: MusicStyle.motionFast.type
                                    easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                                }
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            MusicText {
                                Layout.fillWidth: true
                                text: rank.modelData?.title || ""
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: MusicStyle.colOnTertiaryContainer
                                font.pixelSize: MusicStyle.textLabelSize
                                font.weight: MusicStyle.textLabelWeight
                            }
                            MusicArtistLinks {
                                visible: root.linkArtists && (hasLinks || fallbackText.length > 0)
                                Layout.fillWidth: true
                                artists: root.linkArtists && rank.modelData?.type !== "artist" ? MusicNav.artistsOf(rank.modelData) : []
                                fallbackText: root.linkArtists ? MusicStore.subtitle(rank.modelData) : ""
                                color: MusicStyle.colOnTertiaryContainer
                                hoverColor: MusicStyle.colOnTertiaryContainer
                                baseOpacity: 0.8
                                hoverOpacity: 1.0
                                pixelSize: MusicStyle.textSmallSize
                                weight: MusicStyle.textSmallWeight
                                lineHeightMode: Text.FixedHeight
                                lineHeight: MusicStyle.textSmallLineHeight
                            }
                            MusicText {
                                visible: !root.linkArtists && text.length > 0
                                Layout.fillWidth: true
                                text: rank.modelData?.artist || ""
                                textFormat: Text.PlainText
                                elide: Text.ElideRight
                                color: MusicStyle.colOnTertiaryContainer
                                font.pixelSize: MusicStyle.textSmallSize
                                opacity: 0.8
                            }
                        }
                        MusicText {
                            visible: root.showPlayCount && Number(rank.modelData?.playCount || 0) > 0
                            text: String(rank.modelData?.playCount || 0) + "×"
                            color: MusicStyle.colOnTertiaryContainer
                            font.pixelSize: MusicStyle.textSmallSize
                            font.features: MusicStyle.tabular
                            opacity: 0.85
                        }
                    }
                }
            }
        }
    }
}
