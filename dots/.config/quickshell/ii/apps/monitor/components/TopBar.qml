import QtQuick
import QtQuick.Layouts
import qs.modules.common.widgets
import qs.services
import qs.monitor

/// Header bar: rail toggle, optional back button, title/subtitle, range/section segments, live/pause, close.
RowLayout {
    id: root
    signal closeRequested
    spacing: 8

    readonly property var rangeModel: [
        { id: "1m", label: Translation.tr("1 min") },
        { id: "1h", label: Translation.tr("1 hour") },
        { id: "24h", label: Translation.tr("24-hour") }
    ]
    readonly property var tabModel: [
        { id: "services", label: Translation.tr("Services") },
        { id: "startup", label: Translation.tr("Startup") },
        { id: "users", label: Translation.tr("Users") }
    ]

    DynCard {
        Layout.preferredWidth: 48
        Layout.preferredHeight: 48
        Layout.fillHeight: false
        radii: pressed ? 14 : 24
        base: "transparent"
        clickable: true
        label: Translation.tr("Collapse menu")
        onClicked: MonitorStore.settings.rail = !MonitorStore.settings.rail
        MaterialSymbol {
            anchors.centerIn: parent
            text: MonitorStore.railOpen ? "menu_open" : "menu"
            iconSize: 24
            color: MonitorStyle.tx
        }
    }

    DynCard {
        visible: MonitorStore.showAll
        Layout.preferredWidth: 48
        Layout.preferredHeight: 48
        Layout.fillHeight: false
        radii: pressed ? 14 : 24
        base: MonitorStyle.l1
        clickable: true
        label: Translation.tr("Back")
        onClicked: MonitorStore.showAll = false
        MaterialSymbol {
            anchors.centerIn: parent
            text: "arrow_back"
            iconSize: 24
            color: MonitorStyle.tx
        }
    }

    ColumnLayout {
        Layout.leftMargin: 4
        Layout.fillWidth: false
        Layout.fillHeight: false
        Layout.maximumWidth: Math.max(120, root.width - 360)
        spacing: 0

        MText {
            Layout.fillWidth: true
            text: MonitorStore.title
            size: 30
            leading: 34
            axes: MonitorStyle.axesStrong
            font.letterSpacing: -0.3
            color: MonitorStyle.tx
        }
        MText {
            Layout.fillWidth: true
            text: MonitorStore.subtitle
            size: 14
            leading: 18
            axes: MonitorStyle.axesText
            color: MonitorStyle.sub
        }
    }

    Item { Layout.fillWidth: true }

    Segments {
        visible: MonitorStore.hasRange
        Layout.fillWidth: false
        Layout.fillHeight: false
        model: root.rangeModel
        current: MonitorStore.range
        onPicked: id => MonitorStore.range = id
    }

    Segments {
        visible: MonitorStore.page === "sys"
        Layout.fillWidth: false
        Layout.fillHeight: false
        model: root.tabModel
        current: MonitorStore.tab
        onPicked: id => MonitorStore.tab = id
    }

    DynCard {
        id: liveBtn
        visible: MonitorData.status === "running"
        Layout.leftMargin: 8
        Layout.preferredWidth: liveRow.implicitWidth + 32
        Layout.preferredHeight: 44
        Layout.fillHeight: false
        radii: pressed ? 14 : 22
        base: MonitorData.live ? MonitorStyle.l1 : MonitorStyle.tc
        clickable: true
        label: MonitorData.live ? Translation.tr("Live now") : Translation.tr("Paused")
        onClicked: MonitorData.live = !MonitorData.live

        RowLayout {
            id: liveRow
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 14
            spacing: 8
            MaterialSymbol {
                text: MonitorData.live ? "pause" : "play_arrow"
                iconSize: 20
                fill: 1
                color: MonitorData.live ? MonitorStyle.tx : MonitorStyle.ontc
            }
            MText {
                text: MonitorData.live ? Translation.tr("Live now") : Translation.tr("Paused")
                size: 15
                axes: MonitorStyle.axesStrong
                color: MonitorData.live ? MonitorStyle.tx : MonitorStyle.ontc
            }
        }
    }

    IconButton {
        Layout.preferredWidth: 44
        Layout.preferredHeight: 44
        Layout.fillHeight: false
        icon: "close"
        base: MonitorStyle.l1
        label: Translation.tr("Close")
        onClicked: root.closeRequested()
    }
}
