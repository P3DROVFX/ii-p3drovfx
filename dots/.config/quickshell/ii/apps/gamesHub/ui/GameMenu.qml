import QtQuick
import Quickshell
import Quickshell.Services.UPower
import qs.services

/**
 * What can be done with a game without leaving it.
 */
HubSheet {
    id: root

    readonly property var session: GameSession.current

    signal hub

    title: root.session?.title ?? ""
    subtitle: {
        if (HubState.closing === "armed")
            return HubText.tr("What was not saved is lost");
        const parts = [HubText.fill("Open for %1", HubText.duration((clock.date.getTime() - (root.session?.start ?? 0)) / 60000)), Qt.formatTime(clock.date, "HH:mm")];
        if (UPower.displayDevice?.isLaptopBattery)
            parts.push(HubText.fill("Battery at %1", `${Math.round(UPower.displayDevice.percentage * 100)}%`));
        return parts.join("  ·  ");
    }

    onIndexChanged: HubState.disarm()

    SystemClock {
        id: clock
        precision: SystemClock.Minutes
    }

    rows: [
        { icon: "sports_esports", text: HubText.tr("Back to the game"), close: true, act: () => {} },
        { icon: "pause", text: HubText.tr("Pause"), on: root.session?.paused ?? false, act: () => root.session?.paused ? GameSession.resume() : GameSession.pause() },
        {
            icon: HubAudio.icon,
            text: HubText.tr("Volume"),
            value: HubAudio.muted ? HubText.tr("Muted") : `${Math.round(HubAudio.volume * 100)}%`,
            act: () => HubAudio.toggleMute(),
            step: way => HubAudio.change(way * 0.05)
        },
        { icon: "grid_view", text: HubText.tr("See the library"), act: () => root.hub() },
        {
            icon: "close",
            text: HubState.closing === "stuck" ? HubText.closing(false) : HubText.tr("Close the game"),
            value: HubState.closing === "armed" || HubState.closing === "asked" ? HubText.closing(false) : "",
            act: () => HubState.closeGame()
        }
    ]
}
