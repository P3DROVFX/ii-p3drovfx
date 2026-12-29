import QtQuick
import Quickshell.Io
import qs.modules.common

// The sound playing now, split into frequency bands from low to high (0..1 each) by cava. It
// hears only this app. Set `active` only while the bands are on screen.
Item {
    id: root
    property bool active: false
    readonly property int count: 32
    property var bands: []            // the last frame stays when it stops
    property var levels: []           // the same as it is, no band measured against itself; set before `bands`
    // Sound is coming in: false when cava is missing or after about a second and a half of silence.
    readonly property bool heard: active && quietFrames < 90
    property int quietFrames: 90
    // Each band's recent peak, fading by half in about 4 s. Bands are partly measured against
    // it, so quiet ones move too and one loud region doesn't flatten the rest.
    property var peaks: []
    onActiveChanged: quietFrames = 90
    // The mixer plays through a stream of its own, and the player's stays open and silent.
    readonly property string node: MusicMix.playback.active ? "ii-music-mix" : "ii-music"
    property bool swapping: false
    onNodeChanged: if (root.active) root.swapping = true
    Timer {
        interval: 200
        running: root.swapping
        onTriggered: root.swapping = false
    }

    Process {
        running: root.active && !root.swapping
        command: ["bash", Directories.scriptPath + "/cava/app_spectrum.sh", root.node, String(root.count)]
        stdout: SplitParser {
            onRead: line => {
                const frame = line.split(";", root.count).map(v => v / 1000);
                if (frame.length < root.count) return;
                if (frame.some(v => v > 0)) root.quietFrames = 0;
                else if (root.quietFrames < 90) root.quietFrames++;
                if (!root.heard) return;
                root.peaks = frame.map((v, i) => Math.max(v, (root.peaks[i] ?? 0) * 0.997));
                root.levels = frame;
                root.bands = frame.map((v, i) => Math.min(1, v / Math.max(0.05, Math.pow(root.peaks[i], 0.75))));
            }
        }
    }
}
