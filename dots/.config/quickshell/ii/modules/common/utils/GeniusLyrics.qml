pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.functions


Item {
    id: root
    visible: false

    signal lyricsUpdated(string lyrics)

    // Lets the UI tell "still searching" apart from "found nothing".
    readonly property alias fetching: fetchLyricsProcess.running

    readonly property var geniusApiKey: KeyringStorage.keyringData?.apiKeys?.genius

    property int notFoundCooldownMs: 60000
    property string _inFlightKey: ""
    property string _completedKey: ""
    property string _notFoundKey: ""
    property double _notFoundUntilMs: 0
    property int _requestSeq: 0

    function resetState() {
        _requestSeq += 1
        _inFlightKey = ""
        _completedKey = ""
        _notFoundKey = ""
        _notFoundUntilMs = 0
        fetchLyricsProcess.running = false
    }

    function fetchLyrics(artist, title, force = false) {
        if (!title && !artist) return;
        const apiKey = String(root.geniusApiKey ?? "").trim()
        if (!apiKey) return;
        const queryArtist = artist ?? ""
        const queryTitle = title ?? ""
        const key = queryArtist + "::" + queryTitle
        const now = Date.now()
        const inNotFoundCooldown = key === _notFoundKey && now < _notFoundUntilMs
        if (!force && ((fetchLyricsProcess.running && key === _inFlightKey) || key === _completedKey || inNotFoundCooldown))
            return;
        _requestSeq += 1
        fetchLyricsProcess.running = false
        _inFlightKey = key
        if (force || key !== _completedKey)
            _completedKey = ""
        if (force || key !== _notFoundKey || now >= _notFoundUntilMs) {
            _notFoundKey = ""
            _notFoundUntilMs = 0
        }
        console.log("[Genius Lyrics] Fetching lyrics for", queryArtist, "-", queryTitle)
        fetchLyricsProcess.requestSeq = _requestSeq
        fetchLyricsProcess.requestKey = key
        fetchLyricsProcess.command = ["node", Directories.geniusLyricsScriptPath, apiKey, queryArtist, queryTitle]
        fetchLyricsProcess.running = true
    }

    Process {
        id: fetchLyricsProcess
        property int requestSeq: 0
        property string requestKey: ""
        running: false
        command: []
        stdout: StdioCollector {
            onStreamFinished: {
                if (fetchLyricsProcess.requestSeq !== root._requestSeq)
                    return;
                const trimmed = this.text.trim()
                if (trimmed.length > 0 && trimmed !== "Song not found.") {
                    root._completedKey = fetchLyricsProcess.requestKey
                    root._notFoundKey = ""
                    root._notFoundUntilMs = 0
                    lyricsUpdated(this.text)
                } else if (trimmed === "Song not found.") {
                    root._notFoundKey = fetchLyricsProcess.requestKey
                    root._notFoundUntilMs = Date.now() + Math.max(0, root.notFoundCooldownMs)
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (fetchLyricsProcess.requestSeq !== root._requestSeq)
                return;
            if (exitCode !== 0) {
                if (root._completedKey === fetchLyricsProcess.requestKey)
                    root._completedKey = ""
                if (root._notFoundKey === fetchLyricsProcess.requestKey) {
                    root._notFoundKey = ""
                    root._notFoundUntilMs = 0
                }
            }
            if (root._inFlightKey === fetchLyricsProcess.requestKey)
                root._inFlightKey = ""
        }
    }
}