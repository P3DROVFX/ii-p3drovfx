pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.common.dock
import qs.modules.common.functions
import qs.services

/**
 * The live preview, big: the strip on the dock grows into the whole window,
 * landing on the very part of it the strip shows. Under it, what can be watched
 * instead, as pictures. "Framing" chooses the part the dock keeps showing.
 */
DockMorphPopup {
    id: root

    /** The window being watched, or null while its app is closed. */
    property var toplevel: null
    property bool captureAllowed: true
    /** Width over height of the strip on the dock; 0 when it shows no window. */
    property real slotAspect: 2.6
    /** The window's proportions as the strip knows them, before the first big frame. */
    property real knownAspect: 16 / 9
    // Kept while the next window's first frame is on its way.
    property real _stageAspect: 16 / 9

    readonly property string appId: DockLivePreviewService.preferredAppId
    readonly property bool hasApp: root.appId !== ""

    scalesContent: true
    originCount: 0
    cardPadding: 12
    growRoom: root.bodyWidth * 0.3
    readonly property real innerRadius: Math.max(Appearance.rounding.small, root.cardRadius - root.cardPadding)
    readonly property real bodyWidth: 480
    readonly property real gap: 10

    property bool framing: false
    onClosed: root.framing = false
    onToplevelChanged: if (!root.toplevel) root.framing = false

    // One still of every window: taken once the card has landed, so opening it
    // never competes with them.
    property bool _stills: false
    onRestingChanged: if (root.resting) root._stills = true
    onActiveChanged: {
        if (!root.active)
            root._stills = false;
        else if (root.toplevel)
            root._stageAspect = root.knownAspect;
    }

    readonly property var rows: {
        const running = [];
        const closed = [];
        for (const app of (TaskbarApps.apps ?? [])) {
            const id = String(app?.appId ?? "");
            if (id === "")
                continue;
            const windows = Array.from(app.toplevels ?? []);
            for (const toplevel of windows)
                running.push({ "key": toplevel, "appId": toplevel?.appId || id, "toplevel": toplevel });
            if (windows.length === 0)
                closed.push({ "key": "app:" + id, "appId": id, "toplevel": null });
        }
        return running.concat(closed);
    }
    function appNameOf(appId): string {
        return TaskbarApps.getCachedDesktopEntry(appId)?.name || appId;
    }
    function isWatched(row): bool {
        if (row.toplevel)
            return row.toplevel === root.toplevel;
        return root.hasApp && !root.toplevel
            && TaskbarApps.normalizeAppId(row.appId) === DockLivePreviewService.normalizedPreferredAppId;
    }
    function watch(row): void {
        root.framing = false;
        if (row.toplevel)
            DockLivePreviewService.selectWindow(row.toplevel);
        else
            DockLivePreviewService.selectApp(row.appId);
    }
    function goToWindow(): void {
        DockLivePreviewService.activate(root.toplevel);
        root.close();
    }

    component Action: RippleButton {
        id: action
        property string symbol: ""
        property bool strong: false
        property string hint: ""
        implicitWidth: 40
        implicitHeight: 40
        buttonRadius: Appearance.rounding.full
        colBackground: action.strong ? Appearance.colors.colPrimary : Appearance.colors.colSurfaceContainerHigh
        colBackgroundHover: action.strong ? Appearance.colors.colPrimaryHover : Appearance.colors.colSurfaceContainerHighest
        colRipple: action.strong ? Appearance.colors.colPrimaryActive : Appearance.colors.colSurfaceContainerHighest
        contentItem: MaterialSymbol {
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            text: action.symbol
            iconSize: 20
            color: action.strong ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurface
        }
        StyledToolTip {
            text: action.hint
        }
    }

    contentComponent: Item {
        id: body
        implicitWidth: root.bodyWidth
        implicitHeight: strip.y + strip.height

        // ── The window ───────────────────────────────────────────────────────
        ClippingRectangle {
            id: stage
            objectName: "stage"
            width: parent.width
            // As tall as the window asks for, within what the card can hold.
            height: Math.round(width * Math.max(0.42, Math.min(0.68, 1 / root._stageAspect)))
            radius: root.innerRadius
            color: Appearance.m3colors.m3surfaceContainerLowest

            DockWindowView {
                id: bigView
                anchors.fill: parent
                fit: true
                toplevel: root.active && root.captureAllowed ? root.toplevel : null
                paintCursor: Config.options?.dock?.livePreviewPaintCursor ?? false
                opacity: hasContent ? 1 : 0
                Behavior on opacity {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
                onAspectChanged: if (hasContent) root._stageAspect = aspect
                onHasContentChanged: if (hasContent) root._stageAspect = aspect
            }

            ColumnLayout {
                anchors.centerIn: parent
                width: parent.width - 48
                spacing: 10
                opacity: 1 - bigView.opacity
                visible: opacity > 0
                DockIcon {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 64
                    Layout.preferredHeight: 64
                    visible: root.hasApp
                    appId: root.appId
                    desktopEntry: DockLivePreviewService.desktopEntry
                    isRunning: true
                }
                MaterialSymbol {
                    Layout.alignment: Qt.AlignHCenter
                    visible: !root.hasApp
                    text: "live_tv"
                    iconSize: 48
                    color: Appearance.colors.colSubtext
                }
                StyledText {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    visible: !root.toplevel
                    text: root.hasApp ? Translation.tr("Shows up here as soon as it opens") : Translation.tr("Pick a window below to keep an eye on it")
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colSubtext
                }
            }

            MouseArea {
                anchors.fill: parent
                enabled: root.toplevel !== null && !root.framing
                cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: root.goToWindow()
            }

            // ── Framing ──────────────────────────────────────────────────────
            Item {
                id: framer
                x: bigView.picture.x
                y: bigView.picture.y
                width: bigView.picture.width
                height: bigView.picture.height
                visible: opacity > 0
                opacity: root.framing ? 1 : 0
                Behavior on opacity {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }

                readonly property var saved: DockLivePreviewService.frame
                property real focusX: saved.x
                property real focusY: saved.y
                property real zoom: saved.zoom
                onSavedChanged: framer.read()
                function read(): void {
                    framer.focusX = framer.saved.x;
                    framer.focusY = framer.saved.y;
                    framer.zoom = framer.saved.zoom;
                }
                // The largest rect of the strip's shape inside the window, over the zoom.
                readonly property rect frame: {
                    const aspect = root.slotAspect > 0 ? root.slotAspect : 1;
                    const w = Math.min(framer.width, framer.height * aspect) / framer.zoom;
                    const h = w / aspect;
                    return Qt.rect(Math.max(0, Math.min(framer.width - w, framer.focusX * framer.width - w / 2)),
                        Math.max(0, Math.min(framer.height - h, framer.focusY * framer.height - h / 2)), w, h);
                }
                function aim(x: real, y: real): void {
                    const w = framer.frame.width / 2;
                    const h = framer.frame.height / 2;
                    framer.focusX = Math.max(w, Math.min(framer.width - w, x)) / Math.max(1, framer.width);
                    framer.focusY = Math.max(h, Math.min(framer.height - h, y)) / Math.max(1, framer.height);
                }
                function zoomTo(value: real): void {
                    const centre = Qt.point(framer.frame.x + framer.frame.width / 2, framer.frame.y + framer.frame.height / 2);
                    framer.zoom = Math.max(1, Math.min(DockLivePreviewService.maxZoom, value));
                    framer.aim(centre.x, centre.y);
                }
                function save(): void {
                    saveTimer.stop();
                    DockLivePreviewService.setFrame(framer.focusX, framer.focusY, framer.zoom);
                }
                // A wheel turn is many events and one choice.
                Timer {
                    id: saveTimer
                    interval: 250
                    onTriggered: framer.save()
                }

                readonly property color scrim: ColorUtils.applyAlpha(Appearance.m3colors.m3scrim, 0.62)
                // Borders of one rect: four pieces would leave hairlines between them.
                Rectangle {
                    readonly property real reach: stage.width
                    x: framer.frame.x - reach
                    y: framer.frame.y - reach
                    width: framer.frame.width + reach * 2
                    height: framer.frame.height + reach * 2
                    color: "transparent"
                    border.width: reach
                    border.color: framer.scrim
                }
                Rectangle {
                    x: framer.frame.x - 2
                    y: framer.frame.y - 2
                    width: framer.frame.width + 4
                    height: framer.frame.height + 4
                    radius: 4
                    color: "transparent"
                    border.width: 2
                    border.color: Appearance.colors.colPrimary
                }

                MouseArea {
                    anchors.fill: parent
                    enabled: root.framing
                    cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                    property point grip: Qt.point(0, 0)
                    onPressed: event => {
                        const f = framer.frame;
                        const inside = event.x >= f.x && event.x <= f.x + f.width && event.y >= f.y && event.y <= f.y + f.height;
                        grip = inside ? Qt.point(event.x - f.x - f.width / 2, event.y - f.y - f.height / 2) : Qt.point(0, 0);
                        framer.aim(event.x - grip.x, event.y - grip.y);
                    }
                    onPositionChanged: event => framer.aim(event.x - grip.x, event.y - grip.y)
                    onReleased: framer.save()
                    onWheel: event => {
                        framer.zoomTo(framer.zoom * Math.pow(1.0015, event.angleDelta.y));
                        saveTimer.restart();
                    }
                }
            }
        }

        // The strip on the dock lands on the part of the window it shows.
        Binding {
            target: root
            property: "faceSlot"
            value: Qt.rect(root.cardPadding + framer.x + framer.frame.x, root.cardPadding + framer.y + framer.frame.y,
                framer.frame.width, framer.frame.height)
            when: root.slotAspect > 0
        }

        // ── What it is, and what to do with it ───────────────────────────────
        Item {
            id: bar
            y: stage.height + root.gap
            width: parent.width
            height: 44

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 4
                spacing: 8
                opacity: root.framing ? 0 : 1
                visible: opacity > 0
                enabled: !root.framing
                Behavior on opacity {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }

                DockIcon {
                    Layout.preferredWidth: 36
                    Layout.preferredHeight: 36
                    visible: root.hasApp
                    appId: root.appId
                    desktopEntry: DockLivePreviewService.desktopEntry
                    isRunning: true
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    spacing: 0
                    StyledText {
                        Layout.fillWidth: true
                        text: root.hasApp ? DockLivePreviewService.appName : Translation.tr("Live Preview")
                        font.pixelSize: Appearance.font.pixelSize.normal
                        color: Appearance.colors.colOnSurface
                        elide: Text.ElideRight
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: root.toplevel ? (root.toplevel.title ?? "") : root.hasApp ? Translation.tr("Not running") : Translation.tr("Nothing chosen yet")
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: Appearance.colors.colSubtext
                        elide: Text.ElideRight
                    }
                }
                Action {
                    visible: root.hasApp
                    symbol: "visibility_off"
                    hint: Translation.tr("Stop watching")
                    onClicked: DockLivePreviewService.clearSelection()
                }
                Action {
                    visible: DockLivePreviewService.candidateToplevels.length > 1
                    symbol: DockLivePreviewService.followActiveWindow ? "sync" : "sync_disabled"
                    hint: DockLivePreviewService.followActiveWindow
                        ? Translation.tr("Following this app's active window")
                        : Translation.tr("Follow this app's active window")
                    onClicked: {
                        if (DockLivePreviewService.followActiveWindow)
                            DockLivePreviewService.selectWindow(root.toplevel);
                        else
                            DockLivePreviewService.followActive();
                    }
                }
                Action {
                    visible: root.toplevel !== null && root.slotAspect > 0
                    symbol: "crop_free"
                    hint: Translation.tr("Choose the part shown on the dock")
                    onClicked: root.framing = true
                }
                Action {
                    visible: root.hasApp
                    strong: true
                    symbol: root.toplevel ? "arrow_outward" : "play_arrow"
                    hint: root.toplevel ? Translation.tr("Go to window") : Translation.tr("Open")
                    onClicked: {
                        if (root.toplevel)
                            root.goToWindow();
                        else
                            DockLivePreviewService.launchPreferredApp();
                    }
                }
            }

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 4
                spacing: 8
                opacity: root.framing ? 1 : 0
                visible: opacity > 0
                enabled: root.framing
                Behavior on opacity {
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }

                MaterialSymbol {
                    text: "zoom_in"
                    iconSize: 20
                    color: Appearance.colors.colOnSurface
                }
                StyledSlider {
                    id: zoomSlider
                    Layout.fillWidth: true
                    from: 1
                    to: DockLivePreviewService.maxZoom
                    value: framer.zoom
                    tooltipContent: `${value.toFixed(1)}×`
                    onMoved: {
                        framer.zoomTo(value);
                        saveTimer.restart();
                    }
                }
                Action {
                    symbol: "remove"
                    hint: Translation.tr("Narrower on the dock")
                    enabled: (Config.options.dock.livePreviewSlots ?? 2) > 2
                    onClicked: Config.options.dock.livePreviewSlots = Math.max(2, (Config.options.dock.livePreviewSlots ?? 2) - 1)
                }
                StyledText {
                    text: Translation.tr("%1 slots").arg(Config.options.dock.livePreviewSlots ?? 2)
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnSurface
                }
                Action {
                    symbol: "add"
                    hint: Translation.tr("Wider on the dock")
                    enabled: (Config.options.dock.livePreviewSlots ?? 2) < 6
                    onClicked: Config.options.dock.livePreviewSlots = Math.min(6, (Config.options.dock.livePreviewSlots ?? 2) + 1)
                }
                Action {
                    symbol: "restart_alt"
                    hint: Translation.tr("Reset")
                    onClicked: DockLivePreviewService.setFrame(0.5, 0.5, 1)
                }
                Action {
                    strong: true
                    symbol: "check"
                    hint: Translation.tr("Done")
                    onClicked: {
                        framer.save();
                        root.framing = false;
                    }
                }
            }
        }

        // ── Everything that can be watched ───────────────────────────────────
        ListView {
            id: strip
            y: bar.y + bar.height + root.gap
            width: parent.width
            height: root.rows.length > 0 ? 108 : 0
            orientation: ListView.Horizontal
            clip: true
            spacing: 6
            boundsBehavior: Flickable.StopAtBounds
            model: ScriptModel {
                values: root.rows
                objectProp: "key"
            }
            Component.onCompleted: positionViewAtIndex(Math.max(0, root.rows.findIndex(row => root.isWatched(row))), ListView.Contain)

            // A plain wheel walks it sideways.
            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                orientation: Qt.Vertical
                onWheel: event => {
                    const end = Math.max(0, strip.contentWidth - strip.width);
                    glide.to = Math.max(0, Math.min(end, (glide.running ? glide.to : strip.contentX) - event.angleDelta.y));
                    glide.restart();
                }
            }
            NumberAnimation {
                id: glide
                target: strip
                property: "contentX"
                duration: Appearance.animation.elementMoveFast.duration
                easing.type: Appearance.animation.elementMoveFast.type
                easing.bezierCurve: Appearance.animation.elementMoveFast.bezierCurve
            }

            delegate: RippleButton {
                id: choice
                required property var modelData
                readonly property bool watched: root.isWatched(choice.modelData)
                readonly property var window: choice.modelData.toplevel
                width: 124
                height: strip.height
                // The picture keeps its own even margin.
                padding: 0
                horizontalPadding: 0
                verticalPadding: 0
                buttonRadius: Appearance.rounding.normal
                toggled: choice.watched
                colBackground: Appearance.colors.colSurfaceContainerHigh
                colBackgroundHover: Appearance.colors.colSurfaceContainerHighest
                colRipple: Appearance.colors.colSurfaceContainerHighest
                colBackgroundToggled: Appearance.colors.colSecondaryContainer
                colBackgroundToggledHover: Appearance.colors.colSecondaryContainerHover
                colRippleToggled: Appearance.colors.colSecondaryContainerActive
                onClicked: root.watch(choice.modelData)
                onHoveredChanged: if (choice.hovered) still.refresh()

                contentItem: Item {
                    ClippingRectangle {
                        id: thumb
                        x: 6
                        y: 6
                        width: choice.width - 12
                        height: 64
                        radius: Math.max(Appearance.rounding.verysmall, Appearance.rounding.normal - 6)
                        color: Appearance.m3colors.m3surfaceContainerLowest
                        DockWindowView {
                            id: still
                            anchors.fill: parent
                            live: false
                            toplevel: root._stills && root.captureAllowed ? choice.window : null
                            opacity: hasContent ? 1 : 0
                            Behavior on opacity {
                                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                            }
                        }
                        // In the middle until there is a picture, then a badge on it.
                        DockIcon {
                            readonly property real out: still.opacity
                            width: 34 - 12 * out
                            height: width
                            x: (parent.width - width) / 2 + ((parent.width - width) / 2 - 4) * out
                            y: (parent.height - height) / 2 + ((parent.height - height) / 2 - 4) * out
                            appId: choice.modelData.appId
                            desktopEntry: TaskbarApps.getCachedDesktopEntry(choice.modelData.appId)
                            isRunning: choice.window !== null
                        }
                    }
                    StyledText {
                        anchors.left: thumb.left
                        anchors.right: thumb.right
                        anchors.leftMargin: 4
                        anchors.rightMargin: 4
                        y: 74
                        text: choice.window ? (choice.window.title || root.appNameOf(choice.modelData.appId)) : root.appNameOf(choice.modelData.appId)
                        font.pixelSize: Appearance.font.pixelSize.smaller
                        color: choice.watched ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colOnSurface
                        elide: Text.ElideRight
                    }
                    StyledText {
                        anchors.left: thumb.left
                        anchors.right: thumb.right
                        anchors.leftMargin: 4
                        anchors.rightMargin: 4
                        y: 89
                        text: choice.window ? root.appNameOf(choice.modelData.appId) : Translation.tr("Not running")
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: choice.watched ? Appearance.colors.colOnSecondaryContainer : Appearance.colors.colSubtext
                        elide: Text.ElideRight
                    }
                }
            }
        }
    }
}
