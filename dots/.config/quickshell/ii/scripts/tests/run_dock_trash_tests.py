#!/usr/bin/env python3
"""Run the dock's trash button, icon and menu offscreen, with a trash of its own.

The trash service, the popup base and the tooltip are doubles: no file on this
computer is listed, moved or deleted.
"""
from pathlib import Path
import os
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
QT = Path('/usr/lib64/qt6/bin')


def main():
    with tempfile.TemporaryDirectory(prefix='ii-dock-trash-') as directory:
        tmp = Path(directory)

        def module(name, files):
            path = tmp / name.replace('.', '/')
            path.mkdir(parents=True, exist_ok=True)
            entries = ['module ' + name]
            for filename, body in files.items():
                (path / (filename + '.qml')).write_text(body)
                entries.append(('singleton ' if 'pragma Singleton' in body else '') + filename + ' 1.0 ' + filename + '.qml')
            (path / 'qmldir').write_text('\n'.join(entries) + '\n')

        def singleton(body):
            return 'pragma Singleton\nimport QtQuick\nQtObject {\n' + body + '\n}'

        module('Quickshell', {'Quickshell': singleton('')})
        module('qs', {'GlobalStates': singleton('property bool editMode: false')})
        module('qs.modules.common', {
            'Appearance': singleton('''property bool reducedMotion: false
property real animMultiplier: 0.3
property var colors: ({colPrimaryContainer: "#0075dd", colSurfaceContainerHigh: "#002a54", colSurfaceContainerHighest: "#003566"})
property var m3colors: ({m3primaryFixed: "#d5e3ff", m3primaryFixedDim: "#a7c8ff", m3onPrimaryFixed: "#001b3c", m3onPrimaryFixedVariant: "#004689"})
property Component _color: Component { ColorAnimation { duration: 1 } }
property var animation: ({elementMove: {duration: 60}, elementMoveFast: {duration: 40, colorAnimation: _color}})
property var sizes: ({dockButtonSize: 48})'''),
            'Config': singleton('property var options: ({})')})
        module('qs.modules.common.functions', {
            'ColorUtils': singleton('function mix(a, b, p) { a = Qt.color(a); b = Qt.color(b); return Qt.rgba(p * a.r + (1 - p) * b.r, p * a.g + (1 - p) * b.g, p * a.b + (1 - p) * b.b, 1); }')})
        module('qs.modules.common.widgets', {
            'MaterialShape': 'import QtQuick\nRectangle { enum Shape { Circle }\nproperty var shape; property var shapeMap: ({}) }',
            'MaterialSymbol': 'import QtQuick\nText { property real iconSize: 10; property real fill: 0 }'})
        module('qs.services', {
            'Translation': singleton('function tr(text) { return text; }'),
            'TrashService': singleton('''property int count: 0
property bool emptying: false
property var calls: []
function open() { calls = calls.concat("open"); }
function empty() { calls = calls.concat("empty"); }
function refresh() {}''')})

        source = ROOT / 'modules/ii/dock'
        dock = tmp / 'dock'
        (dock / 'widgets').mkdir(parents=True)
        shutil.copytree(source / 'utilities', dock / 'utilities')
        shutil.copy(source / 'DockTrashButton.qml', dock)
        for name in ('DockTrashIcon', 'DockTrashContextMenu', 'DockAttentionAnimation'):
            shutil.copy(source / f'widgets/{name}.qml', dock / 'widgets')
        (dock / 'widgets/DockContextMenuBase.qml').write_text('''import QtQuick
Item {
    property var anchorItem
    property var geometryItem
    property string menuId
    property string headerText
    property string headerSubtitle
    property string headerSymbol
    property Component headerIcon
    property var menuGroups
    property bool menuOpen: false
    property bool active: menuOpen
    signal actionTriggered(string actionId)
    function open() { menuOpen = true }
    function close() {}
}''')
        (dock / 'widgets/DockTooltip.qml').write_text(
            'import QtQuick\nItem { property var parentItem; property string text; property bool showTooltip; property real tooltipOffset }')

        tests = tmp / 'tst_DockTrash.qml'
        shutil.copy(ROOT / 'tests/dockTrash/tst_DockTrash.qml', tests)
        env = dict(os.environ, QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software')
        binary = str(QT / 'qmltestrunner') if (QT / 'qmltestrunner').exists() else shutil.which('qmltestrunner')
        return subprocess.run([binary, '-input', str(tests), '-import', str(tmp)], env=env).returncode


if __name__ == '__main__':
    raise SystemExit(main())
