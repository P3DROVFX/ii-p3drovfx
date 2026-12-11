#!/usr/bin/env python3
"""Exercise real DepthCutoutLayer + DepthWallpaperCopy pixel compositing & overview gating in Qt 6 offscreen OpenGL."""

from pathlib import Path
import os
import shutil
import struct
import subprocess
import tempfile
import zlib

ROOT = Path(__file__).resolve().parents[2]


def make_solid_png(w: int, h: int, r: int, g: int, b: int, a: int = 255) -> bytes:
    """Create a valid RGBA PNG."""
    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    ihdr = struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)
    raw = b"".join(b"\x00" + bytes([r, g, b, a]) * w for _ in range(h))
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", ihdr)
        + chunk(b"IDAT", zlib.compress(raw))
        + chunk(b"IEND", b"")
    )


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

    with tempfile.TemporaryDirectory(prefix="ii-depth-cutout-") as directory:
        out = Path(directory)

        def put(rel, content):
            p = out / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            if isinstance(content, bytes):
                p.write_bytes(content)
            else:
                p.write_text(content, encoding="utf-8")
            return p

        wall_png = put("wall.png", make_solid_png(16, 16, 32, 64, 210, 255))
        cutout_png = put("cutout.png", make_solid_png(16, 16, 0, 255, 0, 255))

        # Copy real depth QML and shader files.
        for rel in (
            "modules/ii/background/depth/DepthCutoutLayer.qml",
            "modules/ii/background/depth/DepthWallpaperCopy.qml",
            "modules/ii/background/depth/DepthPlaneChain.qml",
        ):
            put("qs/" + rel, (ROOT / rel).read_text(encoding="utf-8"))
        for shader in (
            "modules/ii/background/shaders/depthCutoutMask.frag.qsb",
            "modules/ii/background/shaders/depthWallpaperCopyMask.frag.qsb",
        ):
            put("qs/" + shader, (ROOT / shader).read_bytes())

        # Minimal stubs for components/singletons read by DepthCutoutLayer & DepthWallpaperCopy.
        put(
            "qs/modules/ii/background/blur/BarGradientOverlay.qml",
            """import QtQuick
Item {
    property var sourceItem: null
    property bool lockLook: false
    property real screenWidth: 0
    property real screenHeight: 0
}
""",
        )
        put(
            "qs/GlobalStates.qml",
            """pragma Singleton
import QtQuick
QtObject {
    property bool screenLocked: false
    property bool barOpen: true
    function lockLookFor(screenName) { return screenLocked; }
}
""",
        )
        put(
            "qs/services/DepthEffect.qml",
            r"""pragma Singleton
import QtQuick
QtObject {
    property var planes: ({})
    property var cutouts: ({})
    function cleanPath(p) { return String(p ?? "").replace(/^file:\/\//, ""); }
    function want(screen, path) {}
    function cutoutFor(path) { return cutouts["m\n" + cleanPath(path)] ?? null; }
}
""",
        )
        put(
            "qs/modules/common/Appearance.qml",
            """pragma Singleton
import QtQuick
QtObject {
    property real animMultiplier: 0.25
    property bool compositorBlurOff: false
    property bool backgroundWidgetsTranslucent: false
    property real backgroundWidgetsIgnoreAlpha: 0.42
    property var desktopGlassScreens: ({})
    property QtObject colors: QtObject { property color colLayer0: "#141313" }
    property QtObject sizes: QtObject { property int barHeight: 40; property int verticalBarWidth: 44 }
}
""",
        )
        put(
            "qs/modules/common/BarPlacement.qml",
            """pragma Singleton
import QtQuick
QtObject {
    property bool vertical: false
    property bool bottom: false
}
""",
        )
        put(
            "qs/modules/common/Config.qml",
            """pragma Singleton
import QtQuick
QtObject {
    property QtObject options: QtObject {
        property QtObject appearance: QtObject {
            property QtObject liquidGlass: QtObject { property bool enable: false }
        }
        property QtObject background: QtObject {
            property bool useWallpaperEngine: false
            property QtObject depthEffect: QtObject { property bool outline: false }
        }
        property QtObject bar: QtObject {
            property int barBackgroundStyle: 1
            property bool transparentGlow: false
        }
        property QtObject lock: QtObject {
            property QtObject blur: QtObject { property bool enable: false }
            property QtObject desaturate: QtObject { property bool enable: false }
            property QtObject colorWash: QtObject { property bool enable: false }
        }
    }
}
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

        test_src = (ROOT / "tests/background/tst_DepthCutoutCopy.qml").read_text(encoding="utf-8")
        test_src = test_src.replace('property string testWallPngPath: ""', f'property string testWallPngPath: "{wall_png}"')
        test_src = test_src.replace('property string testCutoutPngPath: ""', f'property string testCutoutPngPath: "{cutout_png}"')
        put("tests/tst_DepthCutoutCopy.qml", test_src)

        env = dict(os.environ, QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="rhi", QSG_RHI_BACKEND="opengl")
        result = subprocess.run(
            [runner, "-input", str(out / "tests"), "-import", str(out)],
            env=env,
            text=True,
            capture_output=True,
            timeout=60,
        )
        print(result.stdout, end="")
        print(result.stderr, end="")
        raise SystemExit(result.returncode)


if __name__ == "__main__":
    main()
