import QtQuick
import qs.services
import qs.music

// Playback speed of podcasts: shows the current one, opens the choices. Songs never show it.
MusicButton {
    id: root
    readonly property var speeds: [0.8, 1, 1.2, 1.5, 1.75, 2]
    function speedText(value: real): string { return String(value).replace(".", Qt.locale().decimalPoint) + "×"; }

    visible: MusicPlayer.canChangeSpeed
    kind: MusicPlayer.speed !== 1 ? "tonal" : "text"
    label: root.speedText(MusicPlayer.speed)
    tooltip: Translation.tr("Playback speed")
    onClicked: MusicStore.openActions([root.speeds.map(v => ({
        icon: "speed", label: root.speedText(v), checked: v === MusicStore.episodeSpeed,
        run: () => MusicStore.episodeSpeed = v
    }))], root)
}
