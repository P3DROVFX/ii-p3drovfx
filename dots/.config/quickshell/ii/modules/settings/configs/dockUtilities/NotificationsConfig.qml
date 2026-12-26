import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.widgets

UtilityConfigPage {
    id: page
    title: Translation.tr("Notifications")
    utilityKind: "notifications"

    ContentSection {
        title: Translation.tr("Square widget")
        icon: "notifications"

        ConfigSwitch {
            buttonIcon: "apps"
            text: Translation.tr("Latest app's icon")
            checked: Config.options.dock.utilities.notifications.appIcon
            onCheckedChanged: Config.options.dock.utilities.notifications.appIcon = checked
            StyledToolTip {
                text: Translation.tr("While something is unread, show the app that wrote last instead of only how many.")
            }
        }
    }
}
