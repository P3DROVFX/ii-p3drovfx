#!/usr/bin/env python3
"""Load desktop widgets through their actual registry, without a running shell."""
from pathlib import Path
import re
import shutil

from run_neural_dashboard_tests import ROOT, build_modules as build_dashboard, run_tests

TEST = ROOT / "tests/neuralDesktop"
WIDGETS = "modules/ii/background/widgets"
SETTINGS = "modules/settings/configs/widgets"
COMMON = "modules/common/widgets"


def build_modules(tmp):
    sources = [ROOT / WIDGETS / "WidgetsRegistry.qml", ROOT / SETTINGS / "DesktopNeuralWidgetConfig.qml"]
    sources.extend((ROOT / WIDGETS).glob("*/Neural*Widget.qml"))
    sources.extend([ROOT / WIDGETS / "utility" / name for name in ["SearchActions.qml", "NeuralWaterCard.qml"]])
    module, singleton, real = build_dashboard(tmp, "".join(p.read_text() for p in sources))

    # Use the real per-widget defaults, with plain Qt objects in place of the
    # persistent JsonObjects. Tests never start processes or write shell state.
    source = (ROOT / "modules/common/Config.qml").read_text()
    sections = re.findall(r"property JsonObject (?:neural_\w+|water_reminder): JsonObject \{[^}]+\}", source)
    assert len(sections) == 19
    defaults = "\n".join(sections).replace("JsonObject", "QtObject")
    module("Quickshell", {"Quickshell": singleton('property var screens: []; function shellPath(path) { return path }')})
    module("Quickshell.Io", {
        "Process": "import QtQuick\nQtObject { property bool running; property var command; property QtObject stdout }",
        "StdioCollector": "import QtQuick\nQtObject { signal streamFinished(); property string text }",
    })
    module("qs.modules.common", {
        "Config": singleton("""
            property bool ready: true
            function countWidgetInstances(id) { return 0 }
            function updateWidgetPosition(id, x, y, monitor, lock) {}
            property QtObject widgets: QtObject {
                property bool enableShadows: false
                property bool enableInnerShadow: false
                %s
            }
            property var options: ({
                appearance: { sharpMode: false, transparency: { enable: false, popups: false } },
                bar: { tooltips: { enableTooltips: false } },
                background: { widgets: widgets, activeWidgets: [], wallpaperPath: "" },
                lock: { centerWidget: "", blur: {enable: false} },
                time: { firstDayOfWeek: 0, format: "hh:mm" }
            })
        """ % defaults),
        "PanelFamily": singleton("property bool touchFirst: false"),
        "Icons": singleton("""
            function getBluetoothDeviceMaterialSymbol(name) { return name.split("-").pop() }
        """),
    })
    module("qs.services", {
        "WidgetExtensionManager": singleton("""
            property bool ready: true
            signal extensionsChanged()
            function getRegistryEntries() { return [] }
        """),
        "Battery": singleton("property bool available: true; property int percent: 74; property bool isCharging: true"),
        "KdeConnectService": singleton("""
            property var activeDevice: ({reachable: true, charge: 65, isCharging: false})
            property string activeDeviceDisplayName: "Pixel 9"
        """),
        "EarbudsControlService": singleton("""
            function batteryInfo(d) {
                return { available: d?.battery != null, aggregate: d?.battery ?? null, components: d?.components ?? [] }
            }
        """),
        **{f.stem: f for f in (TEST / "services").glob("*.qml")},
    })
    module("qs.modules.common.functions", real("modules/common/functions", "WidgetPlacement"))
    module("qs.modules.common.widgets.widgetCanvas", real(COMMON + "/widgetCanvas", "AbstractWidget"))
    module("qs.modules.common.widgets", {
        **real(COMMON, "ResizeGrip StyledRectangularShadow ConfigSwitch"),
        "ContentPage": "import QtQuick.Layouts\nColumnLayout { property bool forceWidth }",
        "ContentSubsectionLabel": "import QtQuick\nText {}",
        "ConfigSelectionArray": "import QtQuick\nItem { property var options; property string currentValue; signal selected(string option) }",
        "ConfigSlider": "import QtQuick.Controls\nSlider { property string buttonIcon; property string text }",
        "ConfigSpinBox": "import QtQuick.Controls\nSpinBox { property string text; property string icon }",
        "ScrollAnimate": "import QtQuick\nItem {}",
        "HighlightOverlay": "import QtQuick\nRectangle {}",
        "StyledSwitch": "import QtQuick.Controls\nSwitch { property bool isPressed }",
        "MaterialShapeWrappedMaterialSymbol": "import QtQuick\nItem { property string text; property int shape; property int iconSize; property real padding; property real fill; property color color; property color colSymbol }",
    })
    module("qs.modules.settings.configs.widgets", real(SETTINGS,
        "DesktopNeuralWidgetConfig WidgetSizeSlider WidgetPlacementNote WidgetPageHeader DesktopWidgetVisualOptions"))
    folder = module("qs.modules.ii.background.widgets", real(WIDGETS,
        "WidgetsRegistry AbstractBackgroundWidget ExpressiveCardWidget NeuralCardWidget NeuralDesktopCard NeuralDashboardWidget"))
    shutil.copyfile(ROOT / WIDGETS / "WidgetDragMath.js", folder / "WidgetDragMath.js")
    for path, names in {
        "clock": "NeuralOrbitClockWidget NeuralHorizonClockWidget",
        "DateWidget": "CalendarWidgetData NeuralYearWidget NeuralAlmanacWidget",
        "bluetooth": "NeuralBatteriesWidget NeuralBluetoothWidget",
        "utility": "SearchActions NeuralWaterCard NeuralTideWidget NeuralHydrationWidget NeuralSearchWidget",
    }.items():
        module("qs.modules.ii.background.widgets." + path, real(WIDGETS + "/" + path, names))


if __name__ == "__main__":
    run_tests(build_modules, TEST)
