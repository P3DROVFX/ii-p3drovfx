"""Endless home with made-up data: every layout grows, never repeats and keeps its scroll."""

import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TESTS = Path(__file__).resolve().parent


def item(kind, group, n):
    key = f"{group}{n:03d}"
    base = {"type": kind, "title": f"{kind} {key}", "thumbnail": "", "artists": [f"Artist {key}"]}
    if kind == "song":
        return {**base, "videoId": key.rjust(11, "x"), "artistIds": [f"UC{key}"], "duration": 180}
    if kind == "playlist":
        return {**base, "playlistId": f"PL{key}"}
    return {**base, "browseId": ("UC" if kind == "artist" else "MPRE") + key}


def section(title, kind, group, count=12):
    return {"title": title, "items": [item(kind, group, n) for n in range(count)]}


def fixtures(folder):
    home = {"personalized": True, "filters": [], "feedCursor": "", "sections": [
        section("Quick picks", "song", "a"), section("Albums for you", "album", "b"),
        section("Mixes", "playlist", "c"), section("New releases", "album", "d")]}
    (folder / "home.json").write_text(json.dumps(home))
    pages = {
        "feed_home": {"sections": [section("Quick picks", "song", "a"), section("Later", "playlist", "e")]},
        "feed_song": {"sections": [section("Like it", "song", "f"), section("Lists", "playlist", "g"), section("Similar", "artist", "h")]},
        "feed_artist": {"artist": {"title": "Ana", "thumbnail": ""}, "sections": [section("Albums", "album", "i"), section("Songs", "song", "j")]},
        "feed_genres": {"sections": [{"title": "Genres", "items": [{"type": "mood", "title": "MPB", "params": "abc"}]}]},
        "feed_genre": {"sections": [section("Featured", "playlist", "k")]},
        "feed_charts": {"sections": [section("Charts", "playlist", "l", 1), section("Artists", "artist", "m")]},
        "playlist": {"title": "Top", "items": section("", "song", "n")["items"]},
        "page_liked": {"items": section("", "song", "o")["items"]},
        "page_history": {"items": section("", "song", "p")["items"]},
    }
    for name, data in pages.items():
        (folder / f"{name}.json").write_text(json.dumps({"result": data}))


class HomeFeedTest(unittest.TestCase):
    def run_style(self, style):
        with tempfile.TemporaryDirectory(prefix="ii-music-feed-") as tmp:
            folder = Path(tmp)
            fixtures(folder)
            env = {**os.environ, "MUSIC_FAKE": "fixture", "MUSIC_FIXTURE": str(folder / "home.json"),
                   "MUSIC_FIXTURE_DIR": tmp, "MUSIC_STYLE": style, "MUSIC_SCREENS": "8",
                   "MUSIC_TIMEOUT": "40", "II_SANDBOX": "1"}
            env.pop("MUSIC_SHOT", None)
            run = subprocess.run([sys.executable, str(TESTS / "run_test.py"), "home_feed.qml"],
                                 env=env, capture_output=True, text=True, check=False)
            self.assertIn("HOME_FEED_OK", run.stdout, run.stdout[-1500:])
            for kind in ("because", "chart", "artist", "genre"):
                self.assertIn(f'"{kind}"', run.stdout)
            self.assertNotIn("TypeError", run.stdout)

    def test_rail(self):
        self.run_style("rail")

    def test_dock(self):
        self.run_style("dock")

    def test_immersive(self):
        self.run_style("immersive")


if __name__ == "__main__":
    unittest.main()
