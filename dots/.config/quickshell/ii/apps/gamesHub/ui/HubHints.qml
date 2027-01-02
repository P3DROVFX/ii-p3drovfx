import QtQuick
import qs.modules.common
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
        case "tray":
            return [t("accept", "Open"), t("menu", "Options"), t("back", "Back")];
        case "bar":
        case "nav":
            return [t("accept", "Choose"), t("back", "Back"), t("search", "Search")];
        case "filters":
            return [t("tabNext", "Pages"), t("search", "Search")];
        case "programs":
            return [t("accept", "Open"), t("search", "Search"), t("tabNext", "Pages")];
        case "details":
            return [t("accept", "Choose"), t("favorite", "Favorite"), t("menu", "Options"), t("back", "Back")];
        case "grid":
            return [t("details", "Details"), t("menu", "Options"), t("favorite", "Favorite"), t("search", "Search"), t("next", "Filters"), t("tabNext", "Pages")];
        case "home":
            return [t("details", "Details"), t("menu", "Options"), t("favorite", "Favorite"), t("search", "Search"), t("tabNext", "Pages")];
        }
        return [];
    }

    readonly property bool open: HubState.device !== "mouse" && root.hints.length > 0
    /// What is written, which changes only while it cannot be seen.
    property var shown: root.hints
    readonly property string names: JSON.stringify(root.hints)

    onNamesChanged: {
        if (!root.open)
            return;
        if (root.opacity < 1 || root.shown.length === 0)
            root.shown = root.hints;
        else
            turn.restart();
    }
    onOpenChanged: if (root.open)
        root.shown = root.hints

    SequentialAnimation {
        id: turn
        HubMove {
            target: row
            property: "opacity"
            to: 0
            duration: 90
        }
        ScriptAction {
            script: root.shown = root.hints
        }
        HubMove {
            target: row
            property: "opacity"
            to: 1
        }
    }

    opacity: root.open ? 1 : 0
    visible: opacity > 0
    scale: 0.9 + 0.1 * opacity
    transformOrigin: Item.Right
    Behavior on opacity {
        HubMove {
            motion: root.open ? Appearance.animation.elementMoveEnter : Appearance.animation.elementMoveExit
        }
    }
    Behavior on width {
        HubMove {
            motion: Appearance.animation.elementMoveSmall
        }
    }
    clip: true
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
            model: root.visible ? root.shown : []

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
