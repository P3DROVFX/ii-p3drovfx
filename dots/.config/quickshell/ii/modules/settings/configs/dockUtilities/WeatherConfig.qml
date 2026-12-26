import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets

UtilityConfigPage {
    id: page
    title: Translation.tr("Weather")
    nativeKind: "weather"

    ContentSection {
        title: Translation.tr("Wide widget")
        icon: "partly_cloudy_day"

        ConfigSelectionArray {
            currentValue: Config.options.dock.weatherStyle
            onSelected: newValue => Config.options.dock.weatherStyle = newValue
            options: [
                { displayName: Translation.tr("Now"), icon: "wb_sunny", value: "now" },
                { displayName: Translation.tr("Next hours"), icon: "bar_chart", value: "hours" },
                { displayName: Translation.tr("High and low"), icon: "device_thermostat", value: "range" }
            ]
        }
    }
}
