import qs.modules.common
import QtQuick

StyledText {
    id: root
    property real iconSize: Appearance?.font.pixelSize.small ?? 16
    property real fill: 0
    // Keep the font on a complete outlined or filled glyph. Fractional FILL
    // values during animation can drop internal paths in Qt's variable-font
    // renderer after a parent scale transform.
    readonly property real truncatedFill: root.fill >= 0.5 ? 1 : 0
    // Weight and grade are steps, never animated: each distinct value opens a
    // face of the font. A caller that moves them with `fill` keys them on
    // truncatedFill, so all three change on the same frame.
    property int weight: 400
    property int grade: 0
    // The optical size snaps to Material's four standard sizes: every distinct value opens a
    // new face of the font (an mmap of the whole file), and icon sizes animate.
    readonly property int opticalSize: root.iconSize < 22 ? 20 : root.iconSize < 32 ? 24 : root.iconSize < 44 ? 40 : 48

    // True while this symbol or any ancestor is scaled or rotated (popup scale
    // multiplier, rotating shapes). The binding reads every ancestor's
    // scale/rotation/parent, so it follows animations and reparenting.
    readonly property bool transformed: {
        for (let p = root; p; p = p.parent) {
            if (Math.abs(p.scale - 1) > 0.001 || p.rotation % 360 !== 0)
                return true;
        }
        return false;
    }

    // NativeRendering gives the crispest glyph at its real size, but rasterizes
    // before transforms: a scale stretches that bitmap into jagged steps.
    // CurveRendering evaluates the outline at the final on-screen size, so it is
    // used only under a transform — untransformed its small-size antialiasing
    // wobbles. QtRendering's distance field drops contours from filled glyphs
    // (`devices`, `settings`), so it is never used here.
    renderType: root.transformed ? Text.CurveRendering : Text.NativeRendering
    antialiasing: true
    smooth: true
    horizontalAlignment: Text.AlignHCenter

    font {
        hintingPreference: Font.PreferNoHinting
        family: Appearance?.font.family.iconMaterial ?? "Material Symbols Rounded"
        pixelSize: iconSize
        weight: Font.Normal
        // GRAD only when set, so every symbol that leaves it alone keeps the
        // face it has always had.
        variableAxes: root.grade !== 0 ? ({
                "FILL": parseFloat(root.truncatedFill),
                "wght": root.weight,
                "GRAD": root.grade,
                "opsz": root.opticalSize
            }) : ({
                "FILL": parseFloat(root.truncatedFill),
                "wght": root.weight,
                "opsz": root.opticalSize
            })
    }

    Behavior on fill {
        NumberAnimation {
            duration: Appearance?.animation.elementMoveFast.duration ?? 200
            easing.type: Appearance?.animation.elementMoveFast.type ?? Easing.BezierSpline
            easing.bezierCurve: Appearance?.animation.elementMoveFast.bezierCurve ?? [0.34, 0.80, 0.34, 1.00, 1, 1]
        }
    }
}

