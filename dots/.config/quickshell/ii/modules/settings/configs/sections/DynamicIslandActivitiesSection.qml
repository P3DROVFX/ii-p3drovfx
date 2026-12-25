import QtQuick
import QtQuick.Layouts
import qs.modules.common
import qs.modules.common.widgets
import qs.services

// Search proxy for the Dynamic Island's Activities sub-page. The page draws every
// activity as a tile over the live island preview; SearchRegistry indexes this file
// (see SettingsPageRegistry `searchSources`) so each switch stays searchable.
ColumnLayout {
    // ── Announcements ─────────────────────────────────────────────────────
    ContentSection {
        icon: "campaign"
        title: Translation.tr("Announcements")
        tooltip: Translation.tr("Notches that flash when something happens and leave after a moment.")

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Appearance.sizes.elevationMargin / 2

            ConfigSwitch {
                buttonIcon: "tab"
                text: Translation.tr("Workspaces")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableWorkspaces
                onCheckedChanged: Config.options.bar.floatingNotch.disableWorkspaces = !checked
                StyledToolTip { text: Translation.tr("Show the workspace strip when the workspace changes") }
            }

            ConfigSwitch {
                buttonIcon: "keyboard"
                text: Translation.tr("Keyboard layout")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableKeyboard
                onCheckedChanged: Config.options.bar.floatingNotch.disableKeyboard = !checked
                StyledToolTip { text: Translation.tr("Show the layout switcher when the keyboard layout changes") }
            }

            ConfigSwitch {
                buttonIcon: "wifi"
                text: Translation.tr("Wi-Fi")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableWifi
                onCheckedChanged: Config.options.bar.floatingNotch.disableWifi = !checked
                StyledToolTip { text: Translation.tr("Show the network name when Wi-Fi connects") }
            }

            ConfigSwitch {
                buttonIcon: "bluetooth"
                text: Translation.tr("Bluetooth")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableBluetooth
                onCheckedChanged: Config.options.bar.floatingNotch.disableBluetooth = !checked
                StyledToolTip { text: Translation.tr("Show the device and its battery when Bluetooth connects. Off hands the connection popup back to the bar") }
            }

            ConfigSwitch {
                buttonIcon: "battery_charging_full"
                text: Translation.tr("Battery charging")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableBattery
                onCheckedChanged: Config.options.bar.floatingNotch.disableBattery = !checked
                StyledToolTip { text: Translation.tr("Show the charging status when the charger is plugged in") }
            }

            ConfigSwitch {
                buttonIcon: "content_paste"
                text: Translation.tr("Clipboard")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableClipboard
                onCheckedChanged: Config.options.bar.floatingNotch.disableClipboard = !checked
                StyledToolTip { text: Translation.tr("What was just copied: with bubbles on, a bubble that opens links, converts colours, edits pictures, translates text or turns it into a QR code; otherwise a moment in the centre") }
            }

            ConfigSwitch {
                buttonIcon: "vpn_key"
                text: Translation.tr("VPN")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableVpn
                onCheckedChanged: Config.options.bar.floatingNotch.disableVpn = !checked
                StyledToolTip { text: Translation.tr("Say when a VPN or Tailscale connects or drops, including connections started outside the shell") }
            }
        }
    }

    // ── Live activities ───────────────────────────────────────────────────
    ContentSection {
        icon: "bolt"
        title: Translation.tr("Live activities")
        tooltip: Translation.tr("Faces that stay on the island for exactly as long as the thing is happening.")

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Appearance.sizes.elevationMargin / 2

            ConfigSwitch {
                buttonIcon: "music_note"
                text: Translation.tr("Media")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableMedia
                onCheckedChanged: Config.options.bar.floatingNotch.disableMedia = !checked
                StyledToolTip { text: Translation.tr("Show the playing track, its cover and the visualizer") }
            }

            ConfigSwitch {
                buttonIcon: "lyrics"
                text: Translation.tr("Keep media bubble expanded")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                    && !Config.options.bar.floatingNotch.disableMedia
                checked: Config.options.bar.floatingNotch.pinMediaBubble ?? false
                onCheckedChanged: Config.options.bar.floatingNotch.pinMediaBubble = checked
                StyledToolTip { text: Translation.tr("The media bubble stays open as a wide pill showing the current lyric, or the track name when there are none, instead of folding to the cover after a track change") }
            }

            ConfigSwitch {
                buttonIcon: "bubble_chart"
                text: Translation.tr("Workspace bubble")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar) && !Config.options.bar.floatingNotch.disableWorkspaces
                checked: !Config.options.bar.floatingNotch.disableWorkspacesBubble
                onCheckedChanged: Config.options.bar.floatingNotch.disableWorkspacesBubble = !checked
                StyledToolTip { text: Translation.tr("Workspace changes move into a small bubble beside the island instead of taking the island over. Off keeps the strip on the island itself") }
            }

            ConfigSwitch {
                buttonIcon: "auto_awesome"
                text: Translation.tr("AI agent status")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableAiStatus
                onCheckedChanged: Config.options.bar.floatingNotch.disableAiStatus = !checked
                StyledToolTip { text: Translation.tr("Show agents working, waiting or finished") }
            }

            ConfigSwitch {
                buttonIcon: "timer"
                text: Translation.tr("Timer & stopwatch")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableTimer
                onCheckedChanged: Config.options.bar.floatingNotch.disableTimer = !checked
                StyledToolTip { text: Translation.tr("Show a running Pomodoro, countdown or stopwatch") }
            }

            ConfigSwitch {
                buttonIcon: "screen_record"
                text: Translation.tr("Screen recording")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableRecording
                onCheckedChanged: Config.options.bar.floatingNotch.disableRecording = !checked
                StyledToolTip { text: Translation.tr("Show the recording indicator while the screen is captured") }
            }

            ConfigSwitch {
                buttonIcon: "privacy_tip"
                text: Translation.tr("Privacy indicator")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disablePrivacy
                onCheckedChanged: Config.options.bar.floatingNotch.disablePrivacy = !checked
                StyledToolTip { text: Translation.tr("A microphone, camera or screen share in use: named once in the centre, then a pill beside the island - in the auxiliary bubble - for as long as it is held") }
            }

            ConfigSwitch {
                buttonIcon: "mic"
                text: Translation.tr("Dictation")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableDictation
                onCheckedChanged: Config.options.bar.floatingNotch.disableDictation = !checked
                StyledToolTip { text: Translation.tr("Show the waveform while dictating") }
            }

            ConfigSwitch {
                buttonIcon: "music_cast"
                text: Translation.tr("Song recognition")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableSongRec
                onCheckedChanged: Config.options.bar.floatingNotch.disableSongRec = !checked
                StyledToolTip { text: Translation.tr("Show that a song is being listened for, then the song it found") }
            }

            ConfigSwitch {
                buttonIcon: "sports_soccer"
                text: Translation.tr("Live sports")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableSports
                onCheckedChanged: Config.options.bar.floatingNotch.disableSports = !checked
                StyledToolTip { text: Translation.tr("A live game of your teams: with bubbles on, a bubble with the score, the scorers and the other games being played; otherwise the score beside the clock. Follows the bar's sports team filter") }
            }

            ConfigSwitch {
                buttonIcon: "event_upcoming"
                text: Translation.tr("Next event")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableEvent
                onCheckedChanged: Config.options.bar.floatingNotch.disableEvent = !checked
                StyledToolTip { text: Translation.tr("The next calendar event from 15 minutes before it starts, with a button to join its call. Needs auxiliary bubbles") }
            }

            ConfigSwitch {
                buttonIcon: "progress_activity"
                text: Translation.tr("Live progress")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableProgress
                onCheckedChanged: Config.options.bar.floatingNotch.disableProgress = !checked
                StyledToolTip { text: Translation.tr("Show background transfers and builds while they run") }
            }

            ConfigSwitch {
                buttonIcon: "share"
                text: Translation.tr("LocalSend sharing")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableLocalSend
                onCheckedChanged: Config.options.bar.floatingNotch.disableLocalSend = !checked
                StyledToolTip { text: Translation.tr("The drop target, transfers and the incoming request card. Off hands them back to the floating popups") }
            }

            ConfigSwitch {
                buttonIcon: "tune"
                text: Translation.tr("Modes & Routines")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableMode
                onCheckedChanged: {
                    Config.options.bar.floatingNotch.disableMode = !checked;
                    if (Config.options.dynamicIsland?.widgets?.mode)
                        Config.options.dynamicIsland.widgets.mode.enable = checked;
                }
                StyledToolTip { text: Translation.tr("Show the active mode beside the clock and as an auxiliary bubble") }
            }

            ConfigSwitch {
                buttonIcon: "deployed_code_update"
                text: Translation.tr("Shell update")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableUpdate
                onCheckedChanged: {
                    Config.options.bar.floatingNotch.disableUpdate = !checked;
                    if (Config.options.dynamicIsland?.widgets?.update)
                        Config.options.dynamicIsland.widgets.update.enable = checked;
                }
                StyledToolTip { text: Translation.tr("Announce a waiting shell update once, then keep it beside the clock or in an auxiliary bubble until it is installed") }
            }

            ConfigSwitch {
                buttonIcon: "apps"
                text: Translation.tr("System tray")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableSystemTray
                onCheckedChanged: {
                    Config.options.bar.floatingNotch.disableSystemTray = !checked;
                    if (Config.options.dynamicIsland?.widgets?.systemTray)
                        Config.options.dynamicIsland.widgets.systemTray.enable = checked;
                }
                StyledToolTip { text: Translation.tr("The tray's programs as a bubble beside the island: its first icon contracted, every program aligned in the card, with the bar tray's activate, context menus and drag-to-pin. Off by default") }
            }

            ConfigSwitch {
                buttonIcon: "graphic_eq"
                text: Translation.tr("EasyEffects")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar) && EasyEffects.available
                checked: !(Config.options.bar.floatingNotch.disableEasyEffects ?? false)
                onCheckedChanged: {
                    Config.options.bar.floatingNotch.disableEasyEffects = !checked;
                    if (Config.options.dynamicIsland?.widgets?.easyEffects)
                        Config.options.dynamicIsland.widgets.easyEffects.enable = checked;
                }
                StyledToolTip { text: Translation.tr("EasyEffects' preset as a bubble beside the island while it runs: scroll it to switch presets, rest on it for the device's presets, bypass and the app") }
            }
        }
    }

    // ── Side glances ──────────────────────────────────────────────────────
    ContentSection {
        icon: "visibility"
        title: Translation.tr("Side glances")
        tooltip: Translation.tr("Small always-on widgets that sit beside the clock on the resting island. Off by default.")

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Appearance.sizes.elevationMargin / 2

            ConfigSwitch {
                buttonIcon: "headphones"
                text: Translation.tr("Earbuds battery")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableEarbuds
                onCheckedChanged: Config.options.bar.floatingNotch.disableEarbuds = !checked
                StyledToolTip { text: Translation.tr("The connected headset: with bubbles on, a bubble whose ring is its battery, opening into each bud's battery and the noise control; otherwise its battery beside the clock") }
            }

            ConfigSwitch {
                buttonIcon: "partly_cloudy_day"
                text: Translation.tr("Weather")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableWeather
                onCheckedChanged: Config.options.bar.floatingNotch.disableWeather = !checked
                StyledToolTip { text: Translation.tr("The weather icon and temperature beside the clock, kept fresh on the service's fetch interval") }
            }

            ConfigSwitch {
                buttonIcon: "battery_android_full"
                text: Translation.tr("Battery level")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableBatteryGlance
                onCheckedChanged: Config.options.bar.floatingNotch.disableBatteryGlance = !checked
                StyledToolTip { text: Translation.tr("The laptop battery beside the clock, with a bolt while it charges. Separate from the charging announcement") }
            }

            ConfigSwitch {
                buttonIcon: "calendar_today"
                text: Translation.tr("Date")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableDate
                onCheckedChanged: Config.options.bar.floatingNotch.disableDate = !checked
                StyledToolTip { text: Translation.tr("Today's date beside the clock, in the date format chosen in Language & time") }
            }

            ConfigSwitch {
                buttonIcon: "headset_mic"
                text: Translation.tr("Discord voice")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableDiscordVoice
                onCheckedChanged: Config.options.bar.floatingNotch.disableDiscordVoice = !checked
                StyledToolTip { text: Translation.tr("Name the channel when you join a Discord call, then show who is talking and whether you are muted. Click it to mute. Only starts watching once Discord or Vesktop has opened a window") }
            }

            ConfigSwitch {
                buttonIcon: "phonelink"
                text: Translation.tr("Phone camera & mic")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disablePhoneLink
                onCheckedChanged: Config.options.bar.floatingNotch.disablePhoneLink = !checked
                StyledToolTip { text: Translation.tr("Show when the phone's camera or microphone is streaming into this computer, with a way to stop it") }
            }

            ConfigSwitch {
                buttonIcon: "mobile_screen_share"
                text: Translation.tr("Phone mirror")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disablePhoneMirror
                onCheckedChanged: Config.options.bar.floatingNotch.disablePhoneMirror = !checked
                StyledToolTip { text: Translation.tr("Show while the phone's screen or one of its apps is mirrored into a window, with a way to jump to it or stop it") }
            }
        }
    }

    // ── Calls & alerts ────────────────────────────────────────────────────
    ContentSection {
        icon: "notification_important"
        title: Translation.tr("Calls & alerts")
        tooltip: Translation.tr("Things that need an answer now. They take the island's centre ahead of everything else, notifications included.")

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Appearance.sizes.elevationMargin / 2

            ConfigSwitch {
                buttonIcon: "call"
                text: Translation.tr("Phone calls")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disablePhoneCall
                onCheckedChanged: Config.options.bar.floatingNotch.disablePhoneCall = !checked
                StyledToolTip { text: Translation.tr("A call ringing on the paired phone, with Answer and Decline over ADB, then the call in progress") }
            }

            ConfigSwitch {
                buttonIcon: "fingerprint"
                text: Translation.tr("Fingerprint prompt")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableFingerprint
                onCheckedChanged: Config.options.bar.floatingNotch.disableFingerprint = !checked
                StyledToolTip { text: Translation.tr("Ask for a touch whenever anything waits on the fingerprint reader: sudo in a terminal, polkit, pkexec. The lock screen keeps its own prompt") }
            }

            ConfigSwitch {
                buttonIcon: "alarm"
                text: Translation.tr("Alarms")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableAlarm
                onCheckedChanged: Config.options.bar.floatingNotch.disableAlarm = !checked
                StyledToolTip { text: Translation.tr("A ringing alarm, with Stop and Snooze, instead of the fullscreen alarm popup") }
            }
            // Alt+Tab's island toggle lives under Island integrations (DynamicIslandConfig).
        }
    }

    // ── System ────────────────────────────────────────────────────────────
    ContentSection {
        icon: "settings"
        title: Translation.tr("System notches")
        tooltip: Translation.tr("Notifications and volume/brightness feedback inside the island. Turning one off hands it back to its own surface.")

        ColumnLayout {
            Layout.fillWidth: true
            spacing: Appearance.sizes.elevationMargin / 2

            ConfigSwitch {
                buttonIcon: "notifications"
                text: Translation.tr("Notifications")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableNotification
                onCheckedChanged: Config.options.bar.floatingNotch.disableNotification = !checked
                StyledToolTip { text: Translation.tr("Incoming notifications open inside the island instead of as floating toasts") }
            }

            ConfigSwitch {
                buttonIcon: "short_text"
                text: Translation.tr("One-line notifications")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar) && !Config.options.bar.floatingNotch.disableNotification
                checked: Config.options.dynamicIsland.widgets.notification.oneLine
                onCheckedChanged: Config.options.dynamicIsland.widgets.notification.oneLine = checked
                StyledToolTip { text: Translation.tr("A slim single line (title, then the body) instead of the title over the body") }
            }

            ConfigSwitch {
                buttonIcon: "volume_up"
                text: Translation.tr("OSD")
                visible: (Config.options.bar.floatingNotch.enable || Config.options.bar.floatingNotch.centerInBar)
                checked: !Config.options.bar.floatingNotch.disableOsd
                onCheckedChanged: Config.options.bar.floatingNotch.disableOsd = !checked
                StyledToolTip { text: Translation.tr("Volume, brightness and input feedback inside the island instead of the floating indicators") }
            }
        }
    }
}
