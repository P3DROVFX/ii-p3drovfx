import QtQuick
import QtQuick.Layouts
import qs.clock.components
import qs.services
import qs.modules.common.widgets
import qs.weather.components

/**
 * Side sheet for editing a saved place: rename, move up/down, or remove.
 */
ClockSheet {
    id: root

    property string placeId: ""

    readonly property int placeIndex: {
        const list = WeatherAppService.places || [];
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === root.placeId) return i;
        }
        return -1;
    }
    readonly property var place: root.placeIndex >= 0 ? WeatherAppService.places[root.placeIndex] : null
    readonly property bool isHere: root.place?.kind === "location"
    readonly property int minMoveIdx: (WeatherAppService.places.length > 0 && WeatherAppService.places[0].kind === "location") ? 1 : 0

    title: root.place?.name || Translation.tr("Place")
    subtitle: root.place
        ? ((root.place.region ? root.place.region + " · " : "") + Number(root.place.lat).toFixed(2) + ", " + Number(root.place.lon).toFixed(2))
        : ""

    ClockFormField {
        id: nameField
        visible: !root.isHere
        symbol: "edit"
        caption: Translation.tr("Display name")
        placeholder: Translation.tr("City name")
        text: root.place?.name ?? ""
        onAccepted: {
            WeatherAppService.renamePlace(root.placeId, text);
            root.close();
        }
    }

    RowLayout {
        visible: !root.isHere
        Layout.fillWidth: true
        spacing: 8

        ClockButton {
            Layout.fillWidth: true
            label: Translation.tr("Move up")
            symbol: "arrow_upward"
            variant: "tonal"
            enabled: root.placeIndex > root.minMoveIdx
            opacity: enabled ? 1.0 : 0.45
            onClicked: WeatherAppService.movePlace(root.placeId, -1)
        }

        ClockButton {
            Layout.fillWidth: true
            label: Translation.tr("Move down")
            symbol: "arrow_downward"
            variant: "tonal"
            enabled: root.placeIndex >= 0 && root.placeIndex < WeatherAppService.places.length - 1
            opacity: enabled ? 1.0 : 0.45
            onClicked: WeatherAppService.movePlace(root.placeId, 1)
        }
    }

    actions: [
        ClockButton {
            visible: !root.isHere
            Layout.fillWidth: true
            label: Translation.tr("Save name")
            symbol: "save"
            variant: "filled"
            enabled: nameField.text.trim().length > 0 && nameField.text.trim() !== (root.place?.name ?? "")
            opacity: enabled ? 1.0 : 0.5
            onClicked: {
                WeatherAppService.renamePlace(root.placeId, nameField.text);
                root.close();
            }
        },

        ClockButton {
            Layout.fillWidth: true
            label: root.isHere ? Translation.tr("Disable current location") : Translation.tr("Remove place")
            symbol: "delete"
            variant: "tonal"
            danger: true
            onClicked: {
                WeatherAppService.removePlace(root.placeId);
                root.close();
            }
        }
    ]
}
