pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.music

// Save the current playback queue as a new playlist in YouTube Music, Local or Jellyfin.
// Preserves queue order and duplicates across all sources without silently dropping tracks:
// Local and Jellyfin create playlists in a single batch (`videoIds`), while YouTube Music
// creates a private playlist and adds tracks sequentially with pause-at-failure Retry/Skip.
MusicSideSheet {
    id: root
    property var args: ({})
    signal done()

    readonly property var ytIdRe: /^[A-Za-z0-9_-]{11}$/
    property var snapshot: []
    property string selectedSource: ""
    property string phase: "idle" // idle | creating | adding | partial | error | done
    property string error: ""
    property string createdPlaylistId: ""
    property string createdTitle: ""
    property string createdSource: ""
    property var tracksToSave: []
    property int nextIndex: 0
    property int savedCount: 0
    property int skippedCount: 0
    property var lastFailedTrack: null
    property bool cancelRequested: false
    property bool windowTruncated: false
    property int totalQueueCount: 0
    property bool alive: true

    readonly property bool busy: phase === "creating" || phase === "adding"
    readonly property bool locked: busy || !!createdPlaylistId

    // Aggregate counts from the queue snapshot.
    readonly property var summary: {
        const bySource = ({});
        let invalidCount = 0;
        for (const t of snapshot) {
            const id = String(t.videoId || "");
            const src = t.sourceKind || MusicSources.sourceKindOf(id);
            if (!isValidTrackId(src, id)) {
                invalidCount++;
                continue;
            }
            bySource[src] = (bySource[src] || 0) + 1;
        }
        const sourceKeys = Object.keys(bySource);
        return {
            total: snapshot.length,
            bySource: bySource,
            sourceKeys: sourceKeys,
            invalidCount: invalidCount,
            isMixed: sourceKeys.length > 1 || (sourceKeys.length > 0 && invalidCount > 0)
        };
    }

    // Available destination sources: YouTube Music, Local, and every configured Jellyfin server.
    readonly property var destinations: {
        const list = [];
        const add = (id, label, symbol, available, reason) => {
            list.push({
                id: id,
                label: label,
                symbol: symbol,
                available: available,
                reason: reason,
                willSave: summary.bySource[id] || 0,
                isCurrent: id === MusicSources.current
            });
        };
        add("online", Translation.tr("YouTube Music"), "language",
            MusicStore.signedIn, MusicStore.signedIn ? "" : Translation.tr("Sign in required"));
        add("local", Translation.tr("Local"), "hard_drive", true, "");
        for (const s of (MusicSources.servers || [])) {
            if (!s?.id) continue;
            const offline = Boolean(s.offline);
            add(String(s.id), String(s.name || Translation.tr("Server")),
                offline ? "cloud_off" : "dns", !offline,
                offline ? Translation.tr("Offline") : "");
        }
        return list;
    }

    readonly property var currentDestination: destinations.find(d => d.id === selectedSource) || null
    readonly property var exclusionLines: {
        const dest = currentDestination;
        if (!dest || summary.total === 0) return [];
        const lines = [];
        for (const key of summary.sourceKeys) {
            if (key === dest.id) continue;
            const cnt = summary.bySource[key];
            if (cnt <= 0) continue;
            const label = sourceLabel(key);
            lines.push(cnt === 1
                ? Translation.tr("1 song from %1 will not be included.").arg(label)
                : Translation.tr("%1 songs from %2 will not be included.").arg(cnt).arg(label));
        }
        if (summary.invalidCount > 0) {
            lines.push(summary.invalidCount === 1
                ? Translation.tr("1 track with an unsupported ID will be skipped.")
                : Translation.tr("%1 tracks with unsupported IDs will be skipped.").arg(summary.invalidCount));
        }
        return lines;
    }
    readonly property bool hasExclusions: exclusionLines.length > 0

    title: Translation.tr("Save queue as playlist")
    owner: root.windowTruncated
        ? Translation.tr("Showing %1 of %2 songs in queue").arg(summary.total).arg(root.totalQueueCount)
        : summary.total === 1
            ? Translation.tr("1 song in queue")
            : Translation.tr("%1 songs in queue").arg(summary.total)
    symbol: "playlist_add"
    onCloseRequested: if (!root.busy) root.closeSheet()
    Keys.onEscapePressed: event => {
        event.accepted = true;
        if (!root.busy) root.closeSheet();
    }

    Component.onCompleted: {
        snapshotQueue();
        pickDefaultSource();
        const defaultName = typeof args.title === "string" && args.title.trim()
            ? args.title.trim()
            : Translation.tr("Queue · %1").arg(Qt.formatDate(new Date(), "yyyy-MM-dd"));
        titleField.text = defaultName;
        titleField.focusField();
    }
    Component.onDestruction: alive = false

    function closeSheet() {
        if (!alive) return;
        alive = false;
        done();
    }

    function isValidTrackId(src, id) {
        if (src === "online") return root.ytIdRe.test(id);
        if (src === "local") return id.startsWith("local:");
        return src.startsWith("jf-") && id.startsWith(src + ":");
    }

    function sourceLabel(srcId) {
        if (srcId === "online") return Translation.tr("YouTube Music");
        if (srcId === "local") return Translation.tr("Local");
        const s = MusicSources.serverById(srcId);
        return s?.name ? String(s.name) : srcId;
    }

    function snapshotQueue() {
        const q = MusicPlayer.queue;
        const out = [];
        let recsSkipped = 0;
        for (let i = 0; i < (q?.count || 0); i++) {
            if (typeof MusicPlayer.isRecommendation === "function" && MusicPlayer.isRecommendation(i)) {
                recsSkipped++;
                continue;
            }
            const row = q.get(i);
            const id = String(row?.videoId || "");
            if (!id) continue;
            out.push({
                videoId: id,
                title: String(row?.title || id),
                artistsText: String(row?.artistsText || ""),
                sourceKind: String(row?.sourceKind || MusicSources.sourceKindOf(id))
            });
        }
        snapshot = out;
        windowTruncated = Boolean(MusicPlayer.hasWindowMore);
        totalQueueCount = Math.max(out.length, Number(MusicPlayer.queueTotalCount || out.length) - recsSkipped);
    }

    function pickDefaultSource() {
        const eligible = destinations.filter(d => d.available && d.willSave > 0);
        if (!eligible.length) {
            selectedSource = "";
            return;
        }
        const active = eligible.find(d => d.isCurrent);
        if (active) {
            selectedSource = active.id;
            return;
        }
        let best = eligible[0];
        for (const d of eligible) {
            if (d.willSave > best.willSave) best = d;
        }
        selectedSource = best.id;
    }

    function tracksForTarget(targetId) {
        const out = [];
        for (const t of snapshot) {
            const id = String(t.videoId || "");
            const src = t.sourceKind || MusicSources.sourceKindOf(id);
            if (src !== targetId || !isValidTrackId(targetId, id)) continue;
            out.push(t);
        }
        return out;
    }

    function notifyLibraryChanged(src, pid, delta) {
        if (src === "online") {
            MusicStore.loadPlaylists();
        } else if (src === MusicSources.current) {
            if (!delta || !MusicSources.applyPlaylistDelta(src, delta))
                MusicSources.loadCatalog(src);
        }
        MusicStore.forget(k => k.includes("library") || (pid && k.includes(pid)));
        if (pid) MusicStore.playlistChanged(pid);
    }

    function startSave() {
        if (!alive || busy) return;
        if (createdPlaylistId) {
            retryFromCurrent();
            return;
        }
        const t = titleField.text.trim();
        if (!t) {
            titleField.errorText = Translation.tr("The title is required");
            titleField.focusField();
            return;
        }
        const dest = currentDestination;
        if (!dest || !dest.available) {
            error = Translation.tr("Select an available destination.");
            return;
        }
        const items = tracksForTarget(dest.id);
        if (!items.length) {
            error = Translation.tr("There are no compatible songs in the queue for this source.");
            return;
        }
        tracksToSave = items;
        createdTitle = t;
        createdSource = dest.id;
        nextIndex = 0;
        savedCount = 0;
        skippedCount = 0;
        lastFailedTrack = null;
        cancelRequested = false;
        error = "";
        phase = "creating";

        if (dest.id === "online") {
            const desc = descriptionField.text.trim();
            MusicStore.backend.createPlaylist(t, result => {
                if (!alive) return;
                const pid = String(result?.data?.playlistId || "");
                if (!result?.ok || !pid) {
                    phase = "error";
                    error = Translation.tr("Could not create the playlist. Nothing was changed.");
                    return;
                }
                createdPlaylistId = pid;
                notifyLibraryChanged("online", pid);
                phase = "adding";
                addNext();
            }, desc);
        } else {
            const videoIds = items.map(item => item.videoId);
            MusicStore.backend.call({
                op: "sourcePlaylist",
                source: dest.id,
                action: "create",
                title: t,
                videoIds: videoIds
            }, createRes => {
                if (!alive) return;
                if (!createRes?.ok) {
                    phase = "error";
                    error = Translation.tr("Could not create the playlist in %1.").arg(dest.label);
                    return;
                }
                const pid = String(createRes?.data?.playlistId || createRes?.data?.playlist?.id || "");
                if (!pid) {
                    // Never allow retry to create a duplicate playlist if the ID was not returned.
                    phase = "partial";
                    createdPlaylistId = "unknown";
                    savedCount = videoIds.length;
                    nextIndex = videoIds.length;
                    error = Translation.tr("Playlist created in %1, but its ID could not be confirmed. Open your library before adding more songs.").arg(dest.label);
                    notifyLibraryChanged(dest.id, "");
                    return;
                }
                createdPlaylistId = pid;
                savedCount = videoIds.length;
                nextIndex = videoIds.length;
                finishSuccess(createRes?.data);
            });
        }
    }

    function requestStop() {
        if (!alive || phase !== "adding") return;
        cancelRequested = true;
    }

    function addNext() {
        if (!alive) return;
        if (nextIndex >= tracksToSave.length) {
            cancelRequested = false;
            if (skippedCount > 0) {
                phase = "partial";
                notifyLibraryChanged(createdSource, createdPlaylistId);
                error = Translation.tr("Saved %1 of %2 songs. %3 skipped.")
                    .arg(savedCount).arg(tracksToSave.length).arg(skippedCount);
            } else {
                finishSuccess();
            }
            return;
        }
        if (cancelRequested) {
            cancelRequested = false;
            phase = "partial";
            lastFailedTrack = null;
            error = Translation.tr("Stopped after %1 of %2 songs. The playlist is partially saved.")
                .arg(savedCount).arg(tracksToSave.length);
            notifyLibraryChanged(createdSource, createdPlaylistId);
            return;
        }
        const item = tracksToSave[nextIndex];
        MusicStore.backend.playlistAdd(createdPlaylistId, item.videoId, result => {
            if (!alive) return;
            if (!result?.ok) {
                cancelRequested = false;
                phase = "partial";
                lastFailedTrack = item;
                error = Translation.tr("Paused at song %1 of %2 (“%3”) to keep the order.")
                    .arg(nextIndex + 1).arg(tracksToSave.length).arg(item.title);
                notifyLibraryChanged(createdSource, createdPlaylistId);
                return;
            }
            savedCount++;
            nextIndex++;
            lastFailedTrack = null;
            addNext();
        });
    }

    function retryFromCurrent() {
        if (!alive || busy || !createdPlaylistId || createdPlaylistId === "unknown") return;
        error = "";
        lastFailedTrack = null;
        cancelRequested = false;
        phase = "adding";
        addNext();
    }

    function skipAndContinue() {
        if (!alive || busy || !createdPlaylistId || createdPlaylistId === "unknown") return;
        error = "";
        lastFailedTrack = null;
        cancelRequested = false;
        skippedCount++;
        nextIndex++;
        phase = "adding";
        addNext();
    }

    function finishSuccess(delta) {
        if (!alive) return;
        phase = "done";
        const src = createdSource;
        const pid = createdPlaylistId;
        const ttl = createdTitle;
        const count = savedCount;
        notifyLibraryChanged(src, pid, delta);
        const msg = count === 1
            ? Translation.tr("Saved 1 song to “%1”").arg(ttl)
            : Translation.tr("Saved %1 songs to “%2”").arg(count).arg(ttl);
        MusicStore.toast(msg, "playlist_add_check", "info", Translation.tr("View"), () => {
            if (MusicSources.current !== src) MusicSources.select(src, true);
            MusicNav.openPlaylist(ttl, pid);
        });
        closeSheet();
    }

    // Empty queue state
    Rectangle {
        visible: root.summary.total === 0
        Layout.fillWidth: true
        implicitHeight: emptyCol.implicitHeight + MusicStyle.explainCardPad * 2
        radius: MusicStyle.radiusSmall
        color: MusicStyle.colSurfaceHighest
        ColumnLayout {
            id: emptyCol
            anchors.fill: parent
            anchors.margins: MusicStyle.explainCardPad
            spacing: MusicStyle.gapSmall
            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("Your queue is empty")
                color: MusicStyle.colOnSurface
                font.pixelSize: MusicStyle.textLabelSize
                font.weight: MusicStyle.textLabelWeight
            }
            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("Add some songs to the queue before saving it as a playlist.")
                wrapMode: Text.Wrap
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textSmallSize
            }
        }
    }

    MusicField {
        id: titleField
        fill: MusicStyle.colFieldOnSheet
        visible: root.summary.total > 0
        Layout.fillWidth: true
        label: Translation.tr("Title")
        enabled: !root.locked
        maxLength: MusicStyle.playlistTitleMax
        onTextEdited: errorText = ""
        onAccepted: root.startSave()
    }

    MusicField {
        id: descriptionField
        fill: MusicStyle.colFieldOnSheet
        visible: root.summary.total > 0 && root.selectedSource === "online"
        Layout.fillWidth: true
        label: Translation.tr("Description (optional)")
        enabled: !root.locked
        multiline: true
        maxLength: MusicStyle.playlistDescriptionMax
    }

    // Destination source selector
    ColumnLayout {
        visible: root.summary.total > 0
        Layout.fillWidth: true
        spacing: MusicStyle.rowGap
        MusicText {
            Layout.fillWidth: true
            Layout.bottomMargin: MusicStyle.gapTiny
            text: Translation.tr("Save to")
            color: MusicStyle.colSubtext
            font.pixelSize: MusicStyle.textSmallSize
            font.weight: MusicStyle.textLabelWeight
        }
        Repeater {
            model: root.destinations
            Rectangle {
                id: destRow
                required property var modelData
                required property int index
                readonly property bool selected: root.selectedSource === modelData.id
                readonly property bool selectable: !root.locked && modelData.available && modelData.willSave > 0
                Layout.fillWidth: true
                implicitHeight: MusicStyle.trackRowHeight
                topLeftRadius: index === 0 ? MusicStyle.trackGroupRadius : MusicStyle.trackInnerRadius
                topRightRadius: topLeftRadius
                bottomLeftRadius: index === root.destinations.length - 1 ? MusicStyle.trackGroupRadius : MusicStyle.trackInnerRadius
                bottomRightRadius: bottomLeftRadius
                color: selected ? MusicStyle.colSecondaryContainer : MusicStyle.colLayer2
                opacity: selectable || selected ? 1.0 : 0.6

                function choose(): void {
                    root.selectedSource = destRow.modelData.id;
                    root.error = "";
                }
                TapHandler {
                    enabled: destRow.selectable
                    onTapped: destRow.choose()
                }
                MusicTapTarget {
                    label: String(destRow.modelData.name || destRow.modelData.label || destRow.modelData.id)
                    role: Accessible.RadioButton
                    focusable: destRow.selectable
                    radiusValue: MusicStyle.trackInnerRadius
                    Accessible.checked: destRow.selected
                    onActivated: if (destRow.selectable) destRow.choose()
                }
                HoverHandler {
                    enabled: destRow.selectable
                    cursorShape: Qt.PointingHandCursor
                }

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: MusicStyle.gap
                    anchors.rightMargin: MusicStyle.gap
                    spacing: MusicStyle.gap
                    MusicIcon {
                        symbol: destRow.modelData.symbol
                        size: MusicStyle.iconMedium
                        color: destRow.selected ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOnSurface
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        MusicText {
                            Layout.fillWidth: true
                            text: destRow.modelData.label
                            elide: Text.ElideRight
                            color: destRow.selected ? MusicStyle.colOnSecondaryContainer : MusicStyle.colOnSurface
                            font.pixelSize: MusicStyle.textLabelSize
                            font.weight: MusicStyle.textLabelWeight
                        }
                        MusicText {
                            Layout.fillWidth: true
                            text: !destRow.modelData.available
                                ? destRow.modelData.reason
                                : destRow.modelData.willSave === 0
                                    ? Translation.tr("No songs from this source")
                                    : destRow.modelData.willSave === 1
                                        ? Translation.tr("1 song will be saved")
                                        : Translation.tr("%1 songs will be saved").arg(destRow.modelData.willSave)
                            elide: Text.ElideRight
                            color: destRow.selected ? MusicStyle.colOnSecondaryContainer : MusicStyle.colSubtext
                            font.pixelSize: MusicStyle.textSmallSize
                        }
                    }
                    MusicIcon {
                        visible: destRow.selected
                        symbol: "check"
                        size: MusicStyle.iconSmall
                        color: MusicStyle.colPrimary
                    }
                }
            }
        }
    }

    // Windowed queue notice when only part of a large queue is loaded
    Rectangle {
        visible: root.summary.total > 0 && root.windowTruncated
        Layout.fillWidth: true
        implicitHeight: windowWarnRow.implicitHeight + MusicStyle.explainCardPad * 2
        radius: MusicStyle.radiusSmall
        color: MusicStyle.colSecondaryContainer
        RowLayout {
            id: windowWarnRow
            anchors.fill: parent
            anchors.margins: MusicStyle.explainCardPad
            spacing: MusicStyle.gapSmall
            MusicIcon {
                symbol: "info"
                size: MusicStyle.iconSmall
                color: MusicStyle.colOnSecondaryContainer
            }
            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("Only the current queue window (%1 of %2 songs) will be saved.")
                    .arg(root.summary.total).arg(root.totalQueueCount)
                color: MusicStyle.colOnSecondaryContainer
                font.pixelSize: MusicStyle.textSmallSize
                wrapMode: Text.Wrap
            }
        }
    }

    // Exclusion / mixed-queue explanation card
    Rectangle {
        visible: root.summary.total > 0 && root.hasExclusions
        Layout.fillWidth: true
        implicitHeight: warnCol.implicitHeight + MusicStyle.explainCardPad * 2
        radius: MusicStyle.radiusSmall
        color: MusicStyle.colErrorContainer
        ColumnLayout {
            id: warnCol
            anchors.fill: parent
            anchors.margins: MusicStyle.explainCardPad
            spacing: MusicStyle.gapTiny
            RowLayout {
                Layout.fillWidth: true
                spacing: MusicStyle.gapSmall
                MusicIcon {
                    symbol: "info"
                    size: MusicStyle.iconSmall
                    color: MusicStyle.colOnErrorContainer
                }
                MusicText {
                    Layout.fillWidth: true
                    text: root.summary.isMixed
                        ? Translation.tr("Mixed queue — choose one source")
                        : Translation.tr("Some songs cannot be saved")
                    color: MusicStyle.colOnErrorContainer
                    font.pixelSize: MusicStyle.textSmallSize
                    font.weight: MusicStyle.textLabelWeight
                    wrapMode: Text.Wrap
                }
            }
            Repeater {
                model: root.exclusionLines
                MusicText {
                    required property string modelData
                    Layout.fillWidth: true
                    text: "• " + modelData
                    wrapMode: Text.Wrap
                    color: MusicStyle.colOnErrorContainer
                    font.pixelSize: MusicStyle.textSmallSize
                }
            }
            MusicText {
                visible: root.summary.isMixed
                Layout.fillWidth: true
                Layout.topMargin: MusicStyle.gapTiny
                text: Translation.tr("Mixed-source playlists are not integrated yet. Saving only includes songs from the selected source.")
                wrapMode: Text.Wrap
                color: MusicStyle.colOnErrorContainer
                font.pixelSize: MusicStyle.textSmallSize
            }
        }
    }

    // Privacy note for YouTube Music
    Rectangle {
        visible: root.summary.total > 0 && root.selectedSource === "online"
        Layout.fillWidth: true
        implicitHeight: ytNote.implicitHeight + MusicStyle.gap * 2
        radius: MusicStyle.radiusSmall
        color: MusicStyle.colSurfaceHighest
        RowLayout {
            id: ytNote
            anchors.fill: parent
            anchors.leftMargin: MusicStyle.explainCardPad
            anchors.rightMargin: MusicStyle.explainCardPad
            spacing: MusicStyle.gap
            MusicIcon {
                symbol: "lock"
                size: MusicStyle.iconSmall
                color: MusicStyle.colSubtext
            }
            MusicText {
                Layout.fillWidth: true
                text: Translation.tr("Private playlist. Order and duplicates are preserved.")
                wrapMode: Text.Wrap
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textSmallSize
            }
        }
    }

    // Live progress indicator while creating/adding
    Rectangle {
        visible: root.busy
        Layout.fillWidth: true
        implicitHeight: progRow.implicitHeight + MusicStyle.gap * 2
        radius: MusicStyle.radiusSmall
        color: MusicStyle.colSecondaryContainer
        RowLayout {
            id: progRow
            anchors.fill: parent
            anchors.leftMargin: MusicStyle.explainCardPad
            anchors.rightMargin: MusicStyle.explainCardPad
            spacing: MusicStyle.gap
            Loader {
                active: root.busy
                Layout.preferredWidth: MusicStyle.spinnerSmall
                Layout.preferredHeight: MusicStyle.spinnerSmall
                sourceComponent: MaterialLoadingIndicator {
                    loading: true
                    implicitSize: MusicStyle.spinnerSmall
                    color: "transparent"
                    shapeColor: MusicStyle.colPrimary
                }
            }
            MusicText {
                Layout.fillWidth: true
                text: root.phase === "creating"
                    ? Translation.tr("Creating playlist…")
                    : root.cancelRequested
                        ? Translation.tr("Stopping after song %1 of %2…").arg(Math.min(root.savedCount + 1, root.tracksToSave.length)).arg(root.tracksToSave.length)
                        : Translation.tr("Saving song %1 of %2…").arg(Math.min(root.savedCount + 1, root.tracksToSave.length)).arg(root.tracksToSave.length)
                color: MusicStyle.colOnSecondaryContainer
                font.pixelSize: MusicStyle.textSmallSize
                font.weight: MusicStyle.textLabelWeight
                wrapMode: Text.Wrap
            }
        }
    }

    footer: [
        MusicText {
            Layout.fillWidth: true
            visible: root.error.length > 0
            text: root.error
            wrapMode: Text.Wrap
            color: MusicStyle.colError
            font.pixelSize: MusicStyle.textSmallSize
        },
        MusicDashedButton {
            visible: root.phase === "partial" && root.createdPlaylistId !== "" && root.createdPlaylistId !== "unknown" && root.lastFailedTrack !== null
            Layout.fillWidth: true
            label: Translation.tr("Skip “%1” and continue").arg(root.lastFailedTrack?.title || "")
            isEnabled: !root.busy
            onClicked: root.skipAndContinue()
        },
        MusicDashedButton {
            Layout.fillWidth: true
            label: root.phase === "adding"
                ? (root.cancelRequested
                    ? Translation.tr("Stopping…")
                    : Translation.tr("Stop after current song"))
                : root.createdPlaylistId && root.createdPlaylistId !== "unknown"
                    ? Translation.tr("Close and view playlist")
                    : Translation.tr("Cancel")
            isEnabled: root.phase === "adding" ? !root.cancelRequested : !root.busy
            onClicked: {
                if (root.phase === "adding") {
                    root.requestStop();
                    return;
                }
                if (root.createdPlaylistId && root.createdPlaylistId !== "unknown") {
                    const src = root.createdSource;
                    const pid = root.createdPlaylistId;
                    const ttl = root.createdTitle;
                    if (MusicSources.current !== src) MusicSources.select(src, true);
                    MusicNav.openPlaylist(ttl, pid);
                }
                root.closeSheet();
            }
        },
        MusicButton {
            visible: root.summary.total > 0 && root.createdPlaylistId !== "unknown"
                && (root.phase !== "partial" || root.nextIndex < root.tracksToSave.length)
            Layout.fillWidth: true
            kind: "filled"
            size: MusicStyle.heroActionSize
            symbol: root.phase === "partial" ? "refresh" : "playlist_add"
            label: root.phase === "partial"
                ? (root.lastFailedTrack !== null
                    ? Translation.tr("Retry from song %1").arg(root.nextIndex + 1)
                    : Translation.tr("Continue from song %1").arg(root.nextIndex + 1))
                : root.currentDestination
                    ? Translation.tr("Save %1").arg(root.currentDestination.willSave === 1
                        ? Translation.tr("1 song")
                        : Translation.tr("%1 songs").arg(root.currentDestination.willSave))
                    : Translation.tr("Save")
            busy: root.busy
            isEnabled: !root.busy && (
                root.phase === "partial"
                || (!!root.currentDestination && root.currentDestination.available && root.currentDestination.willSave > 0)
            )
            onClicked: root.startSave()
        }
    ]
}
