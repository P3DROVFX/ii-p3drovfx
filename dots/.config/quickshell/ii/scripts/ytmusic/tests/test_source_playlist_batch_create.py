#!/usr/bin/env python3
"""Isolated tests for batch sourcePlaylist action=create with videoIds."""

from __future__ import annotations

import sys
import tempfile
import unittest
import urllib.parse
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import sources  # noqa: E402


class _FakeBatchJellyfin(sources.JellyfinClient):
    def __init__(self) -> None:
        super().__init__("test-device")
        self.calls: list[tuple[str, str, dict | None]] = []
        self.playlist_items: dict[str, list[dict]] = {}
        self.playlist_meta: dict[str, dict] = {}
        self.next_created_id: str = "pl-batch-1"
        self.return_empty_create_id: bool = False
        self.fail_refresh_ids: set[str] = set()

    def request(self, base_url, path, method="GET", body=None, token=None, timeout=10.0):
        self.calls.append((method, path, body))
        clean_path, _, query = path.partition("?")
        if method == "POST" and clean_path == "/Playlists":
            if self.return_empty_create_id:
                return {}
            pl_id = self.next_created_id
            self.playlist_meta[pl_id] = {
                "Id": pl_id,
                "Name": (body or {}).get("Name", "Playlist"),
                "CanEdit": True,
            }
            self.playlist_items[pl_id] = [
                {"Id": iid, "PlaylistItemId": f"entry-{i}"}
                for i, iid in enumerate((body or {}).get("Ids") or [])
            ]
            return {"Id": pl_id}
        if method == "GET" and clean_path.startswith("/Playlists/") and clean_path.endswith("/Items"):
            pl_id = clean_path.split("/")[2]
            if pl_id in self.fail_refresh_ids:
                raise sources.SourceError("server_error")
            items = list(self.playlist_items.get(pl_id, []))
            qs = urllib.parse.parse_qs(query)
            start = int((qs.get("StartIndex") or ["0"])[0])
            limit = int((qs.get("Limit") or ["500"])[0])
            page = items[start : start + limit]
            return {"Items": page, "TotalRecordCount": len(items)}
        return {}


class TestSourcePlaylistBatchCreate(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        self.state_dir = self.root / "state"
        self.cache_dir = self.root / "cache"
        self.mgr = sources.SourcesManager(state_dir=self.state_dir, cache_dir=self.cache_dir)
        self.jf = _FakeBatchJellyfin()
        self.mgr.jf = self.jf
        self.sid = "jf-batch123"
        self.mgr._config["servers"].append(
            {
                "id": self.sid,
                "name": "Casa",
                "url": "http://jf.local:8096",
                "username": "pedro",
                "offline": False,
                "libraries": [],
                "enabledLibraries": None,
            }
        )
        self.mgr._save_config()
        self.mgr.secrets.save(self.sid, "tok-secret", "u1")

    def tearDown(self) -> None:
        self.mgr.close()
        self._tmp.cleanup()

    def test_local_batch_create_preserves_order_duplicates_and_unique_entry_ids(self) -> None:
        vids = [
            "local:track0001",
            "local:track0002",
            "local:track0001",
            "local:track0003",
            "local:track0002",
        ]
        res = self.mgr.handle(
            {
                "op": "sourcePlaylist",
                "source": "local",
                "action": "create",
                "title": "Fila Local",
                "videoIds": vids,
            }
        )
        self.assertTrue(res["saved"])
        pl = res["playlist"]
        self.assertEqual(res["playlistId"], pl["id"])
        self.assertEqual(pl["title"], "Fila Local")
        self.assertEqual(pl["videoIds"], vids)
        self.assertEqual(len(pl["entryIds"]), len(vids))
        self.assertEqual(len(set(pl["entryIds"])), len(vids))
        self.assertIs(pl["editable"], True)
        self.assertIs(pl["canDelete"], True)
        self.assertIs(pl["readOnly"], False)

        # Persists cleanly in catalog
        cat_pls = self.mgr.catalog("local")["playlists"]
        self.assertEqual(len(cat_pls), 1)
        self.assertEqual(cat_pls[0]["videoIds"], vids)
        self.assertEqual(cat_pls[0]["entryIds"], pl["entryIds"])

        # Removing one duplicate occurrence by entryId preserves the other
        rm = self.mgr.playlist_mutation(
            {
                "source": "local",
                "action": "remove",
                "playlistId": pl["id"],
                "videoId": "local:track0001",
                "entryId": pl["entryIds"][2],
            }
        )
        self.assertEqual(rm["playlistId"], pl["id"])
        self.assertEqual(
            rm["playlist"]["videoIds"],
            ["local:track0001", "local:track0002", "local:track0003", "local:track0002"],
        )

    def test_local_batch_create_validation_and_limits(self) -> None:
        invalid_payloads = [
            "local:track0001",
            {"a": "local:track0001"},
            123,
            [f"local:t{i:04d}" for i in range(sources.PLAYLIST_CREATE_MAX_ITEMS + 1)],
        ]
        for bad in invalid_payloads:
            with self.assertRaises(sources.SourceError) as ctx:
                self.mgr.playlist_mutation(
                    {"source": "local", "action": "create", "title": "Bad", "videoIds": bad}
                )
            self.assertEqual(ctx.exception.code, "invalid_request")

        invalid_id_lists = [
            ["local:good1", f"{self.sid}:foreign1"],
            ["local:good1", "dQw4w9WgXcQ"],
            ["local:good1", ""],
            ["local:good1", "   "],
            ["local:good1", None],
            ["local:good1", 42],
            ["local:good1", "local:album:abc"],
            ["local:good1", "local:bad/path"],
        ]
        for bad_ids in invalid_id_lists:
            with self.assertRaises(sources.SourceError) as ctx:
                self.mgr.playlist_mutation(
                    {"source": "local", "action": "create", "title": "BadIds", "videoIds": bad_ids}
                )
            self.assertEqual(ctx.exception.code, "invalid_id")

        self.assertEqual(self.mgr._local_state["playlists"], [])

        # Exactly max (2000) succeeds with repetitions and unique entryIds
        max_vids = [f"local:t{i % 250:04d}" for i in range(sources.PLAYLIST_CREATE_MAX_ITEMS)]
        res = self.mgr.playlist_mutation(
            {"source": "local", "action": "create", "title": "Max 2000", "videoIds": max_vids}
        )
        self.assertEqual(res["playlistId"], res["playlist"]["id"])
        self.assertEqual(res["playlist"]["videoIds"], max_vids)
        self.assertEqual(len(set(res["playlist"]["entryIds"])), sources.PLAYLIST_CREATE_MAX_ITEMS)

    def test_local_batch_create_empty_array_overrides_video_id(self) -> None:
        res = self.mgr.playlist_mutation(
            {
                "source": "local",
                "action": "create",
                "title": "Empty",
                "videoId": "local:ignored1",
                "videoIds": [],
            }
        )
        self.assertEqual(res["playlistId"], res["playlist"]["id"])
        self.assertEqual(res["playlist"]["videoIds"], [])
        self.assertEqual(res["playlist"]["entryIds"], [])

    def test_local_create_save_failure_rolls_back_without_duplicate(self) -> None:
        with mock.patch.object(self.mgr, "_save_local_state", side_effect=OSError("disk full")):
            with self.assertRaises(OSError):
                self.mgr.playlist_mutation(
                    {
                        "source": "local",
                        "action": "create",
                        "title": "Retry Safe",
                        "videoIds": ["local:a1"],
                    }
                )
        self.assertEqual(self.mgr._local_state["playlists"], [])

        # Retry succeeds with a single playlist
        res = self.mgr.playlist_mutation(
            {
                "source": "local",
                "action": "create",
                "title": "Retry Safe",
                "videoIds": ["local:a1"],
            }
        )
        self.assertEqual(len(self.mgr._local_state["playlists"]), 1)
        self.assertEqual(res["playlistId"], res["playlist"]["id"])

    def test_local_legacy_create_calls_preserved(self) -> None:
        empty = self.mgr.playlist_mutation({"source": "local", "action": "create", "title": "Legacy Empty"})
        self.assertTrue(empty["saved"])
        self.assertEqual(empty["playlistId"], empty["playlist"]["id"])
        self.assertEqual(empty["playlist"]["videoIds"], [])

        single = self.mgr.playlist_mutation(
            {"source": "local", "action": "create", "title": "Legacy One", "videoId": "local:single1"}
        )
        self.assertTrue(single["saved"])
        self.assertEqual(single["playlistId"], single["playlist"]["id"])
        self.assertEqual(single["playlist"]["videoIds"], ["local:single1"])
        self.assertEqual(len(single["playlist"]["entryIds"]), 1)

    def test_jellyfin_batch_create_uses_body_ids_and_preserves_order_and_dups(self) -> None:
        vids = [f"{self.sid}:songA", f"{self.sid}:songB", f"{self.sid}:songA"]
        res = self.mgr.handle(
            {
                "op": "sourcePlaylist",
                "source": self.sid,
                "action": "create",
                "title": "Fila JF",
                "videoIds": vids,
            }
        )
        self.assertTrue(res["saved"])
        expected_id = f"{self.sid}:pl:pl-batch-1"
        self.assertEqual(res["playlistId"], expected_id)
        self.assertEqual(res["playlist"]["id"], expected_id)
        self.assertEqual(res["playlist"]["title"], "Fila JF")
        self.assertEqual(res["playlist"]["videoIds"], vids)
        self.assertEqual(res["playlist"]["entryIds"], ["entry-0", "entry-1", "entry-2"])

        post_calls = [c for c in self.jf.calls if c[0] == "POST"]
        self.assertEqual(len(post_calls), 1)
        self.assertEqual(post_calls[0][1], "/Playlists")
        self.assertEqual(post_calls[0][2]["Ids"], ["songA", "songB", "songA"])
        self.assertEqual(post_calls[0][2]["Name"], "Fila JF")
        self.assertEqual(post_calls[0][2]["UserId"], "u1")
        self.assertEqual(post_calls[0][2]["MediaType"], "Audio")

    def test_jellyfin_batch_create_empty_omits_ids_in_body(self) -> None:
        res = self.mgr.playlist_mutation(
            {"source": self.sid, "action": "create", "title": "Empty JF", "videoIds": []}
        )
        self.assertTrue(res["saved"])
        self.assertEqual(res["playlistId"], f"{self.sid}:pl:pl-batch-1")
        self.assertEqual(res["playlist"]["videoIds"], [])
        post_calls = [c for c in self.jf.calls if c[0] == "POST"]
        self.assertEqual(len(post_calls), 1)
        self.assertNotIn("Ids", post_calls[0][2])

    def test_jellyfin_batch_create_validates_all_ids_before_network(self) -> None:
        bad_id_batches = [
            [f"{self.sid}:ok1", "local:abc12345"],
            [f"{self.sid}:ok1", "jf-other999:abc"],
            [f"{self.sid}:ok1", "dQw4w9WgXcQ"],
            [f"{self.sid}:ok1", f"{self.sid}:pl:p1"],
            [f"{self.sid}:ok1", ""],
            [f"{self.sid}:ok1", 99],
        ]
        for bad in bad_id_batches:
            with self.assertRaises(sources.SourceError) as ctx:
                self.mgr.playlist_mutation(
                    {"source": self.sid, "action": "create", "title": "Bad JF", "videoIds": bad}
                )
            self.assertEqual(ctx.exception.code, "invalid_id")
            with self.assertRaises(sources.SourceError) as ctx_direct:
                self.jf.playlist_action(
                    "http://jf.local:8096", "u1", "tok", self.sid, "create", "Bad JF", "", "", video_ids=bad
                )
            self.assertEqual(ctx_direct.exception.code, "invalid_id")

        with self.assertRaises(sources.SourceError) as ctx_max:
            self.mgr.playlist_mutation(
                {
                    "source": self.sid,
                    "action": "create",
                    "title": "Too Many",
                    "videoIds": [f"{self.sid}:t{i}" for i in range(sources.PLAYLIST_CREATE_MAX_ITEMS + 1)],
                }
            )
        self.assertEqual(ctx_max.exception.code, "invalid_request")
        self.assertEqual(self.jf.calls, [])

    def test_jellyfin_create_refresh_failure_returns_explicit_playlist_id(self) -> None:
        self.jf.next_created_id = "pl-created-no-refresh"
        self.jf.fail_refresh_ids.add("pl-created-no-refresh")
        res = self.mgr.playlist_mutation(
            {
                "source": self.sid,
                "action": "create",
                "title": "Created",
                "videoIds": [f"{self.sid}:song1"],
            }
        )
        self.assertTrue(res["saved"])
        self.assertTrue(res["refreshPending"])
        self.assertEqual(res["playlistId"], f"{self.sid}:pl:pl-created-no-refresh")
        self.assertNotIn("playlist", res)
        self.assertEqual(sum(1 for c in self.jf.calls if c[0] == "POST"), 1)

    def test_jellyfin_create_without_server_id_marks_pending_without_empty_id(self) -> None:
        self.jf.return_empty_create_id = True
        res = self.mgr.playlist_mutation(
            {
                "source": self.sid,
                "action": "create",
                "title": "NoId",
                "videoIds": [f"{self.sid}:song1"],
            }
        )
        self.assertTrue(res["saved"])
        self.assertTrue(res["refreshPending"])
        self.assertNotIn("playlistId", res)

    def test_jellyfin_legacy_single_create_preserved(self) -> None:
        res = self.mgr.playlist_mutation(
            {"source": self.sid, "action": "create", "title": "Single", "videoId": f"{self.sid}:item1"}
        )
        self.assertTrue(res["saved"])
        self.assertEqual(res["playlistId"], f"{self.sid}:pl:pl-batch-1")
        self.assertEqual(res["playlist"]["videoIds"], [f"{self.sid}:item1"])
        post_calls = [c for c in self.jf.calls if c[0] == "POST"]
        self.assertEqual(len(post_calls), 1)
        self.assertEqual(post_calls[0][2]["Ids"], ["item1"])


if __name__ == "__main__":
    unittest.main()
