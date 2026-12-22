"""Focused offline unit tests for local year extraction and Explore/MoodCategory decades."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile
import types
import unittest
from pathlib import Path
from unittest import mock

TESTS_DIR = Path(__file__).resolve().parent
APPS = TESTS_DIR.parents[1]
YTMUSIC_DIR = APPS / "scripts" / "ytmusic"
sys.path.insert(0, str(YTMUSIC_DIR))

import sources  # noqa: E402


class LocalYearExtractionTests(unittest.TestCase):
    def test_parse_year_variants(self) -> None:
        self.assertEqual(sources._parse_year(2024), 2024)
        self.assertEqual(sources._parse_year("2024"), 2024)
        self.assertEqual(sources._parse_year("1994-05-12"), 1994)
        self.assertEqual(sources._parse_year("1987/08/10"), 1987)
        self.assertEqual(sources._parse_year("Released 2001"), 2001)
        self.assertEqual(sources._parse_year("1999-01-01T00:00:00Z"), 1999)
        self.assertEqual(sources._parse_year("no year here"), 0)
        self.assertEqual(sources._parse_year("12345"), 0)
        self.assertEqual(sources._parse_year("999"), 0)
        self.assertEqual(sources._parse_year("2200"), 0)
        self.assertEqual(sources._parse_year(None), 0)
        self.assertEqual(sources._parse_year(True), 0)

    def test_probe_ffprobe_reads_year_from_format_and_stream_tags(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            audio = Path(tmp) / "track.flac"
            audio.write_bytes(b"fake")

            fmt_payload = {
                "format": {"duration": "200.0", "tags": {"DATE": "1996-03-01", "genre": "Rock"}},
                "streams": [{"codec_type": "audio", "codec_name": "flac"}],
            }
            with mock.patch.object(sources.shutil, "which", return_value="/usr/bin/ffprobe"), mock.patch.object(
                sources.subprocess,
                "run",
                return_value=subprocess.CompletedProcess([], 0, stdout=json.dumps(fmt_payload)),
            ):
                res = sources._probe_ffprobe(audio)
                self.assertEqual(res["year"], 1996)

            stream_payload = {
                "format": {"duration": "180.0", "tags": {}},
                "streams": [{"codec_type": "audio", "codec_name": "opus", "tags": {"ORIGINALDATE": "1983"}}],
            }
            with mock.patch.object(sources.shutil, "which", return_value="/usr/bin/ffprobe"), mock.patch.object(
                sources.subprocess,
                "run",
                return_value=subprocess.CompletedProcess([], 0, stdout=json.dumps(stream_payload)),
            ):
                res = sources._probe_ffprobe(audio)
                self.assertEqual(res["year"], 1983)

    def test_extract_local_metadata_mutagen_easy_and_raw_tags(self) -> None:
        class FakeInfo:
            length = 215.2
            bits_per_sample = 16
            sample_rate = 44100
            bitrate = 900000

        class FakeAudio:
            def __init__(self, tags):
                self.info = FakeInfo()
                self.tags = tags

        with tempfile.TemporaryDirectory() as tmp:
            cache = Path(tmp) / "cache"
            audio = Path(tmp) / "song.mp3"
            audio.write_bytes(b"fake")

            def fake_mutagen_file(_path, easy=False):
                if easy:
                    return FakeAudio({"title": ["Easy"], "date": ["2012-09"]})
                return FakeAudio({})

            fake_mutagen = types.SimpleNamespace(File=fake_mutagen_file)
            with mock.patch.object(sources, "mutagen", fake_mutagen):
                meta = sources._extract_local_metadata(audio, cache, extract_embedded_cover=False)
                self.assertEqual(meta["year"], 2012)

            def fake_mutagen_raw(_path, easy=False):
                if easy:
                    return FakeAudio({"title": ["Raw"]})
                return FakeAudio({"TYER": ["1978"]})

            fake_mutagen_raw_mod = types.SimpleNamespace(File=fake_mutagen_raw)
            with mock.patch.object(sources, "mutagen", fake_mutagen_raw_mod):
                meta = sources._extract_local_metadata(audio, cache, extract_embedded_cover=False)
                self.assertEqual(meta["year"], 1978)

    def test_scan_local_migrates_old_index_missing_year_and_dto_exposes_year(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            music_dir = base / "music"
            music_dir.mkdir()
            song = music_dir / "track.flac"
            song.write_bytes(b"audio-bytes")
            st = song.stat()
            real = os.path.realpath(str(song))
            vid = sources._local_id(real)

            state_dir = base / "state"
            cache_dir = base / "cache"
            state_dir.mkdir()
            cache_dir.mkdir()

            # Pre-seed config and old index entry WITHOUT "year"
            (state_dir / "config.json").write_text(
                json.dumps(
                    {
                        "deviceId": "test-device",
                        "folders": [str(music_dir)],
                        "servers": [],
                        "settings": dict(sources.DEFAULT_SETTINGS),
                    }
                ),
                encoding="utf-8",
            )
            (state_dir / "local_index.json").write_text(
                json.dumps(
                    {
                        vid: {
                            "videoId": vid,
                            "path": real,
                            "mtime": st.st_mtime,
                            "size": st.st_size,
                            "title": "Old Entry",
                            "artist": "Artist",
                            "album": "Album",
                            "genre": "Jazz",
                            "durationSeconds": 180,
                            "format": "FLAC",
                            "embeddedCover": "",
                            "folderCover": "",
                            "folder": str(music_dir),
                            "filename": "track.flac",
                            "added": 1700000000,
                        }
                    }
                ),
                encoding="utf-8",
            )

            mgr = sources.SourcesManager(state_dir=state_dir, cache_dir=cache_dir)
            try:
                fake_meta = {
                    "title": "Migrated Track",
                    "artist": "Artist",
                    "album": "Album",
                    "genre": "Jazz",
                    "year": 1998,
                    "durationSeconds": 180,
                    "format": "FLAC",
                    "embeddedCover": "",
                    "folder": str(music_dir),
                    "filename": "track.flac",
                }
                with mock.patch.object(sources, "_extract_local_metadata", return_value=fake_meta) as m_extract:
                    mgr.scan_local()
                    self.assertEqual(m_extract.call_count, 1)

                catalog = mgr.catalog("local")
                self.assertEqual(len(catalog["tracks"]), 1)
                self.assertEqual(catalog["tracks"][0]["year"], 1998)

                # Subsequent scan must NOT re-extract because "year" is now in cached entry
                with mock.patch.object(sources, "_extract_local_metadata", return_value=fake_meta) as m_extract2:
                    mgr.scan_local()
                    self.assertEqual(m_extract2.call_count, 0)
            finally:
                mgr.close()


QML_HARNESS = r"""//@ pragma UseQApplication
//@ pragma Env QS_NO_RELOAD_POPUP=1
//@ pragma Env QT_QUICK_CONTROLS_STYLE=Basic

import QtQuick
import QtQuick.Controls
import Quickshell
import qs.services
import qs.music
import "music/pages" as Pages

ApplicationWindow {
    id: win
    visible: true
    width: 1100
    height: 760
    property bool failed: false

    function fail(msg) {
        if (failed) return;
        failed = true;
        console.error("FAIL " + msg);
        Qt.exit(1);
    }

    function pass(name) {
        console.info("PASS " + name);
    }

    Loader {
        id: loader
        anchors.fill: parent
    }

    Timer {
        id: run
        interval: 60
        running: true
        repeat: false
        property int step: 0
        onTriggered: {
            if (step === 0) {
                MusicSources.initialized = true;
                MusicSources.applySources({
                    folders: [{ path: "/music", count: 4, offline: false }],
                    servers: [{ id: "jf-s1", name: "NAS", url: "http://127.0.0.1:8096", username: "u", offline: false, libraries: [] }],
                    settings: { watch: true, lyrics: true, covers: true, skipShort: false, quality: "original", report: false },
                    scanning: false
                });
                MusicSources.select("local", true);
                MusicSources.applyCatalog("local", {
                    tracks: [
                        { videoId: "local:a", title: "Alpha", artist: "A", album: "Al", durationSeconds: 180, genre: "Rock", year: 1994 },
                        { videoId: "local:b", title: "Beta", artist: "A", album: "Al", durationSeconds: 180, genre: "Rock", year: 1999 },
                        { videoId: "local:c", title: "Gamma", artist: "B", album: "Be", durationSeconds: 180, genre: "", year: 2021 },
                        { videoId: "local:d", title: "Delta", artist: "C", album: "Ce", durationSeconds: 180, genre: "", year: 0 }
                    ],
                    playlists: [],
                    history: []
                });
                loader.setSource(Qt.resolvedUrl("music/pages/ExplorePage.qml"));
                step = 1;
                interval = 40;
                restart();
            } else if (step === 1) {
                const p = loader.item;
                if (!p) { fail("ExplorePage did not load"); return; }
                const decs = p.sourceDecades;
                if (decs.length !== 2 || decs[0].decade !== 2020 || decs[0].count !== 1 || decs[1].decade !== 1990 || decs[1].count !== 2) {
                    fail("unexpected decades: " + JSON.stringify(decs) + " current=" + MusicSources.current + " local=" + MusicSources.local + " tracks=" + MusicSources.tracks.length + " genres=" + JSON.stringify(p.sourceGenres));
                    return;
                }
                pass("explore_local_decades");

                // Server source must NOT show decades
                MusicSources.select("jf-s1", true);
                MusicSources.applyCatalog("jf-s1", {
                    tracks: [{ videoId: "jf-s1:1", title: "Srv", artist: "A", album: "Al", durationSeconds: 180, genre: "Jazz", year: 1985 }],
                    playlists: [],
                    history: []
                });
                step = 2;
                restart();
            } else if (step === 2) {
                const p = loader.item;
                if (p.sourceDecades.length !== 0) {
                    fail("server should not expose decades: " + JSON.stringify(p.sourceDecades));
                    return;
                }
                pass("explore_server_no_decades");

                // Local with years only (no genre tags)
                MusicSources.select("local", true);
                MusicSources.applyCatalog("local", {
                    tracks: [{ videoId: "local:y", title: "Only Year", artist: "A", album: "Al", durationSeconds: 180, genre: "", year: 1984 }],
                    playlists: [],
                    history: []
                });
                step = 3;
                restart();
            } else if (step === 3) {
                const p = loader.item;
                if (p.sourceGenres.length !== 0 || p.sourceDecades.length !== 1 || p.sourceDecades[0].decade !== 1980) {
                    fail("years-only case failed");
                    return;
                }
                pass("explore_years_only");

                // Open MoodCategoryPage for 1990s
                MusicSources.applyCatalog("local", {
                    tracks: [
                        { videoId: "local:a", title: "Alpha", artist: "A", album: "Al", durationSeconds: 180, genre: "Rock", year: 1994 },
                        { videoId: "local:b", title: "Beta", artist: "A", album: "Al", durationSeconds: 180, genre: "Rock", year: 1999 },
                        { videoId: "local:c", title: "Gamma", artist: "B", album: "Be", durationSeconds: 180, genre: "", year: 2021 },
                        { videoId: "local:d", title: "Missing", artist: "C", album: "Ce", durationSeconds: 180, genre: "", year: 0 }
                    ],
                    playlists: [],
                    history: []
                });
                MusicNav.go("mood", { id: "decade:1990", title: "1990s", sourceDecade: 1990 });
                loader.setSource(Qt.resolvedUrl("music/pages/MoodCategoryPage.qml"));
                step = 4;
                restart();
            } else if (step === 4) {
                const m = loader.item;
                if (!m || !m.isSourceDecade || m.sourceDecadeValue !== 1990) {
                    fail("MoodCategoryPage decade mode not active");
                    return;
                }
                if (m.sourceTracks.length !== 2 || m.sourceTracks[0].videoId !== "local:b" || m.sourceTracks[1].videoId !== "local:a") {
                    fail("unexpected decade tracks: " + JSON.stringify(m.sourceTracks.map(t => t.videoId)));
                    return;
                }
                pass("mood_category_decade_filter_and_sort");

                // Empty decade
                MusicNav.go("mood", { id: "decade:1970", title: "1970s", sourceDecade: 1970 });
                loader.setSource(Qt.resolvedUrl("music/pages/MoodCategoryPage.qml"));
                step = 5;
                restart();
            } else if (step === 5) {
                const m = loader.item;
                if (!m || !m.isSourceDecade || m.sourceTracks.length !== 0) {
                    fail("empty decade case failed");
                    return;
                }
                pass("mood_category_empty_decade");
                Qt.exit(0);
            }
        }
    }
}
"""


class QmlDecadesTests(unittest.TestCase):
    def test_explore_and_mood_category_decades_qml(self) -> None:
        with tempfile.TemporaryDirectory(prefix="ii-music-decades-") as tmp:
            root = Path(tmp)
            for name in ("translations", "assets", "GlobalStates.qml"):
                (root / name).symlink_to(APPS / name)
            for name in ("services", "modules", "calculator", "weather", "music"):
                shutil.copytree(APPS / name, root / name, symlinks=False)
            (root / "decades_test.qml").write_text(QML_HARNESS, encoding="utf-8")

            for subdir in (
                "state/quickshell/user/generated",
                "state/quickshell/user/apps",
                "config/illogical-impulse",
                "cache",
                "data",
            ):
                (root / subdir).mkdir(parents=True, exist_ok=True)
            (root / "runtime").mkdir(mode=0o700, parents=True, exist_ok=True)
            (root / "state/quickshell/user/generated/colors.json").write_text("{}", encoding="utf-8")
            (root / "config/illogical-impulse/config.json").write_text(
                json.dumps(
                    {
                        "language": {"ui": "en_US"},
                        "appearance": {
                            "extraBackgroundTint": True,
                            "roundingValue": 24,
                            "sharpMode": False,
                            "colorfulScrollbar": False,
                            "fonts": {
                                "main": "sans-serif",
                                "numbers": "sans-serif",
                                "title": "sans-serif",
                                "iconNerd": "sans-serif",
                                "monospace": "monospace",
                                "reading": "sans-serif",
                                "expressive": "sans-serif",
                                "roundnessFull": False,
                            },
                        },
                        "search": {"appearance": {"accentPanels": False, "accentStrength": 0.0}},
                        "bar": {"verbose": True, "sizes": {"height": 40, "width": 44}, "tooltips": {"enableTooltips": False}},
                        "dock": {"height": 60},
                    }
                ),
                encoding="utf-8",
            )
            (root / "state/quickshell/user/apps/music.json").write_text(
                json.dumps({"version": 1, "sourceStartup": "online", "lastSource": "online"}),
                encoding="utf-8",
            )

            env = {
                **os.environ,
                "QT_QPA_PLATFORM": "offscreen",
                "QT_QUICK_BACKEND": "software",
                "XDG_STATE_HOME": str(root / "state"),
                "XDG_CONFIG_HOME": str(root / "config"),
                "XDG_CACHE_HOME": str(root / "cache"),
                "XDG_DATA_HOME": str(root / "data"),
                "XDG_RUNTIME_DIR": str(root / "runtime"),
                "MUSIC_FAKE": "empty",
            }
            for key in ("WAYLAND_DISPLAY", "DISPLAY", "SWAYSOCK", "HYPRLAND_INSTANCE_SIGNATURE", "DBUS_SESSION_BUS_ADDRESS"):
                env.pop(key, None)

            proc = subprocess.run(
                ["qs", "-p", str(root / "decades_test.qml")],
                env=env,
                capture_output=True,
                text=True,
                timeout=30,
                check=False,
            )
            output = proc.stdout + proc.stderr
            self.assertEqual(proc.returncode, 0, msg=output)
            for marker in (
                "PASS explore_local_decades",
                "PASS explore_server_no_decades",
                "PASS explore_years_only",
                "PASS mood_category_decade_filter_and_sort",
                "PASS mood_category_empty_decade",
            ):
                self.assertIn(marker, output, msg=output)


if __name__ == "__main__":
    unittest.main()
