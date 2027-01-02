import QtQuick
import qs.services

/**
* What the buttons do here. Only for who is using them: with the mouse there is nothing.
*/
Rectangle {
    id: root

    /// What the focus is on, from Hub.qml.
    property string place: ""
    readonly property var hints: {
        const t = (name, text) => ({
            name: name,
            text: HubText.tr(text)
        });
        switch (root.place) {
        case "letters":
            return [t("accept", "Write"), t("favorite", "Erase"), t("search", "Space"), t("back", "Done")];
        case "typing":
            return [t("accept", "See the results"), t("back", "Cancel")];
        case "menu":
            return [t("accept", "Choose"), t("back", "Back to the game")];
        case "status":
            return [t("accept", "Choose"), t("back", "See the library")];
        case "volume":
            return [t("accept", "Mute"), t("next", "Volume"), t("back", "Back")];
        case "bar":
        case "nav":
            return [t("accept", "Choose"), t("back", "Back"), t("search", "Search")];
        case "filters":
            return [t("tabNext", "Home"), t("search", "Search")];
        case "grid":
            return [t("menu", "Options"), t("favorite", "Favorite"), t("search", "Search"), t("next",
                                                                                              "Filters"), t(
                        "tabNext", "Home")];
        case "home":
            return [t("menu", "Options"), t("favorite", "Favorite"), t("search", "Search"), t("tabNext",
                                                                                              "Library")];
        }
        return [];
    }

    visible: HubState.device !== "mouse" && root.hints.length > 0
    width: row.width + Math.round(36 * HubTheme.u)
    height: Math.round(48 * HubTheme.u)
    radius: height / 2
    // It is over the art, whatever its colours are.
    color: HubTheme.alpha(HubTheme.m3surfaceContainerLow, 0.88)

    Row {
        id: row
        anchors.centerIn: parent
        spacing: Math.round(20 * HubTheme.u)

        Repeater {
            model: root.visible ? root.hints : []

            Row {
                id: hint
                required property var modelData
                spacing: Math.round(8 * HubTheme.u)

                HubKey {
                    anchors.verticalCenter: parent.verticalCenter
                    name: hint.modelData.name
                }
                HubLabel {
                    anchors.verticalCenter: parent.verticalCenter
                    text: hint.modelData.text
                    font.pixelSize: Math.round(17 * HubTheme.u)
                }
            }
        }
    }
}
