pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.clock.components
import qs.services
import qs.modules.common.widgets
import qs.weather.components

/**
 * Side sheet for adding a city (Main artboard → Add place panel).
 * Uses Open-Meteo Geocoding via WeatherAppService.search(query).
 */
ClockSheet {
    id: root

    title: Translation.tr("Add place")
    subtitle: Translation.tr("Search by city, then pick a match")

    readonly property var st: WeatherAppService.searchState
    readonly property var results: root.st?.results ?? []
    readonly property bool busy: Boolean(root.st?.busy)
    readonly property string query: String(root.st?.query ?? "")

    Component.onCompleted: {
        WeatherAppService.search("");
        Qt.callLater(() => searchField.focusInput());
    }

    ClockFormField {
        id: searchField
        symbol: "search"
        caption: Translation.tr("Search")
        placeholder: Translation.tr("City name, e.g. Porto")
        onTextChanged: WeatherAppService.search(text)
        onAccepted: {
            if (root.results.length > 0) {
                WeatherAppService.addPlace(root.results[0]);
                root.close();
            }
        }
    }

    StyledText {
        Layout.fillWidth: true
        text: {
            if (root.query.length < 2) return Translation.tr("Type at least 2 letters");
            if (root.busy) return Translation.tr("Searching…");
            if (root.st?.error && root.st.error.length > 0) return root.st.error;
            if (root.results.length === 0) return Translation.tr("No place called “%1”").arg(root.query);
            return Translation.tr("%1 of up to 5 matches · Open-Meteo Geocoding").arg(root.results.length);
        }
        font.family: WeatherStyle.fontMain
        font.pixelSize: 12
        font.weight: Font.Medium
        color: WeatherStyle.colSubtext
        elide: Text.ElideRight
    }

    // Results list (hst/colField, 6 px inner joins, 23 px outer corners)
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 3

        Repeater {
            model: root.results

            delegate: RippleButton {
                id: resRow
                required property var modelData
                required property int index

                readonly property bool alreadyAdded: WeatherAppService.hasPlaceCoords(modelData.lat, modelData.lon).length > 0
                readonly property bool isFirst: index === 0
                readonly property bool isLast: index === (root.results.length - 1)

                Layout.fillWidth: true
                implicitHeight: 62
                padding: 0
                colBackground: WeatherStyle.colField
                colBackgroundHover: WeatherStyle.colFieldHover
                topLeftRadius: isFirst ? WeatherStyle.radiusLarge : WeatherStyle.radiusJoin
                topRightRadius: topLeftRadius
                bottomLeftRadius: isLast ? WeatherStyle.radiusLarge : WeatherStyle.radiusJoin
                bottomRightRadius: bottomLeftRadius

                onClicked: {
                    WeatherAppService.addPlace(modelData);
                    root.close();
                }

                contentItem: Item {
                    anchors.fill: parent

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 14
                        anchors.rightMargin: 12
                        spacing: 10

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            StyledText {
                                Layout.fillWidth: true
                                text: resRow.modelData.name
                                font.family: WeatherStyle.fontMain
                                font.pixelSize: WeatherStyle.textBody
                                font.weight: Font.DemiBold
                                color: WeatherStyle.colOnSurface
                                elide: Text.ElideRight
                            }

                            StyledText {
                                Layout.fillWidth: true
                                text: (resRow.modelData.region ? (resRow.modelData.region + " · ") : "")
                                    + Number(resRow.modelData.lat).toFixed(2) + ", " + Number(resRow.modelData.lon).toFixed(2)
                                font.family: WeatherStyle.fontMain
                                font.pixelSize: 12
                                color: WeatherStyle.colSubtext
                                elide: Text.ElideRight
                            }
                        }

                        Rectangle {
                            implicitHeight: 30
                            implicitWidth: badgeLbl.implicitWidth + 20
                            radius: WeatherStyle.pill(30)
                            color: resRow.alreadyAdded ? WeatherStyle.colSecondaryContainer : WeatherStyle.colPrimary

                            StyledText {
                                id: badgeLbl
                                anchors.centerIn: parent
                                text: resRow.alreadyAdded ? Translation.tr("Added") : Translation.tr("Add")
                                font.family: WeatherStyle.fontMain
                                font.pixelSize: 12
                                font.weight: Font.Bold
                                color: resRow.alreadyAdded ? WeatherStyle.colOnSecondaryContainer : WeatherStyle.colOnPrimary
                            }
                        }
                    }
                }
            }
        }
    }

    actions: [
        ClockButton {
            Layout.fillWidth: true
            label: Translation.tr("Use my location")
            symbol: "my_location"
            variant: "tonal"
            onClicked: {
                WeatherAppService.setUseLocation(true);
                WeatherAppService.select("here");
                root.close();
            }
        }
    ]
}
