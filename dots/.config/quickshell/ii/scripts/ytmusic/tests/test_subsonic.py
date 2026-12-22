#!/usr/bin/env python3
"""OpenSubsonic servers through SourcesManager, against a mock server. Offline."""
from __future__ import annotations

import hashlib
import json
import os
import sys
import tempfile
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
os.environ["II_MUSIC_SOURCES_CRED_BACKEND"] = "file"
from sources import SourceError, SourcesManager  # noqa: E402

PNG = b"\x89PNG\r\n\x1a\n" + b"0" * 40


class Mock:
    def __init__(self) -> None:
        self.password = "pa:ss"
        self.no_token = False
        self.empty_search = True        # lists all for an empty query
        self.songs = [
            {"id": f"s{i}", "title": f"Song {i}", "artist": "Ana", "artists": [{"name": "Ana"}, {"name": "Bia"}],
             "album": "Al", "albumId": "al1", "track": i, "duration": 100 + i, "suffix": "flac", "bitDepth": 16,
             "samplingRate": 44100, "coverArt": f"al-{i % 2}", "genre": "Pop", "path": f"Ana/Al/{i}.flac",
             "created": "2024-01-02T03:04:05.123456Z"} for i in range(620)]
        self.songs[3].update(starred="2024-02-01T00:00:00Z", played="2024-03-01T00:00:00Z", playCount=4)
        self.songs[5].update(played="2024-04-01T00:00:00Z", playCount=1)
        self.playlists = {"p1": {"name": "Mine", "owner": "ana", "ids": ["s1", "s2", "s1"], "changed": "a"},
                          "p2": {"name": "Theirs", "owner": "root", "ids": ["s4"], "changed": "a"}}
        self.calls: list[tuple[str, dict]] = []

    def song(self, i: str) -> dict:
        return next(s for s in self.songs if s["id"] == i)

    def answer(self, method: str, q: dict) -> dict:
        one = {k: v[0] for k, v in q.items()}
        if "u" not in one:
            return {"error": {"code": 10, "message": "missing"}}
        if self.no_token:
            return {"error": {"code": 41, "message": "no token"}}
        if one["u"] != "ana" or one["t"] != hashlib.md5((self.password + one["s"]).encode()).hexdigest():
            return {"error": {"code": 40, "message": "wrong"}}
        if method == "search3":
            if one.get("query", "") == "" and not self.empty_search:
                return {"searchResult3": {}}
            at = int(one["songOffset"])
            return {"searchResult3": {"song": self.songs[at:at + int(one["songCount"])]}}
        if method == "getMusicFolders":
            return {"musicFolders": {"musicFolder": [{"id": 1, "name": "Music"}, {"id": 2, "name": "More"}]}}
        if method == "getPlaylists":
            return {"playlists": {"playlist": [{"id": i, "name": p["name"], "owner": p["owner"], "songCount": len(p["ids"]),
                                                "changed": p["changed"]} for i, p in self.playlists.items()]}}
        if method == "getPlaylist":
            if one["id"] not in self.playlists:
                return {"error": {"code": 70, "message": "gone"}}
            p = self.playlists[one["id"]]
            return {"playlist": {"id": one["id"], "name": p["name"], "owner": p["owner"], "entry": [self.song(i) for i in p["ids"]]}}
        if method == "createPlaylist":
            self.playlists["p9"] = {"name": one["name"], "owner": "ana", "ids": q.get("songId", []), "changed": "n"}
            return {"playlist": {"id": "p9"}}
        if method == "updatePlaylist":
            ids = self.playlists[one["playlistId"]]["ids"]
            ids.extend(q.get("songIdToAdd", []))
            if "songIndexToRemove" in one:
                ids.pop(int(one["songIndexToRemove"]))
        if method == "deletePlaylist":
            del self.playlists[one["id"]]
        if method in ("star", "unstar"):
            self.song(one["id"])["starred"] = method == "star"
        if method == "getSong":
            return {"song": self.song(one["id"])}
        if method == "getSimilarSongs":
            return {"similarSongs": {}}
        if method == "getRandomSongs":
            return {"randomSongs": {"song": self.songs[:3]}}
        if method == "getLyricsBySongId":
            return {"lyricsList": {"structuredLyrics": [
                {"synced": False, "line": [{"value": "plain"}]},
                {"synced": True, "offset": 100, "line": [{"start": 1100, "value": "one"}, {"start": 2100, "value": "two"}]}]}}
        return {}


def serve(mock: Mock) -> ThreadingHTTPServer:
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, *a) -> None:
            return

        def do_GET(self) -> None:  # noqa: N802
            url = urlparse(self.path)
            if not url.path.startswith("/rest/"):       # Navidrome sends everything else to its page
                self.send_response(302)
                self.send_header("Location", "/app/")
                self.end_headers()
                return
            method, q = url.path[6:].removesuffix(".view"), parse_qs(url.query, keep_blank_values=True)
            mock.calls.append((method, q))
            if method == "getCoverArt":
                raw, mime = PNG + q["id"][0].encode(), "image/png"
            else:
                body = mock.answer(method, q)
                body = {"status": "failed" if "error" in body else "ok", "version": "1.16.1", "type": "navidrome",
                        "serverVersion": "0.53.3 (abc)", "openSubsonic": True, **body}
                raw, mime = json.dumps({"subsonic-response": body}).encode(), "application/json"
            self.send_response(200)
            self.send_header("Content-Type", mime)
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)

    httpd = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    return httpd


class SubsonicTest(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory()
        self.mock = Mock()
        self.httpd = serve(self.mock)
        self.url = f"http://127.0.0.1:{self.httpd.server_port}"
        self.events: list[dict] = []
        self.covers = threading.Event()
        self.m = self.manager()

    def manager(self) -> SourcesManager:
        root = Path(self.tmp.name)
        return SourcesManager(root / "state", root / "cache", on_event=lambda *a, **k: self.covers.set())

    def tearDown(self) -> None:
        self.m.close()
        self.httpd.shutdown()
        self.httpd.server_close()
        self.tmp.cleanup()

    def login(self) -> str:
        out = self.m.handle({"op": "sourceLogin", "url": self.url, "username": "ana", "password": "pa:ss"})
        self.assertEqual(out["servers"][0]["type"], "subsonic")
        return out["servers"][0]["id"]

    def test_probe_and_login(self) -> None:
        self.assertEqual(self.m.probe(self.url), {"type": "subsonic", "name": "Navidrome", "version": "0.53.3"})
        with self.assertRaises(SourceError) as bad:
            self.m.handle({"op": "sourceLogin", "url": self.url, "username": "ana", "password": "x"})
        self.assertEqual(bad.exception.code, "auth_failed")
        self.mock.no_token = True
        with self.assertRaises(SourceError) as ldap:
            self.m.handle({"op": "sourceLogin", "url": self.url, "username": "ana", "password": "pa:ss"})
        self.assertEqual(ldap.exception.code, "token_unsupported")
        self.mock.no_token = False
        sid = self.login()
        kept = "".join(p.read_text(errors="ignore") for p in Path(self.tmp.name).rglob("*.json"))
        self.assertNotIn("pa:ss", kept)
        self.assertEqual([x["name"] for x in self.m.sources()["servers"][0]["libraries"]], ["Music", "More"])
        self.m.close()
        self.m = self.manager()         # the type survives a restart
        self.assertEqual(len(self.m.catalog(sid)["tracks"]), 620)
        self.assertFalse(self.m.reconnect_server(sid)["servers"][0]["offline"])

    def test_catalog(self) -> None:
        sid = self.login()
        cat = self.m.catalog(sid)
        first = cat["tracks"][3]
        self.assertEqual((first["videoId"], first["artist"], first["liked"], first["playCount"], first["durationSeconds"]),
                         (f"{sid}:s3", "Ana, Bia", True, 4, 103))
        self.assertTrue(first["added"] > 0 and "FLAC" in first["format"].upper())
        self.assertEqual(cat["history"], [f"{sid}:s5", f"{sid}:s3"])
        self.assertEqual([p["editable"] for p in cat["playlists"]], [True, False])
        self.assertTrue(self.covers.wait(5), "covers never arrived")
        again = self.m.catalog(sid)
        self.assertTrue(again["tracks"][0]["thumbnail"].startswith("file://"))
        self.assertNotIn("t=", json.dumps(again))
        time.sleep(0.2)
        self.assertEqual(sum(1 for name, _ in self.mock.calls if name == "getCoverArt"), 2)
        self.assertEqual(sum(1 for name, _ in self.mock.calls if name == "getPlaylist"), 2, "unchanged playlists were read again")
        self.mock.empty_search = False
        self.assertEqual(len(self.m.catalog(sid)["tracks"]), 620)
        self.httpd.shutdown()
        self.httpd.server_close()
        offline = self.m.catalog(sid)
        self.assertTrue(offline["offline"] and len(offline["tracks"]) == 620)
        self.setUp()

    def test_playlists(self) -> None:
        sid = self.login()
        pl = self.m.catalog(sid)["playlists"][0]
        act = lambda **k: self.m.handle({"op": "sourcePlaylist", "source": sid, "playlistId": pl["id"], **k})  # noqa: E731
        with self.assertRaises(SourceError) as two:
            act(action="remove", videoId=f"{sid}:s1")
        self.assertEqual(two.exception.code, "ambiguous_remove")
        out = act(action="remove", videoId=f"{sid}:s1", entryId=pl["entryIds"][2])
        self.assertEqual(out["playlist"]["videoIds"], [f"{sid}:s1", f"{sid}:s2"])
        # A position that is out of date still removes the right song.
        self.mock.playlists["p1"]["ids"].insert(0, "s7")
        act(action="remove", videoId=f"{sid}:s2", entryId="at-1")
        self.assertEqual(self.mock.playlists["p1"]["ids"], ["s7", "s1"])
        act(action="add", videoId=f"{sid}:s8")
        self.assertEqual(self.mock.playlists["p1"]["ids"], ["s7", "s1", "s8"])
        ids = [f"{sid}:s{i}" for i in range(450)]
        made = self.m.handle({"op": "sourcePlaylist", "source": sid, "action": "create", "title": "New", "videoIds": ids})
        self.assertEqual(made["playlist"]["videoIds"], ids)
        self.m.handle({"op": "sourcePlaylist", "source": sid, "action": "delete", "playlistId": made["playlistId"]})
        self.assertNotIn("p9", self.mock.playlists)

    def test_one_song(self) -> None:
        sid = self.login()
        vid = f"{sid}:s1"
        self.m.set_like(vid, True)
        self.assertTrue(self.mock.song("s1")["starred"])
        self.assertEqual([(x["startMs"], x["text"]) for x in self.m.lyrics(vid)["lines"]], [(1000, "one"), (2000, "two")])
        self.assertEqual([t["videoId"] for t in self.m.related(vid)["tracks"]], [f"{sid}:s0", f"{sid}:s2"])
        play = self.m.resolve_play(vid)
        q = parse_qs(urlparse(play["url"]).query)
        self.assertEqual((q["format"], q["id"], play["headers"]), (["raw"], ["s1"], {}))
        self.m.update_settings({"quality": "128"})
        self.assertIn("maxBitRate=128", self.m.resolve_play(vid)["url"])
        for event in ("start", "progress", "played", "stop"):
            self.m.report_playback({"videoId": vid, "event": event, "position": 60})
        self.assertEqual([q["submission"][0] for name, q in self.mock.calls if name == "scrobble"], ["false", "true"])


if __name__ == "__main__":
    unittest.main()
