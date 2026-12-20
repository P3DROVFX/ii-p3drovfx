pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.music
import "SourceHelpers.js" as SH

// 03 Explorar (§9.4): hero with the 2×2 shortcuts, then the service's sections in order.
MusicPage {
    id: root
    readonly property var sourceGenres: MusicSources.online ? [] : SH.genresFromTracks(SH.normalizeTracks(MusicSources.tracks, MusicSources.current))
    readonly property var sourceDecades: {
        if (!MusicSources.local) return [];
        const tracks = SH.normalizeTracks(MusicSources.tracks, MusicSources.current);
        const counts = Object.create(null);
        for (const t of tracks) {
            const raw = t?.year ?? t?.date ?? "";
            const n = Number(raw);
            let y = (isFinite(n) && n >= 1000 && n <= 2100) ? Math.floor(n) : 0;
            if (!y && raw) {
                const m = String(raw).match(/(?:^|\D)(\d{4})(?:\D|$)/);
                if (m) {
                    const parsed = Number(m[1]);
                    if (parsed >= 1000 && parsed <= 2100) y = parsed;
                }
            }
            if (!y) continue;
            const dec = Math.floor(y / 10) * 10;
            counts[dec] = (counts[dec] || 0) + 1;
        }
        return Object.keys(counts)
            .map(k => ({ decade: Number(k), count: counts[k] }))
            .sort((a, b) => b.decade - a.decade);
    }
    readonly property var sections: query.items
    MusicQuery {
        id: query
        params: MusicSources.online ? ({ op: "explore" }) : null
        extract: d => Array.isArray(d) ? d : d?.sections || []
    }
    model: MusicSources.online && query.ok ? sections : []
    spacing: MusicStyle.gapLarge

    header: Column {
        width: root.width
        spacing: MusicStyle.gapLarge
        SourceStateBanner {
            width: parent.width
        }
        MusicHero {
            width: parent.width
            caption: MusicSources.online ? Translation.tr("Discover")
                : MusicSources.local ? Translation.tr("Local library")
                : MusicSources.name
            title: Translation.tr("Explore")
            spec: MusicStyle.heroSpec.explore
            meta: MusicSources.online
                ? Translation.tr("New releases, charts, moods and episodes from the service.")
                : MusicSources.local
                ? Translation.tr("Genres and decades read from your local file tags.")
                : Translation.tr("Genres from %1.").arg(MusicSources.name)
            side: MusicSources.online ? onlineShortcuts : null
        }
        Component {
            id: onlineShortcuts
            GridLayout {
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
            visible: MusicSources.online
            query: query
        }
        Column {
            width: parent.width
            visible: !MusicSources.online
            opacity: MusicSources.currentOffline ? 0.38 : 1
            spacing: MusicStyle.sectionHeadGap
            MusicSectionHead {
                width: parent.width
                visible: root.sourceGenres.length > 0
                title: Translation.tr("Genres")
            }
            GridLayout {
                width: parent.width
                visible: root.sourceGenres.length > 0
                columns: root.width < MusicStyle.narrowBreakpoint ? 2 : 4
                columnSpacing: MusicStyle.gap
                rowSpacing: MusicStyle.gap
                Repeater {
                    model: root.sourceGenres
                    MusicMoodTile {
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        label: modelData.title
                        symbol: MusicStore.moodIcon(modelData.title)
                        colorIndex: index
                        onClicked: MusicNav.go("mood", { id: modelData.title, title: modelData.title, sourceGenre: true })
                    }
                }
            }
            MusicSectionHead {
                width: parent.width
                visible: MusicSources.local && root.sourceDecades.length > 0
                title: Translation.tr("Decades")
            }
            GridLayout {
                width: parent.width
                visible: MusicSources.local && root.sourceDecades.length > 0
                columns: root.width < MusicStyle.narrowBreakpoint ? 2 : 4
                columnSpacing: MusicStyle.gap
                rowSpacing: MusicStyle.gap
                Repeater {
                    model: root.sourceDecades
                    MusicMoodTile {
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        label: Translation.tr("%1s").arg(modelData.decade)
                        symbol: "calendar_month"
                        colorIndex: index + root.sourceGenres.length
                        onClicked: MusicNav.go("mood", {
                            id: "decade:" + modelData.decade,
                            title: Translation.tr("%1s").arg(modelData.decade),
                            sourceDecade: modelData.decade
                        })
                    }
                }
            }
            MusicEmptyState {
                width: parent.width
                visible: !MusicSources.loading && root.sourceGenres.length === 0 && (!MusicSources.local || root.sourceDecades.length === 0)
                kind: "empty"
                symbol: "category"
                title: MusicSources.local
                    ? Translation.tr("No genres or decades found")
                    : Translation.tr("No genres found")
                text: MusicSources.local
                    ? Translation.tr("Add genre or year tags to your audio files or open Library to browse folders.")
                    : Translation.tr("No genre metadata available from this server.")
            }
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
        visible: MusicSources.online && query.status === "ready"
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
