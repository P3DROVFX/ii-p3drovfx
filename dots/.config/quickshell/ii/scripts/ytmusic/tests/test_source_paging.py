#!/usr/bin/env python3
"""Offline hardening tests for Jellyfin paging, Fields, redirects, URL validation,
library selection, account-isolated offline cache, and token isolation.
"""

from __future__ import annotations

import json
import os
import shutil
import sys
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from urllib.parse import parse_qs, urlparse

# Ensure scripts/ytmusic is importable regardless of invocation cwd
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

from sources import (  # noqa: E402
    JELLYFIN_TRACK_FIELDS,
    JellyfinClient,
    SourceError,
    SourcesManager,
    _account_cache_key,
    _normalize_url,
)

# Valid Jellyfin ItemFields members allowed by this client
ALLOWED_FIELDS = {
    "Genres",
    "DateCreated",
    "MediaSources",
    "Path",
    "PrimaryImageAspectRatio",
}
INVALID_FIELDS = {"UserData", "AlbumArtist", "Artists", "Album"}


def _make_track(idx: int, parent_id: str = "lib-1") -> dict:
    return {
        "Id": f"t-{idx:05d}",
        "Name": f"Track {idx}",
        "Artists": [f"Artist {idx % 10}"],
        "AlbumArtist": f"Artist {idx % 10}",
        "Album": f"Album {idx % 5}",
        "RunTimeTicks": 1_800_000_000,
        "Genres": ["Electronic"],
        "DateCreated": "2026-01-01T00:00:00Z",
        "ImageTags": {"Primary": "img"},
        "Path": f"/music/{parent_id}/track_{idx:05d}.flac",
        "MediaSources": [
            {
                "Container": "flac",
                "MediaStreams": [
                    {
                        "Type": "Audio",
                        "Codec": "flac",
                        "BitDepth": 16,
                        "SampleRate": 44100,
                    }
                ],
            }
        ],
        "UserData": {"IsFavorite": False, "PlayCount": 0},
        "ParentId": parent_id,
    }


def _start_server(handler_cls):
    server = HTTPServer(("127.0.0.1", 0), handler_cls)
    thread = threading.Thread(target=server.serve_forever, daemon=True)
    thread.start()
    return server, f"http://127.0.0.1:{server.server_address[1]}"


class UrlAndFieldsTest(unittest.TestCase):
    def test_normalize_url_rejects_credentials_and_query(self) -> None:
        bad_urls = [
            "",
            "   ",
            "ftp://example.com",
            "http://user:pass@127.0.0.1:8096",
            "https://user@127.0.0.1:8096",
            "http://:pass@127.0.0.1:8096",
            "http://@127.0.0.1:8096",
            "http://127.0.0.1:8096?api_key=secret",
            "https://example.com/jf?token=abc",
            "http://127.0.0.1:8096/jf;param=1",
        ]
        for raw in bad_urls:
            with self.subTest(raw=raw):
                with self.assertRaises(SourceError) as ctx:
                    _normalize_url(raw)
                self.assertEqual(ctx.exception.code, "invalid_url")

    def test_normalize_url_accepts_valid_urls(self) -> None:
        self.assertEqual(_normalize_url("http://127.0.0.1:8096/"), "http://127.0.0.1:8096")
        self.assertEqual(
            _normalize_url("https://jf.example.com/jellyfin/"),
            "https://jf.example.com/jellyfin",
        )

    def test_request_rejects_tampered_base_url(self) -> None:
        client = JellyfinClient("dev-1")
        with self.assertRaises(SourceError) as ctx:
            client.request("http://user:pass@127.0.0.1:8096?x=1", "/System/Info/Public")
        self.assertEqual(ctx.exception.code, "invalid_url")

    def test_fields_constant_valid_jellyfin_enum(self) -> None:
        fields = {f.strip() for f in JELLYFIN_TRACK_FIELDS.split(",") if f.strip()}
        self.assertTrue(fields)
        self.assertTrue(fields.issubset(ALLOWED_FIELDS), f"Unexpected fields: {fields - ALLOWED_FIELDS}")
        self.assertFalse(fields & INVALID_FIELDS, f"Invalid Jellyfin ItemFields: {fields & INVALID_FIELDS}")


class RedirectProtectionTest(unittest.TestCase):
    def test_redirects_never_followed_or_leak_auth_headers(self) -> None:
        leaked_requests: list[dict] = []

        class TargetHandler(BaseHTTPRequestHandler):
            def log_message(self, format: str, *args) -> None:  # noqa: A002
                return

            def do_GET(self) -> None:  # noqa: N802
                leaked_requests.append(
                    {
                        "path": self.path,
                        "authorization": self.headers.get("Authorization"),
                        "x_emby_token": self.headers.get("X-Emby-Token"),
                    }
                )
                body = b'{"ok": true}'
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

        target_srv, target_url = _start_server(TargetHandler)

        class RedirectHandler(BaseHTTPRequestHandler):
            def log_message(self, format: str, *args) -> None:  # noqa: A002
                return

            def do_GET(self) -> None:  # noqa: N802
                code = int(self.path.lstrip("/") or "302")
                self.send_response(code)
                self.send_header("Location", f"{target_url}/stolen")
                self.end_headers()

        redir_srv, redir_url = _start_server(RedirectHandler)
        try:
            client = JellyfinClient("dev-redirect")
            for status in (301, 302, 303, 307, 308):
                with self.subTest(status=status):
                    with self.assertRaises(SourceError):
                        client.request(redir_url, f"/{status}", token="super-secret-token")
            self.assertEqual(leaked_requests, [], f"Auth leaked to redirect target: {leaked_requests}")
        finally:
            redir_srv.shutdown()
            redir_srv.server_close()
            target_srv.shutdown()
            target_srv.server_close()


class PagingAndFieldsMockTest(unittest.TestCase):
    def test_catalog_pages_past_2000_and_validates_fields(self) -> None:
        total_tracks = 2350
        all_tracks = [_make_track(i, "lib-music" if i < 2100 else "lib-vinyl") for i in range(total_tracks)]
        all_pl_items = [{"Id": f"t-{i:05d}", "PlaylistItemId": f"entry-{i:05d}"} for i in range(620)]
        seen_requests: list[tuple[str, dict]] = []
        removed_entries: list[str] = []

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, format: str, *args) -> None:  # noqa: A002
                return

            def _send(self, obj: dict, code: int = 200) -> None:
                raw = json.dumps(obj).encode("utf-8")
                self.send_response(code)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(raw)))
                self.end_headers()
                self.wfile.write(raw)

            def do_GET(self) -> None:  # noqa: N802
                parsed = urlparse(self.path)
                qs = parse_qs(parsed.query)
                seen_requests.append((parsed.path, qs))
                if "Fields" in qs:
                    req_fields = {f.strip() for f in qs["Fields"][0].split(",") if f.strip()}
                    bad = req_fields & INVALID_FIELDS
                    if bad:
                        self._send({"error": f"invalid fields: {sorted(bad)}"}, 400)
                        return
                if parsed.path == "/Users/u1/Items":
                    itype = (qs.get("IncludeItemTypes") or [""])[0]
                    start = int((qs.get("StartIndex") or ["0"])[0])
                    limit = int((qs.get("Limit") or ["500"])[0])
                    if itype == "Playlist":
                        self._send({"Items": [{"Id": "pl-big", "Name": "Big"}], "TotalRecordCount": 1})
                        return
                    if (qs.get("IsPlayed") or [""])[0] == "true":
                        self._send({"Items": [{"Id": "t-00001"}]})
                        return
                    parent = (qs.get("ParentId") or [""])[0]
                    pool = [t for t in all_tracks if not parent or t["ParentId"] == parent]
                    self._send(
                        {
                            "Items": pool[start : start + limit],
                            "TotalRecordCount": len(pool),
                        }
                    )
                    return
                if parsed.path == "/Playlists/pl-big/Items":
                    start = int((qs.get("StartIndex") or ["0"])[0])
                    limit = int((qs.get("Limit") or ["500"])[0])
                    self._send(
                        {
                            "Items": all_pl_items[start : start + limit],
                            "TotalRecordCount": len(all_pl_items),
                        }
                    )
                    return
                self._send({"error": "not_found"}, 404)

            def do_DELETE(self) -> None:  # noqa: N802
                parsed = urlparse(self.path)
                qs = parse_qs(parsed.query)
                if parsed.path == "/Playlists/pl-big/Items":
                    removed_entries.extend((qs.get("EntryIds") or [""])[0].split(","))
                    self._send({})
                    return
                self._send({"error": "not_found"}, 404)

        srv, url = _start_server(Handler)
        try:
            client = JellyfinClient("dev-paging")
            cat = client.catalog("jf-test", url, "u1", "tok-123", enabled_libs=None)
            self.assertEqual(len(cat["tracks"]), total_tracks)
            # Verify no token in returned catalog or thumbnails
            serialized = json.dumps(cat)
            self.assertNotIn("tok-123", serialized)
            # Verify playlist paging >500
            self.assertEqual(len(cat["playlists"]), 1)
            self.assertEqual(len(cat["playlists"][0]["videoIds"]), 620)
            # Verify multiple StartIndex requests were made
            audio_starts = [
                int((qs.get("StartIndex") or ["0"])[0])
                for path, qs in seen_requests
                if path == "/Users/u1/Items"
                and (qs.get("IncludeItemTypes") or [""])[0] == "Audio"
                and (qs.get("IsPlayed") or [""])[0] != "true"
            ]
            self.assertEqual(audio_starts, [0, 500, 1000, 1500, 2000])

            # Empty enabled_libs MUST return 0 tracks and not query Audio items
            seen_requests.clear()
            cat_empty = client.catalog("jf-test", url, "u1", "tok-123", enabled_libs=[])
            self.assertEqual(cat_empty["tracks"], [])
            audio_calls_for_empty = [
                qs
                for path, qs in seen_requests
                if path == "/Users/u1/Items"
                and (qs.get("IncludeItemTypes") or [""])[0] == "Audio"
                and (qs.get("IsPlayed") or [""])[0] != "true"
            ]
            self.assertEqual(audio_calls_for_empty, [])

            # Specific enabled library returns only its tracks (2100 > 2000!)
            cat_music = client.catalog("jf-test", url, "u1", "tok-123", enabled_libs=["lib-music"])
            self.assertEqual(len(cat_music["tracks"]), 2100)

            # Removing item beyond index 500 in playlist still works via paging
            client.playlist_action(url, "u1", "tok-123", "jf-test", "remove", "", "jf-test:pl:pl-big", "jf-test:t-00610")
            self.assertEqual(removed_entries, ["entry-00610"])
        finally:
            srv.shutdown()
            srv.server_close()

    def test_paging_stops_when_server_ignores_start_index(self) -> None:
        calls = 0

        class StuckHandler(BaseHTTPRequestHandler):
            def log_message(self, format: str, *args) -> None:  # noqa: A002
                return

            def do_GET(self) -> None:  # noqa: N802
                nonlocal calls
                calls += 1
                raw = json.dumps(
                    {
                        "Items": [_make_track(0), _make_track(1)],
                        "TotalRecordCount": 999999,
                    }
                ).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(raw)))
                self.end_headers()
                self.wfile.write(raw)

        srv, url = _start_server(StuckHandler)
        try:
            client = JellyfinClient("dev-stuck")
            items = client._paged_items(url, "/Users/u1/Items", {}, token="tok", page_size=2)
            self.assertEqual(len(items), 2)
            self.assertEqual(calls, 2)  # page 1 + repeated page 2 detected -> stop
        finally:
            srv.shutdown()
            srv.server_close()

    def test_paging_stops_on_empty_page_with_nonzero_total(self) -> None:
        calls = 0

        class EmptyHandler(BaseHTTPRequestHandler):
            def log_message(self, format: str, *args) -> None:  # noqa: A002
                return

            def do_GET(self) -> None:  # noqa: N802
                nonlocal calls
                calls += 1
                raw = json.dumps({"Items": [], "TotalRecordCount": 5000}).encode("utf-8")
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(raw)))
                self.end_headers()
                self.wfile.write(raw)

        srv, url = _start_server(EmptyHandler)
        try:
            client = JellyfinClient("dev-empty")
            items = client._paged_items(url, "/Users/u1/Items", {}, token="tok", page_size=500)
            self.assertEqual(items, [])
            self.assertEqual(calls, 1)
        finally:
            srv.shutdown()
            srv.server_close()


class AccountCacheIsolationTest(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp(prefix="ii-hardening-test-"))
        self.state_dir = self.tmp / "state"
        self.cache_dir = self.tmp / "cache"
        os.environ["II_MUSIC_SOURCES_CRED_BACKEND"] = "file"
        self.mgr = SourcesManager(state_dir=self.state_dir, cache_dir=self.cache_dir)

    def tearDown(self) -> None:
        self.mgr.close()
        shutil.rmtree(self.tmp, ignore_errors=True)

    def test_offline_cache_does_not_cross_accounts_and_no_token_leak(self) -> None:
        users = {
            "alice": {"id": "user-alice", "pw": "pw-a", "token": "tok-alice-secret", "tracks": [_make_track(1, "lib-a")]},
            "bob": {"id": "user-bob", "pw": "pw-b", "token": "tok-bob-secret", "tracks": [_make_track(2, "lib-b")]},
        }
        online = {"ok": True}

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, format: str, *args) -> None:  # noqa: A002
                return

            def _send(self, obj: dict, code: int = 200) -> None:
                raw = json.dumps(obj).encode("utf-8")
                self.send_response(code)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(raw)))
                self.end_headers()
                self.wfile.write(raw)

            def _user_for_token(self) -> str | None:
                tok = self.headers.get("X-Emby-Token", "")
                for info in users.values():
                    if tok == info["token"]:
                        return info["id"]
                return None

            def do_GET(self) -> None:  # noqa: N802
                parsed = urlparse(self.path)
                if parsed.path == "/System/Info/Public":
                    self._send({"ServerName": "MultiUser JF", "Version": "10.10.3"})
                    return
                if not online["ok"]:
                    self._send({"error": "down"}, 503)
                    return
                uid = self._user_for_token()
                if not uid:
                    self._send({"error": "unauth"}, 401)
                    return
                if parsed.path == f"/Users/{uid}/Views":
                    lib_id = "lib-a" if uid == "user-alice" else "lib-b"
                    self._send({"Items": [{"Id": lib_id, "Name": lib_id, "CollectionType": "music"}]})
                    return
                if parsed.path == f"/Users/{uid}/Items":
                    qs = parse_qs(parsed.query)
                    if (qs.get("IncludeItemTypes") or [""])[0] == "Playlist":
                        self._send({"Items": []})
                        return
                    if (qs.get("IsPlayed") or [""])[0] == "true":
                        self._send({"Items": []})
                        return
                    info = next(v for v in users.values() if v["id"] == uid)
                    self._send({"Items": info["tracks"], "TotalRecordCount": len(info["tracks"])})
                    return
                self._send({"error": "not_found"}, 404)

            def do_POST(self) -> None:  # noqa: N802
                length = int(self.headers.get("Content-Length") or 0)
                body = json.loads(self.rfile.read(length).decode("utf-8")) if length else {}
                if self.path == "/Users/AuthenticateByName":
                    name = body.get("Username")
                    info = users.get(name)
                    if info and body.get("Pw") == info["pw"]:
                        self._send({"AccessToken": info["token"], "User": {"Id": info["id"], "Name": name}})
                        return
                    self._send({"error": "bad"}, 401)
                    return
                self._send({"error": "not_found"}, 404)

        srv, url = _start_server(Handler)
        try:
            # Alice logs in, filters library, populates cache
            s_alice = self.mgr.login({"url": url, "username": "alice", "password": "pw-a"})
            sid = s_alice["servers"][0]["id"]
            self.assertNotIn("tok-alice-secret", json.dumps(s_alice))
            self.mgr.update_settings({"serverLibraries": {sid: ["lib-a"]}})
            cat_alice = self.mgr.catalog(sid)
            self.assertEqual(len(cat_alice["tracks"]), 1)
            self.assertEqual(cat_alice["tracks"][0]["title"], "Track 1")

            # Empty libraries respected via update_settings + sources()
            s_empty = self.mgr.update_settings({"serverLibraries": {sid: []}})
            self.assertFalse(s_empty["servers"][0]["libraries"][0]["enabled"])
            self.assertEqual(self.mgr.catalog(sid)["tracks"], [])
            # Restore Alice's track cache before switching account
            self.mgr.update_settings({"serverLibraries": {sid: ["lib-a"]}})
            self.assertEqual(len(self.mgr.catalog(sid)["tracks"]), 1)

            # Switch to Bob: Alice's cache & library filter MUST be cleared
            s_bob = self.mgr.login({"url": url, "username": "bob", "password": "pw-b"})
            self.assertNotIn("tok-bob-secret", json.dumps(s_bob))
            self.assertTrue(s_bob["servers"][0]["libraries"][0]["enabled"])
            cache_file = self.state_dir / f"cache_{sid}.json"
            self.assertFalse(cache_file.exists())

            # Simulate a stale cache file from Alice remaining on disk when Bob is offline
            online["ok"] = False
            cache_file.write_text(
                json.dumps(
                    {
                        "_account": _account_cache_key(sid, "user-alice"),
                        "tracks": cat_alice["tracks"],
                        "playlists": [],
                        "history": [],
                    }
                ),
                encoding="utf-8",
            )
            with self.assertRaises(SourceError):
                self.mgr.catalog(sid)

            # Missing creds must return empty catalog, never another account's cache
            self.mgr.secrets.delete(sid)
            cat_no_creds = self.mgr.catalog(sid)
            self.assertEqual(
                cat_no_creds,
                {
                    "tracks": [],
                    "playlists": [],
                    "history": [],
                    "offline": True,
                    "offlineReason": "auth_failed",
                    "cachedAt": 0,
                },
            )

            # Config never leaked tokens
            cfg_text = (self.state_dir / "config.json").read_text(encoding="utf-8")
            self.assertNotIn("tok-alice-secret", cfg_text)
            self.assertNotIn("tok-bob-secret", cfg_text)
        finally:
            srv.shutdown()
            srv.server_close()


if __name__ == "__main__":
    unittest.main()
