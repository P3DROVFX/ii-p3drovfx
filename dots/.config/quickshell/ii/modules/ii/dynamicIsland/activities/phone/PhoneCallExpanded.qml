pragma ComponentBehavior: Bound

import QtQuick
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.indicators
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * A call on the phone. In progress: who, for how long, where its sound is - the phone or
 * this computer - and the way out. Still ringing (its ringer silenced): who, and the answers.
 */
Item {
    id: root
    anchors.fill: parent

    /** Example data from the Settings preview (IslandPreviewStage); null on the island. */
    property var sample: null

    // ── Held through the fold, when the call is already over ─────────────────
    property string phase: "talking"
    property string name: ""
    property string number: ""
    property string picture: ""
    property double since: Date.now()
    function settle() {
        const call = root.sample ?? PhoneCallService;
        if (!root.sample && !PhoneCallService.active)
            return;
        root.phase = root.sample ? "talking" : call.callState;
        root.name = call.displayName;
        root.number = call.number !== call.displayName ? call.number ?? "" : "";
        root.picture = call.avatarPath;
        root.since = call.stateSince ?? Date.now();
    }
    onSampleChanged: root.settle()
    Component.onCompleted: root.settle()
    Connections {
        target: root.sample ? null : PhoneCallService
        function onStateSinceChanged() { root.settle(); }
        function onCallStateChanged() { root.settle(); }
        function onDisplayNameChanged() { root.settle(); }
        function onNumberChanged() { root.settle(); }
        function onAvatarPathChanged() { root.settle(); }
    }

    readonly property bool ringing: root.phase === "ringing"
    /** Without a way to the phone the buttons would do nothing. */
    readonly property bool canAct: root.sample !== null || PhoneCallService.controllable || PhoneCallService._simulated
    readonly property bool canUsePc: root.sample !== null || PhoneCallService.canUsePc
    readonly property bool onPc: root.sample ? root.sample.onPc === true : PhoneCallService.pcAudio
    readonly property string trouble: root.sample ? "" : PhoneCallService.pcAudioError
    readonly property bool picksPlace: !root.ringing && root.canUsePc
    /** Answering here is its own button only when a call does not come to the PC by itself. */
    readonly property bool answersHere: root.ringing && root.canAct && root.canUsePc && root.sample === null && !PhoneCallService.pcAudioAuto
    readonly property var heroItems: [portrait]

    readonly property real margin: 22
    readonly property real inner: root.preferredExpandedWidth - 2 * root.margin
    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    readonly property real placeY: root.margin + portrait.size + 16
    readonly property real footY: root.placeY + (root.picksPlace ? 56 + 16 : root.answersHere ? 52 + 8 : 0)
    readonly property real preferredExpandedHeight: root.footY + (root.canAct ? 52 : note.implicitHeight) + root.margin
    implicitHeight: root.preferredExpandedHeight

    property int seconds: 0
    Timer {
        interval: 1000
        repeat: true
        triggeredOnStart: true
        running: root.visible && !root.ringing && (root.sample !== null || PhoneCallService.active)
        onTriggered: root.seconds = Math.max(0, Math.floor((Date.now() - root.since) / 1000))
    }

    PhotoPortrait {
        id: portrait
        x: root.margin
        y: root.margin
        size: 88
        name: root.name
        picture: root.picture
        calling: root.ringing
        fill: Appearance.m3colors.m3successContainer
        ink: Appearance.m3colors.m3onSuccessContainer
    }
    Column {
        anchors.verticalCenter: portrait.verticalCenter
        x: portrait.x + portrait.size + 18
        width: root.margin + root.inner - x
        spacing: -2
        CardTitle {
            width: parent.width
            text: root.ringing ? Translation.tr("Incoming call") : root.name
        }
        StyledText {
            width: parent.width
            visible: root.ringing
            text: root.name
            textFormat: Text.PlainText
            maximumLineCount: 1
            elide: Text.ElideRight
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: 20
            font.family: Appearance.font.family.title
            font.pixelSize: 32
            font.variableAxes: ({ "wght": 760, "wdth": 104, "ROND": 100 })
            color: Appearance.colors.colOnLayer0
        }
        RecordTimerText {
            visible: !root.ringing
            value: (root.seconds >= 3600 ? Math.floor(root.seconds / 3600) + ":" : "")
                + String(Math.floor((root.seconds % 3600) / 60)).padStart(2, "0") + ":" + String(root.seconds % 60).padStart(2, "0")
            pixelSize: 40
            axes: ({ "wght": 760, "wdth": 108, "ROND": 100 })
            roll: 0.24
            colText: Appearance.colors.colOnLayer0
            animate: !Appearance.reducedMotion
        }
        StyledText {
            width: parent.width
            visible: text !== ""
            text: root.trouble || root.number
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: root.trouble !== "" ? 2 : 1
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.normal
            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 560 })
            font.features: ({ "tnum": 1 })
            color: root.trouble !== "" ? Appearance.m3colors.m3error : Appearance.colors.colSubtext
        }
    }

    SlideSelector {
        visible: root.picksPlace
        x: root.margin
        y: root.placeY
        width: root.inner
        tone: NeuralButton.Tone.Tonal
        modes: [
            { key: "phone", icon: "smartphone", label: Translation.tr("On the phone") },
            { key: "pc", icon: "headset_mic", label: !root.sample && PhoneCallService.pcAudioBusy ? Translation.tr("Connecting…") : Translation.tr("On this computer") }
        ]
        current: root.sample ? "pc" : PhoneCallService.pcAudioWanted ? "pc" : "phone"
        onPicked: key => {
            if (root.sample)
                return;
            if (key === "pc")
                PhoneCallService.moveToPc();
            else
                PhoneCallService.moveToPhone();
        }
    }
    NeuralButton {
        visible: root.answersHere
        x: root.margin
        y: root.placeY
        width: root.inner
        height: 52
        minimumWidth: 0
        tone: NeuralButton.Tone.Tonal
        materialIcon: "headset_mic"
        iconSize: 22
        mainText: PhoneCallService.pcAudioBusy ? Translation.tr("Connecting…") : Translation.tr("Answer on this computer")
        textSize: Appearance.font.pixelSize.large
        onClicked: PhoneCallService.answerOnPc()
    }

    IconAction {
        id: mute
        readonly property bool muted: Audio.source?.audio?.muted ?? false
        visible: root.canAct && !root.ringing && root.onPc
        x: root.margin
        y: root.footY
        materialIcon: mute.muted ? "mic_off" : "mic"
        hint: mute.muted ? Translation.tr("Unmute microphone") : Translation.tr("Mute microphone")
        on: mute.muted
        onClicked: if (!root.sample) Audio.toggleMicMute()
    }
    NeuralButton {
        id: end
        visible: root.canAct
        x: mute.visible ? mute.x + mute.width + 8 : root.margin
        y: root.footY
        width: root.ringing ? (root.inner - 8) / 2 : root.margin + root.inner - x
        height: 52
        minimumWidth: 0
        tone: NeuralButton.Tone.Danger
        materialIcon: "call_end"
        iconSize: 24
        mainText: root.ringing ? Translation.tr("Decline") : Translation.tr("End call")
        textSize: Appearance.font.pixelSize.large
        onClicked: if (!root.sample) PhoneCallService.decline()
    }
    NeuralButton {
        visible: root.canAct && root.ringing
        x: end.x + end.width + 8
        y: root.footY
        width: end.width
        height: 52
        minimumWidth: 0
        materialIcon: "call"
        iconSize: 24
        mainText: Translation.tr("Answer")
        textSize: Appearance.font.pixelSize.large
        colText: Appearance.m3colors.m3onSuccess
        colBackground: Appearance.m3colors.m3success
        colBackgroundHover: ColorUtils.mix(Appearance.m3colors.m3success, Appearance.m3colors.m3onSuccess, 0.9)
        colBackgroundActive: ColorUtils.mix(Appearance.m3colors.m3success, Appearance.m3colors.m3onSuccess, 0.8)
        onClicked: PhoneCallService.answer()
    }
    StyledText {
        id: note
        visible: !root.canAct
        x: root.margin
        y: root.footY
        width: root.inner
        text: root.ringing ? Translation.tr("Answer on the phone") : Translation.tr("End it on the phone")
        horizontalAlignment: Text.AlignHCenter
        font.pixelSize: Appearance.font.pixelSize.normal
        color: Appearance.colors.colSubtext
    }
}
