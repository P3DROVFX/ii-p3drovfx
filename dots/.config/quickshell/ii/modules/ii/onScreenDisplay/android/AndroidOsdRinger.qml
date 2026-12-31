pragma ComponentBehavior: Bound
import QtQuick
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * The ringer drawer: one button while closed, the three sound modes stacked while open. The
 * drawer grows upwards from the button, so the slider under it never moves.
 *
 * A computer has no vibration; its place is taken by "media only", which keeps the sound and
 * silences the shell's own (system sounds).
 */
Item {
    id: root

    property bool open: false
    /** 0 closed, 1 open. Owned by the window, which sizes the pill from the same number. */
    property real progress: 0

    signal toggleRequested()
    signal modePicked()

    readonly property bool muted: Audio.sink?.audio?.muted ?? false
    readonly property var modes: [
        { icon: "notifications_off", label: Translation.tr("Silence system sounds") },
        { icon: "volume_off", label: Translation.tr("Mute") },
        { icon: "volume_up", label: Translation.tr("Sound on") }
    ]
    readonly property int current: muted ? 1 : (Config.options.sounds.enable ? 2 : 0)
    readonly property real step: AndroidOsdStyle.buttonSize + AndroidOsdStyle.gap
    readonly property real drawerExtent: step * (modes.length - 1)

    function pick(index: int): void {
        if (Audio.sink?.audio)
            Audio.sink.audio.muted = index === 1;
        if (index !== 1)
            Config.options.sounds.enable = index === 2;
        root.modePicked();
    }

    implicitWidth: AndroidOsdStyle.buttonSize
    implicitHeight: AndroidOsdStyle.buttonSize + drawerExtent * progress

    Repeater {
        model: root.modes

        AndroidOsdButton {
            id: option
            required property var modelData
            required property int index
            readonly property bool selected: index === root.current

            y: index * root.step * root.progress
            z: selected ? 1 : 0
            iconName: modelData.icon
            tooltip: modelData.label
            toggled: selected
            opacity: selected ? 1 : root.progress
            opacityBehaviorEnabled: false
            visible: opacity > 0
            enabled: selected || root.open
            onClicked: root.open ? root.pick(index) : root.toggleRequested()
        }
    }
}
