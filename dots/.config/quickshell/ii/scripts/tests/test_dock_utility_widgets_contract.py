"""Contracts for the dock utility widgets (modules/ii/dock/utilities)."""

from pathlib import Path
import json
import re
import unittest


ROOT = Path(__file__).resolve().parents[2]
UTIL = ROOT / "modules/ii/dock/utilities"
SETTINGS = ROOT / "modules/settings/configs/dockUtilities"
CATALOG = (UTIL / "DockUtilityCatalog.js").read_text()
DOCK_CONTENT = (ROOT / "modules/ii/dock/DockContent.qml").read_text()
EN = json.loads((ROOT / "translations/en_US.json").read_text())
PT = json.loads((ROOT / "translations/pt_BR.json").read_text())


def catalog_kinds():
    body = CATALOG.split("var kinds = [", 1)[1].split("];", 1)[0]
    kinds = []
    for block in re.findall(r"\{(.*?)\}", body, re.S):
        fields = dict(re.findall(r'(\w+):\s*"([^"]*)"', block))
        flags = dict(re.findall(r"(\w+):\s*(true|false)", block))
        fields.update({k: v == "true" for k, v in flags.items()})
        kinds.append(fields)
    return kinds


def qmldir_types(folder):
    text = (folder / "qmldir").read_text()
    return set(re.findall(r"^(\w+) 1\.0 \w+\.qml$", text, re.M))


class DockUtilityWidgetsContractTests(unittest.TestCase):
    def test_catalog_parses(self):
        self.assertGreater(len(catalog_kinds()), 0)

    def test_every_kind_has_its_files(self):
        for kind in catalog_kinds():
            name = kind["file"]
            self.assertTrue((UTIL / f"{name}Tile.qml").exists(), name)
            if kind.get("panel"):
                self.assertTrue((UTIL / f"{name}Panel.qml").exists(), name)
            if kind.get("settings"):
                self.assertTrue((SETTINGS / f"{name}Config.qml").exists(), name)

    def test_qmldir_lists_every_type(self):
        # Tiles load by URL: without a qmldir entry their base type is
        # "not a type" (the scanner never sees the folder).
        types = qmldir_types(UTIL)
        for path in UTIL.glob("*.qml"):
            self.assertIn(path.stem, types, path.name)
        settings_types = qmldir_types(SETTINGS)
        for name in ("DockUtilityCard", "UtilityConfigPage"):
            self.assertIn(name, settings_types)

    def test_tiles_extend_the_base(self):
        for kind in catalog_kinds():
            text = (UTIL / f"{kind['file']}Tile.qml").read_text()
            self.assertRegex(text, re.compile(r"^UtilityTile \{", re.M), kind["file"])

    def test_tiles_stay_sharp_under_the_lens(self):
        # The lens scales tiles up: natively rasterised glyphs and Canvas
        # shapes painted at base size turn to pixels. Tiles use the Tile*
        # components (curve-rendered text, oversized shapes) instead.
        forbidden = re.compile(r"^\s*(MaterialSymbol|StyledText|MaterialShape|MaterialShapeWrappedMaterialSymbol|ClockCardAction|ClockPlayButton)\s*\{", re.M)
        for kind in catalog_kinds():
            text = (UTIL / f"{kind['file']}Tile.qml").read_text()
            self.assertIsNone(forbidden.search(text), kind["file"])

    def test_no_borders_on_tiles_or_cards(self):
        files = [UTIL / f"{k['file']}Tile.qml" for k in catalog_kinds()]
        files.append(SETTINGS / "DockUtilityCard.qml")
        for path in files:
            self.assertNotIn("border.width", path.read_text(), path.name)

    def test_titles_are_translated(self):
        for kind in catalog_kinds():
            for key in (kind["title"], kind["description"]):
                self.assertIn(key, EN, key)
                self.assertIn(key, PT, key)

    def test_every_utility_has_a_shape_setting_and_a_picker(self):
        config = (ROOT / "modules/common/Config.qml").read_text().split("property JsonObject utilities: JsonObject {", 1)[1]
        types = qmldir_types(SETTINGS)
        for entry in catalog_kinds():
            name, kind = entry["file"], entry["kind"]
            tile = (UTIL / f"{name}Tile.qml").read_text()
            with self.subTest(kind=kind):
                self.assertTrue(entry["settings"])
                self.assertIn(name + "Config", types)
                self.assertIn("tile.widgetShape", tile)
                block = config.split(f"property JsonObject {kind}: JsonObject {{", 1)[1].split("}", 1)[0]
                self.assertIn("property string squareShape:", block)
                page = (SETTINGS / f"{name}Config.qml").read_text()
                self.assertIn(f'utilityKind: "{kind}"', page)

    def test_widget_pages_share_shape_and_color_settings(self):
        page = (SETTINGS / "UtilityConfigPage.qml").read_text()
        self.assertIn("Config.options.dock.utilities[root.utilityKind]", page)
        self.assertIn("ShapePicker {", page)
        self.assertIn("WidgetColorsSection {", page)
        self.assertIn("kind: root.nativeKind || root.utilityKind", page)
        for name, kind in (("DockLivePreviewConfig", "livePreview"), ("DockOverviewButtonConfig", "overview")):
            special = (SETTINGS.parent / "widgets" / f"{name}.qml").read_text()
            self.assertIn(f'"{kind}"', special)
        self.assertIn("WidgetColorScheme.availableSchemes", (SETTINGS / "WidgetColorsSection.qml").read_text())

    def test_populated_tiles_keep_the_shape(self):
        # Populated tiles replace their empty-state badge with different components.
        for name in ("Shelf", "Files", "Screenshots"):
            with self.subTest(tile=name):
                tile = (UTIL / f"{name}Tile.qml").read_text()
                thumbnails = re.findall(r"FileThumb\s*\{([^}]*)\}", tile)
                self.assertTrue(thumbnails)
                for thumbnail in thumbnails:
                    self.assertIn("shapeName: tile.widgetShape", thumbnail)
        thumb = (UTIL / "FileThumb.qml").read_text()
        self.assertIn("maskSource: silhouette", thumb)
        self.assertIn("shapeName: thumb.shapeName", thumb)
        favorites = (UTIL / "FavoritesTile.qml").read_text()
        self.assertIn("!tile.wide && tile.sites.length ? tile.widgetShape", favorites)
        self.assertIn("shapeName: tile.wide ? tile.widgetShape", favorites)
        for name, state in (("Timer", "active"), ("Pomodoro", "started")):
            with self.subTest(tile=name):
                tile = (UTIL / f"{name}Tile.qml").read_text()
                self.assertIn(f"shapeName: tile.{state} ? tile.widgetShape", tile)

    def test_native_shape_options_are_reachable_in_settings_and_edit_mode(self):
        pages = (SETTINGS.parent / "widgets/DockUtilitiesConfig.qml").read_text()
        editor = (UTIL.parent / "DockEditController.qml").read_text()
        config = (ROOT / "modules/common/Config.qml").read_text().split("property JsonObject widgetShapes: JsonObject {", 1)[1].split("}", 1)[0]
        for kind in ("media", "weather", "tasks", "sports", "phone", "pin", "trash", "stack", "livePreview"):
            with self.subTest(kind=kind):
                self.assertIn(f'property string {kind}: ""', config)
                if kind == "livePreview":
                    filename = "DockLivePreviewConfig.qml"
                    self.assertIn("widgetShapes.livePreview", (SETTINGS.parent / "widgets" / filename).read_text())
                else:
                    filename = kind.title() + "Config.qml"
                    self.assertIn(f'nativeKind: "{kind}"', (SETTINGS / filename).read_text())
                self.assertIn(filename, pages)
                self.assertIn(filename, editor)

    def test_dock_content_knows_the_type(self):
        self.assertIn('case "utility": return "DockUtilityWidget.qml";', DOCK_CONTENT)
        self.assertIn("root._utilitySlots(item)", DOCK_CONTENT)
        self.assertIn("_magnificationProfileForItem(root.flattenedItems[i])", DOCK_CONTENT)

    def test_local_preferences_protect_the_list(self):
        prefs = (ROOT / "modules/common/LocalPreferences.qml").read_text()
        self.assertIn('"dock.utilityWidgets"', prefs)
        helper = (ROOT / "scripts/presets_helper.py").read_text()
        self.assertIn('"utilityWidgets"', helper)


if __name__ == "__main__":
    unittest.main()
