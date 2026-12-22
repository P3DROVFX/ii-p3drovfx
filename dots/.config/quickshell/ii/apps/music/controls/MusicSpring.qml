import QtQuick
import qs.modules.common

// Hover motion of the covers: a soft spring that takes about a fifth of a second and barely
// passes its mark. Leaving halfway keeps the speed it had instead of starting over.
// `epsilon` is where it stops: lower it for values that move little, such as a scale.
SpringAnimation {
    readonly property real pace: 1 / Math.max(0.1, Appearance.animMultiplier)
    spring: 2.9 * pace * pace
    damping: 0.285 * pace
    epsilon: 0.002
}
