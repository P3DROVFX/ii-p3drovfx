pragma ComponentBehavior: Bound

import QtQuick
import QtMultimedia

/**
 * Lazily loaded QtMultimedia video preview (only instantiated when Play is clicked).
 * Consumes 0 RAM while idle.
 */
Item {
    id: root

    property url sourceUrl: ""
    property bool playing: false

    onPlayingChanged: {
        if (playing)
            player.play();
        else
            player.pause();
    }

    Component.onCompleted: {
        if (root.playing)
            player.play();
    }

    MediaPlayer {
        id: player
        source: root.sourceUrl
        audioOutput: AudioOutput {}
        videoOutput: vidOut
        loops: MediaPlayer.Infinite
    }

    VideoOutput {
        id: vidOut
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectCrop
    }
}
