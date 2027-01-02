import QtQuick
import QtMultimedia
import qs.services

/**
 * A video with no sound, in the place of the art. Only HubBackdrop.qml names this file, and as
 * a text: what plays videos is not in memory until the first one.
 */
Item {
    id: root

    /// It has something to show.
    readonly property bool ready: player.hasVideo && player.position > 0
    property string file: ""

    MediaPlayer {
        id: player
        source: root.file ? `file://${root.file}` : ""
        videoOutput: output
        // A few times, and then the picture again: nobody is there to see it all night.
        loops: 4
        onPlaybackStateChanged: if (playbackState === MediaPlayer.StoppedState && position > 0)
            HubVideo.stop()
        onErrorOccurred: (error, text) => {
            console.warn("[BackdropVideo]", text);
            HubVideo.stop();
        }
        Component.onCompleted: play()
    }

    VideoOutput {
        id: output
        anchors.fill: parent
        fillMode: VideoOutput.PreserveAspectCrop
    }
}
