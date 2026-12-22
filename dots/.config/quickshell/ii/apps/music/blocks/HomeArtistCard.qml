pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common.functions
import qs.services
import qs.music

// An artist and their records. dock = tall photo beside a carousel of albums; immersive =
// the photo fills the band, the name set huge on it, albums along the foot.
Item {
    id: root
    property var block: ({})
    property string look: "dock"
    property bool narrow: false
    readonly property bool scene: look === "immersive"
    readonly property var artist: block?.artist || ({})
    readonly property var albums: block?.albums || []
    readonly property var tracks: block?.tracks || []
    readonly property string reason: block?.reason === "yours" ? Translation.tr("From an artist you play") : Translation.tr("An artist to discover")
    implicitHeight: scene ? MusicStyle.feedSceneHeight
        : narrow ? MusicStyle.feedSideWidth * 2 + MusicStyle.gap : MusicStyle.feedSideWidth

    component Actions: Row {
        spacing: MusicStyle.gapSmall
        MusicButton {
            visible: root.tracks.length > 0
            symbol: "play_arrow"
            fillIcon: true
            label: Translation.tr("Play")
            onClicked: MusicPlayer.playCollection(root.tracks, 0, root.artist.title || "")
        }
        MusicButton {
            kind: "tonal"
            label: Translation.tr("Open artist")
            onClicked: MusicNav.openArtist(root.artist.title || "", root.artist.browseId || "")
        }
    }

    // ── dock ─────────────────────────────────────────────────────────────────
    Loader {
        anchors.fill: parent
        active: !root.scene
        sourceComponent: Item {
            HomeCoverCard {
                id: photo
                width: root.narrow ? parent.width : MusicStyle.feedArtistWidth
                height: MusicStyle.feedSideWidth
                radius: MusicStyle.bannerRadius
                decode: 720
                item: root.artist
                caption: root.reason
                titleSize: MusicStyle.feedTitleSize
                showSubtitle: false
            }
            HomeCarousel {
                x: root.narrow ? 0 : photo.width + MusicStyle.gapSmall
                y: root.narrow ? photo.height + MusicStyle.gap : 0
                width: parent.width - x
                cardHeight: MusicStyle.feedSideWidth
                section: ({ items: root.albums })
            }
        }
    }

    // ── immersive ────────────────────────────────────────────────────────────
    Loader {
        anchors.fill: parent
        active: root.scene
        sourceComponent: Rectangle {
            id: band
            readonly property color base: Qt.rgba(MusicStyle.colPrimaryContainer.r, MusicStyle.colPrimaryContainer.g, MusicStyle.colPrimaryContainer.b, 1)
            radius: MusicStyle.bannerRadius
            color: base
            clip: true
            HomeScenePhoto {
                anchors.fill: parent
                url: root.artist.thumbnail || ""
                base: band.base
                radius: band.radius
            }
            Column {
                x: MusicStyle.tasteHeroPad
                y: MusicStyle.tasteHeroPad
                width: Math.min(parent.width - x * 2, parent.width * 0.7)
                spacing: MusicStyle.gapSmall
                MusicDockCaption {
                    width: parent.width
                    text: root.reason
                    tint: MusicStyle.colOnPrimaryContainer
                }
                MusicText {
                    width: parent.width
                    text: root.artist.title || ""
                    textFormat: Text.PlainText
                    axes: MusicStyle.axesDisplay
                    color: MusicStyle.colOnPrimaryContainer
                    elide: Text.ElideRight
                    font.pixelSize: root.narrow ? MusicStyle.tasteHeroTitleNarrow : MusicStyle.feedSceneTitle
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: MusicStyle.feedTitleSize
                    lineHeightMode: Text.ProportionalHeight
                    lineHeight: MusicStyle.collectionTitleLine
                }
                Actions {}
            }
            HomeStrip {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: MusicStyle.tasteHeroPad
                height: MusicStyle.feedSceneCard
                spacing: MusicStyle.gap
                step: MusicStyle.feedSceneCard + spacing
                model: root.albums
                delegate: HomeCoverCard {
                    required property var modelData
                    required property int index
                    width: MusicStyle.feedSceneCard
                    height: width
                    decode: 300
                    titleSize: MusicStyle.textBodySize
                    showSubtitle: false
                    item: modelData
                    list: root.albums
                    itemIndex: index
                }
            }
        }
    }
}
