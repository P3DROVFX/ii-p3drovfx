import QtQuick
import QtQuick.Layouts
import qs.monitor

/// Transient pill message at the bottom center, with an optional action button.
Rectangle {
    id: root
    property string shownText: ""
    property string shownAction: ""
    property var shownRun: null
    readonly property bool hasAction: root.shownAction.length > 0
    readonly property bool showing: MonitorStore.notice !== null

    Connections {
        target: MonitorStore
        function onNoticeChanged() {
            const n = MonitorStore.notice;
            if (n) {
                root.shownText = n.text && n.text !== "undefined" ? String(n.text) : "";
                root.shownAction = n.action && n.action !== "undefined" ? String(n.action) : "";
                root.shownRun = n.run ?? null;
                if (!MonitorStyle.still && root.opacity < 0.01) enterAnim.restart();
            }
        }
    }

    implicitWidth: row.implicitWidth + 32
    implicitHeight: 56
    radius: 28
    color: MonitorStyle.tx
    enabled: root.showing
    visible: root.opacity > 0.01
    opacity: root.showing ? 1 : 0

    transform: Translate { id: slide; y: 0 }

    Behavior on opacity {
        enabled: !MonitorStyle.still
        NumberAnimation { duration: MonitorStyle.spatial; easing.type: Easing.BezierSpline; easing.bezierCurve: MonitorStyle.decel }
    }

    NumberAnimation {
        id: enterAnim
        target: slide
        property: "y"
        from: MonitorStyle.still ? 0 : 40
        to: 0
        duration: MonitorStyle.spatial
        easing.type: Easing.BezierSpline
        easing.bezierCurve: MonitorStyle.decel
    }

    RowLayout {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
        anchors.leftMargin: 24
        spacing: 12

        MText {
            Layout.rightMargin: root.hasAction ? 0 : 16
            text: root.shownText
            size: 16
            axes: MonitorStyle.axesText
            color: MonitorStyle.bg
        }

        DynCard {
            visible: root.hasAction
            Layout.preferredHeight: 40
            Layout.preferredWidth: actionWord.implicitWidth + 36
            Layout.fillHeight: false
            radii: pressed ? 14 : 20
            base: MonitorStyle.alpha(MonitorStyle.bg, 0.18)
            tinted: false
            clickable: true
            label: root.shownAction
            onClicked: {
                const fn = root.shownRun;
                MonitorStore.notice = null;
                if (fn)
                    fn();
            }

            MText {
                id: actionWord
                anchors.centerIn: parent
                text: root.shownAction
                size: 15
                axes: MonitorStyle.axesStrong
                color: MonitorStyle.bg
            }
        }
    }
}
