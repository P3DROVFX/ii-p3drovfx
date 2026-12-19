pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music

// 03 Explorar (§9.4): hero with the 2×2 shortcuts, then the service's sections in order.
MusicPage {
    id: root
    readonly property var sections: query.items
    MusicQuery {
        id: query
        params: ({ op: "explore" })
        extract: d => Array.isArray(d) ? d : d?.sections || []
    }
    model: query.ok ? sections : []
    spacing: MusicStyle.gapLarge

    header: Column {
        width: root.width
        spacing: MusicStyle.gapLarge
        MusicHero {
            width: parent.width
            caption: Translation.tr("Discover")
            title: Translation.tr("Explore")
            spec: MusicStyle.heroSpec.explore
            meta: Translation.tr("New releases, charts, moods and episodes from the service.")
            side: GridLayout {
                columns: 2
                rowSpacing: MusicStyle.gap
                columnSpacing: MusicStyle.gap
                MusicShortcutCard {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    title: Translation.tr("Charts")
                    subtitle: Translation.tr("Brazil and Global")
                    symbol: "trending_up"
                    shape: "Sunny"
                    fill: MusicStyle.colTertiaryContainer
                    foreground: MusicStyle.colOnTertiaryContainer
                    onClicked: MusicNav.go("charts")
                }
                MusicShortcutCard {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    title: Translation.tr("New releases")
                    subtitle: Translation.tr("Albums, videos, episodes")
                    symbol: "new_releases"
                    shape: "Cookie9Sided"
                    fill: MusicStyle.colSecondaryContainer
                    foreground: MusicStyle.colOnSecondaryContainer
                    onClicked: MusicNav.go("releases")
                }
                MusicShortcutCard {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    title: Translation.tr("Moods")
                    subtitle: Translation.tr("For every hour")
                    symbol: "mood"
                    shape: "Flower"
                    fill: MusicStyle.colPrimaryContainer
                    foreground: MusicStyle.colOnPrimaryContainer
                    onClicked: MusicNav.go("moods")
                }
                MusicShortcutCard {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    title: Translation.tr("Episodes")
                    subtitle: Translation.tr("New episodes")
                    symbol: "podcasts"
                    shape: "Clover4Leaf"
                    fill: MusicStyle.colSurfaceHighest
                    foreground: MusicStyle.colOnSurface
                    onClicked: MusicNav.go("releases", { tab: "episodes" })
                }
            }
        }
        MusicQueryState {
            width: parent.width
            query: query
        }
    }

    delegate: Loader {
        id: block
        required property var modelData
        required property int index
        width: root.width
        readonly property string kind: MusicStore.sectionKind(modelData)
        readonly property bool videos: (modelData.items || []).some(i => i.videoId && i.type !== "episode")
        sourceComponent: kind === "episodes" ? episodesBlock : shelfBlock
        Component {
            id: shelfBlock
            MusicShelf {
                section: block.modelData
                video: block.videos
                moreLabel: block.kind === "albums" ? Translation.tr("See more") : ""
                onMore: MusicNav.go("releases")
            }
        }
        Component {
            id: episodesBlock
            MusicEpisodeGrid {
                section: block.modelData
                onMore: MusicNav.go("releases", { tab: "episodes" })
            }
        }
    }

    footer: Column {
        width: root.width
        topPadding: MusicStyle.sectionTop
        visible: query.status === "ready"
        MusicSectionHead {
            width: parent.width
            title: Translation.tr("Moods and genres")
            MusicButton {
                kind: "text"
                label: Translation.tr("See all")
                onClicked: MusicNav.go("moods")
            }
        }
        Item { width: 1; height: MusicStyle.sectionHeadGap }
        MusicMoodGrid {
            width: parent.width
            limit: MusicStyle.moodGridLimit
        }
    }
}
