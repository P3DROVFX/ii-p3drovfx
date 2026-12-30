pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

RestingSideSlot {
id: weatherSlot
sideId: "weather"
contentWidth: weatherGlance.implicitWidth

Row {
    id: weatherGlance
    anchors.verticalCenter: parent.verticalCenter
    spacing: 6
    readonly property int iconSize: Math.round(face.glanceSize * 0.66)

    Image {
        anchors.verticalCenter: parent.verticalCenter
        source: WeatherIcons.getWeatherIcon(Weather.data?.wCode ?? 113, false)
        width: weatherGlance.iconSize
        height: weatherGlance.iconSize
        sourceSize: Qt.size(Math.ceil(weatherGlance.iconSize * 2), Math.ceil(weatherGlance.iconSize * 2))
        smooth: true
        mipmap: true
        fillMode: Image.PreserveAspectFit
    }

    Text {
        anchors.verticalCenter: parent.verticalCenter
        text: Weather.data?.temp ?? ""
        color: Appearance.colors.colOnLayer0
        font.family: face.clockFamily
        font.pixelSize: face.clockSize
        font.weight: Font.Bold
        font.features: ({ "tnum": 1 })
    }
}
}
