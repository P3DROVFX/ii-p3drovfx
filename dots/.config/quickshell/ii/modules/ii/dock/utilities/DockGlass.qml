import QtQuick
import qs.modules.common

/**
 * The lit edge of a glass surface in the dock, laid over the surface's own fill: a thin
 * line that brightens where it faces the light and a soft glow inside it. The refraction is
 * the compositor's (Hyprglass) and belongs to the whole dock; this is lit from the same side, and
 * "Refracted light border" and "Splay" in Settings move both.
 * A rounded rectangle by default; with `plate`, the outline of that opaque texture.
 */
Loader {
    id: root

    property real radius: 0
    property bool shown: true
    property Item plate: null

    anchors.fill: parent
    active: root.shown && Appearance.dockGlassWidgets === true
    sourceComponent: ShaderEffect {
        readonly property var plate: root.plate
        readonly property vector2d resolution: Qt.vector2d(width, height)
        readonly property real cornerRadius: root.radius
        readonly property real edgeLight: Appearance.dockGlassEdgeLight
        readonly property real splay: Appearance.dockGlassSplay
        fragmentShader: Qt.resolvedUrl(root.plate ? "../../../common/dock/shaders/plateLight.frag.qsb" : "shaders/tileLight.frag.qsb")
    }
}
