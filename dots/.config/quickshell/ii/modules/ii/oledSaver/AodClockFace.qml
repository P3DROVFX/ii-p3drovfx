import QtQuick
import qs
import qs.services
import qs.modules.common

/**
 * The Always On Display's own clock, drawn instead of the lock's widgets when
 * `oledSaver.clockStyle` names one of the faces, or when the lock's style has
 * numerals instead of widgets (GlobalStates.aodStyle). Shared by the desktop overlay
 * (OledSaver) and the lock (LockSurface); the anti burn-in shift is applied here,
 * so every face gets it.
 *
 * Loaded synchronously: an async Loader swapping sources fast crashes qs.
 */
Item {
    id: root

    property string style: GlobalStates.aodStyle
    /// False while nothing of the face is on screen: the faces stop their clocks.
    property bool running: true
    // LockSurface supplies its filtered count, or -1 when notifications are disabled.
    property int notificationCount: Notifications.list.length

    Loader {
        id: faceLoader
        width: root.width
        height: root.height
        x: GlobalStates.aodBurnInShiftX
        y: GlobalStates.aodBurnInShiftY
        Behavior on x {
            animation: Appearance.animation.elementMoveSlow.numberAnimation.createObject(faceLoader)
        }
        Behavior on y {
            animation: Appearance.animation.elementMoveSlow.numberAnimation.createObject(faceLoader)
        }

        sourceComponent: root.style === "flip" ? flipFace
            : root.style === "dial" ? dialFace
            : root.style === "expressive" ? expressiveFace
            : root.style === "dots" ? dotsFace
            : root.style === "analog" ? analogFace
            : root.style === "info" ? infoFace
            : root.style === "almanac" ? almanacFace
            : root.style === "petal" ? petalFace
            : root.style === "lock" ? lockFace
            : null
    }

    Component {
        id: flipFace
        AodFlipClock {
            running: root.running
        }
    }
    Component {
        id: dialFace
        AodDialClock {
            running: root.running
        }
    }
    Component {
        id: expressiveFace
        AodExpressiveClock {
            running: root.running
        }
    }
    Component {
        id: dotsFace
        AodDotMatrixClock {
            running: root.running
        }
    }
    Component {
        id: analogFace
        AodShapeAnalogClock {
            running: root.running
        }
    }
    Component {
        id: almanacFace
        AodAlmanacClock {
            running: root.running
            notificationCount: root.notificationCount
        }
    }
    Component {
        id: petalFace
        AodPetalClock {
            running: root.running
        }
    }
    Component {
        id: lockFace
        AodLockClock {}
    }
    Component {
        id: infoFace
        AodInfoClock {
            running: root.running
        }
    }
}
