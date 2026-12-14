import QtQuick
import QtQuick.Layouts
import qs.clock.components
import qs.services
import qs.modules.common.widgets
import qs.weather.components

/**
 * Empty states page (States 1 & 2):
 * - mode "noPlaces": Flower shape in tertiaryContainer + Add place + Use my location.
 * - mode "noKey": Key shape in primaryContainer + API key field + Save + Get a free key.
 */
WeatherPage {
    id: root

    property string mode: "noPlaces" // "noPlaces" | "noKey"
    property string keyDraft: ""

    Item {
        anchors.fill: parent

        ColumnLayout {
            anchors.centerIn: parent
            width: Math.min(440, parent.width - 32)
            spacing: 16

            WeatherShapeIcon {
                Layout.alignment: Qt.AlignHCenter
                shape: root.mode === "noKey" ? MaterialShape.Shape.Cookie9Sided : MaterialShape.Shape.Flower
                symbol: root.mode === "noKey" ? "key" : "location_on"
                boxSize: 120
                iconSize: 48
                colShape: root.mode === "noKey" ? WeatherStyle.colPrimaryContainer : WeatherStyle.colTertiaryContainer
                colIcon: root.mode === "noKey" ? WeatherStyle.colOnPrimaryContainer : WeatherStyle.colOnTertiaryContainer
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: root.mode === "noKey"
                    ? Translation.tr("Add an OpenWeather key")
                    : Translation.tr("No places yet")
                font.family: WeatherStyle.fontMain
                font.pixelSize: WeatherStyle.textSectionTitle
                font.weight: Font.Bold
                color: WeatherStyle.colOnSurface
            }

            StyledText {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                text: root.mode === "noKey"
                    ? Translation.tr("Enter your free OpenWeather API key to load weather map layers.")
                    : Translation.tr("Search for a city or use your current location to start seeing live weather, forecast and air quality.")
                font.family: WeatherStyle.fontMain
                font.pixelSize: WeatherStyle.textBody
                color: WeatherStyle.colSubtext
            }

            // No-key form
            ClockFormField {
                visible: root.mode === "noKey"
                Layout.fillWidth: true
                symbol: "vpn_key"
                caption: Translation.tr("API key")
                placeholder: Translation.tr("Paste OpenWeather API key")
                text: root.keyDraft
                input.echoMode: TextInput.Password
                onTextChanged: root.keyDraft = text
                onAccepted: {
                    if (root.keyDraft.trim().length > 0)
                        WeatherAppService.setApiKey(root.keyDraft);
                }
            }

            // Action buttons (centered)
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                spacing: 10

                ClockButton {
                    visible: root.mode === "noPlaces"
                    label: Translation.tr("Add place")
                    symbol: "search"
                    variant: "filled"
                    onClicked: root.addPlaceRequested()
                }

                ClockButton {
                    visible: root.mode === "noPlaces"
                    label: Translation.tr("Use my location")
                    symbol: "my_location"
                    variant: "tonal"
                    onClicked: WeatherAppService.setUseLocation(true)
                }

                ClockButton {
                    visible: root.mode === "noKey"
                    label: Translation.tr("Save")
                    symbol: "save"
                    variant: "filled"
                    enabled: root.keyDraft.trim().length > 0
                    onClicked: WeatherAppService.setApiKey(root.keyDraft)
                }

                ClockButton {
                    visible: root.mode === "noKey"
                    label: Translation.tr("Get a free key")
                    symbol: "open_in_new"
                    variant: "tonal"
                    onClicked: Qt.openUrlExternally("https://home.openweathermap.org/api_keys")
                }
            }
        }
    }
}
