pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.clock.components
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.weather.components
import "../logic/WeatherLogic.js" as WL

/**
 * Map page: OSM base tiles + optional OpenWeather overlay layers (precipitation, clouds,
 * wind, temp, pressure) when an OpenWeather API key is configured.
 * Max 4x3 tiles of 256 px, sourceSize pinned to 256x256, cache: false so tiles are
 * reclaimed immediately when leaving the page.
 */
WeatherPage {
    id: root

    readonly property var places: WeatherAppService.places ?? []
    readonly property var selectedPlace: {
        for (let i = 0; i < root.places.length; i++) {
            if (root.places[i].id === WeatherAppService.selectedId) return root.places[i];
        }
        return root.places.length > 0 ? root.places[0] : null;
    }

    readonly property string layerId: WeatherAppService.settings?.map?.layer ?? "precipitation_new"
    readonly property real layerOpacity: WeatherAppService.settings?.map?.opacity ?? 0.7
    readonly property int zoom: WeatherAppService.settings?.map?.zoom ?? 6
    readonly property bool overlayEnabled: WeatherAppService.hasKey && !WeatherAppService.authError

    property real panX: 0
    property real panY: 0
    property int tileErrors: 0

    readonly property real centerLat: root.selectedPlace ? Number(root.selectedPlace.lat || 0) : 0
    readonly property real centerLon: root.selectedPlace ? Number(root.selectedPlace.lon || 0) : 0

    // Reset pan when selected place or zoom changes
    onCenterLatChanged: { root.panX = 0; root.panY = 0; root.tileErrors = 0; }
    onCenterLonChanged: { root.panX = 0; root.panY = 0; root.tileErrors = 0; }
    onZoomChanged: { root.panX = 0; root.panY = 0; root.tileErrors = 0; }
    onLayerIdChanged: { root.tileErrors = 0; }

    readonly property var centerTile: WL.tileXY(root.centerLat, root.centerLon, root.zoom)
    // Logical center pixel in world space (256 px per tile)
    readonly property real worldCenterX: root.centerTile.xFloat * 256 - root.panX
    readonly property real worldCenterY: root.centerTile.yFloat * 256 - root.panY
    readonly property int baseTileX: Math.floor(root.worldCenterX / 256)
    readonly property int baseTileY: Math.floor(root.worldCenterY / 256)

    // Tile grid covering viewport cleanly (5x3 in wide = 15 tiles, 256x256, cache: false)
    readonly property var tileModel: {
        const out = [];
        const maxN = Math.pow(2, root.zoom);
        const halfCols = Math.min(3, Math.ceil((viewport.width / 2) / 256) + 1);
        const halfRows = Math.min(2, Math.ceil((viewport.height / 2) / 256) + 1);
        for (let dy = -halfRows; dy <= halfRows; dy++) {
            const ty = root.baseTileY + dy;
            if (ty < 0 || ty >= maxN) continue;
            for (let dx = -halfCols; dx <= halfCols; dx++) {
                const rawTx = root.baseTileX + dx;
                const tx = WL.wrapTileX(rawTx, root.zoom);
                out.push({
                    key: root.zoom + "/" + tx + "/" + ty,
                    rawTx: rawTx,
                    tx: tx,
                    ty: ty
                });
            }
        }
        return out;
    }

    readonly property bool isDarkTheme: Appearance.m3colors.darkmode ?? false
    readonly property string baseTileService: root.isDarkTheme
        ? "Canvas/World_Dark_Gray_Base"
        : "Canvas/World_Light_Gray_Base"

    readonly property var layerLegend: {
        const legends = {
            "precipitation_new": {
                title: Translation.tr("Precipitation"),
                unit: "mm/h",
                min: "0", mid: "5", max: "20+",
                c0: "#7dd3fc", c1: "#0284c7", c2: "#7c3aed"
            },
            "clouds_new": {
                title: Translation.tr("Clouds"),
                unit: "%",
                min: "0%", mid: "50%", max: "100%",
                c0: "#e2e8f0", c1: "#94a3b8", c2: "#475569"
            },
            "wind_new": {
                title: Translation.tr("Wind"),
                unit: "m/s",
                min: "0", mid: "15", max: "30+",
                c0: "#86efac", c1: "#eab308", c2: "#dc2626"
            },
            "temp_new": {
                title: Translation.tr("Temperature"),
                unit: "°C",
                min: "-20", mid: "15", max: "40",
                c0: "#38bdf8", c1: "#facc15", c2: "#ef4444"
            },
            "pressure_new": {
                title: Translation.tr("Pressure"),
                unit: "hPa",
                min: "960", mid: "1013", max: "1050",
                c0: "#818cf8", c1: "#34d399", c2: "#f97316"
            }
        };
        return legends[root.layerId] || legends["precipitation_new"];
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: WeatherStyle.tileGap

        // Optional OpenWeather key notice (base map & pins still work!)
        WeatherBanner {
            visible: !WeatherAppService.hasKey
            tone: "tertiary"
            symbol: "key"
            title: Translation.tr("Weather map layers need a free OpenWeather key")
            subtitle: Translation.tr("Base map and saved places work now. Add a free key in Settings to overlay precipitation, clouds, wind, temperature and pressure.")
            actionLabel: Translation.tr("Settings")
            actionSymbol: "settings"
            onActionTriggered: root.settingsRequested()
        }

        WeatherBanner {
            visible: WeatherAppService.hasKey && root.tileErrors >= 6
            tone: "error"
            symbol: "broken_image"
            title: Translation.tr("Map tiles did not load")
            subtitle: Translation.tr("Check your connection or OpenWeather API key in Settings.")
            actionLabel: Translation.tr("Settings")
            actionSymbol: "settings"
            onActionTriggered: root.settingsRequested()
        }

        // Map viewport card
        Rectangle {
            id: viewport
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: WeatherStyle.radiusCard
            color: WeatherStyle.colLayer2
            clip: true

            // Drag to pan
            MouseArea {
                id: panArea
                anchors.fill: parent
                cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                property real lastX: 0
                property real lastY: 0
                onPressed: mouse => {
                    lastX = mouse.x;
                    lastY = mouse.y;
                }
                onPositionChanged: mouse => {
                    if (!pressed) return;
                    root.panX += (mouse.x - lastX);
                    root.panY += (mouse.y - lastY);
                    lastX = mouse.x;
                    lastY = mouse.y;
                }
            }

            // Tile canvas (max 4x3 = 12 tiles, 256x256 each)
            Repeater {
                model: root.tileModel

                delegate: Item {
                    id: tileBox
                    required property var modelData

                    width: 256
                    height: 256
                    x: Math.round(viewport.width / 2 + (modelData.rawTx * 256 - root.worldCenterX))
                    y: Math.round(viewport.height / 2 + (modelData.ty * 256 - root.worldCenterY))

                    // Esri Canvas base tile (clean light/dark map, keyless, {z}/{y}/{x})
                    Image {
                        anchors.fill: parent
                        source: "https://server.arcgisonline.com/ArcGIS/rest/services/" + root.baseTileService + "/MapServer/tile/" + root.zoom + "/" + tileBox.modelData.ty + "/" + tileBox.modelData.tx
                        sourceSize: Qt.size(256, 256)
                        asynchronous: true
                        cache: false
                        fillMode: Image.PreserveAspectCrop
                        onStatusChanged: {
                            if (status === Image.Error) root.tileErrors += 1;
                        }
                    }

                    // OpenWeather overlay tile (only when API key is set)
                    Image {
                        anchors.fill: parent
                        visible: root.overlayEnabled
                        opacity: root.layerOpacity
                        source: root.overlayEnabled
                            ? ("https://tile.openweathermap.org/map/" + root.layerId + "/" + root.zoom + "/" + tileBox.modelData.tx + "/" + tileBox.modelData.ty + ".png?appid=" + encodeURIComponent(WeatherAppService.apiKey))
                            : ""
                        sourceSize: Qt.size(256, 256)
                        asynchronous: true
                        cache: false
                        fillMode: Image.PreserveAspectCrop
                        onStatusChanged: {
                            if (status === Image.Error) root.tileErrors += 1;
                        }
                    }
                }
            }

            // Saved place pins
            Repeater {
                model: root.places

                delegate: Rectangle {
                    id: pin
                    required property var modelData
                    readonly property bool isSel: modelData.id === WeatherAppService.selectedId
                    readonly property var pt: WL.tileXY(modelData.lat, modelData.lon, root.zoom)
                    readonly property real px: viewport.width / 2 + (pt.xFloat * 256 - root.worldCenterX)
                    readonly property real py: viewport.height / 2 + (pt.yFloat * 256 - root.worldCenterY)

                    visible: !(modelData.lat === 0 && modelData.lon === 0)
                        && px > -80 && px < viewport.width + 80
                        && py > -40 && py < viewport.height + 40
                    x: Math.round(px - width / 2)
                    y: Math.round(py - height / 2)
                    implicitHeight: 32
                    implicitWidth: pinRow.implicitWidth + 18
                    radius: WeatherStyle.pill(32)
                    color: isSel ? WeatherStyle.colPrimaryContainer : WeatherStyle.colSheet

                    RowLayout {
                        id: pinRow
                        anchors.centerIn: parent
                        spacing: 5

                        MaterialSymbol {
                            text: pin.modelData.kind === "location" ? "my_location" : "location_on"
                            iconSize: 15
                            fill: 1
                            color: pin.isSel ? WeatherStyle.colOnPrimaryContainer : WeatherStyle.colPrimary
                        }

                        StyledText {
                            text: {
                                const nm = pin.modelData.name || Translation.tr("My location");
                                const t = pin.modelData.light && pin.modelData.light.temp !== null && pin.modelData.light.temp !== undefined
                                    ? (" " + WL.fmtTemp(pin.modelData.light.temp, WeatherAppService.settings?.units?.temp ?? "C", false))
                                    : "";
                                return nm + t;
                            }
                            font.family: WeatherStyle.fontMain
                            font.pixelSize: 12
                            font.weight: Font.Bold
                            color: pin.isSel ? WeatherStyle.colOnPrimaryContainer : WeatherStyle.colOnSurface
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: WeatherAppService.select(pin.modelData.id)
                    }
                }
            }

            // Top-left: Single rounded pill bar containing layer buttons (exact prototype)
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.margins: 14
                implicitWidth: mapLayersSeg.implicitWidth + 10
                implicitHeight: 50
                radius: WeatherStyle.pill(50)
                color: WeatherStyle.colSheet

                WeatherSegmented {
                    id: mapLayersSeg
                    anchors.centerIn: parent
                    segmentHeight: 40
                    currentId: root.layerId
                    iconOnly: viewport.width < 680
                    colUnselected: "transparent"
                    colUnselectedHover: WeatherStyle.colField
                    colOnUnselected: WeatherStyle.colOnSurface
                    items: [
                        { id: "precipitation_new", label: Translation.tr("Rain"),        icon: "rainy" },
                        { id: "clouds_new",        label: Translation.tr("Clouds"),      icon: "cloud" },
                        { id: "temp_new",          label: Translation.tr("Temperature"), icon: "thermostat" },
                        { id: "wind_new",          label: Translation.tr("Wind"),        icon: "air" },
                        { id: "pressure_new",      label: Translation.tr("Pressure"),    icon: "speed" }
                    ]
                    onSelected: id => WeatherAppService.setMap("layer", id)
                }
            }

            // Top-right: Connected zoom controls (52 px) + recenter
            ColumnLayout {
                anchors.top: parent.top
                anchors.right: parent.right
                anchors.margins: 14
                spacing: 3

                RippleButton {
                    implicitWidth: 52
                    implicitHeight: 52
                    topLeftRadius: WeatherStyle.radiusLarge
                    topRightRadius: WeatherStyle.radiusLarge
                    bottomLeftRadius: WeatherStyle.radiusJoin
                    bottomRightRadius: WeatherStyle.radiusJoin
                    colBackground: WeatherStyle.colSheet
                    colBackgroundHover: WeatherStyle.colField
                    enabled: root.zoom < 10
                    opacity: enabled ? 1.0 : 0.45
                    onClicked: WeatherAppService.setMap("zoom", Math.min(10, root.zoom + 1))

                    contentItem: Item {
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "add"
                            iconSize: 22
                            color: WeatherStyle.colOnSurface
                        }
                    }
                    StyledToolTip { text: Translation.tr("Zoom in") }
                }

                RippleButton {
                    implicitWidth: 52
                    implicitHeight: 52
                    topLeftRadius: WeatherStyle.radiusJoin
                    topRightRadius: WeatherStyle.radiusJoin
                    bottomLeftRadius: WeatherStyle.radiusJoin
                    bottomRightRadius: WeatherStyle.radiusJoin
                    colBackground: WeatherStyle.colSheet
                    colBackgroundHover: WeatherStyle.colField
                    enabled: root.zoom > 3
                    opacity: enabled ? 1.0 : 0.45
                    onClicked: WeatherAppService.setMap("zoom", Math.max(3, root.zoom - 1))

                    contentItem: Item {
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "remove"
                            iconSize: 22
                            color: WeatherStyle.colOnSurface
                        }
                    }
                    StyledToolTip { text: Translation.tr("Zoom out") }
                }

                RippleButton {
                    implicitWidth: 52
                    implicitHeight: 52
                    topLeftRadius: WeatherStyle.radiusJoin
                    topRightRadius: WeatherStyle.radiusJoin
                    bottomLeftRadius: WeatherStyle.radiusLarge
                    bottomRightRadius: WeatherStyle.radiusLarge
                    colBackground: WeatherStyle.colSheet
                    colBackgroundHover: WeatherStyle.colField
                    onClicked: { root.panX = 0; root.panY = 0; }

                    contentItem: Item {
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: "my_location"
                            iconSize: 20
                            color: WeatherStyle.colPrimary
                        }
                    }
                    StyledToolTip { text: Translation.tr("Center on place") }
                }
            }

            // Bottom-left: Legend + opacity card in colSheet
            Rectangle {
                anchors.left: parent.left
                anchors.bottom: parent.bottom
                anchors.margins: 14
                implicitWidth: 256
                implicitHeight: legendCol.implicitHeight + 24
                radius: WeatherStyle.radiusLarge
                color: WeatherStyle.colSheet

                ColumnLayout {
                    id: legendCol
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        StyledText {
                            text: root.layerLegend.title
                            font.family: WeatherStyle.fontMain
                            font.pixelSize: 13
                            font.weight: Font.Bold
                            color: WeatherStyle.colOnSurface
                        }
                        Item { Layout.fillWidth: true }
                        StyledText {
                            text: root.layerLegend.unit
                            font.family: WeatherStyle.fontMain
                            font.pixelSize: 11
                            color: WeatherStyle.colSubtext
                        }
                    }

                    // Gradient bar
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 8
                        radius: 4
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: root.layerLegend.c0 }
                            GradientStop { position: 0.5; color: root.layerLegend.c1 }
                            GradientStop { position: 1.0; color: root.layerLegend.c2 }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        StyledText { text: root.layerLegend.min; font.pixelSize: 11; color: WeatherStyle.colSubtext }
                        Item { Layout.fillWidth: true }
                        StyledText { text: root.layerLegend.mid; font.pixelSize: 11; color: WeatherStyle.colSubtext }
                        Item { Layout.fillWidth: true }
                        StyledText { text: root.layerLegend.max; font.pixelSize: 11; color: WeatherStyle.colSubtext }
                    }

                    // Opacity slider
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        visible: root.overlayEnabled

                        StyledText {
                            text: Translation.tr("Layer opacity")
                            font.family: WeatherStyle.fontMain
                            font.pixelSize: 12
                            font.weight: Font.Medium
                            color: WeatherStyle.colOnSurface
                        }

                        StyledSlider {
                            Layout.fillWidth: true
                            from: 0.1
                            to: 1.0
                            stepSize: 0.05
                            value: root.layerOpacity
                            onMoved: WeatherAppService.setMap("opacity", value)
                        }

                        StyledText {
                            Layout.preferredWidth: 32
                            horizontalAlignment: Text.AlignRight
                            text: Math.round(root.layerOpacity * 100) + "%"
                            font.family: WeatherStyle.fontNumbers
                            font.pixelSize: 11
                            font.weight: Font.Bold
                            color: WeatherStyle.colOnSurface
                        }
                    }
                }
            }

            // Bottom-right: Attribution chip
            Rectangle {
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                anchors.margins: 14
                implicitHeight: 28
                implicitWidth: attrTxt.implicitWidth + 18
                radius: WeatherStyle.pill(28)
                color: WeatherStyle.colSheet

                StyledText {
                    id: attrTxt
                    anchors.centerIn: parent
                    text: root.overlayEnabled
                        ? Translation.tr("OpenWeather · © Esri · zoom %1").arg(root.zoom)
                        : Translation.tr("© Esri · zoom %1").arg(root.zoom)
                    font.family: WeatherStyle.fontMain
                    font.pixelSize: 11
                    font.weight: Font.Medium
                    color: WeatherStyle.colSubtext
                }
            }
        }
    }
}
