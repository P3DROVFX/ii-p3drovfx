pragma ComponentBehavior: Bound
import QtQuick
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.panels.lock
import qs.modules.common.widgets
import qs.modules.ii.modes

/**
 * What the lock has to say about the computer, and the way to put it to sleep. The items and the
 * order of `lock.islands` are the classic layout's, so only what is hidden there is honoured.
 */
Row {
    id: root

    required property Item surface
    property real s: 1
    property bool live: false
    property bool open: false
    readonly property Item layoutButton: keyboardLayout.button
    readonly property var auth: root.surface.context
    readonly property bool canAct: root.live && !root.auth.unlockInProgress
    readonly property bool hasPower: ["sleep", "reboot", "power"].some(id => !root.surface.islandHidden(id))

    readonly property real gap: 9.6 * root.s
    layoutDirection: Qt.LeftToRight

    // A place in the row: it opens and closes around its button, which the others slide past.
    component Chip: Item {
        id: chip
        property bool shown: true
        property bool last: false
        property alias label: face.label
        property alias symbol: face.symbol
        property alias symbolSize: face.symbolSize
        property alias buttonText: face.buttonText
        property alias color: face.color
        property alias ink: face.ink
        property alias showTip: face.showTip
        // A fact, not a control.
        property bool still: false
        readonly property alias button: face
        signal clicked

        property real room: chip.shown ? 1 : 0
        Behavior on room {
            enabled: !Appearance.reducedMotion
            animation: Appearance.animation.elementMoveSmall.numberAnimation.createObject(this)
        }
        width: Math.max(0, (face.width + (chip.last ? 0 : root.gap)) * chip.room)
        height: face.height
        visible: chip.shown || chip.room > 0.001 || cover.opacity > 0

        LockReveal {
            id: cover
            width: face.width
            height: face.height
            shown: chip.shown
            fromY: -18 * root.s
            shrink: 0.5
            LockButton {
                id: face
                label: ""
                size: 56 * root.s
                symbolSize: 24 * root.s
                textSize: 19.2 * root.s
                hoverEnabled: !chip.still
                pointingHandCursor: !chip.still
                rippleEnabled: !chip.still
                onClicked: if (chip.shown) chip.clicked()
            }
        }
    }
    component Status: Chip {
        still: true
    }

    Status {
        label: Translation.tr("Caps Lock")
        shown: GlobalStates.capsLockActive && !root.surface.islandHidden("capsLock")
        symbol: "keyboard_capslock"
        buttonText: "Caps"
        color: Appearance.colors.colTertiary
        ink: Appearance.colors.colOnTertiary
    }
    Status {
        shown: !root.open && Modes.active && Config.options.modes.lockPill && !root.surface.islandHidden("mode")
        label: Modes.activeMode?.name || ""
        symbol: Modes.activeMode?.icon || "tune"
        buttonText: label
        color: ModeUi.container(Modes.activeMode?.color ?? "")
        ink: ModeUi.onContainer(Modes.activeMode?.color ?? "")
    }
    Status {
        shown: !root.open && Idle.inhibit && !root.surface.islandHidden("keepAwake")
        label: Translation.tr("Keep awake")
        symbol: Idle.timed ? "hourglass_top" : "coffee"
        buttonText: Idle.timed ? Idle.remainingText : ""
    }
    Status {
        id: battery
        readonly property int percent: Math.round(Battery.percentage * 100)
        readonly property bool charging: Battery.isCharging || Battery.isPluggedIn
        readonly property bool low: !charging && percent <= Config.options.battery.low
        shown: !root.open && Battery.available && !root.surface.islandHidden("battery")
        label: Translation.tr("Battery")
        symbol: charging ? "battery_charging_full" : percent >= 95 ? "battery_full"
            : "battery_" + Math.max(0, Math.min(6, Math.floor(percent / 14.3))) + "_bar"
        buttonText: percent + "%"
        color: low ? Appearance.colors.colErrorContainer : Appearance.m3colors.m3surfaceContainerHigh
        ink: low ? Appearance.colors.colOnErrorContainer : Appearance.colors.colOnSurface
    }
    Chip {
        id: keyboardLayout
        objectName: "keyboardLayout"
        shown: !root.open && HyprlandXkb.layoutCodes.length > 1 && !root.surface.islandHidden("keyboardLayout")
        label: Translation.tr("Keyboard layout")
        symbol: "keyboard"
        buttonText: (HyprlandXkb.currentLayoutCode || "").toUpperCase()
        onClicked: if (root.live) root.surface.toggleLayoutDialog()
    }
    Chip {
        objectName: "toggleKeyboard"
        shown: !root.open && root.surface.touchKeyboardAvailable
        label: Translation.tr("Touch keyboard")
        symbol: root.surface.touchKeyboardShown ? "keyboard_hide" : "keyboard"
        readonly property bool on: root.surface.touchKeyboardShown
        color: on ? Appearance.colors.colPrimary : Appearance.m3colors.m3surfaceContainerHigh
        ink: on ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurface
        onClicked: if (root.live) root.surface.touchKeyboardOpen = !root.surface.touchKeyboardOpen
    }

    component PowerChoice: Chip {
        id: choice
        required property string item
        property var target: null
        shown: root.open && !root.surface.islandHidden(item)
        showTip: true
        readonly property bool on: target !== null && root.auth.targetAction === target
        color: on ? Appearance.colors.colPrimary : Appearance.m3colors.m3surfaceContainerHigh
        ink: on ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurface
        onClicked: {
            if (!root.canAct)
                return;
            root.open = false;
            if (choice.target === null)
                Session.suspend();
            else
                root.surface.requestPowerAction(choice.target);
        }
    }
    PowerChoice {
        objectName: "lockSleep"
        item: "sleep"
        label: Translation.tr("Sleep")
        symbol: "dark_mode"
    }
    PowerChoice {
        objectName: "lockReboot"
        item: "reboot"
        target: LockContext.ActionEnum.Reboot
        label: Translation.tr("Reboot")
        symbol: "restart_alt"
    }
    PowerChoice {
        objectName: "lockPower"
        item: "power"
        target: LockContext.ActionEnum.Poweroff
        label: Translation.tr("Shutdown")
        symbol: "power_settings_new"
    }
    Chip {
        objectName: "lockPowerMenu"
        last: true
        shown: root.hasPower
        symbolSize: 26 * root.s
        label: Translation.tr("Power")
        symbol: root.open ? "close" : "power_settings_new"
        readonly property bool on: root.open
        color: on ? Appearance.colors.colPrimary : Appearance.m3colors.m3surfaceContainerHigh
        ink: on ? Appearance.colors.colOnPrimary : Appearance.colors.colOnSurface
        onClicked: if (root.canAct) root.open = !root.open
    }
}
