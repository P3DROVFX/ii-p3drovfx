"""Run any standalone QML test from apps/music/tests/ offscreen."""

import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

TESTS_DIR = Path(__file__).resolve().parent
APPS = TESTS_DIR.parents[1]


def main():
    if len(sys.argv) < 2:
        print("Usage: run_test.py <test.qml> [shot_output.png]", file=sys.stderr)
        sys.exit(2)

    qml_name = sys.argv[1]
    shot_path = sys.argv[2] if len(sys.argv) > 2 else ""
    qml_src = TESTS_DIR / qml_name

    with tempfile.TemporaryDirectory(prefix="ii-music-qml-") as tmp:
        root = Path(tmp)
        for name in (
            "scripts",
            "services",
            "modules",
            "translations",
            "assets",
            "GlobalStates.qml",
        ):
            (root / name).symlink_to(APPS / name)
        # Worktrees without initialized submodules may have an empty widgets/shapes dir.
        shapes_src = APPS / "modules/common/widgets/shapes"
        shapes_alt = Path.home() / ".config/quickshell/ii/modules/common/widgets/shapes"
        if shapes_src.is_dir() and not any(shapes_src.iterdir()) and shapes_alt.is_dir():
            (root / "modules").unlink()
            (root / "modules").mkdir()
            for child in (APPS / "modules").iterdir():
                if child.name == "common":
                    (root / "modules/common").mkdir()
                    for c2 in child.iterdir():
                        if c2.name == "widgets":
                            (root / "modules/common/widgets").mkdir()
                            for c3 in c2.iterdir():
                                target = shapes_alt if c3.name == "shapes" else c3
                                (root / "modules/common/widgets" / c3.name).symlink_to(target)
                        else:
                            (root / "modules/common" / c2.name).symlink_to(c2)
                else:
                    (root / "modules" / child.name).symlink_to(child)
        (root / "music").symlink_to(APPS / "music")
        shutil.copyfile(APPS / "music.qml", root / "music.qml")
        shutil.copyfile(qml_src, root / qml_name)

        user = root / "state/quickshell/user"
        (user / "generated").mkdir(parents=True)
        # Optionally merge pt_BR.json with MUSIC_TR_DIR/*.json into an isolated translations dir
        if os.environ.get("MUSIC_TR_DIR"):
            import json as _json
            tr_dst = root / "translations"
            (root / "translations").unlink()
            tr_dst.mkdir()
            for item in (APPS / "translations").iterdir():
                if item.name == "pt_BR.json":
                    continue
                (tr_dst / item.name).symlink_to(item)
            merged = _json.loads((APPS / "translations/pt_BR.json").read_text(encoding="utf-8"))
            for patch in sorted(Path(os.environ["MUSIC_TR_DIR"]).glob("*.json")):
                try:
                    data = _json.loads(patch.read_text(encoding="utf-8"))
                    if isinstance(data, dict):
                        merged.update(data)
                except Exception:
                    pass
            (tr_dst / "pt_BR.json").write_text(_json.dumps(merged, ensure_ascii=False), encoding="utf-8")

        # Optionally seed the mix daemon's analysis.db & playlists JSON for real previewSmartReorder
        if os.environ.get("MUSIC_SEED_MIX") == "1":
            import json as _json
            mix_data = root / "data/ii-p3drovfx/music-mix"
            mix_cache = root / "cache/ii-p3drovfx/music-mix"
            (mix_data / "playlists").mkdir(parents=True, exist_ok=True)
            mix_cache.mkdir(parents=True, exist_ok=True)
            seed_tracks = [
                ("mix_t0", 124, "8A", 0.70, 176), ("mix_t1", 126, "9A", 0.78, 178),
                ("mix_t2", 118, "9B", 0.62, 188), ("mix_t3", 98,  "2A", 0.35, 242),
                ("mix_t4", 102, "3A", 0.44, 213), ("mix_t5", 128, "10A", 0.90, 167),
                ("mix_t6", 116, "7A", 0.58, 207), ("mix_t7", 122, "8B", 0.66, 195),
                ("mix_t8", 104, "4A", 0.48, 250), ("mix_t9", 96,  "2B", 0.30, 221),
            ]
            ytmusic_dir = str(TESTS_DIR.parent.parent.parent / "scripts/ytmusic")
            if ytmusic_dir not in sys.path:
                sys.path.insert(0, ytmusic_dir)
            from mix_analyzer import AnalysisStore
            store = AnalysisStore(mix_cache / "analysis.db")
            try:
                for vid, bpm, key, en, dur in seed_tracks:
                    bar_sec = (60.0 / max(bpm, 40.0)) * 4.0
                    out_cue = max(10.0, dur - 8.0 * bar_sec - 8.0)
                    store.put({
                        "videoId": vid,
                        "duration": float(dur),
                        "bpm": float(bpm),
                        "camelot": key,
                        "musicalKey": key,
                        "keyConfidence": 0.9,
                        "loudnessDb": -9.5,
                        "gainDb": 0.0,
                        "energyAvg": float(en),
                        "energyIn": max(0.1, en - 0.08),
                        "energyOut": max(0.1, en - 0.05),
                        "defaultInCue": 0.0,
                        "defaultOutCue": out_cue,
                        "introEndSec": 0.0,
                        "dropSec": 0.0,
                        "outroStartSec": out_cue,
                        "firstActiveSec": 0.0,
                        "lastActiveSec": max(1.0, dur - 1.2),
                        "beats": [],
                        "downbeats": [],
                        "waveform": [],
                    })
            finally:
                store.close()
            # Real audio for the engine: DIR/t0.wav … stand in for the cached songs.
            if os.environ.get("MUSIC_SEED_AUDIO"):
                (mix_cache / "audio").mkdir(exist_ok=True)
                for wav in sorted(Path(os.environ["MUSIC_SEED_AUDIO"]).glob("t*.wav")):
                    (mix_cache / "audio" / f"mix_{wav.name}").symlink_to(wav)
            order = [0, 1, 5, 2, 7, 6, 4, 8, 9, 3]
            (mix_data / "playlists/PL_codar.json").write_text(_json.dumps({
                "version": 2, "schema_version": 2, "playlistId": "PL_codar",
                "mixEnabled": True,
                "customOrder": [seed_tracks[i][0] for i in order],
                "originalOrder": [t[0] for t in seed_tracks],
                "transitions": [
                    {"from_track_id": "mix_t0", "to_track_id": "mix_t1", "mode": "custom", "preset_name": "blend", "bars": 8},
                    {"from_track_id": "mix_t8", "to_track_id": "mix_t9", "mode": "custom", "preset_name": "rise", "bars": 8},
                ]
            }), encoding="utf-8")

        # Copy explicit MUSIC_COLORS if given, else real colors.json if available.
        colors_src = Path(os.environ["MUSIC_COLORS"]) if os.environ.get("MUSIC_COLORS") else (
            Path.home() / ".local/state/quickshell/user/generated/colors.json"
        )
        if colors_src.exists():
            shutil.copyfile(colors_src, user / "generated/colors.json")
        else:
            (user / "generated/colors.json").write_text("{}")

        # MUSIC_CONFIG: optional config.json to start from (isolated XDG_CONFIG_HOME).
        cfg_dir = root / "config/illogical-impulse"
        if os.environ.get("MUSIC_CONFIG"):
            cfg_dir.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(os.environ["MUSIC_CONFIG"], cfg_dir / "config.json")

        # MUSIC_STATS: a music-stats.json to start from (real play counts in screenshots).
        if os.environ.get("MUSIC_STATS"):
            (user / "apps").mkdir(parents=True, exist_ok=True)
            shutil.copyfile(os.environ["MUSIC_STATS"], user / "apps/music-stats.json")

        env = {
            **os.environ,
            "QT_QPA_PLATFORM": "offscreen",
            "QT_QUICK_BACKEND": "software",
            "QT_LOGGING_RULES": "qml.info=true;qml.debug=true",
            "XDG_STATE_HOME": str(root / "state"),
            "MUSIC_FAKE": os.environ.get("MUSIC_FAKE", "empty"),
        }
        if os.environ.get("MUSIC_ISOLATE_XDG") == "1":
            env["II_SANDBOX"] = "1"
            env["II_MUSIC_MIX_SILENT"] = "1"
            env["XDG_DATA_HOME"] = str(root / "data")
            env["XDG_CACHE_HOME"] = str(root / "cache")
            env["XDG_CONFIG_HOME"] = str(root / "config")
            # Keep user fonts and fontconfig visible (read-only symlinks) so
            # Google Sans Flex and Material Symbols resolve identically.
            (root / "data").mkdir(parents=True, exist_ok=True)
            (root / "config").mkdir(parents=True, exist_ok=True)
            fonts_dir = Path.home() / ".local/share/fonts"
            if fonts_dir.exists() and not (root / "data/fonts").exists():
                (root / "data/fonts").symlink_to(fonts_dir)
            fc_dir = Path.home() / ".config/fontconfig"
            if fc_dir.exists() and not (root / "config/fontconfig").exists():
                (root / "config/fontconfig").symlink_to(fc_dir)
        if os.environ.get("MUSIC_KWIN"):
            # ClippingRectangle and OpacityMask are shaders: the software backend drops them.
            # Render on a headless kwin (kwin_wayland --virtual --socket <name>) instead.
            env.pop("QT_QUICK_BACKEND")
            env["QT_QPA_PLATFORM"] = "wayland"
            env["WAYLAND_DISPLAY"] = os.environ["MUSIC_KWIN"]
        if env["MUSIC_FAKE"] == "live":
            env.pop("MUSIC_FAKE")
        if shot_path:
            env["MUSIC_SHOT"] = str(Path(shot_path).resolve())
        if not os.environ.get("MUSIC_KWIN"):
            env.pop("WAYLAND_DISPLAY", None)

        try:
            result = subprocess.run(
            ["qs", "-p", str(root / qml_name)],
            env=env,
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True,
            timeout=int(os.environ.get("MUSIC_TIMEOUT", "60")),
            check=False,
            )
        except subprocess.TimeoutExpired as exc:
            print((exc.stdout or b"").decode(errors="replace")[-4000:])
            sys.exit(124)
        print(result.stdout)
        if result.stderr:
            print(result.stderr, file=sys.stderr)
        sys.exit(result.returncode)


if __name__ == "__main__":
    main()
