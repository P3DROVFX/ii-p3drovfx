import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common.widgets
import qs.weather.components
import qs.weather.components.charts
import "../logic/WeatherLogic.js" as WL

/**
 * Pressure tile matching Overview B prototype: caption + PressureGauge with
 * value, unit, and word centered inside the semicircular arc.
 */
WeatherTile {
    id: root

    property var bundle: null
    property var settings: ({})

    readonly property var cur: root.bundle?.current ?? null
    readonly property string presUnit: root.settings?.units?.pressure ?? "hpa"
    readonly property real hpa: Number(root.cur?.pres ?? 1013)

    surface: "l1"
    tilePadding: 16

    ColumnLayout {
        anchors.fill: parent
        spacing: 2

        WeatherCaption {
            text: Translation.tr("Pressure")
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            PressureGauge {
                anchors.centerIn: parent
                width: Math.round(Math.min(164, parent.width))
                height: Math.round(Math.min(96, parent.height))
                pressureHpa: root.hpa
                valueText: root.cur ? WL.fmtPressure(root.hpa, root.presUnit, false) : "—"
                unitText: WL.pressureUnitLabel(root.presUnit)
                wordText: root.cur ? Translation.tr(WL.pressureWord(root.hpa)) : ""
            }
        }
    }
}
