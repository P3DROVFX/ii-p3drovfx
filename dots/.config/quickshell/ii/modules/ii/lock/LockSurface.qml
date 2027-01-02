import QtQuick
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import qs
import qs.services
import qs.modules.common
import qs.modules.common.widgets
import qs.modules.ii.modes
import qs.modules.common.functions
import qs.modules.common.panels.lock
import Quickshell
import qs.modules.ii.editMode
import qs.modules.ii.oledSaver
import "../../common/functions/lock_islands.js" as LockIslands
import "../../common/functions/aod.js" as Aod

MouseArea {
    id: root
    LayoutMirroring.enabled: Config.interfaceRtl
    LayoutMirroring.childrenInherit: true
    // The real LockContext on the lock, LockPreviewContext on Edit Mode's
    // Lockscreen tab. Typed loosely for exactly that reason.
    objectName: "lockSurface"
    required property QtObject context
    // False for the preview: nothing here takes a click or a key, and the
    // password field never takes focus away from the desktop being edited.
    property bool interactive: true
    // The corners of the card a preview is drawn on, in this surface's own pixels.
    property real cardRadius: 0
    property bool active: false
    // Example notifications for a preview (see LockNotifications.sampleList); null = the real ones.
    property var sampleNotifications: null
    property bool showInputField: active || context.currentText.length > 0
    readonly property bool requirePasswordToPower: Config.options.lock.security.requirePasswordToPower

    // A lock style of its own stands in for the islands (`lock.layout`), but only once it
    // exists: until then, and if it cannot load, the classic controls are the lock. Every
    // layout keeps the same TextInput, fingerprint state, context menu and notification
    // lock time.
    readonly property var styleFiles: ({
        "neural": "NeuralLockCard.qml",
        "clock": "LockClockStyle.qml",
        "cutout": "LockCutoutStyle.qml"
    })
    readonly property bool hosted: styleLoader.item !== null
    // The style draws the password itself. The field stays mounted, focused and transparent.
    readonly property bool drawsField: styleLoader.item?.drawsField ?? false
    readonly property alias notifications: lockNotificationsLoader.item
    readonly property string submitIcon: confirmGlyph.text
    onHostedChanged: {
        layoutDialog.close();
        lockContextMenu.close();
        Qt.callLater(root.forceFieldFocus);
    }

    // ── Always On Display ───────────────────────────────────────────────────
    // Set by LockScreen from the session lock surface this is drawn on.
    property string screenName: ""
    // The islands slide off-screen, BackgroundRoot turns the wallpaper black and the
    // widgets window drains the widgets of colour; all three read the same list.
    readonly property bool aodActive: root.interactive && GlobalStates.screenLocked
        && (Config.options.oledSaver.enable ?? true)
        && root.screenName !== "" && GlobalStates.oledSaverMonitors.includes(root.screenName)
    property real aodProgress: root.aodActive ? 1 : 0
    // A lock that starts over an AOD (the desktop's one, handed off) must open with the
    // islands already away: the screen name arrives after load, so the first value lands
    // without motion.
    property bool aodAnimated: false
    onScreenNameChanged: Qt.callLater(() => root.aodAnimated = true)
    Behavior on aodProgress {
        enabled: root.aodAnimated
        animation: Appearance.animation.elementMoveSlow.numberAnimation.createObject(this)
    }
    // Waking one screen wakes the whole lock: the lock's timer put them all to sleep.
    function wakeAod() {
        Aod.resetMotion();
        GlobalStates.oledSaverMonitors = [];
    }
    onAodActiveChanged: {
        Aod.resetMotion();
        if (root.aodActive) {
            layoutDialog.close();
            lockContextMenu.close();
        }
    }

    // ── Touch keyboard ──────────────────────────────────────────────────────
    // A layer-shell keyboard cannot appear over a session lock, so a family with no physical
    // keyboard has no way in unless the lock surface draws one itself. "auto" means the
    // touch-first families get it without having to know it exists.
    readonly property string touchKeyboardShowMode: Config.options.lock.touchKeyboard?.show ?? "auto"
    readonly property bool touchKeyboardAvailable: root.touchKeyboardShowMode === "always"
        || (root.touchKeyboardShowMode === "auto" && PanelFamily.touchFirst)
    property bool touchKeyboardOpen: true
    readonly property bool touchKeyboardShown: root.touchKeyboardAvailable && root.touchKeyboardOpen

    // ── Island order ─────────────────────────────────────────────────────────
    // The islands' children stay declared in their default order; the stored
    // lists reorder them by reparenting, which a RowLayout reads as a new
    // child order. Ids are lock_islands.js's vocabulary.
    readonly property var islandItems: ({
        "main": { "fingerprint": fingerprintLoader, "password": passwordBox, "confirm": confirmButton },
        "left": { "battery": batteryButton, "capsLock": capsLockPill, "alarm": nextAlarmButton,
            "weather": weatherButton, "keyboardLayout": layoutSwitcherButton, "keepAwake": keepAwakeButton,
            "mode": modeButton },
        "right": { "sleep": sleepButton, "power": powerButton, "reboot": rebootButton }
    })
    readonly property var islandToolbars: ({ "main": mainIsland, "left": leftIsland, "right": rightIsland })
    readonly property var mainOrder: root.hosted ? LockIslands.MAIN_DEFAULT : LockIslands.orderedItems(Config.options.lock.islands.main, LockIslands.MAIN_DEFAULT)
    readonly property var leftOrder: LockIslands.orderedItems(Config.options.lock.islands.left, LockIslands.LEFT_DEFAULT)
    readonly property var rightOrder: LockIslands.orderedItems(Config.options.lock.islands.right, LockIslands.RIGHT_DEFAULT)
    readonly property bool editingIslands: !root.interactive && GlobalStates.editLockPreview && !root.hosted

    // What the two side islands have been asked not to draw. Index-walked
    // rather than `indexOf`: a `list<string>` that has crossed the QML
    // boundary keeps its length and loses its Array brand, which is the same
    // trap lock_islands.js's own resolver walks around.
    readonly property var hiddenIslands: Config.options.lock.islands.hidden
    function islandHidden(id) {
        const list = root.hiddenIslands;
        const count = list && typeof list.length === "number" ? list.length : 0;
        for (let i = 0; i < count; i++)
            if (list[i] === id)
                return true;
        return false;
    }

    function islandOrder(island) {
        if (island === "main") return root.mainOrder;
        if (island === "left") return root.leftOrder;
        return root.rightOrder;
    }

    function applyIslandOrder(island) {
        const items = root.islandItems[island];
        const order = root.islandOrder(island);
        const wanted = order.map(id => items[id]).filter(Boolean);
        if (wanted.length === 0)
            return;
        const siblings = wanted[0].parent.children;
        const mapped = [];
        for (let i = 0; i < siblings.length; i++)
            if (wanted.indexOf(siblings[i]) !== -1)
                mapped.push(siblings[i]);
        if (mapped.every((it, i) => it === wanted[i]))
            return;
        for (const item of wanted) {
            const parent = item.parent;
            item.parent = null;
            item.parent = parent;
        }
    }

    onMainOrderChanged: root.applyIslandOrder("main")
    onLeftOrderChanged: root.applyIslandOrder("left")
    onRightOrderChanged: root.applyIslandOrder("right")

    // Force focus on entry
    function forceFieldFocus() {
        if (!root.interactive)
            return;
        passwordBox.forceActiveFocus();
    }
    Connections {
        target: context
        function onShouldReFocus() {
            forceFieldFocus();
        }
    }
    HoverHandler {
        enabled: root.interactive && !root.hosted && GlobalStates.screenLocked && !root.aodActive
        onPointChanged: {
            if (!enabled || !hovered)
                return;
            GlobalStates.lockHoverScreen = root.screenName;
            GlobalStates.lockHoverPosition = point.position;
        }
        onHoveredChanged: {
            if (!hovered && GlobalStates.lockHoverScreen === root.screenName)
                GlobalStates.lockHoverScreen = "";
        }
    }
    hoverEnabled: true
    enabled: root.interactive
    acceptedButtons: Qt.LeftButton
    onPressed: {
        forceFieldFocus();
        layoutDialog.close();
        lockContextMenu.close();
        styleLoader.item?.dismiss?.();
    }
    onPositionChanged: mouse => {
        forceFieldFocus();
    }

    // Preview surfaces are already animated by their host. The real islands
    // follow the desktop clock even when Wayland creates this surface late.
    readonly property real edgeProgress: root.interactive ? GlobalStates.lockEdgeProgress : 1
    LockEdgeMotion {
        id: topMotion
        session: GlobalStates
        lockSide: true
        screenName: root.screenName
        progress: root.edgeProgress
        bottom: false
        span: topToolbars.width
        thickness: topToolbars.height
        inset: topToolbars.y
    }
    LockEdgeMotion {
        id: bottomMotion
        session: GlobalStates
        lockSide: true
        screenName: root.screenName
        progress: root.edgeProgress
        bottom: true
        span: bottomToolbars.width
        thickness: bottomToolbars.height
        inset: root.height - bottomToolbars.y - bottomToolbars.height
    }

    // How far an item at the bottom edge travels to leave the screen, scaled by the AOD.
    function aodSlideDown(item) {
        return (root.height - item.y + 20) * root.aodProgress;
    }

    // Init
    Component.onCompleted: {
        root.applyIslandOrder("main");
        root.applyIslandOrder("left");
        root.applyIslandOrder("right");
        forceFieldFocus();
    }

    // Key presses
    property bool ctrlHeld: false
    Keys.onPressed: event => {
        if (!root.interactive)
            return;
        root.context.resetClearTimer();
        lockContextMenu.close();
        if (root.aodActive && Aod.keyWakes(event.key))
            root.wakeAod();
        if (event.key === Qt.Key_Control) {
            root.ctrlHeld = true;
        }
        if (event.key === Qt.Key_CapsLock) {
            GlobalStates.capsLockActive = !GlobalStates.capsLockActive;
        }
        if (event.key === Qt.Key_Escape) { // Esc to clear
            root.context.currentText = "";
            layoutDialog.close();
            styleLoader.item?.dismiss?.();
        } 
        forceFieldFocus();
    }
    Keys.onReleased: event => {
        if (!root.interactive)
            return;
        if (event.key === Qt.Key_Control) {
            root.ctrlHeld = false;
        }
        forceFieldFocus();
    }

    // RippleButton {
    //     anchors {
    //         top: parent.top
    //         left: parent.left
    //         leftMargin: 10
    //         topMargin: 10
    //     }
    //     implicitHeight: 40
    //     colBackground: Appearance.colors.colLayer2
    //     onClicked: {
    //         context.unlocked(LockContext.ActionEnum.Unlock);
    //         GlobalStates.screenLocked = false;
    //     }
    //     contentItem: StyledText {
    //         text: "[[ DEBUG BYPASS ]]"
    //     }
    // }

    readonly property real keyboardInset: root.touchKeyboardShown
        ? touchKeyboardLoader.height + touchKeyboardLoader.anchors.bottomMargin : 0

    Loader {
        id: styleLoader
        width: root.width
        height: Math.max(1, root.height - root.keyboardInset)
        // The numeral styles are drawn by shaders, which the software renderer leaves out.
        readonly property string file: Config.numeralLockLayout && GraphicsInfo.api === GraphicsInfo.Software
            ? "" : root.styleFiles[Config.options.lock.layout] ?? ""
        // Resolve the optional presentation separately. If it cannot load,
        // the classic controls and their original focus stay available.
        function show() {
            if (styleLoader.file === "")
                styleLoader.source = "";
            else
                styleLoader.setSource(Qt.resolvedUrl(styleLoader.file), { surface: root });
        }
        onFileChanged: styleLoader.show()
        Component.onCompleted: styleLoader.show()
    }

    // Notifications (read-only)
    Loader {
        id: lockNotificationsLoader
        parent: styleLoader.item?.notificationSlot ?? root
        readonly property bool notifsOnTop: Config.options.lock.notifications.position.startsWith("top")
        readonly property bool notifsOnLeft: Config.options.lock.notifications.position.endsWith("left")
        // Placed by x/y, not by switching anchors: on a change of corner the new anchor
        // lands before the old one lets go, the loader is held by both edges and stretches
        // the list over the whole screen.
        readonly property real margin: 20
        x: root.hosted ? 0 : notifsOnLeft ? margin : parent.width - width - margin
        y: root.hosted ? Math.max(0, (parent.height - height) / 2)
            : notifsOnTop ? margin : parent.height - height - margin
        active: Config.options.lock.notifications.enable
        scale: root.hosted ? 1 : 0.9 + 0.1 * root.edgeProgress
        opacity: root.hosted ? 1 : topMotion.smooth((root.edgeProgress - 0.25) / 0.75) * (1 - root.aodProgress)
        visible: opacity > 0
        sourceComponent: LockNotifications {
            sampleList: root.sampleNotifications
            drawn: !root.drawsField
            embeddedWidth: root.hosted ? Math.max(1, lockNotificationsLoader.parent.width - 6) : 0
        }
    }

    // Top Toolbars Row (Now Playing & Sports)
    Row {
        id: topToolbars
        visible: !root.hosted
        anchors {
            top: parent.top
            topMargin: 20
            horizontalCenter: parent.horizontalCenter
        }
        spacing: 12
        z: 5
        opacity: topMotion.alpha
        layer.enabled: !root.hosted && topMotion.filtering && GraphicsInfo.api !== GraphicsInfo.Software
        layer.smooth: true
        layer.mipmap: true
        layer.sourceRect: Qt.rect(-24, -24, width + 48, height + 48)
        layer.effect: LockEdgeBlur { motion: topMotion }
        transform: Translate {
            y: topMotion.shiftY - (topToolbars.height + topToolbars.anchors.topMargin + 20)
                * (root.aodProgress + topMotion.slide)
        }

        // Now Playing island
        Toolbar {
            id: nowPlayingIsland
            
            readonly property bool showNowPlaying: !root.hosted && (Config.options.lock.nowPlaying ?? true) && MprisController.activePlayer !== null
            
            opacity: showNowPlaying ? 1 : 0
            scale: showNowPlaying ? 1 : 0.8
            visible: opacity > 0.01

            Behavior on opacity {
                NumberAnimation {
                    duration: 250
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on scale {
                NumberAnimation {
                    duration: 250
                    easing.type: Easing.OutBack
                }
            }

            transform: Translate {
                y: nowPlayingIsland.showNowPlaying ? 0 : -40
                Behavior on y {
                    NumberAnimation {
                        duration: Appearance.animation.elementMove.duration
                        easing.type: Appearance.animation.elementMove.type
                        easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
                    }
                }
            }

            padding: 5
            spacing: 8

            Item {
                implicitWidth: 36
                implicitHeight: 36
                Layout.alignment: Qt.AlignVCenter
                
                Image {
                    id: albumArt
                    anchors.fill: parent
                    source: !root.hosted && MprisController.artUrl && MprisController.artUrl !== "" ? MprisController.artUrl : ""
                    fillMode: Image.PreserveAspectCrop
                    visible: source !== "" && status === Image.Ready
                    
                    layer.enabled: true
                    layer.effect: OpacityMask {
                        maskSource: Rectangle {
                            width: albumArt.width
                            height: albumArt.height
                            radius: width / 2
                        }
                    }
                }

                Rectangle {
                    id: placeholderCircle
                    anchors.fill: parent
                    color: Appearance.colors.colPrimary
                    radius: width / 2
                    visible: !albumArt.visible
                    
                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "music_note"
                        color: Appearance.colors.colOnPrimary
                        iconSize: 18
                    }
                }
            }

            Item {
                id: textWrapper
                Layout.alignment: Qt.AlignVCenter
                Layout.rightMargin: 10
                implicitWidth: Math.min(220, textColumn.implicitWidth)
                implicitHeight: textColumn.implicitHeight
                clip: true

                Behavior on implicitWidth {
                    NumberAnimation {
                        duration: 300
                        easing.type: Easing.OutCubic
                    }
                }

                ColumnLayout {
                    id: textColumn
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    
                    StyledText {
                        Layout.fillWidth: true
                        text: MprisController.activeTrack ? MprisController.activeTrack.title : Translation.tr("Unknown Title")
                        font.weight: Font.Bold
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colOnSurface
                        elide: Text.ElideRight
                    }
                    
                    StyledText {
                        Layout.fillWidth: true
                        text: MprisController.activeTrack ? MprisController.activeTrack.artist : Translation.tr("Unknown Artist")
                        font.weight: Font.Light
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: Appearance.colors.colOnSurface
                        opacity: 0.7
                        elide: Text.ElideRight
                    }
                }
            }
        }

        /**
         * The padlock.
         *
         * A toolbar like the two beside it - same component, same height, same pill -
         * holding one icon, so the lock has the shell's own furniture across its top
         * rather than a second design. It is the middle child of the row, so with
         * nothing playing it sits in the centre on its own and the others open out to
         * either side of it.
         */
        Toolbar {
            id: lockPill

            Item {
                // Square, so the pill is a circle at the toolbar's own height.
                implicitWidth: Math.max(0, Appearance.sizes.toolbarHeight - lockPill.padding * 2)
                implicitHeight: implicitWidth

                MaterialSymbol {
                    anchors.centerIn: parent
                    text: "lock"
                    fill: 1
                    iconSize: Appearance.font.pixelSize.larger
                    color: Appearance.colors.colOnSurface
                }
            }
        }

        // Sports island
        MouseArea {
            id: sportsIsland
            readonly property bool showSports: !root.hosted && (Config.options.lock.sports ?? true) && SportsService.currentGame !== null && SportsService.allGames.length > 0
            property var displayGame: SportsService.currentGame

            implicitWidth: sportsToolbar.implicitWidth
            implicitHeight: sportsToolbar.implicitHeight

            opacity: showSports ? 1 : 0
            scale: (pressed ? 0.95 : 1.0) * (showSports ? 1 : 0.8)
            visible: opacity > 0.01

            Behavior on opacity {
                NumberAnimation {
                    duration: 250
                    easing.type: Easing.OutCubic
                }
            }
            Behavior on scale {
                NumberAnimation {
                    duration: 250
                    easing.type: Easing.OutBack
                }
            }

            transform: Translate {
                y: sportsIsland.showSports ? 0 : -40
                Behavior on y {
                    NumberAnimation {
                        duration: Appearance.animation.elementMove.duration
                        easing.type: Appearance.animation.elementMove.type
                        easing.bezierCurve: Appearance.animationCurves.expressiveFastSpatial
                    }
                }
            }

            cursorShape: Qt.PointingHandCursor
            hoverEnabled: true
            onClicked: {
                if (!root.interactive)
                    return;
                SportsService.nextGame();
            }

            StyledToolTipContent {
                text: sportsIsland.displayGame ? `${sportsIsland.displayGame.league || "Sports"} • ${sportsIsland.displayGame.name || ""}` : Translation.tr("Sports")
                shown: sportsIsland.containsMouse
                anchors.top: parent.bottom
                anchors.topMargin: 8
                anchors.horizontalCenter: parent.horizontalCenter
                z: 100
            }

            Connections {
                target: SportsService
                function onCurrentGameChanged() {
                    if (sportsIsland.showSports && sportsIsland.displayGame !== SportsService.currentGame) {
                        if (sportsIsland.displayGame && SportsService.currentGame && sportsIsland.displayGame.id === SportsService.currentGame.id) {
                            sportsIsland.displayGame = SportsService.currentGame;
                        } else {
                            sportsSwitchAnim.restart();
                        }
                    }
                }
            }

            SequentialAnimation {
                id: sportsSwitchAnim
                NumberAnimation { target: sportsIsland; property: "opacity"; to: 0.3; duration: 100; easing.type: Easing.InSine }
                ScriptAction {
                    script: {
                        if (SportsService.currentGame) {
                            sportsIsland.displayGame = SportsService.currentGame;
                        }
                    }
                }
                NumberAnimation { target: sportsIsland; property: "opacity"; to: 1; duration: 150; easing.type: Easing.OutSine }
            }

            Toolbar {
                id: sportsToolbar
                anchors.fill: parent
                padding: 6
                spacing: 8

                // Home Team Shield (inside Circle)
                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 40
                    implicitHeight: 40
                    radius: width / 2
                    color: Appearance.colors.colSurfaceContainerHigh

                    StyledImage {
                        id: homeLogoImg
                        anchors.centerIn: parent
                        width: 26
                        height: 26
                        source: (sportsIsland.displayGame && sportsIsland.displayGame.home && sportsIsland.displayGame.home.logo) ? sportsIsland.displayGame.home.logo : ""
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        mipmap: true
                        cache: true
                        visible: source !== ""
                    }

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "sports_soccer"
                        color: Appearance.colors.colOnSurfaceVariant
                        iconSize: 20
                        visible: !homeLogoImg.visible
                    }
                }

                // Home Team Score (outer side)
                AnimatedStyledText {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.leftMargin: 2
                    Layout.rightMargin: 2
                    text: (sportsIsland.displayGame && sportsIsland.displayGame.state !== "pre" && sportsIsland.displayGame.home) ? (sportsIsland.displayGame.home.score || "0") : ""
                    visible: text !== ""
                    font.weight: Font.Bold
                    font.pixelSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnSurface
                    animateChange: true
                }

                // Center Timer / Status Pill
                Rectangle {
                    id: timerPill
                    Layout.alignment: Qt.AlignVCenter
                    implicitHeight: 28
                    implicitWidth: Math.max(timerText.implicitWidth + 16, 32)
                    radius: height / 2
                    color: {
                        if (!sportsIsland.displayGame) return Appearance.colors.colSurfaceContainerHighest;
                        if (sportsIsland.displayGame.state === "in") return Appearance.colors.colPrimary;
                        return Appearance.colors.colSurfaceContainerHighest;
                    }

                    Behavior on color {
                        ColorAnimation { duration: 200 }
                    }

                    AnimatedStyledText {
                        id: timerText
                        anchors.centerIn: parent
                        text: {
                            if (!sportsIsland.displayGame) return "";
                            if (sportsIsland.displayGame.state === "in") {
                                return SportsService.compactMatchStatus(sportsIsland.displayGame.status, "in");
                            }
                            return sportsIsland.displayGame.status || "";
                        }
                        font.weight: Font.Bold
                        font.pixelSize: Appearance.font.pixelSize.smallest
                        color: {
                            if (!sportsIsland.displayGame) return Appearance.colors.colOnSurfaceVariant;
                            if (sportsIsland.displayGame.state === "in") return Appearance.colors.colOnPrimary;
                            return Appearance.colors.colOnSurfaceVariant;
                        }
                        animateChange: true
                    }
                }

                // Away Team Score (outer side)
                AnimatedStyledText {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.leftMargin: 2
                    Layout.rightMargin: 2
                    text: (sportsIsland.displayGame && sportsIsland.displayGame.state !== "pre" && sportsIsland.displayGame.away) ? (sportsIsland.displayGame.away.score || "0") : ""
                    visible: text !== ""
                    font.weight: Font.Bold
                    font.pixelSize: Appearance.font.pixelSize.normal
                    color: Appearance.colors.colOnSurface
                    animateChange: true
                }

                // Away Team Shield (inside Circle)
                Rectangle {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 40
                    implicitHeight: 40
                    radius: width / 2
                    color: Appearance.colors.colSurfaceContainerHigh

                    StyledImage {
                        id: awayLogoImg
                        anchors.centerIn: parent
                        width: 26
                        height: 26
                        source: (sportsIsland.displayGame && sportsIsland.displayGame.away && sportsIsland.displayGame.away.logo) ? sportsIsland.displayGame.away.logo : ""
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                        mipmap: true
                        cache: true
                        visible: source !== ""
                    }

                    MaterialSymbol {
                        anchors.centerIn: parent
                        text: "sports_soccer"
                        color: Appearance.colors.colOnSurfaceVariant
                        iconSize: 20
                        visible: !awayLogoImg.visible
                    }
                }
            }
        }
    }



    // The keyboard the lock surface draws for itself. It sits at the bottom and the three
    // islands ride up above it when a field is focused.
    Loader {
        id: touchKeyboardLoader
        active: root.touchKeyboardAvailable
        visible: root.touchKeyboardShown || opacity > 0.01
        anchors {
            left: parent.left
            right: parent.right
            bottom: parent.bottom
            bottomMargin: 12
        }
        // Explicit, not implicit: a Loader anchored on three sides has a width but no height,
        // and the toolbar margin reads this back to know how far to lift.
        height: touchKeyboardLoader.item?.implicitHeight ?? 0
        opacity: root.touchKeyboardShown ? 1 : 0
        Behavior on opacity {
            animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
        }
        transform: Translate {
            y: root.aodSlideDown(touchKeyboardLoader) + (touchKeyboardLoader.height + 24) * bottomMotion.smooth((1 - root.edgeProgress) / 0.76)
        }

        sourceComponent: LockTouchKeyboard {
            objectName: "lockKeyboard"
            context: root.context
            availableHeight: root.hosted ? Math.max(0, root.height - 210) : Infinity
            shown: root.touchKeyboardShown
            mode: Config.options.lock.touchKeyboard?.mode ?? "text"
            onSubmitRequested: if (root.interactive && !root.context.unlockInProgress) root.context.tryUnlock()
            onCollapseRequested: root.touchKeyboardOpen = false
        }
    }

    // One tight layer for all three pills. Keep the field centred at rest,
    // even when one of the side toolbars has no visible buttons.
    Item {
        id: bottomToolbars
        visible: !root.hosted
        readonly property int gap: 10
        readonly property real leftSpace: leftIsland.visible ? leftIsland.width + gap : 0
        readonly property real rightSpace: rightIsland.visible ? rightIsland.width + gap : 0
        width: leftSpace + mainIsland.width + rightSpace
        height: mainIsland.height
        x: Math.round((root.width - mainIsland.width) / 2) - leftSpace
        anchors {
            bottom: parent.bottom
            // Cleared by the keyboard when it is up, so the field being typed into is never
            // the thing the keyboard covers.
            bottomMargin: root.keyboardInset + 20
        }
        Behavior on anchors.bottomMargin {
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }

        opacity: bottomMotion.alpha
        layer.enabled: bottomMotion.filtering && GraphicsInfo.api !== GraphicsInfo.Software
        layer.smooth: true
        layer.mipmap: true
        layer.sourceRect: Qt.rect(-24, -24, width + 48, height + 48)
        layer.effect: LockEdgeBlur { motion: bottomMotion }
        transform: Translate {
            x: (bottomToolbars.leftSpace - bottomToolbars.rightSpace) / 2 * bottomMotion.fold
            y: root.aodSlideDown(bottomToolbars) + bottomMotion.shiftY
                + (root.height - bottomToolbars.y + 20) * bottomMotion.slide
        }
    }

    Toolbar {
        id: mainIsland
        parent: styleLoader.item?.fieldSlot ?? bottomToolbars
        x: root.hosted ? 0 : bottomToolbars.leftSpace
        width: root.hosted ? parent.width : implicitWidth
        height: root.hosted ? parent.height : implicitHeight
        opacity: root.drawsField ? 0 : 1
        enableShadow: !root.hosted
        colBackground: root.hosted ? "transparent" : Appearance.m3colors.m3surfaceContainer

        // Fingerprint
        Loader {
            id: fingerprintLoader
            objectName: "lockFingerprint"
            Layout.rightMargin: 2
            Layout.fillHeight: true
            Layout.preferredWidth: height
            active: root.context.fingerprintIndicatorVisible && !root.drawsField
            visible: active

            sourceComponent: Rectangle {
                id: fingerprintStatus
                radius: Appearance.rounding.full
                color: root.hosted ? "transparent" : Appearance.colors.colSurfaceContainerHigh

                readonly property int triesLeft: root.context.fingerprintTriesLeft
                readonly property bool exhausted: triesLeft === 0
                // The reader is gone or has stopped answering. Say so rather
                // than leaving a live-looking icon over a dead sensor.
                readonly property bool unavailable: root.context.fingerprintUnavailable
                readonly property color colContent: unavailable ? Appearance.colors.colOutline : (failureFlash || exhausted) ? Appearance.colors.colError : Appearance.colors.colOnSurfaceVariant
                property bool failureFlash: false

                Connections {
                    target: root.context
                    function onFingerprintFailed() {
                        fingerprintStatus.failureFlash = true;
                        failureFlashTimer.restart();
                        if (!Appearance.reducedMotion) fingerprintShakeAnim.restart();
                    }
                }
                Timer {
                    id: failureFlashTimer
                    interval: 800
                    onTriggered: fingerprintStatus.failureFlash = false
                }

                // Shake via transform so the toolbar layout isn't disturbed
                transform: Translate { id: fingerprintShakeOffset }
                SequentialAnimation {
                    id: fingerprintShakeAnim
                    NumberAnimation { target: fingerprintShakeOffset; property: "x"; to: -6; duration: 50 }
                    NumberAnimation { target: fingerprintShakeOffset; property: "x"; to: 6; duration: 50 }
                    NumberAnimation { target: fingerprintShakeOffset; property: "x"; to: -3; duration: 40 }
                    NumberAnimation { target: fingerprintShakeOffset; property: "x"; to: 3; duration: 40 }
                    NumberAnimation { target: fingerprintShakeOffset; property: "x"; to: 0; duration: 30 }
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    spacing: 1

                    MaterialSymbol {
                        Layout.alignment: Qt.AlignHCenter
                        fill: 1
                        text: fingerprintStatus.unavailable ? "fingerprint_off" : "fingerprint"
                        iconSize: Appearance.font.pixelSize.hugeass
                        color: fingerprintStatus.colContent
                        opacity: (fingerprintStatus.exhausted || fingerprintStatus.unavailable) ? 0.5 : 1
                        Behavior on color {
                            ColorAnimation { duration: 200 }
                        }
                        Behavior on opacity {
                            NumberAnimation { duration: 200 }
                        }
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignHCenter
                        spacing: 3
                        // Remaining attempts mean nothing against a reader that
                        // is not answering.
                        visible: !fingerprintStatus.unavailable
                        Repeater {
                            model: root.context.fingerprintMaxTries
                            Rectangle {
                                readonly property bool filled: index < fingerprintStatus.triesLeft
                                implicitWidth: 4
                                implicitHeight: 4
                                radius: Appearance.rounding.full
                                color: filled ? fingerprintStatus.colContent : "transparent"
                                border.width: filled ? 0 : 1
                                border.color: fingerprintStatus.exhausted ? Appearance.colors.colError : Appearance.colors.colOutline
                                Behavior on color {
                                    ColorAnimation { duration: 200 }
                                }
                            }
                        }
                    }
                }
            }
        }

        ToolbarTextField {
            id: passwordBox
            objectName: "lockPassword"
            Layout.fillWidth: root.hosted
            Layout.minimumWidth: 0
            colBackground: root.hosted ? "transparent" : Appearance.colors.colLayer1
            placeholderTextColor: root.hosted && root.context.showFailure ? Appearance.colors.colError : Appearance.colors.colSubtext
            Layout.rightMargin: -Layout.leftMargin
            placeholderText: GlobalStates.screenUnlockFailed ? Translation.tr("Incorrect password") : Translation.tr("Enter password")

            // Style
            clip: true
            font.pixelSize: root.hosted ? Appearance.font.pixelSize.normal : Appearance.font.pixelSize.small
            selectedTextColor: materialShapeChars ? "transparent" : Appearance.colors.colOnSecondaryContainer
            selectionColor: materialShapeChars ? "transparent" : Appearance.colors.colSecondaryContainer

            // Password
            enabled: !root.context.unlockInProgress
            readOnly: !root.interactive
            echoMode: TextInput.Password
            inputMethodHints: Qt.ImhSensitiveData
            // Unseen, a blinking cursor would redraw the whole screen twice a second.
            readonly property bool cursorless: root.drawsField
            onCursorlessChanged: passwordBox.cursorVisible = passwordBox.activeFocus && !passwordBox.cursorless
            onCursorVisibleChanged: if (passwordBox.cursorVisible && passwordBox.cursorless) passwordBox.cursorVisible = false

            // Synchronizing (across monitors) and unlocking
            onTextChanged: root.context.currentText = this.text
            onAccepted: {
                root.context.tryUnlock(ctrlHeld);
            }
            Connections {
                target: root.context
                function onCurrentTextChanged() {
                    passwordBox.text = root.context.currentText;
                }
            }

            // Not accepted: the key that wakes the AOD is typed into the field too.
            Keys.onPressed: event => {
                root.context.resetClearTimer();
                lockContextMenu.close();
                if (root.aodActive && Aod.keyWakes(event.key))
                    root.wakeAod();
            }

            // Context menu on right-click
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.RightButton
                cursorShape: Qt.IBeamCursor
                onPressed: mouse => {
                    if (!root.interactive)
                        return;
                    if (mouse.button === Qt.RightButton) {
                        layoutDialog.close();
                        const globalPos = passwordBox.mapToItem(root, mouse.x, mouse.y);
                        lockContextMenu.openAt(globalPos.x, globalPos.y);
                    }
                }
            }
            
            layer.enabled: !root.hosted && GraphicsInfo.api !== GraphicsInfo.Software
            layer.effect: OpacityMask {
                maskSource: Rectangle {
                    width: passwordBox.width - 8
                    height: passwordBox.height
                    radius: height / 2
                }
            }

            // Shake when wrong password
            ErrorShakeAnimation {
                id: wrongPasswordShakeAnim
                target: passwordBox
                distance: root.hosted ? 9 : 30
            }
            Connections {
                target: GlobalStates
                function onScreenUnlockFailedChanged() {
                    if (GlobalStates.screenUnlockFailed && !Appearance.reducedMotion) wrongPasswordShakeAnim.restart();
                }
            }

            // We're drawing dots manually
            property bool materialShapeChars: Config.options.lock.materialShapeChars
            color: ColorUtils.transparentize(Appearance.colors.colOnLayer1, materialShapeChars ? 1 : 0)
            Loader {
                active: passwordBox.materialShapeChars && !root.drawsField
                anchors {
                    fill: parent
                    leftMargin: passwordBox.padding
                    rightMargin: passwordBox.padding
                }
                sourceComponent: PasswordChars {
                    length: root.context.currentText.length
                    selectionStart: passwordBox.selectionStart
                    selectionEnd: passwordBox.selectionEnd
                    cursorPosition: passwordBox.cursorPosition
                }
            }
        }

        ToolbarButton {
            id: confirmButton
            visible: !root.hosted
            implicitWidth: height
            toggled: true
            enabled: !root.context.unlockInProgress
            colBackgroundToggled: Appearance.colors.colPrimary

            onClicked: {
                if (!root.interactive)
                    return;
                root.context.tryUnlock();
            }

            contentItem: MaterialSymbol {
                id: confirmGlyph
                anchors.centerIn: parent
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                iconSize: 24
                text: {
                    if (root.context.targetAction === LockContext.ActionEnum.Unlock) {
                        return root.ctrlHeld ? "coffee" : "arrow_right_alt";
                    } else if (root.context.targetAction === LockContext.ActionEnum.Poweroff) {
                        return "power_settings_new";
                    } else if (root.context.targetAction === LockContext.ActionEnum.Reboot) {
                        return "restart_alt";
                    }
                }
                color: confirmButton.enabled ? Appearance.colors.colOnPrimary : Appearance.colors.colSubtext
            }
        }
    }

    // Left toolbar
    Toolbar {
        id: leftIsland
        parent: bottomToolbars
        x: mainIsland.x - width - bottomToolbars.gap
        height: mainIsland.height
        // An ancestor hidden by the neural layout also hides every child.
        // The row still measures the controls requested by the saved layout.
        visible: implicitWidth > 2 * padding

        ToolbarButton {
            id: batteryButton
            Layout.fillHeight: true
            implicitWidth: height
            visible: Battery.available && !root.islandHidden("battery")
            pointingHandCursor: false
            
            colBackground: Appearance.colors.colPrimary
            colBackgroundHover: Appearance.colors.colPrimaryHover
            colRipple: Appearance.colors.colPrimaryActive
            
            contentItem: Item {
                anchors.fill: parent
                
                readonly property real percentage: Battery.percentage
                readonly property bool isCharging: Battery.isCharging
                readonly property bool isPluggedIn: Battery.isPluggedIn
                readonly property bool effectivelyCharging: isCharging || isPluggedIn
                readonly property bool isFull: Battery.isFull
                readonly property bool chargeLimitReached: Battery.chargeLimitReached
                readonly property bool showCheck: chargeLimitReached || (isFull && effectivelyCharging)
                
                readonly property bool isLow: percentage <= Config.options.battery.low / 100
                readonly property bool isCritical: percentage <= Config.options.battery.critical / 100
                
                readonly property color colHighlight: (isCritical || isLow) && !effectivelyCharging 
                    ? Appearance.m3colors.m3error 
                    : Appearance.colors.colOnPrimary
                    
                readonly property color colTrack: ColorUtils.transparentize(colHighlight, 0.7)

                Item {
                    id: android16Battery
                    anchors.centerIn: parent
                    width: 29
                    height: 14

                    Row {
                        anchors.centerIn: parent
                        spacing: 1

                        ClippedProgressBar {
                            id: batteryProgress
                            width: 26
                            height: 14
                            radius: 4.5
                            value: batteryButton.contentItem.percentage
                            highlightColor: batteryButton.contentItem.colHighlight
                            trackColor: batteryButton.contentItem.colTrack

                            textMask: Item {
                                width: 26
                                height: 14
                                StyledText {
                                    anchors.centerIn: parent
                                    font.pixelSize: 10
                                    font.weight: Font.Bold
                                    text: batteryProgress.text
                                    color: (batteryButton.contentItem.isLow || batteryButton.contentItem.isCritical) && !batteryButton.contentItem.effectivelyCharging
                                        ? Appearance.m3colors.m3onError
                                        : Appearance.colors.colPrimary
                                }
                            }
                        }

                        Rectangle {
                            id: batteryTip
                            width: 2
                            height: 6
                            anchors.verticalCenter: parent.verticalCenter
                            radius: 1
                            color: (batteryButton.contentItem.percentage >= 0.98) 
                                ? batteryProgress.highlightColor 
                                : batteryProgress.trackColor
                        }
                    }

                    MaterialSymbol {
                        visible: batteryButton.contentItem.effectivelyCharging || batteryButton.contentItem.showCheck
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.horizontalCenter: parent.right
                        anchors.horizontalCenterOffset: -1
                        text: batteryButton.contentItem.showCheck ? "check" : "bolt"
                        iconSize: 17
                        fill: 1
                        color: Appearance.colors.colPrimary
                        z: 2
                    }

                    MaterialSymbol {
                        visible: batteryButton.contentItem.effectivelyCharging || batteryButton.contentItem.showCheck
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.horizontalCenter: parent.right
                        anchors.horizontalCenterOffset: -1
                        text: batteryButton.contentItem.showCheck ? "check" : "bolt"
                        iconSize: 16
                        fill: 1
                        color: batteryProgress.highlightColor
                        z: 3
                    }
                }
            }
        }

        ToolbarButton {
            id: capsLockPill
            Layout.fillHeight: true
            Layout.preferredWidth: GlobalStates.capsLockActive ? 100 : 0
            visible: Layout.preferredWidth > 0 && !root.islandHidden("capsLock")
            clip: true
            
            colBackground: Appearance.colors.colSecondaryContainer
            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
            colRipple: Appearance.colors.colSecondaryContainerActive
            
            Behavior on Layout.preferredWidth {
                NumberAnimation {
                    duration: 300
                    easing.type: Easing.OutCubic
                }
            }
            
            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                text: "keyboard_capslock"
                iconSize: 22
                color: Appearance.colors.colOnSecondaryContainer
                fill: 1
            }
        }

        ToolbarButton {
            id: nextAlarmButton
            Layout.fillHeight: true
            
            readonly property var nextAlarm: {
                if (root.hosted || !AlarmService.alarms || AlarmService.alarms.length === 0) return null;
                let enabledAlarms = AlarmService.alarms.filter(a => a.enabled);
                if (enabledAlarms.length === 0) return null;

                let now = DateTime.clock.date;
                let currentDay = now.getDay();
                let currentHour = now.getHours();
                let currentMinute = now.getMinutes();

                let closestAlarm = null;
                let minTimeUntil = Infinity;

                for (let i = 0; i < enabledAlarms.length; i++) {
                    let alarm = enabledAlarms[i];
                    let parts = alarm.time.split(":");
                    let alarmHour = parseInt(parts[0]);
                    let alarmMin = parseInt(parts[1]);

                    let minDiff = alarmMin - currentMinute;
                    let hourDiff = alarmHour - currentHour;
                    if (minDiff < 0) {
                        minDiff += 60;
                        hourDiff--;
                    }
                    if (hourDiff < 0) {
                        hourDiff += 24;
                    }

                    let hasRepeat = alarm.days && alarm.days.includes(true);
                    let daysUntil = 0;

                    if (hasRepeat) {
                        let targetDay = -1;
                        for (let j = 0; j < 7; j++) {
                            let checkedDay = (currentDay + j) % 7;
                            if (alarm.days[checkedDay]) {
                                if (j === 0) {
                                    if (alarmHour > currentHour || (alarmHour === currentHour && alarmMin > currentMinute)) {
                                        targetDay = checkedDay;
                                        daysUntil = 0;
                                        break;
                                    }
                                } else {
                                    targetDay = checkedDay;
                                    daysUntil = j;
                                    break;
                                }
                            }
                        }
                        if (targetDay === -1) {
                            daysUntil = 7;
                        }
                    } else {
                        if (alarmHour < currentHour || (alarmHour === currentHour && alarmMin <= currentMinute)) {
                            daysUntil = 1;
                        } else {
                            daysUntil = 0;
                        }
                    }

                    let totalMinutes = daysUntil * 24 * 60 + hourDiff * 60 + minDiff;
                    if (totalMinutes < minTimeUntil) {
                        minTimeUntil = totalMinutes;
                        closestAlarm = alarm;
                    }
                }
                return closestAlarm;
            }
            
            readonly property bool showNextAlarm: (Config.options.lock.showAlarm ?? true) && nextAlarm !== null
            
            Layout.preferredWidth: showNextAlarm ? (contentRow.implicitWidth + 24) : 0
            visible: Layout.preferredWidth > 0 && !root.islandHidden("alarm")
            clip: true
            pointingHandCursor: false
            
            colBackground: Appearance.colors.colSecondaryContainer
            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
            colRipple: Appearance.colors.colSecondaryContainerActive
            
            Behavior on Layout.preferredWidth {
                NumberAnimation {
                    duration: 300
                    easing.type: Easing.OutCubic
                }
            }
            
            function formatAlarmTime(timeStr) {
                if (!timeStr) return "";
                let parts = timeStr.split(":");
                let h = parseInt(parts[0]);
                let m = parts[1] || "00";

                let is12Hour = false;
                let timeFormat = "";
                if (Config.options && Config.options.time && Config.options.time.format) {
                    timeFormat = Config.options.time.format;
                    is12Hour = timeFormat.toLowerCase().indexOf("ap") !== -1;
                }
                if (is12Hour) {
                    let suffix = h >= 12 ? "PM" : "AM";
                    let displayHour = h % 12;
                    if (displayHour === 0) displayHour = 12;
                    let pad = timeFormat.indexOf("hh") !== -1;
                    let displayHourStr = pad ? displayHour.toString().padStart(2, '0') : displayHour.toString();
                    return displayHourStr + ":" + m + " " + suffix;
                }
                return timeStr;
            }

            contentItem: RowLayout {
                id: contentRow
                anchors.centerIn: parent
                spacing: 8
                
                MaterialSymbol {
                    text: "alarm"
                    iconSize: 20
                    color: Appearance.colors.colOnSecondaryContainer
                    fill: 1
                }
                
                StyledText {
                    text: nextAlarmButton.formatAlarmTime(nextAlarmButton.nextAlarm ? nextAlarmButton.nextAlarm.time : "")
                    font.weight: Font.Medium
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnSecondaryContainer
                }
            }
        }

        ToolbarButton {
            id: weatherButton
            Layout.fillHeight: true
            Layout.preferredWidth: height
            implicitWidth: height
            padding: 0
            
            readonly property bool showWeather: !root.hosted && (Config.options.lock.showWeather ?? true) && Weather.data !== null && Weather.data.wCode !== undefined
            
            visible: showWeather && !root.islandHidden("weather")
            pointingHandCursor: false
            
            colBackground: Appearance.colors.colSecondaryContainer
            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
            colRipple: Appearance.colors.colSecondaryContainerActive
            
            contentItem: Item {
                anchors.fill: parent

                Image {
                    anchors.centerIn: parent
                    width: 22
                    height: 22
                    fillMode: Image.PreserveAspectFit
                    source: WeatherIcons.getWeatherIcon((Weather.data && Weather.data.wCode !== undefined) ? Weather.data.wCode : 113, false)
                    sourceSize: Qt.size(22, 22)
                }
            }
        }

        ToolbarButton {
            id: layoutSwitcherButton
            Layout.fillHeight: true
            Layout.preferredWidth: showSwitcher ? (layoutSwitcherRow.implicitWidth + 24) : 0
            readonly property bool showSwitcher: HyprlandXkb.layoutCodes.length > 1
            visible: Layout.preferredWidth > 0 && !root.islandHidden("keyboardLayout")
            clip: true
            
            colBackground: Appearance.colors.colSecondaryContainer
            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
            colRipple: Appearance.colors.colSecondaryContainerActive
            
            Behavior on Layout.preferredWidth {
                NumberAnimation {
                    duration: 300
                    easing.type: Easing.OutCubic
                }
            }
            
            contentItem: RowLayout {
                id: layoutSwitcherRow
                anchors.centerIn: parent
                spacing: 6
                
                MaterialSymbol {
                    text: "keyboard"
                    iconSize: 18
                    color: Appearance.colors.colOnSecondaryContainer
                    fill: 1
                }
                
                StyledText {
                    text: (HyprlandXkb.currentLayoutCode || "").toUpperCase()
                    font.weight: Font.Bold
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: Appearance.colors.colOnSecondaryContainer
                }
            }
            
            onClicked: {
                if (!root.interactive)
                    return;
                layoutDialog.toggle();
            }
        }

        ToolbarButton {
            // Only ever offered when a keyboard is actually being drawn. Someone using a
            // physical keyboard never sees a control for one they do not have.
            id: touchKeyboardButton
            Layout.fillHeight: true
            implicitWidth: height
            visible: root.touchKeyboardAvailable
            pointingHandCursor: false
            toggled: root.touchKeyboardShown

            colBackground: Appearance.colors.colSecondaryContainer
            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
            colRipple: Appearance.colors.colSecondaryContainerActive
            colBackgroundToggled: Appearance.colors.colPrimary

            onClicked: root.touchKeyboardOpen = !root.touchKeyboardOpen

            contentItem: MaterialSymbol {
                anchors.centerIn: parent
                text: root.touchKeyboardShown ? "keyboard_hide" : "keyboard"
                iconSize: 20
                fill: 1
                color: root.touchKeyboardShown
                    ? Appearance.colors.colOnPrimary
                    : Appearance.colors.colOnSecondaryContainer
            }
        }

        ToolbarButton {
            id: keepAwakeButton
            Layout.fillHeight: true
            Layout.preferredWidth: Idle.inhibit ? (Idle.timed ? (keepAwakeRow.implicitWidth + 24) : height) : 0
            visible: Layout.preferredWidth > 0 && !root.islandHidden("keepAwake")
            clip: true
            pointingHandCursor: false

            colBackground: Appearance.colors.colSecondaryContainer
            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
            colRipple: Appearance.colors.colSecondaryContainerActive

            Behavior on Layout.preferredWidth {
                NumberAnimation {
                    duration: 300
                    easing.type: Easing.OutCubic
                }
            }

            contentItem: Item {
                // Plain: the coffee cup alone, centred in the square button.
                MaterialSymbol {
                    visible: !Idle.timed
                    anchors.centerIn: parent
                    text: "coffee"
                    iconSize: 18
                    color: Appearance.colors.colOnSecondaryContainer
                    fill: 1
                }

                // Timed: hourglass + the remaining time.
                RowLayout {
                    id: keepAwakeRow
                    visible: Idle.timed
                    anchors.centerIn: parent
                    spacing: 6

                    MaterialSymbol {
                        text: "hourglass_top"
                        iconSize: 18
                        color: Appearance.colors.colOnSecondaryContainer
                        fill: 1
                    }

                    StyledText {
                        text: Idle.remainingText
                        font.weight: Font.Medium
                        font.pixelSize: Appearance.font.pixelSize.small
                        color: Appearance.colors.colOnSecondaryContainer
                    }
                }
            }
        }

        // The active mode, read-only: no switching from the lock screen.
        ToolbarButton {
            id: modeButton
            readonly property bool shown: Modes.active && Config.options.modes.lockPill
            readonly property string colorKey: (Modes.activeMode && Modes.activeMode.color) ? Modes.activeMode.color : ""
            Layout.fillHeight: true
            Layout.preferredWidth: shown ? (modeRow.implicitWidth + 24) : 0
            visible: Layout.preferredWidth > 0 && !root.islandHidden("mode")
            clip: true
            pointingHandCursor: false

            colBackground: ModeUi.container(colorKey)
            colBackgroundHover: ModeUi.container(colorKey)
            colRipple: ModeUi.container(colorKey)

            Behavior on Layout.preferredWidth {
                NumberAnimation {
                    duration: 300
                    easing.type: Easing.OutCubic
                }
            }

            contentItem: RowLayout {
                id: modeRow
                anchors.centerIn: parent
                spacing: 6

                MaterialSymbol {
                    text: (Modes.activeMode && Modes.activeMode.icon) ? Modes.activeMode.icon : "tune"
                    iconSize: 18
                    color: ModeUi.onContainer(modeButton.colorKey)
                    fill: 1
                }

                StyledText {
                    text: (Modes.activeMode && Modes.activeMode.name) ? Modes.activeMode.name : ""
                    font.weight: Font.Medium
                    font.pixelSize: Appearance.font.pixelSize.small
                    color: ModeUi.onContainer(modeButton.colorKey)
                }
            }
        }
    }

    // Right toolbar
    Toolbar {
        id: rightIsland
        parent: bottomToolbars
        x: mainIsland.x + mainIsland.width + bottomToolbars.gap
        height: mainIsland.height

        // An island whose every item has been taken off is an empty pill, and
        // an empty pill on the lock screen reads as something failing to load.
        visible: implicitWidth > 2 * padding

        IconToolbarButton {
            id: sleepButton
            visible: !root.islandHidden("sleep")
            onClicked: {
                if (!root.interactive)
                    return;
                Session.suspend();
            }
            text: "dark_mode"
            iconFill: true
            colBackground: Appearance.colors.colSecondaryContainer
            colBackgroundHover: Appearance.colors.colSecondaryContainerHover
            colRipple: Appearance.colors.colSecondaryContainerActive
            colText: Appearance.colors.colOnSecondaryContainer

            StyledToolTipContent {
                text: Translation.tr("Sleep")
                shown: parent.hovered
                anchors.bottom: parent.top
                anchors.bottomMargin: 8
                anchors.horizontalCenter: parent.horizontalCenter
                z: 100
            }
        }

        PasswordGuardedIconToolbarButton {
            id: powerButton
            visible: !root.islandHidden("power")
            text: "power_settings_new"
            targetAction: LockContext.ActionEnum.Poweroff

            StyledToolTipContent {
                text: Translation.tr("Shutdown")
                shown: parent.hovered
                anchors.bottom: parent.top
                anchors.bottomMargin: 8
                anchors.horizontalCenter: parent.horizontalCenter
                z: 100
            }
        }

        PasswordGuardedIconToolbarButton {
            id: rebootButton
            visible: !root.islandHidden("reboot")
            text: "restart_alt"
            targetAction: LockContext.ActionEnum.Reboot

            StyledToolTipContent {
                text: Translation.tr("Reboot")
                shown: parent.hovered
                anchors.bottom: parent.top
                anchors.bottomMargin: 8
                anchors.horizontalCenter: parent.horizontalCenter
                z: 100
            }
        }
    }


    component PasswordGuardedIconToolbarButton: IconToolbarButton {
        id: guardedBtn
        required property var targetAction

        toggled: root.context.targetAction === guardedBtn.targetAction

        iconFill: true
        colBackground: toggled ? Appearance.colors.colPrimary : Appearance.colors.colSecondaryContainer
        colBackgroundHover: toggled ? Appearance.colors.colPrimaryHover : Appearance.colors.colSecondaryContainerHover
        colRipple: toggled ? Appearance.colors.colPrimaryActive : Appearance.colors.colSecondaryContainerActive
        colText: toggled ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer

        onClicked: root.requestPowerAction(guardedBtn.targetAction)
    }

    function requestPowerAction(action) {
        if (!root.interactive)
            return;
        if (!root.requirePasswordToPower) {
            root.context.unlocked(action);
            return;
        }
        if (root.context.targetAction === action) {
            root.context.resetTargetAction();
        } else {
            root.context.targetAction = action;
            root.context.shouldReFocus();
        }
    }

    function toggleLayoutDialog() {
        if (root.interactive)
            layoutDialog.toggle();
    }

    component IconAndTextPair: Row {
        required property string icon
        required property string text
        property color color: Appearance.colors.colOnSurfaceVariant

        spacing: 4
        Layout.fillHeight: true
        Layout.leftMargin: 10
        Layout.rightMargin: 10
        

        AnimatedMaterialSymbol {
            anchors.verticalCenter: parent.verticalCenter
            fill: 1
            text: parent.icon
            iconSize: Appearance.font.pixelSize.huge
            animateChange: true
            color: parent.color
        }
        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            text: parent.text
            color: parent.color
        }
    }

    Loader {
        active: layoutDialog.visible
        anchors.fill: layoutDialog
        sourceComponent: StyledRectangularShadow {
            target: layoutDialog
            anchors.fill: undefined
        }
    }

    Rectangle {
        id: layoutDialog
        objectName: "lockLayoutDialog"
        visible: opacity > 0.01
        opacity: 0
        scale: 0.8
        transformOrigin: Item.Bottom
        
        readonly property point buttonOrigin: {
            const button = styleLoader.item?.layoutButton;
            // mapToItem does not subscribe to the ancestor transforms. Sample
            // the button when opening, after keyboard and lock motion settle.
            if (button && visible)
                return button.mapToItem(root, button.width / 2, 0);
            return Qt.point(bottomToolbars.x + leftIsland.x + layoutSwitcherButton.x + layoutSwitcherButton.width / 2, bottomToolbars.y);
        }
        x: Math.max(8, Math.min(root.width - width - 8, buttonOrigin.x - width / 2))
        // Above its button, or under it where the button is at the top of the screen.
        readonly property real above: buttonOrigin.y - height - 10
        y: above >= 8 ? above : Math.max(8, buttonOrigin.y + (styleLoader.item?.layoutButton?.height ?? 0) + 10)
        
        width: 140
        height: layoutList.implicitHeight + 16
        radius: Appearance.rounding.large
        color: Appearance.m3colors.m3surfaceContainer
        
        // Prevent click-through
        MouseArea {
            anchors.fill: parent
            propagateComposedEvents: false
        }
        
        ColumnLayout {
            id: layoutList
            anchors.fill: parent
            anchors.margins: 8
            spacing: 4
            
            Repeater {
                model: HyprlandXkb.layoutCodes
                delegate: RippleButton {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 36
                    buttonRadius: Appearance.rounding.small
                    
                    readonly property string layoutCodeString: modelData.trim()
                    readonly property bool isActive: HyprlandXkb.currentLayoutCode.startsWith(layoutCodeString)
                    
                    colBackground: isActive ? Appearance.colors.colPrimary : "transparent"
                    colBackgroundHover: isActive ? Appearance.colors.colPrimaryHover : Appearance.colors.colSecondaryContainerHover
                    colRipple: isActive ? Appearance.colors.colPrimaryActive : Appearance.colors.colSecondaryContainerActive
                    
                    contentItem: RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 8
                        
                        MaterialSymbol {
                            text: "keyboard"
                            iconSize: 18
                            color: isActive ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
                            fill: 1
                        }
                        
                        StyledText {
                            Layout.fillWidth: true
                            text: layoutCodeString.toUpperCase()
                            font.weight: Font.Bold
                            font.pixelSize: Appearance.font.pixelSize.small
                            color: isActive ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSecondaryContainer
                        }
                    }
                    
                    onClicked: {
                        Quickshell.execDetached(["hyprctl", "switchxkblayout", "all", String(index)]);
                        layoutDialog.close();
                    }
                }
            }
        }
        
        Behavior on opacity {
            NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
        }
        Behavior on scale {
            NumberAnimation { duration: 200; easing.type: Easing.OutBack }
        }
        
        function open() {
            opacity = 1;
            scale = 1;
        }
        
        function close() {
            opacity = 0;
            scale = 0.8;
        }
        
        function toggle() {
            if (opacity === 1) {
                close();
            } else {
                open();
            }
        }
    }

    LockContextMenu {
        id: lockContextMenu
        targetField: passwordBox
        lockContext: root.context
    }

    Connections {
        target: GlobalStates
        function onScreenLockedChanged() {
            // Sample the field before the exit slide. Use its layout position so
            // an AOD translation cannot move the origin outside the output.
            if (!GlobalStates.screenLocked && root.interactive && root.screenName !== ""
                    && (styleLoader.item?.ripples ?? true)
                    && root.width > 0 && root.height > 0) {
                const origin = root.hosted
                    ? passwordBox.mapToItem(root, passwordBox.width / 2, passwordBox.height / 2)
                    : Qt.point(bottomToolbars.x + mainIsland.x + mainIsland.width / 2,
                        bottomToolbars.y + mainIsland.y + mainIsland.height / 2);
                GlobalStates.unlockRippleRequested(root.screenName, Qt.point(origin.x / root.width, origin.y / root.height));
            }
            layoutDialog.close();
            lockContextMenu.close();
        }
    }

    // The AOD's own clock, when one replaces the widgets (the widgets window hides them).
    Loader {
        anchors.fill: parent
        z: 55
        active: GlobalStates.aodUsesClockFace && root.aodProgress > 0
        sourceComponent: AodClockFace {
            notificationCount: lockNotificationsLoader.item?.filtered.length ?? -1
            running: root.aodActive
            opacity: root.aodProgress
        }
    }

    // Over the AOD a click only wakes it. Moving the mouse continuously for at least 1s wakes it.
    MouseArea {
        id: aodCatcher
        anchors.fill: parent
        z: 60
        visible: root.aodActive
        hoverEnabled: true
        acceptedButtons: Qt.AllButtons
        property bool cursorVisible: true
        cursorShape: aodCatcher.cursorVisible ? Qt.ArrowCursor : Qt.BlankCursor
        onVisibleChanged: {
            aodCatcher.cursorVisible = false;
            Aod.resetMotion();
        }
        onPositionChanged: mouse => {
            aodCatcher.cursorVisible = true;
            aodCursorTimer.restart();
            if (Aod.registerMouseMove(root.screenName, mouse.x, mouse.y)) {
                root.wakeAod();
                root.forceFieldFocus();
            }
        }
        onPressed: mouse => {
            mouse.accepted = true;
            root.wakeAod();
            root.forceFieldFocus();
        }

        Timer {
            id: aodCursorTimer
            interval: Config.options.oledSaver.cursorHideDelay * 1000
            onTriggered: aodCatcher.cursorVisible = false
        }
    }

    // Edit Mode's reorder affordances, only over the Lockscreen tab's preview.
    Loader {
        active: root.editingIslands
        anchors.fill: parent
        z: 50
        sourceComponent: LockIslandEditController { surface: root }
    }
}
