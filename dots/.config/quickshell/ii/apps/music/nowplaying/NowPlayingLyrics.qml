pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.common
import qs.modules.common.widgets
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
    // Clean Now Playing style: left-aligned synced lyrics list with large active verse and footer hint.
    property bool cleanStyle: false
    // Only the data (lines, providers, menus): the marquee Now Playing sets the verses itself.
    property bool headless: false
    property color fadeColor: MusicStyle.colLayer1
    property var coming: null               // the song a mix brings in, once it is the one to show
    property real comingMs: 0
    readonly property var cur: root.coming ?? MusicPlayer.current
    // As listed, so the search does not start over when the engine reports its own length.
    readonly property real lengthMs: Number(cur?.durationMs || Number(cur?.duration || 0) * 1000)
        || (root.coming ? 0 : MusicPlayer.durationMs)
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
    readonly property real lyricsOffsetSec: root.videoId ? MusicMix.lyricsOffsetOf(root.videoId) : 0.0
    readonly property real syncedPositionSec: Math.max(0, (root.coming ? root.comingMs : MusicPlayer.positionMs) / 1000 + root.lyricsOffsetSec)
    readonly property real syncedPlaybackRate: MusicMix.playback.active ? Math.max(0.5, MusicMix.playback.playbackRate) : Math.max(0.5, MusicPlayer.speed)
    readonly property int sourceCurrentIndex: {
        if (!root.isSourceTrack || root.sourceSyncedLines.length === 0) return -1;
        const pos = root.syncedPositionSec;
        let active = 0;
        for (let i = 0; i < root.sourceSyncedLines.length; i++) {
            if (root.sourceSyncedLines[i].time <= pos + 0.05) active = i;
            else break;
        }
        return active;
    }

    readonly property bool hasSourceSynced: root.isSourceTrack && root.sourceSyncedLines.length > 0
    readonly property bool hasSourcePlain: root.isSourceTrack && root.sourcePlain.length > 0
    readonly property bool hasSourceAny: root.hasSourceSynced || root.hasSourcePlain
    readonly property string effectiveProvider: (root.isSourceTrack && MusicStore.lyricsProvider === "ytmusic")
        || (!root.isSourceTrack && MusicStore.lyricsProvider === "source")
        ? "auto" : MusicStore.lyricsProvider
    readonly property bool preferSource: root.isSourceTrack && (
        root.effectiveProvider === "source"
        || (root.effectiveProvider === "auto" && (root.sourceCustom || root.hasSourceSynced || (root.hasSourcePlain && !LyricsService.hasSyncedLines)))
    )
    readonly property bool useSourceSynced: root.preferSource && root.hasSourceSynced
    readonly property bool useSourcePlain: root.preferSource && !root.hasSourceSynced && root.hasSourcePlain
    readonly property bool useSourceLyrics: root.useSourceSynced || root.useSourcePlain
    readonly property var activeSyncedLines: root.useSourceSynced ? root.sourceSyncedLines : LyricsService.syncedLines
    readonly property string activePlainLyrics: root.useSourcePlain ? root.sourcePlain : LyricsService.plainLyrics

    readonly property bool showSynced: root.useSourceSynced || (!root.preferSource && LyricsService.hasSyncedLines)
    readonly property bool showPlain: !showSynced && (root.useSourcePlain || (!root.preferSource && root.effectiveProvider !== "source" && LyricsService.hasPlainLyrics))
    readonly property bool instrumental: !root.useSourceLyrics && !showSynced && !showPlain && root.effectiveProvider !== "source" && LyricsService.instrumental
    readonly property bool searching: !showSynced && !showPlain && !instrumental
        && (root.effectiveProvider === "source" ? root.sourceLoading
            : root.effectiveProvider === "auto" ? (root.sourceLoading || LyricsService.searching)
            : LyricsService.searching)
    readonly property bool notFound: !showSynced && !showPlain && !instrumental && !searching

    readonly property string sourceLabel: root.sourceCustom
        ? Translation.tr("Yours · %1").arg((root.sourceFormat || "text").toUpperCase())
        : root.isLocalTrack ? Translation.tr("Local")
        : root.playingServerName ? root.playingServerName
        : Translation.tr("Server")
    readonly property var providers: {
        const list = [{ key: "auto", icon: "auto_awesome", label: Translation.tr("Automatic") }];
        if (root.isSourceTrack) {
            list.push({
                key: "source",
                icon: root.sourceCustom ? "edit_note" : (root.isLocalTrack ? "folder" : "dns"),
                label: root.sourceLabel
            });
        }
        list.push(
            { key: "betterlyrics", icon: "subtitles", label: "BetterLyrics" },
            { key: "lrcmux", icon: "lyrics", label: "lrcmux" },
            { key: "netease", icon: "cloud", label: "NetEase" },
            { key: "lrclib", icon: "timer", label: "LRCLib" }
        );
        if (!root.isSourceTrack)
            list.push({ key: "ytmusic", icon: "smart_display", label: "YouTube Music" });
        list.push({ key: "genius", icon: "music_note", label: "Genius" });
        return list;
    }
    readonly property var chosen: providers.find(p => p.key === root.effectiveProvider) ?? providers[0]
    readonly property string sourceName: root.useSourceLyrics ? root.sourceLabel
        : showSynced ? LyricsService.syncedSourceName
        : showPlain ? LyricsService.plainSourceName : ""

    // --- Feed the service from the player (online, local, and server tracks) -------
    readonly property string trackAlbum: String(root.cur?.albumName || (typeof root.cur?.album === "string" ? root.cur.album : "") || "")
    Binding { target: LyricsService; property: "trackKey"; value: root.videoId; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "title"; value: root.cur?.title || ""; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "artist"; value: root.cur?.artistsText || MusicStore.subtitle(root.cur) || ""; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "album"; value: root.trackAlbum; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "length"; value: root.lengthMs / 1000; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "position"; value: root.syncedPositionSec; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "playing"; value: MusicPlayer.isPlaying; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "provider"; value: root.effectiveProvider === "source" ? "auto" : root.effectiveProvider; restoreMode: Binding.RestoreNone }

    // Translation: the lines on screen go to MusicLyricsTranslation while this tab lives
    // (the binding restores [] when it closes; results stay cached per song).
    readonly property var shownLines: root.showSynced
        ? Array.from(root.activeSyncedLines).map(l => l?.text ?? "")
        : root.showPlain ? String(root.activePlainLyrics).split("\n")
        : []
    Binding { target: MusicLyricsTranslation; property: "sourceLines"; value: root.shownLines }
    readonly property var translations: MusicLyricsTranslation.translations
    readonly property int translationSize: Math.round(MusicStyle.textBodyLargeSize * 0.86)

    function openTranslation(anchor): void {
        const cur = MusicStore.lyricsTranslation;
        const pick = code => ({
            label: code ? MusicLyricsTranslation.languageName(code) : Translation.tr("Off"),
            checked: cur === code,
            run: () => MusicStore.lyricsTranslation = code
        });
        const groups = [[pick("")]];
        if (MusicLyricsTranslation.failed)
            groups[0].push({ icon: "refresh", label: Translation.tr("Try again"), run: () => MusicLyricsTranslation.retry() });
        groups.push(MusicLyricsTranslation.languages.map(l => pick(l.code)));
        MusicStore.openActions(groups, anchor);
    }
    Connections {
        target: LyricsService
        enabled: !root.useSourceLyrics
        function onSeekRequested(seconds) {
            const seekMs = Math.max(0, (Number(seconds) - root.lyricsOffsetSec) * 1000);
            MusicPlayer.seek(seekMs);
        }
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
            LyricsService.initiliazeLyrics();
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
            LyricsService.initiliazeLyrics();
        } else {
            LyricsService.initiliazeLyrics();
            if (LyricsService.trackKey !== root.videoId || (!LyricsService.externalHasLines && !LyricsService.externalPlain))
                loadYouTube();
        }
    }

    function openSources(anchor): void {
        const states = LyricsService.providerStates;
        const entries = root.providers.map(p => {
            let note = "";
            if (p.key === "source") {
                note = root.sourceLoading ? Translation.tr("Searching")
                    : root.hasSourceAny ? Translation.tr("Found") : "";
            } else {
                const st = states.find(s => s.key === p.key);
                note = !st ? "" : st.searching ? Translation.tr("Searching")
                    : st.found ? (st.words ? Translation.tr("Word sync") : Translation.tr("Found")) : "";
            }
            return {
                icon: p.icon,
                label: p.label,
                shortcut: note,
                checked: root.effectiveProvider === p.key,
                run: () => {
                    MusicStore.lyricsProvider = p.key;
                    LyricsService.initiliazeLyrics();
                }
            };
        });
        const groups = [entries];
        if (root.isSourceTrack) {
            const custom = [{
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
            if (root.sourceCustom)
                custom.push({ icon: "delete", label: Translation.tr("Remove custom lyrics"), run: () => root.saveCustomLyrics({ text: "" }) });
            groups.push(custom);
        }
        groups.push([{
            icon: "refresh",
            label: Translation.tr("Search again"),
            run: () => {
                LyricsService.retrySearch();
                if (root.isSourceTrack) root.loadSourceLyrics();
                else root.loadYouTube();
            }
        }]);
        MusicStore.openActions(groups, anchor);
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
                active: root.showSynced && !root.useSourceSynced && !root.cleanStyle && !root.headless
                sourceComponent: MediaModeLyrics {
                    player: playerClock
                    translations: root.translations
                    largeFontSize: root.width < MusicStyle.npPanelMinWidth + 80 ? MusicStyle.npLyricsFontNarrow : MusicStyle.npLyricsFont
                    activeColor: MusicStyle.sc(root.scheme, "colPrimary")
                    textColor: MusicStyle.sc(root.scheme, "colOnSurface")
                    dimTextColor: MusicStyle.sc(root.scheme, "colSubtext")
                    backgroundVoiceColor: MusicStyle.sc(root.scheme, "colTertiary")
                }
            }

            // Clean style synced lyrics (online + local/server): left-aligned, large active
            // verse in axesHero / colOnSecondaryContainer, past lines dimmed, top/bottom fade.
            Item {
                anchors.fill: parent
                visible: root.showSynced && root.cleanStyle
                readonly property var cleanLines: root.headless || !root.cleanStyle ? [] : root.activeSyncedLines
                readonly property int cleanActive: root.useSourceSynced ? root.sourceCurrentIndex : LyricsService.currentIndex

                Timer {
                    interval: 120
                    repeat: true
                    running: parent.visible && !root.useSourceSynced && MusicPlayer.isPlaying && MusicPlayer.windowVisible
                    onTriggered: LyricsService.tick()
                }

                ListView {
                    id: cleanLyricsView
                    anchors.fill: parent
                    clip: true
                    spacing: MusicStyle.npCleanLyricGap
                    boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
                    model: parent.cleanLines
                    readonly property int activeLine: parent.cleanActive
                    TouchpadScrollHandler {
                        id: cleanLyricsScroll
                        flickable: cleanLyricsView
                        forceEnabled: true
                        bounce: MusicStyle.scrollBounce
                    }
                    onActiveLineChanged: {
                        if (activeLine >= 0 && activeLine < count) {
                            cleanLyricsScroll.stop();
                            positionViewAtIndex(activeLine, ListView.Center);
                        }
                    }
                    Component.onCompleted: {
                        if (activeLine >= 0 && activeLine < count)
                            positionViewAtIndex(activeLine, ListView.Center);
                    }
                    header: Item { width: 1; height: 40 }
                    footer: Item { width: 1; height: Math.max(80, cleanLyricsView.height * 0.35) }
                    delegate: Item {
                        id: cleanRow
                        required property var modelData
                        required property int index
                        readonly property int curIdx: cleanLyricsView.activeLine
                        readonly property bool isCurrent: index === curIdx
                        readonly property bool isPast: curIdx >= 0 && index < curIdx
                        readonly property string translated: root.translations?.[String(modelData?.text ?? "").trim()] ?? ""
                        width: cleanLyricsView.width
                        height: cleanLyricText.implicitHeight + (cleanRow.translated ? cleanTr.implicitHeight : 0)

                        MusicText {
                            id: cleanLyricText
                            width: parent.width
                            text: String(cleanRow.modelData?.text ?? "")
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            horizontalAlignment: Text.AlignLeft
                            axes: cleanRow.isCurrent ? MusicStyle.axesHero : null
                            font.pixelSize: cleanRow.isCurrent ? MusicStyle.npCleanLyricActiveSize : MusicStyle.npCleanLyricSize
                            font.weight: cleanRow.isCurrent ? Font.ExtraBold : MusicStyle.textTitleRowWeight
                            font.letterSpacing: cleanRow.isCurrent ? -0.6 : 0
                            lineHeightMode: Text.FixedHeight
                            lineHeight: cleanRow.isCurrent ? MusicStyle.npCleanLyricActiveLine : MusicStyle.npCleanLyricLine
                            color: cleanRow.isCurrent ? MusicStyle.colOnSecondaryContainer
                                : cleanRow.isPast ? MusicStyle.colSubtext
                                : MusicStyle.colOnSurface
                            opacity: cleanRowMouse.pressed ? 0.72
                                : cleanRow.isCurrent ? 1.0
                                : cleanRowMouse.containsMouse ? 1.0
                                : cleanRow.isPast ? 0.6 : 1.0
                            Behavior on opacity {
                                enabled: MusicStyle.animate
                                NumberAnimation { duration: MusicStyle.motionFast.duration }
                            }
                        }
                        MusicText {
                            id: cleanTr
                            anchors.top: cleanLyricText.bottom
                            width: parent.width
                            visible: cleanRow.translated.length > 0
                            text: cleanRow.translated
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            horizontalAlignment: Text.AlignLeft
                            color: MusicStyle.colSubtext
                            opacity: cleanLyricText.opacity
                            font.pixelSize: root.translationSize
                        }
                        Accessible.role: Accessible.Button
                        Accessible.name: cleanLyricText.text
                        Accessible.onPressAction: cleanRowMouse.clicked(null)
                        MouseArea {
                            id: cleanRowMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                if (root.useSourceSynced) MusicPlayer.seek(Math.max(0, (Number(cleanRow.modelData.time) - root.lyricsOffsetSec) * 1000));
                                else LyricsService.changeDurationToIndex(cleanRow.index);
                            }
                        }
                    }
                }

                // Soft top & bottom fade matching prototype mask-image (12% top, 20% bottom)
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.top: parent.top
                    height: Math.round(parent.height * 0.12)
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: root.fadeColor }
                        GradientStop { position: 1.0; color: Qt.rgba(root.fadeColor.r, root.fadeColor.g, root.fadeColor.b, 0) }
                    }
                }
                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: Math.round(parent.height * 0.20)
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.rgba(root.fadeColor.r, root.fadeColor.g, root.fadeColor.b, 0) }
                        GradientStop { position: 1.0; color: root.fadeColor }
                    }
                }
            }

            // Synced LRC view for local / server embedded or sidecar lyrics.
            ListView {
                id: sourceLyricsView
                anchors.fill: parent
                visible: root.showSynced && root.useSourceSynced && !root.cleanStyle
                clip: true
                spacing: MusicStyle.gap
                boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
                model: root.useSourceSynced && !root.headless ? root.sourceSyncedLines : []
                readonly property int activeLine: root.sourceCurrentIndex
                TouchpadScrollHandler {
                    id: sourceLyricsScroll
                    flickable: sourceLyricsView
                    forceEnabled: true
                    bounce: MusicStyle.scrollBounce
                }
                onActiveLineChanged: {
                    if (activeLine >= 0 && activeLine < count) {
                        sourceLyricsScroll.stop();
                        positionViewAtIndex(activeLine, ListView.Center);
                    }
                }
                header: Item { width: 1; height: sourceLyricsView.height * 0.3 }
                footer: Item { width: 1; height: sourceLyricsView.height * 0.3 }
                delegate: Item {
                    id: lyricRow
                    required property var modelData
                    required property int index
                    readonly property bool isCurrent: index === root.sourceCurrentIndex
                    readonly property int dist: Math.abs(index - root.sourceCurrentIndex)
                    readonly property string translated: root.translations?.[String(modelData?.text ?? "").trim()] ?? ""
                    width: sourceLyricsView.width
                    height: lyricText.implicitHeight + (lyricRow.translated ? lyricTr.implicitHeight : 0) + MusicStyle.gapSmall
                    MusicText {
                        id: lyricText
                        width: parent.width
                        y: MusicStyle.gapSmall / 2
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
                        opacity: lyricMouse.pressed ? 0.72
                            : lyricRow.isCurrent ? 1.0
                            : lyricMouse.containsMouse ? 0.96
                            : Math.max(0.38, 1.0 - lyricRow.dist * 0.16)
                        Behavior on opacity {
                            enabled: MusicStyle.animate
                            NumberAnimation { duration: MusicStyle.motionFast.duration }
                        }
                    }
                    MusicText {
                        id: lyricTr
                        anchors.top: lyricText.bottom
                        width: parent.width
                        visible: lyricRow.translated.length > 0
                        text: lyricRow.translated
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignHCenter
                        color: MusicStyle.sc(root.scheme, "colSubtext")
                        opacity: lyricText.opacity
                        font.pixelSize: root.translationSize
                    }
                    Accessible.role: Accessible.Button
                    Accessible.name: lyricText.text
                    Accessible.onPressAction: lyricMouse.clicked(null)
                    MouseArea {
                        id: lyricMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: MusicPlayer.seek(Math.max(0, (Number(lyricRow.modelData.time) - root.lyricsOffsetSec) * 1000))
                    }
                }
            }

            Flickable {
                id: plainLyricsFlick
                anchors.fill: parent
                visible: root.showPlain
                clip: true
                contentHeight: (root.translations ? plainBilingual.implicitHeight : plainText.implicitHeight) + MusicStyle.gapLarge * 2
                boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
                TouchpadScrollHandler {
                    flickable: plainLyricsFlick
                    forceEnabled: true
                    bounce: MusicStyle.scrollBounce
                }
                MusicText {
                    id: plainText
                    y: MusicStyle.gapLarge
                    width: parent.width
                    text: root.headless ? "" : root.activePlainLyrics
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                    color: MusicStyle.sc(root.scheme, "colOnSurface")
                    font.pixelSize: MusicStyle.textBodyLargeSize
                    font.weight: MusicStyle.textLabelWeight
                    lineHeightMode: Text.FixedHeight
                    lineHeight: MusicStyle.textBodyLargeLineHeight
                    visible: !root.translations
                }
                Column {
                    id: plainBilingual
                    y: MusicStyle.gapLarge
                    width: parent.width
                    visible: !!root.translations
                    Repeater {
                        model: root.translations && !root.headless ? root.shownLines : []
                        delegate: Column {
                            id: plainLine
                            required property string modelData
                            readonly property string translated: root.translations?.[modelData.trim()] ?? ""
                            width: plainBilingual.width
                            MusicText {
                                width: parent.width
                                // An empty line keeps its height: verse breaks stay.
                                text: plainLine.modelData.length ? plainLine.modelData : " "
                                textFormat: Text.PlainText
                                wrapMode: Text.Wrap
                                horizontalAlignment: Text.AlignHCenter
                                color: MusicStyle.sc(root.scheme, "colOnSurface")
                                font.pixelSize: MusicStyle.textBodyLargeSize
                                font.weight: MusicStyle.textLabelWeight
                                lineHeightMode: Text.FixedHeight
                                lineHeight: MusicStyle.textBodyLargeLineHeight
                            }
                            MusicText {
                                width: parent.width
                                visible: plainLine.translated.length > 0
                                text: plainLine.translated
                                textFormat: Text.PlainText
                                wrapMode: Text.Wrap
                                horizontalAlignment: Text.AlignHCenter
                                color: MusicStyle.sc(root.scheme, "colSubtext")
                                font.pixelSize: root.translationSize
                            }
                        }
                    }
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
                    : root.effectiveProvider === "source"
                        ? (root.isLocalTrack ? Translation.tr("No .ttml/.lrc file or embedded lyrics. Add a TTML or LRC file") : Translation.tr("No lyrics available on the server"))
                    : root.effectiveProvider === "auto"
                        ? Translation.tr("No source had lyrics for it")
                        : Translation.tr("%1 had nothing. Try another source").arg(root.chosen.label)
                actionLabel: root.effectiveProvider === "source" ? Translation.tr("Add lyrics") : Translation.tr("Search again")
                onAction: {
                    if (root.effectiveProvider === "source") {
                        root.pickLyricsFile();
                    } else {
                        LyricsService.retrySearch();
                        if (root.isSourceTrack) root.loadSourceLyrics();
                        else root.loadYouTube();
                    }
                }
            }
        }

        // Source / footer: Clean style shows the prototype hint on the left and keeps
        // the source picker compact on the right; classic/cover keep the full pill on the left.
        RowLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.gapSmall
            MusicText {
                visible: root.cleanStyle && root.showSynced
                Layout.fillWidth: true
                text: Translation.tr("Tap a line to jump to it.")
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textCaptionSize
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textCaptionLineHeight
                elide: Text.ElideRight
            }
            MusicButton {
                id: sourceButton
                kind: root.cleanStyle ? "text-neutral" : "tonal"
                size: root.cleanStyle ? MusicStyle.iconButtonTiny : MusicStyle.buttonHeightSmall
                symbol: root.effectiveProvider === "auto" && root.useSourceLyrics
                    ? (root.sourceCustom ? "edit_note" : (root.isLocalTrack ? "folder" : "dns"))
                    : root.chosen.icon
                label: root.effectiveProvider === "auto"
                    ? (root.sourceName ? Translation.tr("Auto · %1").arg(root.sourceName) : Translation.tr("Automatic"))
                    : root.chosen.label
                tooltip: Translation.tr("Lyrics source")
                onClicked: root.openSources(sourceButton)
            }
            MusicBadge {
                visible: !root.cleanStyle && !root.useSourceLyrics && root.showSynced && LyricsService.hasWordTiming
                text: Translation.tr("Word sync")
            }
            Item { Layout.fillWidth: true; visible: !(root.cleanStyle && root.showSynced) }
            MusicButton {
                id: syncButton
                visible: root.showSynced
                property bool syncOpen: false
                kind: (syncOpen || Math.abs(root.lyricsOffsetSec) >= 0.05) ? "tonal" : "text-neutral"
                size: root.cleanStyle ? MusicStyle.iconButtonTiny : MusicStyle.buttonHeightSmall
                symbol: "tune"
                label: Math.abs(root.lyricsOffsetSec) >= 0.05
                    ? ((root.lyricsOffsetSec > 0 ? "+" : "−") + Math.abs(root.lyricsOffsetSec).toFixed(1) + " s")
                    : ""
                tooltip: Translation.tr("Lyrics sync")
                onClicked: syncOpen = !syncOpen
            }
            MusicButton {
                id: translateButton
                visible: root.showSynced || root.showPlain
                kind: MusicStore.lyricsTranslation ? "tonal" : "text-neutral"
                size: root.cleanStyle ? MusicStyle.iconButtonTiny : MusicStyle.buttonHeightSmall
                symbol: MusicLyricsTranslation.failed ? "error" : "translate"
                busy: MusicLyricsTranslation.loading
                // The code, not the name: the footer also holds the source pill.
                label: MusicStore.lyricsTranslation.toUpperCase()
                tooltip: MusicLyricsTranslation.failed ? Translation.tr("Could not translate the lyrics")
                    : MusicStore.lyricsTranslation ? Translation.tr("Translated to %1").arg(MusicLyricsTranslation.languageName(MusicStore.lyricsTranslation))
                    : Translation.tr("Translate lyrics")
                onClicked: root.openTranslation(translateButton)
            }
        }
    }

    MixPopover {
        opened: syncButton.syncOpen
        anchorItem: syncButton
        alignRight: true
        cardWidth: 272
        cardPadding: 0
        onClosed: syncButton.syncOpen = false
        NowPlayingMixSyncCard {
            Layout.fillWidth: true
            videoId: root.videoId
            primaryPage: false
            scheme: root.scheme
            compact: true
        }
    }
}
