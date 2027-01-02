pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland

import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets

/**
 * Contextual touchscreen helper overlays for active II-Tools Mirror sessions.
 *
 * Shown only on the mirrored output while the phone is in direct touchscreen mode
 * (`PhoneScreenService.mirrorTouchActive`). Provides:
 * 1. Mirror Window Pill: compact floating handle above the focused window (tiled or
 *    floating) with quick close, float/tile, scratchpad, directional layout swap,
 *    workspace move, and drag-to-move / drag-to-swap.
 * 2. Drag Assist Overlay + Magnetic Edges: thin edge DropAreas that expand on drag
 *    hover (or when triggered by a 2nd-finger tap during drag on the phone), offering
 *    spring-loaded Workspaces, Scratchpad, Open Windows, FileShelf staging, and direct
 *    "Send to Phone" file/text transfer via `IiLinkService` / `PhoneTransfers`.
 */
Scope {
    id: root

    component MagneticEdge: Item {
        id: edge
        required property real finger
        property bool atRight: false
        /** A drag is on, wherever the finger is. */
        signal heard()

        // Thin while nothing is carried, or it would take the taps meant for what is under it.
        readonly property bool wide: PhoneScreenService.touchDragActive && !PhoneScreenService.dragAssistOpen
        anchors.verticalCenter: parent.verticalCenter
        width: edge.wide ? Math.round(edge.finger * 1.1) : 14
        height: edge.wide ? Math.round(parent.height * 0.8) : Math.min(240, parent.height * 0.35)

        Rectangle {
            id: tab
            readonly property bool lit: edgeDrop.containsDrag
            anchors.verticalCenter: parent.verticalCenter
            x: edge.atRight ? edge.width - width - (edge.wide ? 10 : 5) : (edge.wide ? 10 : 5)
            visible: !PhoneScreenService.dragAssistOpen
            width: edge.wide ? Math.round(edge.finger * (tab.lit ? 0.9 : 0.6)) : 4
            height: edge.wide ? Math.round(edge.finger * 2) : 56
            radius: Math.min(width / 2, edge.finger * 0.36)
            color: !edge.wide ? ColorUtils.applyAlpha(Appearance.colors.colPrimary, tab.lit ? 0.9 : 0.28)
                : tab.lit ? Appearance.colors.colPrimary : Appearance.colors.colPrimaryContainer
            Behavior on width {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(tab)
            }
            Behavior on color {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveFast.colorAnimation.createObject(tab)
            }
            MaterialSymbol {
                anchors.centerIn: parent
                visible: edge.wide
                text: "send_to_mobile"
                fill: 1
                iconSize: Math.round(edge.finger * 0.34)
                color: tab.lit ? Appearance.colors.colOnPrimary : Appearance.colors.colOnPrimaryContainer
            }
        }
        // The helper's question only touches the strip and leaves with the answer.
        Timer {
            id: rest
            interval: 200
            onTriggered: PhoneScreenService.dragAssistOpen = true
        }
        DropArea {
            id: edgeDrop
            anchors.fill: parent
            keys: ["text/uri-list", "text/plain"]
            onEntered: drag => {
                drag.accept(Qt.CopyAction);
                rest.restart();
                edge.heard();
            }
            onExited: rest.stop()
            onDropped: rest.stop()
        }
    }

    Variants {
        model: Quickshell.screens

        delegate: Scope {
            id: screenScope
            required property ShellScreen modelData

            readonly property bool isMirroredScreen: PhoneScreenService.mirrorTouchActive
                && !GlobalStates.screenLocked
                && String(screenScope.modelData?.name ?? "") === PhoneScreenService.output

            readonly property var monitor: {
                const name = String(screenScope.modelData?.name ?? "");
                for (const candidate of (HyprlandData.monitors ?? [])) {
                    if (String(candidate?.name ?? "") === name)
                        return candidate;
                }
                return null;
            }

            readonly property var focusedWindow: {
                if (!screenScope.isMirroredScreen)
                    return null;
                return PhoneScreenService.focusedMirrorWindow();
            }

            readonly property var monitorWorkspaces: screenScope.isMirroredScreen ? PhoneScreenService.outputWorkspaces() : []

            // The mirror is the phone's whole height: a ninth of it is a comfortable fingertip
            // (about 7.5 mm on a 6" phone held sideways).
            readonly property real finger: Math.round(Math.min(modelData.height / 9, modelData.width / 14))

            // ── 1. Mirror Window Pill (tiled + floating window management) ────
            PanelWindow {
                id: windowPillOverlay
                screen: screenScope.modelData
                visible: screenScope.isMirroredScreen && screenScope.focusedWindow !== null && !PhoneScreenService.dragAssistOpen
                    // A floating window has the tablet's title strip and resize corner instead.
                    && !(windowPillOverlay.winFloating && (Config.options?.tablet?.windows?.touchControls ?? true))
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.namespace: "quickshell:mirrorWindowPill"
                WlrLayershell.layer: WlrLayer.Top
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

                anchors {
                    top: true
                    bottom: true
                    left: true
                    right: true
                }

                readonly property var win: screenScope.focusedWindow
                readonly property string winAddr: PhoneScreenService._normAddr(win?.address)
                readonly property bool winFloating: Boolean(win?.floating)
                readonly property real monX: Number(screenScope.monitor?.x ?? 0)
                readonly property real monY: Number(screenScope.monitor?.y ?? 0)
                readonly property real winX: Number(win?.at?.[0] ?? monX) - monX
                readonly property real winY: Number(win?.at?.[1] ?? monY) - monY
                readonly property real winW: Number(win?.size?.[0] ?? 400)
                readonly property real winH: Number(win?.size?.[1] ?? 300)

                property bool expanded: false
                property bool draggingWindow: false
                property real dragCurX: 0
                property real dragCurY: 0
                property string hoveredSwapAddr: ""
                property var hoveredSwapRect: null

                onWinAddrChanged: {
                    expanded = false;
                    draggingWindow = false;
                    hoveredSwapAddr = "";
                    hoveredSwapRect = null;
                }

                mask: Region {
                    regions: [pillRegion, menuRegion]
                }

                Region {
                    id: pillRegion
                    item: windowPill
                    intersection: windowPillOverlay.visible ? Intersection.Combine : Intersection.Subtract
                }

                Region {
                    id: menuRegion
                    item: windowActionPanel
                    intersection: (windowPillOverlay.visible && windowPillOverlay.expanded) ? Intersection.Combine : Intersection.Subtract
                }

                // Tiled swap preview highlight while dragging the window pill
                Rectangle {
                    visible: windowPillOverlay.draggingWindow && !windowPillOverlay.winFloating && windowPillOverlay.hoveredSwapRect !== null
                    x: Number(windowPillOverlay.hoveredSwapRect?.x ?? 0)
                    y: Number(windowPillOverlay.hoveredSwapRect?.y ?? 0)
                    width: Number(windowPillOverlay.hoveredSwapRect?.w ?? 0)
                    height: Number(windowPillOverlay.hoveredSwapRect?.h ?? 0)
                    radius: Appearance.rounding.normal
                    color: ColorUtils.applyAlpha(Appearance.colors.colPrimaryContainer, 0.72)

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "swap_horiz"
                        iconSize: 64
                        color: Appearance.colors.colOnPrimaryContainer
                    }
                }

                // Compact draggable pill anchored near top-center of focused window
                NeuralCard {
                    id: windowPill
                    readonly property real targetX: Math.max(12, Math.min(windowPillOverlay.width - width - 12, windowPillOverlay.winX + (windowPillOverlay.winW - width) / 2))
                    readonly property real targetY: Math.max(8, Math.min(windowPillOverlay.height - height - 12, windowPillOverlay.winY + 8))
                    x: windowPillOverlay.draggingWindow && !windowPillOverlay.winFloating
                        ? Math.max(8, Math.min(windowPillOverlay.width - width - 8, windowPillOverlay.dragCurX - width / 2))
                        : targetX
                    y: windowPillOverlay.draggingWindow && !windowPillOverlay.winFloating
                        ? Math.max(8, Math.min(windowPillOverlay.height - height - 8, windowPillOverlay.dragCurY - height / 2))
                        : targetY
                    width: pillRow.implicitWidth + 16
                    height: Math.round(screenScope.finger * 0.54)
                    radius: height / 2
                    paintMargin: 8

                    RowLayout {
                        id: pillRow
                        anchors.centerIn: parent
                        spacing: 6

                        // Drag handle + title (tap to expand actions, drag to move/swap window)
                        Item {
                            id: dragHandle
                            Layout.preferredHeight: windowPill.height
                            Layout.preferredWidth: handleRow.implicitWidth + 40

                            RowLayout {
                                id: handleRow
                                anchors.centerIn: parent
                                spacing: 4

                                MaterialSymbol {
                                    text: windowPillOverlay.winFloating ? "open_with" : "drag_indicator"
                                    iconSize: Math.round(screenScope.finger * 0.24)
                                    color: Appearance.colors.colPrimary
                                }
                                StyledText {
                                    text: String(windowPillOverlay.win?.class ?? windowPillOverlay.win?.title ?? "").slice(0, 14)
                                    font.pixelSize: Math.round(screenScope.finger * 0.2)
                                    font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 630 })
                                    color: Appearance.colors.colOnLayer0
                                }
                                MaterialSymbol {
                                    text: windowPillOverlay.expanded ? "expand_less" : "expand_more"
                                    iconSize: Math.round(screenScope.finger * 0.24)
                                    color: Appearance.colors.colSubtext
                                }
                            }

                            MouseArea {
                                id: pillDragArea
                                anchors.fill: parent
                                acceptedButtons: Qt.LeftButton
                                preventStealing: true
                                property real startSceneX: 0
                                property real startSceneY: 0
                                property real startWinX: 0
                                property real startWinY: 0
                                property bool moved: false

                                function findSwapTarget(sx, sy) {
                                    const activeWs = Number(screenScope.monitor?.activeWorkspace?.id ?? -1);
                                    const monId = Number(screenScope.monitor?.id ?? -1);
                                    const layoutX = sx + windowPillOverlay.monX;
                                    const layoutY = sy + windowPillOverlay.monY;
                                    for (const c of (HyprlandData.windowList ?? [])) {
                                        if (!c || c.floating || c.fullscreen)
                                            continue;
                                        if (Number(c.monitor ?? -2) !== monId)
                                            continue;
                                        if (activeWs > 0 && Number(c.workspace?.id ?? -2) !== activeWs)
                                            continue;
                                        const addr = PhoneScreenService._normAddr(c.address);
                                        if (addr === "" || addr === windowPillOverlay.winAddr)
                                            continue;
                                        const cx = Number(c.at?.[0] ?? 0);
                                        const cy = Number(c.at?.[1] ?? 0);
                                        const cw = Number(c.size?.[0] ?? 0);
                                        const ch = Number(c.size?.[1] ?? 0);
                                        if (layoutX >= cx && layoutX <= cx + cw && layoutY >= cy && layoutY <= cy + ch) {
                                            return {
                                                addr: addr,
                                                rect: { x: cx - windowPillOverlay.monX, y: cy - windowPillOverlay.monY, w: cw, h: ch }
                                            };
                                        }
                                    }
                                    return null;
                                }

                                onPressed: event => {
                                    const pt = pillDragArea.mapToItem(windowPillOverlay.contentItem, event.x, event.y);
                                    startSceneX = pt.x;
                                    startSceneY = pt.y;
                                    startWinX = Number(windowPillOverlay.win?.at?.[0] ?? 0);
                                    startWinY = Number(windowPillOverlay.win?.at?.[1] ?? 0);
                                    moved = false;
                                }

                                onPositionChanged: event => {
                                    if (!pressed)
                                        return;
                                    const pt = pillDragArea.mapToItem(windowPillOverlay.contentItem, event.x, event.y);
                                    const dx = pt.x - startSceneX;
                                    const dy = pt.y - startSceneY;
                                    if (!moved && Math.hypot(dx, dy) > 10) {
                                        moved = true;
                                        windowPillOverlay.expanded = false;
                                        windowPillOverlay.draggingWindow = true;
                                    }
                                    if (!moved)
                                        return;
                                    windowPillOverlay.dragCurX = pt.x;
                                    windowPillOverlay.dragCurY = pt.y;
                                    if (windowPillOverlay.winFloating) {
                                        const nx = Math.round(startWinX + dx);
                                        const ny = Math.round(startWinY + dy);
                                        Hyprland.dispatch(`hl.dsp.window.move({ x = ${nx}, y = ${ny}, window = "address:${windowPillOverlay.winAddr}" })`);
                                    } else {
                                        const hit = findSwapTarget(pt.x, pt.y);
                                        windowPillOverlay.hoveredSwapAddr = hit ? hit.addr : "";
                                        windowPillOverlay.hoveredSwapRect = hit ? hit.rect : null;
                                    }
                                }

                                onReleased: event => {
                                    if (!moved) {
                                        windowPillOverlay.expanded = !windowPillOverlay.expanded;
                                        return;
                                    }
                                    const pt = pillDragArea.mapToItem(windowPillOverlay.contentItem, event.x, event.y);
                                    const dx = pt.x - startSceneX;
                                    const dy = pt.y - startSceneY;
                                    if (!windowPillOverlay.winFloating) {
                                        if (windowPillOverlay.hoveredSwapAddr !== "") {
                                            PhoneScreenService.runWindowAction("swapWith", {
                                                addr: windowPillOverlay.winAddr,
                                                target: windowPillOverlay.hoveredSwapAddr
                                            });
                                        } else if (Math.hypot(dx, dy) > 48) {
                                            const dir = Math.abs(dx) >= Math.abs(dy)
                                                ? (dx > 0 ? "r" : "l")
                                                : (dy > 0 ? "d" : "u");
                                            PhoneScreenService.runWindowAction("swap", {
                                                addr: windowPillOverlay.winAddr,
                                                dir: dir
                                            });
                                        }
                                    } else {
                                        HyprlandData.updateWindowList();
                                    }
                                    windowPillOverlay.draggingWindow = false;
                                    windowPillOverlay.hoveredSwapAddr = "";
                                    windowPillOverlay.hoveredSwapRect = null;
                                }

                                onCanceled: {
                                    windowPillOverlay.draggingWindow = false;
                                    windowPillOverlay.hoveredSwapAddr = "";
                                    windowPillOverlay.hoveredSwapRect = null;
                                }
                            }
                        }

                        NeuralButton {
                            implicitWidth: Math.round(screenScope.finger * 0.7)
                            implicitHeight: windowPill.height - 16
                            horizontalPadding: 0
                            iconSize: Math.round(screenScope.finger * 0.24)
                            tone: NeuralButton.Tone.Danger
                            materialIcon: "close"
                            Accessible.name: Translation.tr("Close")
                            onClicked: PhoneScreenService.runWindowAction("close", { addr: windowPillOverlay.winAddr })
                        }
                    }
                }

                // What the window can do, under the pill.
                NeuralCard {
                    id: windowActionPanel
                    visible: windowPillOverlay.expanded
                    x: Math.max(12, Math.min(windowPillOverlay.width - width - 12, windowPill.x + (windowPill.width - width) / 2))
                    y: Math.min(windowPillOverlay.height - height - 12, windowPill.y + windowPill.height + 12)
                    readonly property real finger: screenScope.finger
                    readonly property int gap: Math.round(finger * 0.14)
                    readonly property int inset: Math.round(finger * 0.2)
                    width: Math.min(windowPillOverlay.width - 24, finger * 8.5)
                    height: actionCol.implicitHeight + 2 * inset
                    radius: finger * 0.36 + inset

                    // Swapping places is dragging the pill; the phone's own window menu has the arrows.
                    ColumnLayout {
                        id: actionCol
                        x: windowActionPanel.inset
                        y: windowActionPanel.inset
                        width: parent.width - 2 * windowActionPanel.inset
                        spacing: windowActionPanel.gap

                        GridLayout {
                            Layout.fillWidth: true
                            columns: 2
                            columnSpacing: windowActionPanel.gap
                            rowSpacing: windowActionPanel.gap

                            Repeater {
                                model: [
                                    { icon: windowPillOverlay.winFloating ? "grid_view" : "pip", label: windowPillOverlay.winFloating ? Translation.tr("Tile") : Translation.tr("Float"), op: "toggleFloat" },
                                    { icon: "fullscreen", label: Translation.tr("Fullscreen"), op: "fullscreen" },
                                    { icon: "layers", label: Translation.tr("Scratchpad"), op: "scratchpad" },
                                    { icon: "drive_file_move", label: Translation.tr("Drag Assist"), op: "dragAssist" }
                                ]
                                delegate: NeuralButton {
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    implicitHeight: windowActionPanel.finger
                                    buttonRadius: windowActionPanel.finger * 0.36
                                    iconSize: Math.round(windowActionPanel.finger * 0.3)
                                    textSize: Math.round(windowActionPanel.finger * 0.22)
                                    mainText: modelData.label
                                    materialIcon: modelData.icon
                                    onClicked: {
                                        windowPillOverlay.expanded = false;
                                        if (modelData.op === "dragAssist")
                                            PhoneScreenService.dragAssistOpen = true;
                                        else
                                            PhoneScreenService.runWindowAction(modelData.op, { addr: windowPillOverlay.winAddr });
                                    }
                                }
                            }
                        }

                        StyledText {
                            Layout.topMargin: windowActionPanel.gap
                            Layout.leftMargin: windowActionPanel.gap
                            text: Translation.tr("Move to workspace")
                            font.pixelSize: Math.round(windowActionPanel.finger * 0.2)
                            color: Appearance.colors.colSubtext
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: windowActionPanel.gap

                            Repeater {
                                model: 6
                                delegate: NeuralButton {
                                    required property int index
                                    readonly property bool isCurrent: Number(windowPillOverlay.win?.workspace?.id ?? -1) === index + 1
                                    Layout.fillWidth: true
                                    Layout.preferredWidth: 1
                                    implicitHeight: windowActionPanel.finger
                                    horizontalPadding: 0
                                    minimumWidth: 0
                                    buttonRadius: windowActionPanel.finger * 0.36
                                    textSize: Math.round(windowActionPanel.finger * 0.3)
                                    textWidth: 100
                                    tone: isCurrent ? NeuralButton.Tone.Primary : NeuralButton.Tone.Tonal
                                    mainText: String(index + 1)
                                    onClicked: {
                                        windowPillOverlay.expanded = false;
                                        PhoneScreenService.runWindowAction("moveToWs", { addr: windowPillOverlay.winAddr, ws: index + 1 });
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ── 2. Drag Assist Overlay + Magnetic Edges + Send to Phone + FileShelf ──
            PanelWindow {
                id: dragAssistOverlay
                screen: screenScope.modelData
                visible: screenScope.isMirroredScreen
                color: "transparent"
                exclusionMode: ExclusionMode.Ignore
                WlrLayershell.namespace: "quickshell:mirrorDragAssist"
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

                anchors {
                    top: true
                    bottom: true
                    left: true
                    right: true
                }

                property string statusBanner: ""
                Timer {
                    id: bannerClearTimer
                    interval: 2200
                    onTriggered: dragAssistOverlay.statusBanner = ""
                }

                function showStatus(msg) {
                    dragAssistOverlay.statusBanner = msg;
                    bannerClearTimer.restart();
                }

                mask: Region {
                    regions: [leftEdgeRegion, rightEdgeRegion, assistCardRegion, statusBannerRegion]
                }

                // Always there: the helper asks at the left one whether a drag is on.
                Region {
                    id: leftEdgeRegion
                    item: leftMagneticEdge
                }

                Region {
                    id: rightEdgeRegion
                    item: rightMagneticEdge
                }

                Region {
                    id: assistCardRegion
                    item: assistCard
                    intersection: (dragAssistOverlay.visible && PhoneScreenService.dragAssistOpen)
                        ? Intersection.Combine : Intersection.Subtract
                }

                Region {
                    id: statusBannerRegion
                    item: statusPill
                    intersection: (dragAssistOverlay.visible && dragAssistOverlay.statusBanner !== "")
                        ? Intersection.Combine : Intersection.Subtract
                }

                // Thin magnetic edges: a drag that rests on one opens the assist.
                MagneticEdge {
                    id: leftMagneticEdge
                    finger: screenScope.finger
                    anchors.left: parent.left
                    onHeard: PhoneScreenService.dragHeard()
                }
                MagneticEdge {
                    id: rightMagneticEdge
                    finger: screenScope.finger
                    atRight: true
                    anchors.right: parent.right
                }

                // What the drop did.
                NeuralCard {
                    id: statusPill
                    visible: dragAssistOverlay.statusBanner !== "" && !PhoneScreenService.dragAssistOpen
                    anchors.top: parent.top
                    anchors.topMargin: 24
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: statusRow.implicitWidth + screenScope.finger * 0.5
                    height: Math.round(screenScope.finger * 0.7)
                    radius: height / 2
                    paintMargin: 12

                    RowLayout {
                        id: statusRow
                        anchors.centerIn: parent
                        spacing: 12
                        MaterialSymbol {
                            text: "check_circle"
                            fill: 1
                            iconSize: Math.round(screenScope.finger * 0.32)
                            color: Appearance.colors.colPrimary
                        }
                        StyledText {
                            text: dragAssistOverlay.statusBanner
                            textFormat: Text.PlainText
                            font.pixelSize: Math.round(screenScope.finger * 0.22)
                            font.variableAxes: Object.assign({}, Appearance.font.variableAxes.main, { wght: 630 })
                            color: Appearance.colors.colOnLayer0
                        }
                    }
                }

                DragAssistCard {
                    id: assistCard
                    readonly property bool shown: PhoneScreenService.dragAssistOpen
                    anchors.top: parent.top
                    anchors.topMargin: shown ? 24 : 0
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width - 48, finger * 12)
                    height: implicitHeight
                    visible: opacity > 0
                    opacity: shown ? 1 : 0
                    workspaces: screenScope.monitorWorkspaces
                    finger: screenScope.finger
                    onStatus: message => dragAssistOverlay.showStatus(message)
                    Behavior on opacity {
                        enabled: !Appearance.reducedMotion
                        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(assistCard)
                    }
                    Behavior on anchors.topMargin {
                        enabled: !Appearance.reducedMotion
                        animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(assistCard)
                    }
                }
            }
        }
    }
}
