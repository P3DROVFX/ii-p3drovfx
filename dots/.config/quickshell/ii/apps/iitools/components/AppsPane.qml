import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// The phone's apps: search, the ones open now, favorites and all of them.
Pane {
    id: root
    readonly property var apps: PhoneLink.apps
    readonly property bool on: ToolsOptions.on("phone.scrcpy.appMode.enabled")
    readonly property bool usable: root.on && root.apps.supported && PhoneLink.mirror.available
    readonly property bool icons: ToolsOptions.on("phone.scrcpy.appMode.showAppIcons")
    readonly property var stars: PhoneLink.option("phone.scrcpy.appMode.favoritePackages", [])
    readonly property string query: search.text.trim().toLowerCase()
    readonly property var hits: !root.usable ? [] : root.query === "" ? root.apps.list : root.apps.list.filter(a => `${a.name} ${a.id}`.toLowerCase().includes(root.query))
    readonly property var running: root.apps.list.filter(a => root.apps.running.includes(a.id))
    readonly property int across: Math.max(3, Math.floor((root.width - 40) / 80))

    Row {
        width: parent.width
        spacing: 6
        Column {
            width: parent.width - 100
            MText { width: parent.width; text: Translation.tr("Android apps"); size: 18; leading: 24; axes: MonitorStyle.axesStrong }
            MText {
                width: parent.width
                text: root.apps.fetching > 0 ? Translation.tr("Getting icons… %1/%2").arg(root.apps.fetched).arg(root.apps.fetching) : root.apps.loading ? Translation.tr("Loading apps…")
                    : !root.apps.supported ? Translation.tr("Needs scrcpy 4.0+") : [Translation.tr("%1 apps").arg(root.apps.list.length), root.apps.version ? `scrcpy ${root.apps.version}` : ""].filter(Boolean).join(" · ")
                size: 13
                leading: 18
                tabular: false
                color: MonitorStyle.sub
            }
        }
        RoundButton { quiet: true; icon: "refresh"; spinning: root.apps.loading || root.apps.fetching > 0; enabled: root.usable && !root.apps.loading; text: Translation.tr("Refresh the list and get missing icons"); onClicked: PhoneLink.ask("apps.refresh") }
        RoundButton { quiet: true; icon: "tune"; text: Translation.tr("Android app options"); onClicked: ToolsStore.toggleSheet("apps") }
    }
    SearchField { id: search; width: parent.width; placeholder: Translation.tr("Search apps…") }

    Column {
        visible: root.running.length > 0
        width: parent.width
        spacing: 8
        Item {
            width: parent.width
            height: 36
            Section { anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("Active sessions (%1)").arg(root.running.length) }
            TextButton { anchors.right: parent.right; small: true; tone: "danger"; text: Translation.tr("Stop all"); onClicked: PhoneLink.ask("apps.stopAll") }
        }
        Column {
            width: parent.width
            spacing: 3
            Repeater {
                model: root.running
                Rectangle {
                    id: session
                    required property var modelData
                    required property int index
                    readonly property bool last: session.index === root.running.length - 1
                    width: parent.width
                    height: 56
                    color: MonitorStyle.l2
                    topLeftRadius: session.index === 0 ? 23 : 6
                    topRightRadius: topLeftRadius
                    bottomLeftRadius: session.last ? 23 : 6
                    bottomRightRadius: bottomLeftRadius
                    AppIcon { id: icon; x: 12; anchors.verticalCenter: parent.verticalCenter; size: 36; source: root.icons ? session.modelData.icon : "" }
                    MText { anchors { left: icon.right; leftMargin: 12; right: buttons.left; rightMargin: 8; verticalCenter: parent.verticalCenter } text: session.modelData.name; axes: MonitorStyle.axesStrong }
                    Row {
                        id: buttons
                        anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        spacing: 4
                        TextButton { small: true; text: Translation.tr("Focus"); onClicked: PhoneLink.ask("apps.focus", session.modelData.id) }
                        RoundButton { size: 36; quiet: true; icon: "close"; text: Translation.tr("Close %1").arg(session.modelData.name); onClicked: PhoneLink.ask("apps.stop", session.modelData.id) }
                    }
                }
            }
        }
    }

    component Group: Column {
        id: group
        property string title: ""
        property var list: []
        visible: group.list.length > 0
        width: root.width - 40
        spacing: 4
        Section { text: group.title }
        AppGrid { width: parent.width; list: group.list; across: root.across; icons: root.icons; stars: root.stars; view: root.flick }
    }
    Group { title: Translation.tr("Favorites"); list: root.query === "" ? root.hits.filter(a => root.stars.includes(a.id)) : [] }
    Group { title: root.query === "" ? Translation.tr("All apps") : Translation.tr("Results"); list: root.hits }

    Item {
        visible: root.hits.length === 0
        width: parent.width
        height: empty.height + 48
        BigMessage {
            id: empty
            anchors.centerIn: parent
            width: parent.width - 16
            shapeSize: 88
            icon: "apps"
            shape: MaterialShape.Shape.Cookie7Sided
            body: !PhoneLink.mirror.available || !root.apps.supported ? Translation.tr("App mode needs scrcpy 4.0 or newer.") : !root.on ? Translation.tr("Android app mode is off. Turn it on in the options above.")
                : root.apps.loading ? Translation.tr("Loading apps…") : root.query !== "" ? Translation.tr("No app matches the search") : root.apps.error || Translation.tr("The app list has not been loaded yet.")
            TextButton {
                visible: !PhoneLink.mirror.available || !root.apps.supported
                text: Translation.tr("How to install")
                icon: "download"
                onClicked: ToolsStore.openDeps("mirror")
            }
        }
    }
}
