import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.topLayer.osd
import qs.services
import QtQuick
import QtQuick.Layouts

RowLayout {
    id: root

    property string currentIndicator: "volume"
    property real expandedProgress: 0.0
    property real sliderTrackWidth: 38
    property real displayValue: 0.0
    property real maxLimit: 1.0
    property string currentIcon: "volume_up"
    property bool isLeftPosition: false
    property real buttonWidth: 56
    property real extrasExpandedWidth: 0
    property var rootOsd

    property real osdRowSpacing: 8
    property real osdGroupSpacing: 28
    readonly property bool isDisplayIndicator: currentIndicator === "brightness" || currentIndicator === "gamma"

    layoutDirection: isLeftPosition ? Qt.LeftToRight : Qt.RightToLeft
    spacing: (extrasExpandedWidth > 0 ? osdRowSpacing : 0) * root.expandedProgress

    readonly property bool isDragging: mainVolumeSlider.pressed
        || notificationSoundSlider.pressed
        || micSlider.pressed
        || brightnessSlider.pressed
        || gammaSlider.pressed
        || nightlightSlider.pressed
        || keyboardBacklightSlider.pressed

    // (1) Main Slider — always anchored on the OSD edge, never fades
    StyledVerticalSlider {
        id: mainVolumeSlider
        Layout.fillHeight: true
        Layout.preferredWidth: root.buttonWidth
        configuration: root.sliderTrackWidth

        from: 0
        to: (root.currentIndicator === "volume" || root.currentIndicator === "playerVolume") ? 1.0 : root.maxLimit
        value: root.displayValue
        rawValue: root.displayValue
        materialSymbol: root.currentIcon
        usePercentTooltip: false
        tooltipContent: {
            if (root.currentIndicator === "volume" || root.currentIndicator === "playerVolume")
                return Translation.tr("Volume");
            if (root.currentIndicator === "brightness")
                return Translation.tr("Brightness");
            if (root.currentIndicator === "keyboardBrightness")
                return Translation.tr("Keyboard backlight");
            if (root.currentIndicator === "gamma")
                return Translation.tr("Gamma");
            return "";
        }
        shape: {
            if (root.currentIndicator === "volume")
                return MaterialShape.Shape.Cookie7Sided;
            if (root.currentIndicator === "brightness")
                return MaterialShape.Shape.Burst;
            if (root.currentIndicator === "keyboardBrightness")
                return MaterialShape.Shape.Hexagon;
            return MaterialShape.Shape.Circle;
        }

        onMoved: {
            if (root.rootOsd) {
                root.rootOsd.updateIndicatorValue(value);
                root.rootOsd.triggerOsd();
            }
        }
    }

    // (2) Extra Sliders Container — expands inward from the main slider
    Item {
        id: extrasSliders
        Layout.fillHeight: true
        Layout.preferredWidth: root.extrasExpandedWidth * root.expandedProgress
        visible: root.extrasExpandedWidth > 0 && root.expandedProgress > 0.001
        clip: true

        RowLayout {
            id: extrasLayout
            anchors.left: root.isLeftPosition ? parent.left : undefined
            anchors.right: !root.isLeftPosition ? parent.right : undefined
            height: parent.height
            width: root.extrasExpandedWidth
            layoutDirection: root.isLeftPosition ? Qt.LeftToRight : Qt.RightToLeft
            spacing: root.osdRowSpacing

            // ================== VOLUME INDICATOR EXTRAS ==================
            RowLayout {
                layoutDirection: root.isLeftPosition ? Qt.LeftToRight : Qt.RightToLeft
                spacing: root.osdRowSpacing
                visible: root.currentIndicator === "volume"
                Layout.fillHeight: true

                StyledVerticalSlider {
                    id: notificationSoundSlider
                    Layout.fillHeight: true
                    Layout.preferredWidth: root.buttonWidth
                    configuration: root.sliderTrackWidth

                    from: 0
                    to: 100
                    value: Config.options.sounds.volume
                    rawValue: Config.options.sounds.volume / 100
                    materialSymbol: "notifications"
                    shape: MaterialShape.Shape.Circle
                    usePercentTooltip: false
                    tooltipContent: Translation.tr("System sounds")

                    onMoved: {
                        Config.options.sounds.volume = Math.round(value);
                        if (root.rootOsd) root.rootOsd.triggerOsd();
                    }
                }

                Item {
                    Layout.preferredWidth: Math.max(0, root.osdGroupSpacing - 2 * root.osdRowSpacing)
                    visible: programPlaybackRepeater.count > 0
                }

                Repeater {
                    id: programPlaybackRepeater
                    model: Audio.outputAppNodes

                    delegate: OsdProgramSlider {
                        required property var modelData
                        Layout.fillHeight: true
                        Layout.preferredWidth: root.buttonWidth
                        node: modelData
                    }
                }

                Item {
                    Layout.preferredWidth: Math.max(0, root.osdGroupSpacing - 2 * root.osdRowSpacing)
                }

                StyledVerticalSlider {
                    id: micSlider
                    Layout.fillHeight: true
                    Layout.preferredWidth: root.buttonWidth
                    configuration: root.sliderTrackWidth

                    from: 0
                    to: 100
                    usePercentTooltip: false
                    tooltipContent: Translation.tr("Microphone")
                    value: (Audio.source && Audio.source.audio) ? Math.round(Audio.source.audio.volume * 100) : 0
                    rawValue: (Audio.source && Audio.source.audio) ? Audio.source.audio.volume : 0
                    materialSymbol: (Audio.source && Audio.source.audio && Audio.source.audio.muted) ? "mic_off" : "mic"
                    shape: MaterialShape.Shape.Circle

                    onMoved: {
                        if (Audio.source && Audio.source.audio) {
                            Audio.source.audio.volume = value / 100;
                            if (Audio.source.audio.muted && value > 0) {
                                Audio.source.audio.muted = false;
                            }
                        }
                        if (root.rootOsd) root.rootOsd.triggerOsd();
                    }
                }
            }

            // ================== DISPLAY INDICATOR EXTRAS ==================
            RowLayout {
                layoutDirection: root.isLeftPosition ? Qt.LeftToRight : Qt.RightToLeft
                spacing: root.osdRowSpacing
                visible: root.isDisplayIndicator
                Layout.fillHeight: true

                StyledVerticalSlider {
                    id: brightnessSlider
                    Layout.fillHeight: true
                    Layout.preferredWidth: root.buttonWidth
                    configuration: root.sliderTrackWidth
                    visible: root.currentIndicator === "gamma"

                    from: 0
                    to: 1
                    usePercentTooltip: false
                    tooltipContent: Translation.tr("Brightness")
                    value: {
                        const monitor = Brightness.getTargetMonitor();
                        return monitor ? monitor.brightness : 0.5;
                    }
                    rawValue: value
                    materialSymbol: "brightness_high"
                    shape: MaterialShape.Shape.Burst

                    onMoved: {
                        const monitor = Brightness.getTargetMonitor();
                        if (monitor) {
                            monitor.setBrightness(value);
                        }
                        if (root.rootOsd) root.rootOsd.triggerOsd();
                    }
                }

                StyledVerticalSlider {
                    id: gammaSlider
                    Layout.fillHeight: true
                    Layout.preferredWidth: root.buttonWidth
                    configuration: root.sliderTrackWidth
                    visible: root.currentIndicator === "brightness"

                    from: Hyprsunset.gammaLowerLimit
                    to: 100
                    usePercentTooltip: false
                    tooltipContent: Translation.tr("Gamma")
                    value: Hyprsunset.gamma
                    rawValue: Hyprsunset.gamma / 100
                    materialSymbol: "wb_twilight"
                    shape: MaterialShape.Shape.Circle

                    onMoved: {
                        Hyprsunset.setGamma(Math.round(value));
                        if (root.rootOsd) root.rootOsd.triggerOsd();
                    }
                }

                Item {
                    Layout.preferredWidth: Math.max(0, root.osdGroupSpacing - 2 * root.osdRowSpacing)
                }

                StyledVerticalSlider {
                    id: nightlightSlider
                    Layout.fillHeight: true
                    Layout.preferredWidth: root.buttonWidth
                    configuration: root.sliderTrackWidth

                    from: 1000
                    to: 6000
                    usePercentTooltip: false
                    tooltipContent: Translation.tr("Nightlight")
                    value: Config.options.light.night.colorTemperature
                    rawValue: Config.options.light.night.colorTemperature
                    materialSymbol: "wb_iridescent"
                    shape: MaterialShape.Shape.Circle

                    onMoved: {
                        Config.options.light.night.colorTemperature = Math.round(value);
                        if (Math.round(value) === 6000) {
                            Hyprsunset.disableTemperature();
                        } else {
                            Hyprsunset.enableTemperature();
                        }
                        if (root.rootOsd) root.rootOsd.triggerOsd();
                    }
                }

                Item {
                    Layout.preferredWidth: Math.max(0, root.osdGroupSpacing - 2 * root.osdRowSpacing)
                    visible: KeyboardBacklight.available
                }

                StyledVerticalSlider {
                    id: keyboardBacklightSlider
                    Layout.fillHeight: true
                    Layout.preferredWidth: root.buttonWidth
                    configuration: root.sliderTrackWidth
                    visible: KeyboardBacklight.available

                    from: 0
                    to: 100
                    usePercentTooltip: false
                    tooltipContent: Translation.tr("Keyboard backlight")
                    value: KeyboardBacklight.percentage
                    rawValue: KeyboardBacklight.percentage / 100
                    materialSymbol: "keyboard"
                    shape: MaterialShape.Shape.Hexagon

                    onMoved: {
                        if (KeyboardBacklight.available && KeyboardBacklight.ready) {
                            const step = Math.round(value * KeyboardBacklight.maxValue / 100);
                            KeyboardBacklight.setValue(step);
                        }
                        if (root.rootOsd) root.rootOsd.triggerOsd();
                    }
                }
            }
        }
    }
}
