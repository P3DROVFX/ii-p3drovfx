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
import "../dock/utilities"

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

            readonly property var monitorWorkspaces: {
                const out = PhoneScreenService.output;
                const activeId = Number(screenScope.monitor?.activeWorkspace?.id ?? -1);
                const list = (Hyprland.workspaces?.values ?? [])
                    .filter(w => w && Number(w.id) > 0 && !String(w.name ?? "").startsWith("special:") && (w.monitor?.name ?? "") === out)
                    .map(w => ({
                        id: Number(w.id),
                        name: String(w.name ?? w.id),
                        active: activeId > 0 ? Number(w.id) === activeId : Boolean(w.active)
                    }))
                    .sort((a, b) => a.id - b.id);
                if (list.length === 0)
                    return [{ id: 1, name: "1", active: true }];
                return list;
            }

            readonly property var openWindows: {
                const activeWs = Number(screenScope.monitor?.activeWorkspace?.id ?? -1);
                const monId = Number(screenScope.monitor?.id ?? -1);
                return (HyprlandData.windowList ?? [])
                    .filter(c => c && Number(c.workspace?.id ?? 0) > 0 && !String(c.workspace?.name ?? "").startsWith("special:"))
                    .sort((a, b) => {
                        const aOther = Number(a.workspace?.id ?? -1) !== activeWs ? 0 : 1;
                        const bOther = Number(b.workspace?.id ?? -1) !== activeWs ? 0 : 1;
                        if (aOther !== bOther)
                            return aOther - bOther;
                        const aMon = Number(a.monitor ?? -2) === monId ? 0 : 1;
                        const bMon = Number(b.monitor ?? -2) === monId ? 0 : 1;
                        if (aMon !== bMon)
                            return aMon - bMon;
                        return Number(a.focusHistoryID ?? 999) - Number(b.focusHistoryID ?? 999);
                    })
                    .slice(0, 8);
            }

            // ── 1. Mirror Window Pill (tiled + floating window management) ────
            PanelWindow {
                id: windowPillOverlay
                screen: screenScope.modelData
                visible: screenScope.isMirroredScreen && screenScope.focusedWindow !== null && !PhoneScreenService.dragAssistOpen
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
                    color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.78)
                    border.width: 3
                    border.color: Appearance.colors.colPrimary
                }

                // Compact draggable pill anchored near top-center of focused window
                Rectangle {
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
                    height: 36
                    radius: height / 2
                    color: ColorUtils.transparentize(Appearance.colors.colLayer1, 0.08)
                    border.width: 1
                    border.color: windowPillOverlay.expanded || windowPillOverlay.draggingWindow
                        ? Appearance.colors.colPrimary
                        : ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.35)

                    RowLayout {
                        id: pillRow
                        anchors.centerIn: parent
                        spacing: 6

                        // Drag handle + title (tap to expand actions, drag to move/swap window)
                        Item {
                            id: dragHandle
                            Layout.preferredHeight: 32
                            Layout.preferredWidth: handleRow.implicitWidth + 8

                            RowLayout {
                                id: handleRow
                                anchors.centerIn: parent
                                spacing: 4

                                MaterialSymbol {
                                    text: windowPillOverlay.winFloating ? "open_with" : "drag_indicator"
                                    iconSize: 18
                                    color: Appearance.colors.colOnLayer1
                                }
                                StyledText {
                                    text: String(windowPillOverlay.win?.class ?? windowPillOverlay.win?.title ?? "").slice(0, 14)
                                    font.pixelSize: Appearance.font.pixelSize.smaller
                                    color: Appearance.colors.colOnLayer1
                                }
                                MaterialSymbol {
                                    text: windowPillOverlay.expanded ? "expand_less" : "expand_more"
                                    iconSize: 18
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

                        // Direct 1-tap close button
                        Rectangle {
                            Layout.preferredWidth: 28
                            Layout.preferredHeight: 28
                            radius: 14
                            color: closeMouse.pressed
                                ? Appearance.colors.colError
                                : ColorUtils.transparentize(Appearance.colors.colErrorContainer, 0.25)

                            MaterialSymbol {
                                anchors.centerIn: parent
                                text: "close"
                                iconSize: 16
                                color: closeMouse.pressed
                                    ? Appearance.colors.colOnError
                                    : Appearance.colors.colOnErrorContainer
                            }
                            MouseArea {
                                id: closeMouse
                                anchors.fill: parent
                                onClicked: PhoneScreenService.runWindowAction("close", { addr: windowPillOverlay.winAddr })
                            }
                        }
                    }
                }

                // Expanded quick window actions drawer under the pill
                Rectangle {
                    id: windowActionPanel
                    visible: windowPillOverlay.expanded
                    x: Math.max(12, Math.min(windowPillOverlay.width - width - 12, windowPill.x + (windowPill.width - width) / 2))
                    y: Math.min(windowPillOverlay.height - height - 12, windowPill.y + windowPill.height + 8)
                    width: Math.min(windowPillOverlay.width - 24, actionCol.implicitWidth + 24)
                    height: actionCol.implicitHeight + 20
                    radius: Appearance.rounding.large
                    color: ColorUtils.transparentize(Appearance.colors.colLayer1, 0.04)
                    border.width: 1
                    border.color: ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.35)

                    ColumnLayout {
                        id: actionCol
                        anchors.centerIn: parent
                        spacing: 8

                        // Primary actions row
                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 6

                            Repeater {
                                model: [
                                    { icon: windowPillOverlay.winFloating ? "grid_view" : "pip", label: windowPillOverlay.winFloating ? Translation.tr("Tile") : Translation.tr("Float"), op: "toggleFloat" },
                                    { icon: "inventory_2", label: Translation.tr("Scratch"), op: "scratchpad" },
                                    { icon: "fullscreen", label: Translation.tr("Full"), op: "fullscreen" },
                                    { icon: "drive_file_move", label: Translation.tr("Drag Aid"), op: "dragAssist" },
                                    { icon: "close", label: Translation.tr("Close"), op: "close" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.preferredHeight: 40
                                    Layout.preferredWidth: btnRow.implicitWidth + 16
                                    radius: 12
                                    color: modelData.op === "close"
                                        ? Appearance.colors.colErrorContainer
                                        : (actMouse.pressed ? Appearance.colors.colPrimaryContainer : Appearance.colors.colLayer2)

                                    RowLayout {
                                        id: btnRow
                                        anchors.centerIn: parent
                                        spacing: 4
                                        MaterialSymbol {
                                            text: modelData.icon
                                            iconSize: 18
                                            color: modelData.op === "close" ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnLayer2
                                        }
                                        StyledText {
                                            text: modelData.label
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: modelData.op === "close" ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnLayer2
                                        }
                                    }
                                    MouseArea {
                                        id: actMouse
                                        anchors.fill: parent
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
                        }

                        // Tiled directional move/swap buttons
                        RowLayout {
                            visible: !windowPillOverlay.winFloating
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 6

                            StyledText {
                                text: Translation.tr("Move:")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                            }

                            Repeater {
                                model: [
                                    { icon: "arrow_back", dir: "l" },
                                    { icon: "arrow_upward", dir: "u" },
                                    { icon: "arrow_downward", dir: "d" },
                                    { icon: "arrow_forward", dir: "r" }
                                ]
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.preferredWidth: 42
                                    Layout.preferredHeight: 36
                                    radius: 10
                                    color: dirMouse.pressed ? Appearance.colors.colPrimaryContainer : Appearance.colors.colLayer2
                                    MaterialSymbol {
                                        anchors.centerIn: parent
                                        text: modelData.icon
                                        iconSize: 20
                                        color: Appearance.colors.colOnLayer2
                                    }
                                    MouseArea {
                                        id: dirMouse
                                        anchors.fill: parent
                                        onClicked: PhoneScreenService.runWindowAction("swap", { addr: windowPillOverlay.winAddr, dir: modelData.dir })
                                    }
                                }
                            }
                        }

                        // Move window to workspace row
                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: 6

                            StyledText {
                                text: Translation.tr("Send to WS:")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                            }

                            Repeater {
                                model: [1, 2, 3, 4, 5, 6]
                                delegate: Rectangle {
                                    required property int modelData
                                    readonly property bool isCurrent: Number(windowPillOverlay.win?.workspace?.id ?? -1) === modelData
                                    Layout.preferredWidth: 34
                                    Layout.preferredHeight: 34
                                    radius: 10
                                    color: isCurrent
                                        ? Appearance.colors.colPrimaryContainer
                                        : (wsMoveMouse.pressed ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer2)
                                    StyledText {
                                        anchors.centerIn: parent
                                        text: String(modelData)
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: isCurrent ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer2
                                    }
                                    MouseArea {
                                        id: wsMoveMouse
                                        anchors.fill: parent
                                        onClicked: {
                                            windowPillOverlay.expanded = false;
                                            PhoneScreenService.runWindowAction("moveToWs", { addr: windowPillOverlay.winAddr, ws: modelData });
                                        }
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

                function localPathsFromDrop(drop) {
                    const out = [];
                    const urls = drop?.urls ?? [];
                    for (let i = 0; i < urls.length; i++) {
                        const raw = String(urls[i] ?? "");
                        if (raw === "")
                            continue;
                        const cleaned = FileUtils.trimFileProtocol(decodeURIComponent(raw));
                        if (cleaned !== "")
                            out.push(cleaned);
                    }
                    return out;
                }

                mask: Region {
                    regions: [leftEdgeRegion, rightEdgeRegion, assistCardRegion, statusBannerRegion]
                }

                Region {
                    id: leftEdgeRegion
                    item: leftMagneticEdge
                    intersection: (dragAssistOverlay.visible && !PhoneScreenService.dragAssistOpen)
                        ? Intersection.Combine : Intersection.Subtract
                }

                Region {
                    id: rightEdgeRegion
                    item: rightMagneticEdge
                    intersection: (dragAssistOverlay.visible && !PhoneScreenService.dragAssistOpen)
                        ? Intersection.Combine : Intersection.Subtract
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

                // Thin magnetic edge sensors: wake Drag Assist when any Wayland drag touches the edge
                Item {
                    id: leftMagneticEdge
                    visible: !PhoneScreenService.dragAssistOpen
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: 14
                    height: Math.min(240, parent.height * 0.35)

                    Rectangle {
                        anchors.left: parent.left
                        anchors.leftMargin: 2
                        anchors.verticalCenter: parent.verticalCenter
                        width: 3
                        height: 56
                        radius: 2
                        color: ColorUtils.transparentize(Appearance.colors.colPrimary, leftEdgeDrop.containsDrag ? 0.1 : 0.72)
                    }

                    DropArea {
                        id: leftEdgeDrop
                        anchors.fill: parent
                        keys: ["text/uri-list", "text/plain"]
                        onEntered: drag => {
                            drag.accept(Qt.CopyAction);
                            PhoneScreenService.dragAssistOpen = true;
                        }
                    }
                }

                Item {
                    id: rightMagneticEdge
                    visible: !PhoneScreenService.dragAssistOpen
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: 14
                    height: Math.min(240, parent.height * 0.35)

                    Rectangle {
                        anchors.right: parent.right
                        anchors.rightMargin: 2
                        anchors.verticalCenter: parent.verticalCenter
                        width: 3
                        height: 56
                        radius: 2
                        color: ColorUtils.transparentize(Appearance.colors.colPrimary, rightEdgeDrop.containsDrag ? 0.1 : 0.72)
                    }

                    DropArea {
                        id: rightEdgeDrop
                        anchors.fill: parent
                        keys: ["text/uri-list", "text/plain"]
                        onEntered: drag => {
                            drag.accept(Qt.CopyAction);
                            PhoneScreenService.dragAssistOpen = true;
                        }
                    }
                }

                // Confirmation toast after dropping to phone or FileShelf
                Rectangle {
                    id: statusPill
                    visible: dragAssistOverlay.statusBanner !== ""
                    anchors.top: parent.top
                    anchors.topMargin: 18
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: statusRow.implicitWidth + 28
                    height: 40
                    radius: 20
                    color: Appearance.colors.colPrimaryContainer
                    border.width: 1
                    border.color: Appearance.colors.colPrimary

                    RowLayout {
                        id: statusRow
                        anchors.centerIn: parent
                        spacing: 8
                        MaterialSymbol {
                            text: "check_circle"
                            iconSize: 18
                            color: Appearance.colors.colOnPrimaryContainer
                        }
                        StyledText {
                            text: dragAssistOverlay.statusBanner
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: Appearance.colors.colOnPrimaryContainer
                        }
                    }
                }

                // Expanded Drag Assist Overlay (top-center dockable panel leaving main screen free for dropping)
                Rectangle {
                    id: assistCard
                    visible: PhoneScreenService.dragAssistOpen
                    anchors.top: parent.top
                    anchors.topMargin: 14
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width - 32, 680)
                    height: assistContent.implicitHeight + 28
                    radius: Appearance.rounding.verylarge
                    color: ColorUtils.transparentize(Appearance.colors.colLayer0, 0.06)
                    border.width: 1.5
                    border.color: ColorUtils.transparentize(Appearance.colors.colPrimary, 0.4)

                    ColumnLayout {
                        id: assistContent
                        anchors.fill: parent
                        anchors.margins: 14
                        spacing: 10

                        // Header
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            MaterialSymbol {
                                text: "touch_app"
                                iconSize: 20
                                color: Appearance.colors.colPrimary
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: Translation.tr("Drag Assist · Hold over a target to switch, or drop to send")
                                font.pixelSize: Appearance.font.pixelSize.small
                                color: Appearance.colors.colOnLayer0
                                elide: Text.ElideRight
                            }
                            Rectangle {
                                Layout.preferredWidth: 32
                                Layout.preferredHeight: 32
                                radius: 16
                                color: Appearance.colors.colLayer2
                                MaterialSymbol {
                                    anchors.centerIn: parent
                                    text: "close"
                                    iconSize: 18
                                    color: Appearance.colors.colOnLayer2
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: PhoneScreenService.dragAssistOpen = false
                                }
                            }
                        }

                        // Row 1: Primary Drop Targets — Send to Phone + Park in FileShelf
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 10

                            // Send directly to connected Mirror phone via II-Tools / PhoneTransfers
                            Rectangle {
                                id: sendToPhoneZone
                                Layout.fillWidth: true
                                Layout.preferredHeight: 68
                                radius: Appearance.rounding.large
                                color: sendToPhoneDrop.containsDrag
                                    ? Appearance.colors.colPrimaryContainer
                                    : ColorUtils.transparentize(Appearance.colors.colPrimaryContainer, 0.55)
                                border.width: sendToPhoneDrop.containsDrag ? 2.5 : 1.5
                                border.color: Appearance.colors.colPrimary

                                RowLayout {
                                    anchors.centerIn: parent
                                    spacing: 10
                                    MaterialSymbol {
                                        text: "send_to_mobile"
                                        iconSize: 26
                                        color: Appearance.colors.colOnPrimaryContainer
                                    }
                                    ColumnLayout {
                                        spacing: 1
                                        StyledText {
                                            text: Translation.tr("Send to %1").arg(PhoneScreenService.deviceDisplayName)
                                            font.pixelSize: Appearance.font.pixelSize.normal
                                            font.weight: Font.Medium
                                            color: Appearance.colors.colOnPrimaryContainer
                                        }
                                        StyledText {
                                            text: Translation.tr("Drop files or text to transfer via II-Tools")
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: ColorUtils.transparentize(Appearance.colors.colOnPrimaryContainer, 0.25)
                                        }
                                    }
                                }

                                DropArea {
                                    id: sendToPhoneDrop
                                    anchors.fill: parent
                                    keys: ["text/uri-list", "text/plain"]
                                    onEntered: drag => drag.accept(Qt.CopyAction)
                                    onDropped: drop => {
                                        const dev = PhoneScreenService.dev;
                                        if (dev === "")
                                            return;
                                        if (drop.hasUrls) {
                                            const paths = dragAssistOverlay.localPathsFromDrop(drop);
                                            let sent = 0;
                                            for (let i = 0; i < paths.length; i++) {
                                                if (IiLinkService.sendFileToPhone(dev, paths[i]))
                                                    sent++;
                                            }
                                            if (sent > 0) {
                                                drop.accept(Qt.CopyAction);
                                                dragAssistOverlay.showStatus(
                                                    sent === 1
                                                        ? Translation.tr("Sending file to %1").arg(PhoneScreenService.deviceDisplayName)
                                                        : Translation.tr("Sending %1 files to %2").arg(sent).arg(PhoneScreenService.deviceDisplayName)
                                                );
                                                PhoneScreenService.dragAssistOpen = false;
                                            }
                                        } else if (drop.hasText) {
                                            const txt = String(drop.text ?? "").trim();
                                            if (txt !== "") {
                                                IiLinkService.sendTo(dev, { t: "clip", text: txt });
                                                drop.accept(Qt.CopyAction);
                                                dragAssistOverlay.showStatus(Translation.tr("Sent text to %1 clipboard").arg(PhoneScreenService.deviceDisplayName));
                                                PhoneScreenService.dragAssistOpen = false;
                                            }
                                        }
                                    }
                                }
                            }

                            // Drop into FileShelf (stage files between drags)
                            Rectangle {
                                id: shelfDropZone
                                Layout.preferredWidth: 210
                                Layout.preferredHeight: 68
                                radius: Appearance.rounding.large
                                color: shelfDrop.containsDrag
                                    ? Appearance.colors.colSecondaryContainer
                                    : Appearance.colors.colLayer2
                                border.width: shelfDrop.containsDrag ? 2 : 1
                                border.color: shelfDrop.containsDrag
                                    ? Appearance.colors.colSecondary
                                    : ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.4)

                                RowLayout {
                                    anchors.centerIn: parent
                                    spacing: 8
                                    MaterialSymbol {
                                        text: "inventory_2"
                                        iconSize: 22
                                        color: shelfDrop.containsDrag ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
                                    }
                                    ColumnLayout {
                                        spacing: 1
                                        StyledText {
                                            text: Translation.tr("Drop Shelf (%1)").arg(FileShelf.count)
                                            font.pixelSize: Appearance.font.pixelSize.small
                                            font.weight: Font.Medium
                                            color: shelfDrop.containsDrag ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2
                                        }
                                        StyledText {
                                            text: Translation.tr("Park & pick up later")
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: Appearance.colors.colSubtext
                                        }
                                    }
                                }

                                DropArea {
                                    id: shelfDrop
                                    anchors.fill: parent
                                    keys: ["text/uri-list"]
                                    onEntered: drag => drag.accept(Qt.CopyAction)
                                    onDropped: drop => {
                                        const paths = dragAssistOverlay.localPathsFromDrop(drop);
                                        if (paths.length > 0) {
                                            FileShelf.add(paths);
                                            drop.accept(Qt.CopyAction);
                                            dragAssistOverlay.showStatus(Translation.tr("Parked %1 item(s) in Drop Shelf").arg(paths.length));
                                        }
                                    }
                                }
                            }
                        }

                        // Row 2: Spring-Loaded Workspaces & Scratchpad (hover 450ms to switch keeping drag alive)
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: screenScope.monitorWorkspaces
                                delegate: Rectangle {
                                    id: wsChip
                                    required property var modelData
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 44
                                    radius: 12
                                    color: wsDrop.containsDrag
                                        ? Appearance.colors.colPrimaryContainer
                                        : (modelData.active ? Appearance.colors.colSecondaryContainer : Appearance.colors.colLayer2)
                                    border.width: wsDrop.containsDrag ? 2 : 1
                                    border.color: wsDrop.containsDrag
                                        ? Appearance.colors.colPrimary
                                        : ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.35)

                                    Timer {
                                        id: wsDwell
                                        interval: 450
                                        repeat: false
                                        onTriggered: PhoneScreenService._switchWorkspace(wsChip.modelData.id)
                                    }

                                    // Progress bar showing spring-loaded dwell activation
                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.bottom: parent.bottom
                                        height: 3
                                        radius: 2
                                        width: wsDrop.containsDrag ? parent.width : 0
                                        color: Appearance.colors.colPrimary
                                        Behavior on width {
                                            NumberAnimation { duration: wsDrop.containsDrag ? 450 : 80 }
                                        }
                                    }

                                    StyledText {
                                        anchors.centerIn: parent
                                        text: Translation.tr("WS %1").arg(wsChip.modelData.name)
                                        font.pixelSize: Appearance.font.pixelSize.small
                                        font.weight: wsChip.modelData.active ? Font.DemiBold : Font.Normal
                                        color: wsDrop.containsDrag
                                            ? Appearance.colors.colOnPrimaryContainer
                                            : (wsChip.modelData.active ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnLayer2)
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: PhoneScreenService._switchWorkspace(wsChip.modelData.id)
                                    }

                                    DropArea {
                                        id: wsDrop
                                        anchors.fill: parent
                                        keys: ["text/uri-list", "text/plain"]
                                        onEntered: drag => {
                                            drag.accept(Qt.CopyAction);
                                            wsDwell.restart();
                                        }
                                        onExited: wsDwell.stop()
                                        onDropped: wsDwell.stop()
                                    }
                                }
                            }

                            // Scratchpad spring-loaded chip
                            Rectangle {
                                id: scratchChip
                                Layout.preferredWidth: 120
                                Layout.preferredHeight: 44
                                radius: 12
                                color: scratchDrop.containsDrag ? Appearance.colors.colTertiaryContainer : Appearance.colors.colLayer2
                                border.width: scratchDrop.containsDrag ? 2 : 1
                                border.color: scratchDrop.containsDrag
                                    ? Appearance.colors.colTertiary
                                    : ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.35)

                                Timer {
                                    id: scratchDwell
                                    interval: 450
                                    repeat: false
                                    onTriggered: PhoneScreenService.runWindowAction("toggleScratchpad")
                                }

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.bottom: parent.bottom
                                    height: 3
                                    radius: 2
                                    width: scratchDrop.containsDrag ? parent.width : 0
                                    color: Appearance.colors.colTertiary
                                    Behavior on width {
                                        NumberAnimation { duration: scratchDrop.containsDrag ? 450 : 80 }
                                    }
                                }

                                RowLayout {
                                    anchors.centerIn: parent
                                    spacing: 4
                                    MaterialSymbol {
                                        text: "layers"
                                        iconSize: 16
                                        color: scratchDrop.containsDrag ? Appearance.colors.colOnTertiaryContainer : Appearance.colors.colOnLayer2
                                    }
                                    StyledText {
                                        text: Translation.tr("Scratchpad")
                                        font.pixelSize: Appearance.font.pixelSize.smaller
                                        color: scratchDrop.containsDrag ? Appearance.colors.colOnTertiaryContainer : Appearance.colors.colOnLayer2
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: PhoneScreenService.runWindowAction("toggleScratchpad")
                                }

                                DropArea {
                                    id: scratchDrop
                                    anchors.fill: parent
                                    keys: ["text/uri-list", "text/plain"]
                                    onEntered: drag => {
                                        drag.accept(Qt.CopyAction);
                                        scratchDwell.restart();
                                    }
                                    onExited: scratchDwell.stop()
                                    onDropped: scratchDwell.stop()
                                }
                            }
                        }

                        // Row 3: Open Windows (hover 450ms to jump to app window across workspaces)
                        Flow {
                            visible: screenScope.openWindows.length > 0
                            Layout.fillWidth: true
                            spacing: 6

                            Repeater {
                                model: screenScope.openWindows
                                delegate: Rectangle {
                                    id: appChip
                                    required property var modelData
                                    readonly property string addr: PhoneScreenService._normAddr(modelData?.address)
                                    height: 36
                                    width: Math.min(180, appChipRow.implicitWidth + 18)
                                    radius: 10
                                    color: appDrop.containsDrag ? Appearance.colors.colPrimaryContainer : Appearance.colors.colLayer2
                                    border.width: appDrop.containsDrag ? 2 : 1
                                    border.color: appDrop.containsDrag
                                        ? Appearance.colors.colPrimary
                                        : ColorUtils.transparentize(Appearance.colors.colOutlineVariant, 0.35)

                                    Timer {
                                        id: appDwell
                                        interval: 450
                                        repeat: false
                                        onTriggered: {
                                            if (appChip.addr !== "")
                                                Hyprland.dispatch(`focuswindow address:${appChip.addr}`);
                                        }
                                    }

                                    Rectangle {
                                        anchors.left: parent.left
                                        anchors.bottom: parent.bottom
                                        height: 3
                                        radius: 2
                                        width: appDrop.containsDrag ? parent.width : 0
                                        color: Appearance.colors.colPrimary
                                        Behavior on width {
                                            NumberAnimation { duration: appDrop.containsDrag ? 450 : 80 }
                                        }
                                    }

                                    RowLayout {
                                        id: appChipRow
                                        anchors.centerIn: parent
                                        spacing: 6
                                        StyledText {
                                            text: String(appChip.modelData?.class ?? appChip.modelData?.title ?? "").slice(0, 14)
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: appDrop.containsDrag ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnLayer2
                                        }
                                        StyledText {
                                            text: `W${Number(appChip.modelData?.workspace?.id ?? 0)}`
                                            font.pixelSize: Appearance.font.pixelSize.smaller - 1
                                            color: Appearance.colors.colSubtext
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        onClicked: {
                                            if (appChip.addr !== "")
                                                Hyprland.dispatch(`focuswindow address:${appChip.addr}`);
                                        }
                                    }

                                    DropArea {
                                        id: appDrop
                                        anchors.fill: parent
                                        keys: ["text/uri-list", "text/plain"]
                                        onEntered: drag => {
                                            drag.accept(Qt.CopyAction);
                                            appDwell.restart();
                                        }
                                        onExited: appDwell.stop()
                                        onDropped: appDwell.stop()
                                    }
                                }
                            }
                        }

                        // Row 4: Staged FileShelf items ready to drag out into any target app
                        Flow {
                            visible: FileShelf.count > 0
                            Layout.fillWidth: true
                            spacing: 6

                            StyledText {
                                height: 32
                                verticalAlignment: Text.AlignVCenter
                                text: Translation.tr("Shelf (drag out):")
                                font.pixelSize: Appearance.font.pixelSize.smaller
                                color: Appearance.colors.colSubtext
                            }

                            Repeater {
                                model: FileShelf.items.slice(-5).reverse()
                                delegate: Rectangle {
                                    id: shelfItemChip
                                    required property string modelData
                                    readonly property string fileName: String(modelData).split("/").pop() || modelData
                                    height: 32
                                    width: Math.min(180, shelfChipRow.implicitWidth + 16)
                                    radius: 10
                                    color: Appearance.colors.colSecondaryContainer

                                    RowLayout {
                                        id: shelfChipRow
                                        anchors.centerIn: parent
                                        spacing: 4
                                        MaterialSymbol {
                                            text: "draft"
                                            iconSize: 15
                                            color: Appearance.colors.colOnSecondaryContainer
                                        }
                                        StyledText {
                                            text: shelfItemChip.fileName.slice(0, 18)
                                            font.pixelSize: Appearance.font.pixelSize.smaller
                                            color: Appearance.colors.colOnSecondaryContainer
                                        }
                                    }

                                    FileDragArea {
                                        anchors.fill: parent
                                        paths: [shelfItemChip.modelData]
                                        onDragFinished: PhoneScreenService.dragAssistOpen = false
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
