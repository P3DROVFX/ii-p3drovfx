import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

/// The foot of every hub page: what has been written so far, the rare half of the settings, and
/// the way to take all of it back out.
AppSettingsSection {
    id: root

    Layout.topMargin: 12
    title: Translation.tr("Advanced")
    symbol: "code"

    HyprToggle {
        buttonIcon: "tune"
        text: Translation.tr("Advanced settings")
        about: Translation.tr("Shows the rare options too, and says where each value comes from")
        alwaysExplain: true
        switchOn: Config.options.hyprland.advancedSettings
        onRequested: wanted => Config.options.hyprland.advancedSettings = wanted
    }

    HyprNavRow {
        visible: Config.options.hyprland.advancedSettings
        buttonIcon: "list"
        text: Translation.tr("All options")
        description: Translation.tr("Everything Hyprland can be told, by its own name")
        configPage: Qt.resolvedUrl("HyprAllOptionsPage.qml")
    }

    HyprNavRow {
        buttonIcon: "code"
        text: Translation.tr("Review")
        description: Translation.tr("What these pages wrote, and in which files")
        configPage: Qt.resolvedUrl("HyprReviewPage.qml")
    }

    AppSettingRow {
        symbol: "delete_sweep"
        title: Translation.tr("Remove all")
        description: Translation.tr("Deletes everything set from these pages. Your own Lua stays.")
        clickable: true
        onClicked: HyprNavigation.hub(root)?.requestRemoveAll()
    }
}
