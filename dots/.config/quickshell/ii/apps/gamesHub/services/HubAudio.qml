pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Services.Pipewire

Singleton {
    id: root

    readonly property var sink: Pipewire.defaultAudioSink
    readonly property real volume: root.sink?.audio?.volume ?? 0
    readonly property bool muted: root.sink?.audio?.muted ?? false
    readonly property string icon: root.muted || root.volume === 0 ? "volume_off" : root.volume < 0.5 ? "volume_down" : "volume_up"

    function change(by: real): void {
        if (root.sink?.audio)
            root.sink.audio.volume = Math.round(Math.max(0, Math.min(1, root.volume + by)) * 100) / 100;
    }

    function toggleMute(): void {
        if (root.sink?.audio)
            root.sink.audio.muted = !root.muted;
    }

    PwObjectTracker {
        objects: [root.sink]
    }
}
