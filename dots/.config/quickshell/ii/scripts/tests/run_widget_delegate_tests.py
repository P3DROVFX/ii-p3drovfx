#!/usr/bin/env python3
"""Exercise real WidgetDelegate + FadeLoader login, lock/unlock, Edit Mode, and preset lifecycle in Qt 6 offscreen."""

from pathlib import Path
import os
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]


def main():
    runner = (
        shutil.which("qmltestrunner6")
        or next(
            (str(p) for p in (Path("/usr/lib64/qt6/bin/qmltestrunner"), Path("/usr/lib/qt6/bin/qmltestrunner")) if p.exists()),
            None,
        )
        or shutil.which("qmltestrunner")
    )
    if not runner:
        raise SystemExit("Qt 6 qmltestrunner is required")

    with tempfile.TemporaryDirectory(prefix="ii-widget-delegate-") as directory:
        out = Path(directory)

        def put(rel, content):
            p = out / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(content, encoding="utf-8")
            return p

        # Copy real WidgetDelegate.qml and FadeLoader.qml (dropping only the
        # widget-subfolder scan imports that aren't needed in this isolated harness).
        wd_src = (ROOT / "modules/ii/background/widgets/WidgetDelegate.qml").read_text(encoding="utf-8")
        wd_src = re.sub(r"^import qs\.modules\.ii\.background\.widgets\.[A-Za-z0-9_]+\n", "", wd_src, flags=re.M)
        put("qs/modules/ii/background/widgets/WidgetDelegate.qml", wd_src)
        put(
            "qs/modules/common/widgets/FadeLoader.qml",
            (ROOT / "modules/common/widgets/FadeLoader.qml").read_text(encoding="utf-8"),
        )
        put(
            "qs/modules/ii/background/widgets/MissingWidgetPlaceholder.qml",
            "import QtQuick\nItem { property string widgetId; property real widgetX; property real widgetY }\n",
        )

        # Fake AbstractBackgroundWidget matching the real lifecycle + lockOpacity semantics.
        fake_abw_path = put(
            "fake_widgets/FakeAbw.qml",
            """import QtQuick
import qs
import qs.modules.common

Item {
    id: root
    property var widgetInstance: null
    property real screenWidth: 1920
    property real screenHeight: 1080
    property real scaledScreenWidth: 1920
    property real scaledScreenHeight: 1080
    property real wallpaperScale: 1.0
    property var widgetListModel: null
    property var widgetSizes: ({})
    property int widgetSizesVersion: 0
    property real staggerDelay: 0
    property bool paused: false
    property bool exiting: false
    property bool entryReady: true
    property bool entryDone: false
    property real entryProgress: 0
    Behavior on entryProgress {
        animation: Appearance.animation.elementMoveEnter.numberAnimation.createObject(root)
    }
    property real exitProgress: 1
    Behavior on exitProgress {
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(root)
    }
    onExitingChanged: {
        if (!root.exiting)
            root.exitProgress = 1;
        else if (!GlobalStates.presetHoldMotion)
            root.exitProgress = 0;
    }
    readonly property real lifecycleOpacity: root.entryProgress * root.exitProgress
    readonly property real lifecycleScale: (0.86 + 0.14 * root.entryProgress) * (0.82 + 0.18 * root.exitProgress)
    Timer {
        interval: Math.max(16, root.staggerDelay)
        running: !root.entryDone && root.entryReady && !GlobalStates.presetHoldMotion && root.widgetInstance !== null
        repeat: false
        onTriggered: {
            root.entryDone = true;
            root.entryProgress = 1;
        }
    }
    readonly property string monitorName: widgetInstance ? (widgetInstance.monitorName ?? "") : ""
    readonly property string lockBehavior: widgetInstance ? (widgetInstance.lockBehavior || "hide") : "hide"
    readonly property bool visibleWhenLocked: lockBehavior === "keep" || lockBehavior === "custom" || lockBehavior === "center" || lockBehavior === "lockOnly"
    readonly property bool editLockHere: GlobalStates.editLockLayout && (monitorName === "" || GlobalStates.editModeMonitor === monitorName)
    readonly property bool lockLookHere: GlobalStates.screenLocked || editLockHere
    readonly property bool lockLayoutActive: GlobalStates.lockScreenCentered || editLockHere
    readonly property real lockOpacity: {
        if (lockBehavior === "lockOnly") return lockLayoutActive ? 1 : 0;
        if (lockLayoutActive && !visibleWhenLocked) return 0;
        return 1;
    }
    opacity: lockOpacity
    Behavior on opacity {
        enabled: !root.exiting && root.entryProgress >= 1
        animation: Appearance.animation.elementMoveFast.numberAnimation.createObject(root)
    }
    scale: lifecycleScale
}
""",
        )

        # Fake ExpressiveCardWidget overriding `opacity` via `lockLookHere`.
        fake_card_path = put(
            "fake_widgets/FakeCard.qml",
            """import QtQuick
import "."

FakeAbw {
    id: root
    opacity: {
        if (root.lockBehavior === "lockOnly")
            return root.lockLookHere ? 1 : 0;
        if (root.lockLookHere && !root.visibleWhenLocked)
            return 0;
        return 1;
    }
}
""",
        )

        # Fake plain extension widget (no lifecycleOpacity / exiting).
        ext_dir = out / "ext_plain"
        ext_dir.mkdir(parents=True, exist_ok=True)
        put(
            "ext_plain/main.qml",
            """import QtQuick
Item {
    property var widgetInstance: null
    property string widgetExtensionId: ""
    property var widgetConfig: null
    property var widgetListModel: null
    property var widgetSizes: ({})
    property int widgetSizesVersion: 0
    property real staggerDelay: 0
    property real screenWidth: 1920
    property real screenHeight: 1080
    property real scaledScreenWidth: 1920
    property real scaledScreenHeight: 1080
    property real wallpaperScale: 1.0
}
""",
        )

        # Minimal singletons.
        put(
            "qs/GlobalStates.qml",
            """pragma Singleton
import QtQuick
QtObject {
    property bool screenLocked: false
    property bool lockScreenCentered: false
    property bool editLockLayout: false
    property string editModeMonitor: "DP-1"
    property bool presetHoldMotion: false
}
""",
        )
        put(
            "qs/modules/common/Appearance.qml",
            """pragma Singleton
import QtQuick
QtObject {
    property QtObject animation: QtObject {
        property QtObject elementMoveFast: QtObject {
            property int duration: 180
            property Component numberAnimation: Component {
                NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
            }
        }
        property QtObject elementMoveEnter: QtObject {
            property int duration: 240
            property Component numberAnimation: Component {
                NumberAnimation { duration: 240; easing.type: Easing.OutCubic }
            }
        }
    }
}
""",
        )
        put(
            "qs/modules/common/Config.qml",
            """pragma Singleton
import QtQuick
QtObject {
    property QtObject options: QtObject {
        property QtObject background: QtObject {
            property var activeWidgets: []
        }
    }
}
""",
        )
        put(
            "qs/modules/common/functions/WidgetPlacement.qml",
            """pragma Singleton
import QtQuick
QtObject {
    function findEntry(list, id) {
        if (!list) return null;
        for (let i = 0; i < list.length; i++)
            if (list[i].id === id) return list[i];
        return null;
    }
    function showsOn(entry, monitorName) {
        return entry !== null;
    }
    function resolveIn(list, id, monitorName, lockLook, sw, sh) {
        const e = findEntry(list, id);
        return e ? { x: e.x ?? 0, y: e.y ?? 0, scale: e.scale ?? 1.0 } : { x: 0, y: 0, scale: 1.0 };
    }
}
""",
        )
        put(
            "qs/modules/ii/background/widgets/WidgetsRegistry.qml",
            f"""pragma Singleton
import QtQuick
QtObject {{
    function getQmlPath(id) {{
        if (id === "fake_abw") return "file://{fake_abw_path}";
        if (id === "fake_card") return "file://{fake_card_path}";
        return "";
    }}
}}
""",
        )
        put(
            "qs/services/WidgetExtensionManager.qml",
            f"""pragma Singleton
import QtQuick
QtObject {{
    property var installedWidgets: ({{
        "plain": {{
            installedPath: "{ext_dir}",
            widgetJson: {{ component: "main.qml" }}
        }}
    }})
    property var widgetConfigs: ({{}})
}}
""",
        )

        # Synthesize qmldir files.
        put("qs/qmldir", "module qs\nsingleton GlobalStates 1.0 GlobalStates.qml\n")
        for folder in sorted((out / "qs").rglob("*")):
            if not folder.is_dir():
                continue
            entries = []
            for qml in sorted(folder.glob("*.qml")):
                singleton = "singleton " if "pragma Singleton" in qml.read_text(encoding="utf-8") else ""
                entries.append(f"{singleton}{qml.stem} 1.0 {qml.name}")
            if entries:
                put(str(folder.relative_to(out) / "qmldir"), "\n".join(entries) + "\n")

        put(
            "tests/tst_WidgetDelegateLifecycle.qml",
            (ROOT / "tests/background/tst_WidgetDelegateLifecycle.qml").read_text(encoding="utf-8"),
        )

        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software")
        result = subprocess.run(
            [runner, "-input", str(out / "tests"), "-import", str(out)],
            env=env,
            text=True,
            capture_output=True,
            timeout=45,
        )
        print(result.stdout, end="")
        print(result.stderr, end="")
        raise SystemExit(result.returncode)


if __name__ == "__main__":
    main()
