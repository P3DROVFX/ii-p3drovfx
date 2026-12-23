import QtQuick
import qs.modules.common.widgets
import qs.music

// Button of the marquee and curtain Now Playing: a block of any size and corners in the
// stage's own colours, icon and optional label centred as one group.
RippleButton {
    id: root
    property string symbol: ""
    property string label: text            // accessible name and tooltip; `text` is what shows
    property real iconPx: MusicStyle.iconNormal
    property bool filled: true
    property bool busy: false
    property bool selected: false
    property bool wheelVolume: false
    property color bg: MusicStyle.colLayer2
    property color bgHover: MusicStyle.colLayer2Hover
    property color bgActive: MusicStyle.colLayer2Active
    property color ink: MusicStyle.colOnSurface
    property color selectedBg: MusicStyle.colPrimary
    property color selectedInk: MusicStyle.colOnPrimary
    // Corners: one value, or [topLeft, topRight, bottomRight, bottomLeft].
    property var corners: height / 2
    property real pad: MusicStyle.gapLarge
    readonly property color content: root.selected ? root.selectedInk : root.ink
    readonly property real pressCorner: Math.min(MusicStyle.radiusSmall, height / 2)
    function corner(i: int): real {
        if (root.down) return root.pressCorner;
        const v = root.selected && root.text.length > 0 ? height / 2
            : typeof root.corners === "number" ? root.corners : root.corners[i];
        return Math.min(v, height / 2, width / 2);
    }

    padding: 0
    leftPadding: 0
    rightPadding: 0
    topPadding: 0
    bottomPadding: 0
    leftInset: 0
    rightInset: 0
    topInset: 0
    bottomInset: 0
    implicitHeight: 48
    implicitWidth: root.text ? group.implicitWidth + root.pad * 2 : implicitHeight
    animationsEnabled: MusicStyle.animate
    topLeftRadius: root.corner(0)
    topRightRadius: root.corner(1)
    bottomRightRadius: root.corner(2)
    bottomLeftRadius: root.corner(3)
    Behavior on topLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    Behavior on topRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    Behavior on bottomRightRadius { enabled: MusicStyle.animate; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    Behavior on bottomLeftRadius { enabled: MusicStyle.animate; NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    colBackground: root.selected ? root.selectedBg : root.bg
    colBackgroundHover: root.selected ? Qt.tint(root.selectedBg, Qt.rgba(root.selectedInk.r, root.selectedInk.g, root.selectedInk.b, 0.1)) : root.bgHover
    colBackgroundActive: root.selected ? Qt.tint(root.selectedBg, Qt.rgba(root.selectedInk.r, root.selectedInk.g, root.selectedInk.b, 0.18)) : root.bgActive
    colRipple: colBackgroundActive
    opacity: root.enabled || root.busy ? 1 : MusicStyle.disabledOpacity
    Accessible.role: Accessible.Button
    Accessible.name: root.label

    contentItem: Item {
        Row {
            id: group
            anchors.centerIn: parent
            spacing: MusicStyle.gapSmall
            Item {
                visible: root.symbol.length > 0
                anchors.verticalCenter: parent.verticalCenter
                width: root.iconPx
                height: root.iconPx
                MusicIcon {
                    anchors.centerIn: parent
                    visible: !root.busy
                    symbol: root.symbol
                    filled: root.filled
                    size: root.iconPx
                    color: root.content
                }
                MaterialLoadingIndicator {
                    anchors.centerIn: parent
                    visible: root.busy
                    loading: root.busy
                    implicitSize: root.iconPx
                    color: "transparent"
                    shapeColor: root.content
                }
            }
            MusicText {
                visible: root.text.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: root.text
                color: root.content
                font.pixelSize: MusicStyle.textLabelSize
                font.weight: MusicStyle.textTitleRowWeight
            }
        }
    }
    WheelHandler {
        enabled: root.wheelVolume
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
        onWheel: event => MusicPlayer.adjustVolume(event.angleDelta.y > 0 ? 0.05 : -0.05)
    }
    MusicFocusRing {
        target: root
        radiusValue: root.topLeftRadius
        ringColor: root.ink
    }
    // A ToolTip is a full Popup: only while hovered, and only when the name is not on screen.
    Loader {
        anchors.fill: parent
        active: root.hovered && root.label.length > 0 && root.label !== root.text
        sourceComponent: MusicToolTip {
            requireOverlay: false
            text: root.label
        }
    }
}
