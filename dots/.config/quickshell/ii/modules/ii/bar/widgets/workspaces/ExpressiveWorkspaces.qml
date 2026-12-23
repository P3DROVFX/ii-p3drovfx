pragma ComponentBehavior: Bound

import qs
import qs.services
import qs.modules.common
import qs.modules.common.models
import qs.modules.common.widgets
import qs.modules.common.functions
import QtQuick
import QtQuick.Effects
import Quickshell

Item {
    id: root

    property bool vertical: BarPlacement.vertical

    BarWidgetPalette {
        id: widgetPalette
        colorMode: Config.options.bar.workspaces.colorMode
    }

    WorkspaceBarModel {
        id: wsModel
        screen: root.QsWindow.window?.screen ?? null
    }

    readonly property bool scratchpadOpen: wsModel.scratchpadOpen
    property real blur: root.scratchpadOpen ? 1 : 0
    readonly property int activeWsId: wsModel.activeId

    // ── Sizing ────────────────────────────────────────────────────────────────
    readonly property real barDimension: vertical ? Appearance.sizes.verticalBarWidth : Appearance.sizes.baseBarHeight
    readonly property real containerThickness: Math.max(16, barDimension - 16)
    readonly property real shapeDiameter: Math.max(6, containerThickness - 5)
    readonly property real pillLength: shapeDiameter * 1.5

    readonly property real gap: 4
    readonly property real pitch: shapeDiameter + gap
    readonly property real extra: wsModel.activeIndex >= 0 ? pillLength - shapeDiameter : 0
    readonly property real trackLength: Math.max(0, wsModel.visibleIds.length * pitch - gap) + extra

    implicitWidth: vertical ? Appearance.sizes.verticalBarWidth : trackLength + 10
    implicitHeight: vertical ? trackLength + 10 : Appearance.sizes.baseBarHeight

    Behavior on implicitWidth {
        enabled: !Appearance.reducedMotion
        animation: Appearance.animation.barResize.numberAnimation.createObject(this)
    }
    Behavior on implicitHeight {
        enabled: !Appearance.reducedMotion
        animation: Appearance.animation.barResize.numberAnimation.createObject(this)
    }
    Behavior on blur {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
    }

    // ── Content container that blurs/dims when scratchpad is open ─────────────
    Item {
        id: contentContainer
        anchors.fill: parent
        z: 0
        opacity: root.scratchpadOpen ? 0.65 : 1
        layer.enabled: root.blur > 0
        layer.effect: MultiEffect {
            blurEnabled: true
            blurMax: 32
            blur: root.blur
        }

        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }

        // ── Mouse Area (right-click/forward: overview, back/middle: scratchpad, wheel: scroll) ──
        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.RightButton | Qt.MiddleButton | Qt.BackButton | Qt.ForwardButton
            onPressed: event => {
                if (event.button === Qt.BackButton || event.button === Qt.MiddleButton)
                    wsModel.toggleScratchpad();
                else if (event.button === Qt.RightButton || event.button === Qt.ForwardButton)
                    GlobalStates.toggleOverview();
            }
            onWheel: wheel => {
                wheel.accepted = true;
                wsModel.scroll(wheel.angleDelta.y);
            }
        }

        Item {
            id: track
            anchors.centerIn: parent
            width: root.vertical ? root.shapeDiameter : root.trackLength
            height: root.vertical ? root.trackLength : root.shapeDiameter

            // The front moves first and the tail catches up. Limit the stretch on
            // long jumps and keep both edges in range when dynamic workspaces close.
            AnimatedTabIndexPair {
                id: motion
                index: Math.max(0, wsModel.activeIndex)
                idx1Duration: Appearance.reducedMotion ? 0 : Appearance.animation.elementMoveFast.duration
                idx2Duration: Appearance.reducedMotion ? 0 : Appearance.animation.barResize.duration
                easingType: Easing.OutCubic
            }

            readonly property real lastIndex: Math.max(0, wsModel.visibleIds.length - 1)
            readonly property real front: Math.min(lastIndex, motion.idx1)
            readonly property real tail: Math.min(lastIndex, motion.idx2)
            readonly property real position: (front + tail) / 2
            readonly property real stretch: Math.min(root.shapeDiameter * 0.45, Math.abs(front - tail) * root.pitch)

            Rectangle {
                id: pill
                readonly property real start: track.position * root.pitch - track.stretch / 2
                x: root.vertical ? 0 : start
                y: root.vertical ? start : 0
                width: root.vertical ? root.shapeDiameter : root.pillLength + track.stretch
                height: root.vertical ? root.pillLength + track.stretch : root.shapeDiameter
                radius: root.shapeDiameter / 2
                color: activeHover.hovered ? widgetPalette.colBackgroundHover : widgetPalette.colBackground
                opacity: root.scratchpadOpen || wsModel.activeIndex < 0 ? 0 : 1

                HoverHandler { id: activeHover }
                Behavior on color {
                    animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                }
                Behavior on opacity {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }

            Repeater {
                // Keep the slots alive when the page or dynamic ids change.
                model: wsModel.visibleIds.length

                delegate: Item {
                    id: wsDelegate
                    required property int index
                    readonly property int wsId: wsModel.visibleIds[index] ?? -1
                    readonly property bool isActive: wsId === root.activeWsId
                    readonly property bool isOccupied: wsModel.occupied[wsId] === true

                    // Share the extra pill length between the two nearest slots.
                    // Adjacent edges stay exactly one gap apart, even on reversal.
                    readonly property real distance: index - track.position
                    readonly property real weight: wsModel.activeIndex < 0 ? 0 : Math.max(0, 1 - Math.abs(distance))
                    readonly property real start: index * root.pitch + root.extra * Math.min(1, Math.max(0, distance))
                    readonly property real length: root.shapeDiameter + root.extra * weight
                    x: root.vertical ? 0 : start
                    y: root.vertical ? start : 0
                    width: root.vertical ? root.shapeDiameter : length
                    height: root.vertical ? length : root.shapeDiameter

                    HoverHandler {
                        id: hover
                        cursorShape: Qt.PointingHandCursor
                    }

                    Rectangle {
                        anchors.centerIn: parent
                        width: root.shapeDiameter
                        height: width
                        radius: width / 2
                        property real emphasis: hover.hovered ? 0.9 : wsDelegate.isOccupied ? 0.75 : 0.3
                        Behavior on emphasis {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                        opacity: emphasis * (1 - wsDelegate.weight)
                        color: {
                            if (hover.hovered) {
                                const baseColor = wsDelegate.isOccupied ? widgetPalette.colContainerHover : widgetPalette.colContainer;
                                const mixTarget = root.scratchpadOpen ? widgetPalette.colAccentHover : widgetPalette.colBackgroundHover;
                                return ColorUtils.mix(baseColor, mixTarget, wsDelegate.isOccupied ? 0.35 : 0.5);
                            }
                            return wsDelegate.isOccupied
                                ? widgetPalette.colContainer
                                : ColorUtils.mix(widgetPalette.colContainer, Appearance.colors.colLayer1, 0.25);
                        }

                        Behavior on color {
                            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                        }
                    }

                    StyledText {
                        anchors.centerIn: parent
                        text: wsModel.labelFor(wsDelegate.wsId)
                        font.pixelSize: Math.max(7, root.shapeDiameter - 4)
                        font.weight: wsDelegate.weight > 0.5 ? Font.Bold : Font.Normal
                        font.family: Appearance.font.family.numbers
                        readonly property color idleColor: wsDelegate.isOccupied
                            ? widgetPalette.colOnContainer
                            : ColorUtils.transparentize(widgetPalette.colOnContainer, 0.35)
                        color: ColorUtils.mix(widgetPalette.colOnBackground, idleColor, wsDelegate.weight)
                        opacity: wsModel.showNumbers && !(root.scratchpadOpen && wsDelegate.isActive) ? 1 : 0

                        Behavior on opacity {
                            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                        }
                    }

                    MouseArea {
                        anchors.centerIn: parent
                        width: parent.width + (root.vertical ? 12 : root.gap)
                        height: parent.height + (root.vertical ? root.gap : 12)
                        cursorShape: Qt.PointingHandCursor
                        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton | Qt.BackButton | Qt.ForwardButton
                        onPressed: event => {
                            if (event.button === Qt.LeftButton)
                                wsModel.focus(wsDelegate.wsId);
                            else if (event.button === Qt.BackButton || event.button === Qt.MiddleButton)
                                wsModel.toggleScratchpad();
                            else if (event.button === Qt.RightButton || event.button === Qt.ForwardButton)
                                GlobalStates.toggleOverview();
                        }
                        onWheel: wheel => {
                            wheel.accepted = true;
                            wsModel.scroll(wheel.angleDelta.y);
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        id: activeOverlay
        z: 10

        x: track.x + pill.x
        y: track.y + pill.y
        width: pill.width
        height: pill.height
        radius: root.vertical ? width / 2 : height / 2

        readonly property bool _show: root.scratchpadOpen && wsModel.activeIndex >= 0
        color: widgetPalette.colAccent
        visible: opacity > 0.01
        opacity: _show ? 1.0 : 0.0
        scale: _show ? 1.0 : 0.7

        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }
        Behavior on scale {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }

        StyledText {
            anchors.centerIn: parent
            text: wsModel.labelFor(root.activeWsId)
            font.pixelSize: Math.max(7, root.shapeDiameter - 4)
            font.weight: Font.Bold
            font.family: Appearance.font.family.numbers
            color: widgetPalette.colOnAccent
            opacity: wsModel.showNumbers ? 1 : 0

            Behavior on opacity {
                animation: Appearance.animation.elementMoveSlow.numberAnimation.createObject(this)
            }
        }
    }
}
