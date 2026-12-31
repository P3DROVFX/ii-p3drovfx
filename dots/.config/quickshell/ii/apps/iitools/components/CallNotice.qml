import QtQuick
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/// A call on the phone, while there is one: who, for how long, and what can be done from here.
Rectangle {
    id: root
    readonly property var call: PhoneLink.call
    readonly property bool ringing: root.call.state === "ringing"
    readonly property bool wide: root.width >= buttons.implicitWidth + 260
    width: parent?.width ?? 0
    implicitHeight: root.wide ? 72 : 72 + buttons.height + 12
    height: implicitHeight
    radius: 23
    color: MonitorStyle.pc

    MaterialSymbol { id: glyph; x: 14; y: 23; text: root.ringing ? "phone_in_talk" : root.call.onPc ? "headset_mic" : "call"; iconSize: 26; fill: 1; color: MonitorStyle.onpc }
    Column {
        x: 52
        y: 16
        width: (root.wide ? buttons.x - 12 : root.width - 14) - x
        MText { width: parent.width; text: root.call.name || root.call.number || Translation.tr("Unknown number"); axes: MonitorStyle.axesStrong; color: MonitorStyle.onpc; leading: 22; tabular: false }
        Elapsed {
            width: parent.width
            since: root.ringing ? 0 : root.call.since
            write: clock => root.ringing ? (root.call.number && root.call.number !== root.call.name ? Translation.tr("Ringing · %1").arg(root.call.number) : Translation.tr("Ringing"))
                : (root.call.onPc ? Translation.tr("In a call on this PC") : Translation.tr("In a call on the phone")) + (root.call.since > 0 ? ` · ${clock}` : "")
            size: 13
            leading: 18
            tabular: false
            color: MonitorStyle.onpc
        }
    }
    component Act: TextButton { tone: "inherit"; ink: MonitorStyle.onpc }
    component MainAct: TextButton { base: MonitorStyle.onpc; ink: MonitorStyle.pc }
    Flow {
        id: buttons
        // Its own width in one line, or what is left under the name.
        readonly property real implicitWidth: { let w = -8; for (const c of children) if (c.visible) w += c.width + 8; return w; }
        width: root.wide ? implicitWidth : root.width - 28
        x: root.wide ? root.width - width - 12 : 14
        y: root.wide ? 14 : 68
        spacing: 8
        Act { visible: root.ringing && !root.call.silenced; compact: true; icon: "notifications_off"; text: Translation.tr("Silence the ringer"); onClicked: PhoneLink.ask("call.silence") }
        Act { visible: root.ringing && root.call.controllable; icon: "call_end"; text: Translation.tr("Decline"); onClicked: PhoneLink.ask("call.end") }
        Act { visible: root.ringing && root.call.controllable; icon: "call"; text: Translation.tr("On the phone"); onClicked: PhoneLink.ask("call.answer") }
        MainAct { visible: root.ringing && root.call.controllable && root.call.canUsePc; icon: "headset_mic"; text: Translation.tr("Answer here"); onClicked: PhoneLink.ask("call.answerHere") }
        Act { visible: !root.ringing && (root.call.onPc || root.call.canUsePc); enabled: !root.call.moving; icon: root.call.onPc ? "smartphone" : "headset_mic"; text: root.call.onPc ? Translation.tr("Move to the phone") : Translation.tr("Bring here"); onClicked: PhoneLink.ask("call.move") }
        MainAct { visible: !root.ringing && root.call.controllable; icon: "call_end"; text: Translation.tr("Hang up"); onClicked: PhoneLink.ask("call.end") }
    }
}
