import QtQuick
import QtQuick.Layouts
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
    colBackgroundHover: lit ? Qt.lighter(root.pal.accent, 1.06) : Qt.rgba(root.pal.surface.r, root.pal.surface.g, root.pal.surface.b, 0.78)
    colRipple: Qt.rgba(root.pal.ink.r, root.pal.ink.g, root.pal.ink.b, 0.2)
    colBackgroundActive: colRipple
    customIconColor: lit ? root.pal.accentInk : root.pal.ink
}
