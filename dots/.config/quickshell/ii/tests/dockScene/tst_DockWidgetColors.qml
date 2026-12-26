import QtQuick
import QtTest
import qs.modules.common
import qs.modules.common.functions
import "dock/utilities"

TestCase {
    name: "DockWidgetColors"

    QtObject {
        id: settings
        property string scheme: ""
        property real backgroundOpacity: 1
        property list<var> overrides: []
    }
    DockWidgetColors { id: defaults; kind: "" }
    DockWidgetColors { id: media; kind: "media" }
    DockWidgetColors { id: shelf; kind: "shelf" }

    property var previous
    property var previousColors
    function initTestCase() {
        previous = Config.options;
        previousColors = Appearance.colors;
        Config.options = {dock: {widgetColors: settings}};
    }
    function cleanupTestCase() {
        Config.options = previous;
        Appearance.colors = previousColors;
    }
    function init() {
        Appearance.colors = previousColors;
        shelf.hasCard = true;
        settings.overrides = [];
        defaults.save("", 1);
    }

    function test_overrides_and_inheritance() {
        defaults.save("expressive_tertiary", 0.65);
        compare(media.scheme, "expressive_tertiary");
        compare(shelf.backgroundOpacity, 0.65);
        media.save("", 0.3);
        media.save("", 0.4);
        compare(settings.overrides.length, 1);
        verify(!media.themed);
        defaults.save("hero_primary", 0.8);
        compare(media.backgroundOpacity, 0.4);
        compare(shelf.scheme, "hero_primary");
        shelf.save("expressive_secondary", 1);
        media.inheritDefaults();
        compare(media.scheme, "hero_primary");
        compare(media.backgroundOpacity, 0.8);
        compare(shelf.scheme, "expressive_secondary");
        compare(settings.overrides.length, 1);
    }

    function test_default_surface_data() {
        return [
            {tag: "dark", base: "#151320", fill: "#5f586d", ink: "#eeeaf5"},
            {tag: "light", base: "#fffbff", fill: "#b8b0c0", ink: "#201c26"},
            {tag: "similar tones", base: "#777777", fill: "#787878", ink: "#818181"}
        ];
    }

    function test_default_surface(data) {
        for (const alpha of [1, 0.35, 0.1]) {
            const fill = Qt.color(data.fill);
            Appearance.colors = Object.assign({}, previousColors, {
                colLayer0Base: data.base, colOnSurface: data.ink,
                colSurfaceContainerHighest: Qt.rgba(fill.r, fill.g, fill.b, alpha)
            });
            for (const hasCard of [true, false]) {
                shelf.hasCard = hasCard;
                for (const opacity of [1, 0.6, 0.2, 0]) {
                    defaults.save("default", opacity);
                    const card = shelf.card("red");
                    const plate = shelf.plate("red");
                    fuzzyCompare(card.a, 0.35 * opacity, 0.001);
                    fuzzyCompare(plate.a, alpha * opacity, 0.001);
                    const behind = hasCard ? Qt.tint(data.base, card) : Qt.color(data.base);
                    verify(ColorUtils.contrastRatio(shelf.text, behind) >= 4.5);
                    verify(ColorUtils.contrastRatio(shelf.ink("red"), Qt.tint(behind, plate)) >= 4.5);
                    compare(shelf.ink("red").a, 1);
                }
            }
        }
    }

    function test_alpha_preserves_original_transparency() {
        const original = Qt.rgba(0.2, 0.4, 0.6, 0.5);
        compare(shelf.card(original), original);
        defaults.save("", 0.5);
        fuzzyCompare(shelf.card(original).a, 0.25, 0.001);
        fuzzyCompare(shelf.plate(original).a, 0.25, 0.001);
        compare(shelf.ink(original), original);
        shelf.save("", 0);
        compare(shelf.card(original).a, 0);
    }
}
