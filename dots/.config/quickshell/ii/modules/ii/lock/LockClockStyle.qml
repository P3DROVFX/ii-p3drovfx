pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import "../../common/functions/lock_faces.js" as LockFaces
import "../../common/functions/lock_layout.js" as LockLayout
import "../../common/functions/lock_subject.js" as Subject

/**
 * Relógio: the wallpaper, one very large clock and nothing else in the middle.
 *
 * With `lock.clockDepth` the wallpaper's subject stands in front of a corner of it, while the
 * screen is at rest.
 */
LockStyle {
    id: root
    objectName: "clockLock"

    readonly property bool dark: Appearance.m3colors.darkmode
    readonly property color ink: root.failed ? Appearance.colors.colOnErrorContainer
        : root.dark ? ColorUtils.mix(Appearance.colors.colOnPrimaryContainer, "white", 0.62)
        : Appearance.colors.colOnSecondaryContainer
    readonly property color secondInk: root.face !== "trilho" ? root.ink
        : root.failed ? Appearance.colors.colError : Appearance.colors.colPrimary

    // ── Veil ────────────────────────────────────────────────────────────────
    Rectangle {
        z: -2
        width: root.width
        height: root.surface.height
        radius: root.surface.cardRadius
        readonly property real amount: root.failed ? 0.6 : !root.resting ? 0.5 : root.dark ? 0.2 : 0.34
        property real shown: amount
        color: root.failed ? Appearance.colors.colErrorContainer
            : root.dark ? ColorUtils.mix(Appearance.m3colors.m3background, Appearance.colors.colPrimaryContainer, 0.78) : "white"
        opacity: shown * root.reveal
        Behavior on shown {
            enabled: root.settled
            LockStyle.Effect { duration: 400 * Appearance.animMultiplier }
        }
        Behavior on color { LockStyle.Tint {} }
    }

    // The clock steps back for the password and for the list, and comes forward again.
    // A refused password rests for an instant between its check and its failure: not a move.
    property bool rested: true
    onRestingChanged: Qt.callLater(root.drift)
    function drift() {
        if (root.rested === root.resting)
            return;
        root.rested = root.resting;
        clockIn.stir(0.6);
        fieldIn.stir(0.35);
    }
    onTypedChanged: if (root.typed > 0) fieldIn.tap(0.018)

    // ── Clock ───────────────────────────────────────────────────────────────
    readonly property var art: LockFaces.art(root.face, root.time, {})
    readonly property bool wantsDepth: Config.options.lock.clockDepth && !LockFaces.isLine(root.face)
    readonly property var posture: ({ "typing": root.typing, "list": root.inboxOpen, "stand": root.stand })
    readonly property var place: LockLayout.clock(root.width, root.height, root.metrics, root.face, root.art, root.posture)
    // Where the clock can stand behind the subject, or null: then it stays whole, in front.
    readonly property var stand: {
        if (!root.wantsDepth || !picture.hasSubject)
            return null;
        return picture.standFor(root.face, root.art, root.metrics);
    }

    LockPicture {
        id: picture
        anchors.fill: parent
        screenName: root.screenName
        wantsSubject: root.wantsDepth
    }

    LockReveal {
        id: clockIn
        z: -1
        x: root.place.x
        y: root.place.y
        width: clock.width * clock.scale
        height: (clock.inLine ? clock.stretch * 100 * clock.unit : clock.height) * clock.scale
        entry: root.entry
        exit: root.exit
        fromY: -70 * root.s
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
            transformOrigin: Item.TopLeft
            scale: root.place.scale
            animated: root.live
            inkHours: root.ink
            inkMinutes: root.secondInk
            stretch: root.place.stretch > 0 ? root.place.stretch : LockFaces.TALL_REST

            // The subject steps in front once the clock has landed.
            subject: root.stand ? picture.subjectItem : null
            subjectCover: root.stand && root.resting && clockIn.settled ? 1 : 0
            subjectFromClock: picture.matrix(Subject.mul(picture.cutoutFromScreen,
                [clock.scale, 0, 0, clock.scale, clockIn.x + nod.x, clockIn.y]))

            Behavior on scale { enabled: root.moves; LockStyle.Spatial { duration: 600 * Appearance.animMultiplier } }
            Behavior on stretch { enabled: root.moves; LockStyle.Spatial {} }
            Behavior on subjectCover { enabled: root.settled; LockStyle.Effect {} }
            Behavior on inkHours { LockStyle.Tint {} }
            Behavior on inkMinutes { LockStyle.Tint {} }
            transform: Translate { id: nod }
        }
    }

    // ── Around it ───────────────────────────────────────────────────────────
    LockReveal {
        x: 72 * root.s
        y: 52 * root.s
        width: glance.width
        height: glance.height
        entry: root.entry
        exit: root.exit
        delay: 0.12
        fromX: -64 * root.s
        lean: root.resting ? 0 : 0.06
        fromY: 0
        LockGlance {
            id: glance
            s: root.s
            ink: root.ink
        }
    }

    readonly property var pill: LockLayout.pill(root.width, root.height, root.metrics, root.typing, root.forPower || root.auth.showFailure || root.fingerNote !== "")
    inboxPlace: LockLayout.clockList(root.width, root.height, root.metrics, root.place)
    // Media and notifications make room for the password and the list.
    readonly property bool hasMedia: Config.options.lock.nowPlaying && MprisController.hasRecognizedTrack(MprisController.activePlayer)
    LockReveal {
        id: mediaIn
        x: root.tall ? (root.width - width) / 2 : 64 * root.s
        y: root.tall ? root.pill.y - 120 * root.s : root.pill.y
        width: media.width
        height: media.height
        entry: root.entry
        exit: root.exit
        delay: 0.3
        shown: root.hasMedia && root.resting
        fromX: root.tall ? 0 : -72 * root.s
        fromY: 28 * root.s
        Loader {
            id: media
            active: root.hasMedia || mediaIn.presence > 0
            sourceComponent: LockMediaPill {
                s: root.s
                live: root.live && root.resting
            }
        }
    }

    LockReveal {
        anchors.right: parent.right
        anchors.rightMargin: 68 * root.s
        y: root.tall ? 176 * root.s : root.pill.y + 8 * root.s
        width: inboxButton.width
        height: inboxButton.height
        entry: root.entry
        exit: root.exit
        delay: 0.3
        shown: root.resting && root.notificationCount > 0
        fromX: 72 * root.s
        fromY: root.tall ? 0 : 28 * root.s
        LockButton {
            id: inboxButton
            objectName: "lockInboxButton"
            size: 68 * root.s
            implicitWidth: waiting.implicitWidth + 48 * root.s
            label: root.lastCount === 1 ? Translation.tr("1 new notification")
                : Translation.tr("%1 new notifications").arg(root.lastCount)
            onClicked: if (root.live) root.wantsInbox = true
            contentItem: Item {
                Row {
                    id: waiting
                    anchors.centerIn: parent
                    spacing: 11 * root.s
                    Repeater {
                        // By position, so only a new app's icon pops in.
                        model: ScriptModel { values: Array.from({ length: root.senders.length }, (_, i) => i) }
                        delegate: NotificationAppIcon {
                            id: sender
                            required property int index
                            readonly property var entry: root.senders[sender.index] ?? null
                            anchors.verticalCenter: parent.verticalCenter
                            implicitSize: 36 * root.s
                            appIcon: sender.entry?.appIcon ?? ""
                            summary: sender.entry?.summary ?? sender.entry?.appName ?? ""
                            NumberAnimation on scale {
                                running: !Appearance.reducedMotion
                                from: 0
                                to: 1
                                duration: Appearance.animation.elementMove.duration
                                easing.type: Easing.BezierSpline
                                easing.bezierCurve: Appearance.animationCurves.expressiveDefaultSpatial
                            }
                        }
                    }
                    MaterialSymbol {
                        visible: root.senders.length === 0
                        anchors.verticalCenter: parent.verticalCenter
                        text: "notifications"
                        fill: 1
                        iconSize: 26 * root.s
                        color: Appearance.colors.colOnSurface
                    }
                    AnimatedStyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        animateChange: !Appearance.reducedMotion
                        text: root.lastCount
                        color: Appearance.colors.colOnSurface
                        font.pixelSize: 21.6 * root.s
                        font.variableAxes: ({ "wght": 700, "ROND": 100 })
                    }
                }
            }
        }
    }

    // ── Password ────────────────────────────────────────────────────────────
    LockReveal {
        id: fieldIn
        x: (root.width - width) / 2
        y: root.pill.y
        width: root.pill.width
        height: root.pill.height
        entry: root.entry
        exit: root.exit
        delay: 0.2
        fromY: 110 * root.s
        shrink: 0.2
        Behavior on width { enabled: root.moves; LockStyle.Spatial {} }

        Rectangle {
            id: field
            objectName: "lockPill"
            anchors.fill: parent
            radius: Math.min(Appearance.rounding.full, height / 2)
            color: root.failed ? Appearance.colors.colErrorContainer : Appearance.m3colors.m3surfaceContainerHigh
            readonly property color ink: root.failed ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnSurface

            Behavior on color { LockStyle.Tint {} }
            transform: Translate { id: shake }

            LockReveal {
                x: 34 * root.s
                width: go.x - x - 8 * root.s
                height: parent.height
                shown: root.typed === 0 || root.checking || root.failed
                fromX: -28 * root.s
                fromY: 0
                shrink: 0
                AnimatedStyledText {
                    width: parent.width
                    height: parent.height
                    animateChange: !Appearance.reducedMotion
                    text: root.hint
                    elide: Text.ElideRight
                    color: field.ink
                    font.pixelSize: 24 * root.s
                    font.variableAxes: ({ "wght": 650, "ROND": 100 })
                }
            }
            Item {
                id: symbols
                readonly property var row: LockLayout.pillSymbols({ "width": root.pill.width, "height": root.pill.height }, root.metrics, root.typed)
                width: go.x
                height: parent.height
                clip: true
                // They go to the button that checks them.
                opacity: root.checking ? 0 : 1
                visible: opacity > 0
                transform: Translate {
                    x: root.checking ? 90 * root.s : 0
                    Behavior on x { enabled: root.moves; LockStyle.Spatial {} }
                }
                Behavior on opacity { LockStyle.Effect {} }
                Repeater {
                    model: ScriptModel { values: Array.from({ length: root.drawnSymbols }, (_, i) => i) }
                    delegate: LockSymbol {
                        gone: index >= root.typed
                        size: symbols.row.size
                        ink: field.ink
                        x: symbols.row.start + index * symbols.row.step
                        y: (symbols.height - size) / 2
                        Behavior on x { enabled: root.moves; LockStyle.Spatial { duration: Appearance.animation.elementMoveFast.duration * 1.75 } }
                    }
                }
            }
            LockButton {
                id: go
                objectName: "lockSubmit"
                x: parent.width - width - 8 * root.s
                anchors.verticalCenter: parent.verticalCenter
                size: parent.height - 16 * root.s
                symbolSize: 34 * root.s
                label: root.forPower ? root.hint : Translation.tr("Unlock")
                symbol: root.goSymbol
                busy: root.checking
                color: root.failed ? Appearance.colors.colError : Appearance.colors.colPrimary
                ink: root.failed ? Appearance.colors.colOnError : Appearance.colors.colOnPrimary
                onClicked: root.submit()
            }
        }
    }
    fieldSlot {
        parent: field
        width: go.x
        height: field.height
    }

    // A wrong password: the pill shakes and the clock nods, once.
    onFailedChanged: if (root.failed && !Appearance.reducedMotion) refusal.restart()
    component Step: NumberAnimation { property: "x"; easing.type: Easing.InOutSine }
    ParallelAnimation {
        id: refusal
        SequentialAnimation {
            Step { target: shake; to: -25.6 * root.s; duration: 63 }
            Step { target: shake; to: 20.8 * root.s; duration: 84 }
            Step { target: shake; to: -12.8 * root.s; duration: 84 }
            Step { target: shake; to: 8 * root.s; duration: 84 }
            Step { target: shake; to: 0; duration: 105 }
        }
        SequentialAnimation {
            Step { target: nod; to: -0.02 * root.place.width; duration: 84 }
            Step { target: nod; to: 0.016 * root.place.width; duration: 126 }
            Step { target: nod; to: -0.008 * root.place.width; duration: 118 }
            Step { target: nod; to: 0; duration: 92 }
        }
    }
}
