pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import qs
import qs.modules.common
import qs.modules.common.widgets
import qs.services

/**
 * The Android-style OSD: a pill at the side of the screen that slides in on a volume or
 * brightness change, opens its ringer drawer upwards and grows into a panel when expanded.
 *
 * Every geometry change comes from three numbers: `slide` (off screen → in place), `drawer`
 * (closed → open) and `expand` (pill → panel). One card interpolates between the pill's and the
 * panel's rectangles, both hung from the chosen side and centred on the free screen area, and
 * its two contents only cross-fade. The surface itself never changes size.
 */
PanelWindow {
    id: root

    /** The OnScreenDisplay scope: indicator, value, timeout. */
    required property var osd
    property bool shown: false
    readonly property bool leftSide: Config.options.osd.position === "left"

    // ── Lifetime ──────────────────────────────────────────────────────────────────
    /**
     * The compositor has put a frame of this surface on screen. Mapping it takes a while, and an
     * entrance that started earlier would already be half over by the time anyone could see it.
     */
    property bool presented: false
    property real slide: presented && shown ? 1 : 0
    Behavior on slide {
        NumberAnimation {
            duration: AndroidOsdStyle.slideDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: AndroidOsdStyle.slideCurve
        }
    }

    visible: shown || slide > 0
    onVisibleChanged: {
        if (!visible)
            root.presented = false;
    }

    Connections {
        target: stage.Window.window
        enabled: root.visible && !root.presented
        function onFrameSwapped() {
            root.presented = true;
        }
    }

    // ── State ─────────────────────────────────────────────────────────────────────
    readonly property bool expanded: osd.expanded
    property bool drawerOpen: false

    /** Building the panel stalls a frame or two; the growth starts after it, not during. */
    property bool panelReady: false
    property real expand: expanded && panelReady ? 1 : 0
    property real drawer: drawerOpen ? 1 : 0
    Behavior on expand {
        enabled: root.presented
        NumberAnimation {
            duration: AndroidOsdStyle.morphDuration
            easing.type: Easing.BezierSpline
            easing.bezierCurve: AndroidOsdStyle.morphCurve
        }
    }
    // Not elementMoveEnter's own component: it runs to its end before it turns around, and a
    // second click on the drawer has to be answered at once.
    Behavior on drawer {
        enabled: root.presented
        NumberAnimation {
            duration: Appearance.animation.elementMoveEnter.duration
            easing.type: Appearance.animation.elementMoveEnter.type
            easing.bezierCurve: Appearance.animation.elementMoveEnter.bezierCurve
        }
    }

    onShownChanged: drawerOpen = false
    onExpandedChanged: {
        if (expanded)
            drawerOpen = false;
    }
    Connections {
        target: root.osd
        function onCurrentIndicatorChanged() {
            root.drawerOpen = false;
        }
    }

    /** The pointer is on the OSD or holding one of its sliders, so it must not time out. */
    readonly property bool engaged: cardHover.hovered || warningHover.hovered || pill.dragging
    onEngagedChanged: osd.setEngaged(engaged)

    // ── Surface ───────────────────────────────────────────────────────────────────
    color: "transparent"
    WlrLayershell.namespace: "quickshell:onScreenDisplay"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    // Reserves nothing but respects what bars and docks reserved: the OSD stands beside a
    // vertical bar on its side of the screen instead of covering it.
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: 0
    anchors {
        top: true
        bottom: true
        left: root.leftSide
        right: !root.leftSide
    }
    readonly property real warningRoom: 280
    implicitWidth: AndroidOsdStyle.panelWidth + AndroidOsdStyle.edgeMargin + AndroidOsdStyle.shadowRoom + warningRoom

    mask: Region {
        regions: [
            Region {
                x: Math.round(card.x)
                y: Math.round(card.y)
                width: root.slide > 0 ? Math.round(card.width) : 0
                height: root.slide > 0 ? Math.round(card.height) : 0
            },
            Region {
                x: Math.round(warning.x)
                y: Math.round(warning.y)
                width: warning.visible ? Math.round(warning.width) : 0
                height: warning.visible ? Math.round(warning.height) : 0
            }
        ]
    }

    // ── Geometry ──────────────────────────────────────────────────────────────────
    function mix(from: real, to: real, t: real): real {
        return from + (to - from) * t;
    }

    readonly property real margin: AndroidOsdStyle.edgeMargin
    readonly property real maxHeight: Math.max(0, stage.height - margin * 2)
    readonly property real pillChrome: (AndroidOsdStyle.buttonSize + AndroidOsdStyle.gap * 2) * 2

    readonly property real restHeight: Math.min(maxHeight, Math.max(pillChrome + AndroidOsdStyle.minSliderHeight, Config.options.osd.height))
    readonly property real restTop: Math.round((stage.height - restHeight) / 2)
    // The drawer takes the room above the pill. Where there is too little left, the pill moves
    // down as far as it can, and only then does the slider give up height.
    readonly property real drawerExtent: pill.drawerExtent * drawer
    readonly property real pillHeight: Math.min(maxHeight, restHeight + drawerExtent)
    readonly property real pillTop: Math.max(margin, restTop - drawerExtent)

    readonly property real panelHeight: Math.min(maxHeight, panelLoader.item?.contentHeight ?? restHeight)
    readonly property real panelTop: (stage.height - panelHeight) / 2

    Item {
        id: stage
        anchors.fill: parent

        StyledRectangularShadow {
            target: card
            radius: card.bottomLeftRadius
        }

        Rectangle {
            id: card

            readonly property real pillRadius: AndroidOsdStyle.pill(AndroidOsdStyle.pillWidth)
            readonly property real topRadius: pill.roundTop ? pillRadius : root.mix(pillRadius, AndroidOsdStyle.drawerRadius, root.drawer)
            readonly property real restX: root.leftSide ? root.margin : stage.width - width - root.margin
            readonly property real hiddenOffset: (width + root.margin + AndroidOsdStyle.shadowRoom) * (root.leftSide ? -1 : 1)

            // Follows the drag as it is and springs back on release.
            property real pull: 0
            Connections {
                target: pill
                function onOverscrollChanged() {
                    if (pill.overscroll === 0) {
                        rebound.restart();
                        return;
                    }
                    rebound.stop();
                    card.pull = pill.overscroll;
                }
            }
            NumberAnimation {
                id: rebound
                target: card
                property: "pull"
                to: 0
                duration: AndroidOsdStyle.reboundDuration
                easing.type: Easing.BezierSpline
                easing.bezierCurve: AndroidOsdStyle.reboundCurve
            }

            width: root.mix(AndroidOsdStyle.pillWidth, AndroidOsdStyle.panelWidth, root.expand)
            height: root.mix(root.pillHeight, root.panelHeight, root.expand)
            x: restX + hiddenOffset * (1 - root.slide)
            y: root.mix(root.pillTop, root.panelTop, root.expand) + pull
            topLeftRadius: root.mix(topRadius, AndroidOsdStyle.panelRadius, root.expand)
            topRightRadius: topLeftRadius
            bottomLeftRadius: root.mix(pillRadius, AndroidOsdStyle.panelRadius, root.expand)
            bottomRightRadius: bottomLeftRadius
            color: AndroidOsdStyle.surface

            HoverHandler {
                id: cardHover
            }

            // Both contents keep their own size and place on screen; the card moves over them.
            AndroidOsdPill {
                id: pill
                osd: root.osd
                x: root.leftSide ? 0 : card.width - width
                y: root.pillTop - root.mix(root.pillTop, root.panelTop, root.expand)
                width: AndroidOsdStyle.pillWidth
                height: root.pillHeight
                sliderHeight: root.pillHeight - root.pillChrome - root.drawerExtent
                drawerOpen: root.drawerOpen
                drawerProgress: root.drawer
                opacity: 1 - Math.min(1, root.expand / 0.3)
                visible: opacity > 0
                enabled: !root.expanded
                onDrawerToggled: root.drawerOpen = !root.drawerOpen
                onDrawerDismissed: root.drawerOpen = false
                onExpandRequested: {
                    root.osd.expanded = true;
                    root.osd.keepOpen();
                }
            }

            // A plain `clip` is square, and the panel's corners are not.
            ClippingRectangle {
                anchors.fill: parent
                visible: root.expand > 0
                color: "transparent"
                topLeftRadius: card.topLeftRadius
                topRightRadius: card.topRightRadius
                bottomLeftRadius: card.bottomLeftRadius
                bottomRightRadius: card.bottomRightRadius

                Loader {
                    id: panelLoader
                    active: root.expanded || root.expand > 0
                    onLoaded: Qt.callLater(() => root.panelReady = true)
                    onActiveChanged: {
                        if (!active)
                            root.panelReady = false;
                    }
                    x: root.leftSide ? 0 : card.width - width
                    y: root.panelTop - root.mix(root.pillTop, root.panelTop, root.expand)
                    width: AndroidOsdStyle.panelWidth
                    height: root.panelHeight
                    opacity: Math.max(0, Math.min(1, (root.expand - 0.4) / 0.5))
                    enabled: root.expanded

                    sourceComponent: AndroidOsdPanel {
                        osd: root.osd
                        onCloseRequested: root.osd.close()
                        onSettingsRequested: {
                            root.osd.close();
                            if (audio)
                                GlobalStates.openAudioOutputSettings();
                            else
                                GlobalStates.openSettingsPage("displays");
                        }
                    }
                }
            }
        }

        // ── Volume protection ─────────────────────────────────────────────────────
        Rectangle {
            id: warning
            readonly property bool wanted: root.osd.protectionMessage !== ""
            readonly property real gap: AndroidOsdStyle.gap

            x: root.leftSide ? card.x + card.width + gap : card.x - width - gap
            y: Math.round(card.y + (card.height - height) / 2)
            width: Math.min(warningRow.implicitWidth, root.warningRoom - gap) + 32
            height: Math.max(48, warningText.implicitHeight + 24)
            radius: Appearance.rounding.normal
            color: Appearance.colors.colErrorContainer
            opacity: wanted ? root.slide : 0
            visible: opacity > 0
            Behavior on opacity {
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }

            HoverHandler {
                id: warningHover
            }

            Row {
                id: warningRow
                anchors.centerIn: parent
                spacing: AndroidOsdStyle.gap

                MaterialSymbol {
                    id: warningIcon
                    anchors.verticalCenter: parent.verticalCenter
                    text: "hearing"
                    iconSize: AndroidOsdStyle.iconSize
                    color: Appearance.colors.colOnErrorContainer
                }
                StyledText {
                    id: warningText
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, 200)
                    wrapMode: Text.Wrap
                    text: root.osd.protectionMessage
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnErrorContainer
                }
            }
        }
    }
}
