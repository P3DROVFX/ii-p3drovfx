import QtQuick
import QtQuick.Layouts
import qs.modules.common.functions
import qs.services
import qs.music

// Cover Now Playing: A large rounded-square control (prev/next, playlist/radio/save).
MusicButton {
    id: root
    required property var pal
    property bool tonal: true
    readonly property bool coverControl: true

    // A press takes width from the other controls of the row (as in the classic
    // transport): the pressed one grows by npPressGrow, the rest share the loss, so the
    // row keeps its width. Only the shift animates; the share follows resizes at once.
    readonly property var rowMates: {
        const kids = root.parent ? root.parent.children : [];
        const out = [];
        for (let i = 0; i < kids.length; i++)
            if (kids[i].coverControl && kids[i].visible) out.push(kids[i]);
        return out;
    }
    readonly property real share: {
        const n = Math.max(1, rowMates.length);
        const gap = root.parent?.spacing ?? 0;
        return Math.max(0, ((root.parent?.width ?? 0) - gap * (n - 1)) / n);
    }
    property real pressShift: {
        const n = rowMates.length;
        if (n < 2) return 0;
        if (root.down) return MusicStyle.npPressGrow;
        return rowMates.some(b => b !== root && b.down) ? -MusicStyle.npPressGrow / (n - 1) : 0;
    }
    Behavior on pressShift {
        enabled: MusicStyle.animate
        NumberAnimation {
            duration: MusicStyle.motionSmall.duration
            easing.type: MusicStyle.motionSmall.type
            easing.bezierCurve: MusicStyle.motionSmall.bezierCurve
        }
    }
    // Widths via stretch factors (∝ the target width), never preferred widths: those
    // would feed the row's implicit width back into `share` and loop the layout.
    Layout.fillWidth: true
    Layout.preferredWidth: 1
    Layout.horizontalStretchFactor: Math.max(1, Math.round((root.share + root.pressShift) * 100))
    stretch: true
    buttonRadius: MusicStyle.npCoverBtnRadius
    buttonRadiusPressed: MusicStyle.npCoverBtnRadiusPressed
    readonly property color baseHoverBg: tonal
        ? root.pal.tonal
        : Qt.rgba(root.pal.tonal.r, root.pal.tonal.g, root.pal.tonal.b, root.pal.dark ? 0.66 : 0.70)
    readonly property color baseActiveBg: tonal
        ? root.pal.tonal
        : Qt.rgba(root.pal.tonal.r, root.pal.tonal.g, root.pal.tonal.b, root.pal.dark ? 0.78 : 0.82)
    colBackground: tonal ? root.pal.tonal : root.pal.row
    colBackgroundHover: ColorUtils.mix(root.baseHoverBg, root.pal.tonalInk, 0.92)
    colBackgroundActive: ColorUtils.mix(root.baseActiveBg, root.pal.tonalInk, 0.88)
    colRipple: Qt.rgba(root.pal.tonalInk.r, root.pal.tonalInk.g, root.pal.tonalInk.b, 0.2)
    customContentColor: root.pal.tonalInk
    iconSize: MusicStyle.iconNormal
    Behavior on opacity {
        enabled: MusicStyle.animate
        NumberAnimation { duration: MusicStyle.motionFast.duration }
    }
}
