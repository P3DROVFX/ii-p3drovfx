import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.utils
import qs.modules.common.functions
import "./widgets"
import "utilities" as Utility

Item {
    id: root
    readonly property Utility.DockWidgetColors theme: Utility.DockWidgetColors {
        kind: "weather"
        hasCard: !root.bareTemperature
    }
    readonly property string widgetShape: Config.options?.dock?.widgetShapes?.weather ?? ""

    property bool isVertical: false
    readonly property bool square: root.isVertical || (Config.options?.dock?.weatherSquare ?? false)
    readonly property bool bareTemperature: root.square && !(Config.options?.dock?.squareWidgetBackgrounds ?? true)
    property var dockContent: null
    property int delegateIndex: -1

    readonly property real buttonSize: Appearance.sizes.dockButtonSize
    readonly property real dotMargin: root.dockContent?.dotMargin ?? Math.max(1, Math.round((Config.options?.dock.height ?? 60) * 0.2) - 2)
    readonly property real dotMarginV: root.dockContent?.dotMarginV ?? root.dotMargin
    readonly property real slotSize: root.dockContent?.buttonSlotSize ?? (buttonSize + dotMargin * 2)
    readonly property real slotHeight: root.dockContent
        ? (root.isVertical ? root.dockContent.buttonSlotSize : root.dockContent.buttonSlotHeight)
        : (buttonSize + dotMarginV * 2)
    readonly property real fixedSlots: root.square ? 1 : 3
    readonly property real fixedLength: fixedSlots * slotSize

    implicitWidth: root.fixedLength
    implicitHeight: root.isVertical ? root.slotSize : root.slotHeight
    // Magnified with the icons, at the muted share the dock keeps for a widget
    // body: the delegate wrapper grows the slot by exactly the room this scale
    // needs, so the neighbours slide instead of being drawn over.
    readonly property real contentMagnification: root.dockContent ? root.dockContent._getSlotMagScale(root) : 1.0
    scale: root.contentMagnification
    transformOrigin: root.dockContent?.magnificationTransformOrigin ?? Item.Bottom

    // ── Drag overlay (reorder support) ─────────────────────────────────────
    MouseArea {
        id: dragOverlay
        anchors.fill: parent
        z: 10
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton | Qt.BackButton | Qt.ForwardButton
        preventStealing: true
        cursorShape: Qt.PointingHandCursor
        hoverEnabled: true
        property real pressCoord: 0
        property bool dragActive: false

        onEntered: {
            root.weatherHovered = true;
            if (root.dockContent)
                root.dockContent.onButtonEntered(root);
        }
        onExited: {
            root.weatherHovered = false;
            if (root.dockContent)
                root.dockContent.onButtonExited(root);
        }

        onPressed: (event) => {
            if (event.button === Qt.LeftButton) {
                pressCoord = root.isVertical ? event.y : event.x
            }
        }
        onPositionChanged: (event) => {
            if (!pressed || !(event.buttons & Qt.LeftButton)) return
            var cur = root.isVertical ? event.y : event.x
            var dist = Math.abs(cur - pressCoord)
            if (!dragActive && dist > 5 && root.delegateIndex >= 0) {
                dragActive = true
                if (root.dockContent) {
                    root.dockContent.startItemDrag(root.delegateIndex, dragOverlay, event.x, event.y)
                }
            }
            if (dragActive) {
                if (root.dockContent) root.dockContent.moveItemDrag(dragOverlay, event.x, event.y)
            }
        }
        onReleased: (event) => {
            if (dragActive) {
                dragActive = false
                if (root.dockContent) root.dockContent.endItemDrag()
                return
            }
            // The widget has nothing else to do with a click, so either button opens the menu.
            if (event.button === Qt.LeftButton || event.button === Qt.RightButton)
                root.openMenu()
        }
        onCanceled: {
            if (dragActive) {
                dragActive = false
                if (root.dockContent) root.dockContent.cancelDrag()
            }
        }
    }

    DockTooltip {
        id: weatherTooltip
        parentItem: root
        text: root.weatherDesc + " · " + root.cityName
        showTooltip: dragOverlay.containsMouse && !(menuLoader.item?.active ?? false)
        tooltipOffset: -root.dotMargin
    }

    // ── Menu: built on the first click ─────────────────────────────────────
    function openMenu() {
        if (root.dockContent) {
            root.dockContent.buttonHovered = false;
            root.dockContent.lastHoveredButton = null;
        }
        menuLoader.active = true;
        menuLoader.item?.open();
    }
    Loader {
        id: menuLoader
        active: false
        source: active ? Qt.resolvedUrl("DockWeatherContextMenu.qml") : ""
        onLoaded: item.anchorItem = root
    }
    Connections {
        target: menuLoader.item
        ignoreUnknownSignals: true
        function onActiveChanged() {
            if (menuLoader.item?.active)
                root.dockContent?.registerContextMenuOpen?.();
            else
                root.dockContent?.registerContextMenuClose?.();
        }
    }
    // If this widget goes away with its menu open, release the dock.
    Component.onDestruction: {
        if (menuLoader.item?.active)
            root.dockContent?.registerContextMenuClose?.();
    }

    property bool weatherHovered: false

    readonly property string cityName: Weather.data?.city || "Unknown"
    readonly property string weatherDesc: Weather.data?.wDesc || "Unknown"
    readonly property string temperature: (Weather.data?.temp || "--").replace(/[^-0-9]/g, "") + "°"

    function get3DWeatherIconName(wCode) {
        let iconName = Icons.getWeatherIcon(wCode);
        if(!iconName) return "clouds.png";
        switch(iconName) {
            case "clear_day": return "sun.png";
            case "partly_cloudy_day": return "sun-clouds.png";
            case "cloud": 
            case "foggy": return "clouds.png";
            case "rainy": 
            case "weather_hail": return "sun-clouds-rain.png";
            case "thunderstorm": return "lightning.png";
            case "cloudy_snowing":
            case "snowing_heavy":
            case "snowing": return "clouds-snow.png";
            default: return "clouds.png";
        }
    }

    readonly property string iconFileName: get3DWeatherIconName(Weather.data?.wCode)
    readonly property bool isSunny: iconFileName === "sun.png" || iconFileName === "sun-clouds.png"
    readonly property bool isNight: {
        const hour = DateTime.clock.date.getHours();
        return hour >= 18 || hour < 6;
    }

    function getGradientColor(position) {
        return root.bareTemperature ? "transparent" : root.theme.card(weatherColor(position));
    }

    function weatherColor(position) {
        if (root.isSunny) {
            if (root.isNight) {
                return position === 0 ? "#1a2a44" : "#0d1526"; // Dark Night Blue
            }
            return position === 0 ? "#2e8fd3" : "#2764b1"; // Day Blue
        } else {
            if (root.isNight) {
                return position === 0 ? "#37474f" : "#263238"; // Dark Grey
            }
            return position === 0 ? "#a1a1a1" : "#6b6b6b"; // Day Grey
        }
    }
    
    Rectangle {
        id: bgRect
        anchors.fill: parent
        anchors.leftMargin: root.dotMargin
        anchors.rightMargin: root.dotMargin
        anchors.topMargin: root.dotMarginV
        anchors.bottomMargin: root.dotMarginV
        readonly property real wideRadius: (Config.options?.dock?.widgetRadius ?? -1) >= 0 ? Config.options.dock.widgetRadius : (Appearance.rounding.windowRounding + 12)
        // Square, the corner of the utility tiles beside it.
        radius: root.square ? Math.min(wideRadius, (Config.options?.dock?.widgetRadius ?? -1) >= 0 ? root.buttonSize / 2 : Math.round(root.buttonSize * 0.3)) : wideRadius
        clip: true

        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: getGradientColor(0) }
            GradientStop { position: 1.0; color: getGradientColor(1) }
        }

        Utility.DockGlass {
            radius: bgRect.radius
            shown: !root.bareTemperature
        }

        DockWeatherFace {
            anchors.fill: parent
            square: root.square
            showCard: !root.bareTemperature
            style: Config.options?.dock?.weatherStyle ?? "now"
            hovered: root.weatherHovered
            shapeName: root.widgetShape
            iconFile: root.iconFileName
            night: root.isNight
            temperature: root.temperature
            condition: root.weatherDesc
            city: root.cityName
            ink: root.theme.themed ? root.theme.text : root.bareTemperature ? Appearance.colors.colOnSurface : "white"
            // Stronger than a badge: the shape is the forecast.
            plate: root.theme.glass && !root.bareTemperature ? root.theme.tint(ColorUtils.applyAlpha(root.theme.text, 0.26)) : root.theme.plate(root.bareTemperature ? Appearance.colors.colSecondaryContainer : Qt.rgba(1, 1, 1, 0.22))
            plateInk: root.theme.themed ? root.theme.ink(root.theme.text) : root.bareTemperature ? Appearance.colors.colOnSecondaryContainer : "white"
            renderScale: root.dockContent?.magnificationRenderScale ?? 1
        }
    }
}
