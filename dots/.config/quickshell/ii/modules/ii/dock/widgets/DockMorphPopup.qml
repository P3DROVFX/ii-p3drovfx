import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions

/**
 * A dock tile that opens by becoming its popup, the way a phone's home screen
 * opens a folder (Launcher3's FolderAnimationManager): one clock moves the
 * surface from the tile's rect, colour and corner to the card's, while every
 * picture on the tile flies from its place there to its place in the grid
 * (DockMorphFlight). Labels come in once the card has room for them. Closing is
 * the same path backwards, and reverses from wherever it is.
 *
 * The card opens over the tile, flush with its dock-side edge, so the tile
 * never has to leave the dock: the host only hides the tile's pictures while
 * `covering`.
 *
 * Two things keep the compositor out of the way. It fades every popup in and
 * out on its own (fadePopups inherits the 800 ms global animation), and mapping
 * a window costs several frames. So the surface maps, empty, once the pointer
 * rests on the tile (`warm()`), and it is emptied again before it unmaps.
 */
Item {
    id: root
    width: 0
    height: 0

    // ── What opens ───────────────────────────────────────────────────────────
    property Item anchorItem: parent
    /** The tile's own surface: the shape the card grows out of. */
    property Item originItem: anchorItem
    property color originColor: Appearance.colors.colLayer1Base
    property real originRadius: Appearance.rounding.small
    /** (index) => Item: the picture on the tile for that entry, or null. */
    property var originItemAt: null
    property int originCount: 4

    property Component contentComponent: null
    /** Drawn over the tile's face and gone as soon as it moves (a "+3" badge). */
    property Component faceComponent: null
    /**
     * For tiles that are not a set of pictures: the tile's own drawing, without
     * its surface. A snapshot of it flies to `faceSlot` (the panel's header,
     * measured on the card at rest) and dissolves into what is there. A
     * snapshot, because an item cannot be drawn in two windows.
     */
    property Item faceItem: null
    property rect faceSlot: Qt.rect(0, 0, 0, 0)
    /** Scale the content with the card, clipped to it, instead of flying its items. */
    property bool scalesContent: false
    /** Room kept past the card for content that grows while it is open. */
    property real growRoom: 0
    /** Rest beyond the dock and leave the tile alone, for popups that open on hover. */
    property bool detached: false
    readonly property real detachedGap: Appearance.sizes.elevationMargin
    /** Never take the pointer: the tile underneath keeps the hover. */
    property bool passive: false
    /** Windows opened from the card (an app's tray menu): a click there is not a click away. */
    property var childWindows: []
    property color surfaceColor: Appearance.m3colors.m3surfaceContainer
    property real cardRadius: Appearance.rounding.windowRounding
    property real cardPadding: 14
    /** Empty room around the card, for items dragged out of it. */
    property real motionMargin: 0
    property string dockPos: root.anchorItem?.dockContent?.dockPos ?? "bottom"

    // ── The folder grid ──────────────────────────────────────────────────────
    readonly property real cellIcon: Math.max(40, Math.min(64, Appearance.sizes.dockButtonSize))
    readonly property real cellWidth: root.cellIcon + 30
    readonly property real cellHeight: root.cellIcon + root.labelGap + root.labelHeight
    readonly property real labelGap: 6
    readonly property real labelHeight: Math.ceil(labelMetrics.height)
    readonly property real rowGap: 12
    readonly property int labelPixelSize: Appearance.font.pixelSize.smaller
    function columnsFor(count: int): int {
        // Up to four keeps the tile's own 2 x 2, so the grid is the tile grown.
        return count <= 1 ? 1 : count <= 4 ? 2 : count <= 9 ? 3 : count <= 16 ? 4 : 5;
    }
    FontMetrics {
        id: labelMetrics
        font.family: Appearance.font.family.main
        font.pixelSize: root.labelPixelSize
    }

    // ── State ────────────────────────────────────────────────────────────────
    /** Open, opening or closing. */
    property bool active: false
    property bool isClosing: false
    property bool pointerInsidePopup: false
    readonly property alias item: windowLoader.item
    /** The card stands in for the tile's pictures: hide them there. */
    readonly property bool covering: root.active && root._started && !root.detached
    readonly property bool resting: root.active && !root.isClosing && root.popupProgress === 1
    readonly property real popupProgress: Math.min(motion.lead, 1) === 1 && motion.trail === 1 ? 1 : Math.min(motion.lead, 0.999)
    signal closed()

    property bool _hovered: false
    property bool _wanted: false      // the window exists
    property bool _mapped: false      // it was measured and placed
    property bool _presented: false   // and its first frame is on screen
    property bool _started: false     // the card is drawn, over the tile
    property bool _closeAfterDrag: false

    function open(): void {
        if (root.active && !root.isClosing)
            return;
        const fresh = !root.active;
        root._closeAfterDrag = false;
        root.isClosing = false;
        coolTimer.stop();
        warmTimer.stop();
        if (fresh)
            motion.reset(0);
        root._prepare();
        root.active = true;
        root._readTile();
        root._grabFace();
        // Mid-close the springs turn around where they are.
        if (root._presented && root._faceReady)
            root._start();
        else
            presentFallback.restart();
    }

    // Until the window is up and the tile's drawing is in hand nothing is
    // drawn, so the real tile stays in view.
    function _start(): void {
        presentFallback.stop();
        if (!root._started) {
            root._readTile();
            root._started = true;
        }
        motion.animateTo(1);
    }
    function _startIfReady(): void {
        if (root.active && !root.isClosing && !root._started && root._presented && root._faceReady)
            root._start();
    }

    function close(): void {
        if (!root.active || root.isClosing)
            return;
        if (GlobalStates.fileDragActive) {
            root._closeAfterDrag = true;
            return;
        }
        root.isClosing = true;
        // The tile may have changed since it was opened.
        root._grabFace();
        root.pointerInsidePopup = false;
        presentFallback.stop();
        motion.animateTo(0);
    }

    /** The pointer is on the tile: get the surface ready for a click. */
    function warm(): void {
        root._hovered = true;
        coolTimer.stop();
        if (!root._wanted)
            warmTimer.restart();
    }
    function cool(): void {
        root._hovered = false;
        warmTimer.stop();
        if (!root.active)
            coolTimer.restart();
    }

    function _markPresented(): void {
        if (root._presented || !root._mapped)
            return;
        root._presented = true;
        root._startIfReady();
    }

    // ── The tile's drawing ───────────────────────────────────────────────────
    property var _faceGrab: null
    readonly property string faceUrl: root._faceGrab?.url?.toString() ?? ""
    property bool _faceFailed: false
    readonly property bool _faceReady: !root.faceItem || root._faceFailed || root.faceUrl !== ""
    function _grabFace(): void {
        const face = root.faceItem;
        if (!face)
            return;
        root._faceFailed = false;
        const density = Math.max(1.5, root._homeScale * (face.Screen?.devicePixelRatio ?? 1));
        // Keeping the result keeps its image alive.
        const asked = face.width >= 1 && face.height >= 1 && face.grabToImage(result => {
            root._faceGrab = result;
            root._startIfReady();
        }, Qt.size(Math.ceil(face.width * density), Math.ceil(face.height * density)));
        if (!asked)
            root._faceFailed = true;
    }

    function _finishClose(): void {
        root.active = false;
        root.isClosing = false;
        root._started = false;
        root.closed();
        // The window stays a moment, empty: a second click is instant, and
        // what the compositor fades out has nothing on it.
        coolTimer.restart();
    }

    // Long enough that sweeping along the dock maps nothing.
    Timer {
        id: warmTimer
        interval: 90
        onTriggered: root._prepare()
    }
    Timer {
        id: coolTimer
        interval: 1200
        onTriggered: {
            if (root.active || root._hovered)
                return;
            // Destroying a window inside a drag's nested event loop aborts Qt.
            if (GlobalStates.fileDragActive) {
                coolTimer.restart();
                return;
            }
            root._faceGrab = null;
            root._mapped = false;
            root._presented = false;
            root._wanted = false;
        }
    }
    // Never leave a click waiting on a frame that does not come.
    Timer {
        id: presentFallback
        interval: 160
        onTriggered: {
            root._markPresented();
            if (root.active && !root.isClosing && !root._started)
                root._start();
        }
    }

    Connections {
        target: ContextMenus
        function onDismissAllRequested() { root.close(); }
    }
    Connections {
        target: GlobalStates
        function onFileDragActiveChanged() {
            if (!GlobalStates.fileDragActive && root._closeAfterDrag) {
                root._closeAfterDrag = false;
                root.close();
            }
        }
    }

    // ── Motion ───────────────────────────────────────────────────────────────
    DockMorphMotion {
        id: motion
        onTicked: {
            // The dock may have moved under the open card (an app launched, a
            // member left): land on the tile where it is now.
            if (root.isClosing)
                root._readTile();
        }
        onSettled: value => {
            if (value === 0 && root.isClosing)
                root._finishClose();
        }
    }
    readonly property bool sideDock: root.dockPos === "left" || root.dockPos === "right"
    readonly property real motionX: root.dockPos === "left" ? -1 : root.dockPos === "right" ? 1 : 0
    readonly property real motionY: root.dockPos === "top" ? -1 : root.dockPos === "bottom" ? 1 : 0
    readonly property real progressX: root.sideDock ? motion.lead : motion.trail
    readonly property real progressY: root.sideDock ? motion.trail : motion.lead
    /** 0 → 1 while the motion crosses that stretch. */
    function phase(from: real, to: real): real {
        const t = Math.max(0, Math.min(1, (Math.min(motion.lead, motion.trail) - from) / (to - from)));
        return t * t * (3 - 2 * t);
    }
    readonly property real labelReveal: root.phase(0.5, 0.95)

    // ── Geometry ─────────────────────────────────────────────────────────────
    // Everything on the stage is in the popup surface's coordinates, which are
    // the dock window's minus the surface's corner.
    property real surfaceX: 0
    property real surfaceY: 0
    property real surfaceWidth: 1
    property real surfaceHeight: 1
    property rect homeRect: Qt.rect(0, 0, 0, 0)
    property var sourceRects: []
    property real _homeScale: 1

    property real contentWidth: 0
    property real contentHeight: 0
    readonly property real targetWidth: root.contentWidth + root.cardPadding * 2
    readonly property real targetHeight: root.contentHeight + root.cardPadding * 2
    // The tile's rect in the dock window when the card was placed; the card
    // stays put even if the tile moves on.
    property rect _placedHome: Qt.rect(0, 0, 0, 0)

    property real cardWidth: root.targetWidth
    property real cardHeight: root.targetHeight
    Behavior on cardWidth {
        enabled: root.resting
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(root)
    }
    Behavior on cardHeight {
        enabled: root.resting
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(root)
    }
    readonly property point _cardCorner: root._cornerFor(root._placedHome, root.cardWidth, root.cardHeight)
    readonly property real cardX: root._cardCorner.x - root.surfaceX
    readonly property real cardY: root._cardCorner.y - root.surfaceY
    readonly property real contentX: root.cardX + root.cardPadding
    readonly property real contentY: root.cardY + root.cardPadding

    function _mix(from: real, to: real, amount: real): real {
        return from + (to - from) * amount;
    }
    readonly property rect liveRect: Qt.rect(
        root._mix(root.homeRect.x, root.cardX, root.progressX),
        root._mix(root.homeRect.y, root.cardY, root.progressY),
        Math.max(1, root._mix(root.homeRect.width, root.cardWidth, root.progressX)),
        Math.max(1, root._mix(root.homeRect.height, root.cardHeight, root.progressY)))

    function _windowRect(item: Item): rect {
        const a = item.mapToItem(null, 0, 0);
        const b = item.mapToItem(null, item.width, item.height);
        return Qt.rect(a.x, a.y, b.x - a.x, b.y - a.y);
    }

    // Flush with the tile's dock-side edge (or past its other one, detached),
    // centred on it, inside the screen.
    function _cornerFor(home: rect, width: real, height: real): point {
        const win = root.anchorItem?.QsWindow?.window ?? null;
        const gap = Appearance.sizes.hyprlandGapsOut ?? 0;
        let x = home.x + (home.width - width) / 2;
        let y = home.y + (home.height - height) / 2;
        if (root.sideDock) {
            x = root.dockPos === "left" ? home.x : home.x + home.width - width;
            if (root.detached)
                x -= root.motionX * (home.width + root.detachedGap);
            if (win)
                y = Math.max(gap, Math.min(y, win.height - height - gap));
        } else {
            y = root.dockPos === "top" ? home.y : home.y + home.height - height;
            if (root.detached)
                y -= root.motionY * (home.height + root.detachedGap);
            if (win)
                x = Math.max(gap, Math.min(x, win.width - width - gap));
        }
        return Qt.point(Math.round(x), Math.round(y));
    }

    // Places the surface around where the card will rest. A surface already on
    // screen is left alone unless the card would not fit in it: moving it is a
    // round trip to the compositor, and the stage follows the tile anyway.
    function _place(): void {
        if (!root.originItem)
            return;
        const home = root._windowRect(root.originItem);
        if (!root.active || root.motionAtRest)
            root._placedHome = home;
        const margin = Math.max(24, root.motionMargin);
        const corner = root._cornerFor(root._placedHome, root.targetWidth, root.targetHeight);
        const slack = 20;
        const fits = root._mapped
            && corner.x - slack >= root.surfaceX && corner.y - slack >= root.surfaceY
            && corner.x + root.targetWidth + slack <= root.surfaceX + root.surfaceWidth
            && corner.y + root.targetHeight + slack <= root.surfaceY + root.surfaceHeight;
        if (fits)
            return;
        // The card and, detached, the tile it comes out of. Content that grows
        // makes the card taller: away from the dock, or both ways beside it.
        const above = root.dockPos === "top" ? 0 : root.sideDock ? root.growRoom / 2 : root.growRoom;
        const left = Math.min(corner.x, home.x);
        const top = Math.min(corner.y - above, home.y);
        const right = Math.max(corner.x + root.targetWidth, home.x + home.width);
        const bottom = Math.max(corner.y + root.targetHeight + root.growRoom - above, home.y + home.height);
        root.surfaceX = Math.floor(left) - margin;
        root.surfaceY = Math.floor(top) - margin;
        root.surfaceWidth = Math.ceil(right - left) + margin * 2;
        root.surfaceHeight = Math.ceil(bottom - top) + margin * 2;
        if (root._mapped)
            root.item?.anchor.updateAnchor();
    }
    readonly property bool motionAtRest: !motion.running && motion.lead === 0

    function _toStage(r: rect): rect {
        return Qt.rect(r.x - root.surfaceX, r.y - root.surfaceY, r.width, r.height);
    }
    function _readTile(): void {
        if (!root.originItem)
            return;
        root.homeRect = root._toStage(root._windowRect(root.originItem));
        root._homeScale = root.homeRect.width / Math.max(1, root.originItem.width);
        const rects = [];
        for (let i = 0; i < root.originCount; i++) {
            const picture = root.originItemAt ? root.originItemAt(i) : null;
            rects.push(picture && picture.width > 0 ? root._toStage(root._windowRect(picture)) : null);
        }
        root.sourceRects = rects;
    }

    function _contentResized(): void {
        const content = root.item?.content ?? null;
        root.contentWidth = content?.implicitWidth ?? 0;
        root.contentHeight = content?.implicitHeight ?? 0;
        if (root._mapped)
            root._place();
    }

    // The window is built, measured and placed before it maps, so it never
    // shows at a provisional size.
    function _prepare(): void {
        root._wanted = true;
        root._contentResized();
        root._place();
        root._mapped = true;
        if (!root.active)
            root._grabFace();
    }

    Loader {
        id: windowLoader
        active: root._wanted

        sourceComponent: PopupWindow {
            id: popupWindow
            readonly property alias content: contentLoader.item
            visible: root._mapped
            color: "transparent"
            implicitWidth: root.surfaceWidth
            implicitHeight: root.surfaceHeight

            anchor {
                adjustment: PopupAdjustment.None
                window: root.anchorItem?.QsWindow?.window ?? null
                rect.x: root.surfaceX
                rect.y: root.surfaceY
            }

            // Out of the pointer's way unless it is open; while it closes the
            // tile underneath can already be clicked again.
            mask: Region {
                item: root.active && !root.isClosing && !root.passive ? stage : nothing
            }

            // The grab joins once the input region has reached the compositor:
            // taken in the same commit, it is cleared at once.
            property bool grabArmed: false
            Timer {
                interval: 120
                running: root.active && !root.isClosing && root._presented && !root.passive
                onTriggered: popupWindow.grabArmed = true
            }
            Connections {
                target: root
                function onIsClosingChanged() {
                    if (root.isClosing)
                        popupWindow.grabArmed = false;
                }
                function onActiveChanged() {
                    if (!root.active)
                        popupWindow.grabArmed = false;
                }
            }
            HyprlandFocusGrab {
                active: popupWindow.grabArmed && !GlobalStates.fileDragActive
                windows: [popupWindow].concat(root.childWindows)
                onCleared: {
                    if (popupWindow.grabArmed && !GlobalStates.fileDragActive)
                        root.close();
                }
            }

            Item { id: nothing; width: 0; height: 0 }

            Connections {
                target: stage.Window.window
                enabled: !root._presented
                function onFrameSwapped() { root._markPresented(); }
            }

            Item {
                id: stage
                anchors.fill: parent
                // By opacity: a warm surface has its items ready but draws none.
                opacity: root._started ? 1 : 0
                focus: true
                Keys.onEscapePressed: event => {
                    event.accepted = true;
                    root.close();
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: root.active
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onPressed: root.close()
                }

                DockMorphSurface {
                    anchors.fill: parent
                    cardRect: root.liveRect
                    cornerRadius: root._mix(root.originRadius * root._homeScale, root.cardRadius, Math.max(0, Math.min(1, motion.lead)))
                    fillColor: ColorUtils.mix(root.surfaceColor, root.originColor, root.phase(0, 0.7))
                    // Under Hyprland's popup blur threshold (ignore_alpha 0.19
                    // on quickshell.*). It rises midway: a shadow that starts
                    // with the tile darkens the dock around it.
                    shadowColor: ColorUtils.applyAlpha(Appearance.m3colors.m3shadow, 0.17 * root.phase(0.25, 0.9))
                    leadAxis: Qt.vector2d(-root.motionX, -root.motionY)
                    readonly property real reach: Math.min(1, (root.sideDock ? root.liveRect.width : root.liveRect.height) / 160)
                    bow: Math.max(-7, Math.min(12, motion.leadVelocity * 1.3)) * reach
                    pinch: Math.max(0, Math.min(5, motion.leadVelocity * 0.5)) * reach
                }

                Item {
                    id: cardArea
                    x: root.cardX
                    y: root.cardY
                    z: 1
                    width: root.cardWidth
                    height: root.cardHeight
                    // Presses between the cells stay in the card.
                    MouseArea {
                        anchors.fill: parent
                        enabled: root.active
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                    }
                }
                Item {
                    id: contentArea
                    // Flying items cross the whole stage; scaled content lives
                    // inside the card as it is right now.
                    readonly property real shrink: root.scalesContent ? root.liveRect.width / Math.max(1, root.cardWidth) : 1
                    x: root.scalesContent ? root.liveRect.x : 0
                    y: root.scalesContent ? root.liveRect.y : 0
                    z: 2
                    width: root.scalesContent ? root.liveRect.width : stage.width
                    height: root.scalesContent ? root.liveRect.height : stage.height
                    clip: root.scalesContent && (motion.running || Math.abs(root.cardHeight - root.targetHeight) > 0.5)
                    opacity: root.scalesContent ? root.phase(0.2, 0.7) : 1

                    Loader {
                        id: contentLoader
                        x: root.scalesContent ? root.cardPadding * contentArea.shrink : root.contentX
                        y: root.scalesContent ? root.cardPadding * contentArea.shrink : root.contentY
                        scale: contentArea.shrink
                        transformOrigin: Item.TopLeft
                        enabled: root.active && !root.isClosing
                        sourceComponent: root.contentComponent
                    }
                }
                Image {
                    readonly property bool slotted: root.faceSlot.width > 0
                    readonly property real shrink: contentArea.shrink
                    readonly property real progress: Math.max(0, Math.min(1, Math.min(motion.lead, motion.trail)))
                    z: 3
                    visible: opacity > 0 && status === Image.Ready
                    opacity: 1 - root.phase(0.2, 0.6)
                    source: root.faceUrl
                    cache: false
                    smooth: true
                    mipmap: true
                    // Without a slot it stays in the middle of the card.
                    width: slotted ? root._mix(root.homeRect.width, root.faceSlot.width * shrink, progress) : root.homeRect.width
                    height: slotted ? root._mix(root.homeRect.height, root.faceSlot.height * shrink, progress) : root.homeRect.height
                    x: root.liveRect.x + (slotted ? root.faceSlot.x * shrink * progress : (root.liveRect.width - width) / 2)
                    y: root.liveRect.y + (slotted ? root.faceSlot.y * shrink * progress : (root.liveRect.height - height) / 2)
                }
                Connections {
                    target: contentLoader.item
                    function onImplicitWidthChanged() { root._contentResized(); }
                    function onImplicitHeightChanged() { root._contentResized(); }
                }

                HoverHandler {
                    id: stageHover
                    readonly property bool overCard: stageHover.hovered
                        && stageHover.point.position.x >= root.cardX && stageHover.point.position.x < root.cardX + root.cardWidth
                        && stageHover.point.position.y >= root.cardY && stageHover.point.position.y < root.cardY + root.cardHeight
                    onOverCardChanged: root.pointerInsidePopup = overCard
                }

                Loader {
                    x: root.liveRect.x
                    y: root.liveRect.y
                    z: 3
                    width: root.liveRect.width
                    height: root.liveRect.height
                    active: root.faceComponent !== null
                    sourceComponent: root.faceComponent
                    opacity: 1 - root.phase(0, 0.3)
                    visible: opacity > 0
                }
            }
        }
    }
}
