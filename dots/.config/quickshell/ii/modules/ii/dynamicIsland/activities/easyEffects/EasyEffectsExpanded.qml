pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.dynamicIsland.activities.parts

/**
 * EasyEffects: the preset in use and the device it plays on, the device's presets to pick
 * from (the family of its default one, or all of them, as the app's settings say), the
 * effects themselves on or off, and the way to the app.
 *
 * It asks EasyEffects to keep its state fresh only while it exists, which is while the
 * card is open.
 */
Item {
    id: root
    anchors.fill: parent

    readonly property var presets: EasyEffects.devicePresets
    readonly property string current: EasyEffects.outputPreset
    readonly property bool bypassed: EasyEffects.bypassed
    readonly property bool empty: root.presets.length === 0
    onCurrentChanged: {
        portrait.nudge();
        Qt.callLater(() => strip.reveal(false));
    }
    onBypassedChanged: portrait.nudge()
    readonly property var heroItems: [portrait]

    // ── Geometry: declared, so the box answers to the content and not to the card ──
    readonly property real margin: 22
    readonly property real gap: 16
    readonly property real preferredExpandedWidth: 400
    readonly property real preferredExpandedRadius: Math.round(1.4 * Appearance.rounding.large)
    readonly property real inner: root.preferredExpandedWidth - 2 * root.margin
    readonly property real listY: root.margin + portrait.size + root.gap
    readonly property real listHeight: 40
    readonly property real preferredExpandedHeight: root.listY + root.listHeight + root.gap + 52 + root.margin
    implicitHeight: root.preferredExpandedHeight

    Component.onCompleted: EasyEffects.hold("islandCard", true)
    Component.onDestruction: EasyEffects.hold("islandCard", false)

    // Resting on the bubble opens this card under a pointer that may have come to
    // scroll it, so the card switches presets on a scroll just like the bubble does.
    property real wheelDelta: 0
    WheelHandler {
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => {
            root.wheelDelta += event.angleDelta.y;
            if (Math.abs(root.wheelDelta) < 120)
                return;
            EasyEffects.cyclePreset(root.wheelDelta > 0 ? -1 : 1, false);
            root.wheelDelta = 0;
        }
    }

    DevicePortrait {
        id: portrait
        x: root.margin
        y: root.margin
        size: 88
        source: ""
        connected: !root.bypassed
        symbol: EasyEffects.iconFor(root.current)
        shape: root.bypassed ? MaterialShape.Shape.Circle : MaterialShape.Shape.Clover8Leaf
    }
    Column {
        anchors.verticalCenter: portrait.verticalCenter
        x: portrait.x + portrait.size + 18
        width: root.margin + root.inner - x
        CardTitle {
            width: parent.width
            text: Audio.friendlyDeviceName(EasyEffects.outputDevice)
        }
        StyledText {
            width: parent.width
            text: root.current !== "" ? EasyEffects.shortName(root.current) : Translation.tr("No preset")
            textFormat: Text.PlainText
            // A name too long for the line takes two, smaller.
            readonly property bool long: text.length > 20
            wrapMode: long ? Text.Wrap : Text.NoWrap
            maximumLineCount: long ? 2 : 1
            elide: Text.ElideRight
            fontSizeMode: long ? Text.FixedSize : Text.HorizontalFit
            minimumPixelSize: 20
            font.family: Appearance.font.family.title
            font.pixelSize: long ? 20 : 28
            font.variableAxes: ({ "wght": 740, "wdth": 104, "ROND": 100 })
            color: Appearance.colors.colOnLayer0
            opacity: root.bypassed ? 0.62 : 1
        }
        StyledText {
            width: parent.width
            visible: root.bypassed
            text: Translation.tr("Effects bypassed")
            elide: Text.ElideRight
            font.pixelSize: Appearance.font.pixelSize.normal
            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 560 })
            color: Appearance.colors.colSubtext
        }
    }

    // ── The presets: one row, however many there are ─────────────────────────
    Flickable {
        id: strip
        visible: !root.empty
        // From one side of the card to the other: what does not fit goes out of focus there.
        y: root.listY - room
        width: root.preferredExpandedWidth
        height: root.listHeight + 2 * room
        readonly property real room: 8
        readonly property bool overflows: chips.natural > root.inner
        leftMargin: root.margin
        rightMargin: root.margin
        contentWidth: chips.width
        contentHeight: height
        flickableDirection: Flickable.HorizontalFlick
        interactive: strip.overflows
        boundsBehavior: Flickable.DragOverBounds
        /** What is hidden past each end, as the blur's strength there. */
        readonly property real before: Math.max(0, Math.min(1, (strip.contentX + strip.leftMargin) / 28))
        readonly property real after: Math.max(0, Math.min(1, (strip.contentWidth + strip.rightMargin - strip.width - strip.contentX) / 28))

        layer.enabled: strip.overflows && GraphicsInfo.api !== GraphicsInfo.Software
        layer.effect: EdgeBlur {
            band: 72
            maxRadius: 11
            startAmount: strip.before
            endAmount: strip.after
            edgeOpacity: 0.1
        }

        /** The one in use in the middle, its neighbours on both sides. */
        function reveal(atOnce) {
            glide.stop();
            const at = root.presets.indexOf(root.current);
            const chip = at < 0 ? null : chipsOf.itemAt(at);
            const first = -strip.leftMargin, last = Math.max(first, strip.contentWidth + strip.rightMargin - strip.width);
            const x = chip ? Math.max(first, Math.min(last, chip.x + chip.width / 2 - strip.width / 2)) : first;
            if (atOnce || Appearance.reducedMotion) {
                strip.contentX = x;
                return;
            }
            glide.to = x;
            glide.start();
        }
        property bool settled: false
        onContentWidthChanged: Qt.callLater(() => strip.reveal(!strip.settled))
        Component.onCompleted: Qt.callLater(() => {
            strip.reveal(true);
            Qt.callLater(() => strip.settled = true);
        })
        onMovementStarted: glide.stop()
        NumberAnimation {
            id: glide
            target: strip
            property: "contentX"
            duration: Appearance.animation.elementMoveEnter.duration
            easing.type: Easing.OutCubic
        }
        TouchpadScrollHandler {
            flickable: strip
            orientation: Qt.Horizontal
            // The wheel switches presets; only a sideways scroll moves the row.
            sidewaysOnly: true
        }

        Row {
            id: chips
            y: strip.room
            spacing: 6
            /** As wide as the names ask for; with room to spare the chips share it. */
            readonly property real natural: {
                let sum = (chipsOf.count - 1) * chips.spacing;
                for (let i = 0; i < chipsOf.count; i++)
                    sum += chipsOf.itemAt(i)?.natural ?? 0;
                return sum;
            }
            readonly property real share: strip.overflows || chipsOf.count < 2 ? 0 : (root.inner - chips.natural) / chipsOf.count
            Repeater {
                id: chipsOf
                model: root.presets
                delegate: TrayChip {
                    id: chip
                    required property string modelData
                    readonly property string name: EasyEffects.shortName(chip.modelData)
                    readonly property real natural: chip.contentRowWidth + 30
                    implicitWidth: chip.natural + chips.share
                    implicitHeight: root.listHeight
                    toggled: chip.modelData === root.current
                    symbol: EasyEffects.iconFor(chip.modelData)
                    label: chip.name.length > 24 ? chip.name.slice(0, 23).trim() + "…" : chip.name
                    Accessible.name: chip.name
                    // Not announced: the card says it, and the pill would push the card off the pointer.
                    onClicked: EasyEffects.loadPreset(chip.modelData, "output", false)
                }
            }
        }
    }
    StyledText {
        id: note
        visible: root.empty
        x: root.margin
        y: root.listY
        width: root.inner
        height: root.listHeight
        verticalAlignment: Text.AlignVCenter
        wrapMode: Text.WordWrap
        text: Translation.tr("No presets yet. Create one in the EasyEffects app.")
        font.pixelSize: Appearance.font.pixelSize.small
        color: Appearance.colors.colSubtext
    }

    // ── On, off, and the app ─────────────────────────────────────────────────
    NeuralGroup {
        x: root.margin
        y: root.listY + root.listHeight + root.gap
        width: root.inner
        height: 52
        IconAction {
            materialIcon: root.empty ? "power_settings_new" : "open_in_new"
            hint: !root.empty ? Translation.tr("Open EasyEffects")
                : root.bypassed ? Translation.tr("Turn effects back on") : Translation.tr("Bypass all effects")
            onClicked: root.empty ? EasyEffects.toggleBypass() : GlobalStates.openEasyEffectsApp("presets")
        }
        NeuralButton {
            x: 60
            width: parent.width - x
            height: 52
            minimumWidth: 0
            lightIndex: 2
            // With nothing to pick, the app is the way on; bypassed, the way back is.
            tone: root.empty || root.bypassed ? NeuralButton.Tone.Primary : NeuralButton.Tone.Tonal
            materialIcon: root.empty ? "open_in_new" : "power_settings_new"
            iconSize: 24
            mainText: root.empty ? Translation.tr("Open EasyEffects")
                : root.bypassed ? Translation.tr("Turn effects back on") : Translation.tr("Bypass all effects")
            textWidth: 112
            textSize: Appearance.font.pixelSize.large
            onClicked: root.empty ? GlobalStates.openEasyEffectsApp("presets") : EasyEffects.toggleBypass()
        }
    }
}
