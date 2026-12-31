pragma Singleton

import qs.modules.common
import qs.modules.common.models
import qs.modules.common.widgets
import qs.modules.common.utils
import qs.services
import qs.modules.common.functions
import Qt5Compat.GraphicalEffects
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris

Singleton {
    id: root

    readonly property bool lyricsEnabled: Config.options.lyricsService.enable
    readonly property bool geniusEnabled: Config.options.lyricsService.enableGenius
    readonly property bool lrclibEnabled: Config.options.lyricsService.enableLrclib
    readonly property bool betterlyricsEnabled: Config.options.lyricsService.enableBetterlyrics ?? true
    readonly property bool ytmusicEnabled: Config.options.lyricsService.enableYtmusic
    readonly property bool lrcmuxEnabled: Config.options.lyricsService.enableLrcmux ?? true
    readonly property bool neteaseEnabled: Config.options.lyricsService.enableNetease ?? true
    readonly property string lyricsProvider: Config.options.lyricsService.lyricsProvider ?? "auto"
    
    property bool isInitialized: false
    readonly property MprisPlayer activePlayer: MprisController.activePlayer
    // The helper's MPRIS metadata intentionally stays standards-compliant, so
    // the local sidecar path travels through LocalMediaService instead. It is
    // used only while that exported player is selected.
    readonly property bool localSessionActive: MprisController.isLocalPlayer(root.activePlayer)
        && LocalMediaService.hasSession
    // Queue entry IDs distinguish duplicate filenames and titles, ensuring a
    // local track change always resets lyric-provider state.
    readonly property string currentTrackId: localSessionActive
        ? String(LocalMediaService.queueSnapshot.currentEntryId ?? "")
            + "||" + String(root.activePlayer?.trackTitle ?? "")
        : (root.activePlayer?.trackTitle ?? "")
    readonly property string localLyricsPath: localSessionActive
        ? LocalMediaService.player.trackLyricsPath : ""
    readonly property bool localLyricsLoading: localSessionActive && LocalLyrics.loading
    readonly property string localLyricsText: localSessionActive ? LocalLyrics.lyricsText : ""
    readonly property bool hasLocalLyricsFile: localLyricsText.trim().length > 0
    readonly property string customLyricsText: CustomLyricsStore.get(root.activePlayer?.trackTitle ?? "",
        root.activePlayer?.trackArtist ?? "")
    readonly property string effectiveOverrideLyrics: customLyricsText.length > 0
        ? customLyricsText : localLyricsText

    readonly property bool effectiveBetterlyricsEnabled: lyricsEnabled && betterlyricsEnabled && isInitialized
        && (root.activePlayer?.trackTitle?.length > 0) && !localLyricsLoading && !hasLocalLyricsFile
    readonly property bool effectiveLrclibEnabled: lyricsEnabled && lrclibEnabled && isInitialized
        && (root.activePlayer?.trackTitle?.length > 0) && !localLyricsLoading && !hasLocalLyricsFile
    // The word-sync sources only matter when BetterLyrics has no word timing, so in
    // "auto" they wait for it, and NetEase waits for lrcmux, instead of every track
    // costing three extra requests.
    readonly property bool wordSyncAllowed: lyricsEnabled && isInitialized
        && (root.activePlayer?.trackTitle?.length > 0) && !localLyricsLoading && !hasLocalLyricsFile
    readonly property bool betterlyricsHasWords: betterlyrics.enabled && betterlyrics.hasWordLines
    readonly property bool effectiveLrcmuxEnabled: wordSyncAllowed && lrcmuxEnabled
        && (root.lyricsProvider === "lrcmux"
            || (root.lyricsProvider === "auto" && betterlyrics.settled && !root.betterlyricsHasWords))
    readonly property bool effectiveNeteaseEnabled: wordSyncAllowed && neteaseEnabled
        && (root.lyricsProvider === "netease"
            || (root.lyricsProvider === "auto" && betterlyrics.settled && !root.betterlyricsHasWords
                && lrcmux.settled && !(lrcmux.enabled && lrcmux.hasSyncedLines)))
    readonly property bool effectiveGeniusEnabled: lyricsEnabled && geniusEnabled && isInitialized
        && !localLyricsLoading && !hasLocalLyricsFile
    readonly property bool effectiveYtmusicEnabled: lyricsEnabled && ytmusicEnabled && isInitialized
        && (root.activePlayer?.trackTitle?.length > 0) && !localLyricsLoading && !hasLocalLyricsFile

    // Active synced provider resolution:
    // Local / custom lyrics take ultimate precedence (via lrclib overrideLines).
    // In "auto" mode, BetterLyrics is queried first (priority); if BetterLyrics has synced lines (cache hit),
    // it wins. If it misses or is unavailable, LRCLib is used.
    readonly property var activeSyncedProvider: {
        if (root.usingLocalLyrics || root.usingCustomLyrics)
            return lrclib;
        if (root.lyricsProvider === "betterlyrics")
            return betterlyrics;
        if (root.lyricsProvider === "lrclib")
            return lrclib;
        if (root.lyricsProvider === "lrcmux")
            return lrcmux;
        if (root.lyricsProvider === "netease")
            return netease;
        if (root.lyricsProvider === "auto") {
            // Word timing first, from whichever source has it. A switched-off
            // provider keeps its last lines (BetterLyrics even loads its disk
            // cache), so only enabled ones count.
            if (root.betterlyricsHasWords)
                return betterlyrics;
            if (lrcmux.enabled && lrcmux.hasSyncedLines)
                return lrcmux;
            if (netease.enabled && netease.hasSyncedLines)
                return netease;
            if (betterlyrics.enabled && betterlyrics.hasSyncedLines)
                return betterlyrics;
            return lrclib;
        }
        return null;
    }

    readonly property var syncedLines: activeSyncedProvider ? activeSyncedProvider.lines : []
    readonly property int currentIndex: activeSyncedProvider ? activeSyncedProvider.currentIndex : -1
    readonly property string statusText: activeSyncedProvider ? activeSyncedProvider.displayText : ""
    readonly property bool hasSyncedLines: syncedLines && syncedLines.length > 0
    readonly property bool usingBetterlyrics: activeSyncedProvider === betterlyrics && betterlyrics.hasSyncedLines
    // Some line carries per-word timing (BetterLyrics, lrcmux or NetEase).
    readonly property bool hasWordTiming: hasSyncedLines && syncedLines.some(line => (line.words?.length ?? 0) > 0)
    // Name of the online source behind the synced lines, for status labels.
    readonly property string syncedSourceName: !hasSyncedLines ? ""
        : activeSyncedProvider === betterlyrics ? "BetterLyrics"
        : activeSyncedProvider === lrcmux ? "lrcmux"
        : activeSyncedProvider === netease ? "NetEase" : "LRCLib"

    // Single source of truth for "where the lyrics think we are": player
    // position corrected by the user's sync offset. Used by the sync itself and
    // by anything that has to reason about gaps between lines.
    // MPRIS players are read through the shell's track clock, never the raw
    // `position`: browsers answer a track change with the previous song's time,
    // which put the lyrics minutes ahead (MprisController.trackClocks).
    readonly property real syncPosition: Math.max(0,
        (root.activePlayer ? MprisController.trackPositionOf(root.activePlayer) : 0)
        + ((Config.options.background.mediaMode.lyricsOffsetMs ?? 0) / 1000))

    // LRCLib flags a track as instrumental. That is a real answer, not a
    // failure, and deserves its own UI state instead of "no lyrics found".
    readonly property bool instrumental: !root.usingLocalLyrics && !root.usingBetterlyrics && lrclib.instrumental && !root.hasSyncedLines
    readonly property bool hasPlainLyrics: root.plainLyrics.trim().length > 0
    readonly property bool hasAnyLyrics: root.hasSyncedLines || root.hasPlainLyrics
    readonly property bool usingCustomLyrics: customLyricsText.length > 0 && lrclib.hasOverride
    readonly property bool usingLocalLyrics: !usingCustomLyrics && hasLocalLyricsFile

    // True while any provider still has a request in flight, plus a grace
    // window after a track change so the UI never flashes "not found" during
    // the fetch debounce.
    property bool searchGraceElapsed: false
    readonly property bool searching: root.isInitialized
        && (root.activePlayer?.trackTitle?.length > 0)
        && !root.usingCustomLyrics && !root.usingLocalLyrics
        && (root.localLyricsLoading || !root.searchGraceElapsed || betterlyrics.loading || lrclib.loading
            || lrcmux.loading || netease.loading || genius.fetching || ytmusic.fetching)

    Binding {
        target: LocalLyrics
        property: "lyricsPath"
        value: root.localLyricsPath
    }

    // Per-provider outcome, for the "nothing found" state to show what was tried.
    readonly property var providerStates: [
        {
            key: "betterlyrics",
            label: "BetterLyrics",
            icon: "subtitles",
            enabled: root.betterlyricsEnabled,
            searching: betterlyrics.loading,
            found: betterlyrics.lines.length > 0 || betterlyrics.plainLyricsText.length > 0
        },
        {
            key: "lrclib",
            label: "LRCLib",
            icon: "timer",
            enabled: root.lrclibEnabled,
            searching: lrclib.loading,
            found: lrclib.lines.length > 0 || lrclib.plainLyricsText.length > 0
        },
        {
            key: "lrcmux",
            label: "lrcmux",
            icon: "lyrics",
            enabled: root.lrcmuxEnabled,
            searching: lrcmux.loading,
            found: lrcmux.lines.length > 0
        },
        {
            key: "netease",
            label: "NetEase",
            icon: "cloud",
            enabled: root.neteaseEnabled,
            searching: netease.loading,
            found: netease.lines.length > 0
        },
        {
            key: "ytmusic",
            label: "YouTube Music",
            icon: "smart_display",
            enabled: root.ytmusicEnabled,
            searching: ytmusic.fetching,
            found: ytmusic.lyricsString.length > 0
        },
        {
            key: "genius",
            label: "Genius",
            icon: "music_note",
            enabled: root.geniusEnabled,
            searching: genius.fetching,
            found: genius.lyricsString.length > 0
        }
    ]

    Timer {
        id: searchGraceTimer
        interval: 1600
        onTriggered: root.searchGraceElapsed = true
    }

    function beginSearchGrace() {
        root.searchGraceElapsed = false;
        searchGraceTimer.restart();
    }

    // Hand-written LRC for the current track, applied on top of any fetch.
    function saveCustomLyrics(lrcText) {
        if (!root.activePlayer)
            return;
        CustomLyricsStore.set(root.activePlayer.trackTitle ?? "",
            root.activePlayer.trackArtist ?? "", lrcText);
    }

    function clearCustomLyrics() {
        if (!root.activePlayer)
            return;
        CustomLyricsStore.remove(root.activePlayer.trackTitle ?? "",
            root.activePlayer.trackArtist ?? "");
    }

    function retrySearch() {
        root.beginSearchGrace();
        betterlyrics.retryFetch();
        lrclib.retryFetch();
        lrcmux.retryFetch();
        netease.retryFetch();
        root.initiliazeLyrics(true);
    }

    readonly property alias geniusHasLyrics: genius.hasString

    // Resolved plain lyrics based on active provider setting:
    // "auto"   → lrclib plain → ytmusic → genius (first non-empty wins)
    // "lrclib" → lrclib plain only
    // "ytmusic"→ ytmusic only
    // "genius" → genius only
    readonly property string plainLyrics: {
        // A local TXT is intentionally shown before online providers. An LRC
        // is represented by lrclib.overrideLines and therefore bypasses this
        // branch through `hasSyncedLines`.
        if (root.usingLocalLyrics && !lrclib.hasOverride) {
            const raw = root.localLyricsText.trim();
            if (raw.indexOf("<tt") !== -1 || raw.indexOf("<p") !== -1) {
                return raw.replace(/<br\s*\/?>/gi, "\n")
                          .replace(/<[^>]+>/g, "")
                          .replace(/&quot;/g, '"')
                          .replace(/&apos;/g, "'")
                          .replace(/&lt;/g, "<")
                          .replace(/&gt;/g, ">")
                          .replace(/&amp;/g, "&")
                          .replace(/\n\s*\n+/g, "\n")
                          .trim();
            }
            return raw;
        }
        const provider = root.lyricsProvider;
        if (provider === "betterlyrics") return betterlyrics.plainLyricsText;
        if (provider === "lrclib") return lrclib.plainLyricsText;
        if (provider === "lrcmux") return lrcmux.plainLyricsText;
        if (provider === "netease") return netease.plainLyricsText;
        if (provider === "ytmusic") return ytmusic.lyricsString;
        if (provider === "genius")  return genius.lyricsString;
        // auto fallback chain
        if (betterlyrics.plainLyricsText.length > 0) return betterlyrics.plainLyricsText;
        if (lrclib.plainLyricsText.length > 0)  return lrclib.plainLyricsText;
        if (ytmusic.lyricsString.length > 0)     return ytmusic.lyricsString;
        if (genius.lyricsString.length > 0)      return genius.lyricsString;
        return "";
    }

    property int mediaModeOpenCount: 0 // we increase this number when we enable the media mode and decrease it when we close it, we cant use a boolean because it doesnot work on multiple monitor toggle

    // We use this flag to change shell color just once, otherwise it will be called 3-4 times depending on the user's monitor count
    property bool shellColorChanged: false

    // Function to initialize the lyrics service, to prevent unnecessary API calls when no lyrics UI is being use
    // Its being called in LyricsStatic, LyricsScroller and LyricsFlickable files
    function initiliazeLyrics(force = false) {
        if (!root.isInitialized)
            root.beginSearchGrace();
        root.isInitialized = true
        if (root.activePlayer) {
            if (effectiveGeniusEnabled)
                genius.fetchLyrics(root.activePlayer?.trackArtist ?? "", root.activePlayer?.trackTitle ?? "", force)
            if (effectiveYtmusicEnabled)
                ytmusic.fetchLyrics(root.activePlayer?.trackArtist ?? "", root.activePlayer?.trackTitle ?? "", force)
        }
    }

    function filterLyricLines(lyrics) { // for clearing the metadata in genius lyrics
        return lyrics
            .split("\n")
            .filter(line => {
                const trimmed = line.trim()
                return !(trimmed.startsWith("[") && trimmed.endsWith("]"))
            })
            .slice(1)
            .join("\n")
    }

    function getLineDuration(index) {
        const provider = root.activeSyncedProvider;
        if (!provider || !provider.lines || index < 0 || index >= provider.lines.length) 
            return 0;
        
        if (index === provider.lines.length - 1) {
            let total = (provider.duration && provider.duration > 0) ? provider.duration : provider.lines[index].time + 5;
            return Math.max(0, total - provider.lines[index].time);
        }
        
        return provider.lines[index + 1].time - provider.lines[index].time;
    }

    function changeDurationToIndex(index) {
        if (!hasSyncedLines || !root.activePlayer) return;
        root.activePlayer.position = root.syncedLines[index].time
    }
    
    /**
     * Time until the next line starts, for the clock below.
     *
     * Every lyrics view only follows `currentIndex`, so the position is needed at line
     * boundaries, not in between. Polling it every 250 ms sent `positionChanged()` four
     * times a second to every position binding in the shell (all media widgets, every
     * window holding one) and was the largest idle CPU cost while music played, and it
     * still switched lines up to 250 ms late. Capped at a second, so a seek or a rate
     * change the player does not announce is caught as quickly as the media widgets'
     * own clocks catch it.
     */
    readonly property int msToNextLine: {
        const provider = root.activeSyncedProvider;
        if (!provider || !provider.lines)
            return 1000;
        const lines = provider.lines;
        const next = provider.currentIndex + 1;
        if (next >= lines.length)
            return 1000;
        const rawRate = root.activePlayer?.rate ?? 1;
        const rate = rawRate > 0 ? rawRate : 1;
        const ms = (lines[next].time - root.syncPosition) * 1000 / rate;
        if (!isFinite(ms))
            return 1000;
        return Math.max(20, Math.min(1000, Math.ceil(ms) + 10));
    }

    // https://quickshell.org/docs/master/types/Quickshell.Services.Mpris/MprisPlayer/#position
    // A running Timer restarts when its interval changes, so each fresh position (this
    // clock's or any other widget's) re-aims it at the next line.
    Timer {
        running: root.activePlayer?.playbackState == MprisPlaybackState.Playing && root.hasSyncedLines && root.isInitialized
        interval: root.msToNextLine
        repeat: true
        onTriggered: root.activePlayer.positionChanged()
    }

    Component.onCompleted: firstFetchDelay.restart()
    Timer {
        id: firstFetchDelay
        running: false
        interval: 1000
        onTriggered: {
            if (root.activePlayer) {
                if (effectiveGeniusEnabled)
                    genius.fetchLyrics(root.activePlayer.trackArtist, root.activePlayer.trackTitle)
                if (effectiveYtmusicEnabled)
                    ytmusic.fetchLyrics(root.activePlayer.trackArtist, root.activePlayer.trackTitle)
            }
        }
    }

    BetterLyrics {
        id: betterlyrics
        enabled: effectiveBetterlyricsEnabled
        title: root.activePlayer?.trackTitle ?? ""
        artist: root.activePlayer?.trackArtist ?? ""
        album: root.activePlayer?.trackAlbum ?? ""
        duration: root.activePlayer?.length ?? 0
        position: root.syncPosition
    }

    WordSyncLyrics {
        id: lrcmux
        source: "lrcmux"
        enabled: root.effectiveLrcmuxEnabled
        title: betterlyrics.queryTitle
        artist: betterlyrics.queryArtist
        duration: root.activePlayer?.length ?? 0
        position: root.syncPosition
    }

    WordSyncLyrics {
        id: netease
        source: "netease"
        enabled: root.effectiveNeteaseEnabled
        title: betterlyrics.queryTitle
        artist: betterlyrics.queryArtist
        duration: root.activePlayer?.length ?? 0
        position: root.syncPosition
    }

    LrclibLyrics {
        id: lrclib
        enabled: effectiveLrclibEnabled
        title: root.activePlayer?.trackTitle ?? ""
        artist: root.activePlayer?.trackArtist ?? ""
        duration: root.activePlayer?.length ?? 0
        position: root.syncPosition
        overrideLyrics: root.effectiveOverrideLyrics
    }

    GeniusLyrics {
        id: genius
        readonly property string trackTitle: root.activePlayer?.trackTitle ?? ""
        onTrackTitleChanged: {
            if (root.activePlayer) {
                if (!effectiveGeniusEnabled) return;
                genius.hasString = false
                genius.fetchLyrics(root.activePlayer.trackArtist, root.activePlayer.trackTitle)
            }
        }
        property string lyricsString: ""
        property bool hasString: false
        onLyricsUpdated: (lyrics) => {
            if (!effectiveGeniusEnabled) return
            genius.hasString = true
            genius.lyricsString = filterLyricLines(lyrics)
        }
    }

    onIsInitializedChanged: {
        if (isInitialized && root.activePlayer) {
            if (effectiveGeniusEnabled)
                genius.fetchLyrics(root.activePlayer?.trackArtist ?? "", root.activePlayer?.trackTitle ?? "")
            if (effectiveYtmusicEnabled)
                ytmusic.fetchLyrics(root.activePlayer?.trackArtist ?? "", root.activePlayer?.trackTitle ?? "")
        }
    }

    YTMusicLyrics {
        id: ytmusic
        readonly property string trackTitle: root.activePlayer?.trackTitle ?? ""
        onTrackTitleChanged: {
            if (root.activePlayer) {
                if (!effectiveYtmusicEnabled) return;
                ytmusic.lyricsString = ""
                ytmusic.fetchLyrics(root.activePlayer?.trackArtist ?? "", root.activePlayer?.trackTitle ?? "")
            }
        }
        property string lyricsString: ""
        onLyricsUpdated: (lyrics) => {
            if (!effectiveYtmusicEnabled) return
            ytmusic.lyricsString = lyrics
        }
    }
    
    onEffectiveGeniusEnabledChanged: {
        if (!effectiveGeniusEnabled) {
            genius.resetState();
        } else if (root.activePlayer) {
            genius.fetchLyrics(root.activePlayer?.trackArtist ?? "", root.activePlayer?.trackTitle ?? "");
        }
    }
    onEffectiveYtmusicEnabledChanged: {
        if (!effectiveYtmusicEnabled) {
            ytmusic.resetState();
        } else if (root.activePlayer) {
            ytmusic.fetchLyrics(root.activePlayer?.trackArtist ?? "", root.activePlayer?.trackTitle ?? "");
        }
    }

    onCurrentTrackIdChanged: {
        shellColorChanged = false // reseting at each track change
        lastAppliedShellColor = ""
        root.beginSearchGrace();

        if (!currentTrackId) {
            genius.resetState()
            ytmusic.resetState()
            genius.hasString = false
            genius.lyricsString = ""
            ytmusic.lyricsString = ""
            return;
        }

        if (effectiveGeniusEnabled)
            genius.fetchLyrics(root.activePlayer?.trackArtist ?? "", root.activePlayer?.trackTitle ?? "")
        if (effectiveYtmusicEnabled)
            ytmusic.fetchLyrics(root.activePlayer?.trackArtist ?? "", root.activePlayer?.trackTitle ?? "")
    }

    property string lastAppliedShellColor: ""

    onMediaModeOpenCountChanged: {
        if (mediaModeOpenCount <= 0) {
            lastAppliedShellColor = "";
            shellColorChanged = false;
        }
    }

    // Called from MediaMode to sync shell theme colors with the album artwork.
    // Pass --colors-only so song changes only recolor the shell palette and do not
    // rebuild DynamicTheme or spam org.kde.KIconLoader.iconChanged (which triggers
    // a KIconTheme::_theme use-after-free in libKF6IconThemes under qt6ct).
    function changeShellColor(color, force = false) {
        if (mediaModeOpenCount <= 0) return;
        const colorStr = String(color ?? "").trim();
        if (!colorStr || (colorStr === lastAppliedShellColor && !force)) return;
        Quickshell.execDetached([`${Directories.wallpaperSwitchScriptPath}`, "--noswitch", "--colors-only", "--color", colorStr]);
        lastAppliedShellColor = colorStr;
        shellColorChanged = true;
    }
}

