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

    property string _inFlightKey: ""
    property string _completedKey: ""
    property int _requestSeq: 0

    function resetState() {
        _requestSeq += 1
        _inFlightKey = ""
        _completedKey = ""
        fetchLyricsProcess.running = false
    }

    function fetchLyrics(artist, title, force = false) {
        if (!title && !artist) return;
        const queryArtist = artist ?? ""
        const queryTitle = title ?? ""
        const key = queryArtist + "::" + queryTitle
        if (!force && ((fetchLyricsProcess.running && key === _inFlightKey) || key === _completedKey))
            return;
        _requestSeq += 1
        fetchLyricsProcess.running = false
        _inFlightKey = key
        if (force || key !== _completedKey)
            _completedKey = ""
        console.log("[YTMusic Lyrics] Fetching lyrics for", queryArtist, "-", queryTitle)
        // pdeath: ytmusicapi can stall on a slow response, so even this
        // "one-shot" must die with the shell instead of orphaning (the script
        // also self-caps with SIGALRM, and the wrapper execs Python so the
        // signal reaches it).
        fetchLyricsProcess.requestSeq = _requestSeq
        fetchLyricsProcess.requestKey = key
        fetchLyricsProcess.command = ProcUtils.pdeath([Directories.ytmusicLyricsScriptPath, queryArtist, queryTitle])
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
                const text = this.text.trim()
                if (text.length > 0) {
                    root._completedKey = fetchLyricsProcess.requestKey
                    lyricsUpdated(text)
                } else {
                    console.log("[YTMusic Lyrics] Empty response received")
                }
            }
        }
        onExited: (exitCode, exitStatus) => {
            if (fetchLyricsProcess.requestSeq !== root._requestSeq)
                return;
            if (exitCode !== 0 && root._completedKey === fetchLyricsProcess.requestKey)
                root._completedKey = ""
            if (root._inFlightKey === fetchLyricsProcess.requestKey)
                root._inFlightKey = ""
        }
    }
}
