pragma ComponentBehavior: Bound

import qs.modules.common
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Layouts
import "../../shared/cards"
import qs.modules.ii.bar.popups.weather

MouseArea {
    id: root
    property bool vertical: false
    property bool hovered: false
    // Tight: the side inset is the bar's (BarWidgetRegistry.widgetInset).
    implicitWidth: root.vertical ? rowLayout.implicitWidth + 10 * 2.5 : rowLayout.implicitWidth
    implicitHeight: rowLayout.implicitHeight
    // Blank ends along a vertical bar (text line spacing above/below the ink).
    readonly property real barBearingTop: 1
    readonly property real barBearingBottom: Appearance.font.pixelSize.smaller * 0.2

    hoverEnabled: !BarInteraction.clickToShow

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onPressed: Weather.refreshManually()
    }

    GridLayout {
        id: rowLayout
        anchors.centerIn: parent

        columns: root.vertical ? 1 : 2
        rows: root.vertical ? 2 : 1

        Image {
            source: WeatherIcons.getWeatherIcon(Weather.data?.wCode ?? 113, false)
            Layout.preferredWidth: Appearance.font.pixelSize.large
            Layout.preferredHeight: Appearance.font.pixelSize.large
            sourceSize: Qt.size(Math.ceil(Appearance.font.pixelSize.large * 2), Math.ceil(Appearance.font.pixelSize.large * 2))
            smooth: true
            mipmap: true
            Layout.alignment: root.vertical ? Qt.AlignHCenter : Qt.AlignVCenter
        }

        StyledText {
            visible: true
            font.pixelSize: root.vertical ? Appearance.font.pixelSize.smaller : Appearance.font.pixelSize.small
            color: Appearance.colors.colOnLayer1
            text: Weather.data?.temp ?? "--°"
            Layout.alignment: root.vertical ? Qt.AlignHCenter : Qt.AlignVCenter
        }
    }

    // Lazy: popup controller is only built on approach (same as ExpressiveSports).
    PopupLoader {
        active: BarInteraction.enablePopups
            && (BarInteraction.clickToShow || root.containsMouse || held)
        sourceComponent: WeatherPopup {
            compact: Config.options.bar.tooltips.compactPopups
            hoverTarget: root
        }
    }
}