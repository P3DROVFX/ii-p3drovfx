pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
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
    readonly property var cur: MusicPlayer.current
    readonly property string videoId: cur?.videoId || ""
    property int serial: 0

    readonly property bool showSynced: LyricsService.hasSyncedLines
    readonly property bool showPlain: !showSynced && LyricsService.hasPlainLyrics
    readonly property bool instrumental: !showSynced && !showPlain && LyricsService.instrumental
    readonly property bool searching: !showSynced && !showPlain && !instrumental && LyricsService.searching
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

    // --- Feed the service from the player ------------------------------------------
    Binding { target: LyricsService; property: "trackKey"; value: root.videoId; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "title"; value: root.cur?.title || ""; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "artist"; value: root.cur?.artistsText || ""; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "album"; value: root.cur?.album || ""; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "length"; value: MusicPlayer.durationMs / 1000; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "position"; value: MusicPlayer.positionMs / 1000; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "playing"; value: MusicPlayer.isPlaying; restoreMode: Binding.RestoreNone }
    Binding { target: LyricsService; property: "provider"; value: MusicStore.lyricsProvider; restoreMode: Binding.RestoreNone }
    Connections {
        target: LyricsService
        function onSeekRequested(seconds) { MusicPlayer.seek(seconds * 1000); }
    }

    // YouTube Music's lyrics come from the app's backend.
    function loadYouTube(): void {
        const id = ++root.serial;
        LyricsService.externalLines = [];
        LyricsService.externalPlain = "";
        if (!root.videoId) {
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
    onVideoIdChanged: loadYouTube()
    Component.onCompleted: {
        LyricsService.initiliazeLyrics();
        if (LyricsService.trackKey !== root.videoId || (!LyricsService.externalHasLines && !LyricsService.externalPlain))
            loadYouTube();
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
                active: root.showSynced
                sourceComponent: MediaModeLyrics {
                    player: playerClock
                    translations: null
                    largeFontSize: root.width < MusicStyle.npPanelMinWidth + 80 ? MusicStyle.npLyricsFontNarrow : MusicStyle.npLyricsFont
                    activeColor: MusicStyle.colPrimary
                    textColor: MusicStyle.colOnSurface
                    dimTextColor: MusicStyle.colSubtext
                    backgroundVoiceColor: MusicStyle.colTertiary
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
                    text: LyricsService.plainLyrics
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignHCenter
                    color: MusicStyle.colOnSurface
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
                text: root.instrumental ? "" : MusicStore.lyricsProvider === "auto"
                    ? Translation.tr("No source had lyrics for it")
                    : Translation.tr("%1 had nothing. Try another source").arg(root.chosen.label)
                actionLabel: Translation.tr("Search again")
                onAction: {
                    LyricsService.retrySearch();
                    root.loadYouTube();
                }
            }
        }

        // Source: what is showing, and the switch to another provider.
        RowLayout {
            Layout.fillWidth: true
            spacing: MusicStyle.gapSmall
            MusicButton {
                id: sourceButton
                kind: "tonal"
                size: MusicStyle.buttonHeightSmall
                symbol: root.chosen.icon
                label: MusicStore.lyricsProvider === "auto"
                    ? (root.sourceName ? Translation.tr("Auto · %1").arg(root.sourceName) : Translation.tr("Automatic"))
                    : root.chosen.label
                tooltip: Translation.tr("Lyrics source")
                onClicked: root.openSources(sourceButton)
            }
            MusicBadge {
                visible: root.showSynced && LyricsService.hasWordTiming
                text: Translation.tr("Word sync")
            }
            Item { Layout.fillWidth: true }
        }
    }
}
