import QtQuick
import qs.music

// Shows its content with a short grow and fade, and takes it away the same way: the content
// only leaves the scene once it has faded out. For the play buttons that appear on hover.
Loader {
    id: root
    property bool shown: false
    property real reveal: shown ? 1 : 0
    Behavior on reveal {
        enabled: MusicStyle.animate
        MusicSpring {}
    }
    active: shown || reveal > 0.01
    enabled: shown
    opacity: Math.max(0, Math.min(1, reveal))
    scale: 0.5 + 0.5 * Math.max(0, reveal)
}
