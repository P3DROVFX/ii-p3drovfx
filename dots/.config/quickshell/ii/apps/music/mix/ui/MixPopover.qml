// Scrim-less anchored popover card on the scene. Flips upward when space below is tight,
// clamps inside the parent window, closes on outside click or Esc, animates scale+fade.
import QtQuick
import QtQuick.Effects
import qs.music

Item {
    id: root

    property bool opened: false
    property Item anchorItem: null
    property real cardWidth: MusicStyle.mixPopoverWidth
    property real cardRadius: 28
    property real cardPadding: 16
    property color cardColor: MusicStyle.colSurfaceHigh
    property real margin: 12
    property real bottomInset: 0
    property real gap: 8
    property bool alignRight: false
    property bool alignCenter: false
    property real offsetX: 0

    default property alias content: innerCol.data

    signal closed()
    // The exit animation ended: a host that created the popover on demand can drop it now.
    signal exited()

    // False for the first frame, so a popover created already open still animates in.
    property bool _ready: false
    readonly property bool _shown: root.opened && root._ready

    anchors.fill: parent
    z: 900
    visible: root.opened || card.opacity > 0.01

    function _anchorRect() {
        if (!root.anchorItem) {
            return Qt.rect(root.width / 2 - 1, root.height / 2 - 1, 2, 2);
        }
        const p = root.anchorItem.mapToItem(root, 0, 0);
        return Qt.rect(p.x, p.y, root.anchorItem.width, root.anchorItem.height);
    }

    // Kept after closing: the card leaves from where it is.
    property rect _ar: Qt.rect(0, 0, 0, 0)
    function _place(): void {
        if (root.opened) root._ar = root._anchorRect();
    }
    onAnchorItemChanged: root._place()
    onWidthChanged: root._place()
    onHeightChanged: root._place()
    Component.onCompleted: {
        root._place();
        Qt.callLater(() => root._ready = true);
    }
    readonly property real _effW: Math.min(root.cardWidth, Math.max(180, root.width - root.margin * 2))
    readonly property real _cardH: card.implicitHeight
    // The inset already holds the space above the player bar.
    readonly property real _edge: root.bottomInset > 0 ? 0 : root.margin
    readonly property real _usableH: Math.max(120, root.height - root.bottomInset)
    readonly property bool _flipUp: (_ar.y + _ar.height + root.gap + _cardH + root._edge > root._usableH)
        && (_ar.y - root.gap - _cardH >= root.margin)
    readonly property real _rawX: root.alignCenter ? (_ar.x + (_ar.width - _effW) / 2 + root.offsetX)
        : root.alignRight ? (_ar.x + _ar.width - _effW) : _ar.x
    readonly property real _targetX: Math.max(root.margin, Math.min(root.width - _effW - root.margin, _rawX))
    readonly property real _targetY: _flipUp
        ? Math.max(root.margin, _ar.y - root.gap - _cardH)
        : Math.max(root.margin, Math.min(root._usableH - _cardH - root._edge, _ar.y + _ar.height + root.gap))

    function close() {
        if (root.opened) root.closed();
    }

    onOpenedChanged: {
        if (!opened) return;
        root._place();
        forceActiveFocus();
    }

    Keys.onEscapePressed: root.close()

    // Outside click catcher (transparent, scrim-less)
    MouseArea {
        anchors.fill: parent
        enabled: root.opened
        acceptedButtons: Qt.AllButtons
        onPressed: mouse => {
            if (mouse.x < card.x || mouse.x > card.x + card.width || mouse.y < card.y || mouse.y > card.y + card.height) {
                root.close();
            } else {
                mouse.accepted = false;
            }
        }
    }

    RectangularShadow {
        anchors.fill: card
        radius: card.radius
        blur: 32
        offset: Qt.vector2d(0, 12)
        color: MusicStyle.mixShadow
        opacity: card.opacity
        scale: card.scale
        transformOrigin: card.transformOrigin
    }

    Rectangle {
        id: card
        x: root._targetX
        y: root._targetY
        width: root._effW
        implicitHeight: innerCol.implicitHeight + root.cardPadding * 2
        height: implicitHeight
        radius: root.cardRadius
        color: root.cardColor
        border.width: 0
        opacity: root._shown ? 1 : 0
        scale: root._shown ? 1 : 0.94
        onOpacityChanged: if (opacity === 0 && !root.opened) root.exited()
        transformOrigin: root._flipUp ? Item.Bottom : Item.Top

        Behavior on opacity {
            enabled: MusicStyle.animate
            NumberAnimation {
                duration: root.opened ? MusicStyle.motionEnter.duration : MusicStyle.motionExit.duration
                easing.type: Easing.OutCubic
            }
        }
        Behavior on scale {
            enabled: MusicStyle.animate
            NumberAnimation {
                duration: root.opened ? MusicStyle.motionEnter.duration : MusicStyle.motionExit.duration
                easing.type: Easing.OutCubic
            }
        }

        Column {
            id: innerCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: root.cardPadding
            spacing: MusicStyle.gap
        }
    }
}
