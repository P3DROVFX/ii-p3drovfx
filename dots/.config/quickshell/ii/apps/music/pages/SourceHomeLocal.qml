pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music
import "SourceHelpers.js" as SH

// Início A — fonte Local (matching prototype PNG).
// Reuses existing MusicChipRow, MusicShelf, MusicQuickRow, MusicBanner, MusicEmptyState.
ListView {
    id: root
    objectName: "musicSourceHomeLocal"
    readonly property bool narrow: width < MusicStyle.narrowBreakpoint - MusicStyle.railCompactWidth
    readonly property bool noFolders: (MusicSources.folders || []).length === 0
    readonly property var rawTracks: {
        void MusicCatalogIndex.catalogVersion;
        return MusicCatalogIndex.tracks();
    }
    readonly property var filteredTracks: {
        if (selectedFilter === "all") return rawTracks;
        if (selectedFilter === "played") void MusicCatalogIndex.playCountVersion;
        return SH.filterTracksByChip(rawTracks, selectedFilter);
    }
    readonly property var albums: {
        void MusicCatalogIndex.catalogVersion;
        return selectedFilter === "all" ? MusicCatalogIndex.albums() : SH.albumsFromTracks(filteredTracks, "local");
    }
    readonly property var artists: {
        void MusicCatalogIndex.catalogVersion;
        return selectedFilter === "all" ? MusicCatalogIndex.artists() : SH.artistsFromTracks(filteredTracks, "local");
    }
    readonly property var genres: {
        void MusicCatalogIndex.catalogVersion;
        return MusicCatalogIndex.genres();
    }
    readonly property var historyTracks: {
        void MusicCatalogIndex.catalogVersion;
        void MusicCatalogIndex.historyVersion;
        return MusicCatalogIndex.history();
    }
    readonly property var rootFolders: SH.directSubfolders(rawTracks, MusicSources.folders, "")
    property string selectedFilter: "all"

    readonly property var filterChips: {
        const chips = [
            { id: "all", label: Translation.tr("All") },
            { id: "recent", label: Translation.tr("Recently added") },
            { id: "played", label: Translation.tr("Most played") }
        ];
        for (const g of genres.slice(0, 6))
            chips.push({ id: "genre:" + g.title, label: g.title });
        return chips;
    }

    readonly property var sectionsModel: {
        if (noFolders || rawTracks.length === 0) return [];
        const out = [];
        if (historyTracks.length > 0) out.push("again");
        if (filteredTracks.length > 0) out.push("quick");
        if (albums.length > 0) out.push("recent");
        out.push("banner");
        if (rootFolders.length > 0) out.push("folders");
        if (artists.length > 0) out.push("artists");
        return out;
    }

    model: sectionsModel
    clip: true
    boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
    spacing: MusicStyle.sectionTop
    bottomMargin: MusicStore.homeStyle === "dock" ? MusicStore.dockReserve
        : MusicPlayer.hasTrack ? MusicStyle.contentBottomRail : MusicStyle.contentBottomNoPlayer
    cacheBuffer: height / 2
    ScrollBar.vertical: ScrollBar {}
    TouchpadScrollHandler {
        id: scrollHandler
        flickable: root
        forceEnabled: true
        bounce: MusicStyle.scrollBounce
    }

    Component.onCompleted: {
        MusicNav.captureViewFn = () => ({ scrollY: root.contentY - root.originY });
        restoreY = MusicNav.current?.view?.scrollY || 0;
    }
    property real restoreY: 0
    onCountChanged: {
        if (count > 0 && restoreY > 0) {
            const y = restoreY;
            restoreY = 0;
            Qt.callLater(() => {
                scrollHandler.stop();
                root.contentY = root.originY + y;
            });
        }
    }

    header: Column {
        width: root.width
        spacing: MusicStyle.gap
        bottomPadding: MusicStyle.gapLarge

        SourceStateBanner {
            width: parent.width
        }

        MusicChipRow {
            width: parent.width
            visible: !root.noFolders && root.rawTracks.length > 0 && items.length > 1
            items: root.filterChips
            selectedId: root.selectedFilter
            onSelected: id => {
                root.selectedFilter = id;
                root.positionViewAtBeginning();
            }
        }

        MusicSkeleton {
            width: parent.width
            height: visible ? root.height * 0.7 : 0
            visible: !root.noFolders && MusicSources.loading && root.rawTracks.length === 0
        }
    }

    // Empty state: no local folders configured
    MusicEmptyState {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(40, root.height * 0.25)
        visible: root.noFolders
        kind: "empty"
        symbol: "create_new_folder"
        title: Translation.tr("Choose your music folders")
        text: Translation.tr("The app reads tags and covers from your files. Nothing leaves this computer.")
        actionLabel: Translation.tr("Choose folder")
        onAction: MusicSources.addFolder()
    }

    // Empty state: folders exist but no tracks found yet (and not scanning/loading)
    MusicEmptyState {
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(40, root.height * 0.25)
        visible: !root.noFolders && !MusicSources.loading && !MusicSources.scanning && root.rawTracks.length === 0
        kind: "empty"
        symbol: "folder_open"
        title: Translation.tr("No audio files found yet")
        text: Translation.tr("Add another folder or run a scan to read your local music.")
        actionLabel: Translation.tr("Scan now")
        onAction: MusicSources.mutate({ op: "sourceScan" })
    }

    delegate: Loader {
        id: block
        required property string modelData
        width: root.width
        sourceComponent: {
            switch (modelData) {
            case "again": return againBlock;
            case "quick": return quickBlock;
            case "recent": return recentBlock;
            case "banner": return bannerBlock;
            case "folders": return foldersBlock;
            case "artists": return artistsBlock;
            default: return null;
            }
        }
    }

    Component {
        id: againBlock
        MusicShelf {
            topPadding: 0
            section: ({
                title: Translation.tr("Listen again"),
                items: root.historyTracks.slice(0, 12)
            })
            subtitle: Translation.tr("From this computer's history")
            moreLabel: Translation.tr("See more")
            onMore: MusicNav.go("history")
        }
    }

    Component {
        id: quickBlock
        Column {
            id: quick
            readonly property int columns: root.narrow ? 1 : 3
            readonly property var items: root.filteredTracks.slice(0, columns * 3)
            spacing: MusicStyle.sectionHeadGap
            MusicSectionHead {
                width: parent.width
                title: Translation.tr("Quick picks")
                subtitle: Translation.tr("From your local library")
                MusicButton {
                    symbol: "shuffle"
                    label: Translation.tr("Shuffle")
                    kind: "tonal"
                    size: MusicStyle.buttonHeightSmall
                    onClicked: MusicPlayer.playShuffled(root.filteredTracks, Translation.tr("Local library"))
                }
            }
            GridLayout {
                width: parent.width
                columns: quick.columns
                columnSpacing: MusicStyle.gap
                rowSpacing: MusicStyle.quickGridGap
                Repeater {
                    model: quick.items
                    MusicQuickRow {
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        item: modelData
                        itemIndex: index
                        list: root.filteredTracks
                        sourceName: Translation.tr("Local library")
                    }
                }
            }
        }
    }

    Component {
        id: recentBlock
        MusicShelf {
            topPadding: 0
            section: ({
                title: Translation.tr("Recently added"),
                items: root.albums.slice(0, 12)
            })
            subtitle: Translation.tr("New files in your folders")
            moreLabel: Translation.tr("See more")
            onMore: MusicNav.go("library", { tab: "albums" })
        }
    }

    Component {
        id: bannerBlock
        MusicBanner {
            width: root.width
            caption: Translation.tr("Local library")
            title: Translation.tr("%1 songs in %2 folders")
                .arg(MusicSources.localTrackCount || root.rawTracks.length)
                .arg((MusicSources.folders || []).length)
            body: Translation.tr("Folders are watched: new, removed or renamed files appear automatically.")
            background: MusicStyle.colTertiaryContainer
            foreground: MusicStyle.colOnTertiaryContainer
            ornamentShape: "Cookie9Sided"
            MusicButton {
                kind: "filled"
                symbol: "folder"
                label: Translation.tr("Manage folders")
                onClicked: MusicSources.openSettings()
            }
            MusicButton {
                kind: "tonal"
                symbol: "refresh"
                label: Translation.tr("Scan now")
                busy: MusicSources.scanning
                onClicked: MusicSources.mutate({ op: "sourceScan" })
            }
        }
    }

    Component {
        id: foldersBlock
        Column {
            id: foldersCol
            readonly property int columns: root.narrow ? 1 : 3
            spacing: MusicStyle.sectionHeadGap
            MusicSectionHead {
                width: parent.width
                title: Translation.tr("Folders")
                subtitle: Translation.tr("Your music directories")
                MusicButton {
                    kind: "text"
                    label: Translation.tr("See all")
                    size: MusicStyle.buttonHeightSmall
                    onClicked: MusicNav.go("library", { tab: "folders" })
                }
            }
            GridLayout {
                width: parent.width
                columns: foldersCol.columns
                columnSpacing: MusicStyle.gap
                rowSpacing: MusicStyle.gap
                Repeater {
                    model: root.rootFolders.slice(0, 6)
                    AbstractButton {
                        id: fCard
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: 68
                        padding: MusicStyle.gapSmall
                        hoverEnabled: true
                        onClicked: MusicNav.go("library", { tab: "folders", folder: fCard.modelData.path })
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        background: Rectangle {
                            radius: MusicStyle.quickRowRadius
                            color: fCard.down ? MusicStyle.colLayer2Active
                                : fCard.hovered || fCard.visualFocus ? MusicStyle.colLayer2Hover : MusicStyle.colLayer2
                            Behavior on color {
                                enabled: MusicStyle.animate
                                ColorAnimation { duration: MusicStyle.motionFast.duration }
                            }
                            MusicFocusRing {
                                active: fCard.visualFocus
                                radiusValue: parent.radius
                            }
                        }
                        contentItem: RowLayout {
                            spacing: MusicStyle.gap
                            Item {
                                Layout.preferredWidth: MusicStyle.quickRowCover
                                Layout.preferredHeight: MusicStyle.quickRowCover
                                scale: fCard.down ? 0.96 : (fCard.hovered || fCard.visualFocus ? 1.04 : 1)
                                Behavior on scale {
                                    enabled: MusicStyle.animate
                                    NumberAnimation {
                                        duration: MusicStyle.motionFast.duration
                                        easing.type: MusicStyle.motionFast.type
                                        easing.bezierCurve: MusicStyle.motionFast.bezierCurve
                                    }
                                }
                                MusicCover {
                                    anchors.fill: parent
                                    visible: !!fCard.modelData.thumbnail
                                    size: MusicStyle.quickRowCover
                                    radius: MusicStyle.quickRowCoverRadius
                                    url: fCard.modelData.thumbnail || ""
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    visible: !fCard.modelData.thumbnail
                                    radius: MusicStyle.quickRowCoverRadius
                                    color: MusicStyle.colSecondaryContainer
                                    MusicIcon {
                                        anchors.centerIn: parent
                                        symbol: "folder"
                                        size: MusicStyle.iconMedium
                                        color: MusicStyle.colOnSecondaryContainer
                                    }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: MusicStyle.gapTiny
                                    MusicText {
                                        Layout.fillWidth: true
                                        text: fCard.modelData.name
                                        textFormat: Text.PlainText
                                        elide: Text.ElideRight
                                        color: fCard.hovered || fCard.visualFocus ? MusicStyle.colPrimary : MusicStyle.colOnSurface
                                        Behavior on color {
                                            enabled: MusicStyle.animate
                                            ColorAnimation { duration: MusicStyle.motionFast.duration }
                                        }
                                        font.pixelSize: MusicStyle.textLabelSize
                                        font.weight: MusicStyle.textLabelWeight
                                    }
                                    MusicBadge {
                                        visible: !!fCard.modelData.offline
                                        text: Translation.tr("Offline")
                                    }
                                }
                                MusicText {
                                    Layout.fillWidth: true
                                    text: Translation.tr("%1 songs").arg(fCard.modelData.count)
                                    textFormat: Text.PlainText
                                    elide: Text.ElideRight
                                    color: MusicStyle.colSubtext
                                    font.pixelSize: MusicStyle.textSmallSize
                                }
                            }
                            MusicIcon {
                                symbol: "chevron_right"
                                size: MusicStyle.iconNormal
                                color: MusicStyle.colSubtext
                            }
                        }
                    }
                }
            }
        }
    }

    Component {
        id: artistsBlock
        MusicShelf {
            topPadding: 0
            section: ({
                title: Translation.tr("Your artists"),
                items: root.artists.slice(0, 12)
            })
            subtitle: Translation.tr("From file tags")
            moreLabel: Translation.tr("See more")
            onMore: MusicNav.go("library", { tab: "artists" })
        }
    }
}
