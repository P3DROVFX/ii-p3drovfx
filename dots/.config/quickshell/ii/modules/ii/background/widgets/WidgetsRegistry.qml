pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.services
import qs.modules.common

Singleton {
    id: root

    // The desktop stores each shape separately. Both gallery loaders and
    // the canvas pass styleOverride, even before a preview has an instance.
    function neuralSizes(face, category, icon, name, description) {
        return ["1x1", "2x1", "1x2"].map(size => {
            const key = "neural_dashboard_" + face.toLowerCase() + "_" + size;
            return {
                widgetId: key,
                name: name + " (" + size + ")",
                category, icon, description,
                qmlPath: Qt.resolvedUrl("NeuralDashboardWidget.qml"),
                styleOverride: key,
                tileType: "neural" + face + "Widget",
                columns: size === "2x1" ? 4 : 2,
                rows: size === "1x2" ? 4 : 2,
                configPage: "widgets/DesktopNeuralWidgetConfig.qml"
            };
        });
    }

    // List of built-in widgets
    readonly property var builtinWidgets: [
        {
            "widgetId": "clock_cookie",
            "name": Translation.tr("Cookie Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/CookieClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("A beautiful analog clock with Material You shapes and customization."),
            "configPage": "widgets/DesktopClockWidgetConfig.qml"
        },
        {
            "widgetId": "clock_digital",
            "name": Translation.tr("Digital Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/DigitalClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("A modern, resizable digital clock with date and adaptive alignment."),
            "configPage": "widgets/DesktopDigitalClockConfig.qml"
        },
        {
            "widgetId": "clock_nagasaki",
            "name": Translation.tr("Nagasaki Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/NagasakiClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("A classic Nagasaki styled clock widget."),
            "configPage": "widgets/DesktopNagasakiClockConfig.qml"
        },
        {
            "widgetId": "clock_flex",
            "name": Translation.tr("Flex Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/FlexClock.qml"),
            "icon": "schedule",
            "description": Translation.tr("A 1x1 2x2 grid clock with Google Sans Flex font, checkerboard diagonal colors, and die-cut sticker cutout effect."),
            "configPage": "widgets/DesktopFlexClockConfig.qml"
        },
        {
            "widgetId": "clock_hori",
            "name": Translation.tr("Hori Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/HoriClock.qml"),
            "icon": "schedule",
            "description": Translation.tr("A 1x1 horizontal interlocking clock with HH:MM layout, colon separator, and Google Sans Flex font."),
            "configPage": "widgets/DesktopHoriClockConfig.qml"
        },
        {
            "widgetId": "clock_ios",
            "name": Translation.tr("iOS Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/IosClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("An iOS lock screen styled clock with the date above, SF Pro typography, and the shell-wide 12/24h format."),
            "configPage": "widgets/DesktopIosClockConfig.qml"
        },
        {
            "widgetId": "clock_ios_tile",
            "name": Translation.tr("iOS Tile Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/IosTileClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("An iOS small-widget clock: condensed heavy digits and a minute track that follows the card's rounded outline."),
            "configPage": "widgets/DesktopIosTileClockConfig.qml"
        },
        {
            "widgetId": "clock_ios_analog",
            "name": Translation.tr("iOS Analog Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/IosAnalogClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("An iOS analog widget with an inner dial, bar indices and Apple-style hands."),
            "configPage": "widgets/DesktopIosAnalogClockConfig.qml"
        },
        {
            "widgetId": "clock_california",
            "name": Translation.tr("California Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/CaliforniaClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("Apple Watch California dial in its full-screen cut: Roman and Arabic numerals hugging the card's rounded outline, with an accent second hand."),
            "configPage": "widgets/DesktopCaliforniaClockConfig.qml"
        },
        {
            "widgetId": "clock_nothing",
            "name": Translation.tr("Nothing Digital Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/NothingDigitalClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("A 1x1 Nothing OS styled digital clock widget with Ndot dot-matrix typography, stacked hours/minutes, AM/PM chip, and date."),
            "configPage": "widgets/DesktopNothingClockConfig.qml"
        },
        {
            "widgetId": "nothing_wheel_clock",
            "name": Translation.tr("Nothing Wheel Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/NothingWheelClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("NothingOS style clock widget with date header, big hours, 3-dot indicator, and minute wheel."),
            "configPage": "widgets/DesktopNothingWheelClockConfig.qml"
        },
        {
            "widgetId": "nagasaki_text",
            "name": Translation.tr("Nagasaki Text Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/NagasakiTextClock.qml"),
            "icon": "schedule",
            "description": Translation.tr("A minimal 1x1 clock displaying time in Nagasaki font with solid color text."),
            "configPage": "widgets/DesktopNagasakiTextClockConfig.qml"
        },
        {
            "widgetId": "clock_word",
            "name": Translation.tr("Word Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/WordClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("A 1x1 textual clock with the hour and minute written in words."),
            "configPage": "widgets/DesktopWordClockConfig.qml"
        },
        {
            "widgetId": "clock_dial",
            "name": Translation.tr("Dial Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/DialClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("A beautiful analog clock with tick marks and capsule hands."),
            "configPage": "widgets/DesktopDialClockConfig.qml"
        },
        {
            "widgetId": "clock_wearos",
            "name": Translation.tr("WearOS Clock (Watch)"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/WearOSClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("A circular analog clock widget styled like a Wear OS watch face."),
            "configPage": "widgets/DesktopWearOSClockWidgetConfig.qml"
        },
        {
            "widgetId": "wearos_arc_clock",
            "name": Translation.tr("WearOS Arc Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/WearOSArcClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("A circular 1x1 clock inspired by Wear OS with customizable arc gauges, date-minutes vertical capsule selector, calendar/to-do bottom text, and premium glass reflections."),
            "configPage": "widgets/DesktopWearOSArcClockConfig.qml"
        },
        {
            "widgetId": "concentric_clock",
            "name": Translation.tr("Concentric Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/ConcentricClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("A Pixel Watch-inspired concentric dial clock with modular complications and interactive customization."),
            "configPage": "widgets/DesktopConcentricClockConfig.qml"
        },
        {
            "widgetId": "month_clock",
            "name": Translation.tr("Month Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/MonthClockWidget.qml"),
            "icon": "calendar_month",
            "description": Translation.tr("A three-ring calendar dial showing months, days, and weekdays with pill indicators for today."),
            "configPage": "widgets/DesktopMonthClockConfig.qml"
        },
        {
            "widgetId": "scallop_dot_clock",
            "name": Translation.tr("Scallop Dot Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/ScallopDotClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("An organic Material You scallop clock face with discrete 5-minute apex minute bubbles and hour indicators."),
            "configPage": "widgets/DesktopScallopDotClockConfig.qml"
        },
        {
            "widgetId": "scallop_number_clock",
            "name": Translation.tr("Scallop Number Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/ScallopNumberClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("A Scallop clock face with outer 5-minute step numbers, inner 1-12 hour numbers, and a center date badge."),
            "configPage": "widgets/DesktopScallopNumberClockConfig.qml"
        },
        {
            "widgetId": "circle_pointer_clock",
            "name": Translation.tr("Circle Pointer Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/CirclePointerClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("A concentric circle clock featuring outer minute step numbers, an intermediate circle with a smooth minute pointer tab, and a central two-digit hour circle."),
            "configPage": "widgets/DesktopCirclePointerClockConfig.qml"
        },
        {
            "widgetId": "triple_ring_clock",
            "name": Translation.tr("Triple Ring Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/TripleRingClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("A concentric disc clock face with three rotating rings for hours, minutes, and seconds, and a fixed 3 o'clock readout pointer arrow."),
            "configPage": "widgets/DesktopTripleRingClockConfig.qml"
        },
        {
            "widgetId": "clock_hour_shape",
            "name": Translation.tr("Hour Shape Clock (1x1)"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/HourShapeClockWidget.qml"),
            "icon": "interests",
            "description": Translation.tr("1x1 card-less clock: every hour has its own shape and the body morphs when the hour turns; the minutes ride a moon on its rim."),
            "configPage": "widgets/DesktopShapeClocksConfig.qml"
        },
        {
            "widgetId": "clock_bloom",
            "name": Translation.tr("Bloom Clock (1x1)"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/BloomClockWidget.qml"),
            "icon": "filter_vintage",
            "description": Translation.tr("1x1 clock that is its own sunny shape: heavy condensed hours over light italic minutes."),
            "configPage": "widgets/DesktopShapeClocksConfig.qml"
        },
        {
            "widgetId": "clock_capsule",
            "name": Translation.tr("Capsule Clock (2x1)"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/CapsuleClockWidget.qml"),
            "icon": "pill",
            "description": Translation.tr("2x1 clock that is its own scalloped capsule, the cookie clock's edge stretched wide, with the time on one line and the date beside it."),
            "configPage": "widgets/DesktopShapeClocksConfig.qml"
        },
        {
            "widgetId": "clock_dome",
            "name": Translation.tr("Dome Clock (2x1)"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/DomeClockWidget.qml"),
            "icon": "clock_loader_60",
            "description": Translation.tr("2x1 clock shaped as a half dial of the day: a hand sweeps from midnight on the left through noon at the top, the time on a pill at its pivot."),
            "configPage": "widgets/DesktopShapeClocksConfig.qml"
        },
        {
            "widgetId": "clock_totem",
            "name": Translation.tr("Totem Clock (1x2)"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/TotemClockWidget.qml"),
            "icon": "view_agenda",
            "description": Translation.tr("1x2 stack of cut-outs: an arch with the hour, a cookie with the minutes leaning out under it, and the date over a row of the week."),
            "configPage": "widgets/DesktopShapeClocksConfig.qml"
        },
        {
            "widgetId": "clock_type_weight",
            "name": Translation.tr("Weight Clock (1x1)"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/WeightClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("1x1 type clock: heavy hours over minutes whose weight follows the hour, from a hairline at :00 to heavy at :59."),
            "configPage": "widgets/DesktopTypeClocksConfig.qml"
        },
        {
            "widgetId": "clock_type_width",
            "name": Translation.tr("Width Clock (2x1)"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/WidthClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("2x1 type clock: the time on one line whose width axis trades from the hours to the minutes as the hour passes."),
            "configPage": "widgets/DesktopTypeClocksConfig.qml"
        },
        {
            "widgetId": "clock_type_stack",
            "name": Translation.tr("Stack Clock (1x2)"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/StackClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("1x2 type clock: the four digits stacked wide with a weight ramp, split by a band with the day."),
            "configPage": "widgets/DesktopTypeClocksConfig.qml"
        },
        {
            "widgetId": "clock_neural",
            "name": Translation.tr("Neural Clock (2x1)"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/NeuralClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("2x1 Neural Expressive Bento clock with a glowing stacked time monolith on the left and giant M3E calendar & status capsule on the right."),
            "configPage": "widgets/DesktopNeuralClockConfig.qml"
        },
        {
            "widgetId": "clock_neural_tall",
            "name": Translation.tr("Neural Clock (1x2)"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/NeuralTallClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("1x2 Neural Expressive clock with a lit date slab, oversized interlocking digits and a glowing status capsule."),
            "configPage": "widgets/DesktopNeuralTallClockConfig.qml"
        },
        {
            "widgetId": "clock_numeral",
            "name": Translation.tr("Numeral Clock (1x1)"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/NumeralClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("1x1 analog clock without an hour hand: the numerals are the dial, heavy and large near the hour, hairline far from it."),
            "configPage": "widgets/DesktopAnalogClocksConfig.qml"
        },
        {
            "widgetId": "clock_duo",
            "name": Translation.tr("Duo Clock (2x1)"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/DuoClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("2x1 analog clock with two sub-dials: hours on a cookie with a thick hand, minutes on a wavy progress ring."),
            "configPage": "widgets/DesktopAnalogClocksConfig.qml"
        },
        {
            "widgetId": "grid_card_clock",
            "name": Translation.tr("Grid Card Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/GridCardClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("A stylized background clock with vertically stretched typography based on Material 3 cards.")
        },
        {
            "widgetId": "clock_expressive_card",
            "name": Translation.tr("Expressive Card Clock"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/ExpressiveCardClockWidget.qml"),
            "icon": "schedule",
            "description": Translation.tr("A 1x1 clock with big time, month/day, temp & weather icon and expressive background.")
        },
        {
            "widgetId": "circular_media",
            "name": Translation.tr("Circular Media (Watch)"),
            "category": "Media",
            "qmlPath": Qt.resolvedUrl("media/CircularMediaWidget.qml"),
            "icon": "play_circle",
            "description": Translation.tr("Circular media player widget styled like a smartwatch interface."),
            "configPage": "widgets/DesktopCircularMediaWidgetConfig.qml"
        },
        {
            "widgetId": "media_circular",
            "name": Translation.tr("Circular Media"),
            "category": "Media",
            "qmlPath": Qt.resolvedUrl("media/MediaWidget.qml"),
            "icon": "play_circle",
            "description": Translation.tr("Circular media player widget with album art support."),
            "configPage": "widgets/DesktopMediaWidgetConfig.qml"
        },
        {
            "widgetId": "media_expressive",
            "name": Translation.tr("Expressive Media"),
            "category": "Media",
            "qmlPath": Qt.resolvedUrl("media/ExpressiveMediaWidget.qml"),
            "icon": "music_note",
            "description": Translation.tr("Expressive and large media player widget with dynamic glow and lyrics."),
            "configPage": "widgets/DesktopExpressiveMediaConfig.qml"
        },
        {
            "widgetId": "media_android",
            "name": Translation.tr("Android Media"),
            "category": "Media",
            "qmlPath": Qt.resolvedUrl("media/AndroidMediaWidget.qml"),
            "icon": "play_circle",
            "description": Translation.tr("Beautiful Android style media player widget with dynamic colors, artwork, lyrics, and visualizer.")
        },
        {
            "widgetId": "media_cd",
            "name": Translation.tr("CD Media 1x1"),
            "category": "Media",
            "qmlPath": Qt.resolvedUrl("media/CdMediaWidget.qml"),
            "icon": "album",
            "description": Translation.tr("1x1 CD media player widget with top cutout album art circle, equalizer icon, song details, and line progress slider."),
            "configPage": "widgets/DesktopCdMediaConfig.qml"
        },
        {
            "widgetId": "nothing_ring_media",
            "name": Translation.tr("Nothing Ring Media 1x1"),
            "category": "Media",
            "qmlPath": Qt.resolvedUrl("media/NothingRingMediaWidget.qml"),
            "icon": "graphic_eq",
            "description": Translation.tr("1x1 Nothing OS style circular progress media widget with empty state support."),
            "configPage": "widgets/DesktopNothingRingMediaConfig.qml"
        },
        {
            "widgetId": "weather_default",
            "name": Translation.tr("Default Weather"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/WeatherWidget.qml"),
            "icon": "cloud",
            "description": Translation.tr("Compact current weather status widget."),
            "configPage": "widgets/DesktopWeatherWidgetConfig.qml"
        },
        {
            "widgetId": "weather_expressive",
            "name": Translation.tr("Expressive Weather"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/ExpressiveWeatherWidget.qml"),
            "icon": "sunny",
            "description": Translation.tr("Detailed and stylized weather card with future forecast."),
            "configPage": "widgets/DesktopWeatherWidgetConfig.qml"
        },
        {
            "widgetId": "weather_forecast",
            "name": Translation.tr("Forecast Weather 2x1"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/WeatherForecast2x1Widget.qml"),
            "icon": "partly_cloudy_day",
            "description": Translation.tr("2x1 layout weather card with hero current weather and 3-day pill forecast."),
            "configPage": "widgets/DesktopWeatherForecastConfig.qml"
        },
        {
            "widgetId": "weather_card",
            "name": Translation.tr("Weather Card 1x1"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/WeatherCard1x1Widget.qml"),
            "icon": "cloud",
            "description": Translation.tr("1x1 layout compact weather card with 3-day list forecast."),
            "configPage": "widgets/DesktopWeatherCardConfig.qml"
        },
        {
            "widgetId": "weather_icon",
            "name": Translation.tr("Weather Icon Shape"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/WeatherIconWidget.qml"),
            "icon": "sunny",
            "description": Translation.tr("1x1 Material Shape cookie weather icon widget."),
            "configPage": "widgets/DesktopWeatherIconConfig.qml"
        },
        {
            "widgetId": "weather_pill",
            "name": Translation.tr("Weather Pill 1x0.5"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/WeatherPillWidget.qml"),
            "icon": "cloud",
            "description": Translation.tr("Compact 1x0.5 weather pill widget."),
            "configPage": "widgets/DesktopWeatherPillConfig.qml"
        },
        {
            "widgetId": "weather_circle",
            "name": Translation.tr("Weather Circle Cookie"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/WeatherCircleWidget.qml"),
            "icon": "sunny",
            "description": Translation.tr("Circular weather widget with inner Cookie12Sided shape."),
            "configPage": "widgets/DesktopWeatherCircleConfig.qml"
        },
        {
            "widgetId": "nothing_weather_circle",
            "name": Translation.tr("Nothing Weather Circle"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/NothingWeatherWidget.qml"),
            "icon": "cloud",
            "description": Translation.tr("NothingOS style dot-matrix circular weather widget."),
            "configPage": "widgets/DesktopNothingWeatherConfig.qml"
        },
        {
            "widgetId": "volume_mute_pill",
            "name": Translation.tr("Volume Mute Pill 1x0.5"),
            "category": "System",
            "qmlPath": Qt.resolvedUrl("system/VolumeMutePillWidget.qml"),
            "icon": "volume_off",
            "description": Translation.tr("1x0.5 system quick toggle pill widget for volume mute."),
            "configPage": "widgets/DesktopVolumeMuteConfig.qml"
        },
        {
            "widgetId": "wifi_pill",
            "name": Translation.tr("Wi-Fi Pill 1x0.5"),
            "category": "System",
            "qmlPath": Qt.resolvedUrl("system/WifiPillWidget.qml"),
            "icon": "wifi",
            "description": Translation.tr("1x0.5 system quick toggle pill widget for Wi-Fi.")
        },
        {
            "widgetId": "bluetooth_pill",
            "name": Translation.tr("Bluetooth Pill 1x0.5"),
            "category": "System",
            "qmlPath": Qt.resolvedUrl("system/BluetoothPillWidget.qml"),
            "icon": "bluetooth",
            "description": Translation.tr("1x0.5 system quick toggle pill widget for Bluetooth.")
        },
        {
            "widgetId": "mic_pill",
            "name": Translation.tr("Microphone Pill 1x0.5"),
            "category": "System",
            "qmlPath": Qt.resolvedUrl("system/MicPillWidget.qml"),
            "icon": "mic",
            "description": Translation.tr("1x0.5 system quick toggle pill widget for microphone mute.")
        },
        {
            "widgetId": "dark_mode_pill",
            "name": Translation.tr("Dark Mode Pill 1x0.5"),
            "category": "System",
            "qmlPath": Qt.resolvedUrl("system/DarkModePillWidget.qml"),
            "icon": "dark_mode",
            "description": Translation.tr("1x0.5 system quick toggle pill widget for Dark Mode.")
        },
        {
            "widgetId": "screen_record_pill",
            "name": Translation.tr("Screen Record Pill 1x0.5"),
            "category": "System",
            "qmlPath": Qt.resolvedUrl("system/ScreenRecordPillWidget.qml"),
            "icon": "videocam",
            "description": Translation.tr("1x0.5 system quick toggle pill widget for screen recording.")
        },
        {
            "widgetId": "easy_effects_pill",
            "name": Translation.tr("EasyEffects Pill 1x0.5"),
            "category": "System",
            "qmlPath": Qt.resolvedUrl("system/EasyEffectsPillWidget.qml"),
            "icon": "graphic_eq",
            "description": Translation.tr("1x0.5 system quick toggle pill widget for EasyEffects.")
        },
        {
            "widgetId": "easyeffects_preset_portrait",
            "name": Translation.tr("EasyEffects Preset (portrait)"),
            "category": "System",
            "qmlPath": Qt.resolvedUrl("system/EasyEffectsPresetWidget.qml"),
            "icon": "graphic_eq",
            "description": Translation.tr("The EasyEffects preset card with a live contour texture: shape, name, effects, and buttons that work. Standing."),
            "configPage": "widgets/DesktopEasyEffectsPresetConfig.qml"
        },
        {
            "widgetId": "easyeffects_preset_landscape",
            "name": Translation.tr("EasyEffects Preset (landscape)"),
            "category": "System",
            "qmlPath": Qt.resolvedUrl("system/EasyEffectsPresetWidget.qml"),
            "icon": "graphic_eq",
            "description": Translation.tr("The EasyEffects preset card with a live contour texture, laid out wide: art on the left, the rest beside it."),
            "configPage": "widgets/DesktopEasyEffectsPresetConfig.qml"
        },
        {
            "widgetId": "weather_typography",
            "name": Translation.tr("Weather Typography"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/WeatherTypographyWidget.qml"),
            "icon": "cloud",
            "description": Translation.tr("Apple-style typography weather card widget."),
            "configPage": "widgets/DesktopWeatherTypographyConfig.qml"
        },
        {
            "widgetId": "weather_hourly",
            "name": Translation.tr("Weather Hourly 2x1"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/WeatherHourly2x1Widget.qml"),
            "icon": "sunny",
            "description": Translation.tr("2x1 weather card with hourly forecast and multi-day list."),
            "configPage": "widgets/DesktopWeatherHourlyConfig.qml"
        },
        {
            "widgetId": "weather_neural",
            "name": Translation.tr("Neural Weather (2x1)"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/NeuralWeatherWidget.qml"),
            "icon": "partly_cloudy_day",
            "description": Translation.tr("2x1 weather right now: big temperature, condition shape and glowing pills with feels-like, humidity and wind."),
            "configPage": "widgets/DesktopNeuralWeatherConfig.qml"
        },
        {
            "widgetId": "weather_neural_square",
            "name": Translation.tr("Neural Weather (1x1)"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/NeuralSquareWeatherWidget.qml"),
            "icon": "partly_cloudy_day",
            "description": Translation.tr("1x1 weather right now: condition and city over a glowing slab with the temperature."),
            "configPage": "widgets/DesktopNeuralSquareWeatherConfig.qml"
        },
        {
            "widgetId": "weather_monolith",
            "name": Translation.tr("Weather Monolith"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/WeatherMonolithWidget.qml"),
            "icon": "partly_cloudy_day",
            "description": Translation.tr("1x1 weather card where the temperature is the card: tall condensed square-cut digits, the sky in a slanted light line and its shape in the corner."),
            "configPage": "widgets/DesktopExpressiveWeatherConfig.qml"
        },
        {
            "widgetId": "weather_daylight",
            "name": Translation.tr("Weather Daylight"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/WeatherDaylightWidget.qml"),
            "icon": "partly_cloudy_day",
            "description": Translation.tr("2x1 weather card with the day as an arc from sunrise to sunset and the sun (or the moon) at this minute's point on it."),
            "configPage": "widgets/DesktopExpressiveWeatherConfig.qml"
        },
        {
            "widgetId": "weather_ranges",
            "name": Translation.tr("Weather Ranges"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/WeatherRangesWidget.qml"),
            "icon": "partly_cloudy_day",
            "description": Translation.tr("1x2 weather card: now in an accent block, then five days as low-to-high bars on a scale shared by the week."),
            "configPage": "widgets/DesktopExpressiveWeatherConfig.qml"
        },
        {
            "widgetId": "weather_ribbon",
            "name": Translation.tr("Weather Ribbon"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/WeatherRibbonWidget.qml"),
            "icon": "partly_cloudy_day",
            "description": Translation.tr("2x1 weather card with the next hours drawn as a temperature ridge, hairline and heavy type in contrast above it."),
            "configPage": "widgets/DesktopExpressiveWeatherConfig.qml"
        },
        {
            "widgetId": "weather_collage",
            "name": Translation.tr("Weather Collage"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/WeatherCollageWidget.qml"),
            "icon": "partly_cloudy_day",
            "description": Translation.tr("1x1 weather collage of overlapping shapes: the sky with the temperature, humidity, wind pointing downwind and UV."),
            "configPage": "widgets/DesktopExpressiveWeatherConfig.qml"
        },
        {
            "widgetId": "weather_pattern",
            "name": Translation.tr("Weather Pattern"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/WeatherPatternWidget.qml"),
            "icon": "partly_cloudy_day",
            "description": Translation.tr("1x1 minimal weather: the sky as a halftone of dots, streaks or specks drawn by the condition, and only the temperature."),
            "configPage": "widgets/DesktopExpressiveWeatherConfig.qml"
        },
        {
            "widgetId": "weather_silhouette",
            "name": Translation.tr("Weather Silhouette"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/WeatherSilhouetteWidget.qml"),
            "icon": "partly_cloudy_day",
            "description": Translation.tr("1x2 minimal weather: the next two days as stacked pills as wide as they are warm, coloured by their sky."),
            "configPage": "widgets/DesktopExpressiveWeatherConfig.qml"
        },
        {
            "widgetId": "weather_strip",
            "name": Translation.tr("Weather Strip"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/WeatherStripWidget.qml"),
            "icon": "partly_cloudy_day",
            "description": Translation.tr("2x1 five-day forecast in columns, each day's sky shape floating at the height of its high."),
            "configPage": "widgets/DesktopExpressiveWeatherConfig.qml"
        },
        {
            "widgetId": "weather_dial",
            "name": Translation.tr("Weather Dial"),
            "category": "Weather",
            "qmlPath": Qt.resolvedUrl("weather/WeatherDialWidget.qml"),
            "icon": "partly_cloudy_day",
            "description": Translation.tr("1x1 forecast of the next 24 hours on a 24-hour face: segments coloured by the sky and as thick as they are warm."),
            "configPage": "widgets/DesktopExpressiveWeatherConfig.qml"
        },
        {
            "widgetId": "date_default",
            "name": Translation.tr("Date Card"),
            "category": "Date",
            "qmlPath": Qt.resolvedUrl("DateWidget/DateWidget.qml"),
            "icon": "calendar_today",
            "description": Translation.tr("A simple card showing current month and day."),
            "configPage": "widgets/DateDesktopWidgetConfig.qml"
        },
        {
            "widgetId": "calendar_minimal",
            "name": Translation.tr("Calendar Minimal 1x1"),
            "category": "Date",
            "qmlPath": Qt.resolvedUrl("DateWidget/CalendarMinimalWidget.qml"),
            "icon": "calendar_month",
            "description": Translation.tr("A clean 1x1 calendar widget with weekday, day number, and month name."),
            "configPage": "widgets/DesktopCalendarMinimalWidgetConfig.qml"
        },
        {
            "widgetId": "calendar_grid",
            "name": Translation.tr("Calendar Month Grid 2x1"),
            "category": "Date",
            "qmlPath": Qt.resolvedUrl("DateWidget/CalendarGrid2x1Widget.qml"),
            "icon": "calendar_month",
            "description": Translation.tr("A 2x1 calendar widget with date hero on left and full month grid on right."),
            "configPage": "widgets/DesktopCalendarGrid2x1Config.qml"
        },
        {
            "widgetId": "calendar_agenda",
            "name": Translation.tr("Calendar Agenda 1x1"),
            "category": "Date",
            "qmlPath": Qt.resolvedUrl("DateWidget/CalendarAgendaWidget.qml"),
            "icon": "event",
            "description": Translation.tr("A 1x1 agenda calendar widget displaying week strip, khal events list, and bottom vertical fade."),
            "configPage": "widgets/DesktopCalendarAgendaConfig.qml"
        },
        {
            "widgetId": "calendar_next_event",
            "name": Translation.tr("Calendar Next Event 2x1"),
            "category": "Date",
            "qmlPath": Qt.resolvedUrl("DateWidget/CalendarNextEventWidget.qml"),
            "icon": "event",
            "description": Translation.tr("A 2x1 calendar widget with day info, time until next event, event cards, and IPC floating add button."),
            "configPage": "widgets/DesktopCalendarNextEventConfig.qml"
        },
        {
            "widgetId": "calendar_pill",
            "name": Translation.tr("Calendar Pill 1x0.5"),
            "category": "Date",
            "qmlPath": Qt.resolvedUrl("DateWidget/CalendarPillWidget.qml"),
            "icon": "calendar_today",
            "description": Translation.tr("A 1x0.5 compact pill calendar widget displaying weekday name and day number in colPrimary circle."),
            "configPage": "widgets/DesktopCalendarPillConfig.qml"
        },
        {
            "widgetId": "calendar_neural",
            "name": Translation.tr("Neural Calendar (2x1)"),
            "category": "Date",
            "qmlPath": Qt.resolvedUrl("DateWidget/NeuralCalendarWidget.qml"),
            "icon": "calendar_month",
            "description": Translation.tr("2x1 calendar: weekday title, next event and this week as glowing capsules."),
            "configPage": "widgets/DesktopNeuralCalendarConfig.qml"
        },
        {
            "widgetId": "calendar_neural_square",
            "name": Translation.tr("Neural Calendar (1x1)"),
            "category": "Date",
            "qmlPath": Qt.resolvedUrl("DateWidget/NeuralSquareCalendarWidget.qml"),
            "icon": "today",
            "description": Translation.tr("1x1 calendar: a huge day of the month over a glowing tile with the next event."),
            "configPage": "widgets/DesktopNeuralSquareCalendarConfig.qml"
        },
        {
            "widgetId": "calendar_date_stack",
            "name": Translation.tr("Date Stack (1x1)"),
            "category": "Date",
            "qmlPath": Qt.resolvedUrl("DateWidget/DateStackWidget.qml"),
            "icon": "today",
            "description": Translation.tr("1x1 date: the day of the month, tall and condensed, on a morphing cookie, with the weekday and a month chip."),
            "configPage": "widgets/DesktopCalendarStylesConfig.qml"
        },
        {
            "widgetId": "calendar_date_banner",
            "name": Translation.tr("Date Banner (2x1)"),
            "category": "Date",
            "qmlPath": Qt.resolvedUrl("DateWidget/DateBannerWidget.qml"),
            "icon": "event_note",
            "description": Translation.tr("2x1 editorial date: the weekday as a headline over a fact sheet with date, week, day of the year and the next event."),
            "configPage": "widgets/DesktopCalendarStylesConfig.qml"
        },
        {
            "widgetId": "calendar_week_strip",
            "name": Translation.tr("Week Strip (2x0.5)"),
            "category": "Date",
            "qmlPath": Qt.resolvedUrl("DateWidget/WeekStripWidget.qml"),
            "icon": "view_week",
            "description": Translation.tr("2x0.5 strip of this week's days as chips, today wide and filled, with event dots."),
            "configPage": "widgets/DesktopCalendarStylesConfig.qml"
        },
        {
            "widgetId": "calendar_week_agenda",
            "name": Translation.tr("Week Agenda (2x2)"),
            "category": "Date",
            "qmlPath": Qt.resolvedUrl("DateWidget/WeekAgendaWidget.qml"),
            "icon": "calendar_view_week",
            "description": Translation.tr("2x2 week agenda: one row per day with a condensed date block and the day's events as chips."),
            "configPage": "widgets/DesktopCalendarStylesConfig.qml"
        },
        {
            "widgetId": "calendar_month_tall",
            "name": Translation.tr("Month Tall (1x2)"),
            "category": "Date",
            "qmlPath": Qt.resolvedUrl("DateWidget/MonthTallWidget.qml"),
            "icon": "calendar_month",
            "description": Translation.tr("1x2 month: the month's name huge on top and the month grid below, today as a sunny shape."),
            "configPage": "widgets/DesktopCalendarStylesConfig.qml"
        },
        {
            "widgetId": "calendar_date_type",
            "name": Translation.tr("Date Type (2x1)"),
            "category": "Date",
            "qmlPath": Qt.resolvedUrl("DateWidget/DateTypeWidget.qml"),
            "icon": "text_fields",
            "description": Translation.tr("2x1 text-only date: the weekday set with a weight and width ramp across its letters, framed by small monospace and italic lines."),
            "configPage": "widgets/DesktopCalendarStylesConfig.qml"
        },
        {
            "widgetId": "calendar_date_shapes",
            "name": Translation.tr("Date Shapes (2x1)"),
            "category": "Date",
            "qmlPath": Qt.resolvedUrl("DateWidget/DateShapesWidget.qml"),
            "icon": "interests",
            "description": Translation.tr("2x1 expressive date: a heavy weekday, the month on a chip, the day on a big shape off the corner and the week as seven little shapes."),
            "configPage": "widgets/DesktopCalendarStylesConfig.qml"
        },
        {
            "widgetId": "calendar_upcoming_3days",
            "name": Translation.tr("Calendar Upcoming 3 Days 1x1"),
            "category": "Date",
            "qmlPath": Qt.resolvedUrl("DateWidget/CalendarUpcoming3DaysWidget.qml"),
            "icon": "calendar_view_day",
            "description": Translation.tr("A 1x1 calendar widget listing events for the next 3 days with (+) add button on current day."),
            "configPage": "widgets/DesktopCalendarUpcoming3DaysConfig.qml"
        },
        {
            "widgetId": "photo",
            "name": Translation.tr("Photo"),
            "category": "Photo",
            "qmlPath": Qt.resolvedUrl("photo/PhotoWidget.qml"),
            "icon": "image",
            "description": Translation.tr("Display a personal photo on your desktop."),
            "configPage": "widgets/DesktopPhotoWidgetConfig.qml"
        },
        {
            "widgetId": "photo_plain_1x1",
            "name": Translation.tr("Plain Photo (1x1)"),
            "category": "Photo",
            "qmlPath": Qt.resolvedUrl("photo/PlainPhoto1x1Widget.qml"),
            "icon": "image",
            "description": Translation.tr("1x1 photo filling a rounded rectangle: no border, no text."),
            "configPage": "widgets/DesktopPlainPhoto1x1Config.qml"
        },
        {
            "widgetId": "photo_plain_2x1",
            "name": Translation.tr("Plain Photo (2x1)"),
            "category": "Photo",
            "qmlPath": Qt.resolvedUrl("photo/PlainPhoto2x1Widget.qml"),
            "icon": "image",
            "description": Translation.tr("2x1 photo filling a rounded rectangle: no border, no text."),
            "configPage": "widgets/DesktopPlainPhoto2x1Config.qml"
        },
        {
            "widgetId": "photo_plain_1x2",
            "name": Translation.tr("Plain Photo (1x2)"),
            "category": "Photo",
            "qmlPath": Qt.resolvedUrl("photo/PlainPhoto1x2Widget.qml"),
            "icon": "image",
            "description": Translation.tr("1x2 photo filling a rounded rectangle: no border, no text."),
            "configPage": "widgets/DesktopPlainPhoto1x2Config.qml"
        },
        {
            "widgetId": "photo_1x1",
            "name": Translation.tr("Photo 1x1"),
            "category": "Photo",
            "qmlPath": Qt.resolvedUrl("photo/Photo1x1Widget.qml"),
            "icon": "image",
            "description": Translation.tr("Compact 1x1 Photo widget masked inside any customizable MaterialShape."),
            "configPage": "widgets/DesktopPhoto1x1Config.qml"
        },
        {
            "widgetId": "photo_weather_2x1",
            "name": Translation.tr("Photo Weather (2x1)"),
            "category": "Photo",
            "qmlPath": Qt.resolvedUrl("photo/PhotoWeather2x1Widget.qml"),
            "icon": "image",
            "description": Translation.tr("2x1 Photo widget with weather condition description, location, temperature, and condition icon."),
            "configPage": "widgets/DesktopPhotoWeather2x1WidgetConfig.qml"
        },
        {
            "widgetId": "photo_pill_2x1",
            "name": Translation.tr("Photo Pill Badge (2x1)"),
            "category": "Photo",
            "qmlPath": Qt.resolvedUrl("photo/PhotoPill2x1Widget.qml"),
            "icon": "image",
            "description": Translation.tr("2x1 Photo widget with border and bottom-left Photos pill badge."),
            "configPage": "widgets/DesktopPhotoPill2x1WidgetConfig.qml"
        },
        {
            "widgetId": "photo_minimal_temp_2x1",
            "name": Translation.tr("Photo Minimal Temp (2x1)"),
            "category": "Photo",
            "qmlPath": Qt.resolvedUrl("photo/PhotoMinimalTemp2x1Widget.qml"),
            "icon": "image",
            "description": Translation.tr("2x1 Photo widget with inner image container and bottom-right temperature badge."),
            "configPage": "widgets/DesktopPhotoMinimalTemp2x1WidgetConfig.qml"
        },
        {
            "widgetId": "bluetooth_battery",
            "name": Translation.tr("Bluetooth Device Battery"),
            "category": "Devices",
            "qmlPath": Qt.resolvedUrl("bluetooth/BluetoothBatteryWidget.qml"),
            "icon": "earbuds",
            "description": Translation.tr("1x1 widget displaying connected Bluetooth earbud battery percentage and visual."),
            "configPage": "widgets/DesktopBluetoothBatteryConfig.qml"
        },
        {
            "widgetId": "bluetooth_headphone",
            "name": Translation.tr("Bluetooth Headphone 1x2"),
            "category": "Devices",
            "qmlPath": Qt.resolvedUrl("bluetooth/BluetoothHeadphoneWidget.qml"),
            "icon": "headphones",
            "description": Translation.tr("1x2 vertical widget displaying full-bleed Bluetooth headphone visual and battery percentage."),
            "configPage": "widgets/DesktopBluetoothHeadphoneConfig.qml"
        },
        {
            "widgetId": "mobile_battery",
            "name": Translation.tr("Mobile Phone Battery"),
            "category": "Devices",
            "qmlPath": Qt.resolvedUrl("bluetooth/MobileBatteryWidget.qml"),
            "icon": "smartphone",
            "description": Translation.tr("1x1 widget displaying the paired phone's battery percentage and 3D device visual."),
            "configPage": "widgets/DesktopMobileBatteryConfig.qml"
        },
        {
            "widgetId": "bluetooth_headphone_cookie",
            "name": Translation.tr("Bluetooth Headphone Cookie"),
            "category": "Devices",
            "qmlPath": Qt.resolvedUrl("bluetooth/BluetoothHeadphoneCookieWidget.qml"),
            "icon": "headphones",
            "description": Translation.tr("1x1 Material Shape Cookie widget displaying Bluetooth headphone depth layered visual and battery percentage."),
            "configPage": "widgets/DesktopBluetoothHeadphoneCookieConfig.qml"
        },
        {
            "widgetId": "bluetooth_fill_cards",
            "name": Translation.tr("Bluetooth Fill Cards"),
            "category": "Devices",
            "qmlPath": Qt.resolvedUrl("bluetooth/BluetoothFillCardsWidget.qml"),
            "icon": "bluetooth",
            "description": Translation.tr("Responsive multi-device cards widget scaling horizontally per connected Bluetooth device with liquid battery fill."),
            "configPage": "widgets/DesktopBluetoothFillCardsConfig.qml"
        },
        {
            "widgetId": "pc_battery_bars",
            "name": Translation.tr("PC Battery Bars"),
            "category": "Devices",
            "qmlPath": Qt.resolvedUrl("bluetooth/PcBatteryBarsWidget.qml"),
            "icon": "battery_charging_full",
            "description": Translation.tr("1x1 PC computer battery widget with 5 height-decreasing level bars and dynamic charging state styling."),
            "configPage": "widgets/DesktopPcBatteryBarsConfig.qml"
        },
        {
            "widgetId": "pc_battery_cable",
            "name": Translation.tr("PC Battery Cable"),
            "category": "Devices",
            "qmlPath": Qt.resolvedUrl("bluetooth/PcBatteryCableWidget.qml"),
            "icon": "power",
            "description": Translation.tr("1x1 PC computer battery widget with custom charger cable plug visual and percentage text."),
            "configPage": "widgets/DesktopPcBatteryCableConfig.qml"
        },
        {
            "widgetId": "devices_battery_list",
            "name": Translation.tr("Connected Devices Battery List (2x1)"),
            "category": "Devices",
            "qmlPath": Qt.resolvedUrl("bluetooth/DevicesBatteryListWidget.qml"),
            "icon": "battery_full",
            "description": Translation.tr("2x1 widget featuring 4 fixed pill slots displaying PC laptop, phone, and Bluetooth device batteries."),
            "configPage": "widgets/DesktopDevicesBatteryListConfig.qml"
        },
        {
            "widgetId": "devices_battery_list_1x1",
            "name": Translation.tr("Connected Devices Battery List (1x1)"),
            "category": "Devices",
            "qmlPath": Qt.resolvedUrl("bluetooth/DevicesBatteryList1x1Widget.qml"),
            "icon": "battery_full",
            "description": Translation.tr("Compact 1x1 widget featuring 4 fixed pill slots displaying PC laptop, phone, and Bluetooth device batteries."),
            "configPage": "widgets/DesktopDevicesBatteryList1x1Config.qml"
        },
        {
            "widgetId": "bluetooth_earbuds_stem",
            "name": Translation.tr("Bluetooth Earbuds Stem"),
            "category": "Devices",
            "qmlPath": Qt.resolvedUrl("bluetooth/BluetoothEarbudsStemWidget.qml"),
            "icon": "earbuds",
            "description": Translation.tr("1x1 audio earbuds widget using stem & cushion dual SVG layers with battery level display."),
            "configPage": "widgets/DesktopBluetoothEarbudsStemConfig.qml"
        },
        {
            "widgetId": "email_inbox",
            "name": Translation.tr("Email Inbox (1x1)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/EmailWidget.qml"),
            "icon": "mail",
            "description": Translation.tr("1x1 email inbox widget displaying latest received emails and quick action button."),
            "configPage": "widgets/DesktopEmailWidgetConfig.qml"
        },
        {
            "widgetId": "email_inbox_2x1",
            "name": Translation.tr("Email Inbox (2x1)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/EmailWidget2x1.qml"),
            "icon": "mail",
            "description": Translation.tr("2x1 wide email inbox widget displaying latest received emails and quick action button."),
            "configPage": "widgets/DesktopEmailWidgetConfig.qml"
        },
        {
            "widgetId": "ai_chat",
            "name": Translation.tr("AI Chat"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/AiChatWidget.qml"),
            "icon": "auto_awesome",
            "description": Translation.tr("1x1 AI assistant widget with spark icon and quick access to AI chat sidebar."),
            "configPage": "widgets/DesktopAiChatConfig.qml"
        },
        {
            "widgetId": "notes_widget",
            "name": Translation.tr("Notes (1x1)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/NotesWidget.qml"),
            "icon": "note_stack",
            "description": Translation.tr("1x1 notes widget with vertical scroll and direct notes editor."),
            "configPage": "widgets/DesktopNotesWidgetConfig.qml"
        },
        {
            "widgetId": "notes_widget_2x1",
            "name": Translation.tr("Notes (2x1)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/NotesWidget2x1.qml"),
            "icon": "note_stack",
            "description": Translation.tr("2x1 wide notes widget with header, vertical scroll, and direct notes editor."),
            "configPage": "widgets/DesktopNotesWidgetConfig.qml"
        },
        {
            "widgetId": "media_poster",
            "name": Translation.tr("Poster Media (1x2)"),
            "category": "Media",
            "qmlPath": Qt.resolvedUrl("media/PosterMediaWidget.qml"),
            "icon": "queue_music",
            "description": Translation.tr("Tall 1x2 player: the cover cut to a Material shape, a big condensed title and a block of chunky transport controls."),
            "configPage": "widgets/DesktopMediaPlayersConfig.qml"
        },
        {
            "widgetId": "media_neural_fade",
            "name": Translation.tr("Neural Fade (2x1)"),
            "category": "Media",
            "qmlPath": Qt.resolvedUrl("media/NeuralFadeMediaWidget.qml"),
            "icon": "album",
            "description": Translation.tr("Album artwork fades into the background beside a bold title and glowing playback controls."),
            "configPage": "widgets/DesktopNeuralFadeConfig.qml"
        },
        {
            "widgetId": "media_neural",
            "name": Translation.tr("Neural Media (2x1)"),
            "category": "Media",
            "qmlPath": Qt.resolvedUrl("media/NeuralMediaWidget.qml"),
            "icon": "graphic_eq",
            "description": Translation.tr("Circular cover, wavy seek bar and playback controls with Neural Expressive lighting."),
            "configPage": "widgets/DesktopNeuralMediaConfig.qml"
        },
        {
            "widgetId": "media_neural_tall",
            "name": Translation.tr("Neural Media (1x2)"),
            "category": "Media",
            "qmlPath": Qt.resolvedUrl("media/NeuralTallMediaWidget.qml"),
            "icon": "music_note",
            "description": Translation.tr("Tall 1x2 player with vertical cover fade, wavy seek bar and glowing Neural Expressive controls."),
            "configPage": "widgets/DesktopNeuralTallConfig.qml"
        },
        {
            "widgetId": "media_neural_square",
            "name": Translation.tr("Neural Media (1x1)"),
            "category": "Media",
            "qmlPath": Qt.resolvedUrl("media/NeuralSquareMediaWidget.qml"),
            "icon": "grid_view",
            "description": Translation.tr("Compact 1x1 Neural Expressive tile with rounded-square cover, corner skip pair, wavy seek line and glowing play pill."),
            "configPage": "widgets/DesktopNeuralSquareConfig.qml"
        },
        {
            "widgetId": "media_deck",
            "name": Translation.tr("Deck Media (2x1)"),
            "category": "Media",
            "qmlPath": Qt.resolvedUrl("media/DeckMediaWidget.qml"),
            "icon": "album",
            "description": Translation.tr("Wide 2x1 player: a cover slab with the player tag, title and artist, an inline wavy seek line and a wide play key."),
            "configPage": "widgets/DesktopMediaPlayersConfig.qml"
        },
        {
            "widgetId": "media_halo",
            "name": Translation.tr("Halo Media (1x1)"),
            "category": "Media",
            "qmlPath": Qt.resolvedUrl("media/HaloMediaWidget.qml"),
            "icon": "motion_photos_on",
            "description": Translation.tr("Square 1x1 player: the cover inside a wavy progress ring that morphs while music plays, with play and next keys."),
            "configPage": "widgets/DesktopMediaPlayersConfig.qml"
        },
        {
            "widgetId": "media_cover",
            "name": Translation.tr("Cover Media (1x2)"),
            "category": "Media",
            "qmlPath": Qt.resolvedUrl("media/CoverMediaWidget.qml"),
            "icon": "photo_album",
            "description": Translation.tr("Tall 1x2 player covered by the album art: a wide expressive title on top and the controls on a blurred band at the bottom."),
            "configPage": "widgets/DesktopMediaPlayersConfig.qml"
        },
        {
            "widgetId": "media_lyrics",
            "name": Translation.tr("Lyrics (2x1)"),
            "category": "Media",
            "qmlPath": Qt.resolvedUrl("media/LyricsMediaWidget.qml"),
            "icon": "lyrics",
            "description": Translation.tr("Card-less 2x1 synced lyrics widget with smooth wave animations, word-by-word karaoke, and three color variants."),
            "configPage": "widgets/DesktopMediaLyricsConfig.qml"
        },
        {
            "widgetId": "compact_media",
            "name": Translation.tr("Compact Media (2x1)"),
            "category": "Media",
            "qmlPath": Qt.resolvedUrl("media/CompactMediaWidget.qml"),
            "icon": "graphic_eq",
            "description": Translation.tr("Minimal 2x1 media widget with three colored sections: track title, play/pause, and skip next."),
            "configPage": "widgets/DesktopCompactMediaConfig.qml"
        },
        {
            "widgetId": "quick_actions",
            "name": Translation.tr("Quick Actions"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/QuickActionsWidget.qml"),
            "icon": "widgets",
            "description": Translation.tr("1x1 quick launch widget with configurable module shortcuts. Bottom buttons are customizable."),
            "configPage": "widgets/DesktopQuickActionsConfig.qml"
        },
        {
            "widgetId": "android_search_bar",
            "name": Translation.tr("Android Search Bar"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/AndroidSearchBarWidget.qml"),
            "icon": "search",
            "description": Translation.tr("0.5x2 Android Pixel search bar with Google logo, inner search pill, and customizable filled action buttons."),
            "configPage": "widgets/DesktopAndroidSearchBarConfig.qml"
        },
        {
            "widgetId": "search_pill",
            "name": Translation.tr("Search Pill"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/SearchPillWidget.qml"),
            "icon": "auto_awesome",
            "description": Translation.tr("Wide search pill with a dynamic sparkle action and three configurable provider buttons."),
            "configPage": "widgets/DesktopSearchPillConfig.qml"
        },
        {
            "widgetId": "converter_2x1",
            "name": Translation.tr("Converter (2x1)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/ConverterWidget.qml"),
            "icon": "swap_horiz",
            "description": Translation.tr("2x1 unit converter: length, weight, temperature, data, area, volume, speed and time, with a connected category group, a typed value and a swap key."),
            "configPage": "widgets/DesktopConverterWidgetConfig.qml"
        },
        {
            "widgetId": "shelf_1x1",
            "name": Translation.tr("Drop Shelf (1x1)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/ShelfWidget1x1.qml"),
            "icon": "shelves",
            "description": Translation.tr("1x1 drop shelf: leave files here mid-drag, then drag the stack into any app. Shares its files with the dock's Shelf."),
            "configPage": "widgets/DesktopShelfWidgetsConfig.qml"
        },
        {
            "widgetId": "shelf_2x1",
            "name": Translation.tr("Drop Shelf (2x1)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/ShelfWidget2x1.qml"),
            "icon": "shelves",
            "description": Translation.tr("2x1 drop shelf: the stack beside a grid of the files, each dragged out on its own. Shares its files with the dock's Shelf."),
            "configPage": "widgets/DesktopShelfWidgetsConfig.qml"
        },
        {
            "widgetId": "shelf_1x2",
            "name": Translation.tr("Drop Shelf (1x2)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/ShelfWidget1x2.qml"),
            "icon": "shelves",
            "description": Translation.tr("1x2 drop shelf: the stack above a list of the files with their names. Shares its files with the dock's Shelf."),
            "configPage": "widgets/DesktopShelfWidgetsConfig.qml"
        },
        {
            "widgetId": "favorites_1x1",
            "name": Translation.tr("Favorites (1x1)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/FavoritesGridWidget.qml"),
            "icon": "bookmarks",
            "description": Translation.tr("1x1 grid of four favorite sites with their icons, the dock's Favorites list. Drop a link on it to add one."),
            "configPage": "widgets/DesktopFavoritesWidgetsConfig.qml"
        },
        {
            "widgetId": "favorites_row",
            "name": Translation.tr("Favorites (1x0.5)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/FavoritesRowWidget.qml"),
            "icon": "bookmarks",
            "description": Translation.tr("1x0.5 row of four favorite sites with their icons, the dock's Favorites list. Drop a link on it to add one."),
            "configPage": "widgets/DesktopFavoritesWidgetsConfig.qml"
        },
        {
            "widgetId": "search_pixel",
            "name": Translation.tr("Pixel Search Bar"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/PixelSearchBarWidget.qml"),
            "icon": "search",
            "description": Translation.tr("2x0.5 Pixel-style search pill with the logo, two keys inside and an accent circle beside it."),
            "configPage": "widgets/DesktopSearchBarsConfig.qml"
        },
        {
            "widgetId": "search_shortcuts",
            "name": Translation.tr("Search with Shortcuts"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/SearchShortcutsWidget.qml"),
            "icon": "manage_search",
            "description": Translation.tr("2x0.5 search bar on a card with an accent key and a row of four shortcut buttons under it."),
            "configPage": "widgets/DesktopSearchBarsConfig.qml"
        },
        {
            "widgetId": "quote",
            "name": Translation.tr("Quote"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/QuoteWidget.qml"),
            "icon": "format_quote",
            "description": Translation.tr("1x1 widget displaying a customizable quote with decorative quote marks."),
            "configPage": "widgets/DesktopQuoteConfig.qml"
        },
        {
            "widgetId": "todo_focus",
            "name": Translation.tr("To-Do Focus (1x1)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("productivity/TodoFocusWidget.qml"),
            "icon": "task_alt",
            "description": Translation.tr("1x1 to-do that shows one open task at a time in big type, with keys to complete it or pass to the next."),
            "configPage": "widgets/DesktopTodoWidgetsConfig.qml"
        },
        {
            "widgetId": "todo_board",
            "name": Translation.tr("To-Do Board (2x1)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("productivity/TodoBoardWidget.qml"),
            "icon": "checklist",
            "description": Translation.tr("2x1 to-do with the open count on a slab and a checkable list with a field to add tasks."),
            "configPage": "widgets/DesktopTodoWidgetsConfig.qml"
        },
        {
            "widgetId": "todo_column",
            "name": Translation.tr("To-Do Column (1x2)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("productivity/TodoColumnWidget.qml"),
            "icon": "list_alt",
            "description": Translation.tr("1x2 to-do list with today's progress as segments, checkable tasks with due days and an add field."),
            "configPage": "widgets/DesktopTodoWidgetsConfig.qml"
        },
        {
            "widgetId": "timer_pomodoro",
            "name": Translation.tr("Pomodoro (1x1)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("productivity/PomodoroWidget.qml"),
            "icon": "timer",
            "description": Translation.tr("1x1 pomodoro with the phase's wavy ring, turning phase shape, cycle dots and start, reset and skip keys."),
            "configPage": "widgets/DesktopTimerWidgetsConfig.qml"
        },
        {
            "widgetId": "timer_stopwatch",
            "name": Translation.tr("Stopwatch (1x1)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("productivity/StopwatchWidget.qml"),
            "icon": "timer_play",
            "description": Translation.tr("1x1 stopwatch with tall digits and a scalloped start key that turns with the elapsed time; lap and reset."),
            "configPage": "widgets/DesktopTimerWidgetsConfig.qml"
        },
        {
            "widgetId": "timer_countdown",
            "name": Translation.tr("Countdown (1x1)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("productivity/CountdownWidget.qml"),
            "icon": "hourglass_bottom",
            "description": Translation.tr("1x1 timer whose card drains like an hourglass, with pause, +1:00 and quick-start presets."),
            "configPage": "widgets/DesktopTimerWidgetsConfig.qml"
        },
        {
            "widgetId": "translator_widget",
            "name": Translation.tr("Translator (1x2)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("productivity/TranslatorWidget.qml"),
            "icon": "translate",
            "description": Translation.tr("1x2 translator with the sidebar's engine: language pair with a swap hinge, typed or pasted text, copy and listen."),
            "configPage": "widgets/DesktopTranslatorWidgetConfig.qml"
        },
        {
            "widgetId": "water_glass",
            "name": Translation.tr("Water Glass (2x1)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("productivity/WaterGlassWidget.qml"),
            "icon": "water_full",
            "description": Translation.tr("2x1 hydration tracker on the Water Reminder's counter: a glass that fills, the week as bars, add and take back."),
            "configPage": "widgets/DesktopWaterGlassConfig.qml"
        },
        {
            "widgetId": "phone_key",
            "name": Translation.tr("Phone Key (1x1)"),
            "category": "Devices",
            "qmlPath": Qt.resolvedUrl("phone/PhoneKeyWidget.qml"),
            "icon": "cast",
            "description": Translation.tr("1x1 phone mirror key (scrcpy) with battery and keys to send a file or the clipboard to the phone."),
            "configPage": "widgets/DesktopPhoneWidgetsConfig.qml"
        },
        {
            "widgetId": "phone_deck",
            "name": Translation.tr("Phone Deck (2x1)"),
            "category": "Devices",
            "qmlPath": Qt.resolvedUrl("phone/PhoneDeckWidget.qml"),
            "icon": "phone_android",
            "description": Translation.tr("2x1 phone card with its picture, battery cells and a button group: mirror, send file, send clipboard."),
            "configPage": "widgets/DesktopPhoneWidgetsConfig.qml"
        },
        {
            "widgetId": "phone_tower",
            "name": Translation.tr("Phone Tower (1x2)"),
            "category": "Devices",
            "qmlPath": Qt.resolvedUrl("phone/PhoneTowerWidget.qml"),
            "icon": "smartphone",
            "description": Translation.tr("1x2 phone at full height with its battery badge and a grouped list: mirror, send file, send clipboard."),
            "configPage": "widgets/DesktopPhoneWidgetsConfig.qml"
        },
        {
            "widgetId": "send_drop",
            "name": Translation.tr("Send (2x1)"),
            "category": "Devices",
            "qmlPath": Qt.resolvedUrl("phone/SendDropWidget.qml"),
            "icon": "send_to_mobile",
            "description": Translation.tr("2x1 drop target that sends files to the phone or over LocalSend to the device you pick."),
            "configPage": "widgets/DesktopPhoneWidgetsConfig.qml"
        },
        {
            "widgetId": "session_grid",
            "name": Translation.tr("Session (1x1)"),
            "category": "System",
            "qmlPath": Qt.resolvedUrl("system/SessionGridWidget.qml"),
            "icon": "power_settings_new",
            "description": Translation.tr("1x1 grid with lock, power off, restart and log out, each asking for a second press."),
            "configPage": "widgets/DesktopSessionGridConfig.qml"
        },
        {
            "widgetId": "water_reminder",
            "name": Translation.tr("Water Reminder"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/WaterReminderWidget.qml"),
            "icon": "water_drop",
            "description": Translation.tr("1x1 hydration tracker widget with a progress track, daily goal, and periodic water reminders."),
            "configPage": "widgets/DesktopWaterReminderConfig.qml"
        },
        {
            "widgetId": "at_a_glance",
            "name": Translation.tr("At a Glance"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/AtAGlanceWidget.qml"),
            "icon": "dashboard",
            "description": Translation.tr("Smartspacer-style At a Glance: ordered Targets and Complications with requirements, paging, pinning and an expanded view."),
            "configPage": "widgets/DesktopAtAGlanceConfig.qml"
        },
        {
            "widgetId": "resource_cpu_pill",
            "name": Translation.tr("CPU Resource Pill"),
            "category": "Resources",
            "qmlPath": Qt.resolvedUrl("utility/CpuPillWidget.qml"),
            "icon": "memory",
            "description": Translation.tr("Capsule pill widget displaying real-time CPU usage percentage, temperature, and progress fill."),
            "configPage": "widgets/DesktopCpuPillConfig.qml"
        },
        {
            "widgetId": "resource_ram_pill",
            "name": Translation.tr("RAM Resource Pill"),
            "category": "Resources",
            "qmlPath": Qt.resolvedUrl("utility/RamPillWidget.qml"),
            "icon": "memory_alt",
            "description": Translation.tr("Capsule pill widget displaying real-time RAM memory usage, GB stats, and progress fill."),
            "configPage": "widgets/DesktopRamPillConfig.qml"
        },
        {
            "widgetId": "resource_disk_pill",
            "name": Translation.tr("Disk Resource Pill"),
            "category": "Resources",
            "qmlPath": Qt.resolvedUrl("utility/DiskPillWidget.qml"),
            "icon": "hard_drive",
            "description": Translation.tr("Capsule pill widget displaying real-time Disk storage usage, GB stats, and progress fill."),
            "configPage": "widgets/DesktopDiskPillConfig.qml"
        },
        {
            "widgetId": "resource_columns",
            "name": Translation.tr("Resource Columns"),
            "category": "Resources",
            "qmlPath": Qt.resolvedUrl("utility/ResourceColumnsWidget.qml"),
            "icon": "bar_chart",
            "description": Translation.tr("Pill bars that fill with each picked metric, its shape riding the fill. Two bars per grid cell, horizontal or vertical."),
            "configPage": "widgets/DesktopResourceStylesConfig.qml"
        },
        {
            "widgetId": "resource_tiles",
            "name": Translation.tr("Resource Tiles"),
            "category": "Resources",
            "qmlPath": Qt.resolvedUrl("utility/ResourceTilesWidget.qml"),
            "icon": "grid_view",
            "description": Translation.tr("One expressive 1x1 tile per picked metric with tall digits, a load-shaped badge and a wavy line, in a row or a column."),
            "configPage": "widgets/DesktopResourceStylesConfig.qml"
        },
        {
            "widgetId": "resource_fill_cards",
            "name": Translation.tr("Resource Fill Cards"),
            "category": "Resources",
            "qmlPath": Qt.resolvedUrl("utility/ResourceFillCardsWidget.qml"),
            "icon": "donut_large",
            "description": Translation.tr("Dynamic 1x1 fill cards widget combining CPU Usage, RAM Memory, and Disk Storage. Scales horizontally or vertically per active toggle (1x1, 2x1, or 3x1)."),
            "configPage": "widgets/DesktopResourceFillCardsConfig.qml"
        },
        {
            "widgetId": "resource_nothing_disk",
            "name": Translation.tr("Nothing Storage Widget"),
            "category": "Resources",
            "qmlPath": Qt.resolvedUrl("utility/NothingDiskWidget.qml"),
            "icon": "hard_drive",
            "description": Translation.tr("Nothing OS styled 1x0.5 storage widget with segmented progress bar and Ndot font."),
            "configPage": ""
        },
        {
            "widgetId": "resource_nothing_cpu",
            "name": Translation.tr("Nothing CPU Widget"),
            "category": "Resources",
            "qmlPath": Qt.resolvedUrl("utility/NothingCpuWidget.qml"),
            "icon": "memory",
            "description": Translation.tr("Nothing OS styled 1x0.5 CPU usage widget with segmented progress bar and Ndot font."),
            "configPage": ""
        },
        {
            "widgetId": "resource_nothing_ram",
            "name": Translation.tr("Nothing RAM Widget"),
            "category": "Resources",
            "qmlPath": Qt.resolvedUrl("utility/NothingRamWidget.qml"),
            "icon": "memory_alt",
            "description": Translation.tr("Nothing OS styled 1x0.5 RAM memory widget with segmented progress bar and Ndot font."),
            "configPage": ""
        },
        {
            "widgetId": "wellbeing_screen_ring",
            "name": Translation.tr("Screen Time"),
            "category": "Wellbeing",
            "qmlPath": Qt.resolvedUrl("wellbeing/ScreenTimeRingWidget.qml"),
            "icon": "donut_large",
            "description": Translation.tr("1x1 ring of today's screen time cut into the apps that took it, the total in the middle."),
            "configPage": "widgets/DesktopWellbeingWidgetsConfig.qml"
        },
        {
            "widgetId": "wellbeing_limits",
            "name": Translation.tr("Daily Limits"),
            "category": "Wellbeing",
            "qmlPath": Qt.resolvedUrl("wellbeing/ScreenTimeLimitsWidget.qml"),
            "icon": "hourglass_top",
            "description": Translation.tr("2x1 time left on each daily limit set in Usage, with bars that warn in the last minutes."),
            "configPage": "widgets/DesktopWellbeingWidgetsConfig.qml"
        },
        {
            "widgetId": "wellbeing_bedtime",
            "name": Translation.tr("Bedtime"),
            "category": "Wellbeing",
            "qmlPath": Qt.resolvedUrl("wellbeing/BedtimeWidget.qml"),
            "icon": "bedtime",
            "description": Translation.tr("2x1 tonight's bedtime with a crescent moon, and the last seven nights hanging early or late from the target line."),
            "configPage": "widgets/DesktopWellbeingWidgetsConfig.qml"
        },
        {
            "widgetId": "wellbeing_vitals",
            "name": Translation.tr("Vitals"),
            "category": "Wellbeing",
            "qmlPath": Qt.resolvedUrl("wellbeing/VitalsWidget.qml"),
            "icon": "ecg_heart",
            "description": Translation.tr("2x1 today's steps against your goal, last night's sleep and its score, and your latest heart rate, from ii Vitals."),
            "configPage": "widgets/DesktopWellbeingWidgetsConfig.qml"
        },
        {
            "widgetId": "wellbeing_break",
            "name": Translation.tr("Take a Break"),
            "category": "Wellbeing",
            "qmlPath": Qt.resolvedUrl("wellbeing/BreakWidget.qml"),
            "icon": "self_improvement",
            "description": Translation.tr("1x1 minutes at the screen since your last pause, filling five cells until it is time for a break."),
            "configPage": "widgets/DesktopWellbeingWidgetsConfig.qml"
        },
        {
            "widgetId": "wellbeing_day",
            "name": Translation.tr("Your Day"),
            "category": "Wellbeing",
            "qmlPath": Qt.resolvedUrl("wellbeing/DayBalanceWidget.qml"),
            "icon": "view_day",
            "description": Translation.tr("1x2 day at a glance: screen time by hour, today against the week, water and tonight's bedtime."),
            "configPage": "widgets/DesktopWellbeingWidgetsConfig.qml"
        },
        {
            "widgetId": "people_birthday",
            "name": Translation.tr("Next Birthday"),
            "category": "People",
            "qmlPath": Qt.resolvedUrl("people/NextBirthdayWidget.qml"),
            "icon": "cake",
            "description": Translation.tr("1x1 whose birthday comes next from your phone's contacts, with their photo and the days to go."),
            "configPage": "widgets/DesktopPeopleWidgetsConfig.qml"
        },
        {
            "widgetId": "people_birthdays",
            "name": Translation.tr("Birthdays"),
            "category": "People",
            "qmlPath": Qt.resolvedUrl("people/BirthdayTimelineWidget.qml"),
            "icon": "timeline",
            "description": Translation.tr("2x1 the next five birthdays on a timeline, each photo as far along as its day."),
            "configPage": "widgets/DesktopPeopleWidgetsConfig.qml"
        },
        {
            "widgetId": "people_holiday",
            "name": Translation.tr("Next Holiday"),
            "category": "People",
            "qmlPath": Qt.resolvedUrl("people/HolidayWidget.qml"),
            "icon": "celebration",
            "description": Translation.tr("1x1 the next public holiday as a tear-off calendar page, with the days to wait."),
            "configPage": "widgets/DesktopPeopleWidgetsConfig.qml"
        },
        {
            "widgetId": "people_countdowns",
            "name": Translation.tr("Countdowns"),
            "category": "People",
            "qmlPath": Qt.resolvedUrl("people/CountdownsWidget.qml"),
            "icon": "event_upcoming",
            "description": Translation.tr("2x1 countdowns to your own dates, once or every year, the nearest with a dot per week left."),
            "configPage": "widgets/DesktopPeopleWidgetsConfig.qml"
        },
        {
            "widgetId": "people_favorites",
            "name": Translation.tr("Favorite People"),
            "category": "People",
            "qmlPath": Qt.resolvedUrl("people/FavoritePeopleWidget.qml"),
            "icon": "group",
            "description": Translation.tr("1x2 your starred contacts as faces: click to call, hover to message, through your phone."),
            "configPage": "widgets/DesktopPeopleWidgetsConfig.qml"
        },
        {
            "widgetId": "home_devices",
            "name": Translation.tr("Home"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/HomeDevicesWidget.qml"),
            "icon": "home_iot_device",
            "description": Translation.tr("1x2 your smart lights as tiles filled to their brightness in their own colour: click to switch, wheel to dim."),
            "configPage": "widgets/DesktopHomeWidgetConfig.qml"
        },
        {
            "widgetId": "github_contributions_2x1",
            "name": Translation.tr("GitHub Contributions (2x1)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("productivity/GithubContributionsWideWidget.qml"),
            "icon": "commit",
            "description": Translation.tr("2x1 horizontal heatmap of your GitHub contributions over the last year, with streaks and theme or GitHub green colors."),
            "configPage": "widgets/DesktopGithubContributionsConfig.qml"
        },
        {
            "widgetId": "github_contributions_1x2",
            "name": Translation.tr("GitHub Contributions (1x2)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("productivity/GithubContributionsTallWidget.qml"),
            "icon": "commit",
            "description": Translation.tr("1x2 vertical heatmap of your GitHub contributions over the last year, with streaks and theme or GitHub green colors."),
            "configPage": "widgets/DesktopGithubContributionsConfig.qml"
        },
        {
            "widgetId": "neural_clock_orbit",
            "name": Translation.tr("Neural Orbit (1x1)"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/NeuralOrbitClockWidget.qml"),
            "icon": "timelapse",
            "description": Translation.tr("The hour in the center and the minutes moving along the dial."),
            "configPage": "widgets/DesktopNeuralWidgetConfig.qml"
        },
        {
            "widgetId": "neural_clock_horizon",
            "name": Translation.tr("Neural Horizon (2x1)"),
            "category": "Clock",
            "qmlPath": Qt.resolvedUrl("clock/NeuralHorizonClockWidget.qml"),
            "icon": "wb_twilight",
            "description": Translation.tr("Follow the day from midnight to midnight and see your next alarm."),
            "configPage": "widgets/DesktopNeuralWidgetConfig.qml"
        },
        {
            "widgetId": "neural_date_year",
            "name": Translation.tr("Neural Year (1x1)"),
            "category": "Date",
            "qmlPath": Qt.resolvedUrl("DateWidget/NeuralYearWidget.qml"),
            "icon": "date_range",
            "description": Translation.tr("Twelve columns show the year unfolding. Choose a month to open it."),
            "configPage": "widgets/DesktopNeuralWidgetConfig.qml"
        },
        {
            "widgetId": "neural_calendar_month",
            "name": Translation.tr("Neural Almanac (1x2)"),
            "category": "Date",
            "qmlPath": Qt.resolvedUrl("DateWidget/NeuralAlmanacWidget.qml"),
            "icon": "calendar_month",
            "description": Translation.tr("Browse months and choose a day to see its agenda."),
            "configPage": "widgets/DesktopNeuralWidgetConfig.qml"
        },
        {
            "widgetId": "neural_devices_levels",
            "name": Translation.tr("Neural Batteries (1x2)"),
            "category": "Devices",
            "qmlPath": Qt.resolvedUrl("bluetooth/NeuralBatteriesWidget.qml"),
            "icon": "battery_charging_full",
            "description": Translation.tr("Battery levels for your computer, phone and connected Bluetooth devices."),
            "configPage": "widgets/DesktopNeuralWidgetConfig.qml"
        },
        {
            "widgetId": "neural_bluetooth_wave",
            "name": Translation.tr("Neural Bluetooth (2x1)"),
            "category": "Devices",
            "qmlPath": Qt.resolvedUrl("bluetooth/NeuralBluetoothWidget.qml"),
            "icon": "bluetooth_connected",
            "description": Translation.tr("Cycle through connected devices and check earbud and case batteries when available."),
            "configPage": "widgets/DesktopNeuralWidgetConfig.qml"
        },
        {
            "widgetId": "neural_water_tide",
            "name": Translation.tr("Neural Tide (1x1)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/NeuralTideWidget.qml"),
            "icon": "water_drop",
            "description": Translation.tr("A water gauge that rises with each glass you log."),
            "configPage": "widgets/DesktopNeuralWidgetConfig.qml"
        },
        {
            "widgetId": "neural_water_petals",
            "name": Translation.tr("Neural Hydration (1x2)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/NeuralHydrationWidget.qml"),
            "icon": "local_florist",
            "description": Translation.tr("A flower for your daily water goal and a seven-day drinking history."),
            "configPage": "widgets/DesktopNeuralWidgetConfig.qml"
        },
        {
            "widgetId": "neural_search",
            "name": Translation.tr("Neural Search (2x1)"),
            "category": "Utility",
            "qmlPath": Qt.resolvedUrl("utility/NeuralSearchWidget.qml"),
            "icon": "search",
            "description": Translation.tr("Launcher search with three shortcuts you can customize."),
            "configPage": "widgets/DesktopNeuralWidgetConfig.qml"
        },
        ...root.neuralSizes("Clock", "Clock", "schedule", Translation.tr("Neural Dial"),
            Translation.tr("Analog hands, digital time and the next alarm.")),
        ...root.neuralSizes("Media", "Media", "album", Translation.tr("Neural Vinyl"),
            Translation.tr("Record sleeve, playback position and player controls.")),
        ...root.neuralSizes("Weather", "Weather", "partly_cloudy_day", Translation.tr("Neural Forecast"),
            Translation.tr("Current conditions and temperature ranges for the next few days.")),
        ...root.neuralSizes("Timer", "Utility", "timer", Translation.tr("Neural Stopwatch"),
            Translation.tr("Record laps, pause and reset the stopwatch.")),
        ...root.neuralSizes("Pomodoro", "Utility", "filter_vintage", Translation.tr("Neural Focus"),
            Translation.tr("A petal for each step of your focus or break.")),
        ...root.neuralSizes("Resources", "Resources", "data_usage", Translation.tr("Neural Rings"),
            Translation.tr("Concentric gauges for CPU, memory, storage and graphics.")),
        ...root.neuralSizes("Sports", "Utility", "scoreboard", Translation.tr("Neural Scoreboard"),
            Translation.tr("Live scores, upcoming games and standings.")),
        ...root.neuralSizes("Calendar", "Date", "date_range", Translation.tr("Neural Week"),
            Translation.tr("Choose a weekday and see the events on your calendar.")),
        ...root.neuralSizes("Countdown", "Utility", "hourglass_top", Translation.tr("Neural Hourglass"),
            Translation.tr("Follow the countdown, pause it or add a minute.")),
    ]

    // Extension widgets from WidgetExtensionManager
    property var extensionWidgets: WidgetExtensionManager.ready ? WidgetExtensionManager.getRegistryEntries() : []

    // Combined list of all available widgets
    readonly property var allWidgets: (builtinWidgets || []).concat(extensionWidgets || [])

    // Some imported layouts use ids outside the built-in catalogue. Resolve
    // them at lookup time so their saved ids and instance positions survive.
    function compatibleWidgetId(widgetId) {
        switch (widgetId) {
        case "end4_media_1x1": return "media_cd";
        case "end4_weather_1x1": return "weather_card";
        case "end4_resources_3x1": return "resource_fill_cards";
        default: return widgetId;
        }
    }

    function getWidgetMetadata(widgetId) {
        let list = allWidgets;
        for (let i = 0; i < list.length; i++) {
            if (list[i].widgetId === widgetId) {
                return list[i];
            }
        }
        const fallback = compatibleWidgetId(widgetId);
        return fallback === widgetId ? null : list.find(meta => meta.widgetId === fallback) ?? null;
    }

    function getQmlPath(widgetId) {
        let meta = getWidgetMetadata(widgetId);
        return meta ? meta.qmlPath : "";
    }

    function getStyleOverride(widgetId) {
        let meta = getWidgetMetadata(widgetId);
        return meta ? meta.styleOverride : undefined;
    }

    Connections {
        target: WidgetExtensionManager
        function onExtensionsChanged() {
            root.extensionWidgets = WidgetExtensionManager.getRegistryEntries();
        }
    }

    // Refresh function kept for external callers that may exist
    function refresh() {
        root.extensionWidgets = WidgetExtensionManager.getRegistryEntries();
    }
}
