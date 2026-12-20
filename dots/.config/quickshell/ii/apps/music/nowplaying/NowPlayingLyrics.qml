pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.services
import qs.music

// Lyrics tab (§9.18). The lines are Media Mode's own view (MediaModeLyrics: the verse
// change ripples through the rows with a soft bounce, distance blur, word-by-word
// karaoke when the source has word timing), fed by LyricsService with every provider
// the shell uses: BetterLyrics, lrcmux, NetEase, LRCLib, Genius, plus YouTube Music
// from the app's backend. The source button at the bottom switches provider.
Item {
    id: root
    // Optional colour scheme (MusicStyle names); the cover Now Playing passes its palette.
    property var scheme: null
    readonly property var cur: MusicPlayer.current
    readonly property string videoId: cur?.videoId || ""
    // Always determine source by the playing track ID, never by MusicSources.current.
    readonly property string playingSourceKind: MusicSources.sourceKindOf(videoId)
    readonly property bool isLocalTrack: playingSourceKind === "local"
    readonly property bool isServerTrack: playingSourceKind !== "online" && playingSourceKind !== "local"
    readonly property bool isSourceTrack: isLocalTrack || isServerTrack
    readonly property string playingServerId: isServerTrack ? playingSourceKind : ""
    readonly property string playingServerName: {
        if (!root.isServerTrack) return "";
        const list = MusicSources.servers || [];
        for (let i = 0; i < list.length; i++) {
            if (list[i]?.id === root.playingServerId && list[i]?.name) return String(list[i].name);
        }
        return "";
    }
    property int serial: 0
    property int sourceSerial: 0
    property bool sourceLoading: false
    property var sourceSyncedLines: []
    property string sourcePlain: ""
    // Lyrics the user added to this local/server track (TTML, LRC or text).
    property bool sourceCustom: false
    property string sourceFormat: ""
    readonly property int sourceCurrentIndex: {
        if (!root.isSourceTrack || root.sourceSyncedLines.length === 0) return -1;
        const pos = MusicPlayer.positionMs / 1000;
        let active = 0;
        for (let i = 0; i < root.sourceSyncedLines.length; i++) {
            if (root.sourceSyncedLines[i].time <= pos + 0.05) active = i;
            else break;
        }
        return active;
    }

    readonly property bool showSynced: root.isSourceTrack ? root.sourceSyncedLines.length > 0 : LyricsService.hasSyncedLines
    readonly property bool showPlain: !showSynced && (root.isSourceTrack ? root.sourcePlain.length > 0 : LyricsService.hasPlainLyrics)
    readonly property bool instrumental: !root.isSourceTrack && !showSynced && !showPlain && LyricsService.instrumental
    readonly property bool searching: !showSynced && !showPlain && !instrumental && (root.isSourceTrack ? root.sourceLoading : LyricsService.searching)
    readonly property bool notFound: !showSynced && !showPlain && !instrumental && !searching

    readonly property var providers: [
        { key: "auto", icon: "auto_awesome", label: Translation.tr("Automatic") },
        { key: "betterlyrics", icon: "subtitles", label: "BetterLyrics" },
        { key: "lrcmux", icon: "lyrics", label: "lrcmux" },
        { key: "netease", icon: "cloud", label: "NetEase" },
        { key: "lrclib", icon: "timer", label: "LRCLib" },
        { key: "ytmusic", icon: "smart_display", label: "YouTube Music" },
        { key: "genius", icon: "music_note", label: "Genius" }
    ]
    readonly property var chosen: providers.find(p => p.key === MusicStore.lyricsProvider) ?? providers[0]
    readonly property string sourceName: showSynced ? LyricsService.syncedSourceName
        : showPlain ? LyricsService.plainSourceName : ""

    // --- Feed the service from the player (online tracks only) ---------------------
    Binding { target: LyricsService; property: "trackKey"; value: root.videoId; when: !root.isSourceTrack; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "title"; value: root.cur?.title || ""; when: !root.isSourceTrack; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "artist"; value: root.cur?.artistsText || ""; when: !root.isSourceTrack; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "album"; value: root.cur?.album || ""; when: !root.isSourceTrack; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "length"; value: MusicPlayer.durationMs / 1000; when: !root.isSourceTrack; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "position"; value: MusicPlayer.positionMs / 1000; when: !root.isSourceTrack; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "playing"; value: MusicPlayer.isPlaying; when: !root.isSourceTrack; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "provider"; value: MusicStore.lyricsProvider; when: !root.isSourceTrack; restoreMode: Binding.RestoreNone }
    Connections {
        target: LyricsService
        enabled: !root.isSourceTrack
        function onSeekRequested(seconds) { MusicPlayer.seek(seconds * 1000); }
    }

    // Parse LRC text into [{ time, text }] sorted by time, or return empty array if plain.
    function parseLrc(raw: string): var {
        if (!raw) return [];
        const lines = String(raw).split(/\r?\n/);
        let offsetMs = 0;
        const offsetMatch = raw.match(/^\s*\[offset:\s*([+-]?\d+)\s*\]/im);
        if (offsetMatch) offsetMs = Number(offsetMatch[1]) || 0;
        const tagRe = /\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]/g;
        const out = [];
        for (let i = 0; i < lines.length; i++) {
            const line = lines[i];
            const times = [];
            tagRe.lastIndex = 0;
            let m;
            while ((m = tagRe.exec(line)) !== null) {
                const min = Number(m[1]) || 0;
                const sec = Number(m[2]) || 0;
                const fracStr = m[3] || "0";
                const frac = Number(fracStr) / Math.pow(10, fracStr.length);
                times.push(Math.max(0, min * 60 + sec + frac - offsetMs / 1000));
            }
            if (times.length === 0) continue;
            const text = line.replace(tagRe, "").trim();
            if (!text) continue;
            for (let j = 0; j < times.length; j++) {
                out.push({ time: times[j], text: text });
            }
        }
        out.sort((a, b) => a.time - b.time);
        return out;
    }

    // Local & server lyrics come exclusively from MusicSources (never YouTube/online).
    function loadSourceLyrics(): void {
        const id = ++root.sourceSerial;
        root.sourceSyncedLines = [];
        root.sourcePlain = "";
        root.sourceCustom = false;
        root.sourceFormat = "";
        if (!root.isSourceTrack || !root.videoId) {
            root.sourceLoading = false;
            return;
        }
        root.sourceLoading = true;
        MusicSources.request({ op: "sourceLyrics", videoId: root.videoId }, result => {
            if (id !== root.sourceSerial) return;
            root.sourceLoading = false;
            if (!result || !result.ok) return;
            root.applySourceLyrics(result.data || {});
        });
    }

    // A sourceLyrics/sourceLyricsSet answer: parsed lines (TTML, LRC) win over the raw text.
    function applySourceLyrics(d): void {
        root.sourceCustom = !!d.custom;
        root.sourceFormat = String(d.format || (d.kind === "synced" ? "lrc" : ""));
        root.sourceSyncedLines = [];
        root.sourcePlain = "";
        if (d.kind === "synced" && (d.lines || []).length) {
            root.sourceSyncedLines = Array.from(d.lines).map(l => ({
                time: Number(l.startMs) / 1000,
                endTime: Number(l.endMs) / 1000,
                text: String(l.text ?? "")
            }));
            return;
        }
        const raw = String(d.lyrics || d.text || "");
        if (!raw.trim()) return;
        const synced = root.parseLrc(raw);
        if (synced.length > 0)
            root.sourceSyncedLines = synced;
        else
            root.sourcePlain = raw.trim();
    }

    // Hand-added lyrics for local/server tracks: from a file (portal picker) or the clipboard.
    function saveCustomLyrics(params): void {
        const vid = root.videoId;
        if (!vid) return;
        root.sourceLoading = true;
        const id = ++root.sourceSerial;
        MusicSources.request(Object.assign({ op: "sourceLyricsSet", videoId: vid }, params), result => {
            if (id !== root.sourceSerial) return;
            root.sourceLoading = false;
            if (!result?.ok) {
                MusicStore.toast(Translation.tr("Could not read those lyrics. Use TTML, LRC or plain text"), "error", "error", "", null);
                root.loadSourceLyrics();
                return;
            }
            if (result.data?.removed) {
                MusicStore.toast(Translation.tr("Custom lyrics removed"), "delete", "info", "", null);
                root.loadSourceLyrics();
                return;
            }
            root.applySourceLyrics(result.data || {});
            MusicStore.toast(Translation.tr("Lyrics saved for this song"), "lyrics", "info", "", null);
        });
    }

    function pickLyricsFile(): void {
        if (lyricsPick.running) return;
        lyricsPick.command = ["python3", `${Directories.scriptPath}/portal_pick.py`,
            "--title", Translation.tr("Choose a lyrics file"),
            "--filter", Translation.tr("Lyrics") + "|*.ttml;*.lrc;*.txt;*.xml"];
        lyricsPick.running = true;
    }

    function openCustomMenu(anchor): void {
        const add = [{
            icon: "upload_file",
            label: root.sourceCustom ? Translation.tr("Replace with a file…") : Translation.tr("Add lyrics from a file…"),
            shortcut: "TTML · LRC",
            run: () => root.pickLyricsFile()
        }, {
            icon: "content_paste",
            label: Translation.tr("Paste lyrics"),
            run: () => {
                const text = String(Quickshell.clipboardText || "");
                if (text.trim()) root.saveCustomLyrics({ text: text });
                else MusicStore.toast(Translation.tr("The clipboard is empty"), "content_paste_off", "info", "", null);
            }
        }];
        const manage = [{
            icon: "refresh",
            label: Translation.tr("Reload lyrics"),
            run: () => root.loadSourceLyrics()
        }];
        if (root.sourceCustom)
            manage.push({ icon: "delete", label: Translation.tr("Remove custom lyrics"), run: () => root.saveCustomLyrics({ text: "" }) });
        MusicStore.openActions([add, manage], anchor);
    }

    Process {
        id: lyricsPick
        stdout: StdioCollector { id: lyricsPickOut }
        onExited: code => {
            if (code !== 0) return;
            const path = String(lyricsPickOut.text).split("\n")[0].trim();
            if (path) root.saveCustomLyrics({ path: path });
        }
    }

    // YouTube Music's lyrics come from the app's backend (online tracks only).
    function loadYouTube(): void {
        const id = ++root.serial;
        LyricsService.externalLines = [];
        LyricsService.externalPlain = "";
        if (!root.videoId || root.isSourceTrack) {
            LyricsService.externalLoading = false;
            return;
        }
        LyricsService.externalLoading = true;
        MusicStore.backend.call({ op: "lyrics", videoId: root.videoId }, result => {
            if (id !== root.serial) return;
            LyricsService.externalLoading = false;
            if (!result.ok) return;
            const d = result.data || {};
            if (d.kind === "synced" && (d.lines || []).length) {
                LyricsService.externalLines = Array.from(d.lines).map(l => ({
                    time: Number(l.startMs) / 1000,
                    endTime: Number(l.endMs) / 1000,
                    text: String(l.text ?? "")
                }));
            } else if (d.kind === "plain" && d.text) {
                LyricsService.externalPlain = d.text;
            }
        });
    }

    function loadLyrics(): void {
        if (root.isSourceTrack) {
            loadYouTube(); // clears external state and returns without querying backend
            loadSourceLyrics();
        } else {
            root.sourceSerial++;
            root.sourceLoading = false;
            root.sourceSyncedLines = [];
            root.sourcePlain = "";
            loadYouTube();
            LyricsService.initiliazeLyrics();
        }
    }

    onVideoIdChanged: loadLyrics()
    Component.onCompleted: {
        if (root.isSourceTrack) {
            loadYouTube();
            loadSourceLyrics();
        } else {
            LyricsService.initiliazeLyrics();
            if (LyricsService.trackKey !== root.videoId || (!LyricsService.externalHasLines && !LyricsService.externalPlain))
                loadYouTube();
        }
    }

    function openSources(anchor): void {
        const states = LyricsService.providerStates;
        const entries = root.providers.map(p => {
            const st = states.find(s => s.key === p.key);
            const note = !st ? "" : st.searching ? Translation.tr("Searching")
                : st.found ? (st.words ? Translation.tr("Word sync") : Translation.tr("Found")) : "";
            return {
                icon: p.icon,
                label: p.label,
                shortcut: note,
                checked: MusicStore.lyricsProvider === p.key,
                run: () => {
                    MusicStore.lyricsProvider = p.key;
                    LyricsService.initiliazeLyrics();
                }
            };
        });
        MusicStore.openActions([entries, [{
            icon: "refresh",
            label: Translation.tr("Search again"),
            run: () => {
                LyricsService.retrySearch();
                root.loadYouTube();
            }
        }]], anchor);
    }

    // The player clock for MediaModeLyrics: its karaoke timer calls positionChanged().
    QtObject {
        id: playerClock
        readonly property bool isPlaying: MusicPlayer.isPlaying
        readonly property real rate: 1
        function positionChanged() { LyricsService.tick(); }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: MusicStyle.gapSmall

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Loader {
                anchors.fill: parent
                active: root.showSynced && !root.isSourceTrack
                sourceComponent: MediaModeLyrics {
                    player: playerClock
                    translations: null
                    largeFontSize: root.width < MusicStyle.npPanelMinWidth + 80 ? MusicStyle.npLyricsFontNarrow : MusicStyle.npLyricsFont
                    activeColor: MusicStyle.sc(root.scheme, "colPrimary")
                    textColor: MusicStyle.sc(root.scheme, "colOnSurface")
                    dimTextColor: MusicStyle.sc(root.scheme, "colSubtext")
                    backgroundVoiceColor: MusicStyle.sc(root.scheme, "colTertiary")
                }
            }

            // Synced LRC view for local / server tracks (no external LyricsService leaks).
            ListView {
                id: sourceLyricsView
                anchors.fill: parent
                visible: root.showSynced && root.isSourceTrack
                clip: true
                spacing: MusicStyle.gap
                boundsBehavior: Flickable.StopAtBounds
                model: root.isSourceTrack ? root.sourceSyncedLines : []
                readonly property int activeLine: root.sourceCurrentIndex
                onActiveLineChanged: {
                    if (activeLine >= 0 && activeLine < count)
                        positionViewAtIndex(activeLine, ListView.Center);
                }
                header: Item { width: 1; height: sourceLyricsView.height * 0.3 }
                footer: Item { width: 1; height: sourceLyricsView.height * 0.3 }
                delegate: Item {
                    id: lyricRow
                    required property var modelData
                    required property int index
                    readonly property bool isCurrent: index === root.sourceCurrentIndex
                    readonly property int dist: Math.abs(index - root.sourceCurrentIndex)
                    width: sourceLyricsView.width
                    height: lyricText.implicitHeight + MusicStyle.gapSmall
                    MusicText {
                        id: lyricText
                        width: parent.width
                        anchors.verticalCenter: parent.verticalCenter
                        text: lyricRow.modelData.text
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignHCenter
                        font.pixelSize: lyricRow.isCurrent
                            ? (root.width < MusicStyle.npPanelMinWidth + 80 ? MusicStyle.npLyricsFontNarrow : MusicStyle.npLyricsFont)
                            : MusicStyle.textBodyLargeSize
                        font.weight: lyricRow.isCurrent ? MusicStyle.textSectionWeight : MusicStyle.textLabelWeight
                        color: lyricRow.isCurrent ? MusicStyle.sc(root.scheme, "colPrimary")
                            : lyricMouse.containsMouse ? MusicStyle.sc(root.scheme, "colOnSurface")
                            : lyricRow.dist <= 2 ? MusicStyle.sc(root.scheme, "colOnSurface") : MusicStyle.sc(root.scheme, "colSubtext")
                        opacity: lyricRow.isCurrent ? 1.0 : Math.max(0.38, 1.0 - lyricRow.dist * 0.16)
                        Behavior on opacity {
                            enabled: MusicStyle.animate
                            NumberAnimation { duration: MusicStyle.motionFast.duration }
                        }
                    }
                    MouseArea {
                        id: lyricMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: MusicPlayer.seek(lyricRow.modelData.time * 1000)
                    }
                }
            }

            Flickable {
                anchors.fill: parent
                visible: root.showPlain
                clip: true
                contentHeight: plainText.implicitHeight + MusicStyle.gapLarge * 2
                boundsBehavior: Flickable.StopAtBounds
                MusicText {
                    id: plainText
                    y: MusicStyle.gapLarge
                    width: parent.width
                    text: root.isSourceTrack ? root.sourcePlain : LyricsService.plainLyrics
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                    color: MusicStyle.sc(root.scheme, "colOnSurface")
                    font.pixelSize: MusicStyle.textBodyLargeSize
                    font.weight: MusicStyle.textLabelWeight
                    lineHeightMode: Text.FixedHeight
                    lineHeight: MusicStyle.textBodyLargeLineHeight
                }
            }

            MusicSkeleton {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                visible: root.searching
                shown: visible
                variant: "rows"
                count: MusicStyle.npLyricSkeletons
            }

            MusicEmptyState {
                anchors.centerIn: parent
                width: parent.width
                visible: root.instrumental || root.notFound
                symbol: root.instrumental ? "piano" : "lyrics"
                title: root.instrumental ? Translation.tr("Instrumental") : Translation.tr("Lyrics unavailable for this song")
                text: root.instrumental ? ""
                    : root.isLocalTrack ? Translation.tr("No .ttml/.lrc file or embedded lyrics. Add a TTML or LRC file")
                    : root.isServerTrack ? Translation.tr("No lyrics available on the server")
                    : MusicStore.lyricsProvider === "auto"
                        ? Translation.tr("No source had lyrics for it")
                        : Translation.tr("%1 had nothing. Try another source").arg(root.chosen.label)
                actionLabel: root.isSourceTrack ? Translation.tr("Add lyrics") : Translation.tr("Search again")
                onAction: {
                    if (root.isSourceTrack) {
                        root.pickLyricsFile();
                    } else {
                        LyricsService.retrySearch();
                        root.loadYouTube();
                    }
                }
            }
        }

        // Source: what is showing, and the switch to another provider (online only).
        RowLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.gapSmall
            MusicButton {
                id: sourceButton
                visible: !root.isSourceTrack
                kind: "tonal"
                size: MusicStyle.buttonHeightSmall
                symbol: root.chosen.icon
                label: MusicStore.lyricsProvider === "auto"
                    ? (root.sourceName ? Translation.tr("Auto · %1").arg(root.sourceName) : Translation.tr("Automatic"))
                    : root.chosen.label
                tooltip: Translation.tr("Lyrics source")
                onClicked: root.openSources(sourceButton)
            }
            MusicButton {
                id: sourceLyricsButton
                visible: root.isSourceTrack
                kind: "tonal"
                size: MusicStyle.buttonHeightSmall
                symbol: root.sourceCustom ? "edit_note" : (root.isLocalTrack ? "folder" : "dns")
                label: root.sourceCustom ? Translation.tr("Yours · %1").arg((root.sourceFormat || "text").toUpperCase())
                    : root.isLocalTrack ? Translation.tr("Local · .ttml / .lrc / tags")
                    : root.playingServerName ? Translation.tr("Server · %1").arg(root.playingServerName)
                    : Translation.tr("Server lyrics")
                tooltip: Translation.tr("Add, replace or reload lyrics")
                onClicked: root.openCustomMenu(sourceLyricsButton)
            }
            MusicBadge {
                visible: !root.isSourceTrack && root.showSynced && LyricsService.hasWordTiming
                text: Translation.tr("Word sync")
            }
            Item { Layout.fillWidth: true }
        }
    }
}
