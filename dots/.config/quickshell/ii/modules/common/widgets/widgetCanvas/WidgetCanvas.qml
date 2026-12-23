import QtQuick
import qs
import qs.modules.common
import qs.modules.common.functions

MouseArea {
    id: root

    readonly property bool isWidgetCanvas: true
    property real snapLineX: -1
    property real snapLineY: -1
    property bool draggingActive: false
    property bool gridOverlayEnabled: false
    // Standard desktop alignment grid snaps to 10px regardless of monitor.
    property int alignmentGridStep: 10
    onAlignmentGridStepChanged: if (dotGridLoader.item) dotGridLoader.item.requestPaint()
    // Visual grid points are spaced further apart than the snap step (28px).
    property int visualGridStep: 28
    onVisualGridStepChanged: if (dotGridLoader.item) dotGridLoader.item.requestPaint()

    // The area the lattice belongs to, and the corner it is cut to, in canvas
    // coordinates. Edit Mode shrinks the desktop into a rounded card, and a
    // square lattice would spill out past its corners; the host hands the card
    // in so the dots stop where the card does. Left alone it is the whole
    // canvas with no corner, which paints exactly as it always did.
    property rect gridCardRect: Qt.rect(0, 0, root.width, root.height)
    property real gridCardRadius: 0

    // Handed in by the surface that owns this canvas - the desktop's, and only
    // the desktop's. The overlay reuses this component and has its own
    // dismissal, so it must not follow the mode.
    property bool editMode: false
    // The mode's per-monitor shrink scalar, handed in by the owning window. The
    // lattice is drawn ON the card, so it has to know about that card's own
    // transition: the global progress would let a second monitor fade its
    // full-screen dots in for a shrink that never happens there, with a corner
    // radius divided by a scale never applied there.
    property real editProgress: 0

    // ── Selection ────────────────────────────────────────────────────────────
    // Marquee multi-select. Opt-in per canvas: the overlay's canvas closes
    // itself on a plain click, so a marquee defaulting on would turn every
    // dismiss-click into a selection gesture. The desktop widgets window is
    // the one canvas that opts in.
    //
    // The selection is session state on this canvas - it does not survive a
    // reload, cannot leak across monitors (each window owns its canvas), and
    // is never persisted anywhere.
    property bool selectionEnabled: false
    property var selectedWidgets: []
    property bool marqueeActive: false
    readonly property bool previewingSelection: marqueeActive
        && Math.max(marqueeRect.width, marqueeRect.height) >= Qt.styleHints.startDragDistance
    readonly property rect selectionBand: Qt.rect(marqueeRect.x, marqueeRect.y, marqueeRect.width, marqueeRect.height)

    function intersectsBand(box, band) {
        return box.x < band.x + band.width && box.x + box.width > band.x
            && box.y < band.y + band.height && box.y + box.height > band.y;
    }

    function picksWidget(widget, band) {
        return widget.visible && !widget.isPreview && (widget.draggable || (root.editMode && widget.pinned))
            && intersectsBand(widgetVisualRect(widget), band);
    }
    property real marqueeAnchorX: 0
    property real marqueeAnchorY: 0

    // A widget's right-click, announced rather than handled: the canvas knows
    // nothing about what a widget is, and the surface owning the canvas
    // decides what a menu about it looks like. Canvas coordinates.
    signal contextMenuRequested(string instanceId, real atX, real atY)
    // A right-click that landed on no widget: the desktop's own menu.
    signal canvasContextMenuRequested(real atX, real atY)
    // A long press on the wallpaper / background: opens the desktop context menu.
    signal canvasLongPressed(real atX, real atY)
    // The settled marquee band, announced once the canvas has taken its own
    // widgets from it. Other desktop surfaces (icons) cannot anchor a band of
    // their own without swallowing this MouseArea's presses, so they select
    // from the same gesture. Canvas coordinates.
    signal marqueeFinished(rect band)
    acceptedButtons: Qt.LeftButton | Qt.RightButton

    DesktopHoldRing {
        handler: canvasLongPressHandler
        available: root.selectionEnabled && !GlobalStates.screenLocked && !root.draggingActive
    }
    TapHandler {
        id: canvasLongPressHandler
        gesturePolicy: root.selectionEnabled ? TapHandler.DragThreshold : TapHandler.WithinBounds
        onLongPressed: {
            if (root.draggingWidget() !== null)
                return;
            root.canvasLongPressed(canvasLongPressHandler.point.position.x, canvasLongPressHandler.point.position.y);
        }
    }

    // The selection, taken off the desktop - one history entry for the lot.
    function removeSelection() {
        const ids = [];
        for (const widget of root.selectedWidgets) {
            if (widget && widget.widgetInstance && widget.widgetInstance.id)
                ids.push(widget.widgetInstance.id);
        }
        if (ids.length === 0)
            return;
        root.flushNudge();
        root.clearSelection();
        GlobalStates.editHistoryBeginBatch();
        for (const id of ids)
            Config.removeWidgetInstance(id);
        GlobalStates.editHistoryEndBatch();
    }

    // One more of each selected widget, beside its original.
    function duplicateSelection() {
        const members = [];
        for (const widget of root.selectedWidgets) {
            if (widget && widget.widgetInstance && widget.widgetInstance.id)
                members.push({ "id": widget.widgetInstance.id, "monitor": widget.widgetInstance.monitorName ?? "" });
        }
        if (members.length === 0)
            return;
        root.flushNudge();
        GlobalStates.editHistoryBeginBatch();
        for (const member of members)
            Config.duplicateWidgetInstance(member.id, member.monitor);
        GlobalStates.editHistoryEndBatch();
    }

    // The desktop's layer surface only takes keys while it is OnDemand; the
    // owning window reads this to arm it. A live selection needs the arrows
    // and Escape, the mode needs its keys throughout.
    readonly property bool keyboardFocusHeld: root.selectedWidgets.length > 0 || root.editMode
    onKeyboardFocusHeldChanged: {
        if (root.keyboardFocusHeld)
            root.forceActiveFocus();
    }
    focus: root.selectionEnabled

    // The global lock clears the selection unless the mode suppresses it: two
    // widgets still haloed under a lock would look live while doing nothing.
    readonly property bool positionsLocked: Config.options.background.widgets.lockWidgetPositions ?? false
    onPositionsLockedChanged: {
        if (root.positionsLocked && !root.editMode)
            root.clearSelection();
    }

    // Leaving the mode mid-drag cancels the gesture - it cannot commit, the
    // mode ending is not the user letting go. The selection goes with it: a
    // halo surviving the mode is a marquee with no visible way to clear it.
    onEditModeChanged: {
        if (root.editMode)
            return;
        root.cancelActiveDrag();
        root.clearSelection();
    }

    // The lock screen borrows this surface as its backdrop; a selection halo
    // has no business there, and a drag cannot outlive the desktop it was on.
    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            if (!GlobalStates.screenLocked)
                return;
            root.cancelActiveDrag();
            root.clearSelection();
        }
    }

    // ── Keys ─────────────────────────────────────────────────────────────────
    // The arrows are not gated on the mode: selecting a widget is what takes
    // this surface's keyboard focus, in the mode and out of it, so a
    // selection the user can make is a selection they can move. Outside the
    // mode the move still commits and simply records no history entry, which
    // is the existing grain: a drag outside the mode is unrecorded too.
    Keys.onPressed: event => {
        // Ctrl+Z / Ctrl+Shift+Z, by keysym so AZERTY's physical Z works.
        // Auto-repeat is dropped: every step is a config write, and a held
        // key would queue writes faster than the file's own reload settles.
        if (root.editMode && event.key === Qt.Key_Z && (event.modifiers & Qt.ControlModifier)) {
            event.accepted = true;
            if (event.isAutoRepeat)
                return;
            if (event.modifiers & Qt.ShiftModifier)
                GlobalStates.editRedo();
            else
                GlobalStates.editUndo();
            return;
        }
        // Ctrl+F opens the catalogue and puts the caret in its search field.
        // The field is on the chrome's surface, which holds no keyboard until
        // it asks for one, so the request travels rather than the key.
        if (root.editMode && event.key === Qt.Key_F && (event.modifiers & Qt.ControlModifier)) {
            event.accepted = true;
            if (event.isAutoRepeat)
                return;
            GlobalStates.editDrawerOpen = true;
            GlobalStates.editSearchFocusRequested();
            return;
        }
        // Delete takes the selection off; Ctrl+D doubles it. By keysym, like
        // Ctrl+Z above, so the layout does not matter; auto-repeat dropped so
        // a held key is one edit.
        if (root.editMode && (event.key === Qt.Key_Delete || event.key === Qt.Key_Backspace)
            && root.selectedWidgets.length > 0) {
            event.accepted = true;
            if (event.isAutoRepeat)
                return;
            root.removeSelection();
            return;
        }
        if (root.editMode && event.key === Qt.Key_D && (event.modifiers & Qt.ControlModifier)
            && root.selectedWidgets.length > 0) {
            event.accepted = true;
            if (event.isAutoRepeat)
                return;
            root.duplicateSelection();
            return;
        }
        const nudge = WidgetNudge.direction(event.key, root.arrowKeys);
        if (!nudge || root.selectedWidgets.length === 0)
            return;
        root.nudgeSelection(nudge.dx, nudge.dy);
        event.accepted = true;
    }
    // Escape is overloaded: it cancels a drag in flight and clears a
    // selection, and the mode may take it for its own exit only once neither
    // applies. EditModeLogic.resolveEscape owns that precedence.
    Keys.onEscapePressed: event => {
        const action = EditModeLogic.resolveEscape({
            "menuOpen": (GlobalStates.editWidgetMenuOpen && GlobalStates.editWidgetMenuCanvas === root) || GlobalStates.editBarMenuOpen,
            "desktopMenuOpen": GlobalStates.desktopMenuOpen,
            "drawerOpen": root.editMode && GlobalStates.editDrawerOpen,
            "gestureInFlight": root.draggingWidget() !== null || GlobalStates.editBarDragActive,
            "selectionCount": root.selectedWidgets.length,
            "tab": EditModeLogic.desktopTab
        });
        if (action === "closeMenu") {
            GlobalStates.closeEditWidgetMenu();
            GlobalStates.closeEditBarMenu();
            GlobalStates.closeDesktopMenu();
        }
        else if (action === "closeDrawer")
            GlobalStates.editDrawerOpen = false;
        else if (action === "cancelGesture") {
            root.cancelActiveDrag();
            GlobalStates.editBarDragCancel();
        }
        else if (action === "clearSelection")
            root.clearSelection();
        else if (action === "exit" && root.editMode)
            GlobalStates.editMode = false;
        else
            return;
        event.accepted = true;
    }
    // The four keys, named once. The module takes them as an argument rather
    // than reaching for Qt itself, because a `.pragma library` has no engine
    // context.
    readonly property var arrowKeys: ({
        "left": Qt.Key_Left,
        "right": Qt.Key_Right,
        "up": Qt.Key_Up,
        "down": Qt.Key_Down
    })

    // ── Arrow-key nudge ──────────────────────────────────────────────────────
    // One press moves the selection one lattice cell, rigidly: the delta is
    // decided by the first selected widget and shrunk to what every member's
    // own clamp allows, so a cluster stops at the first wall instead of
    // deforming against it. The first press of a run also puts an off-lattice
    // widget back on the lattice (WidgetNudge.step).
    //
    // The run is committed once, a beat after its last press, rather than per
    // press: auto-repeat delivers a press every ~30 ms, and a config write
    // each would both fill the undo stack (one Ctrl+Z per repeat) and run
    // into the config file's own reload, which clobbers writes made within
    // ~250 ms of each other. The widgets move immediately; only the store
    // waits. A key repeat has no release to hang the commit on, which is why
    // it is a timer and not a release handler.
    property var _nudgeRun: null
    Timer {
        id: nudgeCommit
        interval: 400
        repeat: false
        onTriggered: root.flushNudge()
    }

    function nudgeSelection(dirX, dirY) {
        const lattice = Math.max(1, root.alignmentGridStep);
        if (root._nudgeRun === null) {
            const members = [];
            for (const widget of root.selectedWidgets) {
                if (!widget || !widget.draggable || !widget.nudgeTo)
                    continue;
                members.push({
                    "widget": widget,
                    "x": widget.targetX,
                    "y": widget.targetY
                });
            }
            if (members.length === 0)
                return;
            root._nudgeRun = {
                "members": members
            };
        }
        const members = root._nudgeRun.members;
        if (members.length === 0)
            return;
        const leader = members[0];
        // Where the leader would land: a whole cell along, snapped back onto
        // the lattice. Every member then travels by that difference, so the
        // cluster keeps its shape.
        const wantX = dirX === 0 ? leader.x : WidgetNudge.step(leader.x, dirX * lattice, lattice, 0);
        const wantY = dirY === 0 ? leader.y : WidgetNudge.step(leader.y, dirY * lattice, lattice, 0);
        // Each member's own bounds, asked of its own clamp rather than
        // recomputed here: the widgets differ in size.
        const bounded = WidgetNudge.groupDelta(members.map(m => ({
            "x": m.x,
            "y": m.y,
            "minX": m.widget.dragMinimumX(),
            "maxX": m.widget.dragMaximumX(),
            "minY": m.widget.dragMinimumY(),
            "maxY": m.widget.dragMaximumY()
        })), wantX - leader.x, wantY - leader.y);
        nudgeCommit.restart();
        if (bounded.dx === 0 && bounded.dy === 0)
            return;
        for (const m of members) {
            m.x += bounded.dx;
            m.y += bounded.dy;
            m.widget.nudgeTo(m.x, m.y);
        }
    }

    // Commit the run: every member's new position in one history entry, so a
    // held key is one Ctrl+Z. Also called when something else needs the store
    // current - a drag starting, the selection changing.
    function flushNudge() {
        nudgeCommit.stop();
        const run = root._nudgeRun;
        root._nudgeRun = null;
        if (run === null)
            return;
        GlobalStates.editHistoryBeginBatch();
        for (const m of run.members) {
            if (m.widget && m.widget.commitPlacement)
                m.widget.commitPlacement(m.x, m.y);
        }
        GlobalStates.editHistoryEndBatch();
    }

    // ── Selection set ────────────────────────────────────────────────────────
    // Widgets are found by walking the subtree rather than kept in a registry:
    // each one sits inside its own FadeLoader, and a registry filled from
    // Component.onCompleted would depend on the loader having parented the
    // widget under the canvas by then.
    // The widget item behind an instance id, for the menu that acts on it;
    // null once the widget is gone.
    function widgetById(instanceId) {
        const all = root.widgetsUnder(root, []);
        for (let i = 0; i < all.length; i++) {
            const inst = all[i].widgetInstance;
            if (inst && inst.id === instanceId)
                return all[i];
        }
        return null;
    }

    function widgetsUnder(item, found) {
        const children = item.children;
        for (let i = 0; i < children.length; i++) {
            const child = children[i];
            if (child.isCanvasWidget === true)
                found.push(child);
            else
                root.widgetsUnder(child, found);
        }
        return found;
    }

    // The widget's drawn box in canvas coordinates: its Item scale is applied
    // around its centre, so the visual bounds differ from x/y/width/height by
    // the offsets AbstractBackgroundWidget publishes.
    function widgetVisualRect(widget) {
        const pos = widget.parent.mapToItem(root, widget.x, widget.y);
        return Qt.rect(pos.x + (widget.visualLeftOffset ?? 0), pos.y + (widget.visualTopOffset ?? 0), widget.visualWidth ?? widget.width, widget.visualHeight ?? widget.height);
    }

    // `draggable` is the selection filter on purpose: it already folds in
    // everything that must exclude a widget from a group move - the global
    // lock, a pin, a preview, a non-free placement strategy. Filtering on
    // anything narrower re-opens one of those.
    function selectWidgetsInRect(rect) {
        const picked = [];
        for (const widget of root.widgetsUnder(root, [])) {
            if (root.picksWidget(widget, rect))
                picked.push(widget);
        }
        root.applySelection(picked);
    }

    function applySelection(widgets) {
        root.flushNudge();
        for (const widget of root.selectedWidgets) {
            if (widget && widgets.indexOf(widget) === -1)
                widget.selected = false;
        }
        for (const widget of widgets)
            widget.selected = true;
        root.selectedWidgets = widgets;
    }

    function clearSelection() {
        if (root.selectedWidgets.length === 0)
            return;
        root.applySelection([]);
    }

    // ── Align and distribute ─────────────────────────────────────────────────
    // The selection could be moved as a rigid cluster and nothing else. Putting
    // three widgets on one line meant dragging each of them at a dot grid until
    // they looked right, which is the job an editor is supposed to do for you.
    //
    // The arithmetic is in widget_align.js, for the same reason the nudge's is:
    // nothing about a rendered widget is reachable from a test, so where each
    // member lands has to live somewhere that can be called without one.

    // The selection's drawn bounds, in canvas coordinates. A binding rather
    // than a function so the toolbar over it follows a group drag: reading
    // each member's x/y here is what makes this re-run when they move.
    readonly property rect selectionRect: {
        let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
        for (const widget of root.selectedWidgets) {
            if (!widget || !widget.visible)
                continue;
            const box = root.widgetVisualRect(widget);
            minX = Math.min(minX, box.x);
            minY = Math.min(minY, box.y);
            maxX = Math.max(maxX, box.x + box.width);
            maxY = Math.max(maxY, box.y + box.height);
        }
        if (!isFinite(minX))
            return Qt.rect(0, 0, 0, 0);
        return Qt.rect(minX, minY, maxX - minX, maxY - minY);
    }

    // Members in the shape widget_align.js wants: the DRAWN box, the STORED
    // coordinate, and each widget's own clamp. The two coordinates differ for
    // a scaled widget, which is why the module answers in deltas.
    function alignMembers() {
        const members = [];
        for (let i = 0; i < root.selectedWidgets.length; i++) {
            const widget = root.selectedWidgets[i];
            if (!widget || !widget.draggable || !widget.commitPlacement)
                continue;
            members.push({
                "id": widget.widgetInstance ? widget.widgetInstance.id : ("member" + i),
                "widget": widget,
                "x": widget.targetX,
                "y": widget.targetY,
                "box": root.widgetVisualRect(widget),
                "minX": widget.dragMinimumX(),
                "maxX": widget.dragMaximumX(),
                "minY": widget.dragMinimumY(),
                "maxY": widget.dragMaximumY()
            });
        }
        return members;
    }

    function alignSelection(mode) {
        root.flushNudge();
        const members = root.alignMembers();
        const moves = WidgetAlign.deltas(members, mode);
        // One gesture, one Ctrl+Z, however many widgets it moved.
        GlobalStates.editHistoryBeginBatch();
        for (const member of members) {
            const move = moves[member.id];
            if (!move)
                continue;
            // Only the commit: the widget re-reads its own placement and
            // slides there through the position Behavior it already has, so
            // asking it to draw the move as well would be the same movement
            // written twice.
            member.widget.commitPlacement(member.x + move.dx, member.y + move.dy);
        }
        GlobalStates.editHistoryEndBatch();
    }

    // A widget destroyed while selected or mid-drag never reaches its own
    // release, so the canvas drops it here (the widget calls this from
    // Component.onDestruction).
    function widgetRemoved(widget) {
        if (widget.isDragging)
            root.draggingActive = false;
        const idx = root.selectedWidgets.indexOf(widget);
        if (idx !== -1) {
            const next = root.selectedWidgets.slice();
            next.splice(idx, 1);
            root.selectedWidgets = next;
        }
        if (root._nudgeRun !== null)
            root._nudgeRun.members = root._nudgeRun.members.filter(m => m.widget !== widget);
        const group = root.groupDrag;
        if (group && (group.leader === widget || group.followers.some(entry => entry.widget === widget)))
            root.groupDrag = null;
    }

    // A press that starts on a widget is that widget's drag and never reaches
    // this handler. A press on empty canvas anchors the marquee; releasing it
    // replaces the selection with whatever the band covered, so a plain click
    // - a zero-size band over nothing - is the click-away deselect.
    onPressed: mouse => {
        // A press on the desktop lets the catalogue's search field go. The
        // field is on another surface, holding the keyboard exclusively, so no
        // click can take it away by itself.
        if (GlobalStates.editSearchFocused)
            GlobalStates.editSearchReleaseRequested();
        if (mouse.button === Qt.RightButton) {
            root.canvasContextMenuRequested(mouse.x, mouse.y);
            return;
        }
        if (!root.selectionEnabled || mouse.button !== Qt.LeftButton)
            return;
        // The global lock does not stop the band: it also selects desktop
        // shortcuts (marqueeFinished), which the lock has nothing to do with.
        // Locked widgets stay out of it through `draggable` in selectWidgetsInRect.
        root.marqueeAnchorX = mouse.x;
        root.marqueeAnchorY = mouse.y;
        root.marqueeActive = true;
    }
    onReleased: {
        if (!root.marqueeActive)
            return;
        const band = root.selectionBand;
        root.selectWidgetsInRect(band);
        root.marqueeFinished(band);
        root.marqueeActive = false;
    }
    onCanceled: root.marqueeActive = false

    // ── Group drag ───────────────────────────────────────────────────────────
    // Dragging any selected widget (the leader) moves the whole selection by
    // one delta. The leader reports its press and release; followers are moved
    // here by the leader's travel and committed here, through the same store
    // write a release runs - a follower never gets a release event.
    property var groupDrag: null

    function widgetDragStarted(widget) {
        root.flushNudge();
        // Escape has to reach this surface while the pointer is down.
        root.forceActiveFocus();
        if (root.selectedWidgets.indexOf(widget) === -1) {
            // Grabbing a widget outside the selection is a click-away.
            root.clearSelection();
            return;
        }
        // Re-filtered: a member may have been pinned or locked since it was
        // selected. It keeps its halo, it just does not move.
        const members = root.selectedWidgets.filter(member => member && member.draggable);
        let deltaMinX = -Infinity;
        let deltaMaxX = Infinity;
        let deltaMinY = -Infinity;
        let deltaMaxY = Infinity;
        let minX = Infinity, minY = Infinity, maxX = -Infinity, maxY = -Infinity;
        const followers = [];
        for (const member of members) {
            // Each member's own clamp, in its own frame: the bounds are how
            // far it may travel, and the group may travel no further than its
            // tightest member.
            deltaMinX = Math.max(deltaMinX, member.dragMinimumX() - member.x);
            deltaMaxX = Math.min(deltaMaxX, member.dragMaximumX() - member.x);
            deltaMinY = Math.max(deltaMinY, member.dragMinimumY() - member.y);
            deltaMaxY = Math.min(deltaMaxY, member.dragMaximumY() - member.y);
            const box = root.widgetVisualRect(member);
            minX = Math.min(minX, box.x);
            minY = Math.min(minY, box.y);
            maxX = Math.max(maxX, box.x + box.width);
            maxY = Math.max(maxY, box.y + box.height);
            if (member !== widget) {
                member.groupDragging = true;
                followers.push({
                    "widget": member,
                    "startX": member.x,
                    "startY": member.y
                });
            }
        }
        widget.groupDragMinX = widget.x + deltaMinX;
        widget.groupDragMaxX = widget.x + deltaMaxX;
        widget.groupDragMinY = widget.y + deltaMinY;
        widget.groupDragMaxY = widget.y + deltaMaxY;
        // Freeze the visual bounding-box centre relative to the leader once:
        // snap must not rescan the selection or follow rendered positions.
        const leaderPos = widget.parent.mapToItem(root, widget.x, widget.y);
        root.groupDrag = {
            "leader": widget,
            "startX": widget.x,
            "startY": widget.y,
            "centerOffsetX": (minX + maxX) / 2 - leaderPos.x,
            "centerOffsetY": (minY + maxY) / 2 - leaderPos.y,
            "followers": followers
        };
    }

    function syncGroupFollowers() {
        const group = root.groupDrag;
        if (group === null)
            return;
        const deltaX = group.leader.x - group.startX;
        const deltaY = group.leader.y - group.startY;
        for (const entry of group.followers) {
            entry.widget.x = entry.startX + deltaX;
            entry.widget.y = entry.startY + deltaY;
        }
    }

    Connections {
        target: root.groupDrag ? root.groupDrag.leader : null
        function onXChanged() {
            root.syncGroupFollowers();
        }
        function onYChanged() {
            root.syncGroupFollowers();
        }
    }

    // Called by the leader after it has landed and before it commits itself.
    // The landing point is passed in rather than read back off the leader: the
    // leader is told where it lands and may still be drawing its way there, and
    // a follower placed from a position that is still moving keeps whatever of
    // the gesture had not been drawn yet as a permanent offset - the cluster
    // lands out of shape.
    function widgetDragEnded(widget, finalX, finalY) {
        const group = root.groupDrag;
        if (group && group.leader === widget)
            root.groupDrag = null;
        widget.groupDragMinX = -Infinity;
        widget.groupDragMaxX = Infinity;
        widget.groupDragMinY = -Infinity;
        widget.groupDragMaxY = Infinity;
        if (!group || group.leader !== widget)
            return;
        // One gesture, one undo entry: every follower's commit below and the
        // leader's own - which runs after this returns, later in the same
        // release - collect into one batch, closed a turn later so the
        // leader's push cannot miss it. Without this the leader's entry sits
        // on top and the first Ctrl+Z would move the leader alone.
        GlobalStates.editHistoryBeginBatch();
        Qt.callLater(() => GlobalStates.editHistoryEndBatch());
        const deltaX = (finalX === undefined ? group.leader.x : finalX) - group.startX;
        const deltaY = (finalY === undefined ? group.leader.y : finalY) - group.startY;
        for (const entry of group.followers) {
            const landedX = entry.startX + deltaX;
            const landedY = entry.startY + deltaY;
            entry.widget.x = landedX;
            entry.widget.y = landedY;
            if (entry.widget.commitPlacement)
                entry.widget.commitPlacement(landedX, landedY);
            // Last: the flag is what holds the follower's own position
            // animation off, and the placement above is not a move to animate.
            entry.widget.groupDragging = false;
        }
    }

    // The cancel half: followers go back where the press found them, the
    // leader's bounds are handed back, and nothing is written.
    function widgetDragCancelled(widget) {
        const group = root.groupDrag;
        if (group && group.leader === widget)
            root.groupDrag = null;
        widget.groupDragMinX = -Infinity;
        widget.groupDragMaxX = Infinity;
        widget.groupDragMinY = -Infinity;
        widget.groupDragMaxY = Infinity;
        if (!group || group.leader !== widget)
            return;
        for (const entry of group.followers) {
            entry.widget.groupDragging = false;
            entry.widget.x = entry.startX;
            entry.widget.y = entry.startY;
        }
    }

    function draggingWidget() {
        for (const widget of root.widgetsUnder(root, [])) {
            if (widget.isDragging)
                return widget;
        }
        return null;
    }

    function cancelActiveDrag() {
        const widget = root.draggingWidget();
        if (widget && widget.cancelDrag)
            widget.cancelDrag();
    }

    // The lattice. A full-screen Canvas keeps its image (window size x DPR,
    // ~20 MB at 2880x1800) for as long as it exists, so it is built when the
    // lattice is wanted and released once it has faded out, instead of holding
    // that image for the rest of the session after the first drag.
    Loader {
        id: dotGridLoader
        anchors.fill: parent
        z: -1
        // The lattice shows for a drag, and once the mode has fully arrived.
        // Mid-transition it stays hidden: the desktop is being shrink-scaled on
        // every one of those frames, and a full-screen FBO sampled along with it
        // is a cost the open animation has no use for - nothing is being aligned
        // to the lattice while the card is still moving. Settling it also means
        // the canvas is allocated and painted exactly once, off the animation
        // path, instead of being rebuilt while the compositor is already busy.
        // `root.editProgress` is the host's PER-MONITOR scalar, so a second
        // monitor neither waits on a transition it does not have nor fades its
        // dots in for a shrink never applied there.
        readonly property bool modeSettled: !root.editMode
            || Appearance.reducedMotion || root.editProgress >= 1
        // Only while it is of use: a widget being dragged, or the Widgets
        // catalogue open (where widgets are picked to be placed). The rest of
        // the mode - the bar, the dock, the wallpaper - has nothing to align
        // to it, and a lattice over the whole card was just noise there.
        readonly property bool widgetsCatalogueOpen: GlobalStates.editDrawerOpen
            && GlobalStates.editDrawerSection === "widgets"
        readonly property bool wanted: (root.draggingActive
            || (root.editMode && modeSettled && widgetsCatalogueOpen)) && root.gridOverlayEnabled
        visible: wanted && opacity > 0.001
        opacity: wanted ? 0.4 : 0
        active: wanted || opacity > 0.001

        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }

        sourceComponent: Canvas {
            id: dotGrid
            anchors.fill: parent
            renderTarget: Canvas.FramebufferObject

            readonly property bool animating: root.editProgress > 0 && root.editProgress < 1

            property real dotSize: 2.6
            onDotSizeChanged: { if (dotGridLoader.wanted && !animating) requestPaint(); }
            readonly property color dotColor: Appearance.colors.colOnSurface

            // Uniform on purpose. A radial falloff around the dragged widget was
            // tried and reverted: it repainted this full-screen canvas on every
            // pointer frame with a per-dot alpha, which is ~20k Qt.rgba allocations
            // and fillStyle switches per frame — the grid could not keep up and
            // read as simply missing. Painted once per size/step change, it costs
            // nothing while you drag.

            // The card, and how far into a row the corner has eaten. Solved per row
            // rather than per dot: one square root a row instead of ~200 distance
            // tests, so the corner costs nothing on top of the loop that was
            // already here.
            readonly property rect card: root.gridCardRect
            readonly property real cardRadius: Math.max(0, Math.min(root.gridCardRadius, Math.min(card.width, card.height) / 2))

            onPaint: {
                if (!dotGridLoader.wanted)
                    return;
                const ctx = getContext("2d");
                ctx.reset();
                ctx.fillStyle = dotGrid.dotColor;

                const dotRadius = dotGrid.dotSize / 2;
                const step = Math.max(1, root.visualGridStep);
                const left = dotGrid.card.x;
                const top = dotGrid.card.y;
                const right = left + dotGrid.card.width;
                const bottom = top + dotGrid.card.height;
                const radius = dotGrid.cardRadius;
                const tau = Math.PI * 2;
                const radiusSq = radius * radius;

                ctx.beginPath();
                for (let y = 0; y <= height; y += step) {
                    if (y < top || y > bottom)
                        continue;
                    // How deep this row sits inside the corner's band, and so how
                    // far the arc has pulled the row's ends in.
                    const depth = Math.max(0, Math.max(top + radius - y, y - (bottom - radius)));
                    if (depth > radius)
                        continue;
                    const inset = depth > 0 ? radius - Math.sqrt(Math.max(0, radiusSq - depth * depth)) : 0;
                    const rowLeft = left + inset;
                    const rowRight = right - inset;
                    for (let x = 0; x <= width; x += step) {
                        if (x < rowLeft || x > rowRight)
                            continue;
                        ctx.moveTo(x + dotRadius, y);
                        ctx.arc(x, y, dotRadius, 0, tau);
                    }
                }
                ctx.fill();
            }

            onWidthChanged: { if (dotGridLoader.wanted && !animating) requestPaint(); }
            onHeightChanged: { if (dotGridLoader.wanted && !animating) requestPaint(); }
            onDotColorChanged: { if (dotGridLoader.wanted && !animating) requestPaint(); }
            onCardChanged: { if (dotGridLoader.wanted && !animating) requestPaint(); }
            // Whole pixels only: the corner grows with the shrink, and repainting a
            // full-screen lattice on every sub-pixel step of that animation is a
            // hitch nobody asked for.
            property int roundedRadius: Math.round(cardRadius)
            onRoundedRadiusChanged: { if (dotGridLoader.wanted && !animating) requestPaint(); }
            onVisibleChanged: {
                if (visible && !animating)
                    requestPaint();
            }
            onAnimatingChanged: {
                if (!animating && dotGridLoader.wanted)
                    requestPaint();
            }
        }
    }

    // The rubber band. Same family as the region selector's target frame, but
    // an in-place interaction on the canvas, not a modal overlay. mouseX/Y
    // track the pointer for the whole press.
    Rectangle {
        id: marqueeRect
        visible: root.marqueeActive
        z: 10
        x: Math.min(root.marqueeAnchorX, root.mouseX)
        y: Math.min(root.marqueeAnchorY, root.mouseY)
        width: Math.abs(root.mouseX - root.marqueeAnchorX)
        height: Math.abs(root.mouseY - root.marqueeAnchorY)
        color: Qt.alpha(Appearance.colors.colPrimary, 0.08)
        border.color: Appearance.colors.colPrimary
        border.width: 1.5
        radius: Appearance.rounding.unsharpenmore
    }

    // Snap guides. They used to be toggled by `visible`, which made them blink
    // in and out at full strength; they now fade, and carry a soft bloom so the
    // line reads as a guide rather than as a 1.5px scratch on the wallpaper.
    Item {
        id: snapLineV
        visible: opacity > 0.001
        opacity: root.snapLineX >= 0 ? 1 : 0
        x: root.snapLineX
        width: 1.5
        height: root.height
        z: 999
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(snapLineV)
        }
        Rectangle {
            anchors.centerIn: parent
            width: 9
            height: parent.height
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.5; color: Qt.rgba(Appearance.colors.colPrimary.r, Appearance.colors.colPrimary.g, Appearance.colors.colPrimary.b, 0.28) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }
        Rectangle {
            anchors.fill: parent
            color: Appearance.colors.colPrimary
        }
    }
    Item {
        id: snapLineH
        visible: opacity > 0.001
        opacity: root.snapLineY >= 0 ? 1 : 0
        y: root.snapLineY
        width: root.width
        height: 1.5
        z: 999
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(snapLineH)
        }
        Rectangle {
            anchors.centerIn: parent
            width: parent.width
            height: 9
            gradient: Gradient {
                GradientStop { position: 0.0; color: "transparent" }
                GradientStop { position: 0.5; color: Qt.rgba(Appearance.colors.colPrimary.r, Appearance.colors.colPrimary.g, Appearance.colors.colPrimary.b, 0.28) }
                GradientStop { position: 1.0; color: "transparent" }
            }
        }
        Rectangle {
            anchors.fill: parent
            color: Appearance.colors.colPrimary
        }
    }
}
