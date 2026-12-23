pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import qs.music

// Section 2 of Home C · Immersive: "Continue listening" — 4 full-bleed 200 px cards
// with cover art, bottom gradient scrim into colLayer1, top-right 48 px play FAB,
// title + subtitle, and a 4 px progress bar on the song in the player.
ColumnLayout {
    id: root
    property string title: Translation.tr("Continue listening")
    property string subtitle: Translation.tr("Pick up where you left off")
    property var items: [] // [{ title, subtitle, coverUrl, item }]
    property bool narrow: false
    signal seeMoreClicked()

    property bool canSeeMore: true
    property int page: 0
    readonly property int perPage: narrow ? 2 : 4
    readonly property int maxPage: Math.max(0, Math.ceil((items ? items.length : 0) / perPage) - 1)
    readonly property var shown: (items || []).slice(page * perPage, (page + 1) * perPage)

    visible: shown.length > 0
    spacing: MusicStyle.gap

    // Header
    RowLayout {
        Layout.fillWidth: true
        spacing: MusicStyle.gapSmall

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
                elide: Text.ElideRight
            }
            MusicText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.subtitle
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textSmallSize
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textSmallLineHeight
                elide: Text.ElideRight
            }
        }

        MusicButton {
            kind: "text"
            size: MusicStyle.buttonHeightSmall
            visible: root.canSeeMore
            label: Translation.tr("See more")
            onClicked: root.seeMoreClicked()
        }
        MusicIconButton {
            symbol: "chevron_left"
            label: Translation.tr("Previous")
            kind: "layer"
            size: MusicStyle.iconButtonSmall
            iconPx: MusicStyle.iconNormal
            isEnabled: root.page > 0
            onClicked: root.page = Math.max(0, root.page - 1)
        }
        MusicIconButton {
            symbol: "chevron_right"
            label: Translation.tr("Next")
            kind: "layer"
            size: MusicStyle.iconButtonSmall
            iconPx: MusicStyle.iconNormal
            isEnabled: root.page < root.maxPage
            onClicked: root.page = Math.min(root.maxPage, root.page + 1)
        }
    }

    // 4-card strip
    RowLayout {
        MusicPageSwipe {
            enabled: root.maxPage > 0
            onTurned: direction => root.page = Math.max(0, Math.min(root.maxPage, root.page + direction))
        }
        Layout.fillWidth: true
        spacing: MusicStyle.gap

        Repeater {
            model: root.shown
            ClippingRectangle {
                id: card
                required property var modelData
                required property int index
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Layout.preferredHeight: MusicStyle.immersiveContinueHeight
                radius: cardTap.pressed ? 22 : (28 + (cardHover.hovered ? MusicStyle.hoverRadiusStep : 0))
                color: MusicStyle.colLayer1
                Behavior on radius {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: MusicStyle.motionFast.type; easing.bezierCurve: MusicStyle.motionFast.bezierCurve }
                }
                transform: Translate {
                    y: cardHover.hovered ? -4 : 0
                    Behavior on y {
                        enabled: MusicStyle.animate
                        NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: MusicStyle.motionFast.type; easing.bezierCurve: MusicStyle.motionFast.bezierCurve }
                    }
                }

                Image {
                    anchors.fill: parent
                    source: card.modelData.coverUrl ? MusicStyle.thumb(card.modelData.coverUrl, 480) : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    cache: true
                    sourceSize.width: 480
                    scale: cardHover.hovered ? 1.06 : 1.0
                    Behavior on scale {
                        enabled: MusicStyle.animate
                        NumberAnimation { duration: MusicStyle.motion.duration; easing.type: MusicStyle.motion.type; easing.bezierCurve: MusicStyle.motion.bezierCurve }
                    }
                }

                // Bottom scrim into colLayer1 so title, subtitle and progress bar stay crisp
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.30; color: ColorUtils.transparentize(MusicStyle.colLayer1, 1.0) }
                        GradientStop { position: 0.62; color: ColorUtils.transparentize(MusicStyle.colLayer1, 0.28) }
                        GradientStop { position: 1.0; color: MusicStyle.colLayer1 }
                    }
                }

                HoverHandler { id: cardHover; cursorShape: Qt.PointingHandCursor }
                function play(): void {
                    const it = card.modelData.item;
                    if (it) MusicStore.activate(it, root.items.map(x => x.item).filter(Boolean), root.page * root.perPage + card.index, root.title);
                }
                TapHandler {
                    id: cardTap
                    onTapped: card.play()
                }
                MusicTapTarget { label: card.modelData.title || ""; radiusValue: 26; onActivated: card.play() }

                // Top-right circular play FAB
                MusicIconButton {
                    anchors.right: parent.right
                    anchors.top: parent.top
                    anchors.rightMargin: 12
                    anchors.topMargin: 12
                    kind: "filled"
                    size: MusicStyle.iconButtonMedium
                    iconPx: MusicStyle.iconLarge
                    symbol: "play_arrow"
                    label: Translation.tr("Play")
                    scale: cardHover.hovered ? 1.08 : 1.0
                    Behavior on scale {
                        enabled: MusicStyle.animate
                        NumberAnimation { duration: MusicStyle.motionFast.duration; easing.type: MusicStyle.motionFast.type; easing.bezierCurve: MusicStyle.motionFast.bezierCurve }
                    }
                    onClicked: {
                        const it = card.modelData.item;
                        if (it) MusicStore.activate(it, root.items.map(x => x.item).filter(Boolean), root.page * root.perPage + card.index, root.title);
                    }
                }

                // Bottom metadata + progress bar
                ColumnLayout {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.leftMargin: 16
                    anchors.rightMargin: 16
                    anchors.bottomMargin: 14
                    spacing: 2

                    MusicText {
                        Layout.fillWidth: true
                        text: card.modelData.title || ""
                        elide: Text.ElideRight
                        color: MusicStyle.colOnSurface
                        font.pixelSize: 18
                        font.weight: Font.Bold
                        lineHeightMode: Text.FixedHeight
                        lineHeight: 22
                    }
                    MusicText {
                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: card.modelData.subtitle || ""
                        elide: Text.ElideRight
                        color: MusicStyle.colSubtext
                        font.pixelSize: MusicStyle.textSmallSize
                        font.weight: Font.DemiBold
                        lineHeightMode: Text.FixedHeight
                        lineHeight: MusicStyle.textSmallLineHeight
                    }
                    // Only the song in the player has a known position.
                    Rectangle {
                        readonly property bool known: !!card.modelData.item?.videoId
                            && card.modelData.item.videoId === MusicPlayer.current?.videoId && MusicPlayer.durationMs > 0
                        visible: known
                        Layout.fillWidth: true
                        Layout.topMargin: 6
                        Layout.preferredHeight: 4
                        radius: 2
                        color: Qt.rgba(MusicStyle.colOnSurface.r, MusicStyle.colOnSurface.g, MusicStyle.colOnSurface.b, 0.18)
                        Rectangle {
                            width: parent.known ? Math.max(8, parent.width * Math.min(1, MusicPlayer.positionMs / MusicPlayer.durationMs)) : 0
                            height: parent.height
                            radius: parent.radius
                            color: MusicStyle.colPrimary
                        }
                    }
                }
            }
        }
    }
}
