pragma ComponentBehavior: Bound
import QtQuick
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
        anchors.fill: parent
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

    // ── Clock ───────────────────────────────────────────────────────────────
    readonly property var art: LockFaces.art(root.face, root.time, {})
    readonly property bool wantsDepth: Config.options.lock.clockDepth && !LockFaces.isLine(root.face)
    readonly property var posture: ({ "typing": root.typing, "list": root.inboxOpen, "deep": root.stand !== null, "edge": root.stand?.side ? root.stand : null })
    readonly property var place: LockLayout.clock(root.width, root.height, root.metrics, root.face, root.art, root.posture)
    // Where the clock can stand behind the subject, or null: then it stays whole, in front.
    readonly property var stand: {
        if (!root.wantsDepth || !picture.hasSubject)
            return null;
        const middle = LockLayout.clock(root.width, root.height, root.metrics, root.face, root.art, { "deep": true, "edge": null });
        const rect = { "x": middle.x, "y": root.tall ? middle.y : root.height * 0.165, "width": middle.width, "height": middle.height };
        const profile = DepthEffect.profileFor(picture.cutout);
        const found = Subject.stand(profile, picture.cutoutFromScreen, rect, root.width, 72 * root.s);
        return root.tall && found?.side ? null : found;
    }

    LockPicture {
        id: picture
        anchors.fill: parent
        screenName: root.screenName
        wantsSubject: root.wantsDepth
    }

    LockClockFace {
        id: clock
        objectName: "lockClock"
        z: -1
        face: root.face
        time: root.time
        unit: root.place.unit
        transformOrigin: Item.TopLeft
        x: root.place.x
        y: root.place.y
        scale: root.place.scale
        opacity: root.reveal
        visible: opacity > 0
        animated: root.live
        inkHours: root.ink
        inkMinutes: root.secondInk
        stretch: root.place.stretch > 0 ? root.place.stretch : LockFaces.TALL_REST

        subject: root.stand ? picture.subjectItem : null
        subjectCover: root.stand && root.resting ? 1 : 0
        subjectFromClock: picture.matrix(Subject.mul(picture.cutoutFromScreen,
            [clock.scale, 0, 0, clock.scale, clock.x + nod.x, clock.y]))

        Behavior on x { enabled: root.moves; LockStyle.Spatial { duration: 600 * Appearance.animMultiplier } }
        Behavior on y { enabled: root.moves; LockStyle.Spatial { duration: 600 * Appearance.animMultiplier } }
        Behavior on scale { enabled: root.moves; LockStyle.Spatial { duration: 600 * Appearance.animMultiplier } }
        Behavior on stretch { enabled: root.moves; LockStyle.Spatial {} }
        Behavior on subjectCover { enabled: root.settled; LockStyle.Effect {} }
        Behavior on inkHours { LockStyle.Tint {} }
        Behavior on inkMinutes { LockStyle.Tint {} }
        transform: Translate { id: nod }
    }

    // ── Around it ───────────────────────────────────────────────────────────
    LockGlance {
        x: 72 * root.s
        y: 52 * root.s
        s: root.s
        ink: root.ink
        opacity: root.reveal
        visible: opacity > 0
    }

    readonly property var pill: LockLayout.pill(root.width, root.height, root.metrics, root.typing, root.forPower || root.auth.showFailure || root.fingerNote !== "")
    inboxPlace: LockLayout.clockList(root.width, root.height, root.metrics, root.place)
    // Media and notifications make room for the password and the list.
    property real cornersShown: root.resting ? 1 : 0
    Behavior on cornersShown { enabled: root.settled; LockStyle.Effect {} }

    Loader {
        id: media
        active: Config.options.lock.nowPlaying && MprisController.hasRecognizedTrack(MprisController.activePlayer)
        x: root.tall ? (root.width - width) / 2 : 64 * root.s
        y: root.tall ? root.pill.y - 120 * root.s : root.pill.y
        opacity: root.reveal * root.cornersShown
        visible: opacity > 0
        sourceComponent: LockMediaPill {
            s: root.s
            live: root.live && root.resting
        }
    }

    LockButton {
        id: inboxButton
        objectName: "lockInboxButton"
        anchors.right: parent.right
        anchors.rightMargin: 68 * root.s
        y: root.tall ? 176 * root.s : root.pill.y + 8 * root.s
        size: 68 * root.s
        implicitWidth: waiting.implicitWidth + 48 * root.s
        label: root.notificationCount === 1 ? Translation.tr("1 new notification")
            : Translation.tr("%1 new notifications").arg(root.notificationCount)
        opacity: root.reveal * root.cornersShown
        visible: opacity > 0 && root.notificationCount > 0
        onClicked: if (root.live) root.wantsInbox = true
        contentItem: Item {
            Row {
                id: waiting
                anchors.centerIn: parent
                spacing: 11 * root.s
                Repeater {
                    model: root.senders
                    delegate: NotificationAppIcon {
                        required property var modelData
                        anchors.verticalCenter: parent.verticalCenter
                        implicitSize: 36 * root.s
                        appIcon: modelData.appIcon
                        summary: modelData.summary ?? modelData.appName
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
                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.notificationCount
                    color: Appearance.colors.colOnSurface
                    font.pixelSize: 21.6 * root.s
                    font.variableAxes: ({ "wght": 700, "ROND": 100 })
                }
            }
        }
    }

    // ── Password ────────────────────────────────────────────────────────────
    Rectangle {
        id: field
        objectName: "lockPill"
        x: (root.width - width) / 2
        y: root.pill.y
        width: root.pill.width
        height: root.pill.height
        radius: Math.min(Appearance.rounding.full, height / 2)
        color: root.failed ? Appearance.colors.colErrorContainer : Appearance.m3colors.m3surfaceContainerHigh
        opacity: root.reveal
        visible: opacity > 0
        readonly property color ink: root.failed ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnSurface

        Behavior on width { enabled: root.moves; LockStyle.Spatial {} }
        Behavior on color { LockStyle.Tint {} }
        transform: Translate { id: shake }

        StyledText {
            x: 34 * root.s
            anchors.verticalCenter: parent.verticalCenter
            width: go.x - x - 8 * root.s
            text: root.hint
            elide: Text.ElideRight
            color: field.ink
            font.pixelSize: 24 * root.s
            font.variableAxes: ({ "wght": 650, "ROND": 100 })
            opacity: root.typed > 0 && !root.checking && !root.failed ? 0 : 1
            Behavior on opacity { LockStyle.Effect {} }
        }
        Item {
            id: symbols
            readonly property var row: LockLayout.pillSymbols({ "width": root.pill.width, "height": root.pill.height }, root.metrics, root.typed)
            width: go.x
            height: parent.height
            clip: true
            visible: !root.checking
            Repeater {
                model: root.typed
                delegate: LockSymbol {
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
            on: root.typing
            color: root.failed ? Appearance.colors.colError : Appearance.colors.colPrimary
            ink: root.failed ? Appearance.colors.colOnError : Appearance.colors.colOnPrimary
            onClicked: root.submit()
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
