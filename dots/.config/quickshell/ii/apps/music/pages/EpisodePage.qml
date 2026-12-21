pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// 16 Episódio (§9.17): caption with date and duration, cover + podcast link card, progress
// card when it is the current episode, "About", and three more episodes from the show.
MusicPage {
    id: root
    readonly property var ep: query.data || args.item || ({})
    readonly property bool current: !!ep.videoId && ep.videoId === MusicPlayer.current?.videoId
    readonly property var more: (showQuery.data?.episodes || []).filter(e => e.videoId !== ep.videoId).slice(0, MusicStyle.dockEpisodes)
    MusicQuery {
        id: query
        params: root.args.id ? { op: "episode", videoId: root.args.id } : null
        extract: d => []
    }
    MusicQuery {
        id: showQuery
        params: root.ep.browseId ? { op: "podcast", browseId: root.ep.browseId } : null
        extract: d => d?.episodes || []
    }
    model: root.more
    delegate: MusicEpisodeRow {
        required property var modelData
        required property int index
        width: root.width
        item: Object.assign({ podcast: showQuery.data?.title || "" }, modelData)
        itemIndex: index
        count: root.more.length
    }
    header: Column {
        width: root.width
        spacing: MusicStyle.gap
        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.episode
            caption: [Translation.tr("Episode"), root.ep.date || "", root.ep.duration || ""].filter(x => x).join(" · ")
            title: root.ep.title || root.args.title || ""
            side: ColumnLayout {
                spacing: MusicStyle.gap
                RowLayout {
                    spacing: MusicStyle.gap
                    MusicCover {
                        size: MusicStyle.heroEpisodeCover
                        shape: "Cookie9Sided"
                        url: root.ep.thumbnail || ""
                        fallbackSymbol: "podcasts"
                    }
                    MusicBanner {
                        Layout.fillWidth: true
                        visible: !!root.ep.browseId
                        caption: Translation.tr("Podcast")
                        title: showQuery.data?.title || ""
                        background: MusicStyle.colSurfaceHighest
                        foreground: MusicStyle.colOnSurface
                        ornamentShape: "Clover4Leaf"
                        MusicButton {
                            kind: "text"
                            label: Translation.tr("Open podcast")
                            onClicked: MusicNav.go("podcast", { id: root.ep.browseId, title: showQuery.data?.title || "" })
                        }
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    visible: root.current
                    implicitHeight: progressCol.implicitHeight + MusicStyle.sideCardPad * 2
                    radius: MusicStyle.bannerRadius
                    color: MusicStyle.colSecondaryContainer
                    ColumnLayout {
                        id: progressCol
                        anchors.fill: parent
                        anchors.margins: MusicStyle.sideCardPad
                        spacing: MusicStyle.gapSmall
                        RowLayout {
                            MusicText {
                                Layout.fillWidth: true
                                text: MusicPlayer.isPlaying
                                    ? Translation.tr("Playing · %1").arg(MusicStyle.formatTime(MusicPlayer.positionMs))
                                    : MusicPlayer.isLoading
                                        ? Translation.tr("Loading…")
                                        : Translation.tr("You stopped at %1").arg(MusicStyle.formatTime(MusicPlayer.positionMs))
                                color: MusicStyle.colOnSecondaryContainer
                                font.pixelSize: MusicStyle.textLabelSize
                                font.weight: MusicStyle.textLabelWeight
                            }
                            MusicText {
                                text: Translation.tr("%1 left").arg(MusicStyle.longDuration(Math.max(0, Math.round((MusicPlayer.durationMs - MusicPlayer.positionMs) / 1000))))
                                color: MusicStyle.colOnSecondaryContainer
                                font.pixelSize: MusicStyle.textSmallSize
                                font.weight: MusicStyle.textCardTitleWeight
                            }
                        }
                        MusicSeekBar {
                            Layout.fillWidth: true
                        }
                    }
                }
            }
            MusicButton {
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: root.current && MusicPlayer.isPlaying ? "pause" : "play_arrow"
                label: root.current && MusicPlayer.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                onClicked: root.current ? MusicPlayer.togglePlay() : MusicPlayer.playCollection([root.ep], 0, showQuery.data?.title || "")
            }
            MusicButton {
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "queue_music"
                label: Translation.tr("Add to queue")
                onClicked: MusicPlayer.enqueue(root.ep, false)
            }
        }
        MusicPane {
            width: parent.width
            visible: !!root.ep.description
            title: Translation.tr("About the episode")
            MusicText {
                Layout.fillWidth: true
                text: root.ep.description || ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                color: MusicStyle.colOnSurface
                font.pixelSize: MusicStyle.textBodyLargeSize
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textBodyLargeLineHeight
            }
        }
        MusicQueryState {
            width: parent.width
            query: query
            emptyTitle: Translation.tr("Episode not found")
        }
        MusicSectionHead {
            width: parent.width
            visible: root.more.length > 0
            title: Translation.tr("More episodes")
        }
    }
    footer: Item { width: root.width; height: MusicStyle.gapLarge }
}
