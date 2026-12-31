import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// Something under way on the phone (a delivery, a ride): its one value, large, and how far it got.
DynCard {
    id: root
    required property var live
    readonly property bool stepped: root.live.progress >= 0
    implicitHeight: body.height + 28
    radii: 23
    base: MonitorStyle.tc
    clickable: true
    label: Translation.tr("Open on phone")
    onClicked: PhoneLink.ask("notifs.open", root.live.publicId || root.live.id)

    Column {
        id: body
        x: 16
        y: 14
        width: parent.width - 32
        Item {
            width: parent.width
            height: 20
            MText { width: parent.width - 60; anchors.verticalCenter: parent.verticalCenter; text: Translation.tr("%1 · live").arg(root.live.appName).toUpperCase(); size: 12; axes: MonitorStyle.axesStrong; color: MonitorStyle.ontc }
            RoundButton { anchors { right: parent.right; rightMargin: 26; verticalCenter: parent.verticalCenter } size: 28; iconSize: 18; quiet: true; ink: MonitorStyle.ontc; icon: "close"; text: Translation.tr("Put away"); visible: root.hovered; onClicked: PhoneLink.ask("live.dismiss", root.live.id) }
            MaterialSymbol { anchors.right: parent.right; text: "open_in_new"; iconSize: 20; color: MonitorStyle.ontc }
        }
        Elapsed {
            width: parent.width
            readonly property bool clocked: root.live.chrono > 0
            since: clocked ? (root.live.countdown ? 2 * Date.now() - root.live.chrono : root.live.chrono) : 0
            write: clock => clocked ? (root.live.countdown ? ToolsFormat.clock(root.live.chrono - Date.now()) : clock) : root.live.chipValue || root.live.status
            readonly property bool short: text.length <= 9
            size: short ? 54 : 26
            leading: short ? 52 : 32
            wrapMode: Text.Wrap
            maximumLineCount: 2
            axes: short ? MonitorStyle.axesDigits : MonitorStyle.axesWide
            color: MonitorStyle.ontc
        }
        Item {
            id: track
            visible: root.stepped
            width: parent.width
            height: 48
            readonly property real at: Math.max(0, Math.min(1, root.live.progress)) * (width - 78) + 17
            Rectangle { y: 21; width: parent.width; height: 8; radius: 4; color: MonitorStyle.alpha(MonitorStyle.ontc, 0.24) }
            Rectangle { y: 21; width: track.at; height: 8; radius: 4; color: MonitorStyle.ontc; Behavior on width { enabled: !MonitorStyle.still; NumberAnimation { duration: MonitorStyle.slow } } }
            AppIcon { x: track.at - 17; y: 8; source: root.live.iconPath; size: 34; cut: false; glyph: "arrow_forward" }
            Rectangle { // where it ends
                anchors.right: parent.right
                y: 8
                width: 34
                height: 34
                radius: 17
                color: MonitorStyle.mix(MonitorStyle.tc, MonitorStyle.ontc, 0.86)
                MaterialSymbol { anchors.centerIn: parent; text: "flag"; iconSize: 20; fill: 1; color: MonitorStyle.ontc }
            }
        }
        MText {
            width: parent.width
            visible: text !== ""
            text: [root.live.chipValue ? root.live.status : "", root.live.detail].filter(Boolean).join(" · ")
            size: 13
            leading: 18
            wrapMode: Text.Wrap
            maximumLineCount: 2
            tabular: false
            color: MonitorStyle.ontc
        }
    }
}
