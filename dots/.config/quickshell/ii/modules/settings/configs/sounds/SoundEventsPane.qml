import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/**
 * Which events make a sound, in three named groups. Wide: the groups are three columns
 * side by side; narrow (< 700 px): stacked, one cell per row. The subtitle counts what
 * is on and, under the pointer, names what an event covers in full.
 */
Rectangle {
    id: root

    readonly property var conf: Config.options.sounds
    property string hint: ""

    readonly property var groups: [
        {
            title: Translation.tr("Messages & devices"),
            events: [
                { key: "notifications", symbol: "notifications", label: Translation.tr("Notifications"), description: Translation.tr("New messages"), detail: Translation.tr("New notifications. Muted in Do Not Disturb.") },
                { key: "devices", symbol: "bluetooth", label: Translation.tr("Devices"), description: Translation.tr("Bluetooth & phone"), detail: Translation.tr("Bluetooth devices and KDE Connect phones coming and going.") },
                { key: "battery", symbol: "battery_charging_full", label: Translation.tr("Battery"), description: Translation.tr("Charger & levels"), detail: Translation.tr("Charger plugged or unplugged, battery low and full.") }
            ]
        },
        {
            title: Translation.tr("System"),
            events: [
                { key: "volumeChange", symbol: "volume_up", label: Translation.tr("Volume"), description: Translation.tr("Tick on each step"), detail: Translation.tr("A short tick on every volume step.") },
                { key: "screenshot", symbol: "photo_camera", label: Translation.tr("Screenshot"), description: Translation.tr("Shutter sound"), detail: Translation.tr("A shutter when a screenshot is taken.") },
                { key: "lock", symbol: "lock", label: Translation.tr("Lock"), description: Translation.tr("Lock & unlock"), detail: Translation.tr("Locking and unlocking the screen.") }
            ]
        },
        {
            title: Translation.tr("Time & session"),
            events: [
                { key: "timer", symbol: "hourglass_top", label: Translation.tr("Timer"), description: Translation.tr("Countdown ends"), detail: Translation.tr("A timer reaching zero.") },
                { key: "pomodoro", symbol: "av_timer", label: Translation.tr("Pomodoro"), description: Translation.tr("Focus & breaks"), detail: Translation.tr("Focus and break periods ending.") },
                { key: "session", symbol: "login", label: Translation.tr("Login"), description: Translation.tr("Welcome sound"), detail: Translation.tr("A welcome sound when the shell starts.") }
            ]
        }
    ]
    readonly property var allKeys: ["notifications", "devices", "battery", "volumeChange", "screenshot", "lock", "timer", "pomodoro", "session"]
    readonly property int onCount: root.allKeys.filter(key => root.conf[key]).length
    readonly property bool allOn: root.onCount === root.allKeys.length

    function showHint(text, on) {
        if (on)
            root.hint = text;
        else if (root.hint === text)
            root.hint = "";
    }

    implicitHeight: column.implicitHeight + 40
    radius: Appearance.rounding.verylarge
    color: Appearance.colors.colLayer1

    ColumnLayout {
        id: column
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: 20
        }
        spacing: 16

        SoundPaneHeader {
            symbol: "notifications_active"
            title: Translation.tr("Event sounds")
            subtitle: root.hint !== "" ? root.hint
                : root.onCount === 0 ? Translation.tr("Every event is muted")
                : Translation.tr("%1 of %2 events make a sound").arg(root.onCount).arg(root.allKeys.length)

            SoundPaneAction {
                symbol: root.allOn ? "volume_off" : "done_all"
                label: root.allOn ? Translation.tr("Mute all") : Translation.tr("Turn all on")
                compact: root.width < 520
                onClicked: {
                    const value = !root.allOn;
                    root.allKeys.forEach(key => Config.options.sounds[key] = value);
                }
            }
        }

        Grid {
            id: groupGrid
            Layout.fillWidth: true
            readonly property bool wide: width >= 700
            columns: groupGrid.wide ? 3 : 1
            columnSpacing: 12
            rowSpacing: 16
            readonly property real groupWidth: groupGrid.wide ? (width - columnSpacing * 2) / 3 : width

            Repeater {
                model: root.groups

                Column {
                    id: group
                    required property var modelData
                    width: groupGrid.groupWidth
                    spacing: 8

                    StyledText {
                        leftPadding: 4
                        text: group.modelData.title
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        font.weight: Font.DemiBold
                        color: Appearance.colors.colPrimary
                    }

                    Repeater {
                        model: group.modelData.events

                        SoundEventToggle {
                            required property var modelData
                            width: group.width
                            symbol: modelData.symbol
                            label: modelData.label
                            description: modelData.description
                            isOn: root.conf[modelData.key] ?? false
                            onFlipped: value => Config.options.sounds[modelData.key] = value
                            onHoveredChanged: root.showHint(modelData.detail, hovered)
                        }
                    }
                }
            }
        }
    }
}
