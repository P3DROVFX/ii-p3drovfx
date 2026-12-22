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
    readonly property real stoppedAt: MusicStats.episodePosition(ep.videoId)
    readonly property real shownPos: current ? MusicPlayer.positionMs : stoppedAt
    readonly property real shownDur: current ? MusicPlayer.durationMs : MusicStats.episodeDuration(ep.videoId)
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
                    visible: root.current || root.stoppedAt > 0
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
                                text: root.current && MusicPlayer.isPlaying
                                    ? Translation.tr("Playing · %1").arg(MusicStyle.formatTime(MusicPlayer.positionMs))
                                    : root.current && MusicPlayer.isLoading
                                        ? Translation.tr("Loading…")
                                        : Translation.tr("You stopped at %1").arg(MusicStyle.formatTime(root.shownPos))
                                color: MusicStyle.colOnSecondaryContainer
                                font.pixelSize: MusicStyle.textLabelSize
                                font.weight: MusicStyle.textLabelWeight
                            }
                            MusicText {
                                visible: root.shownDur > 0
                                text: Translation.tr("%1 left").arg(MusicStyle.longDuration(Math.max(0, Math.round((root.shownDur - root.shownPos) / 1000))))
                                color: MusicStyle.colOnSecondaryContainer
                                font.pixelSize: MusicStyle.textSmallSize
                                font.weight: MusicStyle.textCardTitleWeight
                            }
                        }
                        MusicSeekBar {
                            visible: root.current
                            Layout.fillWidth: true
                        }
                        Rectangle {
                            visible: !root.current && root.shownDur > 0
                            Layout.fillWidth: true
                            implicitHeight: 4
                            radius: 2
                            color: MusicStyle.colLayer2
                            Rectangle {
                                width: parent.width * Math.min(1, root.shownPos / Math.max(1, root.shownDur))
                                height: parent.height
                                radius: 2
                                color: MusicStyle.colPrimary
                            }
                        }
                    }
                }
            }
            MusicButton {
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: root.current && MusicPlayer.isPlaying ? "pause" : "play_arrow"
                label: root.current && MusicPlayer.isPlaying ? Translation.tr("Pause") : !root.current && root.stoppedAt > 0 ? Translation.tr("Continue") : Translation.tr("Play")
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
