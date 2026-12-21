import QtQuick
import qs.clock.components

/**
 * Contract between WeatherAppContent and each page (Overview, Forecast, Air, Map,
 * Settings, Empty). Same pattern as VitalsPage.
 */
Item {
    id: root

    property real layoutWidth: root.width
    property bool compact: false
    property ClockSidePanel panels: null
    property real now: Date.now()

    property string pageSubtitle: ""
    property var fab: null

    signal pageRequested(string page)
    signal addPlaceRequested()
    signal settingsRequested()

    function fabTriggered(): void {}

    function handleEscape(): bool {
        return false;
    }

    function handleKey(key: int, modifiers: int): bool {
        return false;
    }
}
