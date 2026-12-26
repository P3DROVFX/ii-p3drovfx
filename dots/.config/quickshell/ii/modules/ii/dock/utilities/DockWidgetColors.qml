import QtQuick
import qs.modules.common
import qs.modules.common.functions
import qs.services

// One resolver for a widget, its preview and its settings. The empty kind is
// the dock-wide default. A widget override owns its scheme and opacity together.
QtObject {
    id: colors

    required property string kind
    readonly property var settings: Config.options?.dock?.widgetColors
    readonly property var custom: kind ? (settings?.overrides ?? []).find(entry => entry.kind === kind) : null
    property string scheme: custom?.scheme ?? settings?.scheme ?? ""
    property bool hasCard: true
    readonly property real backgroundOpacity: Math.max(0, Math.min(1, custom?.backgroundOpacity ?? settings?.backgroundOpacity ?? 1))
    // Liquid Glass: every surface turns see-through and every widget takes one ink, tinted
    // by its scheme when it has one. Previews of the schemes themselves turn it off.
    property bool glass: Appearance.dockGlassWidgets === true
    readonly property bool hasScheme: scheme.length > 0
    readonly property bool themed: glass || hasScheme
    readonly property bool neutral: scheme === "default" || (glass && !hasScheme)
    readonly property color surface: glass
        ? ColorUtils.applyAlpha(neutral ? Appearance.dockGlassBase : WidgetColorScheme.getCardBgColor(scheme), Appearance.dockGlassTint)
        : hasScheme ? WidgetColorScheme.getCardBgColor(scheme) : "transparent"
    readonly property color text: !themed ? "transparent" : neutral
        ? readable(cardBackdrop, Appearance.colors.colOnSurface)
        : glass ? readable(cardBackdrop, WidgetColorScheme.getTextColorOnBg(scheme)) : WidgetColorScheme.getTextColorOnBg(scheme)
    readonly property color accent: !themed ? "transparent" : hasScheme ? WidgetColorScheme.getAccentColor(scheme) : Appearance.colors.colPrimary
    readonly property color accentText: !themed ? "transparent" : hasScheme ? WidgetColorScheme.getOnAccentColor(scheme) : Appearance.colors.colOnPrimary
    // Desktop highlights can be opaque foreground colors. The dock's neutral
    // plate is a second surface, with the shell's content alpha already applied.
    // Without a card the plate is the widget's own surface, the same glass as the cards beside it.
    readonly property color highlight: !themed ? "transparent" : glass ? (hasCard ? ColorUtils.applyAlpha(text, 0.14) : surface) : neutral
        ? Appearance.colors.colSurfaceContainerHighest : WidgetColorScheme.getHighlightCircleColor(scheme)
    readonly property color highlightText: !themed ? "transparent" : readable(
        Qt.tint(cardBackdrop, tint(highlight)),
        glass ? text : neutral ? Appearance.colors.colOnSurface : WidgetColorScheme.getHighlightTextColor(scheme))
    readonly property color muted: !themed ? "transparent" : glass ? ColorUtils.applyAlpha(text, 0.72) : WidgetColorScheme.getSubtextColorOnBg(scheme)

    // The tray's base tone is the reference behind translucent layers. There
    // is no wallpaper sampling, and the user's opacity is applied only once.
    readonly property color cardBackdrop: !themed ? "transparent" : hasCard
        ? Qt.tint(Appearance.colors.colLayer0Base, tint(surface)) : Appearance.colors.colLayer0Base

    function readable(background: color, preferred: color): color {
        return ColorUtils.mostReadable(background, [preferred, Appearance.colors.colOnSurface,
            Appearance.colors.colLayer0Base, "#ffffff", "#000000"]);
    }

    // Only tint painted backgrounds. Keep glyphs, photos, masks and values intact.
    function tint(fill: color): color {
        return backgroundOpacity === 1 ? fill : Qt.rgba(fill.r, fill.g, fill.b, fill.a * backgroundOpacity);
    }
    function card(original: color): color {
        return tint(themed ? surface : original);
    }
    function plate(original: color): color {
        return tint(themed ? highlight : original);
    }
    function ink(original: color): color {
        return themed ? highlightText : original;
    }

    function save(name, alpha) {
        if (!kind) {
            settings.scheme = name;
            settings.backgroundOpacity = alpha;
            return;
        }
        const entries = Array.from(settings.overrides).filter(entry => entry.kind !== kind);
        entries.push({ kind: kind, scheme: name, backgroundOpacity: alpha });
        settings.overrides = entries;
    }
    function inheritDefaults() {
        settings.overrides = Array.from(settings.overrides).filter(entry => entry.kind !== kind);
    }
}
