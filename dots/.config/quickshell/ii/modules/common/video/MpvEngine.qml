pragma ComponentBehavior: Bound

import QtQuick
import MpvPlayer

MpvVideo {
    id: root

    readonly property var caps: ({
        tracks: true,
        chapters: true,
        subtitleStyle: true,
        externalSubtitles: true,
        abLoop: true,
        frameStep: true,
        picture: true,
        zoom: true,
        deinterlace: true,
        audioDevices: true,
        audioDelay: true,
        normalize: true,
        boost: true,
        stats: true,
        hwdec: true,
        network: true
    })
}
