pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs.modules.common
import qs.modules.common.utils

/**
 * Lyrics for standalone apps (the Music app). Same providers and the same surface
 * the shell's LyricsService gives MediaModeLyrics, but fed by the app (track fields,
 * clock, seek) instead of MPRIS. The app sets the inputs; nothing here talks to a player.
 */
Singleton {
    id: root

    // --- Inputs, set by the app -------------------------------------------------
    property string trackKey: ""     // changes on every track (a video id)
    property string title: ""
    property string artist: ""
    property string album: ""
    property real length: 0          // seconds
    property real position: 0        // seconds, as last reported by the player
    property bool playing: false
    property real rate: 1
    // "auto" | "betterlyrics" | "lrcmux" | "netease" | "lrclib" | "ytmusic" | "genius"
    property string provider: "auto"
    // Lyrics the app fetches itself (YouTube Music from its own backend).
    // externalLines: [{ time, endTime, text }] in seconds.
    property var externalLines: []
    property string externalPlain: ""
    property bool externalLoading: false
    readonly property string externalName: "YouTube Music"

    signal seekRequested(real seconds)

    // --- The shell's surface ---------------------------------------------------
    property bool isInitialized: false
    readonly property var activePlayer: null
    readonly property bool hasTrack: root.title.length > 0
    readonly property bool usingCustomLyrics: false
    readonly property bool usingLocalLyrics: false
    readonly property bool localLyricsLoading: false
    readonly property string lyricsProvider: root.provider

    readonly property bool providersOn: root.isInitialized && root.hasTrack
    readonly property bool betterlyricsHasWords: betterlyrics.enabled && betterlyrics.hasWordLines
    readonly property bool externalHasLines: (root.externalLines || []).length > 0

    // Same order as the shell: word timing first, from whichever source has it,
    // then line-synced BetterLyrics, LRCLib, and YouTube Music last.
    readonly property var activeSyncedProvider: {
        switch (root.provider) {
        case "betterlyrics": return betterlyrics;
        case "lrclib": return lrclib;
        case "lrcmux": return lrcmux;
        case "netease": return netease;
        case "ytmusic": return external;
        case "genius": return null;
        }
        if (root.betterlyricsHasWords) return betterlyrics;
        if (lrcmux.enabled && lrcmux.hasSyncedLines) return lrcmux;
        if (netease.enabled && netease.hasSyncedLines) return netease;
        if (betterlyrics.enabled && betterlyrics.hasSyncedLines) return betterlyrics;
        if (lrclib.lines.length > 0) return lrclib;
        if (root.externalHasLines) return external;
        return lrclib;
    }

    readonly property var syncedLines: activeSyncedProvider ? activeSyncedProvider.lines : []
    readonly property int currentIndex: activeSyncedProvider ? activeSyncedProvider.currentIndex : -1
    readonly property bool hasSyncedLines: (syncedLines?.length ?? 0) > 0
    readonly property bool hasWordTiming: hasSyncedLines && syncedLines.some(line => (line.words?.length ?? 0) > 0)
    readonly property string syncedSourceName: !hasSyncedLines ? ""
        : activeSyncedProvider === betterlyrics ? "BetterLyrics"
        : activeSyncedProvider === lrcmux ? "lrcmux"
        : activeSyncedProvider === netease ? "NetEase"
        : activeSyncedProvider === external ? root.externalName : "LRCLib"

    readonly property string plainLyrics: {
        switch (root.provider) {
        case "betterlyrics": return betterlyrics.plainLyricsText;
        case "lrclib": return lrclib.plainLyricsText;
        case "lrcmux": return lrcmux.plainLyricsText;
        case "netease": return netease.plainLyricsText;
        case "ytmusic": return root.externalPlain;
        case "genius": return genius.lyricsString;
        }
        return betterlyrics.plainLyricsText || lrclib.plainLyricsText || root.externalPlain || genius.lyricsString || "";
    }
    readonly property string plainSourceName: {
        if (!root.plainLyrics) return "";
        if (root.provider === "genius" || root.plainLyrics === genius.lyricsString) return "Genius";
        if (root.plainLyrics === root.externalPlain) return root.externalName;
        if (root.plainLyrics === betterlyrics.plainLyricsText) return "BetterLyrics";
        if (root.plainLyrics === lrclib.plainLyricsText) return "LRCLib";
        return root.provider === "lrcmux" ? "lrcmux" : root.provider === "netease" ? "NetEase" : "";
    }
    readonly property bool hasPlainLyrics: root.plainLyrics.trim().length > 0
    readonly property bool hasAnyLyrics: root.hasSyncedLines || root.hasPlainLyrics
    readonly property bool instrumental: lrclib.instrumental && !root.hasSyncedLines && !root.hasPlainLyrics

    // A grace window after each track change, so the view never flashes
    // "not found" during the providers' fetch debounce.
    property bool searchGraceElapsed: false
    readonly property bool searching: root.providersOn
        && (!root.searchGraceElapsed || betterlyrics.loading || lrclib.loading || lrcmux.loading
            || netease.loading || genius.fetching || root.externalLoading)

    readonly property var providerStates: [
        { key: "betterlyrics", label: "BetterLyrics", icon: "subtitles", searching: betterlyrics.loading,
            found: betterlyrics.lines.length > 0 || betterlyrics.plainLyricsText.length > 0, words: root.betterlyricsHasWords },
        { key: "lrcmux", label: "lrcmux", icon: "lyrics", searching: lrcmux.loading,
            found: lrcmux.lines.length > 0, words: lrcmux.lines.length > 0 },
        { key: "netease", label: "NetEase", icon: "cloud", searching: netease.loading,
            found: netease.lines.length > 0, words: netease.lines.length > 0 },
        { key: "lrclib", label: "LRCLib", icon: "timer", searching: lrclib.loading,
            found: lrclib.lines.length > 0 || lrclib.plainLyricsText.length > 0, words: false },
        { key: "ytmusic", label: root.externalName, icon: "smart_display", searching: root.externalLoading,
            found: root.externalHasLines || root.externalPlain.length > 0, words: false },
        { key: "genius", label: "Genius", icon: "music_note", searching: genius.fetching,
            found: genius.lyricsString.length > 0, words: false }
    ]

    // --- Clock -----------------------------------------------------------------
    // The app reports the position a few times a second; between reports the clock
    // runs on, so lines (and words) change on time. A report that lands within a
    // quarter second of the running clock is jitter and does not pull it back.
    property real anchorSeconds: 0
    property double anchorAt: 0
    property double now: 0
    readonly property real clockSeconds: root.anchorSeconds
        + (root.playing ? Math.max(0, root.now - root.anchorAt) / 1000 * root.rate : 0)
    readonly property real syncPosition: Math.max(0, root.clockSeconds)

    function tick(): void {
        root.now = Date.now();
    }
    function reanchor(seconds: real): void {
        root.now = Date.now();
        root.anchorAt = root.now;
        root.anchorSeconds = seconds;
    }
    onPositionChanged: {
        root.tick();
        if (!root.playing || Math.abs(root.position - root.clockSeconds) > 0.25)
            root.reanchor(root.position);
    }
    onPlayingChanged: root.reanchor(root.playing ? root.position : root.clockSeconds)

    // Wake at the next line boundary (capped at a second), like the shell's clock.
    readonly property int msToNextLine: {
        const p = root.activeSyncedProvider;
        const lines = p?.lines;
        if (!lines) return 1000;
        const next = p.currentIndex + 1;
        if (next >= lines.length) return 1000;
        const ms = (lines[next].time - root.syncPosition) * 1000 / Math.max(0.25, root.rate);
        return isFinite(ms) ? Math.max(20, Math.min(1000, Math.ceil(ms) + 10)) : 1000;
    }
    Timer {
        running: root.playing && root.hasSyncedLines && root.isInitialized
        interval: root.msToNextLine
        repeat: true
        onTriggered: root.tick()
    }

    // --- Actions ---------------------------------------------------------------
    function initiliazeLyrics(): void {
        if (!root.isInitialized) root.beginSearchGrace();
        root.isInitialized = true;
    }
    function changeDurationToIndex(index: int): void {
        if (!root.hasSyncedLines || index < 0 || index >= root.syncedLines.length) return;
        const t = root.syncedLines[index].time;
        root.reanchor(t);
        root.seekRequested(t);
    }
    function retrySearch(): void {
        root.beginSearchGrace();
        betterlyrics.retryFetch();
        lrclib.retryFetch();
        lrcmux.retryFetch();
        netease.retryFetch();
        root.geniusKey = "";
        root.maybeGenius();
    }
    function beginSearchGrace(): void {
        root.searchGraceElapsed = false;
        graceTimer.restart();
    }
    Timer {
        id: graceTimer
        interval: 1600
        onTriggered: root.searchGraceElapsed = true
    }
    onTrackKeyChanged: {
        genius.lyricsString = "";
        root.geniusKey = "";
        // The player reports the new track's position with (or before) its key.
        root.reanchor(root.position);
        root.beginSearchGrace();
    }

    // --- Providers -------------------------------------------------------------
    BetterLyrics {
        id: betterlyrics
        enabled: root.providersOn
        title: root.title
        artist: root.artist
        album: root.album
        duration: root.length
        position: root.syncPosition
    }
    WordSyncLyrics {
        id: lrcmux
        source: "lrcmux"
        enabled: root.providersOn && (root.provider === "lrcmux"
            || (root.provider === "auto" && betterlyrics.settled && !root.betterlyricsHasWords))
        title: betterlyrics.queryTitle
        artist: betterlyrics.queryArtist
        duration: root.length
        position: root.syncPosition
    }
    WordSyncLyrics {
        id: netease
        source: "netease"
        enabled: root.providersOn && (root.provider === "netease"
            || (root.provider === "auto" && betterlyrics.settled && !root.betterlyricsHasWords
                && lrcmux.settled && !(lrcmux.enabled && lrcmux.hasSyncedLines)))
        title: betterlyrics.queryTitle
        artist: betterlyrics.queryArtist
        duration: root.length
        position: root.syncPosition
    }
    LrclibLyrics {
        id: lrclib
        enabled: root.providersOn
        title: root.title
        artist: root.artist
        duration: root.length
        position: root.syncPosition
    }
    // YouTube Music, from the app's own backend, as a provider-shaped object.
    QtObject {
        id: external
        readonly property var lines: root.externalLines || []
        readonly property real duration: root.length
        readonly property int currentIndex: {
            const ls = external.lines;
            const pos = root.syncPosition;
            let lo = 0, hi = ls.length - 1, idx = -1;
            while (lo <= hi) {
                const mid = (lo + hi) >> 1;
                if (ls[mid].time <= pos) { idx = mid; lo = mid + 1; }
                else hi = mid - 1;
            }
            return idx;
        }
    }

    // Genius is plain text and costs a node process: asked when chosen, or in
    // "auto" once every other source has answered with nothing.
    property string geniusKey: ""
    readonly property bool geniusWanted: root.providersOn && (root.provider === "genius"
        || (root.provider === "auto" && root.searchGraceElapsed && !root.hasSyncedLines
            && !betterlyrics.loading && !lrclib.loading && !lrcmux.loading && !netease.loading
            && !root.externalLoading && !betterlyrics.plainLyricsText && !lrclib.plainLyricsText
            && !root.externalPlain))
    onGeniusWantedChanged: root.maybeGenius()
    function maybeGenius(): void {
        if (!root.geniusWanted) return;
        const key = root.trackKey + "::" + root.title;
        if (key === root.geniusKey) return;
        root.geniusKey = key;
        genius.fetchLyrics(root.artist, root.title);
    }
    GeniusLyrics {
        id: genius
        property string lyricsString: ""
        onLyricsUpdated: lyrics => {
            // First line is the page title; bracketed lines are section tags.
            genius.lyricsString = String(lyrics || "").split("\n")
                .filter(line => !(line.trim().startsWith("[") && line.trim().endsWith("]")))
                .slice(1).join("\n").trim();
        }
    }
}
