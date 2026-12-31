import QtQuick
import Quickshell
import Quickshell.Services.Pipewire
import qs.modules.common
import qs.services

/** The volume of one application that is playing audio. */
AndroidOsdPanelSlider {
    id: root

    required property PwNode node

    PwObjectTracker {
        objects: [root.node]
    }

    readonly property bool muted: node?.audio?.muted ?? false
    readonly property string themeIcon: {
        const _ = TaskbarApps.iconThemeRevision;
        const properties = root.node?.properties ?? {};
        for (const candidate of [properties["application.icon-name"], properties["node.name"]]) {
            const icon = AppSearch.guessIcon(candidate ?? "");
            if (AppSearch.iconExists(icon))
                return icon;
        }
        return "";
    }

    label: node ? Audio.appNodeDisplayName(node) : ""
    value: muted ? 0 : (node?.audio?.volume ?? 0)
    icon: muted ? "volume_off" : "widgets"
    iconSource: (!muted && themeIcon !== "") ? Quickshell.iconPath(themeIcon, "image-missing") : ""
    iconClickable: true
    iconTooltip: muted ? Translation.tr("Unmute") : Translation.tr("Mute")
    onIconClicked: {
        if (node?.audio)
            node.audio.muted = !node.audio.muted;
    }
    onMoved: value => {
        if (!node?.audio)
            return;
        node.audio.volume = value;
        if (muted && value > 0)
            node.audio.muted = false;
    }
}
