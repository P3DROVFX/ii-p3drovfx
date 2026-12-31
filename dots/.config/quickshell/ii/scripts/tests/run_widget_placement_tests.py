"""Run widget placement regressions without starting a shell or reading user config."""
from pathlib import Path
import os
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def prepare_startup_tests(out):
    module = out / 'WidgetTest'
    module.mkdir()
    widgets = ROOT / 'modules/ii/background/widgets'
    # Keep the real manager, catalogue and list<var> semantics. Stand in for
    # the shell services so neither user file is opened or written.
    stubs = {
        'GlobalStates': 'property bool presetHoldMotion: false',
        'Appearance': 'property real animMultiplier: 1',
        'Translation': 'function tr(s) { return s }',
        'WidgetExtensionManager': 'property bool ready: false; signal extensionsChanged()',
        'Persistent': '''property bool ready: false
            property QtObject states: QtObject {
                property QtObject background: QtObject { property bool widgetsMigrated: false }
            }''',
        'Config': '''property bool ready: false
            function migrateWidgetLockBehavior() {}
            property QtObject options: QtObject {
                property QtObject background: QtObject {
                    property list<var> activeWidgets: []
                    property var widgets: ({media: {enable: true, style: "circular"},
                                            weather: {enable: false}, date: {enable: false}})
                }
            }''',
    }
    for name, body in stubs.items():
        (module / f'{name}.qml').write_text('pragma Singleton\nimport QtQuick\nQtObject {\n' + body + '\n}')
    for name in ('WidgetStateManager', 'WidgetsRegistry'):
        source = (widgets / f'{name}.qml').read_text()
        source = '\n'.join(line for line in source.splitlines()
                           if line.startswith('import qs.modules.common.functions')
                           or not line.startswith(('import qs', 'import Quickshell')))
        source = source.replace('Singleton {', 'Item {').replace('CF.WidgetPlacement.widgetSizes', '({})')
        (module / f'{name}.qml').write_text(source)
    (module / 'qmldir').write_text(
        'module WidgetTest\nWidgetStateManager 1.0 WidgetStateManager.qml\n'
        + ''.join(f'singleton {name} 1.0 {name}.qml\n' for name in [*stubs, 'WidgetsRegistry'])
    )


def main():
    runner = shutil.which('qmltestrunner6') or next((str(p) for p in (
        Path('/usr/lib64/qt6/bin/qmltestrunner'),
        Path('/usr/lib/qt6/bin/qmltestrunner'),
    ) if p.exists()), None) or shutil.which('qmltestrunner')
    if not runner:
        raise SystemExit('Qt 6 qmltestrunner is required')
    with tempfile.TemporaryDirectory(prefix='ii-widget-placement-') as directory:
        out = Path(directory)
        module = out / 'qs/modules/common/functions'
        module.mkdir(parents=True)
        # Quickshell's plugin is executable-only. Substitute its object base,
        # as in run_widget_tint_smoke.py; all placement functions stay unchanged.
        source = (ROOT / 'modules/common/functions/WidgetPlacement.qml').read_text()
        # Simulate a screen for writers that only receive a connector name.
        source = (source.replace('import qs.modules.common\n', 'import WidgetTest\n')
                  .replace('Quickshell.screens', '[{name: "test", width: 1920, height: 1080}, {name: "eDP-1", width: 1707, height: 1067}]')
                  .replace('import Quickshell\n', 'import QtQuick\n')
                  .replace('Singleton {', 'QtObject {'))
        (module / 'WidgetPlacement.qml').write_text(source)
        (module / 'qmldir').write_text(
            'module qs.modules.common.functions\nsingleton WidgetPlacement 1.0 WidgetPlacement.qml\n'
        )
        prepare_startup_tests(out)
        for name in ('WidgetPlacement', 'WidgetStartup'):
            shutil.copy(ROOT / f'tests/background/tst_{name}.qml', out)
        env = dict(os.environ, QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software')
        result = subprocess.run([
            runner, '-input', str(out),
            '-import', str(out),
        ], env=env, timeout=30)
        raise SystemExit(result.returncode)


if __name__ == '__main__':
    main()
