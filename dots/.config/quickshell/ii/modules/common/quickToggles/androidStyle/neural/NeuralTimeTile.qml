pragma ComponentBehavior: Bound

import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets

// Shared transport for the three Clock tools. On a single small cell the
// reading itself is the play/pause target. Larger tiles separate the primary
// control, the instrument, and finally the tool's own detail rows.
NeuralTile {
    id: root

    required property string tab
    required property string caption
    required property string reading
    required property bool running
    required property Component instrument
    required property string badge
    required property real progress
    property string primaryIcon: running ? "pause" : "play_arrow"
    property string primaryLabel: running ? Translation.tr("Pause") : Translation.tr("Start")
    property string secondaryIcon: ""
    property string secondaryLabel: ""
    property bool secondaryText: false
    property Component details
    property int detailCount: 0
    signal toggle()
    signal secondary()

    readonly property bool strip: roomHeight < 73
    readonly property bool tiny: strip && roomWidth < 120
    readonly property bool portrait: !strip && (roomWidth < 132 || roomHeight > roomWidth * 1.05)
    readonly property real gap: Math.max(5, Math.min(12, Math.round(shortSide * 0.045)))
    readonly property int detailRows: Math.max(0, Math.min(detailCount, Math.floor((roomHeight - (portrait ? 173 : 123)) / 32)))
    readonly property real freeHeight: roomHeight - (detailRows ? detailRows * 32 + gap : 0)
    readonly property real mainHeight: portrait ? Math.min(freeHeight, roomWidth * 2.25 + 66) : freeHeight
    readonly property real topInset: (freeHeight - mainHeight) / 2
    readonly property real controlSize: Math.min(50, Math.floor(strip ? Math.min(42, mainHeight * 0.88)
        : Math.max(28, Math.min(roomWidth * 0.42, mainHeight * (portrait ? 0.25 : 0.36)))))
    readonly property real secondaryWidth: secondaryText ? Math.max(54, controlSize) : controlSize
    readonly property bool secondaryFits: (secondaryIcon !== "" || secondaryText)
        && (strip ? roomWidth >= 255 : roomWidth >= controlSize + secondaryWidth + gap)
    readonly property real artSize: Math.max(0, Math.floor(strip
        ? (roomWidth >= 208 ? mainHeight * 0.92 : 0)
        : portrait ? Math.min(roomWidth * 0.96, (mainHeight - controlSize) * 0.51, mainHeight - controlSize - 68)
        : Math.min(mainHeight * 0.96, roomWidth * 0.354)))
    readonly property bool hasArt: artSize >= 32
    readonly property real sideArt: !portrait && hasArt ? artSize + gap : 0
    readonly property bool canOpen: Config.options.clockApp?.enable ?? true

    function openTool(): void {
        GlobalStates.openClockApp(tab);
    }
    actionName: tiny ? primaryLabel : canOpen ? tooltipText : ""
    onActivated: tiny ? toggle() : openTool()

    Loader {
        id: art
        active: root.hasArt
        sourceComponent: root.instrument
        width: root.artSize
        height: width
        x: root.portrait ? (parent.width - width) / 2 : root.strip ? 0 : parent.width - width
        y: root.topInset + (root.mainHeight - height - (root.portrait ? root.gap + readout.height : 0)) / 2
    }

    Item {
        id: readout
        width: parent.width - root.sideArt - (root.strip && !root.tiny ? buttons.width + root.gap : 0)
        height: root.portrait ? Math.min(root.mainHeight - (root.hasArt ? root.artSize + root.gap : 0),
            root.controlSize + root.gap + width * 0.52 + 22) : root.mainHeight
        x: root.strip ? root.sideArt : 0
        y: root.portrait && root.hasArt ? art.y + art.height + root.gap : root.topInset + (root.mainHeight - height) / 2

        TileLabel {
            id: heading
            width: parent.width
            height: visible ? Math.min(27, Math.max(15, Math.round(parent.height * 0.2))) : 0
            visible: !root.tiny && (!root.strip || (width >= 115 && root.roomHeight >= 42))
            horizontalAlignment: root.portrait ? Text.AlignHCenter : Text.AlignLeft
            text: root.caption
            color: root.running ? Appearance.colors.colPrimary : Appearance.colors.colOnSurfaceVariant
            font.pixelSize: Math.min(19, Math.round(height * 0.72) || 10)
            fontSizeMode: Text.HorizontalFit
        }
        TileLabel {
            id: value
            objectName: "duration"
            y: root.tiny ? miniature.height : heading.height
            width: parent.width
            height: Math.max(0, parent.height - y - (root.strip ? 0 : root.controlSize + root.gap))
            display: true
            stretch: 102
            horizontalAlignment: root.portrait || root.tiny ? Text.AlignHCenter : Text.AlignLeft
            text: root.reading
        }
        // Even one cell identifies the tool and shows its progress.
        Item {
            id: miniature
            visible: root.tiny
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width * 0.87
            height: Math.min(18, parent.height * 0.38)

            MaterialSymbol {
                anchors.verticalCenter: parent.verticalCenter
                text: root.badge
                iconSize: Math.round(miniature.height * 0.93)
                color: Appearance.colors.colPrimary
            }
            Rectangle {
                anchors.centerIn: parent
                width: Math.max(4, parent.width - 2 * (miniature.height + 2))
                height: 3
                radius: 1.5
                color: Qt.alpha(Appearance.colors.colPrimary, 0.24)
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, root.progress))
                    height: parent.height
                    radius: parent.radius
                    color: Appearance.colors.colPrimary
                }
            }
            MaterialSymbol {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.primaryIcon
                iconSize: Math.round(miniature.height)
                fill: 1
                color: Appearance.colors.colPrimary
            }
        }
    }

    Row {
        id: buttons
        visible: !root.tiny
        spacing: root.gap
        x: root.strip ? parent.width - width : root.portrait ? (parent.width - width) / 2 : 0
        y: root.strip ? (root.mainHeight - height) / 2 : readout.y + readout.height - height

        TileAction {
            id: play
            objectName: "toggle"
            readonly property real space: root.strip ? root.controlSize : readout.width - (root.secondaryFits ? root.secondaryWidth + root.gap : 0)
            width: Math.min(space, Math.max(root.controlSize * 1.52, implicitWidth))
            height: root.controlSize
            tone: NeuralButton.Tone.Primary
            label: root.primaryLabel
            materialIcon: root.primaryIcon
            emphasized: root.running
            showLabel: space >= 115
            onClicked: root.toggle()
        }
        TileAction {
            objectName: "secondary"
            visible: root.secondaryFits
            width: root.secondaryWidth
            height: root.controlSize
            showLabel: root.secondaryText
            textSize: Math.min(13, height * 0.42)
            horizontalPadding: 3
            label: root.secondaryLabel
            materialIcon: root.secondaryIcon
            onClicked: root.secondary()
        }
    }

    Loader {
        active: root.detailRows > 0
        sourceComponent: root.details
        y: root.topInset + root.mainHeight + root.gap
        width: parent.width
        height: root.detailRows * 32
    }
}
