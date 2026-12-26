import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.widgets

UtilityConfigPage {
    id: page
    title: Translation.tr("Search")

    readonly property var cfg: Config.options.dock.utilities.search

    utilityKind: "search"

    ContentSection {
        title: Translation.tr("Background")
        icon: "rounded_corner"

        ConfigSwitch {
            buttonIcon: "rounded_corner"
            text: Translation.tr("Show the background")
            checked: page.cfg.background
            onCheckedChanged: page.cfg.background = checked
            StyledToolTip {
                text: Translation.tr("Controls the search bar and, when square widget backgrounds are enabled, the search icon.")
            }
        }
    }
}
