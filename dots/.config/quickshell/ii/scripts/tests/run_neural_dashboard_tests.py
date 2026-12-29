#!/usr/bin/env python3
"""Exercise the real dashboard delegates and Neural controls without a shell."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
TEST = ROOT / "tests/neuralDashboard"
GRID = "modules/common/quickToggles/androidStyle"
QT = Path("/usr/lib64/qt6/bin")


def build_modules(tmp, extra_sources=""):
    def module(name, files):
        base = tmp / name.replace(".", "/")
        base.mkdir(parents=True, exist_ok=True)
        qmldir = base / "qmldir"
        lines = qmldir.read_text().splitlines() if qmldir.exists() else ["module " + name]
        for key, body in files.items():
            if isinstance(body, Path):
                body = body.read_text()
            (base / (key + ".qml")).write_text(body)
            prefix = "singleton " if "pragma Singleton" in body else ""
            entry = f"{prefix}{key} 1.0 {key}.qml"
            if entry not in lines:
                lines.append(entry)
        qmldir.write_text("\n".join(lines) + "\n")
        return base

    def singleton(body):
        return "pragma Singleton\nimport QtQuick\nQtObject {\n" + body + "\n}"

    def real(folder, types):
        return {name: ROOT / (folder + "/" + name + ".qml") for name in types.split()}

    module("Quickshell", {"Singleton": "import QtQuick\nItem {}"})
    module("qs", {"GlobalStates": singleton("""
        property bool sidebarRightOpen: true
        property bool editLockLayout: false
        property bool screenLocked: false
        property bool lockScreenCentered: false
        property bool presetHoldMotion: false
        property bool workspaceRestoreInProgress: false
        property string editModeMonitor: ""
        property var editDrawerReveals: ({})
        property string editDrawerDropScreen: ""
        function openSettingsPage(page, section, tab) { lastOpened = tab }
        function openSearchPanel(panel, query, prefix) { lastOpened = panel }
        function toggleSearchOnly() { lastOpened = "search" }
        property string lastOpened: ""
        function openClockApp(tab) { lastOpened = tab }
        function openMusicApp() { lastOpened = "music" }
        function openTimetableAt(date) { lastOpened = Qt.formatDate(date, "yyyy-MM-dd") }
        function openWeatherApp() { lastOpened = "weather" }
        function openMonitorApp(page) { lastOpened = page }
    """)})
    module("qs.modules.common", {
        "Config": singleton("""
            property var options: ({
                appearance: { sharpMode: false }, bar: { tooltips: { enableTooltips: false } },
                time: { firstDayOfWeek: 0, format: "hh:mm" }
            })
        """),
        "Appearance": TEST / "TestAppearance.qml",
        **real("modules/common", "WeatherIcons"),
    })
    module("qs.modules.common.functions", real("modules/common/functions", "ColorUtils StringUtils"))
    widgets = module("qs.modules.common.widgets", real("modules/common/widgets",
        "StyledText MaterialSymbol RippleButton GroupPosition StyledToolTip StyledToolTipContent "
        "CachedShapeCanvas MaterialShape NeuralCard NeuralGroup NeuralOrbit NeuralButton "
        "NeuralHoverHandler NeuralSurface NeuralPill"))
    for name in ["GroupLayout.js", "ShapeMorphCache.js", "shaders/neural.frag.qsb"]:
        (widgets / name).parent.mkdir(exist_ok=True)
        shutil.copyfile(ROOT / "modules/common/widgets" / name, widgets / name)
    shapes = module("qs.modules.common.widgets.shapes", real("modules/common/widgets/shapes", "ShapeCanvas"))
    for f in (ROOT / "modules/common/widgets/shapes").rglob("*.js"):
        dest = shapes / f.relative_to(ROOT / "modules/common/widgets/shapes")
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(f, dest)

    grid = module("qs." + GRID.replace("/", "."), real(GRID,
        "AndroidToggleDelegateChooser AndroidWidgetTileBase EditableQuickToggleItem QuickToggleResizeHandle QuickToggleTrayPreview"))
    for name in ("QuickToggleResize.js", "QuickToggleCatalog.js"):
        shutil.copyfile(ROOT / (GRID + '/' + name), grid / name)
    for name in ("calendar", "media", "weather", "sports", "battery", "resources", "neural"):
        source = ROOT / (GRID + '/' + name)
        files = {p.stem: p for p in source.glob("*.qml")} if name == "neural" else {}
        if name == "resources":
            files = real(GRID + "/resources", "ResourceMetricRequests")
        path = module("qs." + GRID.replace("/", ".") + "." + name, files or {"Placeholder": "import QtQuick\nItem {}"})
        for js in source.glob("*.js"):
            shutil.copyfile(js, path / js.name)
    weather = tmp / "qs/modules/ii/background/widgets/weather"
    weather.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(ROOT / "modules/ii/background/widgets/weather/WeatherMood.js", weather / "WeatherMood.js")

    data = json.loads((ROOT / "translations/pt_BR.json").read_text())
    sources = extra_sources + "".join(p.read_text() for p in (ROOT / (GRID + '/neural')).glob("*.qml"))
    phrases = {k: v for k, v in data.items() if k in sources}
    services = {
        "Translation": singleton("""
            property string languageCode: "en_US"
            property var table: (%s)
            function tr(key) { return languageCode === "pt_BR" ? table[key] ?? key : key }
        """ % json.dumps(phrases)),
        "DateTime": singleton("""
            property var clock: ({ date: new Date(2026, 11, 28, 16, 37) })
            property string time: "16:37"
            property string hours: "16"
            property string minutes: "37"
            property string meridiem: ""
            property real minuteProgress: 37 / 60
            property real hourProgress: (4 + 37/60) / 12
            property string dayNameShort: "Mon"
            property string shortDate: "28/12"
            property string longDate: "Monday, Dec 28"
        """),
        "AlarmService": singleton('function nextAlarm(date) { return { at: new Date(2026, 11, 29, 7, 30) } }'),
        "CoverArt": singleton('function source(url) { return url }'),
    }
    services.update({p.stem: p for p in (TEST / "services").glob("*.qml")})
    module("qs.services", services)
    return module, singleton, real


def run_tests(build, test):
    with tempfile.TemporaryDirectory(prefix="ii-neural-") as tmp:
        build(Path(tmp))
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                   QSG_RENDER_LOOP="basic", QT_QUICK_CONTROLS_STYLE="Basic", QT_FORCE_STDERR_LOGGING="1")
        env.pop("DISPLAY", None)
        env.pop("WAYLAND_DISPLAY", None)
        env.pop("WAYLAND_SOCKET", None)
        env.pop("QT_QPA_PLATFORMTHEME", None)
        subprocess.run([str(QT / "qmltestrunner"), "-import", tmp, "-input", str(test), "-o", "-,txt"],
                       env=env, check=True)


if __name__ == "__main__":
    run_tests(build_modules, TEST)
