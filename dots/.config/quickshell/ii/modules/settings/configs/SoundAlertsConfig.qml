import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import Quickshell.Io
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.settings.configs.sounds

/**
 * Sound & Alerts, Material 3 Expressive: the master switch and volume as the main pane,
 * then (while sounds are on) the events in named groups and the theme as cards, each on
 * a pane of its own, then the alerts as one-row tiles that open their sub-pages. No
 * previews, so the page builds in one go.
 */
Item {
    id: soundAlertsRoot
    anchors.fill: parent

    property alias contentY: page.contentY
    property alias activeSubPage: subPageOverlay.activeSubPage

    function open(subPage) {
        soundAlertsRoot.activeSubPage = Qt.resolvedUrl(subPage);
    }

    // Pick up freshly installed themes whenever the page is opened
    Component.onCompleted: SoundService.rescan()

    // Theme archives come through xdg-desktop-portal's FileChooser, so the picker is the
    // backend chosen under Hyprland › Desktop portal. Qt's dialog is only the fallback
    // when no portal answers (exit 2), and is built on first use.
    function pickThemeArchive() {
        if (installPick.running)
            return;
        installPick.command = ["python3", `${Directories.scriptPath}/portal_pick.py`,
            "--title", Translation.tr("Install sound theme"),
            "--folder", Directories.home.replace(/^file:\/\//, ""),
            "--filter", Translation.tr("Theme archives") + "|*.tar.gz;*.tgz;*.tar.xz;*.tar.bz2;*.tar.zst;*.zip",
            "--filter", Translation.tr("All files") + "|*"];
        installPick.running = true;
    }

    Process {
        id: installPick
        stdout: StdioCollector {
            id: installPickOutput
        }
        onExited: code => {
            if (code === 0) {
                const path = String(installPickOutput.text).split("\n")[0].trim();
                if (path !== "")
                    SoundService.installFromArchive(path);
            } else if (code === 2) {
                if (installDialogLoader.active)
                    installDialogLoader.item.open();
                else
                    installDialogLoader.active = true;
            }
        }
    }

    Loader {
        id: installDialogLoader
        active: false
        sourceComponent: FileDialog {
            currentFolder: Directories.home
            nameFilters: [Translation.tr("Theme archives (*.tar.gz *.tgz *.tar.xz *.tar.bz2 *.tar.zst *.zip)"), Translation.tr("All files (*)")]
            onAccepted: SoundService.installFromArchive(decodeURIComponent(selectedFile.toString().replace(/^file:\/\//, "")))
        }
        onLoaded: item.open()
    }

    ContentPage {
        id: page
        anchors.fill: parent
        forceWidth: false
        opacity: subPageOverlay.slideProgress

        readonly property var conf: Config.options.sounds

        // ── main pane: master switch + volume ──
        SoundsMainPane {
            Layout.fillWidth: true
        }

        // ── what the master switch governs ──
        SoundEventsPane {
            visible: page.conf.enable
            Layout.fillWidth: true
        }

        SoundThemePane {
            visible: page.conf.enable
            Layout.fillWidth: true
            onInstallRequested: soundAlertsRoot.pickThemeArchive()
        }

        // ── alerts: one-row tiles, 4 / 2 / 1 columns ──
        AppSettingsSection {
            Layout.topMargin: 12
            title: Translation.tr("Alerts & hearing")
            symbol: "notifications_active"

            Grid {
                id: tiles
                Layout.fillWidth: true
                spacing: 12
                readonly property int maxCols: Math.max(1, Math.floor((width + spacing) / (300 + spacing)))
                columns: tiles.maxCols >= 4 ? 4 : (tiles.maxCols >= 2 ? 2 : 1)
                readonly property real tileWidth: (width - spacing * (columns - 1)) / columns

                SoundTile {
                    width: tiles.tileWidth
                    enabled: page.conf.enable && page.conf.notifications
                    symbol: "apps"
                    title: Translation.tr("App notifications")
                    checked: page.conf.notificationDefaultPolicy === "play"
                    configurable: true
                    summary: !enabled ? Translation.tr("Notification sounds are off")
                        : checked ? Translation.tr("Apps play sounds · %1 muted").arg(page.conf.neverPlayApps.length)
                        : Translation.tr("Apps are silent · %1 allowed").arg(page.conf.alwaysPlayApps.length)
                    onToggled: value => Config.options.sounds.notificationDefaultPolicy = value ? "play" : "mute"
                    onConfigureRequested: soundAlertsRoot.open("widgets/AppSoundRulesConfig.qml")
                }

                SoundTile {
                    width: tiles.tileWidth
                    enabled: page.conf.enable
                    symbol: "music_note"
                    title: Translation.tr("Custom sounds")
                    switchable: false
                    configurable: true
                    readonly property int overrides: {
                        const custom = page.conf.custom;
                        return ["notifications", "volumeChange", "battery", "screenshot", "pomodoro", "timer", "alarm", "session", "devices", "lock"]
                            .filter(key => (custom[key] ?? "") !== "").length;
                    }
                    summary: overrides === 1 ? Translation.tr("1 event uses your own file")
                        : overrides > 1 ? Translation.tr("%1 events use your own file").arg(overrides)
                        : Translation.tr("Every event uses the theme")
                    onConfigureRequested: soundAlertsRoot.open("widgets/CustomSoundsConfig.qml")
                }

                SoundTile {
                    width: tiles.tileWidth
                    symbol: "alarm"
                    title: Translation.tr("Alarm ring")
                    checked: page.conf.alarm
                    configurable: true
                    summary: !checked ? Translation.tr("Off. Alarms show without sound.")
                        : page.conf.alarmFadeIn ? Translation.tr("Fades in over %1 s").arg(page.conf.alarmFadeInSeconds)
                        : Translation.tr("Rings at full volume at once")
                    onToggled: value => Config.options.sounds.alarm = value
                    onConfigureRequested: soundAlertsRoot.open("widgets/AlarmAudioConfig.qml")
                }

                SoundTile {
                    width: tiles.tileWidth
                    symbol: "hearing"
                    title: Translation.tr("Earbang protection")
                    checked: Config.options.audio.protection.enable
                    configurable: true
                    summary: checked ? Translation.tr("Caps at %1 %, steps of %2 % at most").arg(Config.options.audio.protection.maxAllowed).arg(Config.options.audio.protection.maxAllowedIncrease)
                        : Translation.tr("Off. The volume can jump freely.")
                    onToggled: value => Config.options.audio.protection.enable = value
                    onConfigureRequested: soundAlertsRoot.open("widgets/AudioProtectionConfig.qml")
                }
            }
        }

        // ── related ──
        Flow {
            Layout.fillWidth: true
            Layout.topMargin: 4
            spacing: 8

            RelatedChip {
                pageId: "notifications"
                label: Translation.tr("Notifications")
            }
        }
    }

    ConfigSubPageHost {
        id: subPageOverlay
        anchors.fill: parent
        z: 10
    }
}
