pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * The expanded OSD, after the Pixel's volume panel: where the sound goes, one labelled slider
 * per source, toggles with their whole name, and Done.
 *
 * Built only while expanded. It scrolls once it is taller than the screen allows.
 */
Item {
    id: root

    required property var osd
    readonly property bool audio: osd.isAudioIndicator
    readonly property real contentHeight: body.implicitHeight + footer.height + AndroidOsdStyle.panelPadding * 3

    signal closeRequested()
    signal settingsRequested()

    component Row4: RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: 4
        spacing: 8
    }

    StyledFlickable {
        id: scroller
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            bottom: footer.top
            margins: AndroidOsdStyle.panelPadding
            bottomMargin: AndroidOsdStyle.panelPadding
        }
        contentHeight: body.implicitHeight
        interactive: contentHeight > height + 1
        clip: true

        ColumnLayout {
            id: body
            width: scroller.width
            spacing: 12

            // ── Sound ─────────────────────────────────────────────────────────────
            AndroidOsdDevicePicker {
                Layout.fillWidth: true
                visible: root.audio
                onUsed: root.osd.keepOpen()
            }

            AndroidOsdPanelSlider {
                visible: root.osd.currentIndicator === "playerVolume"
                label: MprisController.activePlayer?.identity ?? ""
                icon: "play_circle"
                value: MprisController.activePlayer?.volume ?? 0
                onMoved: value => {
                    if (MprisController.activePlayer)
                        MprisController.activePlayer.volume = value;
                }
            }

            AndroidOsdPanelSlider {
                visible: root.audio
                readonly property bool muted: Audio.sink?.audio?.muted ?? false
                label: Translation.tr("Volume")
                icon: muted ? "music_off" : "music_note"
                value: muted ? 0 : (Audio.sink?.audio?.volume ?? 0)
                iconClickable: true
                iconTooltip: muted ? Translation.tr("Unmute") : Translation.tr("Mute")
                onIconClicked: Audio.toggleMute()
                onMoved: value => root.osd.setSinkVolume(value)
            }

            Repeater {
                model: root.audio ? Audio.outputAppNodes : []

                AndroidOsdStreamSlider {
                    required property var modelData
                    Layout.fillWidth: true
                    node: modelData
                }
            }

            AndroidOsdPanelSlider {
                visible: root.audio
                label: Translation.tr("System sounds")
                icon: Config.options.sounds.enable ? "notifications" : "notifications_off"
                value: Config.options.sounds.enable ? Config.options.sounds.volume / 100 : 0
                iconClickable: true
                iconTooltip: Config.options.sounds.enable ? Translation.tr("Disable system sounds") : Translation.tr("Enable system sounds")
                onIconClicked: Config.options.sounds.enable = !Config.options.sounds.enable
                onMoved: value => {
                    Config.options.sounds.volume = Math.round(value * 100);
                    if (value > 0)
                        Config.options.sounds.enable = true;
                }
            }

            AndroidOsdPanelSlider {
                visible: root.audio && !!Audio.source?.audio
                readonly property bool muted: Audio.source?.audio?.muted ?? false
                label: Translation.tr("Microphone")
                icon: muted ? "mic_off" : "mic"
                value: muted ? 0 : (Audio.source?.audio?.volume ?? 0)
                iconClickable: true
                iconTooltip: muted ? Translation.tr("Unmute Mic") : Translation.tr("Mute Mic")
                onIconClicked: Audio.toggleMicMute()
                onMoved: value => {
                    if (!Audio.source?.audio)
                        return;
                    Audio.source.audio.volume = value;
                    if (muted && value > 0)
                        Audio.source.audio.muted = false;
                }
            }

            Row4 {
                visible: root.audio

                AndroidOsdPanelToggle {
                    icon: Config.options.sounds.monoAudio ? "hearing_disabled" : "surround_sound"
                    label: Translation.tr("Mono")
                    toggled: Config.options.sounds.monoAudio
                    onClicked: MonoAudioService.toggle()
                }
                AndroidOsdPanelToggle {
                    visible: EasyEffects.available
                    icon: "graphic_eq"
                    label: Translation.tr("EasyEffects")
                    toggled: EasyEffects.active
                    onClicked: EasyEffects.toggle()
                }
                AndroidOsdPanelToggle {
                    icon: "music_cast"
                    label: Translation.tr("Recognize music")
                    toggled: SongRec.running
                    onClicked: SongRec.toggleRunning()
                }
            }

            // ── Display ───────────────────────────────────────────────────────────
            AndroidOsdPanelSlider {
                visible: !root.audio
                label: Translation.tr("Brightness")
                icon: "brightness_high"
                value: root.osd.brightnessMonitor?.brightness ?? 0.5
                onMoved: value => root.osd.brightnessMonitor?.setBrightness(value)
            }

            AndroidOsdPanelSlider {
                visible: !root.audio
                label: Translation.tr("Gamma")
                icon: "wb_twilight"
                value: root.osd.gammaFraction
                valueText: `${Math.round(Hyprsunset.gamma)}%`
                iconClickable: true
                iconTooltip: Hyprsunset.gamma === 100 ? Translation.tr("Low Gamma") : Translation.tr("Normal Gamma")
                onIconClicked: Hyprsunset.setGamma(Hyprsunset.gamma === 100 ? Hyprsunset.gammaLowerLimit : 100)
                onMoved: value => root.osd.setGammaFraction(value)
            }

            AndroidOsdPanelSlider {
                visible: !root.audio
                readonly property real warmest: 1000
                readonly property real coolest: 6000
                label: Translation.tr("Nightlight")
                icon: "wb_iridescent"
                value: (Config.options.light.night.colorTemperature - warmest) / (coolest - warmest)
                valueText: `${Config.options.light.night.colorTemperature} K`
                onMoved: value => {
                    const kelvin = Math.round((warmest + value * (coolest - warmest)) / 50) * 50;
                    Config.options.light.night.colorTemperature = kelvin;
                    if (kelvin >= coolest)
                        Hyprsunset.disableTemperature();
                    else
                        Hyprsunset.enableTemperature();
                }
            }

            AndroidOsdPanelSlider {
                visible: !root.audio && KeyboardBacklight.available
                label: Translation.tr("Keyboard backlight")
                icon: "keyboard"
                value: KeyboardBacklight.percentage / 100
                iconClickable: true
                iconTooltip: KeyboardBacklight.currentValue > 0 ? Translation.tr("Keyboard backlight off") : Translation.tr("Keyboard backlight on")
                onIconClicked: root.osd.setKeyboardFraction(KeyboardBacklight.currentValue > 0 ? 0 : 1)
                onMoved: value => root.osd.setKeyboardFraction(value)
            }

            Row4 {
                visible: !root.audio

                AndroidOsdPanelToggle {
                    icon: "dark_mode"
                    label: Translation.tr("Dark mode")
                    toggled: Appearance.m3colors.darkmode
                    onClicked: toggled ? DarkModeService.disableDarkMode() : DarkModeService.enableDarkMode()
                }
                AndroidOsdPanelToggle {
                    icon: "wb_twilight"
                    label: Translation.tr("Nightlight")
                    toggled: Hyprsunset.temperatureActive
                    onClicked: Hyprsunset.toggleTemperature()
                }
                AndroidOsdPanelToggle {
                    icon: "schedule"
                    label: Translation.tr("Automatic")
                    toggled: Config.options.light.night.automatic
                    onClicked: Config.options.light.night.automatic = !Config.options.light.night.automatic
                }
            }
        }
    }

    // ── Footer ────────────────────────────────────────────────────────────────────
    RowLayout {
        id: footer
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
            margins: AndroidOsdStyle.panelPadding
        }
        height: AndroidOsdStyle.buttonSize

        component FooterButton: RippleButton {
            id: footerButton
            property bool primary: false
            implicitHeight: AndroidOsdStyle.buttonSize
            implicitWidth: footerLabel.implicitWidth + 40
            buttonRadius: AndroidOsdStyle.pill(height)
            colBackground: primary ? Appearance.colors.colPrimary : AndroidOsdStyle.track
            colBackgroundHover: primary ? Appearance.colors.colPrimaryHover : AndroidOsdStyle.hover
            colBackgroundActive: primary ? Appearance.colors.colPrimaryActive : AndroidOsdStyle.press
            contentItem: Item {
                StyledText {
                    id: footerLabel
                    anchors.centerIn: parent
                    text: footerButton.buttonText
                    font.pixelSize: Appearance.font.pixelSize.small
                    font.weight: Font.Medium
                    color: footerButton.primary ? Appearance.colors.colOnPrimary : AndroidOsdStyle.trackContent
                }
            }
        }

        FooterButton {
            buttonText: Translation.tr("Settings")
            onClicked: root.settingsRequested()
        }
        Item {
            Layout.fillWidth: true
        }
        FooterButton {
            primary: true
            buttonText: Translation.tr("Done")
            onClicked: root.closeRequested()
        }
    }
}
