import QtQuick
import qs.modules.common.widgets
import qs.music

// StyledText forces `variableAxes.wght = 450`, which silently overrides every
// `font.weight` on a variable font. MusicText maps the weight to one of the few
// shared axes objects in MusicStyle (one font face each) so 650/700/800 render.
// Display titles pass `axes: MusicStyle.axesHero` / `axesNowPlaying`.
// The weight is latched in a handler: a binding on font.weight that writes
// font.variableAxes would loop (changing the axes re-emits fontChanged).
StyledText {
    id: root
    property var axes: null
    property var autoAxes: MusicStyle.axesTable[0]
    shouldUseNumberFont: false
    color: MusicStyle.colOnBackground
    linkColor: MusicStyle.colPrimary
    font.family: MusicStyle.fontMain
    font.variableAxes: axes ?? autoAxes
    function syncAxes() {
        const next = MusicStyle.axesFor(font.weight);
        if (next !== autoAxes) autoAxes = next;
    }
    // While the item is being built the font changes inside the evaluation of that very binding.
    property bool built: false
    onFontChanged: if (built) syncAxes()
    Component.onCompleted: {
        built = true;
        syncAxes();
    }
}
