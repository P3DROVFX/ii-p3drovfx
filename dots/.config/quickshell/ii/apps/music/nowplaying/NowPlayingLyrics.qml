pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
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
    clip: true
    // Optional colour scheme (MusicStyle names); the cover Now Playing passes its palette.
    property var scheme: null
    // Clean Now Playing style: left-aligned synced lyrics list with large active verse and footer hint.
    property bool cleanStyle: false
    // Only the data (lines, providers, menus): the marquee Now Playing sets the verses itself.
    property bool headless: false
    property color fadeColor: MusicStyle.colLayer1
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
    readonly property real lyricsOffsetSec: root.videoId ? MusicMix.lyricsOffsetOf(root.videoId) : 0.0
    readonly property real syncedPositionSec: Math.max(0, (MusicPlayer.positionMs / 1000) + root.lyricsOffsetSec)
    readonly property real syncedPlaybackRate: MusicMix.playback.active ? Math.max(0.5, MusicMix.playback.playbackRate) : 1.0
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

    // Stable per-track duration so minor ±0.5–5s codec duration refinements mid-song
    // never flip Math.round(duration) / fetchKey and wipe LyricsService.syncedLines!
    property string _latchedDurationVid: ""
    property real _latchedDurationSec: 0
    function _syncLatchedDuration(): void {
        const vid = root.videoId;
        const durSec = MusicPlayer.durationMs > 0 ? Math.round(MusicPlayer.durationMs / 1000) : 0;
        if (vid !== root._latchedDurationVid) {
            root._latchedDurationVid = vid;
            root._latchedDurationSec = durSec;
            return;
        }
        if (durSec > 0 && (root._latchedDurationSec <= 0 || Math.abs(durSec - root._latchedDurationSec) > 8)) {
            root._latchedDurationSec = durSec;
        }
    }
    Connections {
        target: MusicPlayer
        function onDurationMsChanged() { root._syncLatchedDuration(); }
    }

    // --- Feed the service from the player (online tracks only) ---------------------
    Binding { target: LyricsService; property: "trackKey"; value: root.videoId; when: !root.isSourceTrack; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "title"; value: root.cur?.title || ""; when: !root.isSourceTrack; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "artist"; value: root.cur?.artistsText || ""; when: !root.isSourceTrack; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "album"; value: root.cur?.album || ""; when: !root.isSourceTrack; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "length"; value: root._latchedDurationSec; when: !root.isSourceTrack; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "position"; value: root.syncedPositionSec; when: !root.isSourceTrack; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "rate"; value: root.syncedPlaybackRate; when: !root.isSourceTrack; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "playing"; value: MusicPlayer.isPlaying; when: !root.isSourceTrack; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "provider"; value: MusicStore.lyricsProvider; when: !root.isSourceTrack; restoreMode: Binding.RestoreNone }

    Connections {
        target: MusicMix
        function onLyricsOffsetChanged(vid, offsetSec) {
            if (!root.isSourceTrack && vid === root.videoId)
                LyricsService.reanchor(Math.max(0, (MusicPlayer.positionMs / 1000) + offsetSec));
        }
        function onTrackChanged(idx, vid, posMs, durMs) {
            if (!root.isSourceTrack && vid === root.videoId)
                LyricsService.reanchor(Math.max(0, (posMs / 1000) + MusicMix.lyricsOffsetOf(vid)));
        }
    }
    Connections {
        target: MusicPlayer
        function onSeekRequested() {
            if (!root.isSourceTrack)
                LyricsService.reanchor(root.syncedPositionSec);
        }
    }

    // Translation: the lines on screen go to MusicLyricsTranslation while this tab lives
    // (the binding restores [] when it closes; results stay cached per song).
    readonly property var shownLines: root.showSynced
        ? Array.from(root.isSourceTrack ? root.sourceSyncedLines : LyricsService.syncedLines).map(l => l?.text ?? "")
        : root.showPlain ? String(root.isSourceTrack ? root.sourcePlain : LyricsService.plainLyrics).split("\n")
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
        enabled: !root.isSourceTrack
        function onSeekRequested(seconds) { MusicPlayer.seek(Math.max(0, seconds - root.lyricsOffsetSec) * 1000); }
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
        root._syncLatchedDuration();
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
            LyricsService.reanchor(root.syncedPositionSec);
        }
    }

    onShowSyncedChanged: {
        if (root.showSynced && !root.isSourceTrack && Math.abs(LyricsService.syncPosition - root.syncedPositionSec) > 0.35) {
            LyricsService.reanchor(root.syncedPositionSec);
        }
    }

    onVideoIdChanged: loadLyrics()
    Component.onCompleted: {
        root._syncLatchedDuration();
        if (root.isSourceTrack) {
            loadYouTube();
            loadSourceLyrics();
        } else {
            LyricsService.initiliazeLyrics();
            LyricsService.reanchor(root.syncedPositionSec);
            if (LyricsService.trackKey !== root.videoId
                    || (!LyricsService.hasSyncedLines && !LyricsService.externalHasLines && !LyricsService.externalPlain)) {
                loadYouTube();
            }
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
        readonly property real rate: root.syncedPlaybackRate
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
                active: root.showSynced && !root.isSourceTrack && !root.cleanStyle && !root.headless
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
                readonly property var cleanLines: root.headless || !root.cleanStyle ? [] : root.isSourceTrack ? root.sourceSyncedLines : LyricsService.syncedLines
                readonly property int cleanActive: root.isSourceTrack ? root.sourceCurrentIndex : LyricsService.currentIndex

                Timer {
                    interval: 120
                    repeat: true
                    running: parent.visible && !root.isSourceTrack && MusicPlayer.isPlaying && MusicPlayer.windowVisible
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
                    function scrollToActive(): void {
                        if (activeLine < 0 || activeLine >= count) return;
                        cleanLyricsScroll.stop();
                        positionViewAtIndex(activeLine, ListView.Center);
                    }
                    Timer {
                        id: cleanRepositionTimer
                        interval: 16
                        onTriggered: cleanLyricsView.scrollToActive()
                    }
                    TouchpadScrollHandler {
                        id: cleanLyricsScroll
                        flickable: cleanLyricsView
                        forceEnabled: true
                        bounce: MusicStyle.scrollBounce
                    }
                    onActiveLineChanged: {
                        scrollToActive();
                        cleanRepositionTimer.restart();
                    }
                    onCountChanged: {
                        if (count > 0 && activeLine >= 0) cleanRepositionTimer.restart();
                    }
                    onVisibleChanged: {
                        if (visible && count > 0 && activeLine >= 0) cleanRepositionTimer.restart();
                    }
                    Component.onCompleted: cleanRepositionTimer.restart()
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
                        readonly property bool hasTranslation: translated.length > 0
                        readonly property real topPad: isCurrent ? 4 : 2
                        readonly property real origH: Math.ceil(Math.max(cleanLyricText.implicitHeight, cleanLyricText.paintedHeight))
                        readonly property real transGap: hasTranslation ? (isCurrent ? 10 : 6) : 0
                        readonly property real transH: hasTranslation ? Math.ceil(Math.max(cleanTr.implicitHeight, cleanTr.paintedHeight)) : 0
                        readonly property real bottomPad: isCurrent ? (hasTranslation ? 14 : 8) : (hasTranslation ? 6 : 2)
                        readonly property real textMaxW: Math.max(80, Math.min(width - 24, 480))
                        readonly property real textOffsetX: Math.round((width - textMaxW) * 0.5)
                        width: cleanLyricsView.width
                        height: topPad + origH + transGap + transH + bottomPad
                        onHeightChanged: if (isCurrent) cleanRepositionTimer.restart()

                        MusicText {
                            id: cleanLyricText
                            x: cleanRow.textOffsetX
                            y: cleanRow.topPad
                            width: cleanRow.textMaxW
                            text: String(cleanRow.modelData?.text ?? "")
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            horizontalAlignment: Text.AlignHCenter
                            axes: cleanRow.isCurrent ? MusicStyle.axesHero : null
                            font.pixelSize: cleanRow.isCurrent ? MusicStyle.npCleanLyricActiveSize : MusicStyle.npCleanLyricSize
                            font.weight: cleanRow.isCurrent ? Font.ExtraBold : MusicStyle.textTitleRowWeight
                            font.letterSpacing: cleanRow.isCurrent ? -0.6 : 0
                            lineHeightMode: Text.FixedHeight
                            lineHeight: cleanRow.isCurrent
                                ? Math.max(MusicStyle.npCleanLyricActiveLine, Math.ceil(MusicStyle.npCleanLyricActiveSize * 1.24))
                                : Math.max(MusicStyle.npCleanLyricLine, Math.ceil(MusicStyle.npCleanLyricSize * 1.28))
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
                            x: cleanRow.textOffsetX
                            y: cleanRow.topPad + cleanRow.origH + cleanRow.transGap
                            width: cleanRow.textMaxW
                            visible: cleanRow.hasTranslation
                            text: cleanRow.translated
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            horizontalAlignment: Text.AlignHCenter
                            lineHeightMode: Text.ProportionalHeight
                            lineHeight: 1.22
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
                                const targetSec = Math.max(0, Number(cleanRow.modelData?.time ?? 0));
                                if (root.isSourceTrack) {
                                    MusicPlayer.seek(Math.max(0, targetSec - root.lyricsOffsetSec) * 1000);
                                } else {
                                    LyricsService.reanchor(targetSec);
                                    MusicPlayer.seek(Math.max(0, targetSec - root.lyricsOffsetSec) * 1000);
                                }
                                cleanRepositionTimer.restart();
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

            // Synced LRC view for local / server tracks (no external LyricsService leaks).
            ListView {
                id: sourceLyricsView
                anchors.fill: parent
                visible: root.showSynced && root.isSourceTrack && !root.cleanStyle
                clip: true
                spacing: MusicStyle.gap
                boundsBehavior: MusicStyle.scrollBounce ? Flickable.DragOverBounds : Flickable.StopAtBounds
                model: root.isSourceTrack && !root.headless ? root.sourceSyncedLines : []
                readonly property int activeLine: root.sourceCurrentIndex
                function scrollToActive(): void {
                    if (activeLine < 0 || activeLine >= count) return;
                    sourceLyricsScroll.stop();
                    positionViewAtIndex(activeLine, ListView.Center);
                }
                Timer {
                    id: sourceRepositionTimer
                    interval: 16
                    onTriggered: sourceLyricsView.scrollToActive()
                }
                TouchpadScrollHandler {
                    id: sourceLyricsScroll
                    flickable: sourceLyricsView
                    forceEnabled: true
                    bounce: MusicStyle.scrollBounce
                }
                onActiveLineChanged: {
                    scrollToActive();
                    sourceRepositionTimer.restart();
                }
                onCountChanged: {
                    if (count > 0 && activeLine >= 0) sourceRepositionTimer.restart();
                }
                onVisibleChanged: {
                    if (visible && count > 0 && activeLine >= 0) sourceRepositionTimer.restart();
                }
                Component.onCompleted: sourceRepositionTimer.restart()
                header: Item { width: 1; height: sourceLyricsView.height * 0.3 }
                footer: Item { width: 1; height: sourceLyricsView.height * 0.3 }
                delegate: Item {
                    id: lyricRow
                    required property var modelData
                    required property int index
                    readonly property bool isCurrent: index === root.sourceCurrentIndex
                    readonly property int dist: Math.abs(index - root.sourceCurrentIndex)
                    readonly property string translated: root.translations?.[String(modelData?.text ?? "").trim()] ?? ""
                    readonly property bool hasTranslation: translated.length > 0
                    readonly property real topPad: Math.round(MusicStyle.gapSmall * 0.5)
                    readonly property real origH: Math.ceil(Math.max(lyricText.implicitHeight, lyricText.paintedHeight))
                    readonly property real transGap: hasTranslation ? (isCurrent ? 10 : 6) : 0
                    readonly property real transH: hasTranslation ? Math.ceil(Math.max(lyricTr.implicitHeight, lyricTr.paintedHeight)) : 0
                    readonly property real bottomPad: isCurrent ? (hasTranslation ? 14 : 8) : Math.round(MusicStyle.gapSmall * 0.5) + (hasTranslation ? 6 : 0)
                    readonly property real textMaxW: Math.max(80, Math.min(width - 28, 520))
                    readonly property real textOffsetX: Math.round((width - textMaxW) * 0.5)
                    width: sourceLyricsView.width
                    height: topPad + origH + transGap + transH + bottomPad
                    onHeightChanged: if (isCurrent) sourceRepositionTimer.restart()
                    MusicText {
                        id: lyricText
                        x: lyricRow.textOffsetX
                        width: lyricRow.textMaxW
                        y: lyricRow.topPad
                        text: lyricRow.modelData.text
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignHCenter
                        lineHeightMode: Text.ProportionalHeight
                        lineHeight: lyricRow.isCurrent ? 1.22 : 1.25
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
                        x: lyricRow.textOffsetX
                        y: lyricRow.topPad + lyricRow.origH + lyricRow.transGap
                        width: lyricRow.textMaxW
                        visible: lyricRow.hasTranslation
                        text: lyricRow.translated
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignHCenter
                        lineHeightMode: Text.ProportionalHeight
                        lineHeight: 1.22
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
                        onClicked: {
                            MusicPlayer.seek(Math.max(0, lyricRow.modelData.time - root.lyricsOffsetSec) * 1000);
                            sourceRepositionTimer.restart();
                        }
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
                    text: root.headless ? "" : root.isSourceTrack ? root.sourcePlain : LyricsService.plainLyrics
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

        // Source / footer: Clean style shows the prototype hint on the left and keeps
        // the source picker compact on the right; classic/cover keep the full pill on the left.
        RowLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.gapSmall
            MusicText {
                visible: root.cleanStyle && root.showSynced && root.width >= 440
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                text: Translation.tr("Tap a line to jump to it.")
                color: MusicStyle.colSubtext
                font.pixelSize: MusicStyle.textCaptionSize
                lineHeightMode: Text.FixedHeight
                lineHeight: MusicStyle.textCaptionLineHeight
                elide: Text.ElideRight
            }
            MusicButton {
                id: sourceButton
                visible: !root.isSourceTrack
                Layout.maximumWidth: root.cleanStyle ? 132 : 220
                kind: root.cleanStyle ? "text-neutral" : "tonal"
                size: root.cleanStyle ? MusicStyle.iconButtonTiny : MusicStyle.buttonHeightSmall
                symbol: root.chosen.icon
                label: MusicStore.lyricsProvider === "auto"
                    ? (root.sourceName ? (root.cleanStyle ? root.sourceName : Translation.tr("Auto · %1").arg(root.sourceName)) : Translation.tr("Automatic"))
                    : root.chosen.label
                tooltip: Translation.tr("Lyrics source")
                onClicked: root.openSources(sourceButton)
            }
            MusicButton {
                id: sourceLyricsButton
                visible: root.isSourceTrack
                Layout.maximumWidth: root.cleanStyle ? 132 : 220
                kind: root.cleanStyle ? "text-neutral" : "tonal"
                size: root.cleanStyle ? MusicStyle.iconButtonTiny : MusicStyle.buttonHeightSmall
                symbol: root.sourceCustom ? "edit_note" : (root.isLocalTrack ? "folder" : "dns")
                label: root.sourceCustom ? Translation.tr("Yours · %1").arg((root.sourceFormat || "text").toUpperCase())
                    : root.isLocalTrack ? (root.cleanStyle ? Translation.tr("Local") : Translation.tr("Local · .ttml / .lrc / tags"))
                    : root.playingServerName ? (root.cleanStyle ? root.playingServerName : Translation.tr("Server · %1").arg(root.playingServerName))
                    : Translation.tr("Server lyrics")
                tooltip: Translation.tr("Add, replace or reload lyrics")
                onClicked: root.openCustomMenu(sourceLyricsButton)
            }
            MusicBadge {
                visible: !root.cleanStyle && !root.isSourceTrack && root.showSynced && LyricsService.hasWordTiming
                text: Translation.tr("Word sync")
            }
            // Per-track Lyrics Sync Offset pill (-0.1s / Reset / +0.1s; Shift or right-click: +/-0.5s)
            Rectangle {
                visible: root.showSynced && root.videoId.length > 0
                implicitHeight: root.cleanStyle ? MusicStyle.iconButtonTiny : MusicStyle.buttonHeightSmall
                implicitWidth: syncRow.implicitWidth + 8
                radius: height / 2
                color: Math.abs(root.lyricsOffsetSec) >= 0.05
                    ? MusicStyle.sc(root.scheme, "colPrimaryContainer")
                    : MusicStyle.sc(root.scheme, "colLayer2")

                RowLayout {
                    id: syncRow
                    anchors.centerIn: parent
                    spacing: 2

                    MusicIconButton {
                        scheme: root.scheme
                        kind: "text-neutral"
                        size: root.cleanStyle ? 22 : 24
                        iconPx: 14
                        symbol: "remove"
                        label: Translation.tr("Retrasar letra (-0.1s · clic der. -0.5s)")
                        onClicked: MusicMix.nudgeLyricsOffset(root.videoId, -0.1)
                        TapHandler {
                            acceptedButtons: Qt.RightButton
                            onTapped: MusicMix.nudgeLyricsOffset(root.videoId, -0.5)
                        }
                    }
                    AbstractButton {
                        id: syncResetBtn
                        implicitHeight: root.cleanStyle ? 22 : 24
                        implicitWidth: syncLbl.implicitWidth + 8
                        hoverEnabled: true
                        onClicked: MusicMix.setLyricsOffset(root.videoId, 0.0)
                        HoverHandler { cursorShape: Qt.PointingHandCursor }
                        background: Rectangle {
                            radius: height / 2
                            color: syncResetBtn.hovered
                                ? Qt.rgba(MusicStyle.sc(root.scheme, "colOnSurface").r, MusicStyle.sc(root.scheme, "colOnSurface").g, MusicStyle.sc(root.scheme, "colOnSurface").b, 0.10)
                                : "transparent"
                        }
                        contentItem: MusicText {
                            id: syncLbl
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: Math.abs(root.lyricsOffsetSec) < 0.05
                                ? Translation.tr("Sync")
                                : ((root.lyricsOffsetSec > 0 ? "+" : "") + root.lyricsOffsetSec.toFixed(1) + "s")
                            color: Math.abs(root.lyricsOffsetSec) >= 0.05
                                ? MusicStyle.sc(root.scheme, "colOnPrimaryContainer")
                                : MusicStyle.sc(root.scheme, "colSubtext")
                            font.pixelSize: 11
                            font.weight: Font.DemiBold
                        }
                    }
                    MusicIconButton {
                        scheme: root.scheme
                        kind: "text-neutral"
                        size: root.cleanStyle ? 22 : 24
                        iconPx: 14
                        symbol: "add"
                        label: Translation.tr("Adelantar letra (+0.1s · clic der. +0.5s)")
                        onClicked: MusicMix.nudgeLyricsOffset(root.videoId, 0.1)
                        TapHandler {
                            acceptedButtons: Qt.RightButton
                            onTapped: MusicMix.nudgeLyricsOffset(root.videoId, 0.5)
                        }
                    }
                }
            }
            Item { Layout.fillWidth: true; visible: !(root.cleanStyle && root.showSynced && root.width >= 440) }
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
}
