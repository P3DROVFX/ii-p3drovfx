pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.bar.widgets.indicators

Item {
    required property var host
    id: recording
    readonly property int seconds: (Persistent.states.screenRecord && Persistent.states.screenRecord.seconds) || 0
    readonly property string timeText: {
        const s = recording.seconds;
        const hours = Math.floor(s / 3600);
        const clock = String(Math.floor((s % 3600) / 60)).padStart(2, "0") + ":" + String(s % 60).padStart(2, "0");
        return hours > 0 ? String(hours) + ":" + clock : clock;
    }
    readonly property real preferredWidth: row.implicitWidth + 2 * host.endPadding
    readonly property var heroItems: [recordingDot, recordingTime]

    Row {
        id: row
        anchors.centerIn: parent
        spacing: 7

        // Still on purpose: the digits are what move.
        Rectangle {
            id: recordingDot
            anchors.verticalCenter: parent.verticalCenter
            width: 9
            height: 9
            radius: 4.5
            // The saturated red; plain `colError` is the pale tone meant for text.
            color: Appearance.colors.colErrorContainer
        }

        RecordTimerText {
            id: recordingTime
            anchors.verticalCenter: parent.verticalCenter
            value: recording.timeText
            pixelSize: Appearance.font.pixelSize.small
            colText: host.colText
            animate: !Appearance.reducedMotion
        }
    }
}
