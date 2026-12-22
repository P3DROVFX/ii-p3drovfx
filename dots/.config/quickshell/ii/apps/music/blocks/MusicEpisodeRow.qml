import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// Episode row (§7.3): min 112, l2 (playing: sc), group radii 23/6, cover 80 r18,
// title 17/700, description (2 lines), status line, queue + more + ▶ 52.
AbstractButton {
    id: root
    property var item: ({})
    property int itemIndex: 0
    property int count: 1
    readonly property bool current: !!item?.videoId && item.videoId === MusicPlayer.current?.videoId
    readonly property string meta: [item?.date || "", item?.duration || ""].filter(x => x).join(" · ")
    readonly property bool unavailable: item?.available === false

    implicitHeight: Math.max(MusicStyle.episodeRowMinHeight, content.implicitHeight + MusicStyle.gapLarge * 2)
    leftPadding: MusicStyle.gapLarge
    rightPadding: MusicStyle.gap
    hoverEnabled: true
    opacity: unavailable ? MusicStyle.disabledOpacity : 1
    Accessible.name: item?.title || ""
    onClicked: MusicNav.go("episode", { id: item.videoId, title: item.title, item: item })
    HoverHandler { cursorShape: Qt.PointingHandCursor }

    background: Rectangle {
        topLeftRadius: root.itemIndex === 0 ? MusicStyle.trackGroupRadius : MusicStyle.trackInnerRadius
        topRightRadius: topLeftRadius
        bottomLeftRadius: root.itemIndex === root.count - 1 ? MusicStyle.trackGroupRadius : MusicStyle.trackInnerRadius
        bottomRightRadius: bottomLeftRadius
        color: root.current ? MusicStyle.colSecondaryContainer
            : root.down ? MusicStyle.colSurfaceHighest
            : root.hovered || root.visualFocus ? MusicStyle.colSurfaceHigh : MusicStyle.colLayer2
        Behavior on color {
            enabled: MusicStyle.animate
            ColorAnimation { duration: MusicStyle.motionFast.duration }
        }
        MusicFocusRing {
            active: root.visualFocus
            radiusValue: Math.max(topLeftRadius, bottomLeftRadius)
        }
    }

    contentItem: RowLayout {
        id: content
        spacing: MusicStyle.gapLarge
        MusicCover {
            size: MusicStyle.episodeRowCover
            radius: MusicStyle.episodeCardCoverRadius
            url: root.item?.thumbnail || ""
            fallbackSymbol: "podcasts"
            scale: root.down ? 0.97 : (root.hovered || root.visualFocus ? 1.03 : 1)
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
            spacing: MusicStyle.gapTiny
            MusicText {
                Layout.fillWidth: true
                text: root.item?.title || ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: root.current ? MusicStyle.colOnSecondaryContainer
                    : root.hovered || root.visualFocus ? MusicStyle.colPrimary : MusicStyle.colOnSurface
                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                }
                font.pixelSize: MusicStyle.episodeRowTitleSize
                font.weight: MusicStyle.textCardTitleWeight
            }
            MusicText {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.item?.description || ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textBodySize
            }
            RowLayout {
                spacing: MusicStyle.gapSmall
                MusicBadge {
                    visible: root.unavailable
                    text: Translation.tr("Unavailable")
                }
                MusicText {
                    visible: text.length > 0
                    text: root.meta
                    color: MusicStyle.colSubtext
                    font.pixelSize: MusicStyle.textSmallSize
                    font.weight: MusicStyle.textLabelWeight
                }
            }
        }
        MusicIconButton {
            symbol: "queue_music"
            label: Translation.tr("Add to queue")
            size: MusicStyle.iconButtonSmall
            onClicked: MusicPlayer.enqueue(root.item, false)
        }
        MusicIconButton {
            id: more
            symbol: "more_vert"
            label: Translation.tr("More options")
            size: MusicStyle.iconButtonSmall
            onClicked: MusicStore.openMenu("track", root.item, more, 0, 0)
        }
        MusicIconButton {
            symbol: root.current && MusicPlayer.isPlaying ? "pause" : "play_arrow"
            label: Translation.tr("Play")
            kind: root.current ? "filled" : "tonal"
            fillIcon: true
            size: MusicStyle.iconButtonLarge
            iconPx: MusicStyle.iconPlay
            onClicked: root.current ? MusicPlayer.togglePlay() : MusicPlayer.playCollection([root.item], 0, root.item?.podcast || "")
        }
    }
}
