import QtQuick
import qs.modules.common.widgets
import qs.music

RippleButton {
    id: root

    property string symbol: ""
    property string label: ""
    property int size: MusicStyle.iconButton
    property real iconPx: MusicStyle.iconNormal
    property string kind: "text-neutral"
    property bool fillIcon: false
    property bool pressedState: false
    property bool busy: false
    property bool isEnabled: true
    property color customIconColor: "transparent"

    readonly property string effectiveKind: root.pressedState ? "filled" : root.kind
    readonly property color colContent: (!root.pressedState && root.customIconColor.a > 0)
        ? root.customIconColor
        : MusicStyle.btnFg(root.effectiveKind)

    padding: 0
    leftPadding: 0
    rightPadding: 0
    topPadding: 0
    bottomPadding: 0
    leftInset: 0
    rightInset: 0
    topInset: 0
    bottomInset: 0

    implicitWidth: root.size
    implicitHeight: root.size

    buttonRadius: MusicStyle.pill(root.size)
    buttonRadiusPressed: MusicStyle.radiusSmall
    animationsEnabled: MusicStyle.animate
    enabled: !root.busy && root.isEnabled
    opacity: root.isEnabled ? 1 : MusicStyle.disabledOpacity

    colBackground: MusicStyle.btnBg(root.effectiveKind)
    colBackgroundHover: MusicStyle.btnBgHover(root.effectiveKind)
    colBackgroundActive: MusicStyle.btnRipple(root.effectiveKind)
    colRipple: MusicStyle.btnRipple(root.effectiveKind)

    Accessible.name: root.label
    Accessible.checkable: root.pressedState
    Accessible.checked: root.pressedState

    contentItem: Item {
        MusicIcon {
            id: iconItem
            objectName: "musicIconButtonGlyph"
            anchors.centerIn: parent
            visible: !root.busy
            symbol: root.symbol
            size: root.iconPx
            color: root.colContent
        }

        MaterialLoadingIndicator {
            anchors.centerIn: parent
            visible: root.busy
            loading: root.busy
            implicitSize: root.iconPx
            color: "transparent"
            shapeColor: root.colContent
        }

        Rectangle {
            visible: MusicStyle.debugCentering
            x: Math.round(parent.width / 2)
            y: 0
            width: 1
            height: parent.height
            color: MusicStyle.colError
        }
        Rectangle {
            visible: MusicStyle.debugCentering
            x: 0
            y: Math.round(parent.height / 2)
            width: parent.width
            height: 1
            color: MusicStyle.colError
        }
    }

    MusicFocusRing {
        target: root
        radiusValue: root.buttonEffectiveRadius
    }

    // A ToolTip is a full Popup: build it only while hovered (RAM, §11.5).
    Loader {
        anchors.fill: parent
        active: root.hovered && root.label.length > 0
        sourceComponent: StyledToolTip {
            requireOverlay: false
            text: root.label
        }
    }
}
