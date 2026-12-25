#!/usr/bin/env python3
"""Loads qs.video singletons and VideoMpris in offscreen Quickshell with a temp symlink root and XDG dirs."""

from concurrent.futures import ThreadPoolExecutor
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
APPS = HERE.parents[1]
WORK_QML = Path.home() / ".cache/ii-video-work/qml"


def _write_mpv_stub(qml_root: Path) -> None:
    mod = qml_root / "MpvPlayer"
    mod.mkdir(parents=True, exist_ok=True)
    (mod / "qmldir").write_text(
        "module MpvPlayer\nMprisPlayer 1.0 MprisPlayer.qml\nIdleGuard 1.0 IdleGuard.qml\n",
        encoding="utf-8",
    )
    (mod / "MprisPlayer.qml").write_text(
        """import QtQuick
QtObject {
    property bool enabled: false
    property string serviceSuffix: "ii-video"
    property string identity: "ii Video"
    property string desktopEntry: "ii-video"
    property string playbackStatus: "Stopped"
    property string title: ""
    property string artUrl: ""
    property string url: ""
    property double length: 0
    property double position: 0
    property var engine: null
    property double volume: 1
    property double rate: 1
    property string loopStatus: "None"
    property bool shuffle: false
    property bool canGoNext: false
    property bool canGoPrevious: false
    property bool canSeek: false
    function emitSeeked(pos) {}
    signal raiseRequested()
    signal quitRequested()
    signal playRequested()
    signal pauseRequested()
    signal playPauseRequested()
    signal stopRequested()
    signal nextRequested()
    signal previousRequested()
    signal seekRequested(double offset)
    signal setPositionRequested(double position)
    signal volumeRequested(double volume)
    signal rateRequested(double rate)
    signal loopStatusRequested(string status)
    signal shuffleRequested(bool shuffle)
    signal openUriRequested(string uri)
}
""",
        encoding="utf-8",
    )
    (mod / "IdleGuard.qml").write_text(
        """import QtQuick
QtObject {
    property bool active: false
    property string reason: "Video playback"
    property bool held: false
    property string method: ""
}
""",
        encoding="utf-8",
    )


def _write_fake_plugin_script(path: Path, body: str) -> Path:
    path.write_text("#!/usr/bin/env bash\n" + body + "\n", encoding="utf-8")
    path.chmod(0o755)
    return path


def _run_setup_scenario(name: str, script_body: str, copy_mpv: bool, expected_substrs: list[str], forbidden_substrs: list[str] | None = None, timeout: int = 20) -> tuple[str, bool, str]:
    forbidden_substrs = forbidden_substrs or []
    with tempfile.TemporaryDirectory(prefix=f"ii-video-setup-{name}-") as tmp:
        root = Path(tmp)
        for item in ("scripts", "services", "modules", "translations", "assets", "GlobalStates.qml", "video"):
            src = APPS / item
            if src.exists():
                (root / item).symlink_to(src)

        state_dir = root / "state"
        config_dir = root / "config"
        cache_dir = root / "cache"
        runtime_dir = root / "runtime"
        home_dir = root / "home"
        imp_dir = root / "imp"
        for d in (
            state_dir / "quickshell/user/generated",
            config_dir / "illogical-impulse",
            cache_dir,
            runtime_dir,
            home_dir,
            imp_dir,
        ):
            d.mkdir(parents=True, exist_ok=True)
        (state_dir / "quickshell/user/generated/colors.json").write_text("{}")
        (config_dir / "illogical-impulse/config.json").write_text(json.dumps({"language": {"ui": "en_US"}}))

        if copy_mpv and (WORK_QML / "MpvPlayer").is_dir():
            shutil.copytree(WORK_QML / "MpvPlayer", imp_dir / "MpvPlayer")

        fake_script = _write_fake_plugin_script(root / "fake-plugin.sh", script_body)
        (root / "test_setup.qml").write_text(
            """import QtQuick
import Quickshell
import qs.modules.common.video

Item {
    id: root
    property bool sawPreparing: false
    property bool sawMpvBackend: false
    property bool sawQtBackend: false
    property string firstBackend: ""
    property string scenario: Quickshell.env("SETUP_SCENARIO")

    VideoPlayer {
        id: vp
        anchors.fill: parent
        active: true
        preferredBackend: "auto"
        onPreparingChanged: {
            if (vp.preparing) {
                root.sawPreparing = true;
                console.log("EVENT sawPreparing=true state=" + VideoEngineSetup.state);
            }
        }
        onEngineReady: {
            const b = vp.engine ? vp.engine.backendName : "";
            if (!root.firstBackend)
                root.firstBackend = b;
            if (b === "libmpv")
                root.sawMpvBackend = true;
            if (b === "QtMultimedia")
                root.sawQtBackend = true;
            console.log("EVENT engineReady=" + b + " state=" + VideoEngineSetup.state + " err=" + VideoEngineSetup.error + " origin=" + VideoEngineSetup.origin);
            if (root.scenario === "ready" || root.scenario === "cannot_load" || root.scenario === "offline" || root.scenario === "slow_over_6s") {
                finish();
            } else if (root.scenario === "installs_late") {
                if (b === "libmpv" || b === "QtMultimedia")
                    finish();
            }
        }
    }

    Connections {
        target: VideoEngineSetup
        function onStateChanged() {
            console.log("EVENT setupState=" + VideoEngineSetup.state + " err=" + VideoEngineSetup.error + " origin=" + VideoEngineSetup.origin);
        }
    }

    function finish() {
        console.log("RESULT scenario=" + root.scenario
            + " state=" + VideoEngineSetup.state
            + " error=" + VideoEngineSetup.error
            + " origin=" + VideoEngineSetup.origin
            + " sawPreparing=" + root.sawPreparing
            + " firstBackend=" + root.firstBackend
            + " sawMpv=" + root.sawMpvBackend
            + " sawQt=" + root.sawQtBackend);
        Qt.quit();
    }

    Timer {
        interval: 12000
        running: true
        onTriggered: {
            console.log("EVENT timeout");
            finish();
        }
    }
}
""",
            encoding="utf-8",
        )
        env = {
            **os.environ,
            "II_SANDBOX": "1",
            "QT_QPA_PLATFORM": "offscreen",
            "QS_NO_RELOAD_POPUP": "1",
            "QT_LOGGING_RULES": "qml.debug=true",
            "HOME": str(home_dir),
            "XDG_STATE_HOME": str(state_dir),
            "XDG_CONFIG_HOME": str(config_dir),
            "XDG_CACHE_HOME": str(cache_dir),
            "XDG_RUNTIME_DIR": str(runtime_dir),
            "QML_IMPORT_PATH": str(imp_dir),
            "II_VIDEO_PLUGIN_SCRIPT": str(fake_script),
            "SRC_MPV": str(WORK_QML / "MpvPlayer"),
            "DST_MPV": str(imp_dir / "MpvPlayer"),
            "SETUP_SCENARIO": name,
        }
        p = subprocess.run(
            ["qs", "-p", str(root / "test_setup.qml")],
            env=env,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            timeout=timeout,
        )
        out = p.stdout
        missing = [s for s in expected_substrs if s not in out]
        bad = [s for s in forbidden_substrs if s in out]
        ok = not missing and not bad
        detail = ""
        if not ok:
            detail = f"missing={missing} forbidden={bad}\n" + "\n".join(
                l for l in out.splitlines() if any(k in l for k in ("EVENT", "RESULT", "ERROR", "WARN", "MpvPlayer"))
            )
        return name, ok, detail


def _run_setup_tests() -> bool:
    has_real_mpv = (WORK_QML / "MpvPlayer").is_dir()
    scenarios = [
        (
            "ready",
            'echo \'{"state":"ok","origin":"prebuilt","dir":"/fake/MpvPlayer"}\'',
            True,
            ["state=ready", "origin=prebuilt", "firstBackend=libmpv"] if has_real_mpv else ["state=ready", "origin=prebuilt"],
            ["sawPreparing=true"],
        ),
        (
            "installs_late",
            '''if [[ "${1:-}" == "status" ]]; then
  echo '{"state":"missing","origin":"","dir":""}'
  exit 0
fi
sleep 1.5
cp -r "$SRC_MPV" "$DST_MPV"
echo '{"ok":true,"state":"ok","origin":"prebuilt","dir":"'"$DST_MPV"'"}'
''',
            False,
            ["sawPreparing=true", "state=ready", "firstBackend=libmpv", "sawMpv=true"] if has_real_mpv else ["sawPreparing=true", "state=ready"],
            [],
        ),
        (
            # Installed, but this process cannot load it: the video still plays, with QtMultimedia.
            "cannot_load",
            'echo \'{"state":"ok","origin":"prebuilt","dir":"/fake/MpvPlayer"}\'',
            False,
            ["state=ready", "firstBackend=QtMultimedia", "sawQt=true"],
            ["Binding loop"],
        ),
        (
            "offline",
            '''if [[ "${1:-}" == "status" ]]; then
  echo '{"state":"missing","origin":"","dir":""}'
  exit 0
fi
echo '{"ok":false,"state":"missing","error":"offline"}'
''',
            False,
            ["state=unavailable", "error=offline", "firstBackend=QtMultimedia", "sawQt=true"],
            [],
        ),
        (
            "slow_over_6s",
            '''if [[ "${1:-}" == "status" ]]; then
  echo '{"state":"missing","origin":"","dir":""}'
  exit 0
fi
sleep 8
echo '{"ok":true,"state":"ok","origin":"prebuilt","dir":"/fake/MpvPlayer"}'
''',
            False,
            ["sawPreparing=true", "state=installing", "firstBackend=QtMultimedia", "sawQt=true"],
            [],
        ),
    ]
    all_ok = True
    with ThreadPoolExecutor(max_workers=4) as ex:
        futs = [ex.submit(_run_setup_scenario, s[0], s[1], s[2], s[3], s[4]) for s in scenarios]
        for fut in futs:
            name, ok, detail = fut.result()
            if ok:
                print(f"PASS setup:{name}")
            else:
                print(f"FAIL setup:{name} {detail}")
                all_ok = False
    return all_ok


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="ii-video-qmltest-") as tmp:
        root = Path(tmp)
        for name in ("scripts", "services", "modules", "translations", "assets", "GlobalStates.qml", "video"):
            src = APPS / name
            if src.exists():
                (root / name).symlink_to(src)
        shutil.copyfile(HERE / "test_qml.qml", root / "test_qml.qml")

        state_dir = root / "state"
        config_dir = root / "config"
        cache_dir = root / "cache"
        runtime_dir = root / "runtime"
        home_dir = root / "home"
        videos_dir = home_dir / "Videos"
        playlists_dir = state_dir / "quickshell/user/apps/video-playlists"
        for d in (
            state_dir / "quickshell/user/generated",
            config_dir / "illogical-impulse",
            cache_dir,
            runtime_dir,
            videos_dir,
            playlists_dir,
        ):
            d.mkdir(parents=True, exist_ok=True)
        (state_dir / "quickshell/user/generated/colors.json").write_text("{}")
        (config_dir / "illogical-impulse/config.json").write_text(json.dumps({"language": {"ui": "en_US"}}))
        (config_dir / "user-dirs.dirs").write_text(f'XDG_VIDEOS_DIR="{videos_dir}"\n')

        # Tiny dummy video files for library scan / release / filter tests
        (videos_dir / "ep1.mp4").write_bytes(b"0" * 64)
        (videos_dir / "ep2.mp4").write_bytes(b"0" * 64)
        (videos_dir / "ep3.mp4").write_bytes(b"0" * 64)

        # Saved playlist to test readPlaylist / loadPlaylist preserving title & duration
        (playlists_dir / "favs.m3u8").write_text(
            f"#EXTM3U\n#EXTINF:321,Custom Pilot\n{videos_dir / 'ep1.mp4'}\n",
            encoding="utf-8",
        )

        # Safe and unsafe open request files for takeOpenRequest
        good_open = runtime_dir / "ii-video-open.good"
        good_open.write_bytes(f"{videos_dir / 'ep1.mp4'}\0{videos_dir / 'ep2.mp4'}\0".encode("utf-8"))
        bad_open_prefix = runtime_dir / "not-open.txt"
        bad_open_prefix.write_bytes(b"/tmp/evil.mp4\0")
        bad_open_dir = root / "ii-video-open.outside"
        bad_open_dir.write_bytes(b"/tmp/evil2.mp4\0")

        if (WORK_QML / "MpvPlayer").is_dir():
            qml_import_path = str(WORK_QML)
            mpv_mode = "real"
        else:
            stub_root = root / "stub_qml"
            _write_mpv_stub(stub_root)
            qml_import_path = str(stub_root)
            mpv_mode = "stub"

        env = {
            **os.environ,
            "II_SANDBOX": "1",
            "QT_QPA_PLATFORM": "offscreen",
            "QS_NO_RELOAD_POPUP": "1",
            "QT_LOGGING_RULES": "qml.debug=true",
            "HOME": str(home_dir),
            "XDG_STATE_HOME": str(state_dir),
            "XDG_CONFIG_HOME": str(config_dir),
            "XDG_CACHE_HOME": str(cache_dir),
            "XDG_RUNTIME_DIR": str(runtime_dir),
            "QML_IMPORT_PATH": qml_import_path,
            "TEST_GOOD_OPEN": str(good_open),
            "TEST_BAD_PREFIX": str(bad_open_prefix),
            "TEST_BAD_DIR": str(bad_open_dir),
            "TEST_VIDEOS_DIR": str(videos_dir),
        }
        p = subprocess.run(
            ["qs", "-p", str(root / "test_qml.qml")],
            env=env,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            timeout=30,
        )
        print(f"[MpvPlayer={mpv_mode}]")
        print(p.stdout)

        settings_file = state_dir / "quickshell/user/apps/video.json"
        history_file = state_dir / "quickshell/user/apps/video-history.json"
        ok = True
        if settings_file.is_file():
            sdata = json.loads(settings_file.read_text())
            if sdata.get("volume") == 65 and sdata.get("resume") == "ask" and "muted" not in sdata:
                print("PASS video.json persisted sparsely")
            else:
                print(f"FAIL video.json unexpected: {sdata}")
                ok = False
        else:
            print(f"FAIL video.json not created at {settings_file}")
            ok = False

        if history_file.is_file():
            hdata = json.loads(history_file.read_text())
            items = hdata.get("items", [])
            has_ep1 = any(it.get("path") == "/tmp/ep1.mp4" and it.get("pos") == 240 for it in items)
            has_sync_quit = any(it.get("path") == "/tmp/sync-before-quit.mp4" and it.get("pos") == 180 for it in items)
            has_stripped = any("lang=en" in it.get("path", "") or "example.com/stripped.mp4" in it.get("path", "") for it in items)
            has_clean_url = any(it.get("path") == "https://example.com/clean.mp4" for it in items)
            if has_ep1 and has_sync_quit and not has_stripped and has_clean_url:
                print("PASS video-history.json persisted synchronously with URL filtering")
            else:
                print(f"FAIL video-history.json unexpected: {hdata}")
                ok = False
        else:
            print(f"FAIL video-history.json not created at {history_file}")
            ok = False

        # Give execDetached rm a moment to unlink good_open
        for _ in range(20):
            if not good_open.exists():
                break
            time.sleep(0.05)
        if not good_open.exists():
            print("PASS good open request removed")
        else:
            print("FAIL good open request still exists")
            ok = False
        if bad_open_prefix.exists() and bad_open_dir.exists():
            print("PASS unsafe open requests left untouched")
        else:
            print("FAIL unsafe open request was removed")
            ok = False

        if "FAIL " in p.stdout or "SUMMARY" not in p.stdout:
            ok = False
        if not _run_home_shell_button_test():
            ok = False
        if not _run_setup_tests():
            ok = False
        return 0 if ok else 1


def _run_home_shell_button_test() -> bool:
    """Build real HomeShell with a stub hostWindow and click every top button."""
    with tempfile.TemporaryDirectory(prefix="ii-video-home-btns-") as tmp:
        root = Path(tmp)
        for item in ("scripts", "services", "modules", "translations", "assets", "GlobalStates.qml", "video"):
            src = APPS / item
            if src.exists():
                (root / item).symlink_to(src)
        state_dir = root / "state"
        config_dir = root / "config"
        cache_dir = root / "cache"
        runtime_dir = root / "runtime"
        home_dir = root / "home"
        for d in (
            state_dir / "quickshell/user/generated",
            config_dir / "illogical-impulse",
            cache_dir,
            runtime_dir,
            home_dir,
        ):
            d.mkdir(parents=True, exist_ok=True)
        (state_dir / "quickshell/user/generated/colors.json").write_text("{}")
        (config_dir / "illogical-impulse/config.json").write_text(json.dumps({"language": {"ui": "en_US"}}))

        (root / "test_home_btns.qml").write_text(
            """import QtQuick
import QtQuick.Controls
import Quickshell
import qs.video.home

ShellRoot {
    id: testRoot

    property var calls: []
    property var stubWindow: QtObject {
        function pickFile() { testRoot.calls.push("pickFile"); }
        function pickFolder(addToLib) { testRoot.calls.push("pickFolder:" + Boolean(addToLib)); }
        function openUrlSheet() { testRoot.calls.push("openUrlSheet"); }
        function pickPlaylistFile() { testRoot.calls.push("pickPlaylistFile"); }
        function close() { testRoot.calls.push("close"); }
    }

    function findButtons(item, out) {
        if (!item)
            return;
        if (item.clicked && item.iconName !== undefined)
            out.push(item);
        else if (item.clicked && item.tooltipText === undefined && item.iconName === undefined && item.implicitWidth === item.implicitHeight && item.implicitWidth >= 38 && item.implicitWidth <= 44)
            out.push(item);
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++)
            findButtons(kids[i], out);
    }

    function findTopBar(item) {
        if (!item)
            return null;
        if (item.openFileRequested && item.openFolderRequested && item.openUrlRequested && item.closeRequested)
            return item;
        const kids = item.children || [];
        for (let i = 0; i < kids.length; i++) {
            const f = findTopBar(kids[i]);
            if (f)
                return f;
        }
        return null;
    }

    HomeShell {
        id: shell
        width: 1320
        height: 800
        hostWindow: testRoot.stubWindow
    }

    Timer {
        interval: 250
        running: true
        repeat: false
        onTriggered: {
            const bar = testRoot.findTopBar(shell);
            if (!bar) {
                console.log("FAIL HomeTopBar not found");
                Qt.quit();
                return;
            }
            const btns = [];
            testRoot.findButtons(bar, btns);
            let clickedOpen = false, clickedFolder = false, clickedUrl = false, clickedClose = false;
            for (let i = 0; i < btns.length; i++) {
                const b = btns[i];
                if (!b.visible)
                    continue;
                if (b.iconName === "video_file") { b.clicked(); clickedOpen = true; }
                else if (b.iconName === "folder_open") { b.clicked(); clickedFolder = true; }
                else if (b.iconName === "link") { b.clicked(); clickedUrl = true; }
                else if (b.iconName === undefined && b.clicked) { b.clicked(); clickedClose = true; }
            }
            // Also verify HomeShell forwarding for add-folder and importPlaylist
            shell.openFolder(true);
            shell.importPlaylist();

            const c = testRoot.calls;
            const ok = clickedOpen && clickedFolder && clickedUrl && clickedClose
                && c.indexOf("pickFile") >= 0
                && c.indexOf("pickFolder:false") >= 0
                && c.indexOf("openUrlSheet") >= 0
                && c.indexOf("close") >= 0
                && c.indexOf("pickFolder:true") >= 0
                && c.indexOf("pickPlaylistFile") >= 0;
            if (ok)
                console.log("PASS HomeShell top buttons wired: " + c.join(","));
            else
                console.log("FAIL HomeShell top buttons: flags=" + [clickedOpen, clickedFolder, clickedUrl, clickedClose].join(",") + " calls=" + c.join(","));
            Qt.quit();
        }
    }
}
""",
            encoding="utf-8",
        )
        env = {
            **os.environ,
            "QT_QPA_PLATFORM": "offscreen",
            "QT_QUICK_CONTROLS_STYLE": "Basic",
            "QT_LOGGING_RULES": "qml.debug=true",
            "HOME": str(home_dir),
            "XDG_STATE_HOME": str(state_dir),
            "XDG_CONFIG_HOME": str(config_dir),
            "XDG_CACHE_HOME": str(cache_dir),
            "XDG_RUNTIME_DIR": str(runtime_dir),
        }
        p = subprocess.run(
            ["qs", "-p", str(root / "test_home_btns.qml")],
            env=env,
            text=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            timeout=25,
        )
        ok = "PASS HomeShell top buttons wired" in p.stdout and "FAIL " not in p.stdout
        print(f"[HomeShell buttons] {'PASS' if ok else 'FAIL'}")
        if not ok:
            print(p.stdout)
        return ok


if __name__ == "__main__":
    sys.exit(main())
