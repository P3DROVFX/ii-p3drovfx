pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common.widgets
import qs.weather.components
import qs.weather.tiles

/**
 * Overview page ("Overview B" artboard): 10 bento tiles placed on an exact CSS-like
 * uniform grid (6x4 wide, 4-col medium, 2-col compact) driven purely by
 * WeatherStyle.overviewGrid so every column has mathematically identical width.
 */
WeatherPage {
    id: root

    readonly property var bundle: WeatherAppService.selected
    readonly property var settings: WeatherAppService.settings
    readonly property var place: {
        const list = WeatherAppService.places || [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === WeatherAppService.selectedId) return list[i];
        }
        return list.length > 0 ? list[0] : null;
    }

    readonly property string mode: WeatherStyle.gridMode(root.layoutWidth)
    readonly property bool isWide: root.mode === "wide"
    readonly property bool isMedium: root.mode === "medium"
    readonly property bool isCompact: root.mode === "compact"
    readonly property int colCount: root.isWide ? 6 : (root.isMedium ? 4 : 2)
    readonly property int rowCount: root.isWide ? 4 : (root.isMedium ? 6 : 11)
    readonly property real gap: WeatherStyle.tileGap
    readonly property real colW: Math.max(40, (flick.width - (root.colCount - 1) * root.gap) / root.colCount)
    readonly property real rowH: root.isWide
        ? Math.max(110, (flick.height - (root.rowCount - 1) * root.gap) / root.rowCount)
        : (root.isMedium ? WeatherStyle.mediumRowHeight : WeatherStyle.compactRowHeight)
    readonly property bool showSkeleton: WeatherAppService.loading && !root.bundle

    function cellX(c) { return Math.round(c[0] * (root.colW + root.gap)); }
    function cellY(c) { return Math.round(c[1] * (root.rowH + root.gap)); }
    function cellW(c) {
        const x0 = root.cellX(c);
        const x1 = Math.round((c[0] + c[2]) * (root.colW + root.gap) - root.gap);
        return Math.max(40, x1 - x0);
    }
    function cellH(c) {
        const y0 = root.cellY(c);
        const y1 = Math.round((c[1] + c[3]) * (root.rowH + root.gap) - root.gap);
        return Math.max(40, y1 - y0);
    }

    StyledFlickable {
        id: flick
        anchors.fill: parent
        clip: true
        interactive: !root.isWide && contentHeight > height
        contentWidth: width
        contentHeight: root.isWide
            ? height
            : Math.round(root.rowCount * root.rowH + (root.rowCount - 1) * root.gap)

        Item {
            id: grid
            width: flick.width
            height: flick.contentHeight

            // ── Static skeleton placeholders when loading first data ─────
            Repeater {
                model: root.showSkeleton
                    ? ["now", "hourly", "wind", "sun", "days", "humidity", "pressure", "rain", "visibility", "air"]
                    : []

                delegate: Rectangle {
                    required property string modelData
                    readonly property var cell: WeatherStyle.gridCell(modelData, root.mode)

                    x: root.cellX(cell)
                    y: root.cellY(cell)
                    width: root.cellW(cell)
                    height: root.cellH(cell)
                    radius: WeatherStyle.radiusCard
                    color: modelData === "now" ? WeatherStyle.colPrimaryContainer
                        : modelData === "wind" ? WeatherStyle.colSecondaryContainer
                        : modelData === "air" ? WeatherStyle.colTertiaryContainer
                        : WeatherStyle.colLayer1
                    opacity: 0.55
                }
            }

            // ── 10 real tiles (exact 1fr columns & rows) ────────────────
            NowTile {
                visible: !root.showSkeleton
                readonly property var cell: WeatherStyle.gridCell("now", root.mode)
                x: root.cellX(cell); y: root.cellY(cell); width: root.cellW(cell); height: root.cellH(cell)
                bundle: root.bundle
                settings: root.settings
                place: root.place
            }

            HourlyTile {
                visible: !root.showSkeleton
                readonly property var cell: WeatherStyle.gridCell("hourly", root.mode)
                x: root.cellX(cell); y: root.cellY(cell); width: root.cellW(cell); height: root.cellH(cell)
                bundle: root.bundle
                settings: root.settings
                compact: root.isCompact
            }

            WindTile {
                visible: !root.showSkeleton
                readonly property var cell: WeatherStyle.gridCell("wind", root.mode)
                x: root.cellX(cell); y: root.cellY(cell); width: root.cellW(cell); height: root.cellH(cell)
                bundle: root.bundle
                settings: root.settings
            }

            SunTile {
                visible: !root.showSkeleton
                readonly property var cell: WeatherStyle.gridCell("sun", root.mode)
                x: root.cellX(cell); y: root.cellY(cell); width: root.cellW(cell); height: root.cellH(cell)
                bundle: root.bundle
                settings: root.settings
            }

            DaysTile {
                visible: !root.showSkeleton
                readonly property var cell: WeatherStyle.gridCell("days", root.mode)
                x: root.cellX(cell); y: root.cellY(cell); width: root.cellW(cell); height: root.cellH(cell)
                bundle: root.bundle
                settings: root.settings
                horizontal: root.isMedium
                onForecastRequested: root.pageRequested("forecast")
            }

            HumidityTile {
                visible: !root.showSkeleton
                readonly property var cell: WeatherStyle.gridCell("humidity", root.mode)
                x: root.cellX(cell); y: root.cellY(cell); width: root.cellW(cell); height: root.cellH(cell)
                bundle: root.bundle
                settings: root.settings
            }

            PressureTile {
                visible: !root.showSkeleton
                readonly property var cell: WeatherStyle.gridCell("pressure", root.mode)
                x: root.cellX(cell); y: root.cellY(cell); width: root.cellW(cell); height: root.cellH(cell)
                bundle: root.bundle
                settings: root.settings
            }

            RainTile {
                visible: !root.showSkeleton
                readonly property var cell: WeatherStyle.gridCell("rain", root.mode)
                x: root.cellX(cell); y: root.cellY(cell); width: root.cellW(cell); height: root.cellH(cell)
                bundle: root.bundle
                settings: root.settings
            }

            VisibilityTile {
                visible: !root.showSkeleton
                readonly property var cell: WeatherStyle.gridCell("visibility", root.mode)
                x: root.cellX(cell); y: root.cellY(cell); width: root.cellW(cell); height: root.cellH(cell)
                bundle: root.bundle
                settings: root.settings
            }

            AirTile {
                visible: !root.showSkeleton
                readonly property var cell: WeatherStyle.gridCell("air", root.mode)
                x: root.cellX(cell); y: root.cellY(cell); width: root.cellW(cell); height: root.cellH(cell)
                bundle: root.bundle
                settings: root.settings
                onAirRequested: root.pageRequested("air")
            }
        }
    }
}
