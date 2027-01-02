import QtQuick
import qs.modules.common
import qs.services
import qs.modules.common.panels.lock
import qs.modules.ii.lock

// Kept behind a URL loader so the lock and widget dependencies compile
// independently of the settings controls, and only for the built-in lock.
Item {
    id: root
    property string monitorName: ""

    readonly property var sampleNotifications: {
        const now = Date.now();
        const make = (index, appName, summary, body) => ({
            "notificationId": -1 - index,
            "appName": appName,
            "appIcon": "",
            "image": "",
            "summary": summary,
            "body": body,
            "time": now - index * 7 * 60000,
            "urgency": "normal",
            "isTransient": false
        });
        return [
            make(0, Translation.tr("Messages"), Translation.tr("Ana"), Translation.tr("Are we still on for tonight?")),
            make(1, Translation.tr("Calendar"), Translation.tr("Team sync in 15 minutes"), Translation.tr("Video call")),
            make(2, Translation.tr("Mail"), Translation.tr("Your order has shipped"), Translation.tr("Arrives on Thursday")),
            make(3, Translation.tr("Messages"), Translation.tr("Leo"), Translation.tr("Sent a photo")),
            make(4, Translation.tr("System"), Translation.tr("Updates available"), Translation.tr("12 packages can be upgraded"))
        ];
    }

    Loader {
        anchors.fill: parent
        active: !Config.hostedLockLayout
        sourceComponent: LockWidgetLayer {
            monitorName: root.monitorName
        }
    }

    LockSurface {
        anchors.fill: parent
        interactive: false
        sampleNotifications: root.sampleNotifications
        context: LockPreviewContext {
            id: previewContext
        }
        // A few typed characters, so the field shows the characters' look. The numeral layouts
        // show the clock at rest: typing is another state of theirs.
        readonly property string sampleText: Config.numeralLockLayout ? "" : "preview"
        onSampleTextChanged: previewContext.currentText = sampleText
        Component.onCompleted: previewContext.currentText = sampleText
    }
}
