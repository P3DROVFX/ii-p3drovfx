pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import qs.services
import qs.music

// Shelf card (§7.3): square cover (circle for artists), title, subtitle.
// The ▶ on hover plays without leaving the page; the rest opens the item.
AbstractButton {
    id: root
    property var item: ({})
    property var list: []
    property int itemIndex: 0
    property string sourceName: ""
    property real cardWidth: MusicStyle.cardWidth
    property string shape: ""
    property real coverHeight: cardWidth   // 16:9 video cards pass videoCardHeight
    property string subtitleOverride: ""

    readonly property bool current: !!item?.videoId && item.videoId === MusicPlayer.current?.videoId
    readonly property bool showPlay: cardHover.hovered || visualFocus || current
    readonly property var artistLinks: root.subtitleOverride.length === 0 ? MusicNav.artistsOf(root.item) : []
    readonly property string typePrefix: root.item?.type === "album" ? Translation.tr("Album")
        : root.item?.type === "playlist" ? Translation.tr("Playlist") : ""

    width: cardWidth
    implicitHeight: content.implicitHeight
    padding: 0
    hoverEnabled: true
    background: null
    Accessible.name: item?.title || ""
    onClicked: MusicStore.activate(item, list, itemIndex, sourceName)

    TapHandler {
        acceptedButtons: Qt.RightButton
        onTapped: (point) => {
            const p = root.mapToItem(null, point.position.x, point.position.y);
            MusicStore.openMenu(root.item?.videoId ? "track" : "collection", root.item, null, p.x, p.y);
        }
    }
    HoverHandler {
        id: cardHover
        cursorShape: Qt.PointingHandCursor
    }
    readonly property bool engaged: cardHover.hovered || root.visualFocus

    contentItem: Column {
        id: content
        spacing: MusicStyle.gapSmall
        MusicCover {
            id: cover
            width: root.cardWidth
            height: root.coverHeight
            size: root.cardWidth
            url: root.item?.thumbnail || ""
            shape: root.shape
            // Hover morphs the corners (shape is state): squares round further, circles square off.
            radius: root.item?.type === "artist" ? (root.engaged ? MusicStyle.cardCoverRadiusHover : MusicStyle.pill(size))
                : (root.engaged ? MusicStyle.cardCoverRadiusHover : MusicStyle.cardCoverRadius)
            scale: root.down ? 0.985 : (root.engaged ? 1.02 : 1)
            Behavior on radius {
                enabled: MusicStyle.animate
                NumberAnimation {
                    duration: MusicStyle.motion.duration
                    easing.type: MusicStyle.motion.type
                    easing.bezierCurve: MusicStyle.motion.bezierCurve
                }
            }
            Behavior on scale {
                enabled: MusicStyle.animate
                NumberAnimation {
                    duration: MusicStyle.motionFast.duration
                    easing.type: MusicStyle.motionFast.type
                    easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                }
            }
            MusicFocusRing {
                active: root.visualFocus
                radiusValue: cover.radius
            }

            // Duration over a 16:9 thumbnail: the one fixed colour (scrim over arbitrary art).
            Rectangle {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: MusicStyle.cardPlayMargin
                visible: root.coverHeight !== root.cardWidth && !root.showPlay && !!root.item?.duration
                height: MusicStyle.videoBadgeHeight
                width: durationText.implicitWidth + MusicStyle.cardPlayMargin * 2
                radius: height / 2
                color: MusicStyle.colMediaScrim
                MusicText {
                    id: durationText
                    anchors.centerIn: parent
                    text: MusicStyle.formatDuration(root.item?.duration || 0)
                    color: MusicStyle.colOnMedia
                    font.pixelSize: MusicStyle.textCaptionSize
                    font.weight: MusicStyle.textCaptionWeight
                }
            }

            Loader {
                id: playButton
                readonly property bool hovered: item?.hovered ?? false
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: MusicStyle.cardPlayMargin
                active: root.showPlay && root.item?.type !== "artist"
                sourceComponent: MusicIconButton {
                size: MusicStyle.iconButton
                iconPx: MusicStyle.iconLarge
                kind: "filled"
                fillIcon: true
                symbol: root.current ? "graphic_eq" : "play_arrow"
                label: Translation.tr("Play")
                onClicked: root.current ? MusicPlayer.togglePlay() : MusicStore.playContainer(root.item, root.sourceName)
                }
            }
        }
        Column {
            width: root.cardWidth
            spacing: 0
            MusicText {
                id: cardTitle
                width: parent.width
                text: root.item?.title || ""
                textFormat: Text.PlainText
                elide: Text.ElideRight
                color: root.current || root.engaged ? MusicStyle.colPrimary : MusicStyle.colOnSurface
                opacity: root.down ? 0.76 : 1
                Behavior on color {
                    enabled: MusicStyle.animate
                    ColorAnimation { duration: MusicStyle.motionFast.duration }
                }
                Behavior on opacity {
                    enabled: MusicStyle.animate
                    NumberAnimation { duration: MusicStyle.motionFast.duration }
                }
                font.pixelSize: MusicStyle.textLabelSize
                font.weight: MusicStyle.textLabelWeight
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textLabelLineHeight

                MusicLinkUnderline {
                    anchors.left: parent.left
                    anchors.bottom: parent.bottom
                    active: root.engaged
                    activeOpacity: 0.85
                    lineWidth: Math.min(cardTitle.paintedWidth, cardTitle.width)
                    thickness: 1
                    color: cardTitle.color
                }
            }
            MusicArtistLinks {
                width: parent.width
                visible: hasLinks || fallbackText.length > 0
                artists: root.item?.type !== "artist" ? root.artistLinks : []
                prefixText: root.typePrefix.length > 0 ? root.typePrefix + " · " : ""
                fallbackText: root.subtitleOverride || MusicStore.cardSubtitle(root.item)
                color: MusicStyle.colSubtext
                hoverColor: MusicStyle.colPrimary
                pixelSize: MusicStyle.textSmallSize
                weight: MusicStyle.textSmallWeight
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textSmallLineHeight
            }
        }
    }
}
