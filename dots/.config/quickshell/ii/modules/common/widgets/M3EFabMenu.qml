pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.common
import qs.modules.common.widgets

/**
 * Material 3 Expressive "New" FAB with expanding action pills.
 *
 * 1:1 port of Expressive File Manager's `FabMenu` (Actions.tsx):
 *  - bottom-right anchored 56px FAB whose "New" label unfolds to the left on hover
 *  - 28px radius when open / 18px when closed (450ms spatial morph)
 *  - staggered 48px full-width action pills (420ms spatial, reversed 28ms stagger)
 *  - primary paste pill when a clipboard exists, tertiary-container pills otherwise
 *  - slides down 110px + fades out while hidden, closes on outside press / Esc
 *
 * All colours and fonts come from Appearance by default; standalone apps pass their
 * own style tokens (FileManagerStyle) explicitly. Zero shell-service dependencies
 * (safe for standalone apps/ processes).
 */
Item {
    id: root

    // ── Public API ──────────────────────────────────────────────────────
    property bool hidden: false
    property bool open: false
    property string label: "New"
    property var labelAxes: ({ "wght": 700, "wdth": 100, "ROND": 100 })
    property var actions: []   // [{ icon, label, primary, onClick }]
    property real edgeMargin: 20
    property real fabSize: 56
    property real fabIconSize: 26
    property real pillHeight: 48
    property real pillIconSize: 21
    property real itemGap: 8

    // ── Colour tokens (live Appearance defaults; apps override) ────────
    property color colFab: Appearance.colors.colTertiaryContainer
    property color colFabHover: Appearance.colors.colTertiaryContainerHover
    property color colOnFab: Appearance.colors.colOnTertiaryContainer
    property color colFabOpen: Appearance.colors.colTertiary
    property color colOnFabOpen: Appearance.colors.colOnTertiary
    property color colPill: Appearance.colors.colTertiaryContainer
    property color colPillHover: Appearance.colors.colTertiaryContainerHover
    property color colOnPill: Appearance.colors.colOnTertiaryContainer
    property color colPrimaryPill: Appearance.colors.colPrimary
    property color colPrimaryPillHover: Appearance.colors.colPrimaryHover
    property color colOnPrimaryPill: Appearance.colors.colOnPrimary

    function close(): void { root.open = false; }
    function toggle(): void { root.open = !root.open; }

    // Prototype: hidden selection closes the menu before the slide-out.
    onHiddenChanged: {
        if (root.hidden)
            root.close();
    }

    anchors.fill: parent
    z: 20

    // ── Outside press / wheel dismiss (window pointerdown listener) ────
    MouseArea {
        z: 1
        anchors.fill: parent
        visible: root.open
        enabled: root.open
        acceptedButtons: Qt.AllButtons
        onPressed: root.close()
        onWheel: wheel => {
            wheel.accepted = false;
            root.close();
        }
    }

    // Escape dismiss while the menu owns focus; other keys bubble up to the page.
    FocusScope {
        id: keyScope
        z: 1
        anchors.fill: parent
        visible: root.open
        enabled: root.open
        focus: root.open
        onFocusChanged: {
            if (focus)
                forceActiveFocus();
        }
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) {
                root.close();
                event.accepted = true;
            }
        }
    }

    // ── Anchored FAB host ───────────────────────────────────────────────
    Item {
        id: fabHost
        z: 2
        anchors.right: parent.right
        anchors.rightMargin: root.edgeMargin
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.edgeMargin
        width: Math.max(mainFab.width, itemsColumn.implicitWidth)
        height: mainFab.height + (itemsColumn.visible ? root.itemGap + itemsColumn.implicitHeight : 0)
        enabled: !root.hidden
        opacity: root.hidden ? 0 : 1

        transform: Translate {
            id: fabSlide
            y: root.hidden ? 110 : 0
            Behavior on y {
                enabled: !Appearance.reducedMotion
                NumberAnimation {
                    duration: Math.round(500 * Appearance.animMultiplier)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                }
            }
        }
        Behavior on opacity {
            enabled: !Appearance.reducedMotion
            NumberAnimation { duration: Math.round(200 * Appearance.animMultiplier) }
        }

        // ── Expanding action pills (mounted only while open) ────────────
        Column {
            id: itemsColumn
            anchors.right: parent.right
            anchors.bottom: mainFab.top
            anchors.bottomMargin: root.itemGap
            width: parent.width
            visible: root.open && root.actions.length > 0
            spacing: root.itemGap

            Repeater {
                model: root.open ? root.actions : []

                delegate: Item {
                    id: itemRoot
                    required property var modelData
                    required property int index

                    // Full-width rows keep the implicit width of their pill so the
                    // host can grow to the widest action, while every pill is
                    // pinned to the right edge (prototype: items-end).
                    width: itemsColumn.width
                    implicitWidth: pill.implicitWidth
                    height: root.pillHeight
                    opacity: 0
                    transform: Translate { id: itemShift; y: 14 }

                    Component.onCompleted: {
                        if (Appearance.reducedMotion) {
                            itemRoot.opacity = 1;
                            itemShift.y = 0;
                        } else {
                            itemEnter.start();
                        }
                    }

                    SequentialAnimation {
                        id: itemEnter
                        PauseAnimation {
                            duration: Math.max(0, (root.actions.length - 1 - itemRoot.index) * 28)
                        }
                        ParallelAnimation {
                            NumberAnimation {
                                target: itemRoot
                                property: "opacity"
                                from: 0
                                to: 1
                                duration: Math.round(420 * Appearance.animMultiplier)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                            }
                            NumberAnimation {
                                target: itemShift
                                property: "y"
                                from: 14
                                to: 0
                                duration: Math.round(420 * Appearance.animMultiplier)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                            }
                        }
                    }

                    RippleButton {
                        id: pill
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        implicitHeight: root.pillHeight
                        implicitWidth: pillRow.implicitWidth + 16 + 20
                        padding: 0
                        leftPadding: 0
                        rightPadding: 0
                        topPadding: 0
                        bottomPadding: 0
                        radiusBehaviorEnabled: false
                        buttonRadius: Math.min(root.pillHeight / 2, Appearance.rounding.full)

                        readonly property bool isPrimary: !!itemRoot.modelData.primary
                        colBackground: isPrimary ? root.colPrimaryPill : root.colPill
                        colBackgroundHover: isPrimary ? root.colPrimaryPillHover : root.colPillHover
                        colRipple: isPrimary ? root.colPrimaryPillHover : root.colPillHover
                        property color colOnBackground: isPrimary ? root.colOnPrimaryPill : root.colOnPill

                        Behavior on colBackground {
                            enabled: !Appearance.reducedMotion
                            animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
                        }

                        StyledRectangularShadow {
                            target: pill
                            radius: pill.buttonRadius
                        }

                        onClicked: {
                            const fn = itemRoot.modelData.onClick;
                            root.close();
                            if (typeof fn === "function")
                                fn();
                        }

                        contentItem: Row {
                            id: pillRow
                            anchors.left: parent.left
                            anchors.leftMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 12

                            MaterialSymbol {
                                anchors.verticalCenter: parent.verticalCenter
                                text: String(itemRoot.modelData.icon ?? "")
                                iconSize: root.pillIconSize
                                fill: 1
                                color: pill.colOnBackground
                            }
                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                text: String(itemRoot.modelData.label ?? "")
                                font.pixelSize: 14
                                font.weight: Font.Bold
                                font.variableAxes: root.labelAxes
                                color: pill.colOnBackground
                            }
                        }
                    }
                }
            }
        }

        // ── Main FAB: add ↔ close, hover label ──────────────────────────
        RippleButton {
            id: mainFab
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            width: root.fabSize + labelSlot.width
            height: root.fabSize
            padding: 0
            leftPadding: 0
            rightPadding: 0
            topPadding: 0
            bottomPadding: 0
            radiusBehaviorEnabled: false

            // Prototype: borderRadius 18 (closed) ↔ 28 (open), 450ms spatial.
            buttonRadius: Math.round((root.open ? 28 : 18) * Appearance.rounding.scale)
            Behavior on buttonRadius {
                enabled: !Appearance.reducedMotion
                NumberAnimation {
                    duration: Math.round(450 * Appearance.animMultiplier)
                    easing.type: Easing.BezierSpline
                    easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                }
            }

            colBackground: root.open ? root.colFabOpen : root.colFab
            colBackgroundHover: root.open ? root.colFabOpen : root.colFabHover
            colRipple: root.open ? root.colFabOpen : root.colFabHover
            property color colOnBackground: root.open ? root.colOnFabOpen : root.colOnFab

            // Colour transitions must use ColorAnimation: NumberAnimation on a
            // colour property collapses the value to black (reported after click).
            Behavior on colBackground {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }
            Behavior on colOnBackground {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(this)
            }

            StyledRectangularShadow {
                target: mainFab
                radius: mainFab.buttonRadius
            }

            onClicked: root.toggle()

            contentItem: Item {
                anchors.fill: parent
                clip: true

                Row {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    layoutDirection: Qt.RightToLeft
                    spacing: 0

                    Item {
                        width: root.fabSize
                        height: root.fabSize
                        MaterialSymbol {
                            anchors.centerIn: parent
                            text: root.open ? "close" : "add"
                            iconSize: root.fabIconSize
                            fill: 1
                            color: mainFab.colOnBackground
                        }
                    }

                    // Prototype: max-w-0 → max-w-[200px], pl-0 → pl-5 on hover.
                    Item {
                        id: labelSlot
                        width: (!root.open && mainFab.hovered)
                            ? Math.min(200, labelTxt.implicitWidth + 20)
                            : 0
                        height: root.fabSize
                        clip: true
                        Behavior on width {
                            enabled: !Appearance.reducedMotion
                            NumberAnimation {
                                duration: Math.round(500 * Appearance.animMultiplier)
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                            }
                        }

                        StyledText {
                            id: labelTxt
                            anchors.left: parent.left
                            anchors.leftMargin: 20
                            anchors.verticalCenter: parent.verticalCenter
                            text: root.label
                            font.pixelSize: 14
                            font.weight: Font.Bold
                            font.variableAxes: root.labelAxes
                            color: mainFab.colOnBackground
                        }
                    }
                }
            }
        }
    }
}
