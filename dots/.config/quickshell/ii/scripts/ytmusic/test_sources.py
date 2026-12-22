#!/usr/bin/env python3
"""Offline unit and integration tests for sources.py (local + mock Jellyfin)."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

import mutagen

from sources import JellyfinClient, SourcesManager, parse_lrc, parse_lyrics_text


def _make_audio(path: Path, duration: int, title: str, artist: str, album: str, genre: str, fmt: str = "flac") -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    cmd = [
        "ffmpeg",
        "-y",
        "-v",
        "quiet",
        "-f",
        "lavfi",
        "-i",
        f"sine=frequency=440:duration={duration}",
        "-metadata",
        f"title={title}",
        "-metadata",
        f"artist={artist}",
        "-metadata",
        f"album={album}",
        "-metadata",
        f"genre={genre}",
    ]
    if fmt == "mp3":
        cmd += ["-c:a", "libmp3lame", "-b:a", "192k"]
    else:
        cmd += ["-c:a", "flac"]
    cmd.append(str(path))
    subprocess.run(cmd, check=True)


class MockJellyfinState:
    def __init__(self) -> None:
        self.token = "secret-jf-token-xyz-999"
        self.user_id = "user-1"
        self.favorites: set[str] = set()
        self.playlists: dict[str, dict] = {
            "pl-1": {"Id": "pl-1", "Name": "Favoritas JF", "Items": ["item-1"]},
        }
        self.reports: list[tuple[str, dict]] = []
        self.audio_bytes: bytes = b""
        self.last_auth_headers: list[str] = []


def _start_mock_jellyfin(state: MockJellyfinState):
    class Handler(BaseHTTPRequestHandler):
        def log_message(self, format: str, *args) -> None:  # noqa: A002
            return

        def _send_json(self, obj: dict, code: int = 200) -> None:
            raw = json.dumps(obj).encode("utf-8")
            self.send_response(code)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(raw)))
            self.end_headers()
            self.wfile.write(raw)

        def _authed(self) -> bool:
            tok = self.headers.get("X-Emby-Token", "")
            auth = self.headers.get("Authorization", "")
            state.last_auth_headers.append(tok or auth)
            return tok == state.token or f'Token="{state.token}"' in auth

        def _read_body(self) -> dict:
            length = int(self.headers.get("Content-Length") or 0)
            if length <= 0:
                return {}
            try:
                return json.loads(self.rfile.read(length).decode("utf-8"))
            except ValueError:
                return {}

        def do_GET(self) -> None:  # noqa: N802
            parsed = urlparse(self.path)
            path = parsed.path
            qs = parse_qs(parsed.query)
            if path == "/System/Info/Public":
                self._send_json({"ServerName": "Casa JF", "Version": "10.10.3", "Id": "srv-1"})
                return
            if not self._authed():
                self._send_json({"error": "unauthorized"}, 401)
                return
            if path == f"/Users/{state.user_id}/Views":
                self._send_json(
                    {
                        "Items": [
                            {"Id": "lib-music", "Name": "Música", "CollectionType": "music"},
                            {"Id": "lib-vinyl", "Name": "Vinil", "CollectionType": "music"},
                        ]
                    }
                )
                return
            if path == f"/Users/{state.user_id}/Items":
                itype = (qs.get("IncludeItemTypes") or [""])[0]
                if itype == "Playlist":
                    self._send_json(
                        {"Items": [{"Id": k, "Name": v["Name"]} for k, v in state.playlists.items()]}
                    )
                    return
                if (qs.get("IsPlayed") or [""])[0] == "true":
                    self._send_json({"Items": [{"Id": "item-1"}]})
                    return
                parent = (qs.get("ParentId") or [""])[0]
                all_items = [
                    {
                        "Id": "item-1",
                        "Name": "Luz de Neon",
                        "Artists": ["Clara Ventura"],
                        "AlbumArtist": "Clara Ventura",
                        "Album": "Noite",
                        "RunTimeTicks": 1_800_000_000,
                        "Genres": ["MPB"],
                        "DateCreated": "2026-01-01T12:00:00Z",
                        "ImageTags": {"Primary": "abc"},
                        "Path": "/music/Clara/Noite/luz.flac",
                        "MediaSources": [
                            {
                                "Container": "flac",
                                "MediaStreams": [
                                    {
                                        "Type": "Audio",
                                        "Codec": "flac",
                                        "BitDepth": 24,
                                        "SampleRate": 96000,
                                    }
                                ],
                            }
                        ],
                        "UserData": {"IsFavorite": "item-1" in state.favorites, "PlayCount": 7},
                        "ParentId": "lib-music",
                    },
                    {
                        "Id": "item-2",
                        "Name": "Ferrugem",
                        "Artists": ["Estúdio B"],
                        "Album": "Vinil Sessions",
                        "RunTimeTicks": 2_100_000_000,
                        "Genres": ["Rock"],
                        "DateCreated": "2026-02-01T12:00:00Z",
                        "ImageTags": {},
                        "Path": "/vinyl/ferrugem.mp3",
                        "MediaSources": [
                            {
                                "Container": "mp3",
                                "MediaStreams": [
                                    {"Type": "Audio", "Codec": "mp3", "BitRate": 320000}
                                ],
                            }
                        ],
                        "UserData": {"IsFavorite": "item-2" in state.favorites, "PlayCount": 2},
                        "ParentId": "lib-vinyl",
                    },
                ]
                if parent:
                    all_items = [it for it in all_items if it["ParentId"] == parent]
                self._send_json({"Items": all_items})
                return
            if path.startswith("/Playlists/") and path.endswith("/Items"):
                pl_id = path.split("/")[2]
                pl = state.playlists.get(pl_id, {"Items": []})
                self._send_json(
                    {"Items": [{"Id": iid, "PlaylistItemId": f"entry-{iid}"} for iid in pl["Items"]]}
                )
                return
            if path == "/Audio/item-1/Lyrics":
                self._send_json(
                    {
                        "Lyrics": [
                            {"Start": 0, "Text": "Linha um"},
                            {"Start": 25_000_000, "Text": "Linha dois"},
                        ]
                    }
                )
                return
            if path == "/Items/item-1/Similar":
                self._send_json(
                    {
                        "Items": [
                            {
                                "Id": "item-2",
                                "Name": "Ferrugem",
                                "Artists": ["Estúdio B"],
                                "Album": "Vinil Sessions",
                                "RunTimeTicks": 2_100_000_000,
                                "UserData": {"IsFavorite": False, "PlayCount": 0},
                            }
                        ]
                    }
                )
                return
            if path == "/Songs/item-1/InstantMix":
                self._send_json(
                    {
                        "Items": [
                            {
                                "Id": "item-mix",
                                "Name": "Mix Especial",
                                "Artists": ["DJ JF"],
                                "Album": "Instant Mix",
                                "RunTimeTicks": 1_900_000_000,
                                "UserData": {"IsFavorite": False, "PlayCount": 0},
                            }
                        ]
                    }
                )
                return
            if path == "/Songs/item-no-mix/InstantMix":
                self._send_json({"error": "not_found"}, 404)
                return
            if path == "/Items/item-no-mix/Similar":
                self._send_json(
                    {
                        "Items": [
                            {
                                "Id": "item-2",
                                "Name": "Ferrugem",
                                "Artists": ["Estúdio B"],
                                "Album": "Vinil Sessions",
                                "RunTimeTicks": 2_100_000_000,
                                "UserData": {"IsFavorite": False, "PlayCount": 0},
                            }
                        ]
                    }
                )
                return
            if path.startswith("/Audio/") and ("/stream" in path or "/universal" in path):
                self.send_response(200)
                self.send_header("Content-Type", "audio/flac")
                self.send_header("Content-Length", str(len(state.audio_bytes)))
                self.end_headers()
                self.wfile.write(state.audio_bytes)
                return
            self._send_json({"error": "not_found"}, 404)

        def do_POST(self) -> None:  # noqa: N802
            parsed = urlparse(self.path)
            path = parsed.path
            qs = parse_qs(parsed.query)
            body = self._read_body()
            if path == "/QuickConnect/Initiate":
                self._send_json({"Code": "482910", "Secret": "qc-secret-1"})
                return
            if path == "/Users/AuthenticateByName":
                if body.get("Username") == "ana" and body.get("Pw") == "senha123":
                    self._send_json(
                        {"AccessToken": state.token, "User": {"Id": state.user_id, "Name": "ana"}}
                    )
                else:
                    self._send_json({"error": "bad_creds"}, 401)
                return
            if path == "/Users/AuthenticateWithQuickConnect":
                if body.get("Secret") == "qc-secret-1":
                    self._send_json(
                        {"AccessToken": state.token, "User": {"Id": state.user_id, "Name": "ana"}}
                    )
                else:
                    self._send_json({"error": "bad_secret"}, 401)
                return
            if not self._authed():
                self._send_json({"error": "unauthorized"}, 401)
                return
            if path.startswith(f"/Users/{state.user_id}/FavoriteItems/"):
                iid = path.rsplit("/", 1)[-1]
                state.favorites.add(iid)
                self._send_json({"IsFavorite": True})
                return
            if path == "/Playlists":
                new_id = f"pl-{len(state.playlists) + 1}"
                state.playlists[new_id] = {
                    "Id": new_id,
                    "Name": body.get("Name", "Nova"),
                    "Items": list(body.get("Ids") or []),
                }
                self._send_json({"Id": new_id})
                return
            if path.startswith("/Playlists/") and path.endswith("/Items"):
                pl_id = path.split("/")[2]
                ids = (qs.get("Ids") or [""])[0].split(",")
                if pl_id in state.playlists:
                    for iid in ids:
                        if iid and iid not in state.playlists[pl_id]["Items"]:
                            state.playlists[pl_id]["Items"].append(iid)
                self._send_json({})
                return
            if path.startswith("/Sessions/Playing"):
                state.reports.append((path, body))
                self._send_json({})
                return
            self._send_json({"error": "not_found"}, 404)

        def do_DELETE(self) -> None:  # noqa: N802
            parsed = urlparse(self.path)
            path = parsed.path
            qs = parse_qs(parsed.query)
            if not self._authed():
                self._send_json({"error": "unauthorized"}, 401)
                return
            if path.startswith(f"/Users/{state.user_id}/FavoriteItems/"):
                iid = path.rsplit("/", 1)[-1]
                state.favorites.discard(iid)
                self._send_json({"IsFavorite": False})
                return
            if path.startswith("/Playlists/") and path.endswith("/Items"):
                pl_id = path.split("/")[2]
                entries = (qs.get("EntryIds") or [""])[0].split(",")
                remove_ids = {e.removeprefix("entry-") for e in entries}
                if pl_id in state.playlists:
                    state.playlists[pl_id]["Items"] = [
                        i for i in state.playlists[pl_id]["Items"] if i not in remove_ids
                    ]
                self._send_json({})
                return
            if path.startswith("/Items/"):
                pl_id = path.rsplit("/", 1)[-1]
                state.playlists.pop(pl_id, None)
                self._send_json({})
                return
            self._send_json({"error": "not_found"}, 404)

    server = HTTPServer(("127.0.0.1", 0), Handler)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    port = server.server_address[1]
    return server, f"http://127.0.0.1:{port}"


class SourcesTest(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="ii-sources-test-"))
        self.state_dir = self.tmp / "state"
        self.cache_dir = self.tmp / "cache"
        self.music_dir = self.tmp / "music"
        os.environ["II_MUSIC_SOURCES_CRED_BACKEND"] = "file"
        self.mgr = SourcesManager(state_dir=self.state_dir, cache_dir=self.cache_dir)

    def tearDown(self) -> None:
        self.mgr.close()
        shutil.rmtree(self.tmp, ignore_errors=True)

    def test_local_indexing_lyrics_playlists_settings(self) -> None:
        sub = self.music_dir / "ArtistA" / "Album1"
        track1 = sub / "track1.flac"
        track2 = sub / "track2.mp3"
        short_t = sub / "jingle.flac"
        _make_audio(track1, 35, "Neon Light", "Clara Ventura", "Noite", "MPB", "flac")
        _make_audio(track2, 32, "Noite Fria", "Clara Ventura", "Noite", "MPB", "mp3")
        _make_audio(short_t, 5, "Vinheta", "Clara Ventura", "Extras", "FX", "flac")
        untagged_t = sub / "raw_recording.flac"
        subprocess.run(
            [
                "ffmpeg", "-y", "-v", "quiet",
                "-f", "lavfi", "-i", "sine=frequency=220:duration=31",
                "-map_metadata", "-1", "-c:a", "flac", str(untagged_t),
            ],
            check=True,
        )

        # Sidecar cover & lyrics
        cover = sub / "cover.jpg"
        cover.write_bytes(b"\xff\xd8\xff\xe0dummy")
        lrc = sub / "track1.lrc"
        lrc.write_text("[00:00.00]Olha a luz\n[00:10.50]Brilhando na noite\n", encoding="utf-8")
        m3u = self.music_dir / "favoritas.m3u"
        m3u.write_text("#EXTM3U\nArtistA/Album1/track1.flac\n", encoding="utf-8")

        res = self.mgr.add_folder(str(self.music_dir))
        self.assertFalse(res["scanning"])
        self.assertEqual(len(res["folders"]), 1)
        self.assertEqual(res["folders"][0]["count"], 4)
        self.assertFalse(res["folders"][0]["offline"])

        cat = self.mgr.catalog("local")
        self.assertEqual(len(cat["tracks"]), 4)
        t1 = next(t for t in cat["tracks"] if t["filename"] == "track1.flac")
        self.assertTrue(t1["videoId"].startswith("local:"))
        self.assertEqual(t1["title"], "Neon Light")
        self.assertEqual(t1["artist"], "Clara Ventura")
        self.assertEqual(t1["album"], "Noite")
        self.assertEqual(t1["genre"], "MPB")
        self.assertEqual(t1["folder"], str(sub))
        self.assertIn("FLAC", t1["format"])
        self.assertTrue(t1["thumbnail"].startswith("file://"))
        self.assertFalse(t1["untagged"])
        tu = next(t for t in cat["tracks"] if t["filename"] == "raw_recording.flac")
        self.assertTrue(tu["untagged"])

        # .m3u playlist discovered and marked editable: False
        m3u_pl = next(p for p in cat["playlists"] if p["title"] == "favoritas")
        self.assertIs(m3u_pl["editable"], False)

        # skipShort hides 5s track
        res_skip = self.mgr.update_settings({"skipShort": True})
        self.assertEqual(res_skip["folders"][0]["count"], 3)
        self.assertEqual(len(self.mgr.catalog("local")["tracks"]), 3)

        # Lyrics
        lyr = self.mgr.lyrics(t1["videoId"])
        self.assertEqual(lyr["kind"], "synced")
        self.assertIn("Olha a luz", lyr["lyrics"])

        # Related
        rel = self.mgr.related(t1["videoId"])
        self.assertTrue(any(t["filename"] == "track2.mp3" for t in rel["tracks"]))

        # Like
        self.mgr.set_like(t1["videoId"], True)
        t1_after = next(t for t in self.mgr.catalog("local")["tracks"] if t["videoId"] == t1["videoId"])
        self.assertTrue(t1_after["liked"])

        # Playlist CRUD
        self.mgr.playlist_mutation({"source": "local", "action": "create", "title": "Teste Local", "videoId": t1["videoId"]})
        cat2 = self.mgr.catalog("local")
        pl = next(p for p in cat2["playlists"] if p["title"] == "Teste Local")
        self.assertIs(pl["editable"], True)
        self.assertEqual(pl["videoIds"], [t1["videoId"]])
        t2 = next(t for t in cat2["tracks"] if t["filename"] == "track2.mp3")
        self.mgr.playlist_mutation({"source": "local", "action": "add", "playlistId": pl["id"], "videoId": t2["videoId"]})
        self.mgr.playlist_mutation({"source": "local", "action": "remove", "playlistId": pl["id"], "videoId": t1["videoId"]})
        pl = next(p for p in self.mgr.catalog("local")["playlists"] if p["id"] == pl["id"])
        self.assertEqual(pl["videoIds"], [t2["videoId"]])
        self.mgr.playlist_mutation({"source": "local", "action": "delete", "playlistId": pl["id"]})
        self.assertFalse(any(p["id"] == pl["id"] for p in self.mgr.catalog("local")["playlists"]))

        # Resolve play alone does NOT increment playCount or update history
        stream = self.mgr.resolve_play(t1["videoId"])
        self.assertTrue(stream["isLocal"])
        self.assertEqual(stream["url"], str(track1.resolve()))
        cat3 = self.mgr.catalog("local")
        self.assertNotIn(t1["videoId"], cat3["history"])
        t1_p = next(t for t in cat3["tracks"] if t["videoId"] == t1["videoId"])
        self.assertEqual(t1_p["playCount"], 0)

        # Report "start" adds to recent history without incrementing playCount
        self.assertEqual(self.mgr.report_playback({"videoId": t1["videoId"], "event": "start", "position": 0, "paused": False}), {"ok": True})
        cat_start = self.mgr.catalog("local")
        self.assertEqual(cat_start["history"][0], t1["videoId"])
        t1_s = next(t for t in cat_start["tracks"] if t["videoId"] == t1["videoId"])
        self.assertEqual(t1_s["playCount"], 0)

        # Progress/stop are ignored for local tracks
        self.assertEqual(self.mgr.report_playback({"videoId": t1["videoId"], "event": "progress", "position": 10, "paused": False}), {"ok": False})
        self.assertEqual(self.mgr.report_playback({"videoId": t1["videoId"], "event": "stop", "position": 12, "paused": True}), {"ok": False})
        self.assertEqual(self.mgr.report_playback({"videoId": "local:missing1234", "event": "played", "position": 31, "paused": False}), {"ok": False})

        # Report "played" increments playCount and keeps track at top of history
        self.assertEqual(self.mgr.report_playback({"videoId": t1["videoId"], "event": "played", "position": 31, "paused": False}), {"ok": True})
        cat_played = self.mgr.catalog("local")
        self.assertEqual(cat_played["history"][0], t1["videoId"])
        t1_p = next(t for t in cat_played["tracks"] if t["videoId"] == t1["videoId"])
        self.assertEqual(t1_p["playCount"], 1)

        # Persistence across new manager instance
        mgr2 = SourcesManager(state_dir=self.state_dir, cache_dir=self.cache_dir)
        self.assertEqual(len(mgr2.catalog("local")["tracks"]), 3)
        mgr2.close()

        # Remove folder
        res_rm = self.mgr.remove_folder(str(self.music_dir))
        self.assertEqual(res_rm["folders"], [])
        self.assertEqual(self.mgr.catalog("local")["tracks"], [])

    def test_jellyfin_full_flow_and_no_token_leaks(self) -> None:
        state = MockJellyfinState()
        audio_file = self.tmp / "jf.flac"
        _make_audio(audio_file, 5, "Luz", "Clara", "Noite", "MPB", "flac")
        state.audio_bytes = audio_file.read_bytes()
        server, url = _start_mock_jellyfin(state)
        try:
            probe = self.mgr.probe(url)
            self.assertEqual(probe["name"], "Casa JF")
            self.assertEqual(probe["version"], "10.10.3")

            quick = self.mgr.quick(url)
            self.assertEqual(quick["code"], "482910")
            self.assertEqual(quick["secret"], "qc-secret-1")

            # Login with QuickConnect
            sources = self.mgr.login({"url": url, "quickSecret": quick["secret"]})
            self.assertEqual(len(sources["servers"]), 1)
            srv = sources["servers"][0]
            self.assertTrue(srv["id"].startswith("jf-"))
            self.assertFalse(srv["offline"])
            self.assertEqual(len(srv["libraries"]), 2)
            # Token MUST NOT appear in sources response or config.json
            self.assertNotIn(state.token, json.dumps(sources))
            cfg_raw = (self.state_dir / "config.json").read_text(encoding="utf-8")
            self.assertNotIn(state.token, cfg_raw)

            # Password login also works
            sources_pw = self.mgr.login({"url": url, "username": "ana", "password": "senha123"})
            self.assertEqual(len(sources_pw["servers"]), 1)
            self.assertNotIn("senha123", (self.state_dir / "config.json").read_text(encoding="utf-8"))

            sid = srv["id"]
            cat = self.mgr.catalog(sid)
            self.assertFalse(cat["offline"])
            self.assertEqual(len(cat["tracks"]), 2)
            self.assertEqual(len(cat["playlists"]), 1)
            self.assertEqual(cat["history"], [f"{sid}:item-1"])
            self.assertNotIn(state.token, json.dumps(cat))
            cache_raw = (self.state_dir / f"cache_{sid}.json").read_text(encoding="utf-8")
            self.assertNotIn(state.token, cache_raw)

            # Library filter invalidates old cache and filters tracks
            self.mgr.update_settings({"serverLibraries": {sid: ["lib-music"]}})
            self.assertFalse((self.state_dir / f"cache_{sid}.json").exists())
            cat_filtered = self.mgr.catalog(sid)
            self.assertFalse(cat_filtered["offline"])
            self.assertEqual(len(cat_filtered["tracks"]), 1)
            self.assertEqual(cat_filtered["tracks"][0]["title"], "Luz de Neon")

            # Like, lyrics, related
            vid = f"{sid}:item-1"
            self.mgr.set_like(vid, True)
            self.assertIn("item-1", state.favorites)
            self.mgr.set_like(vid, False)
            self.assertNotIn("item-1", state.favorites)

            lyr = self.mgr.lyrics(vid)
            self.assertEqual(lyr["kind"], "synced")
            self.assertIn("Linha dois", lyr["lyrics"])

            rel = self.mgr.related(vid)
            self.assertEqual(len(rel["tracks"]), 1)
            self.assertEqual(rel["tracks"][0]["videoId"], f"{sid}:item-2")

            # InstantMix uses /Songs/{itemId}/InstantMix when instantMix=True
            mix = self.mgr.related(vid, instant_mix=True)
            self.assertEqual(len(mix["tracks"]), 1)
            self.assertEqual(mix["tracks"][0]["videoId"], f"{sid}:item-mix")

            # InstantMix falls back to Similar when unsupported (404)
            mix_fb = self.mgr.related(f"{sid}:item-no-mix", instant_mix=True)
            self.assertEqual(len(mix_fb["tracks"]), 1)
            self.assertEqual(mix_fb["tracks"][0]["videoId"], f"{sid}:item-2")

            # Playlist mutations
            self.mgr.playlist_mutation({"source": sid, "action": "create", "title": "Roadtrip", "videoId": vid})
            pls = self.mgr.catalog(sid)["playlists"]
            road = next(p for p in pls if p["title"] == "Roadtrip")
            self.mgr.playlist_mutation({"source": sid, "action": "add", "playlistId": road["id"], "videoId": f"{sid}:item-2"})
            self.mgr.playlist_mutation({"source": sid, "action": "remove", "playlistId": road["id"], "videoId": vid})
            self.mgr.playlist_mutation({"source": sid, "action": "delete", "playlistId": road["id"]})

            # Resolve play quality modes — token in headers only, NEVER in URL
            for q, expected in [("original", "/stream?static=true"), ("320", "maxStreamingBitrate=320000"), ("128", "maxStreamingBitrate=128000")]:
                self.mgr.update_settings({"quality": q})
                st = self.mgr.resolve_play(vid)
                self.assertIn(expected, st["url"])
                self.assertNotIn(state.token, st["url"])
                self.assertEqual(st["headers"].get("X-Emby-Token"), state.token)

            # Report playback reflects PlayMethod for quality setting
            self.mgr.update_settings({"quality": "original"})
            self.mgr.report_playback({"videoId": vid, "event": "start", "position": 0, "paused": False})
            self.mgr.update_settings({"quality": "320"})
            self.mgr.report_playback({"videoId": vid, "event": "progress", "position": 12.5, "paused": False})
            self.mgr.report_playback({"videoId": vid, "event": "stop", "position": 20.0, "paused": True})
            self.assertEqual(len(state.reports), 3)
            self.assertEqual(state.reports[0][1]["PlayMethod"], "DirectStream")
            self.assertEqual(state.reports[1][1]["PlayMethod"], "Transcode")

            # Reconnect
            rec = self.mgr.reconnect_server(sid)
            self.assertFalse(rec["servers"][0]["offline"])

            # Offline cache fallback MUST return offline: True
            server.shutdown()
            server.server_close()
            cached_cat = self.mgr.catalog(sid)
            self.assertTrue(cached_cat["offline"])
            self.assertEqual(len(cached_cat["tracks"]), 1)
            self.assertTrue(self.mgr.sources()["servers"][0]["offline"])

            # Missing creds MUST return offline: True with empty catalog
            self.mgr.secrets.delete(sid)
            missing_cat = self.mgr.catalog(sid)
            self.assertTrue(missing_cat["offline"])
            self.assertEqual(missing_cat["tracks"], [])

            # Unknown serverId MUST fail before deleting any secret or cache file
            from sources import SourceError
            sentinel_cache = self.state_dir / "cache_jf-unknown99.json"
            sentinel_cache.write_text("{}", encoding="utf-8")
            with self.assertRaises(SourceError):
                self.mgr.remove_server("jf-unknown99")
            self.assertTrue(sentinel_cache.exists())
            sentinel_cache.unlink()

            # Remove server cleans up secret & cache
            rm = self.mgr.remove_server(sid)
            self.assertEqual(rm["servers"], [])
            self.assertFalse((self.state_dir / "secrets" / f"{sid}.json").exists())
            self.assertFalse((self.state_dir / f"cache_{sid}.json").exists())
        finally:
            try:
                server.shutdown()
                server.server_close()
            except Exception:  # noqa: BLE001
                pass

    def test_parse_lrc(self) -> None:
        parsed = parse_lrc("[00:01.50]Hello\n[00:04.00]World")
        self.assertEqual(parsed["kind"], "synced")
        self.assertEqual(len(parsed["lines"]), 2)
        self.assertEqual(parsed["lines"][0]["startMs"], 1500)
        self.assertEqual(parsed["lines"][1]["startMs"], 4000)

    TTML = """<?xml version="1.0"?>
<tt xmlns="http://www.w3.org/ns/ttml" xmlns:itunes="http://music.apple.com/lyric-ttml-internal"
    xmlns:ttm="http://www.w3.org/ns/ttml#metadata" itunes:timing="Word" xml:lang="en">
  <head><metadata><ttm:agent type="person" xml:id="v1"/>
    <iTunesMetadata xmlns="http://music.apple.com/lyric-ttml-internal" leadingSilence="0.180">
      <translations/><songwriters><songwriter>Some Writer</songwriter></songwriters>
    </iTunesMetadata></metadata></head>
  <body dur="0:10.000"><div begin="1.500" end="9.000">
    <p begin="1.500" end="4.000" ttm:agent="v1"><span begin="1.500" end="2.000">Hel</span><span begin="2.000" end="2.500">lo</span> <span begin="2.500" end="3.000">you</span><span ttm:role="x-bg"><span begin="3.000" end="3.500">(ooh</span> <span begin="3.500" end="4.000">ooh)</span></span></p>
    <p begin="1:02.250" end="1:04.000" ttm:agent="v1">Second line</p>
  </div></body></tt>"""

    def assert_ttml(self, parsed: dict) -> None:
        self.assertEqual((parsed["kind"], parsed.get("format")), ("synced", "ttml"))
        self.assertEqual([(ln["startMs"], ln["text"]) for ln in parsed["lines"]],
                         [(1500, "Hello you (ooh ooh)"), (62250, "Second line")])

    def test_ttml_is_parsed_wherever_it_comes_from(self) -> None:
        self.assert_ttml(parse_lyrics_text("\ufeff" + self.TTML))
        song = Path(self.enterContext(tempfile.TemporaryDirectory())) / "song.flac"
        _make_audio(song, 1, "T", "A", "B", "G")
        audio = mutagen.File(str(song))
        audio["LYRICS"] = self.TTML
        audio.save()
        self.mgr._index["local:ttml"] = {"path": str(song)}
        self.assert_ttml(self.mgr.lyrics("local:ttml"))
        audio.delete()
        for suffix in (".lrc", ".ttml"):
            sidecar = song.with_suffix(suffix)
            sidecar.write_text(self.TTML, encoding="utf-8")
            self.assert_ttml(self.mgr.lyrics("local:ttml"))
            sidecar.unlink()

        client = JellyfinClient.__new__(JellyfinClient)
        client.request = lambda *a, **k: {"Lyrics": [{"Text": ln} for ln in self.TTML.splitlines()]}
        self.assert_ttml(client.lyrics("http://x", "t", "id"))

    def test_ttml_never_shows_markup(self) -> None:
        untimed = parse_lyrics_text("<tt><body><div><p>One</p><p>Two</p></div></body></tt>")
        self.assertEqual((untimed["kind"], untimed["text"]), ("plain", "One\nTwo"))
        self.assertEqual(parse_lyrics_text("<tt><body><p>broken")["kind"], "unavailable")


if __name__ == "__main__":
    unittest.main()
