pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "../../../../ii/background/widgets/weather/WeatherMood.js" as Mood

NeuralTile {
    id: root

    readonly property var current: Weather.data
    readonly property var forecast: Weather.forecastData ?? []
    readonly property bool ready: forecast.length > 0
    readonly property bool night: ready && Mood.isNight(DateTime.clock.date, current?.sunrise, current?.sunset)
    readonly property string family: Mood.family(current?.wCode)
    readonly property string temperature: ready ? Mood.number(current?.temp) + "°" : "–"
    readonly property string condition: ready ? current?.wDesc ?? ""
        : Weather.forecastLoading ? Translation.tr("Loading...") : Translation.tr("No data")
    readonly property bool showButton: roomWidth >= 146 && roomHeight >= 70 && (Config.options.weatherApp?.enable ?? true)
    property bool failed: false

    card.lights: Qt.vector4d(0.02, 1.00, 0.61, 0.00)
    tooltipText: ready ? current.city + " · " + current.temp + " · " + condition : Translation.tr("Neural Weather")
    actionName: Translation.tr("Refresh")
    card.busy: live && Weather.manualRefreshPending
    card.outcome: failed ? NeuralCard.Outcome.Failed : NeuralCard.Outcome.Settled
    onActivated: {
        failed = false;
        Weather.refreshManually();
    }
    Connections {
        target: Weather
        enabled: root.live
        function onRefreshFailed() { root.failed = true; }
        function onDataRefreshed() { root.failed = false; }
    }

    readonly property bool strip: roomHeight < 70
    readonly property bool slim: !strip && roomWidth < 132
    readonly property int gap: Math.min(16, Math.max(5, Math.round(shortSide * 0.07)))
    readonly property bool split: !strip && roomWidth >= 333 && forecast.length > 1
    readonly property int forecasts: Math.max(0, Math.min(forecast.length - 1, Math.floor(
        (split ? roomHeight : roomHeight - (slim ? 124 : 138)) / 29)))
    readonly property bool showFacts: ready && (strip ? roomWidth >= 355 : !slim && roomHeight >= 141 && roomWidth >= 156)
    readonly property real fieldWidth: split ? Math.round(roomWidth * 0.54)
        : strip && showFacts ? roomWidth - 190 : roomWidth
    readonly property real fieldHeight: roomHeight - (split || !forecasts ? 0 : (forecastBox.height + gap))
        - (showFacts && !strip ? 32 : 0)

    Item {
        id: sky
        width: root.fieldWidth
        height: root.fieldHeight
        readonly property real mark: Math.floor(Math.min(root.slim ? width * 0.81 : width * 0.38,
            height * (root.slim ? 0.47 : root.strip ? 0.95 : root.showButton ? 0.58 : 0.84)))
        readonly property bool cityFits: root.ready && (root.slim || height >= 64 || width >= 175)
        readonly property bool conditionFits: root.slim ? height >= 148 : height >= 74 || width >= 221
        readonly property bool inline: root.strip && width >= 175
        readonly property real contentWidth: root.slim ? width : width - mark - root.gap

        Item {
            id: emblem
            x: root.slim ? (parent.width - width) / 2 : root.strip ? 0 : parent.width - width
            y: root.slim ? 0 : (parent.height - height) / 2 + (open.visible ? open.height * 0.51 : 0)
            width: sky.mark
            height: width
            readonly property real tilt: root.lifted ? Math.min(1, Math.max(-1, 2 * root.card.hoverPosition.x / Math.max(1, root.card.width) - 1)) : 0

            MaterialShape {
                anchors.fill: parent
                shapeString: root.ready ? root.lifted ? Mood.altShapeName(root.family, root.night)
                    : Mood.shapeName(root.family, root.night) : "Puffy"
                color: Appearance.colors.colPrimary
                rotation: emblem.tilt * 12
                Behavior on rotation {
                    enabled: root.responding
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }
            MaterialSymbol {
                anchors.centerIn: parent
                anchors.horizontalCenterOffset: emblem.tilt * parent.width * 0.06
                text: !root.ready ? "cloud_off" : Mood.nightSymbol(WeatherIcons.getMaterialSymbol(root.current?.wCode), root.night)
                iconSize: Math.max(1, Math.round(parent.width * 0.55))
                fill: 1
                color: Appearance.colors.colOnPrimary
            }
        }

        Item {
            id: summary
            x: root.strip ? sky.mark + root.gap : 0
            y: root.slim ? sky.mark : 0
            width: Math.max(0, sky.contentWidth)
            height: parent.height - y
            readonly property real side: sky.inline ? Math.min(width * 0.47, height * 2.2) : 0

            TileLabel {
                id: city
                x: parent.side
                width: parent.width - x
                height: !visible ? 0 : sky.inline ? (condition.visible ? parent.height / 2 : parent.height)
                    : Math.max(16, Math.min(31, parent.height * 0.23))
                visible: sky.cityFits
                text: root.current?.city ?? ""
                color: Appearance.colors.colPrimary
                weight: 680
                font.pixelSize: Math.min(20, Math.max(11, Math.round(height * 0.64)))
                horizontalAlignment: root.slim ? Text.AlignHCenter : Text.AlignLeft
                fontSizeMode: Text.HorizontalFit
            }
            TileLabel {
                x: 0
                y: sky.inline ? 0 : city.height
                width: sky.inline ? Math.max(0, parent.side - root.gap) : parent.width
                height: sky.inline ? parent.height : Math.max(0, parent.height - city.height - condition.height)
                text: root.temperature
                display: true
                horizontalAlignment: root.slim ? Text.AlignHCenter : Text.AlignLeft
            }
            TileLabel {
                id: condition
                visible: sky.conditionFits
                anchors.bottom: parent.bottom
                x: parent.side
                width: parent.width - x
                height: !visible ? 0 : sky.inline ? parent.height / 2 : Math.max(16, Math.min(36, parent.height * 0.22))
                font.pixelSize: Math.max(10, Math.min(20, Math.round(height * 0.63)))
                horizontalAlignment: root.slim ? Text.AlignHCenter : Text.AlignLeft
                text: root.condition
                fontSizeMode: Text.HorizontalFit
            }
        }
        TileAction {
            id: open
            visible: root.showButton
            x: parent.width - width
            width: Math.max(25, Math.min(37, Math.floor(parent.height * 0.32)))
            height: width
            materialIcon: "north_east"
            iconMotion: NeuralButton.IconMotion.Lean
            label: Translation.tr("Weather")
            onClicked: GlobalStates.openWeatherApp()
        }
    }

    Row {
        id: facts
        visible: root.showFacts
        spacing: 5
        x: root.strip ? parent.width - width : 0
        y: root.strip ? (parent.height - height) / 2 : sky.height + 4
        readonly property real space: root.strip ? 185 : root.fieldWidth
        NeuralPill {
            id: humidity
            width: Math.min(implicitWidth, facts.space * 0.47)
            label: root.current?.humidity ?? ""
            icon: "humidity_percentage"
            accented: true
        }
        NeuralPill {
            width: Math.min(implicitWidth, Math.max(0, facts.space - humidity.width - facts.spacing))
            label: root.current?.wind ?? ""
            icon: facts.space >= 180 ? "air" : ""
        }
    }

    Loader {
        id: forecastBox
        active: root.forecasts > 0
        width: root.split ? parent.width - root.fieldWidth - root.gap : parent.width
        height: Math.min(root.forecasts * 42, root.split ? parent.height
            : Math.max(0, parent.height - (root.slim ? 110 : 127)))
        x: root.split ? parent.width - width : 0
        y: root.split ? (parent.height - height) / 2 : parent.height - height
        sourceComponent: NeuralForecast {
            days: root.forecast
            count: root.forecasts
            uscs: Weather.useUSCS
        }
    }
}
