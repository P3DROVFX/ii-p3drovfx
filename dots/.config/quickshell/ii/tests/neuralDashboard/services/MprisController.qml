pragma Singleton
import QtQuick
QtObject {
    property var activePlayer: ({ trackTitle: "Oceano", trackArtist: "Djavan", canSeek: true, positionChanged: () => {} })
    property bool isPlaying: true
    property bool canGoPrevious: true
    property bool canGoNext: true
    property bool canTogglePlaying: true
    property real position: 82
    property real length: 221
    property string artUrl: ""
    property int track: 0
    function hasRecognizedTrack(player) { return !!player }
    function trackLengthOf(player) { return length }
    function trackPositionOf(player) { return position }
    function seekFraction(player, value) { position = value * length }
    function togglePlaying() { isPlaying = !isPlaying }
    function next() { track++ }
    function previous() { track-- }
}
