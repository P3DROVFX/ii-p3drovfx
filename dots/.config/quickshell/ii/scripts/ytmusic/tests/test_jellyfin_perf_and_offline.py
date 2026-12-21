"""Isolated tests for Jellyfin catalog performance (revision/TTL) and offline diagnostics."""

from __future__ import annotations

import os
import sys
import tempfile
import unittest
import urllib.error
import urllib.parse
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))
import sources  # noqa: E402


class FakeJellyfinTransport:
    """In-memory Jellyfin request router that counts every HTTP request."""

    def __init__(self, playlist_count: int = 20, include_revision: bool = True):
        self.include_revision = include_revision
        self.tracks = [
            {
                "Id": f"trk-{i}",
                "Name": f"Track {i}",
                "Artists": ["Artist A"],
                "Album": "Album 1",
                "AlbumId": "alb-1",
                "RunTimeTicks": 180_000_000,
                "UserData": {"PlayCount": 0, "IsFavorite": False},
            }
            for i in range(5)
        ]
        self.playlists = [
            {
                "Id": f"pl-{i}",
                "Name": f"Playlist {i}",
                "CanEdit": True,
                "CanDelete": True,
                "Etag": f"etag-{i}-v1",
                "ChildCount": 1,
                "DateLastMediaAdded": "2026-12-01T10:00:00Z",
            }
            for i in range(playlist_count)
        ]
        self.playlist_entries = {
            f"pl-{i}": [{"Id": "trk-0", "PlaylistItemId": f"ent-{i}-0"}]
            for i in range(playlist_count)
        }
        self.history = [{"Id": "trk-0"}]
        self.calls: list[tuple[str, str]] = []
        self.fail_playlist_ids: set[str] = set()
        self.fail_playlist_list = False
        self.reject_playlist_fields = False
        self.fail_history = False
        self.global_error: Exception | None = None

    def reset_calls(self) -> None:
        self.calls.clear()

    def playlist_item_calls(self) -> list[str]:
        return [path for method, path in self.calls if method == "GET" and path.startswith("/Playlists/") and "/Items" in path]

    def __call__(self, base_url, path, method="GET", body=None, token=None, timeout=10.0):
        self.calls.append((method, path))
        if self.global_error is not None:
            raise self.global_error

        parsed = urllib.parse.urlparse(path)
        qs = urllib.parse.parse_qs(parsed.query)

        if method == "GET" and parsed.path.endswith("/Items") and parsed.path.startswith("/Users/"):
            item_type = (qs.get("IncludeItemTypes") or [""])[0]
            if item_type == "Playlist":
                if self.fail_playlist_list:
                    raise sources.SourceError("server_error")
                if self.reject_playlist_fields and qs.get("Fields"):
                    raise sources.SourceError("server_error")
                out = []
                for pl in self.playlists:
                    row = {
                        "Id": pl["Id"],
                        "Name": pl["Name"],
                    }
                    if "CanEdit" in pl:
                        row["CanEdit"] = pl["CanEdit"]
                    if "CanDelete" in pl:
                        row["CanDelete"] = pl["CanDelete"]
                    if self.include_revision:
                        for key in ("Etag", "ChildCount", "DateLastMediaAdded", "DateCreated"):
                            if key in pl:
                                row[key] = pl[key]
                    out.append(row)
                return {"Items": out, "TotalRecordCount": len(out)}
            if (qs.get("IsPlayed") or [""])[0] == "true":
                if self.fail_history:
                    raise sources.SourceError("server_offline", reason="timeout")
                return {"Items": list(self.history), "TotalRecordCount": len(self.history)}
            if item_type == "Audio":
                parent_id = (qs.get("ParentId") or [""])[0]
                if parent_id == "lib-b":
                    items = [self.tracks[0]]
                else:
                    items = list(self.tracks)
                return {"Items": items, "TotalRecordCount": len(items)}

        if parsed.path.startswith("/Playlists/") and parsed.path.endswith("/Items"):
            pl_id = urllib.parse.unquote(parsed.path.split("/")[2])
            if method == "GET":
                if pl_id in self.fail_playlist_ids:
                    raise sources.SourceError("server_error")
                entries = list(self.playlist_entries.get(pl_id, []))
                return {"Items": entries, "TotalRecordCount": len(entries)}
            if method == "POST":
                item_id = (qs.get("Ids") or [""])[0]
                entries = self.playlist_entries.setdefault(pl_id, [])
                entries.append({"Id": item_id, "PlaylistItemId": f"ent-{pl_id}-{len(entries)}"})
                for pl in self.playlists:
                    if pl["Id"] == pl_id:
                        pl["ChildCount"] = len(entries)
                        pl["Etag"] = f"etag-{pl_id}-v{len(entries) + 1}"
                return {}
            if method == "DELETE":
                entry_id = (qs.get("EntryIds") or [""])[0]
                entries = self.playlist_entries.get(pl_id, [])
                self.playlist_entries[pl_id] = [e for e in entries if e["PlaylistItemId"] != entry_id]
                for pl in self.playlists:
                    if pl["Id"] == pl_id:
                        pl["ChildCount"] = len(self.playlist_entries[pl_id])
                        pl["Etag"] = f"etag-{pl_id}-del"
                return {}

        if method == "DELETE" and parsed.path.startswith("/Items/"):
            pl_id = urllib.parse.unquote(parsed.path.split("/")[2])
            self.playlists = [pl for pl in self.playlists if pl["Id"] != pl_id]
            self.playlist_entries.pop(pl_id, None)
            return {}

        return {"Items": [], "TotalRecordCount": 0}


class TestJellyfinPerfAndOffline(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.state_dir = Path(self._tmp.name) / "state"
        self.cache_dir = Path(self._tmp.name) / "cache"
        os.environ["II_MUSIC_SOURCES_CRED_BACKEND"] = "file"
        self.mgr = sources.SourcesManager(state_dir=self.state_dir, cache_dir=self.cache_dir)
        self.url = "https://jellyfin.example.test"
        self.sid = sources._server_id(self.url)
        self.mgr._config["servers"].append(
            {
                "id": self.sid,
                "name": "Home JF",
                "url": self.url,
                "username": "alice",
                "offline": False,
                "libraries": [{"id": "lib-a", "name": "Music A"}, {"id": "lib-b", "name": "Music B"}],
                "enabledLibraries": None,
            }
        )
        self.mgr._save_config()
        self.mgr.secrets.save(self.sid, "secret-token-value", "user-alice")

    def tearDown(self) -> None:
        self.mgr.close()
        self._tmp.cleanup()

    def test_revision_reuse_reduces_requests_and_force_reloads(self) -> None:
        transport = FakeJellyfinTransport(playlist_count=25, include_revision=True)
        with mock.patch.object(self.mgr.jf, "request", side_effect=transport):
            # 1) Cold load: 1 tracks + 1 playlist list + 25 playlist items + 1 history = 28 requests
            cat1 = self.mgr.catalog(self.sid)
            self.assertFalse(cat1["offline"])
            self.assertEqual(len(cat1["playlists"]), 25)
            self.assertGreater(cat1.get("cachedAt", 0), 0)
            self.assertEqual(len(transport.calls), 28)
            self.assertEqual(len(transport.playlist_item_calls()), 25)

            # Ensure no internal keys leak in top-level or playlist DTOs
            for key in cat1:
                self.assertFalse(key.startswith("_"), f"Leaked key: {key}")
            for pl in cat1["playlists"]:
                for key in pl:
                    self.assertFalse(key.startswith("_"), f"Leaked playlist key: {key}")
                self.assertEqual(set(pl.keys()) & {"id", "title", "videoIds", "entryIds"}, {"id", "title", "videoIds", "entryIds"})

            # 2) Warm reload with unchanged revisions: 1 tracks + 1 playlist list + 0 playlist items + 1 history = 3 requests
            transport.reset_calls()
            cat2 = self.mgr.catalog(self.sid)
            self.assertEqual(len(transport.calls), 3)
            self.assertEqual(len(transport.playlist_item_calls()), 0)
            self.assertEqual(cat2["playlists"], cat1["playlists"])

            # 3) Server changes one playlist revision & renames/locks another (metadata only)
            transport.playlists[3]["Etag"] = "etag-3-v2"
            transport.playlists[3]["ChildCount"] = 2
            transport.playlist_entries["pl-3"].append({"Id": "trk-1", "PlaylistItemId": "ent-3-1"})
            transport.playlists[7]["Name"] = "Renamed 7"
            transport.playlists[7]["CanEdit"] = False
            transport.reset_calls()
            cat3 = self.mgr.catalog(self.sid)
            self.assertEqual(len(transport.calls), 4)
            self.assertEqual(len(transport.playlist_item_calls()), 1)
            self.assertIn("/Playlists/pl-3/Items", transport.playlist_item_calls()[0])
            by_id = {p["id"]: p for p in cat3["playlists"]}
            self.assertEqual(len(by_id[f"{self.sid}:pl:pl-3"]["videoIds"]), 2)
            self.assertEqual(by_id[f"{self.sid}:pl:pl-7"]["title"], "Renamed 7")
            self.assertFalse(by_id[f"{self.sid}:pl:pl-7"]["editable"])

            # 4) Explicit force: true via handle() re-fetches all 25 playlists
            transport.reset_calls()
            cat4 = self.mgr.handle({"op": "sourceCatalog", "source": self.sid, "force": True})
            self.assertEqual(len(transport.calls), 28)
            self.assertEqual(len(transport.playlist_item_calls()), 25)
            self.assertEqual(len(cat4["playlists"]), 25)

    def test_ttl_fallback_without_revision_metadata(self) -> None:
        transport = FakeJellyfinTransport(playlist_count=10, include_revision=False)
        with mock.patch.object(self.mgr.jf, "request", side_effect=transport):
            with mock.patch.object(sources.time, "time", return_value=1_700_000_000):
                self.mgr.catalog(self.sid)
                self.assertEqual(len(transport.playlist_item_calls()), 10)

            # Within 30s TTL: 0 playlist item requests
            transport.reset_calls()
            with mock.patch.object(sources.time, "time", return_value=1_700_000_010):
                self.mgr.catalog(self.sid)
                self.assertEqual(len(transport.playlist_item_calls()), 0)

            # After 30s TTL: re-fetches all 10 playlists
            transport.reset_calls()
            with mock.patch.object(sources.time, "time", return_value=1_700_000_045):
                self.mgr.catalog(self.sid)
                self.assertEqual(len(transport.playlist_item_calls()), 10)

    def test_mutation_invalidates_only_target_playlist(self) -> None:
        transport = FakeJellyfinTransport(playlist_count=15, include_revision=True)
        with mock.patch.object(self.mgr.jf, "request", side_effect=transport):
            self.mgr.catalog(self.sid)
            transport.reset_calls()

            # Mutate pl-2
            mut = self.mgr.playlist_mutation(
                {
                    "source": self.sid,
                    "action": "add",
                    "playlistId": f"{self.sid}:pl:pl-2",
                    "videoId": f"{self.sid}:trk-2",
                }
            )
            self.assertTrue(mut["saved"])
            self.assertEqual(len(mut["playlist"]["videoIds"]), 2)

            # Subsequent catalog reload re-checks only pl-2 (1 playlist item call, not 15)
            transport.reset_calls()
            cat = self.mgr.catalog(self.sid)
            self.assertEqual(len(transport.playlist_item_calls()), 1)
            self.assertIn("/Playlists/pl-2/Items", transport.playlist_item_calls()[0])
            by_id = {p["id"]: p for p in cat["playlists"]}
            self.assertEqual(len(by_id[f"{self.sid}:pl:pl-2"]["videoIds"]), 2)

    def test_mutation_refresh_failure_invalidates_target_playlist(self) -> None:
        transport = FakeJellyfinTransport(playlist_count=5, include_revision=False)
        with mock.patch.object(self.mgr.jf, "request", side_effect=transport):
            with mock.patch.object(sources.time, "time", return_value=1_700_000_000):
                self.mgr.catalog(self.sid)
                transport.fail_playlist_ids.add("pl-1")
                mut = self.mgr.playlist_mutation(
                    {
                        "source": self.sid,
                        "action": "add",
                        "playlistId": f"{self.sid}:pl:pl-1",
                        "videoId": f"{self.sid}:trk-2",
                    }
                )
                self.assertTrue(mut["saved"])
                self.assertTrue(mut.get("refreshPending"))

            # Within TTL, pl-1 MUST still be retried while the other 4 stay cached
            transport.fail_playlist_ids.clear()
            transport.reset_calls()
            with mock.patch.object(sources.time, "time", return_value=1_700_000_005):
                cat = self.mgr.catalog(self.sid)
                self.assertEqual(len(transport.playlist_item_calls()), 1)
                self.assertIn("/Playlists/pl-1/Items", transport.playlist_item_calls()[0])
                by_id = {p["id"]: p for p in cat["playlists"]}
                self.assertEqual(len(by_id[f"{self.sid}:pl:pl-1"]["videoIds"]), 2)

    def test_partial_failure_preserves_last_valid_and_retries_only_failed(self) -> None:
        transport = FakeJellyfinTransport(playlist_count=6, include_revision=True)
        with mock.patch.object(self.mgr.jf, "request", side_effect=transport):
            self.mgr.catalog(self.sid)

            # Fail pl-4 on server, but while revision matches it is reused without hitting the endpoint
            transport.fail_playlist_ids.add("pl-4")
            transport.reset_calls()
            cat_reused = self.mgr.catalog(self.sid)
            self.assertNotIn("partial", cat_reused)
            self.assertEqual(len(transport.playlist_item_calls()), 0)

            # Now change pl-4 revision so it attempts fetch and fails -> preserves cached pl-4 with stale=True
            transport.playlists[4]["Etag"] = "etag-4-broken"
            transport.reset_calls()
            cat_partial2 = self.mgr.catalog(self.sid)
            self.assertTrue(cat_partial2.get("partial"))
            self.assertEqual(len(transport.playlist_item_calls()), 1)
            by_id = {p["id"]: p for p in cat_partial2["playlists"]}
            self.assertTrue(by_id[f"{self.sid}:pl:pl-4"].get("stale"))
            self.assertEqual(by_id[f"{self.sid}:pl:pl-4"]["videoIds"], [f"{self.sid}:trk-0"])

            # Recovery: pl-4 is retried even without another revision change
            transport.fail_playlist_ids.clear()
            transport.reset_calls()
            cat_ok = self.mgr.catalog(self.sid)
            self.assertNotIn("partial", cat_ok)
            self.assertEqual(len(transport.playlist_item_calls()), 1)
            self.assertIn("/Playlists/pl-4/Items", transport.playlist_item_calls()[0])
            by_id_ok = {p["id"]: p for p in cat_ok["playlists"]}
            self.assertNotIn("stale", by_id_ok[f"{self.sid}:pl:pl-4"])

    def test_partial_failure_playlist_list_and_history_preserve_cache(self) -> None:
        transport = FakeJellyfinTransport(playlist_count=3, include_revision=True)
        with mock.patch.object(self.mgr.jf, "request", side_effect=transport):
            cat1 = self.mgr.catalog(self.sid)
            self.assertEqual(cat1["history"], [f"{self.sid}:trk-0"])

            transport.fail_playlist_list = True
            transport.fail_history = True
            cat2 = self.mgr.catalog(self.sid)
            self.assertTrue(cat2.get("partial"))
            self.assertEqual(len(cat2["playlists"]), 3)
            self.assertTrue(all(p.get("stale") for p in cat2["playlists"]))
            self.assertEqual(cat2["history"], [f"{self.sid}:trk-0"])

    def test_account_and_library_isolation(self) -> None:
        transport = FakeJellyfinTransport(playlist_count=4, include_revision=True)
        with mock.patch.object(self.mgr.jf, "request", side_effect=transport):
            self.mgr.catalog(self.sid)
            self.assertEqual(len(transport.playlist_item_calls()), 4)

            # Different account on same server must NOT reuse cached playlists
            self.mgr.secrets.save(self.sid, "bob-token", "user-bob")
            transport.reset_calls()
            self.mgr.catalog(self.sid)
            self.assertEqual(len(transport.playlist_item_calls()), 4)

            # Changing enabled libraries must NOT reuse cached playlists
            self.mgr.update_settings({"serverLibraries": {self.sid: ["lib-b"]}})
            transport.reset_calls()
            cat_lib_b = self.mgr.catalog(self.sid)
            self.assertEqual(len(cat_lib_b["tracks"]), 1)
            self.assertEqual(len(transport.playlist_item_calls()), 4)

    def test_offline_diagnostics_stable_codes_without_sensitive_text(self) -> None:
        transport = FakeJellyfinTransport(playlist_count=2, include_revision=True)
        with mock.patch.object(self.mgr.jf, "request", side_effect=transport):
            with mock.patch.object(sources.time, "time", return_value=1_700_001_234):
                ok = self.mgr.catalog(self.sid)
                self.assertEqual(ok["cachedAt"], 1_700_001_234)
                self.assertFalse(ok["offline"])

            for exc, expected_reason in [
                (sources.SourceError("auth_failed"), "auth_failed"),
                (sources.SourceError("server_offline", reason="timeout"), "timeout"),
                (sources.SourceError("server_offline", reason="network_error"), "network_error"),
                (sources.SourceError("server_error"), "server_error"),
            ]:
                transport.global_error = exc
                cat = self.mgr.catalog(self.sid)
                self.assertTrue(cat["offline"])
                self.assertEqual(cat["offlineReason"], expected_reason)
                self.assertEqual(cat["cachedAt"], 1_700_001_234)
                self.assertEqual(len(cat["tracks"]), 5)
                self.assertNotIn("secret-token-value", str(cat))

        # Missing credentials returns stable auth_failed code with cachedAt=0
        self.mgr.secrets.delete(self.sid)
        missing = self.mgr.catalog(self.sid)
        self.assertTrue(missing["offline"])
        self.assertEqual(missing["offlineReason"], "auth_failed")
        self.assertEqual(missing["cachedAt"], 0)
        self.assertEqual(missing["tracks"], [])

    def test_ttl_bounds_revision_catches_reorder_without_renewing_fetched_at(self) -> None:
        transport = FakeJellyfinTransport(playlist_count=4, include_revision=True)
        # Same count and unchanged Etag/DateCreated/DateLastMediaAdded
        transport.playlist_entries["pl-0"] = [
            {"Id": "trk-0", "PlaylistItemId": "ent-0-a"},
            {"Id": "trk-1", "PlaylistItemId": "ent-0-b"},
        ]
        transport.playlists[0]["ChildCount"] = 2
        transport.playlists[0]["DateCreated"] = "2026-12-01T09:00:00Z"

        with mock.patch.object(self.mgr.jf, "request", side_effect=transport):
            with mock.patch.object(sources.time, "time", return_value=1_700_000_000):
                cat1 = self.mgr.catalog(self.sid)
                self.assertEqual(len(transport.playlist_item_calls()), 4)
                pl0_1 = next(p for p in cat1["playlists"] if p["id"] == f"{self.sid}:pl:pl-0")
                self.assertEqual(pl0_1["videoIds"], [f"{self.sid}:trk-0", f"{self.sid}:trk-1"])

            # Reorder pl-0 on server keeping identical counts, Etag, DateCreated, DateLastMediaAdded
            transport.playlist_entries["pl-0"] = [
                {"Id": "trk-1", "PlaylistItemId": "ent-0-b"},
                {"Id": "trk-0", "PlaylistItemId": "ent-0-a"},
            ]

            # Hit at t+15 reuses cache and MUST NOT renew fetchedAt
            transport.reset_calls()
            with mock.patch.object(sources.time, "time", return_value=1_700_000_015):
                cat_hit = self.mgr.catalog(self.sid)
                self.assertEqual(len(transport.playlist_item_calls()), 0)
                pl0_hit = next(p for p in cat_hit["playlists"] if p["id"] == f"{self.sid}:pl:pl-0")
                self.assertEqual(pl0_hit["videoIds"], [f"{self.sid}:trk-0", f"{self.sid}:trk-1"])
            cached = sources._read_json(self.mgr._server_cache_path(self.sid), {})
            self.assertEqual(cached["_playlistMeta"][f"{self.sid}:pl:pl-0"]["fetchedAt"], 1_700_000_000)

            # At t+31 (past 30s TTL from original fetchedAt, even though hit happened at t+15): refreshes!
            transport.reset_calls()
            with mock.patch.object(sources.time, "time", return_value=1_700_000_031):
                cat_refreshed = self.mgr.catalog(self.sid)
                self.assertEqual(len(transport.playlist_item_calls()), 4)
                pl0_2 = next(p for p in cat_refreshed["playlists"] if p["id"] == f"{self.sid}:pl:pl-0")
                self.assertEqual(pl0_2["videoIds"], [f"{self.sid}:trk-1", f"{self.sid}:trk-0"])
                self.assertEqual(pl0_2["entryIds"], ["ent-0-b", "ent-0-a"])

    def test_playlist_fields_safe_and_retries_without_fields_on_rejection(self) -> None:
        self.assertEqual(sources.JELLYFIN_PLAYLIST_FIELDS, "DateCreated")
        transport = FakeJellyfinTransport(playlist_count=3, include_revision=True)
        transport.reject_playlist_fields = True
        with mock.patch.object(self.mgr.jf, "request", side_effect=transport):
            cat = self.mgr.catalog(self.sid)
            self.assertFalse(cat["offline"])
            self.assertNotIn("partial", cat)
            self.assertEqual(len(cat["playlists"]), 3)

        pl_list_calls = [
            path
            for method, path in transport.calls
            if method == "GET" and "IncludeItemTypes=Playlist" in path
        ]
        self.assertEqual(len(pl_list_calls), 2)
        self.assertIn("Fields=DateCreated", pl_list_calls[0])
        self.assertNotIn("Fields=", pl_list_calls[1])

    def test_partial_permissions_preserve_can_delete_false(self) -> None:
        transport = FakeJellyfinTransport(playlist_count=2, include_revision=True)
        transport.playlists[0]["CanEdit"] = True
        transport.playlists[0]["CanDelete"] = False
        with mock.patch.object(self.mgr.jf, "request", side_effect=transport):
            with mock.patch.object(sources.time, "time", return_value=1_700_000_000):
                cat1 = self.mgr.catalog(self.sid)
                pl0_1 = next(p for p in cat1["playlists"] if p["id"] == f"{self.sid}:pl:pl-0")
                self.assertTrue(pl0_1["editable"])
                self.assertFalse(pl0_1["canDelete"])

            # Subsequent metadata response omits CanDelete (partial permissions)
            del transport.playlists[0]["CanDelete"]
            transport.playlists[0]["Name"] = "Updated Title"
            transport.reset_calls()
            with mock.patch.object(sources.time, "time", return_value=1_700_000_005):
                cat2 = self.mgr.catalog(self.sid)
                self.assertEqual(len(transport.playlist_item_calls()), 0)
                pl0_2 = next(p for p in cat2["playlists"] if p["id"] == f"{self.sid}:pl:pl-0")
                self.assertEqual(pl0_2["title"], "Updated Title")
                self.assertTrue(pl0_2["editable"])
                self.assertIn("canDelete", pl0_2)
                self.assertFalse(pl0_2["canDelete"])

    def test_synthetic_100_playlists_cold_warm_changed_one(self) -> None:
        transport = FakeJellyfinTransport(playlist_count=100, include_revision=True)
        with mock.patch.object(self.mgr.jf, "request", side_effect=transport):
            with mock.patch.object(sources.time, "time", return_value=1_700_000_000):
                cat_cold = self.mgr.catalog(self.sid)
                cold_total = len(transport.calls)
                cold_pl_items = len(transport.playlist_item_calls())
                self.assertEqual(len(cat_cold["playlists"]), 100)
                self.assertEqual(cold_total, 103)
                self.assertEqual(cold_pl_items, 100)

            transport.reset_calls()
            with mock.patch.object(sources.time, "time", return_value=1_700_000_005):
                cat_warm = self.mgr.catalog(self.sid)
                warm_total = len(transport.calls)
                warm_pl_items = len(transport.playlist_item_calls())
                self.assertEqual(len(cat_warm["playlists"]), 100)
                self.assertEqual(warm_total, 3)
                self.assertEqual(warm_pl_items, 0)

            transport.playlists[42]["Etag"] = "etag-42-v2"
            transport.playlists[42]["ChildCount"] = 2
            transport.playlist_entries["pl-42"].append({"Id": "trk-1", "PlaylistItemId": "ent-42-1"})
            transport.reset_calls()
            with mock.patch.object(sources.time, "time", return_value=1_700_000_010):
                cat_one = self.mgr.catalog(self.sid)
                changed_total = len(transport.calls)
                changed_pl_items = len(transport.playlist_item_calls())
                self.assertEqual(len(cat_one["playlists"]), 100)
                self.assertEqual(changed_total, 4)
                self.assertEqual(changed_pl_items, 1)

    def test_request_classifies_timeout_and_network_error(self) -> None:
        client = sources.JellyfinClient("dev-1")
        with mock.patch.object(
            sources._NO_REDIRECT_OPENER, "open", side_effect=TimeoutError("timed out secret")
        ):
            with self.assertRaises(sources.SourceError) as ctx:
                client.request(self.url, "/System/Info/Public")
            self.assertEqual(ctx.exception.code, "server_offline")
            self.assertEqual(sources._offline_reason(ctx.exception), "timeout")

        with mock.patch.object(
            sources._NO_REDIRECT_OPENER,
            "open",
            side_effect=urllib.error.URLError(TimeoutError("connect timed out")),
        ):
            with self.assertRaises(sources.SourceError) as ctx:
                client.request(self.url, "/System/Info/Public")
            self.assertEqual(ctx.exception.code, "server_offline")
            self.assertEqual(sources._offline_reason(ctx.exception), "timeout")

        with mock.patch.object(
            sources._NO_REDIRECT_OPENER,
            "open",
            side_effect=urllib.error.URLError(OSError("name or service not known")),
        ):
            with self.assertRaises(sources.SourceError) as ctx:
                client.request(self.url, "/System/Info/Public")
            self.assertEqual(ctx.exception.code, "server_offline")
            self.assertEqual(sources._offline_reason(ctx.exception), "network_error")


if __name__ == "__main__":
    unittest.main()
