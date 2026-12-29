pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.quickToggles.androidStyle.neural
import "../background/widgets/weather/WeatherMood.js" as Mood

NeuralLockTile {
    id: root
    readonly property var current: Weather.data
    readonly property bool night: Mood.isNight(DateTime.clock.date, current?.sunrise, current?.sunset)
    readonly property string family: Mood.family(current?.wCode)
    readonly property real tilt: lifted ? Math.max(-1, Math.min(1, pointer.x * 2 / width - 1)) : 0
    readonly property bool expanded: height >= 160
    readonly property var days: Weather.forecastData ?? []
    readonly property int forecasts: Math.max(0, Math.min(3, days.length - 1, Math.floor((height - 124) / 38)))
    readonly property bool details: forecasts === 0 && expanded && !!(current?.humidity || current?.wind)
    light: Appearance.colors.colPrimary
    Accessible.name: [current?.city, current?.temp, current?.wDesc].filter(Boolean).join(", ")

    ColumnLayout {
        anchors.centerIn: parent
        width: parent.width - 32
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            spacing: root.width < 320 ? 9 : 13
            Item {
                Layout.preferredWidth: Math.round(Math.min(root.width * 0.23, root.height - 22, root.expanded || root.width >= 400 ? 92 : 70))
                Layout.preferredHeight: Layout.preferredWidth
                MaterialShape {
                    anchors.fill: parent
                    shapeString: root.lifted ? Mood.altShapeName(root.family, root.night) : Mood.shapeName(root.family, root.night)
                    color: Appearance.colors.colPrimary
                    rotation: root.tilt * 20
                    Behavior on rotation {
                        enabled: !Appearance.reducedMotion
                        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                    }
                }
                MaterialSymbol {
                    anchors.centerIn: parent
                    anchors.horizontalCenterOffset: root.tilt * parent.width * 0.07
                    text: Mood.nightSymbol(WeatherIcons.getMaterialSymbol(root.current?.wCode ?? 119), root.night)
                    iconSize: Math.round(parent.width * 0.54)
                    fill: 1
                    color: Appearance.colors.colOnPrimary
                }
            }
            TileLabel {
                Layout.preferredWidth: Math.round(root.width * 0.27)
                Layout.preferredHeight: root.expanded || root.width >= 400 && root.height > 90 ? 88 : 62
                display: true
                text: Mood.number(root.current?.temp) + "°"
            }
            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 3
                TileLabel {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.current?.city || Translation.tr("Weather")
                    weight: 730
                    font.pixelSize: root.width >= 400 ? Appearance.font.pixelSize.larger : Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnSurface
                }
                TileLabel {
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    text: root.current?.wDesc ?? ""
                    font.pixelSize: root.width >= 400 ? Appearance.font.pixelSize.small : Appearance.font.pixelSize.smallie
                    visible: text !== ""
                    maximumLineCount: 2
                    wrapMode: Text.WordWrap
                }
            }
        }

        Loader {
            active: root.forecasts > 0
            visible: active
            Layout.fillWidth: true
            Layout.preferredHeight: root.forecasts * 38
            sourceComponent: NeuralForecast {
                days: root.days
                uscs: Weather.useUSCS
                count: root.forecasts
            }
        }
        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            visible: root.details
            spacing: 6
            NeuralPill {
                icon: "humidity_percentage"
                label: root.current?.humidity ?? ""
                visible: label !== ""
            }
            NeuralPill {
                icon: "air"
                label: root.current?.wind ?? ""
                visible: label !== ""
            }
        }
    }
}
