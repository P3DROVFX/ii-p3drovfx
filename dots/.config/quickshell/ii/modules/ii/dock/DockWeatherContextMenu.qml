import QtQuick
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services
import "./widgets"

/** Click menu of the dock's weather widget: refresh, what the wide face shows, its size and settings. */
DockContextMenuBase {
    id: root

    readonly property bool isSquare: root.anchorItem?.square ?? false
    readonly property bool inStack: root.anchorItem?.dockContent?._inWidgetStack("weather") ?? false
    readonly property string style: Config.options.dock.weatherStyle

    function styleEntry(value, icon, text) {
        return { id: value, block: "styles", icon: root.style === value ? "check" : icon, text: text };
    }

    menuId: "dockWeather"
    headerText: `${Weather.data?.temp ?? "--"} · ${root.anchorItem?.weatherDesc ?? ""}`
    headerSubtitle: root.anchorItem?.cityName ?? ""
    headerIcon: Component {
        Image {
            source: `file://${Directories.assetsPath}/icons/weather/${root.anchorItem?.iconFileName ?? "clouds.png"}`
            sourceSize: Qt.size(96, 96)
            fillMode: Image.PreserveAspectFit
            smooth: true
            mipmap: true
        }
    }

    menuGroups: root.menuOpen ? [
        [
            { id: "refresh", icon: "refresh", text: Translation.tr("Refresh") }
        ],
        root.isSquare ? [] : [
            root.styleEntry("now", "wb_sunny", Translation.tr("Now")),
            root.styleEntry("hours", "bar_chart", Translation.tr("Next hours")),
            root.styleEntry("range", "device_thermostat", Translation.tr("High and low"))
        ],
        root.anchorItem?.isVertical || root.inStack ? [] : [
            root.isSquare
                ? { id: "wide", icon: "crop_16_9", text: Translation.tr("Make wide") }
                : { id: "square", icon: "crop_square", text: Translation.tr("Make square") }
        ],
        [
            { id: "settings", icon: "settings", text: Translation.tr("Widget settings") },
            { id: "remove", icon: "remove_circle", text: Translation.tr("Remove from dock"), destructive: true }
        ]
    ].filter(group => group.length > 0) : []

    onActionTriggered: actionId => {
        root.close();
        switch (actionId) {
        case "refresh": Weather.refreshManually(); break;
        case "now":
        case "hours":
        case "range": Config.options.dock.weatherStyle = actionId; break;
        case "square": Config.options.dock.weatherSquare = true; break;
        case "wide": Config.options.dock.weatherSquare = false; break;
        case "settings": GlobalStates.openSettingsPage("dock", "widgets/DockUtilitiesConfig.qml"); break;
        case "remove":
            Config.options.dock.enableWeatherWidget = false;
            Config.options.dock.widgetStackItems = Array.from(Config.options.dock.widgetStackItems ?? []).filter(item => item !== "weather");
            break;
        }
    }
}
