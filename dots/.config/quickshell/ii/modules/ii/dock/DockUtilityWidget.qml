import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import "./widgets"
import "utilities/DockUtilityCatalog.js" as DockUtilityCatalog
import "utilities/UtilityFiles.js" as UtilityFiles

/**
 * The dock's host for one utility widget (see utilities/DockUtilityCatalog.js).
 *
 * Everything the dock asks of a widget lives here once, so a tile only draws
 * its state: drag-to-reorder, the lens scale, the tooltip, files dropped on
 * it, the right-click menu (Square/Wide, Settings, Remove) and the panel a
 * click opens. The tile is loaded synchronously from utilities/<file>Tile.qml
 * and gets this host as `host`; the panel (<file>Panel.qml) gets it too.
 *
 * Tile contract (all optional, see utilities/UtilityTile.qml):
 *   tooltipText, panelSubtitle, panelWidth
 *   menuActions: [{ id, icon, text }]   extra rows on top of the menu
 *   function activate(): bool           a click; false opens the panel
 *   function menuAction(id)
 *   function dropFiles(urls)            for kinds with `drops`
 *   warmsPanel: bool                    false when a click does not open the
 *                                       panel, or building it does real work:
 *                                       hovering then prepares nothing
 *   folderPanel: bool                   the panel is a folder the tile's own
 *                                       pictures fly into, with
 *   folderPictures, folderPicture(i)    the pictures that fly into it
 *   panelTitle, panelSymbol, panelAction   when the panel is not the widget's
 *                                       own (the dashboard's is the tray):
 *                                       its header and its menu row
 *   preferredLength: real               the wide face's length, when it follows
 *                                       its content instead of a slot count
 *   function exportPaths(): [path]      files handed over when the widget is
 *                                       dragged off the dock
 */
Item {
    id: root

    property bool isVertical: false
    property var dockContent: null
    property int delegateIndex: -1
    property string kind: ""
    property bool wide: false

    readonly property var info: DockUtilityCatalog.find(root.kind)
    readonly property string title: root.info ? Translation.tr(root.info.title) : ""
    readonly property string symbol: root.info?.symbol ?? "widgets"
    readonly property bool hasPanel: root.info?.panel ?? false
    readonly property bool acceptsDrops: root.info?.drops ?? false

    readonly property real buttonSize: Appearance.sizes.dockButtonSize
    readonly property real dotMargin: root.dockContent?.dotMargin ?? Math.max(1, Math.round((Config.options?.dock.height ?? 60) * 0.2) - 2)
    readonly property real dotMarginV: root.dockContent?.dotMarginV ?? root.dotMargin
    // The body a tile draws in: an icon-sized square, or the card of a wide
    // widget inset like the other dock cards.
    readonly property real bodyWidth: root.wide ? Math.max(0, root.width - root.dotMargin * 2) : root.buttonSize
    readonly property real bodyHeight: root.wide ? Math.max(0, root.height - root.dotMarginV * 2) : root.buttonSize
    readonly property real widgetRadius: (Config.options?.dock?.widgetRadius ?? -1) >= 0
        ? Config.options.dock.widgetRadius
        : (Appearance.rounding.windowRounding + 12)
    // A chosen radius goes all the way to a circle; Auto keeps the icons' squircle.
    readonly property real bodyRadius: root.wide
        ? root.widgetRadius
        : Math.min(root.widgetRadius, (Config.options?.dock?.widgetRadius ?? -1) >= 0 ? root.buttonSize / 2 : Math.round(root.buttonSize * 0.3))

    // The lens's largest enlargement: tiles draw shapes and pictures this
    // much larger so they stay sharp while magnified.
    readonly property real renderScale: root.dockContent?.magnificationRenderScale ?? 1

    // Nothing ticks while the dock is away.
    readonly property bool live: root.dockContent?.dockWidgetsActive ?? true
    readonly property bool hovered: interaction.containsMouse
    property bool dropHovering: false
    readonly property bool panelOpen: (panelLoaderHost.item?.active ?? false) && !(panelLoaderHost.item?.isClosing ?? false)
    readonly property Item tile: tileLoader.item
    // Menus the panel opened in windows of their own.
    property var panelWindows: []
    readonly property real preferredLength: root.wide ? (root.tile?.preferredLength ?? 0) : 0
    function _reportLength() {
        root.dockContent?.setUtilityLength?.(root.kind, root.preferredLength > 0 ? Math.ceil(root.preferredLength) + root.dotMargin * 2 : 0);
    }
    onPreferredLengthChanged: root._reportLength()
    onDotMarginChanged: root._reportLength()
    property bool _panelWanted: false
    property bool _menuWanted: false

    readonly property real contentMagnification: root.dockContent ? root.dockContent._getSlotMagScale(root) : 1.0
    scale: root.contentMagnification
    transformOrigin: root.dockContent?.magnificationTransformOrigin ?? Item.Bottom

    function openPanel() {
        if (!root.hasPanel)
            return;
        if (panelLoaderHost.item) {
            panelLoaderHost.item.open();
            return;
        }
        root._panelWanted = true;
    }

    function closePanel() {
        panelLoaderHost.item?.close();
    }

    // The panel is the tile grown (DockMorphPopup): it hides the tile's drawing
    // while it holds it, and gets ready once the pointer rests on the tile.
    readonly property bool panelCovering: panelLoaderHost.item?.covering ?? false
    function warmPanel(pointerInside) {
        if (!root.hasPanel)
            return;
        const inside = pointerInside || panelWarmHover.hovered;
        const warms = inside && (root.tile?.warmsPanel ?? true);
        if (!panelLoaderHost.item) {
            if (!warms)
                return;
            root._panelWarmOnly = true;
            root._panelWanted = true;
            return;
        }
        if (warms)
            panelLoaderHost.item.warm();
        else if (!inside)
            panelLoaderHost.item.cool();
    }
    property bool _panelWarmOnly: false
    // HoverHandler stays true across child MouseAreas (e.g. DashboardTile's
    // tray arrow or FavoritesTile's site buttons), where `interaction.containsMouse` drops.
    HoverHandler {
        id: panelWarmHover
        onHoveredChanged: root.warmPanel(hovered)
    }

    function openWidgetMenu() {
        if (widgetMenuLoader.item) {
            widgetMenuLoader.item.open();
            return;
        }
        root._menuWanted = true;
    }

    function togglePanel() {
        if (root.panelOpen)
            root.closePanel();
        else
            root.openPanel();
    }

    function exportFiles() {
        const tile = root.tile;
        if (!tile || typeof tile.exportPaths !== "function")
            return null;
        const paths = tile.exportPaths() ?? [];
        if (paths.length === 0)
            return null;
        return {
            uriList: UtilityFiles.uriList(paths),
            icon: paths.length === 1 && UtilityFiles.isImage(paths[0]) ? "image-x-generic" : "text-x-generic"
        };
    }

    Component.onCompleted: root.dockContent?.registerUtilityHost(root.kind, root)
    onKindChanged: root.dockContent?.registerUtilityHost(root.kind, root)

    function _activate() {
        const tile = root.tile;
        if (tile && typeof tile.activate === "function" && tile.activate())
            return;
        root.togglePanel();
    }

    function _fileUrls(drop) {
        const urls = [];
        for (const url of drop.urls ?? [])
            urls.push(url.toString());
        if (urls.length === 0 && drop.hasText) {
            for (const line of String(drop.text).split(/\r?\n/)) {
                if (line.indexOf("file://") === 0)
                    urls.push(line.trim());
            }
        }
        return urls;
    }

    // ── Hover, click and drag-to-reorder, under the tile ───────────────────
    // A press that travels drags the widget; one that stays is a click. The
    // tile's own buttons sit above and take their presses first.
    readonly property real pressProgress: interaction.pressed && (interaction.pressedButtons & Qt.LeftButton)
        && !interaction.dragActive ? 1 : 0
    MouseArea {
        id: interaction
        anchors.fill: parent
        z: 0
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        preventStealing: true
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        property real pressCoord: 0
        property bool dragActive: false

        onEntered: root.dockContent?.onButtonEntered(root)
        onExited: root.dockContent?.onButtonExited(root)
        onPressed: event => pressCoord = root.isVertical ? event.y : event.x
        onPositionChanged: event => {
            if (!pressed || !(pressedButtons & Qt.LeftButton))
                return;
            const cur = root.isVertical ? event.y : event.x;
            if (!dragActive && Math.abs(cur - pressCoord) > 5 && root.delegateIndex >= 0) {
                dragActive = true;
                root.dockContent?.startItemDrag(root.delegateIndex, interaction, event.x, event.y);
            }
            if (dragActive)
                root.dockContent?.moveItemDrag(interaction, event.x, event.y);
        }
        onReleased: event => {
            if (dragActive) {
                dragActive = false;
                root.dockContent?.endItemDrag();
                return;
            }
            if (event.button === Qt.RightButton)
                root.openWidgetMenu();
            else if (event.button === Qt.MiddleButton)
                root.togglePanel();
            else
                root._activate();
        }
        onCanceled: {
            if (!dragActive)
                return;
            dragActive = false;
            root.dockContent?.cancelDrag();
        }
    }

    // Square ↔ wide: the slot glides (DockContent.animatedBaseBodyExtent)
    // and the face fades in over it, so the swap of content never snaps.
    onWideChanged: {
        if (Appearance.reducedMotion)
            return;
        faceFade.restart();
    }
    NumberAnimation {
        id: faceFade
        target: tileLoader
        property: "opacity"
        from: 0
        to: 1
        duration: Appearance.animation.elementMove.duration
        easing.type: Appearance.animation.elementMoveEnter.type
        easing.bezierCurve: Appearance.animation.elementMoveEnter.bezierCurve
    }

    Loader {
        id: tileLoader
        z: 1
        x: (root.width - root.bodyWidth) / 2
        y: (root.height - root.bodyHeight) / 2
        width: root.bodyWidth
        height: root.bodyHeight
        asynchronous: false
        function load() {
            if (!root.info) {
                tileLoader.source = "";
                return;
            }
            tileLoader.setSource(Qt.resolvedUrl("utilities/" + root.info.file + "Tile.qml"), { host: root });
        }
        Component.onCompleted: load()
        Connections {
            target: root
            function onKindChanged() { tileLoader.load(); }
        }
    }

    Loader {
        anchors.fill: parent
        z: 2
        active: root.acceptsDrops
        sourceComponent: DropArea {
            anchors.fill: parent
            keys: ["text/uri-list"]
            onEntered: drag => {
                root.dropHovering = true;
                drag.accept(Qt.CopyAction);
            }
            onExited: root.dropHovering = false
            onDropped: drop => {
                root.dropHovering = false;
                const urls = root._fileUrls(drop);
                if (urls.length > 0 && root.tile && typeof root.tile.dropFiles === "function") {
                    root.tile.dropFiles(urls);
                    drop.accept(Qt.CopyAction);
                }
            }
        }
    }

    DockTooltip {
        parentItem: root
        text: root.tile?.tooltipText || root.title
        showTooltip: interaction.containsMouse && !root.panelOpen && !(widgetMenuLoader.item?.active ?? false)
        tooltipOffset: -root.dotMarginV
    }

    // ── Panel: lazy-loaded only on first open ──────────────────────────────
    Loader {
        id: panelLoaderHost
        active: root.hasPanel && root._panelWanted
        sourceComponent: DockMorphPopup {
            id: panel
            readonly property bool folder: root.tile?.folderPanel ?? false
            anchorItem: root
            originItem: root.tile
            originColor: root.tile?.showSurface === false ? "transparent"
                : (root.tile?.surfaceColor ?? Appearance.colors.colLayer1Base)
            originRadius: root.bodyRadius
            originCount: root.tile?.folderPictures ?? 0
            originItemAt: index => root.tile?.folderPicture?.(index) ?? null
            faceItem: panel.originCount > 0 ? null : (root.tile?.face ?? null)
            scalesContent: !panel.folder
            growRoom: panel.folder ? 0 : 140
            childWindows: root.panelWindows
            contentComponent: panel.folder ? folderContent : panelContent

            Component {
                id: folderContent
                Loader {
                    Component.onCompleted: setSource(root.panelSource, { host: root, popup: panel })
                }
            }
            Component {
                id: panelContent
                DockMorphPanel {
                    popup: panel
                    title: root.tile?.panelTitle || root.title
                    subtitle: root.tile?.panelSubtitle ?? ""
                    symbol: root.tile?.panelSymbol || root.symbol
                    bodyWidth: (root.tile?.panelWidth ?? 340) - 16
                    body: Loader {
                        Component.onCompleted: setSource(root.panelSource, { host: root })
                    }
                }
            }
            Component.onCompleted: {
                if (root._panelWarmOnly)
                    panel.warm();
                else
                    panel.open();
                root._panelWarmOnly = false;
            }
        }
    }
    readonly property url panelSource: root.info ? Qt.resolvedUrl("utilities/" + root.info.file + "Panel.qml") : ""

    // ── Widget menu: lazy-loaded only on first right-click ─────────────────
    Loader {
        id: widgetMenuLoader
        active: root._menuWanted
        sourceComponent: DockContextMenuBase {
            id: widgetMenu
            anchorItem: root
            headerText: root.title
            headerSubtitle: root.wide ? Translation.tr("Wide widget") : Translation.tr("Square widget")
            headerSymbol: root.symbol
            menuId: "dockWidget"
            menuGroups: widgetMenu.menuOpen ? [
                (root.tile?.menuActions ?? []).map(action => Object.assign({ "block": "widgetActions" }, action)).concat(root.hasPanel ? [
                    { id: "__panel", icon: "open_in_full", text: root.tile?.panelAction || Translation.tr("Open") }
                ] : []),
                root.isVertical ? [] : [
                    root.wide
                        ? { id: "__square", icon: "crop_square", text: Translation.tr("Make square") }
                        : { id: "__wide", icon: "crop_16_9", text: Translation.tr("Make wide") }
                ],
                [
                    { id: "__settings", icon: "settings", text: Translation.tr("Widget settings") },
                    { id: "__remove", icon: "remove_circle", text: Translation.tr("Remove from dock"), destructive: true }
                ]
            ].filter(group => group.length > 0) : []

            onActionTriggered: actionId => {
                widgetMenu.close();
                switch (actionId) {
                case "__panel":
                    root.openPanel();
                    break;
                case "__square":
                    root.dockContent?.setUtilityWide(root.kind, false);
                    break;
                case "__wide":
                    root.dockContent?.setUtilityWide(root.kind, true);
                    break;
                case "__settings":
                    GlobalStates.openSettingsPage("dock", "widgets/DockUtilitiesConfig.qml");
                    break;
                case "__remove":
                    root.dockContent?.removeUtility(root.kind);
                    break;
                default:
                    if (root.tile && typeof root.tile.menuAction === "function")
                        root.tile.menuAction(actionId);
                }
            }
            Component.onCompleted: Qt.callLater(() => widgetMenu.open())
        }
    }

    // Menus and the panel hold the dock open while they show.
    property int _heldPopups: 0
    function _holdDock(open) {
        if (!root.dockContent)
            return;
        if (open) {
            root._heldPopups++;
            root.dockContent.registerContextMenuOpen();
        } else if (root._heldPopups > 0) {
            root._heldPopups--;
            root.dockContent.registerContextMenuClose();
        }
    }
    // Not a Connections: the panel can open while its Loader is still
    // building it, before anything could be connected.
    readonly property bool _panelActive: panelLoaderHost.item?.active ?? false
    on_PanelActiveChanged: root._holdDock(root._panelActive)
    Connections {
        target: widgetMenuLoader.item
        ignoreUnknownSignals: true
        function onActiveChanged() { root._holdDock(widgetMenuLoader.item?.active ?? false); }
    }
    Component.onDestruction: {
        root.dockContent?.unregisterUtilityHost(root.kind, root);
        while (root._heldPopups > 0)
            root._holdDock(false);
    }
}
