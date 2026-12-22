import QtQuick
import QtQuick.Layouts
import qs.modules.common.functions
import qs.services
import qs.music

// Cover Now Playing: A glass or accent round button in the page's scheme.
MusicIconButton {
    id: root
    required property var pal
    property bool lit: false
    size: MusicStyle.npToolbarButton
    iconPx: MusicStyle.iconMedium
    fillIcon: lit
    colBackground: lit ? root.pal.accent : root.pal.glass
    colBackgroundHover: lit
        ? ColorUtils.mix(root.pal.accent, root.pal.accentInk, 0.92)
        : Qt.rgba(root.pal.surface.r, root.pal.surface.g, root.pal.surface.b, 0.78)
    colBackgroundActive: lit
        ? ColorUtils.mix(root.pal.accent, root.pal.accentInk, 0.88)
        : ColorUtils.mix(Qt.rgba(root.pal.surface.r, root.pal.surface.g, root.pal.surface.b, 0.86), root.pal.ink, 0.88)
    colRipple: lit
        ? Qt.rgba(root.pal.accentInk.r, root.pal.accentInk.g, root.pal.accentInk.b, 0.2)
        : Qt.rgba(root.pal.ink.r, root.pal.ink.g, root.pal.ink.b, 0.2)
    customIconColor: lit ? root.pal.accentInk : root.pal.ink
}
