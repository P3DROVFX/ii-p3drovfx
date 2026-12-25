pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * A call on the paired phone, in the island's centre.
 *
 * Ringing: who is calling, with Decline, Silence and Answer - the phone's own layout, red on
 * the left and green on the right - and Answer on this computer, where that is a choice. A
 * missed call is one line. A call in progress is a bubble (PhoneCallExpanded), or sits beside
 * the clock without them.
 */
Item {
    id: root
    anchors.fill: parent

    property bool isExpanded: false

    readonly property var source: {
        let node = root.parent;
        while (node && !node.hasOwnProperty("controller"))
            node = node.parent;
        return node && node.controller ? node.controller.sources.phoneCall : null;
    }
    readonly property string phase: root.source ? root.source.phase : PhoneCallService.callState
    readonly property bool ringing: root.phase === "ringing"
    /** Without a way to the phone the buttons cannot reach it; say so instead of pretending. */
    readonly property bool canAct: root.sample !== null || PhoneCallService.controllable || PhoneCallService._simulated
    readonly property bool answersHere: root.sample === null && root.ringing && root.canAct
        && PhoneCallService.canUsePc && !PhoneCallService.pcAudioAuto
    /** Example data from the Settings preview (IslandPreviewStage); null on the island. */
    property var sample: null
    readonly property string callerName: root.sample ? root.sample.displayName : PhoneCallService.displayName

    // ── Ringing and in progress ──────────────────────────────────────────────
    PhotoPortrait {
        id: portrait
        visible: root.phase !== "missed"
        anchors.verticalCenter: parent.verticalCenter
        x: 14
        size: Math.min(60, root.height - 20)
        name: root.callerName
        picture: root.sample ? root.sample.avatarPath : PhoneCallService.avatarPath
        calling: root.ringing && root.visible
        fill: Appearance.m3colors.m3successContainer
        ink: Appearance.m3colors.m3onSuccessContainer
    }
    Column {
        visible: portrait.visible
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: portrait.right
        anchors.leftMargin: 14
        anchors.right: buttons.left
        anchors.rightMargin: 10
        StyledText {
            width: parent.width
            text: root.callerName
            textFormat: Text.PlainText
            elide: Text.ElideRight
            font.family: Appearance.font.family.title
            font.pixelSize: Appearance.font.pixelSize.larger
            font.variableAxes: ({ "wght": 760, "wdth": 104, "ROND": 100 })
            color: Appearance.colors.colOnLayer0
        }
        StyledText {
            width: parent.width
            text: PhoneCallService.pcAudioBusy ? Translation.tr("Connecting…")
                : PhoneCallService.pcAudioError !== "" ? PhoneCallService.pcAudioError
                : !root.ringing ? Translation.tr("On a call")
                : root.canAct ? Translation.tr("Incoming call") : Translation.tr("Incoming call · answer on the phone")
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.small
            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 560 })
            color: Appearance.colors.colSubtext
        }
    }
    Row {
        id: buttons
        visible: portrait.visible && root.canAct
        width: visible ? implicitWidth : 0
        anchors.verticalCenter: parent.verticalCenter
        anchors.right: parent.right
        anchors.rightMargin: 16
        spacing: 8

        NeuralButton {
            id: decline
            width: 52
            height: 52
            minimumWidth: 0
            horizontalPadding: 0
            tone: NeuralButton.Tone.Danger
            materialIcon: "call_end"
            iconSize: 24
            Accessible.name: root.ringing ? Translation.tr("Decline") : Translation.tr("End call")
            StyledToolTip {
                text: decline.Accessible.name
            }
            onClicked: if (!root.sample) PhoneCallService.decline()
        }
        IconAction {
            visible: root.ringing
            materialIcon: "notifications_off"
            hint: Translation.tr("Silence")
            onClicked: if (!root.sample) PhoneCallService.silence()
        }
        IconAction {
            visible: root.answersHere
            materialIcon: "headset_mic"
            hint: Translation.tr("Answer on this computer")
            onClicked: PhoneCallService.answerOnPc()
        }
        IconAction {
            visible: root.ringing
            materialIcon: "call"
            hint: Translation.tr("Answer")
            colText: Appearance.m3colors.m3onSuccess
            colBackground: Appearance.m3colors.m3success
            colBackgroundHover: ColorUtils.mix(Appearance.m3colors.m3success, Appearance.m3colors.m3onSuccess, 0.9)
            colBackgroundActive: ColorUtils.mix(Appearance.m3colors.m3success, Appearance.m3colors.m3onSuccess, 0.8)
            onClicked: if (!root.sample) PhoneCallService.answer()
        }
    }

    // ── Missed ───────────────────────────────────────────────────────────────
    RowLayout {
        anchors.fill: parent
        anchors.leftMargin: 14
        anchors.rightMargin: 16
        spacing: 10
        visible: root.phase === "missed"

        MaterialSymbol {
            Layout.alignment: Qt.AlignVCenter
            text: "phone_missed"
            fill: 1
            iconSize: 20
            color: Appearance.m3colors.m3error
        }

        StyledText {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            text: Translation.tr("Missed call · %1").arg(root.source ? root.source.missedName : "")
            elide: Text.ElideRight
            font.family: Appearance.font.family.title
            font.pixelSize: Appearance.font.pixelSize.smaller
            font.weight: Font.Bold
            color: Appearance.colors.colOnLayer0
        }
    }
}
