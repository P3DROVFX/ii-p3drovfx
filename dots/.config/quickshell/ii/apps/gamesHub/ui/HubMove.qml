import QtQuick
import qs.modules.common

/// A movement of the shell, by its name there: elementMove, elementMoveFast, elementMoveEnter…
NumberAnimation {
    property var motion: Appearance.animation.elementMoveFast
    duration: motion.duration
    easing.type: motion.type
    easing.bezierCurve: motion.bezierCurve
}
