import QtQuick
import QtQuick.Window
import Quickshell
import qs.modules.common.widgets
import qs.services
import qs.iitools
import qs.monitor
import qs.monitor.components

/**
 * Where the phone's screen shows. The picture is scrcpy's own window: the stage keeps an empty
 * place for it, and the shell lays the window over that place (PhoneMirrorService.host), so touch,
 * keyboard and quality are scrcpy's and nothing is captured twice.
 */
NeuralCard {
    id: root
    property bool bare: false // no floating bar over its foot
    property Flickable view // the page that scrolls it, when one does
    readonly property var mirror: PhoneLink.mirror
    readonly property bool inside: ToolsStore.mirrorHere || root.mirror.embed === "live"
    readonly property bool framed: root.inside && root.mirror.embed !== "idle"
    readonly property bool windowed: root.mirror.window === "live"
    readonly property bool going: ToolsStore.mirrorState === "busy" || ToolsStore.mirrorHere && root.mirror.embed === "idle"
    readonly property bool failed: root.mirror.error !== "" && !root.going && !root.windowed
    readonly property string where: PhoneLink.device.adb || "USB"

    radius: MonitorStyle.radiusCard
    busy: root.going
    outcome: root.failed ? NeuralCard.Outcome.Failed : NeuralCard.Outcome.Settled

    // ── The place for the window ────────────────────────────────────────
    readonly property real foot: root.bare ? 18 : 102
    readonly property real roomHeight: Math.min(640, root.height - 18 - root.foot)
    readonly property real phoneWidth: Math.min(root.width - 36 - 60 - 16, root.roomHeight * root.mirror.aspect)
    readonly property real phoneHeight: root.phoneWidth / Math.max(0.2, root.mirror.aspect)
    readonly property bool covered: ToolsStore.sheet !== "" && root.Window.width <= 760

    property bool settled: true
    /// Where the place is in the window, in its own pixels; null while there is none to give.
    function spot(): var {
        if (!root.framed || root.covered || !root.visible || !root.Window.window?.visible)
            return null;
        const at = place.mapToItem(null, 0, 0), to = place.mapToItem(null, place.width, place.height);
        // Partly scrolled away: a window cannot be cut, so it leaves until it fits again.
        if (at.y < 60 || to.y > root.Window.height)
            return null;
        return { pid: Quickshell.processId, x: at.x, y: at.y, width: to.x - at.x, height: to.y - at.y, radius: 28 * (to.x - at.x) / Math.max(1, place.width) };
    }
    property string _told: ""
    function tell(): void {
        const spot = root.spot();
        const key = JSON.stringify(spot);
        if (key !== root._told) {
            root._told = key;
            root.settled = false;
            still.restart();
            PhoneLink.ask("mirror.host", spot && Object.assign(spot, { settled: false }));
        }
    }
    Timer {
        id: still
        interval: 180
        onTriggered: {
            root.settled = true;
            const spot = root.spot();
            if (spot)
                PhoneLink.ask("mirror.host", Object.assign(spot, { settled: true }));
        }
    }
    // While mirroring here, the place is compared once a frame-ish and sent only when it moved.
    Timer {
        interval: 50
        repeat: true
        running: root.framed
        onTriggered: root.tell()
    }
    onInsideChanged: root.inside ? ask.restart() : root.release()
    Component.onCompleted: if (root.inside) ask.restart()
    // The mirror starts when it has a place to go to, and goes when the page does.
    Timer {
        id: ask
        interval: 60
        onTriggered: {
            if (!root.inside)
                return;
            const at = root.mapToItem(null, (root.width - root.phoneWidth) / 2, 18);
            PhoneLink.ask("mirror.host", { pid: Quickshell.processId, x: at.x, y: at.y, width: root.phoneWidth, height: root.phoneHeight, settled: true, radius: 28 });
        }
    }
    function release(): void {
        ask.stop();
        still.stop();
        root._told = "";
        PhoneLink.ask("mirror.host", null);
    }
    Component.onDestruction: {
        if (root.inside) {
            root.release();
            ToolsStore.mirrorHere = false;
        }
    }

    Row {
        id: phone
        visible: root.framed
        x: (root.width - width) / 2
        y: 18 + (root.roomHeight - height) / 2
        height: root.phoneHeight
        spacing: 16
        Rectangle {
            width: root.phoneWidth
            height: parent.height
            radius: 34
            color: "#0b0b0e"
            Rectangle {
                id: place
                anchors.fill: parent
                anchors.margins: 6
                radius: 28
                color: "black"
                MaterialSymbol { anchors.centerIn: parent; visible: !root.mirror.attached; text: "smart_display"; iconSize: 48; color: Qt.rgba(1, 1, 1, 0.4) }
            }
        }
        Rectangle {
            anchors.verticalCenter: parent.verticalCenter
            width: 54
            height: keys.height + 10
            radius: 28
            color: MonitorStyle.hi
            Column {
                id: keys
                x: 5
                y: 5
                spacing: 3
                Repeater {
                    model: [["arrow_back", Translation.tr("Back"), "back"], ["circle", Translation.tr("Home"), "home"], ["crop_square", Translation.tr("Recents"), "recents"], ["volume_up", Translation.tr("Volume up"), "up"], ["volume_down", Translation.tr("Volume down"), "down"],
                        ["notifications", Translation.tr("Notifications"), "shade"], ["power_settings_new", Translation.tr("Power"), "power"], ["open_in_new", Translation.tr("Open in a window"), ""]]
                    RoundButton {
                        required property var modelData
                        quiet: true
                        ink: MonitorStyle.tx
                        icon: modelData[0]
                        text: modelData[1]
                        onClicked: modelData[2] ? PhoneLink.ask("mirror.key", modelData[2]) : ToolsStore.openMirrorWindow()
                    }
                }
            }
        }
    }

    // ── Without one ─────────────────────────────────────────────────────
    BigMessage {
        visible: !root.framed
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(18, (root.height - (root.bare ? 0 : 84) - height) / 2)
        width: Math.min(440, root.width - 36)
        titleSize: root.width < 460 ? 26 : 34
        shapeSize: root.height < 520 ? 96 : 136
        icon: !root.mirror.available ? "download" : root.windowed ? "open_in_new" : root.failed ? "phonelink_off" : "smart_display"
        shape: root.windowed ? MaterialShape.Shape.Cookie12Sided : root.going ? MaterialShape.Shape.Sunny : root.failed ? MaterialShape.Shape.Cookie6Sided : MaterialShape.Shape.Cookie9Sided
        tone: "primary"
        title: !root.mirror.available ? Translation.tr("scrcpy is missing") : root.windowed ? Translation.tr("The screen is in a window") : root.going ? Translation.tr("Starting the mirror") : root.failed ? Translation.tr("The mirror dropped") : Translation.tr("The phone's screen, here")
        body: !root.mirror.available ? Translation.tr("Install scrcpy and android-tools to see and control the phone.")
            : root.windowed ? Translation.tr("The mirror is in a scrcpy window of its own.")
            : root.going ? Translation.tr("Connecting to ADB on %1.").arg(root.where)
            : root.failed ? root.mirror.error
            : PhoneLink.device.adb ? Translation.tr("Touch, scroll and type on the phone from the PC. ADB ready on %1.").arg(root.where) : Translation.tr("Touch, scroll and type on the phone from the PC. Plug in the cable or turn on wireless debugging on the phone.")
        NeuralButton {
            tone: NeuralButton.Tone.Primary
            textWidth: 125
            mainText: !root.mirror.available ? Translation.tr("How to install") : root.going ? Translation.tr("Cancel") : root.windowed ? Translation.tr("Focus the window") : root.failed ? Translation.tr("Try again") : ToolsStore.settings.embed ? Translation.tr("Mirror here") : Translation.tr("Open window")
            onClicked: !root.mirror.available ? ToolsStore.openDeps("mirror") : root.going ? ToolsStore.stopMirror() : root.windowed ? PhoneLink.ask("mirror.focus") : ToolsStore.startMirror()
        }
        NeuralButton {
            readonly property bool back: root.windowed
            visible: root.mirror.available && !root.going && (back || ToolsStore.settings.embed)
            lightIndex: 2
            materialIcon: back ? "pip_exit" : "open_in_new"
            mainText: back ? Translation.tr("Bring it here") : Translation.tr("Open in a window")
            onClicked: {
                if (back) {
                    PhoneLink.ask("mirror.stop");
                    ToolsStore.settings.embed = true;
                    ToolsStore.mirrorHere = true;
                } else {
                    ToolsStore.openMirrorWindow();
                }
            }
        }
    }
}
