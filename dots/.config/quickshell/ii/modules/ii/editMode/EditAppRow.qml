import QtQuick
import qs.services
import qs.modules.common.dock

/**
 * The row of an application. A built-in shell app ("shell:gallery") has no icon in the theme,
 * so it wears the logo the dock draws for it instead of `iconSource`.
 */
EditPanelRow {
    id: root

    property string appId: ""
    readonly property var shellAppEntry: root.appId !== "" && TaskbarApps.shellActionForAppId(root.appId)
        ? TaskbarApps.getCachedDesktopEntry(root.appId) : null

    iconComponent: root.shellAppEntry ? shellLogo : null

    Component {
        id: shellLogo
        DockIcon {
            appId: root.appId
            desktopEntry: root.shellAppEntry
        }
    }
}
