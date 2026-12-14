import QtQuick
import QtQuick.Layouts
import qs.clock.components
import qs.modules.common.widgets

/**
 * Status/error banner shown above page content (States 4 & 5: 401, 429, offline, map key info).
 * Uses tertiaryContainer (warning/offline) or errorContainer (401/error).
 */
Rectangle {
    id: root

    property string symbol: "cloud_off"
    property string title: ""
    property string subtitle: ""
    property string actionLabel: ""
    property string actionSymbol: ""
    property string tone: "tertiary" // "tertiary" | "error"

    signal actionTriggered()

    readonly property color colBg: root.tone === "error"
        ? WeatherStyle.colErrorContainer : WeatherStyle.colTertiaryContainer
    readonly property color colFg: root.tone === "error"
        ? WeatherStyle.colOnErrorContainer : WeatherStyle.colOnTertiaryContainer
    readonly property color colAccent: root.tone === "error"
        ? WeatherStyle.colError : WeatherStyle.colTertiary
    readonly property color colOnAccent: root.tone === "error"
        ? WeatherStyle.colOnError : WeatherStyle.colOnTertiary

    Layout.fillWidth: true
    implicitHeight: Math.max(58, bannerRow.implicitHeight + 20)
    radius: WeatherStyle.radiusLarge
    color: root.colBg

    RowLayout {
        id: bannerRow
        anchors.fill: parent
        anchors.leftMargin: 16
        anchors.rightMargin: 12
        anchors.topMargin: 10
        anchors.bottomMargin: 10
        spacing: 12

        WeatherShapeIcon {
            shape: MaterialShape.Shape.Cookie7Sided
            symbol: root.symbol
            boxSize: 38
            iconSize: 20
            colShape: root.colAccent
            colIcon: root.colOnAccent
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 1

            StyledText {
                Layout.fillWidth: true
                text: root.title
                font.family: WeatherStyle.fontMain
                font.pixelSize: WeatherStyle.textBody
                font.weight: Font.DemiBold
                color: root.colFg
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                visible: root.subtitle.length > 0
                text: root.subtitle
                font.family: WeatherStyle.fontMain
                font.pixelSize: WeatherStyle.textCaption
                color: root.colFg
                opacity: 0.85
                elide: Text.ElideRight
            }
        }

        ClockButton {
            visible: root.actionLabel.length > 0
            label: root.actionLabel
            symbol: root.actionSymbol
            variant: "filled"
            danger: root.tone === "error"
            onClicked: root.actionTriggered()
        }
    }
}
