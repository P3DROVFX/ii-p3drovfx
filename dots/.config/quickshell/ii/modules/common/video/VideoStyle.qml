pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import qs.modules.common

Singleton {
    id: root

    // Surfaces (opaque overlays sit on video and must never drop below 0.94 alpha)
    readonly property color colBackground: Appearance.colors.colLayer0
    readonly property color colBar: overlay(Appearance.colors.colLayer1)
    readonly property color colBarHover: overlay(Appearance.colors.colLayer1Hover)
    readonly property color colPill: overlay(Appearance.m3colors.m3surfaceContainerHigh)
    readonly property color colField: overlay(Appearance.m3colors.m3surfaceContainerHighest)
    readonly property color colFieldHover: overlay(Appearance.colors.colSurfaceContainerHighestHover)
    readonly property color colLetterbox: overlay(Appearance.m3colors.m3scrim)

    // Content & Accents
    readonly property color colText: Appearance.colors.colOnSurface
    readonly property color colSubtext: Appearance.colors.colOnSurfaceVariant
    readonly property color colPrimary: Appearance.colors.colPrimary
    readonly property color colPrimaryHover: Appearance.colors.colPrimaryHover
    readonly property color colPrimaryActive: Appearance.colors.colPrimaryActive
    readonly property color colOnPrimary: Appearance.colors.colOnPrimary
    readonly property color colPrimaryContainer: Appearance.colors.colPrimaryContainer
    readonly property color colPrimaryContainerHover: Appearance.colors.colPrimaryContainerHover
    readonly property color colPrimaryContainerActive: Appearance.colors.colPrimaryContainerActive
    readonly property color colOnPrimaryContainer: Appearance.colors.colOnPrimaryContainer
    readonly property color colSecondaryContainer: Appearance.colors.colSecondaryContainer
    readonly property color colSecondaryContainerHover: Appearance.colors.colSecondaryContainerHover
    readonly property color colSecondaryContainerActive: Appearance.colors.colSecondaryContainerActive
    readonly property color colOnSecondaryContainer: Appearance.colors.colOnSecondaryContainer
    readonly property color colTertiary: Appearance.colors.colTertiary
    readonly property color colOnTertiary: Appearance.colors.colOnTertiary
    readonly property color colTertiaryContainer: Appearance.colors.colTertiaryContainer
    readonly property color colOnTertiaryContainer: Appearance.colors.colOnTertiaryContainer
    readonly property color colError: Appearance.colors.colError
    readonly property color colOnError: Appearance.colors.colOnError
    readonly property color colErrorContainer: Appearance.colors.colErrorContainer
    readonly property color colOnErrorContainer: Appearance.colors.colOnErrorContainer

    // Subtle track colors derived from theme tokens
    readonly property color colTrack: colField
    readonly property color colCardTrack: mix(colText, colField, 0.24)
    readonly property color colBuffered: mix(colText, colField, 0.28)
    readonly property color colPlainHover: alpha(colText, 0.12)
    readonly property color colPlainActive: alpha(colText, 0.20)
    readonly property color colFocusFill: alpha(colText, 0.16)

    // Radii
    readonly property real roundingScale: Appearance.rounding.scale
    readonly property real radiusSmall: Appearance.rounding.small
    readonly property real radiusNormal: Appearance.rounding.normal
    readonly property real radiusLarge: Appearance.rounding.large
    readonly property real radiusVeryLarge: Appearance.rounding.verylarge
    readonly property real radiusFull: Appearance.rounding.full

    function pill(h: real): real {
        return roundingScale === 0 ? 0 : Math.min(h / 2, radiusFull);
    }

    function activeSquare(h: real): real {
        return roundingScale === 0 ? 0 : Math.min(h * 0.30, radiusVeryLarge);
    }

    // Motion
    readonly property bool reducedMotion: Appearance.reducedMotion
    readonly property var motionFast: Appearance.animation.elementMoveFast
    readonly property var motionDefault: Appearance.animation.elementMove
    readonly property int durationFast: reducedMotion ? 0 : motionFast.duration
    readonly property int durationDefault: reducedMotion ? 0 : motionDefault.duration
    readonly property var curveFast: motionFast.bezierCurve
    readonly property var curveDefault: motionDefault.bezierCurve
    readonly property int durationSmall: reducedMotion ? 0 : Appearance.animation.elementMoveSmall.duration
    readonly property var curveSmall: Appearance.animation.elementMoveSmall.bezierCurve
    // Pages, menus and sheets: in slowly, out quickly.
    readonly property int durationEnter: reducedMotion ? 0 : Appearance.animation.elementMoveEnter.duration
    readonly property var curveEnter: Appearance.animation.elementMoveEnter.bezierCurve
    readonly property int durationExit: reducedMotion ? 0 : Appearance.animation.elementMoveExit.duration
    readonly property var curveExit: Appearance.animation.elementMoveExit.bezierCurve
    readonly property real pageShift: 24

    // Fixed font axes objects: at most 4 (each distinct axes object costs ~4 MB font face)
    readonly property string family: Appearance.font.family.main
    readonly property var axesText: ({ "wght": 550, "wdth": 100, "ROND": 100 })
    readonly property var axesStrong: ({ "wght": 680, "wdth": 100, "ROND": 100 })
    readonly property var axesTitle: ({ "wght": 800, "wdth": 116, "ROND": 100 })
    readonly property var axesDigits: ({ "wght": 760, "wdth": 40, "ROND": 100 })

    // Sizes
    readonly property int iconButtonSize: 44
    readonly property int compactBarHeight: 68

    function overlay(c: color): color {
        return Qt.rgba(c.r, c.g, c.b, 1.0);
    }

    function mix(a: color, b: color, share: real): color {
        const s = Math.max(0, Math.min(1, share));
        return Qt.rgba(
            a.r * s + b.r * (1 - s),
            a.g * s + b.g * (1 - s),
            a.b * s + b.b * (1 - s),
            a.a * s + b.a * (1 - s)
        );
    }

    function alpha(c: color, a: real): color {
        return Qt.rgba(c.r, c.g, c.b, a);
    }

    function formatTime(s: real, withHours: bool): string {
        if (!isFinite(s) || s < 0)
            s = 0;
        const total = Math.floor(s);
        const hrs = Math.floor(total / 3600);
        const mins = Math.floor((total % 3600) / 60);
        const secs = total % 60;
        const secStr = secs < 10 ? "0" + secs : String(secs);
        if (withHours || hrs > 0) {
            const minStr = mins < 10 ? "0" + mins : String(mins);
            return hrs + ":" + minStr + ":" + secStr;
        }
        return mins + ":" + secStr;
    }

    function languageName(code: string): string {
        const raw = String(code || "").trim();
        if (!raw)
            return "";
        const low = raw.toLowerCase();
        const base = low.split(/[-_]/)[0];
        const map3 = {
            por: "pt", eng: "en", spa: "es", fre: "fr", fra: "fr",
            ger: "de", deu: "de", ita: "it", jpn: "ja", kor: "ko",
            chi: "zh", zho: "zh", rus: "ru", ara: "ar", hin: "hi",
            dut: "nl", nld: "nl", pol: "pl", tur: "tr", swe: "sv",
            nor: "no", nob: "no", nno: "no", dan: "da", fin: "fi",
            ces: "cs", cze: "cs", hun: "hu", ron: "ro", rum: "ro",
            ukr: "uk", ell: "el", gre: "el", heb: "he", tha: "th",
            vie: "vi", ind: "id", cat: "ca", hrv: "hr", slk: "sk",
            slo: "sk", bul: "bg", srp: "sr", slv: "sl", lit: "lt",
            lav: "lv", est: "et", fas: "fa", per: "fa", fil: "fil"
        };
        const lookup = map3[base] || low;
        let name = "";
        try {
            const loc = Qt.locale(lookup);
            if (loc && loc.nativeLanguageName)
                name = String(loc.nativeLanguageName).trim();
        } catch (e) {}
        if (!name && base !== lookup) {
            try {
                const loc2 = Qt.locale(base);
                if (loc2 && loc2.nativeLanguageName)
                    name = String(loc2.nativeLanguageName).trim();
            } catch (e) {}
        }
        if (!name)
            name = raw;
        return name.charAt(0).toUpperCase() + name.slice(1);
    }
}
