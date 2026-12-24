pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.background.widgets
import qs.modules.ii.background.widgets.clock
import "WeatherMood.js" as Mood

/*
 * Neural Weather (1x1). The condition and the city read on the quiet half of
 * the card; under them a luminous slab holds the temperature and the
 * condition's shape. A click refreshes.
 */
NeuralCardWidget {
    id: root

    configEntryName: "weather_neural_square"

    readonly property bool showCity: root.options?.showCity ?? true
    readonly property var current: Weather.data
    // The service raises forecastLoading on every refetch; what is already on
    // screen stays there meanwhile.
    readonly property bool ready: (Weather.forecastData ?? []).length > 0
    readonly property bool night: Mood.isNight(DateTime.clock.date, root.current?.sunrise, root.current?.sunset)
    readonly property string fam: Mood.family(root.current?.wCode ?? 113)

    // -- Geometry (design units) --
    readonly property real padding: 22
    readonly property real slabMargin: 16

    neuralCard.busy: Weather.manualRefreshPending
    onCardTapped: Weather.refreshManually()

    Column {
        x: root.padding
        y: 20
        width: root.designWidth - x * 2
        spacing: 2

        StyledText {
            width: parent.width
            text: root.ready ? (root.current?.wDesc ?? "") : (Weather.forecastLoading ? Translation.tr("Loading...") : Translation.tr("No data"))
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            maximumLineCount: 2
            elide: Text.ElideRight
            lineHeight: 0.92
            color: root.colText
            font.family: Appearance.font.family.title
            font.pixelSize: Appearance.font.pixelSize.huge
            font.variableAxes: root.titleAxes(860, 112)
        }
        StyledText {
            width: parent.width
            text: root.showCity ? (root.current?.city ?? "")
                : Translation.tr("Feels like") + " " + Mood.number(root.current?.tempFeelsLike) + "°"
            visible: root.ready
            textFormat: Text.PlainText
            elide: Text.ElideRight
            color: root.colText
            opacity: 0.78
            font.pixelSize: Appearance.font.pixelSize.small
        }
    }

    NeuralClockTile {
        id: slab
        x: root.slabMargin
        width: root.designWidth - x * 2
        height: 118
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.slabMargin
        radius: 34
        tone: NeuralClockTile.Tone.Primary

        Text {
            id: temperature
            x: 16
            width: 110
            height: parent.height
            verticalAlignment: Text.AlignVCenter
            text: root.ready ? Mood.number(root.current?.temp) + "°" : "--"
            textFormat: Text.PlainText
            color: slab.colForeground
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 36
            font.family: Appearance.font.family.title
            font.pixelSize: 82
            font.variableAxes: root.titleAxes(900, 112)
            renderType: Text.QtRendering
        }

        MaterialShape {
            anchors.right: parent.right
            anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            implicitSize: 58
            shapeString: Mood.shapeName(root.fam, root.night)
            color: slab.colForeground

            MaterialSymbol {
                anchors.centerIn: parent
                text: Mood.nightSymbol(WeatherIcons.getMaterialSymbol(root.current?.wCode ?? 113), root.night)
                iconSize: 30
                fill: 1
                color: slab.colBackground
            }
        }
    }
}
