#!/usr/bin/env python3
"""Run Cheatsheet KeyChipTypography tests against the real CheatsheetKeybindsCategory.qml."""
from pathlib import Path
import os
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
TEST = ROOT / "tests/cheatsheet/tst_KeyChipTypography.qml"


def find_runner() -> str:
    runner = shutil.which("qmltestrunner6") or next((str(p) for p in (
        Path("/usr/lib64/qt6/bin/qmltestrunner"),
        Path("/usr/lib/qt6/bin/qmltestrunner"),
    ) if p.exists()), None) or shutil.which("qmltestrunner")
    if not runner:
        raise SystemExit("Qt 6 qmltestrunner is required")
    return runner


def build_modules(tmp: Path) -> None:
    common = tmp / "qs/modules/common"
    common.mkdir(parents=True)
    (common / "qmldir").write_text(
        "module qs.modules.common\n"
        "singleton Appearance 1.0 Appearance.qml\n"
        "singleton Config 1.0 Config.qml\n"
    )
    (common / "Appearance.qml").write_text("""pragma Singleton
import QtQuick
QtObject {
    property QtObject colors: QtObject {
        property color colLayer4: "#2b2a2a"
        property color colOnSurface: "#e6e1e1"
        property color colSurfaceContainerLow: "#1c1b1c"
        property color colPrimary: "#cbc4cb"
        property color colOnPrimary: "#322f34"
        property color colPrimaryContainer: "#2d2a2f"
        property color colOnPrimaryContainer: "#bcb6bc"
        property color colOutlineVariant: "#49464a"
    }
    property QtObject rounding: QtObject {
        property int small: 8
        property int large: 16
    }
    property QtObject animationCurves: QtObject {
        property list<real> emphasized: [0.2, 0.0, 0.0, 1.0, 1, 1]
    }
    property QtObject font: QtObject {
        property QtObject family: QtObject {
            property string title: "Google Sans Flex"
            property string iconNerd: "JetBrainsMono Nerd Font"
            property string monospace: "Noto Sans Mono"
        }
        property QtObject pixelSize: QtObject {
            property int smaller: 12
            property int normal: 16
            property int title: 20
        }
    }
}
""")
    (common / "Config.qml").write_text("""pragma Singleton
import QtQuick
QtObject {
    property QtObject options: QtObject {
        property QtObject cheatsheet: QtObject {
            property string superKey: "\\ue7d9"
            property bool splitButtons: false
            property QtObject fontSize: QtObject {
                property int key: 13
                property int comment: 12
            }
        }
    }
}
""")

    widgets = common / "widgets"
    widgets.mkdir(parents=True)
    (widgets / "qmldir").write_text(
        "module qs.modules.common.widgets\n"
        "StyledText 1.0 StyledText.qml\n"
        "MaterialShape 1.0 MaterialShape.qml\n"
        "MaterialSymbol 1.0 MaterialSymbol.qml\n"
    )
    (widgets / "StyledText.qml").write_text("import QtQuick\nText { renderType: Text.QtRendering }\n")
    (widgets / "MaterialShape.qml").write_text(
        "import QtQuick\nRectangle { property string shapeString: ''; property real implicitSize: 32; implicitWidth: implicitSize; implicitHeight: implicitSize }\n"
    )
    (widgets / "MaterialSymbol.qml").write_text(
        "import QtQuick\nText { property real iconSize: 16; property real fill: 0 }\n"
    )

    cheatsheet = tmp / "qs/modules/ii/cheatsheet"
    cheatsheet.mkdir(parents=True)
    (cheatsheet / "qmldir").write_text(
        "module qs.modules.ii.cheatsheet\n"
        "CheatsheetKeybindsCategory 1.0 CheatsheetKeybindsCategory.qml\n"
    )
    shutil.copyfile(
        ROOT / "modules/ii/cheatsheet/CheatsheetKeybindsCategory.qml",
        cheatsheet / "CheatsheetKeybindsCategory.qml",
    )


def main() -> None:
    runner = find_runner()
    with tempfile.TemporaryDirectory(prefix="ii-cheatsheet-keychip-") as directory:
        tmp = Path(directory)
        build_modules(tmp)
        env = os.environ.copy()
        env.update({
            "QT_QPA_PLATFORM": "offscreen",
            "QT_QUICK_BACKEND": "software",
            "QT_QPA_PLATFORMTHEME": "",
            "DBUS_SESSION_BUS_ADDRESS": "",
            "QT_LINUX_ACCESSIBILITY_ALWAYS_ON": "0",
            "XDG_CACHE_HOME": str(tmp / "cache"),
        })
        subprocess.run([runner, "-import", str(tmp), "-input", str(TEST)], env=env, check=True)


if __name__ == "__main__":
    main()
