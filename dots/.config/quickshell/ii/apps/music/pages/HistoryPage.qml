pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.services
import qs.music

// Unified History page: Listening history (online account history or local/server history)
// and Downloads history (active/queued jobs plus persistent download records).
MusicPage {
    id: root
    objectName: "musicHistory"

    property string tab: initialView.tab || args.tab || "listening"
    readonly property bool listeningTab: root.tab === "listening"
    readonly property bool downloadsTab: root.tab === "downloads"
    viewExtras: ({ tab: tab })
    pager: root.listeningTab && MusicSources.online ? onlineQuery : null

    MusicQuery {
        id: onlineQuery
        params: root.listeningTab && MusicSources.online && MusicStore.signedIn
            ? { op: "page", section: "history" }
            : null
    }

    readonly property var sourceHistory: {
        if (MusicSources.online) return [];
        void MusicCatalogIndex.historyVersion;
        return MusicCatalogIndex.history();
    }
    readonly property var listeningTracks: MusicSources.online ? onlineQuery.items : root.sourceHistory
    readonly property var playableTracks: root.listeningTracks.filter(t => MusicSources.isTrackPlayable(t))

    function playableIndexFor(trackIndex): int {
        if (trackIndex < 0 || trackIndex >= root.listeningTracks.length) return -1;
        if (!MusicSources.isTrackPlayable(root.listeningTracks[trackIndex])) return -1;
        let rel = 0;
        for (let i = 0; i < trackIndex; i++) {
            if (MusicSources.isTrackPlayable(root.listeningTracks[i])) rel++;
        }
        return rel;
    }

    function statusSymbol(status): string {
        switch (status) {
        case "done": return "download_done";
        case "skipped": return "check_circle";
        case "partial": return "warning";
        case "cancelled": return "cancel";
        default: return "error";
        }
    }

    function statusColor(status): color {
        switch (status) {
        case "done":
        case "skipped": return MusicStyle.colPrimary;
        case "partial": return MusicStyle.colOnTertiaryContainer;
        case "cancelled": return MusicStyle.colSubtext;
        default: return MusicStyle.colError;
        }
    }

    function kindLabel(kind): string {
        if (kind === "album") return Translation.tr("Album");
        if (kind === "playlist") return Translation.tr("Playlist");
        return Translation.tr("Song");
    }

    function formatTime(ts): string {
        const d = new Date(Number(ts || 0));
        if (isNaN(d.getTime()) || Number(ts || 0) <= 0) return "";
        const timeText = d.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
        const now = new Date();
        const startOfToday = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
        const startOfEntry = new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
        const dayDiff = Math.round((startOfToday - startOfEntry) / 86400000);
        if (dayDiff === 0)
            return Translation.tr("Today · %1").arg(timeText);
        if (dayDiff === 1)
            return Translation.tr("Yesterday · %1").arg(timeText);
        const dateText = Qt.formatDate(d, d.getFullYear() === now.getFullYear() ? "MMM d" : "MMM d, yyyy");
        return dateText + " · " + timeText;
    }

    function formatHistoryMeta(entry): string {
        const parts = [root.kindLabel(entry.kind)];
        if (entry.format) parts.push(entry.format);
        if (entry.bytes > 0) parts.push(MusicDownloads.formatBytes(entry.bytes));
        if (entry.status === "skipped") parts.push(Translation.tr("Already downloaded"));
        else if (entry.status === "cancelled") parts.push(Translation.tr("Cancelled"));
        else if (entry.status === "failed") parts.push(entry.error || Translation.tr("Failed"));
        else if (entry.status === "partial") parts.push(Translation.tr("%1/%2 done").arg(entry.downloaded + entry.skipped).arg(entry.total));
        const t = root.formatTime(entry.at);
        if (t) parts.push(t);
        return parts.join(" · ");
    }

    // The active download card appears after the page opens and makes the header taller:
    // a page that was at the top stays there.
    property real _lastOriginY: 0
    onOriginYChanged: {
        if (root.pendingY <= 0 && root.contentY <= root._lastOriginY + 2)
            root.positionViewAtBeginning();
        root._lastOriginY = root.originY;
    }
    Component.onCompleted: root._lastOriginY = root.originY

    listRows: root.listeningTab
        ? ((!MusicSources.online || onlineQuery.ok) ? root.listeningTracks : [])
        : MusicDownloads.history
    rowsKey: root.tab
    spacing: MusicStyle.listRowGap

    delegate: Loader {
        id: rowLoader
        readonly property var modelData: root.rowData[index] ?? ({})
        required property int index
        width: root.width
        sourceComponent: root.listeningTab ? trackRowComponent : downloadRowComponent

        Component {
            id: trackRowComponent
            MusicTrackRow {
                item: rowLoader.modelData
                itemIndex: rowLoader.index
                count: root.listeningTracks.length
                numbered: true
                showCover: true
                showAlbum: true
                onActivated: {
                    const playIdx = root.playableIndexFor(rowLoader.index);
                    if (playIdx < 0) return;
                    MusicPlayer.playCollection(root.playableTracks, playIdx, Translation.tr("History"), "history", "", null);
                }
            }
        }

        Component {
            id: downloadRowComponent
            Rectangle {
                id: dlCard
                readonly property var entry: rowLoader.modelData ?? ({})
                implicitHeight: hRow.implicitHeight + MusicStyle.gapSmall * 2
                radius: MusicStyle.listRowRadius
                color: MusicStyle.colLayer1

                RowLayout {
                    id: hRow
                    anchors.fill: parent
                    anchors.margins: MusicStyle.gapSmall
                    anchors.leftMargin: MusicStyle.gap
                    anchors.rightMargin: MusicStyle.gapSmall
                    spacing: MusicStyle.gap

                    MusicShapeIcon {
                        size: MusicStyle.listRowCover
                        iconSize: MusicStyle.iconNormal
                        shape: dlCard.entry.status === "failed" ? "Cookie9Sided" : "Circle"
                        symbol: root.statusSymbol(dlCard.entry.status)
                        backgroundColor: MusicStyle.colSurfaceHigh
                        iconColor: root.statusColor(dlCard.entry.status)
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        MusicText {
                            Layout.fillWidth: true
                            text: dlCard.entry.title || ""
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: MusicStyle.colOnSurface
                            font.pixelSize: MusicStyle.listTitleSize
                            font.weight: MusicStyle.textSectionWeight
                        }
                        MusicText {
                            Layout.fillWidth: true
                            text: root.formatHistoryMeta(dlCard.entry)
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: MusicStyle.colSubtext
                            font.pixelSize: MusicStyle.textSmallSize
                        }
                    }

                    MusicIconButton {
                        visible: !!dlCard.entry.targetDir
                        symbol: "folder_open"
                        label: Translation.tr("Open folder")
                        kind: "tonal"
                        size: MusicStyle.iconButtonSmall
                        onClicked: MusicDownloads.openFolder(dlCard.entry.targetDir)
                    }
                }
            }
        }
    }

    header: Column {
        width: root.width
        spacing: MusicStyle.gapSmall

        SourceStateBanner {
            width: parent.width
            visible: root.listeningTab
        }

        MusicHero {
            width: parent.width
            spec: MusicStyle.heroSpec.history
            caption: root.listeningTab
                ? (MusicSources.online ? Translation.tr("Recently played") : MusicSources.name)
                : Translation.tr("Offline downloads")
            title: Translation.tr("History")
            meta: root.listeningTab
                ? (MusicSources.online
                    ? Translation.tr("Songs you played on this account.")
                    : Translation.tr("Songs played from this source on this computer."))
                : (MusicDownloads.activeCount > 0
                    ? Translation.tr("%1 active · %2 recorded").arg(MusicDownloads.activeCount).arg(MusicDownloads.history.length)
                    : (MusicDownloads.history.length === 1
                        ? Translation.tr("1 recorded download")
                        : Translation.tr("%1 recorded downloads").arg(MusicDownloads.history.length)))

            MusicButton {
                visible: root.listeningTab && root.listeningTracks.length > 0
                isEnabled: root.playableTracks.length > 0
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: "play_arrow"
                label: Translation.tr("Play")
                onClicked: MusicPlayer.playCollection(root.playableTracks, 0, Translation.tr("History"), "history", "", null)
            }
            MusicIconButton {
                visible: root.listeningTab && root.listeningTracks.length > 1 && MusicStore.caps.shuffle
                isEnabled: root.playableTracks.length > 1
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "shuffle"
                label: Translation.tr("Shuffle")
                onClicked: MusicPlayer.playShuffled(root.playableTracks, Translation.tr("History"), "history", "", null)
            }
            MusicButton {
                visible: root.listeningTab && root.listeningTracks.length > 0
                isEnabled: root.playableTracks.length > 0
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "queue_music"
                label: Translation.tr("Add to queue")
                onClicked: MusicPlayer.enqueueMany(root.playableTracks, false)
            }
            MusicButton {
                visible: root.downloadsTab
                kind: "filled"
                size: MusicStyle.heroActionSize
                symbol: "download_done"
                label: Translation.tr("Open Downloads")
                onClicked: MusicNav.go("downloads")
            }
            MusicButton {
                visible: root.downloadsTab
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "folder_open"
                label: Translation.tr("Open folder")
                onClicked: MusicDownloads.openFolder(MusicDownloads.path)
            }
            MusicButton {
                visible: root.downloadsTab && MusicDownloads.history.length > 0
                kind: "tonal"
                size: MusicStyle.heroActionSize
                symbol: "delete_sweep"
                label: Translation.tr("Clear history")
                onClicked: MusicDownloads.clearHistory()
            }
        }

        MusicChipRow {
            width: parent.width
            items: [
                { id: "listening", label: Translation.tr("Listening") },
                { id: "downloads", label: MusicDownloads.activeCount > 0
                    ? Translation.tr("Downloads (%1)").arg(MusicDownloads.activeCount)
                    : Translation.tr("Downloads") }
            ]
            selectedId: root.tab
            onSelected: id => {
                root.tab = id;
                root.contentY = root.originY;
            }
        }

        MusicDownloadActiveCard {
            width: parent.width
            visible: root.downloadsTab && (!!MusicDownloads.activeJob || MusicDownloads.jobQueue.length > 0)
            showQueue: true
            showViewButton: false
        }

        Item { width: 1; height: MusicStyle.gapSmall }

        MusicQueryState {
            width: parent.width
            visible: root.listeningTab && MusicSources.online
            query: onlineQuery
            signInRequired: true
            emptySymbol: "history"
            emptyTitle: Translation.tr("No listening history yet")
        }

        MusicEmptyState {
            width: parent.width
            visible: root.listeningTab && !MusicSources.online && root.listeningTracks.length === 0
            kind: "empty"
            symbol: "history"
            title: Translation.tr("No listening history yet")
            text: Translation.tr("Songs you play from this source will appear here.")
        }

        MusicEmptyState {
            width: parent.width
            visible: root.downloadsTab && !MusicDownloads.activeJob && MusicDownloads.jobQueue.length === 0 && MusicDownloads.history.length === 0
            kind: "empty"
            symbol: "download"
            title: Translation.tr("No download history yet")
            text: Translation.tr("Completed, skipped, cancelled, and failed downloads will appear here.")
            actionLabel: Translation.tr("Open Downloads")
            onAction: MusicNav.go("downloads")
        }
    }

    footer: Item {
        width: root.width
        height: MusicStyle.gapLarge
    }
}
