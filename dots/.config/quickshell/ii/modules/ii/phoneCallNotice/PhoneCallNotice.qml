import QtQuick
import Quickshell
import qs.services
import qs.modules.common

/**
 * A call on the phone, as a notification with its buttons: for when the dynamic island is
 * off, or its calls are, and nothing else would say so. Loaded only then
 * (IllogicalImpulseFamily).
 */
Scope {
    id: root

    property var shownId: null
    readonly property bool ringing: PhoneCallService.callState === "ringing"
    readonly property bool canAct: PhoneCallService.controllable || PhoneCallService._simulated

    function withdraw() {
        if (root.shownId !== null && Notifications.findTrackedNotification(root.shownId))
            Notifications.discardNotification(root.shownId);
        root.shownId = null;
    }
    function publish() {
        root.withdraw();
        if (!PhoneCallService.active)
            return;
        const actions = [];
        if (root.canAct) {
            if (root.ringing)
                actions.push({ identifier: "__qs_phonecall_answer", text: Translation.tr("Answer") });
            if (root.ringing && PhoneCallService.canUsePc && !PhoneCallService.pcAudioAuto)
                actions.push({ identifier: "__qs_phonecall_answerhere", text: Translation.tr("Answer on this computer") });
            actions.push({ identifier: "__qs_phonecall_end", text: root.ringing ? Translation.tr("Decline") : Translation.tr("End call") });
        }
        root.shownId = Notifications.publishInternalNotification({
            appName: Translation.tr("Phone"),
            summary: PhoneCallService.displayName,
            body: !root.ringing ? Translation.tr("On a call")
                : root.canAct ? Translation.tr("Incoming call") : Translation.tr("Incoming call · answer on the phone"),
            image: PhoneCallService.avatarPath,
            category: "call",
            urgency: "critical",
            expireTimeout: root.ringing ? 90000 : 8000,
            actions: actions
        });
    }

    Component.onCompleted: root.publish()
    Component.onDestruction: root.withdraw()

    Connections {
        target: PhoneCallService
        function onCallStateChanged() {
            root.publish();
        }
        // ADB may only answer a moment after the first ring.
        function onControllableChanged() {
            if (PhoneCallService.active)
                root.publish();
        }
        function onDisplayNameChanged() {
            if (PhoneCallService.active)
                root.publish();
        }
        function onAvatarPathChanged() {
            if (PhoneCallService.active)
                root.publish();
        }
    }
    Connections {
        target: Notifications
        function onInternalActionInvoked(identifier) {
            if (identifier === "__qs_phonecall_answer")
                PhoneCallService.answer();
            else if (identifier === "__qs_phonecall_answerhere")
                PhoneCallService.answerOnPc();
            else if (identifier === "__qs_phonecall_end")
                PhoneCallService.decline();
        }
    }
}
