import QtQuick
import Quickshell.Services.Pipewire
import qs.services
import qs.music

// Where the sound comes out: its name for the relief Now Playing, and a menu to change it.
QtObject {
    id: root
    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property string name: root.nameOf(root.sink)
    readonly property bool bluetooth: String(root.sink?.name || "").startsWith("bluez")
    readonly property string symbol: root.bluetooth || /head(phone|set)|fone/i.test(root.name) ? "headphones" : "speaker"
    function nameOf(node): string { return String(node?.description || node?.nickname || node?.name || ""); }
    function openMenu(anchor): void {
        const sinks = Array.from(Pipewire.nodes.values).filter(n => n.isSink && !n.isStream && n.audio);
        MusicStore.openActions([sinks.map(n => ({
            label: root.nameOf(n),
            checked: n === root.sink,
            run: () => Pipewire.preferredDefaultAudioSink = n
        }))], anchor);
    }
}
