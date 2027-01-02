pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Qt5Compat.GraphicalEffects
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import "../../common/functions/lock_faces.js" as LockFaces
import "../../common/functions/lock_layout.js" as LockLayout

/**
 * Recorte: a flat colour, and the wallpaper inside a Material shape that changes every hour.
 * The password goes round its edge, and unlocking opens it into the wallpaper.
 */
LockStyle {
    id: root
    objectName: "cutoutLock"
    ripples: false
    statusRight: 36 * root.s

    readonly property bool dark: Appearance.m3colors.darkmode
    readonly property color ground: root.failed ? Appearance.colors.colErrorContainer
        : root.dark ? Appearance.colors.colPrimaryContainer : Appearance.colors.colSecondaryContainer
    readonly property color ink: root.failed ? Appearance.colors.colOnErrorContainer
        : root.dark ? Appearance.colors.colOnPrimaryContainer : Appearance.colors.colOnSecondaryContainer
    readonly property color accent: root.failed
        ? (root.face === "trilho" ? Appearance.colors.colError : Appearance.colors.colOnErrorContainer)
        : Appearance.colors.colPrimary

    // ── Opening ─────────────────────────────────────────────────────────────
    // The edge clock again: the shape grows until the whole screen is the wallpaper in its own
    // place, and only then does the style fade, over the same picture.
    // Arriving, it closes around the picture at the entrance's pace.
    readonly property real landing: 1 - Math.pow(1 - Math.min(1, root.entry / 0.7), 4)
    readonly property real framed: Math.min(root.landing, Math.max(0, Math.min(1, (root.surface.edgeProgress - 0.36) / 0.64)))
    readonly property real presence: Math.max(0, Math.min(1, (root.surface.edgeProgress - 0.24) / 0.12))

    readonly property var shape: LockLayout.cutoutShape(root.width, root.height, root.metrics)
    readonly property int hour: DateTime.clock.date.getHours()

    LockPicture {
        id: picture
        anchors.fill: parent
        screenName: root.screenName
        wantsPicture: true
        wantsSubject: true
    }
    LockCutoutShape {
        objectName: "lockCutout"
        z: -3
        property color tone: root.ground
        Behavior on tone { LockStyle.Tint { duration: 350 * Appearance.animMultiplier } }
        // Darkened, not faded, on the way to the Always On Display: the wallpaper behind it
        // goes black on its own time and would show through.
        ground: ColorUtils.mix("black", tone, root.surface.aodProgress)
        dim: 1 - root.surface.aodProgress
        // The whole screen's, also under a touch keyboard.
        width: root.width
        height: root.surface.height
        picture: picture
        shape: root.shape
        size: 1 - 0.64 * root.surface.aodProgress
        outline: LockLayout.outline(root.hour, root.typed, root.failed)
        open: 1 - root.framed
        settle: 1 - Math.pow(root.framed, 3)
        opacity: root.presence
        visible: opacity > 0
        animated: root.live
        corner: root.surface.cardRadius
    }

    // The clock steps back for the password and for the list. A refused password rests for an
    // instant between its check and its failure: not a move.
    property bool rested: true
    onRestingChanged: Qt.callLater(root.drift)
    function drift() {
        if (root.rested === root.resting)
            return;
        root.rested = root.resting;
        clockIn.stir(0.6);
    }

    // ── Clock ───────────────────────────────────────────────────────────────
    readonly property var art: LockFaces.art(root.face, root.time, {})
    readonly property var place: LockLayout.cutoutClock(root.width, root.height, root.metrics, root.shape, root.face, root.art, root.inboxOpen)

    LockReveal {
        id: clockIn
        z: -1
        x: root.place.x
        y: root.place.y
        width: clock.width * clock.scale
        height: (clock.inLine ? clock.stretch * 100 * clock.unit : clock.height) * clock.scale
        entry: root.entry
        exit: root.exit
        // It comes and leaves by its own side while the picture has the screen.
        fromX: -root.width * 0.16
        lean: root.typing ? 0.08 : 0
        fromY: 0
        shrink: 0.12

        Behavior on x { enabled: root.moves; LockStyle.Spatial { duration: 600 * Appearance.animMultiplier } }
        Behavior on y { enabled: root.moves; LockStyle.Spatial { duration: 600 * Appearance.animMultiplier } }

        LockClockFace {
            id: clock
            objectName: "lockClock"
            face: root.face
            time: root.time
            unit: root.place.unit
            entry: root.entry
            stretch: root.place.stretch > 0 ? root.place.stretch : LockFaces.TALL_REST
            transformOrigin: Item.TopLeft
            scale: root.place.scale
            animated: root.live
            inkHours: root.ink
            inkMinutes: root.accent

            Behavior on scale { enabled: root.moves; LockStyle.Spatial { duration: 600 * Appearance.animMultiplier } }
            Behavior on stretch { enabled: root.moves; LockStyle.Spatial {} }
            Behavior on inkHours { LockStyle.Tint {} }
            Behavior on inkMinutes { LockStyle.Tint {} }
        }
    }

    readonly property var player: MprisController.activePlayer
    readonly property bool hasMedia: Config.options.lock.nowPlaying && MprisController.hasRecognizedTrack(root.player)
    readonly property bool speaks: root.typing || root.forPower || root.auth.showFailure || root.fingerNote !== ""
    LockReveal {
        readonly property real room: root.tall ? root.width - 96 * root.s : root.shape.x - root.shape.radius - 60 * root.s - x
        x: root.tall ? (root.width - width) / 2 : root.place.x + 6 * root.s
        y: root.place.y + root.place.height + (root.tall ? 46 : 44) * root.s
        width: glance.width
        height: glance.height
        entry: root.entry
        exit: root.exit
        delay: 0.16
        shown: !root.inboxOpen
        fromX: root.tall ? 0 : -72 * root.s
        fromY: root.tall ? 32 * root.s : 0
        Behavior on y { enabled: root.moves; LockStyle.Spatial { duration: 600 * Appearance.animMultiplier } }
        LockGlance {
            id: glance
            s: root.s
            centred: root.tall
            lineWidth: Math.max(200 * root.s, parent.room)
            ink: root.ink
            line: root.speaks ? root.hint
                : root.hasMedia ? [StringUtils.cleanMusicTitle(root.player?.trackTitle ?? "") || root.player?.identity, root.player?.trackArtist].filter(Boolean).join(", ")
                : ""
            lineSymbol: root.speaks ? (root.failed || root.auth.showFailure ? "error" : "lock") : "music_note"
        }
    }
    inboxPlace: LockLayout.cutoutList(root.width, root.metrics, root.shape, root.place)

    // ── On the rim ──────────────────────────────────────────────────────────
    Repeater {
        // By position, so only a new app pops in.
        model: ScriptModel { values: Array.from({ length: root.senders.length }, (_, i) => i) }
        delegate: LockReveal {
            id: satellite
            required property int index
            readonly property var sender: root.senders[satellite.index] ?? null
            readonly property var spot: LockLayout.onRing(root.shape, [232, 217.5, 246.5][index], root.shape.radius)
            // Out of the picture, and back into it.
            property bool born: false
            Component.onCompleted: satellite.born = true
            z: 1
            width: 88 * root.s
            height: width
            x: spot.x - width / 2
            y: spot.y - height / 2
            entry: root.entry
            exit: root.exit
            delay: 0.28 + 0.07 * index
            shown: satellite.born && root.resting
            fromX: (root.shape.x - spot.x) * 0.35
            fromY: (root.shape.y - spot.y) * 0.35
            shrink: 0.9
            LockButton {
                size: satellite.width
                label: root.notificationCount === 1 ? Translation.tr("1 new notification")
                    : Translation.tr("%1 new notifications").arg(root.notificationCount)
                color: "transparent"
                onClicked: if (root.live) root.wantsInbox = true
                contentItem: Item {
                    NotificationAppIcon {
                        anchors.centerIn: parent
                        implicitSize: 88 * root.s
                        shape: [MaterialShape.Shape.Cookie4Sided, MaterialShape.Shape.Cookie9Sided, MaterialShape.Shape.Cookie6Sided][satellite.index]
                        color: Appearance.colors.colTertiaryContainer
                        appIcon: satellite.sender?.appIcon ?? ""
                        summary: satellite.sender?.summary ?? satellite.sender?.appName ?? ""
                    }
                    Rectangle {
                        readonly property int count: satellite.sender?.count ?? 1
                        visible: count > 1
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: -2.4 * root.s
                        height: 24.8 * root.s
                        width: Math.max(height, badge.implicitWidth + 11 * root.s)
                        radius: height / 2
                        color: Appearance.colors.colTertiary
                        AnimatedStyledText {
                            id: badge
                            anchors.centerIn: parent
                            animateChange: !Appearance.reducedMotion
                            text: parent.count
                            color: Appearance.colors.colOnTertiary
                            font.pixelSize: 16 * root.s
                            font.variableAxes: ({ "wght": 750, "ROND": 100 })
                        }
                    }
                }
            }
        }
    }

    // The apps are not told, or none is allowed through by name: the count alone.
    LockReveal {
        readonly property var spot: LockLayout.onRing(root.shape, 232, root.shape.radius)
        z: 1
        x: spot.x - width / 2
        y: spot.y - height / 2
        width: countButton.width
        height: countButton.height
        entry: root.entry
        exit: root.exit
        delay: 0.28
        shown: root.resting && root.senders.length === 0 && root.notificationCount > 0
        fromX: (root.shape.x - spot.x) * 0.35
        fromY: (root.shape.y - spot.y) * 0.35
        shrink: 0.9
        LockButton {
            id: countButton
            size: 88 * root.s
            label: root.lastCount === 1 ? Translation.tr("1 new notification")
                : Translation.tr("%1 new notifications").arg(root.lastCount)
            symbol: "notifications"
            buttonText: root.lastCount
            symbolSize: 32 * root.s
            textSize: 24 * root.s
            color: Appearance.colors.colTertiaryContainer
            ink: Appearance.colors.colOnTertiaryContainer
            onClicked: if (root.live) root.wantsInbox = true
        }
    }

    LockReveal {
        id: mediaIn
        readonly property var spot: LockLayout.onRing(root.shape, 132, root.shape.radius * 1.02)
        z: 1
        width: 236 * root.s
        height: width
        x: spot.x - width / 2
        y: spot.y - height / 2
        entry: root.entry
        exit: root.exit
        delay: 0.34
        shown: root.hasMedia
        fromX: (root.shape.x - spot.x) * 0.3
        fromY: (root.shape.y - spot.y) * 0.3
        shrink: 0.6
        Loader {
            id: media
            anchors.fill: parent
            active: root.hasMedia || mediaIn.presence > 0
            sourceComponent: Item {
                id: disc
                M3EWavyProgressRing {
                    anchors.fill: parent
                    strokeWidth: 9 * root.s
                    amplitude: MprisController.isPlaying ? 3.2 * root.s : 0
                    Behavior on amplitude { enabled: root.moves; LockStyle.Spatial {} }
                    waves: 22
                    indicatorColor: Appearance.colors.colPrimary
                    trackColor: ColorUtils.applyAlpha(root.ink, 0.28)
                    // By the percent: a second of a song moves it less than a pixel.
                    value: {
                        if (!root.player || MprisController.trackLengthOf(root.player) <= 0)
                            return 0;
                        if (MprisController.isPlaying)
                            void DateTime.clock.date;
                        return Math.floor(MprisController.trackProgressOf(root.player) * 100) / 100;
                    }
                }
                MaterialShape {
                    id: mask
                    anchors.centerIn: parent
                    implicitSize: parent.width * 0.814
                    shape: MaterialShape.Shape.Cookie9Sided
                    color: Appearance.colors.colTertiaryContainer
                }
                Image {
                    id: art
                    anchors.fill: mask
                    source: CoverArt.source(MprisController.artUrl)
                    sourceSize: Qt.size(Math.round(width), Math.round(height))
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    visible: status === Image.Ready
                    layer.enabled: visible
                    layer.effect: OpacityMask { maskSource: mask }
                }
                MaterialShape {
                    anchors.fill: mask
                    implicitSize: mask.implicitSize
                    visible: art.visible
                    shape: mask.shape
                    color: ColorUtils.applyAlpha("black", 0.3)
                }
                LockButton {
                    objectName: "togglePlayback"
                    anchors.centerIn: parent
                    size: mask.width
                    symbolSize: 54 * root.s
                    color: "transparent"
                    colBackgroundHover: "transparent"
                    colBackgroundActive: "transparent"
                    rippleEnabled: false
                    ink: art.visible ? "white" : Appearance.colors.colOnTertiaryContainer
                    label: MprisController.isPlaying ? Translation.tr("Pause") : Translation.tr("Play")
                    symbol: MprisController.isPlaying ? "pause" : "play_arrow"
                    enabled: MprisController.canTogglePlaying
                    onClicked: if (root.live) MprisController.togglePlaying()
                }
            }
        }
    }

    // ── Password ────────────────────────────────────────────────────────────
    readonly property var ring: LockLayout.ringSymbols(root.metrics, root.shape, root.drawnSymbols || root.refused)
    component RingSymbol: LockSymbol {
        readonly property var spot: LockLayout.onRing(root.shape, root.ring.first + index * root.ring.step, root.ring.radius)
        z: 2
        size: root.ring.size
        ink: root.ink
        x: spot.x - width / 2
        y: spot.y - height / 2
        opacity: root.reveal
    }
    Repeater {
        model: ScriptModel { values: Array.from({ length: root.drawnSymbols }, (_, i) => i) }
        delegate: RingSymbol { gone: index >= root.typed }
    }
    // A wrong password falls off the rim. Its length is kept from the check, its text is gone.
    property int refused: 0
    property int checked: 0
    onTypedChanged: {
        if (root.typed > 0) {
            root.checked = root.typed;
            goIn.tap(0.06);
        } else if (!root.checking) {
            root.checked = 0;
        }
    }
    onFailedChanged: {
        if (!root.failed || Appearance.reducedMotion)
            return;
        // These are the ones that fall.
        root.drawnSymbols = 0;
        root.refused = root.checked;
        root.checked = 0;
        fall.restart();
    }
    property real fallen: 0
    NumberAnimation {
        id: fall
        target: root
        property: "fallen"
        from: 0
        to: 1
        duration: 500 * Appearance.animMultiplier
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Appearance.animationCurves.emphasizedAccel
        onFinished: root.refused = 0
    }
    Repeater {
        model: ScriptModel { values: Array.from({ length: root.refused }, (_, i) => i) }
        delegate: RingSymbol {
            springs: false
            opacity: root.reveal * (1 - root.fallen)
            rotation: (index % 2 ? 50 : -40) * root.fallen
            transform: Translate { y: (150 + 37 * (index % 4)) * root.s * root.fallen }
        }
    }

    LockReveal {
        id: goIn
        z: 3
        x: root.shape.x - width / 2
        y: root.shape.y + root.shape.radius * (root.tall ? 1 : 0.985) - height / 2
        width: 104 * root.s
        height: width
        entry: root.entry
        exit: root.exit
        delay: 0.24
        fromY: -root.shape.radius * 0.3
        shrink: 0.6
        LockButton {
            objectName: "lockSubmit"
            size: 104 * root.s
            symbolSize: 46 * root.s
            label: root.forPower ? root.hint : Translation.tr("Unlock")
            symbol: root.goSymbol
            busy: root.checking
            color: root.failed ? Appearance.colors.colError : Appearance.colors.colPrimary
            ink: root.failed ? Appearance.colors.colOnError : Appearance.colors.colOnPrimary
            onClicked: root.submit()
        }
    }
    // The field lies over the picture: a right click there still opens its menu.
    fieldSlot {
        x: root.shape.x - width / 2
        y: root.shape.y - height / 2
        width: root.shape.radius * 1.3
        height: width
    }
}
