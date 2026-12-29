pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.modules.common.panels.lock
import qs.modules.common.quickToggles.androidStyle.neural

RowLayout {
    id: root
    required property Item surface
    readonly property var auth: surface.context
    readonly property bool compact: width < 500
    readonly property bool wide: width >= 770
    readonly property bool canAct: surface.interactive && !surface.aodActive && !auth.unlockInProgress
    readonly property var game: Config.options.lock.sports ? SportsService.currentGame : null
    readonly property bool powerOff: auth.targetAction === LockContext.ActionEnum.Poweroff
    readonly property bool restart: auth.targetAction === LockContext.ActionEnum.Reboot
    readonly property string actionName: powerOff ? Translation.tr("Shutdown") : restart ? Translation.tr("Reboot") : Translation.tr("Unlock")
    spacing: root.compact ? 6 : 10

    Item {
        Layout.preferredWidth: root.height
        Layout.fillHeight: true
        Layout.rightMargin: 5
        HoverHandler { id: portraitHover }
        UserProfileAvatar {
            anchors.fill: parent
            active: root.canAct && !Appearance.reducedMotion
            scale: portraitHover.hovered && !Appearance.reducedMotion ? 1.07 : 1
            Behavior on scale {
                enabled: !Appearance.reducedMotion
                animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
            }
        }
        Rectangle {
            id: badge
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.margins: -3
            width: root.wide ? 28 : 24
            height: width
            radius: width / 2
            color: root.auth.showFailure ? Appearance.colors.colError : Appearance.colors.colPrimary
            MaterialSymbol {
                anchors.centerIn: parent
                text: "lock"
                iconSize: root.wide ? 18 : 15
                fill: 1
                color: root.auth.showFailure ? Appearance.colors.colOnError : Appearance.colors.colOnPrimary
                rotation: portraitHover.hovered && !Appearance.reducedMotion ? -14 : 0
                Behavior on rotation {
                    enabled: !Appearance.reducedMotion
                    animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(this)
                }
            }
            Accessible.name: Translation.tr("Locked")
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        spacing: 1
        TileLabel {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            text: Config.options.userProfile.customName || SystemInfo.username
            font.family: Appearance.font.family.title
            font.pixelSize: root.compact ? Appearance.font.pixelSize.normal : Appearance.font.pixelSize.huge + (root.wide ? 5 : 0)
            weight: 800
            stretch: 111
            color: Appearance.colors.colOnSurface
        }
        TileLabel {
            Layout.fillWidth: true
            Layout.minimumWidth: 0
            visible: Config.options.lock.showLockedText || root.auth.unlockInProgress || root.powerOff || root.restart
            text: root.auth.unlockInProgress ? Translation.tr("Checking…")
                : root.powerOff || root.restart ? root.actionName : Translation.tr("Locked")
            color: root.powerOff || root.restart ? Appearance.colors.colError : Appearance.colors.colOnSurfaceVariant
        }
    }

    // Optional status pills yield to the name and session controls.
    NeuralPill {
        visible: root.width >= (root.game ? 870 : 700) && Modes.active && Config.options.modes.lockPill && !root.surface.islandHidden("mode")
        Layout.maximumWidth: 108
        icon: Modes.activeMode?.icon || "tune"
        label: Modes.activeMode?.name || ""
        accented: true
    }
    NeuralPill {
        visible: root.width >= (root.game ? 810 : 630) && Idle.inhibit && !root.surface.islandHidden("keepAwake")
        Layout.maximumWidth: 98
        icon: "coffee"
        label: Idle.timed ? Idle.remainingText : Translation.tr("Keep awake")
    }
    NeuralLockAction {
        visible: !root.compact && !!root.game
        Layout.maximumWidth: Math.min(195, root.width * 0.26)
        implicitHeight: 34
        materialIcon: "sports_soccer"
        label: root.game?.name || Translation.tr("Sports")
        mainText: {
            const game = root.game;
            if (!game) return "";
            const team = t => t?.abbreviation || t?.name || "";
            const score = game.state === "pre" ? game.status : (game.home?.score ?? "0") + " – " + (game.away?.score ?? "0");
            return [team(game.home), score, team(game.away)].filter(Boolean).join(" ");
        }
        onClicked: if (root.canAct) SportsService.nextGame()
    }

    // Moon, turning arrow and the labelled shutdown action share the card's
    // light. Their shapes and motion stay distinct even on monochrome themes.
    component PowerAction: NeuralLockAction {
        implicitHeight: root.compact ? 40 : root.wide ? 54 : 46
        iconSize: root.compact ? 21 : root.wide ? 28 : 24
        available: !root.auth.unlockInProgress
    }
    PowerAction {
        objectName: "lockSleep"
        visible: !root.surface.islandHidden("sleep")
        label: Translation.tr("Sleep")
        materialIcon: "dark_mode"
        buttonRadius: Math.min(height / 2, Appearance.rounding.verylarge)
        colBackground: Appearance.colors.colPrimaryContainer
        colBackgroundHover: ColorUtils.mix(colBackground, colText, 0.9)
        colBackgroundActive: ColorUtils.mix(colBackground, colText, 0.82)
        colText: Appearance.colors.colOnPrimaryContainer
        onClicked: if (root.canAct) Session.suspend()
    }
    PowerAction {
        objectName: "lockReboot"
        visible: !root.surface.islandHidden("reboot")
        label: Translation.tr("Reboot")
        materialIcon: "restart_alt"
        buttonRadius: hovered && animationsEnabled ? height / 2 : Appearance.rounding.normal
        iconMotion: NeuralButton.IconMotion.Still
        iconTurn: hovered && animationsEnabled ? 180 : 0
        Behavior on iconTurn {
            enabled: !Appearance.reducedMotion
            animation: Appearance.animation.elementMove.numberAnimation.createObject(this)
        }
        tone: root.restart ? NeuralButton.Tone.Danger : NeuralButton.Tone.Tonal
        emphasized: root.restart
        onClicked: if (root.canAct) root.surface.requestPowerAction(LockContext.ActionEnum.Reboot)
    }
    PowerAction {
        objectName: "lockPower"
        visible: !root.surface.islandHidden("power")
        label: Translation.tr("Shutdown")
        mainText: root.wide ? label : ""
        Layout.maximumWidth: root.wide ? 166 : implicitHeight
        textSize: Appearance.font.pixelSize.small
        horizontalPadding: mainText ? 18 : 0
        showTip: !mainText
        materialIcon: "power_settings_new"
        tone: NeuralButton.Tone.Danger
        buttonRadius: Math.min(height / 2, Appearance.rounding.verylarge)
        emphasized: root.powerOff
        onClicked: if (root.canAct) root.surface.requestPowerAction(LockContext.ActionEnum.Poweroff)
    }
}
