pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.background.widgets
import qs.modules.ii.background.widgets.clock
import "WeatherMood.js" as Mood

/*
 * Neural Weather (2x1). The weather right now: the temperature is the title
 * with the city as its tag, the condition reads under it, and three lit pills
 * carry feels-like, humidity and wind. The condition's shape is the artwork on
 * the right. A click refreshes, and the light circles the card until it lands.
 */
NeuralCardWidget {
    id: root

    configEntryName: "weather_neural"
    designWidth: 492

    readonly property bool showCity: root.options?.showCity ?? true
    readonly property var current: Weather.data
    // The service raises forecastLoading on every refetch; what is already on
    // screen stays there meanwhile.
    readonly property bool ready: (Weather.forecastData ?? []).length > 0
    readonly property bool night: Mood.isNight(DateTime.clock.date, root.current?.sunrise, root.current?.sunset)
    readonly property string fam: Mood.family(root.current?.wCode ?? 113)

    // -- Geometry (design units) --
    readonly property real padding: 26
    readonly property real artSize: 136
    readonly property real pillHeight: 54

    neuralCard.busy: Weather.manualRefreshPending
    onCardTapped: Weather.refreshManually()

    Text {
        id: temperature
        x: root.padding - 4
        y: 2
        text: root.ready ? Mood.number(root.current?.temp) : "--"
        textFormat: Text.PlainText
        color: root.colText
        font.family: Appearance.font.family.title
        font.pixelSize: 108
        font.variableAxes: root.titleAxes(900, 118)
        renderType: Text.QtRendering
    }

    Text {
        id: degree
        visible: root.ready
        anchors.left: temperature.right
        y: 12
        text: "°"
        textFormat: Text.PlainText
        color: root.colAccent
        font.family: Appearance.font.family.title
        font.pixelSize: 72
        font.variableAxes: root.titleAxes(760, 100)
        renderType: Text.QtRendering
    }

    NeuralPill {
        id: cityPill
        // A wide temperature leaves no readable room for the name; it goes
        // beside the condition then.
        readonly property real room: art.x - x - 12
        readonly property bool fits: cityPill.room >= 96
        anchors.left: degree.right
        anchors.leftMargin: 6
        y: 30
        width: Math.min(implicitWidth, cityPill.room)
        visible: root.showCity && root.ready && cityPill.fits
        label: root.current?.city ?? ""
        icon: "location_on"
        foreground: root.colTag
        color: Qt.alpha(root.colTag, 0.16)
    }

    StyledText {
        id: condition
        x: root.padding
        y: 121
        width: Math.min(implicitWidth, art.x - x - 12)
        elide: Text.ElideRight
        text: root.ready ? (root.current?.wDesc ?? "") : (Weather.forecastLoading ? Translation.tr("Loading...") : Translation.tr("No data"))
        textFormat: Text.PlainText
        color: root.colText
        font.family: Appearance.font.family.title
        font.pixelSize: Appearance.font.pixelSize.larger
        font.variableAxes: root.titleAxes(680, 108)
    }

    StyledText {
        anchors.left: condition.right
        anchors.leftMargin: 6
        anchors.baseline: condition.baseline
        width: art.x - x - 12
        visible: root.showCity && root.ready && !cityPill.fits && width > 48
        elide: Text.ElideRight
        text: "· " + cityPill.label
        textFormat: Text.PlainText
        color: root.colText
        opacity: 0.78
        font.pixelSize: Appearance.font.pixelSize.normal
    }

    MaterialShape {
        id: art
        x: root.designWidth - width - root.padding
        y: 24
        implicitSize: root.artSize
        shapeString: Mood.shapeName(root.fam, root.night)
        color: root.colAccent

        MaterialSymbol {
            anchors.centerIn: parent
            text: Mood.nightSymbol(WeatherIcons.getMaterialSymbol(root.current?.wCode ?? 113), root.night)
            iconSize: 68
            fill: 1
            color: root.colOnAccent
        }
    }

    Row {
        x: 22
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 22
        spacing: 8

        component Fact: NeuralClockTile {
            id: fact
            required property string icon
            required property string value
            required property string name

            width: factRow.implicitWidth + 36
            height: root.pillHeight
            radius: height / 2
            Accessible.name: fact.name + " " + fact.value

            Row {
                id: factRow
                anchors.centerIn: parent
                spacing: 7

                MaterialSymbol {
                    anchors.verticalCenter: parent.verticalCenter
                    text: fact.icon
                    iconSize: 20
                    fill: 1
                    color: fact.colForeground
                }
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: fact.value
                    textFormat: Text.PlainText
                    color: fact.colForeground
                    font.family: Appearance.font.family.title
                    font.pixelSize: fact.primary ? Appearance.font.pixelSize.larger : Appearance.font.pixelSize.normal
                    font.variableAxes: root.titleAxes(fact.primary ? 810 : 680, fact.primary ? 130 : 108)
                }
            }
        }

        Fact {
            tone: NeuralClockTile.Tone.Primary
            icon: "thermostat"
            name: Translation.tr("Feels like")
            value: root.ready ? Mood.number(root.current?.tempFeelsLike) + "°" : "--"
        }
        Fact {
            lights: Qt.vector4d(0.06, 0.20, 0.35, 1.00)
            icon: "humidity_percentage"
            name: Translation.tr("Humidity")
            value: root.ready ? (root.current?.humidity ?? "--") : "--"
        }
        Fact {
            lights: Qt.vector4d(0.94, 0.80, 0.98, 0.57)
            icon: "air"
            name: Translation.tr("Wind")
            value: root.ready ? (root.current?.wind ?? "--") : "--"
        }
    }
}
