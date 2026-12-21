#!/usr/bin/env python3
"""Isolated regression tests for audit findings 01, 03, 09, 10, and 12."""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import sources  # noqa: E402


class _FakeJellyfin(sources.JellyfinClient):
    def __init__(self) -> None:
        super().__init__("test-device")
        self.calls: list[tuple[str, str]] = []
        self.deleted_entry_ids: list[str] = []
        self.playlist_items: dict[str, list[dict]] = {}
        self.playlist_meta: dict[str, dict] = {}
        self.tracks: list[dict] = []
        self.fail_playlist_ids: set[str] = set()
        self.next_created_id = "pl-new"

    def request(self, base_url, path, method="GET", body=None, token=None, timeout=10.0):
        self.calls.append((method, path))
        clean_path, _, query = path.partition("?")
        if method == "GET" and clean_path == "/Users/u1/Items":
            if "IncludeItemTypes=Playlist" in query:
                return {"Items": list(self.playlist_meta.values()), "TotalRecordCount": len(self.playlist_meta)}
            if "IsPlayed=true" in query:
                return {"Items": [], "TotalRecordCount": 0}
            return {"Items": list(self.tracks), "TotalRecordCount": len(self.tracks)}
        if method == "GET" and clean_path.startswith("/Playlists/") and clean_path.endswith("/Items"):
            pl_id = clean_path.split("/")[2]
            if pl_id in self.fail_playlist_ids:
                raise sources.SourceError("server_error")
            items = list(self.playlist_items.get(pl_id, []))
            return {"Items": items, "TotalRecordCount": len(items)}
        if method == "POST" and clean_path == "/Playlists":
            pl_id = self.next_created_id
            self.playlist_meta[pl_id] = {"Id": pl_id, "Name": body.get("Name", "Playlist"), "CanEdit": True}
            self.playlist_items[pl_id] = [
                {"Id": iid, "PlaylistItemId": f"entry-{i}"} for i, iid in enumerate(body.get("Ids") or [])
            ]
            return {"Id": pl_id}
        if method == "POST" and clean_path.startswith("/Playlists/") and clean_path.endswith("/Items"):
            pl_id = clean_path.split("/")[2]
            import urllib.parse

            qs = urllib.parse.parse_qs(query)
            for iid in qs.get("Ids", []):
                cur = self.playlist_items.setdefault(pl_id, [])
                cur.append({"Id": iid, "PlaylistItemId": f"entry-{len(cur)}"})
            return {}
        if method == "DELETE" and clean_path.startswith("/Playlists/") and clean_path.endswith("/Items"):
            pl_id = clean_path.split("/")[2]
            import urllib.parse

            qs = urllib.parse.parse_qs(query)
            entries = [e for raw in qs.get("EntryIds", []) for e in raw.split(",") if e]
            self.deleted_entry_ids.extend(entries)
            self.playlist_items[pl_id] = [
                it for it in self.playlist_items.get(pl_id, []) if str(it.get("PlaylistItemId")) not in entries
            ]
            return {}
        if method == "DELETE" and clean_path.startswith("/Items/"):
            pl_id = clean_path.split("/")[2]
            self.playlist_meta.pop(pl_id, None)
            self.playlist_items.pop(pl_id, None)
            return {}
        return {}


class TestAuditFixes(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory()
        self.root = Path(self._tmp.name)
        self.state_dir = self.root / "state"
        self.cache_dir = self.root / "cache"
        self.music_dir = self.root / "music"
        self.music_dir.mkdir(parents=True)
        self.mgr = sources.SourcesManager(state_dir=self.state_dir, cache_dir=self.cache_dir)
        self.jf = _FakeJellyfin()
        self.mgr.jf = self.jf
        self.sid = "jf-audit1234"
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

    def test_01_jellyfin_remove_single_duplicate_requires_exact_entry_id(self) -> None:
        self.jf.playlist_meta["pl-dup"] = {"Id": "pl-dup", "Name": "Mix", "CanEdit": True}
        self.jf.playlist_items["pl-dup"] = [
            {"Id": "songA", "PlaylistItemId": "entry0"},
            {"Id": "songB", "PlaylistItemId": "entry1"},
            {"Id": "songA", "PlaylistItemId": "entry2"},
        ]

        cat = self.mgr.catalog(self.sid)
        pl = cat["playlists"][0]
        self.assertEqual(pl["videoIds"], [f"{self.sid}:songA", f"{self.sid}:songB", f"{self.sid}:songA"])
        self.assertEqual(pl["entryIds"], ["entry0", "entry1", "entry2"])

        # Removing without entryId when duplicate exists must refuse instead of deleting all occurrences
        with self.assertRaises(sources.SourceError) as ctx:
            self.mgr.playlist_mutation(
                {"source": self.sid, "action": "remove", "playlistId": pl["id"], "videoId": f"{self.sid}:songA"}
            )
        self.assertEqual(ctx.exception.code, "ambiguous_remove")
        self.assertEqual(self.jf.deleted_entry_ids, [])

        # Wrong entryId for songA must fail with not_found
        with self.assertRaises(sources.SourceError) as ctx:
            self.mgr.playlist_mutation(
                {
                    "source": self.sid,
                    "action": "remove",
                    "playlistId": pl["id"],
                    "videoId": f"{self.sid}:songA",
                    "entryId": "entry1",
                }
            )
        self.assertEqual(ctx.exception.code, "not_found")
        self.assertEqual(self.jf.deleted_entry_ids, [])

        # Exact entryId removes ONLY the second occurrence of songA
        res = self.mgr.playlist_mutation(
            {
                "source": self.sid,
                "action": "remove",
                "playlistId": pl["id"],
                "videoId": f"{self.sid}:songA",
                "entryId": "entry2",
            }
        )
        self.assertEqual(self.jf.deleted_entry_ids, ["entry2"])
        self.assertTrue(res["saved"])
        self.assertEqual(res["playlist"]["videoIds"], [f"{self.sid}:songA", f"{self.sid}:songB"])
        self.assertEqual(res["playlist"]["entryIds"], ["entry0", "entry1"])

    def test_01_local_playlist_parallel_entry_ids_and_duplicate_remove(self) -> None:
        self.mgr._local_state["playlists"].append(
            {
                "id": "pl:dup",
                "title": "Local Dup",
                "videoIds": ["local:a", "local:b", "local:a"],
                "entryIds": ["e0", "e1", "e2"],
            }
        )
        self.mgr._save_local_state()
        res = self.mgr.playlist_mutation(
            {
                "source": "local",
                "action": "remove",
                "playlistId": "pl:dup",
                "videoId": "local:a",
                "entryId": "e2",
            }
        )
        self.assertEqual(res["playlist"]["videoIds"], ["local:a", "local:b"])
        self.assertEqual(res["playlist"]["entryIds"], ["e0", "e1"])

    def test_03_playlist_permissions_forwarded_when_present(self) -> None:
        self.jf.playlist_meta["pl-ro"] = {"Id": "pl-ro", "Name": "RO", "CanEdit": False, "CanDelete": False, "IsLocked": True}
        self.jf.playlist_items["pl-ro"] = [{"Id": "t1", "PlaylistItemId": "e1"}]
        self.jf.playlist_meta["pl-unknown"] = {"Id": "pl-unknown", "Name": "Unknown"}
        self.jf.playlist_items["pl-unknown"] = [{"Id": "t1", "PlaylistItemId": "e2"}]

        pls = {p["id"]: p for p in self.mgr.catalog(self.sid)["playlists"]}
        ro = pls[f"{self.sid}:pl:pl-ro"]
        self.assertIs(ro["editable"], False)
        self.assertIs(ro["canDelete"], False)
        self.assertIs(ro["readOnly"], True)
        unk = pls[f"{self.sid}:pl:pl-unknown"]
        self.assertNotIn("editable", unk)
        self.assertNotIn("canDelete", unk)

    def test_09_album_metadata_preserved_with_origin_prefix(self) -> None:
        self.jf.tracks = [
            {
                "Id": "t1",
                "Name": "Track 1",
                "Artists": ["Artist A"],
                "AlbumArtist": "Various Artists",
                "Album": "Compilation",
                "AlbumId": "alb-42",
                "ParentIndexNumber": 1,
                "IndexNumber": 2,
                "RunTimeTicks": 1200_000_000,
            },
            {
                "Id": "t2",
                "Name": "Track 2",
                "Artists": ["Artist B"],
                "AlbumArtist": "Various Artists",
                "Album": "Compilation",
                "AlbumId": "alb-42",
                "ParentIndexNumber": 2,
                "IndexNumber": 1,
                "RunTimeTicks": 1500_000_000,
            },
        ]
        tracks = self.mgr.catalog(self.sid)["tracks"]
        self.assertEqual(len(tracks), 2)
        self.assertEqual(tracks[0]["albumId"], f"{self.sid}:album:alb-42")
        self.assertEqual(tracks[1]["albumId"], f"{self.sid}:album:alb-42")
        self.assertEqual(tracks[0]["albumArtist"], "Various Artists")
        self.assertEqual((tracks[0]["discNumber"], tracks[0]["trackNumber"]), (1, 2))
        self.assertEqual((tracks[1]["discNumber"], tracks[1]["trackNumber"]), (2, 1))

        # Local compilation / multi-disc helper groups same AlbumArtist or Disc subfolders
        id_d1 = sources._local_album_id("Double", "", "", "/music/Double/Disc 1")
        id_d2 = sources._local_album_id("Double", "", "", "/music/Double/Disc 2")
        self.assertTrue(id_d1.startswith("local:album:"))
        self.assertEqual(id_d1, id_d2)
        id_va1 = sources._local_album_id("Comp", "Various Artists", "", "/music/A")
        id_va2 = sources._local_album_id("Comp", "Various Artists", "", "/music/B")
        self.assertEqual(id_va1, id_va2)

    def test_10_local_resolve_play_does_not_record_history_or_playcount(self) -> None:
        audio_file = self.music_dir / "track.mp3"
        audio_file.write_bytes(b"not-real-audio")
        with mock.patch.object(
            sources,
            "_extract_local_metadata",
            return_value={
                "title": "Song",
                "artist": "Artist",
                "albumArtist": "Artist",
                "album": "Album",
                "albumId": "local:album:abc",
                "discNumber": 1,
                "trackNumber": 1,
                "genre": "Rock",
                "year": 2024,
                "durationSeconds": 180,
                "format": "MP3",
                "embeddedCover": "",
                "folder": str(self.music_dir),
                "filename": "track.mp3",
                "untagged": False,
            },
        ):
            self.mgr.add_folder(str(self.music_dir))

        track = self.mgr.catalog("local")["tracks"][0]
        vid = track["videoId"]
        self.assertEqual(track["albumId"], "local:album:abc")

        # Pure resolve_play must NOT add to history or increment playCount
        stream = self.mgr.resolve_play(vid)
        self.assertTrue(stream["isLocal"])
        cat_after_resolve = self.mgr.catalog("local")
        self.assertEqual(cat_after_resolve["history"], [])
        self.assertEqual(cat_after_resolve["tracks"][0]["playCount"], 0)

        # start event adds to recents without incrementing playCount
        self.assertEqual(self.mgr.report_playback({"videoId": vid, "event": "start"}), {"ok": True})
        cat_after_start = self.mgr.catalog("local")
        self.assertEqual(cat_after_start["history"], [vid])
        self.assertEqual(cat_after_start["tracks"][0]["playCount"], 0)

        # played event increments playCount
        self.assertEqual(self.mgr.report_playback({"videoId": vid, "event": "played"}), {"ok": True})
        cat_after_played = self.mgr.catalog("local")
        self.assertEqual(cat_after_played["history"], [vid])
        self.assertEqual(cat_after_played["tracks"][0]["playCount"], 1)

    def test_12_single_playlist_refresh_and_partial_catalog_failure(self) -> None:
        self.jf.playlist_meta["pl-1"] = {"Id": "pl-1", "Name": "One", "CanEdit": True}
        self.jf.playlist_items["pl-1"] = [{"Id": "t1", "PlaylistItemId": "e1"}]
        self.jf.playlist_meta["pl-2"] = {"Id": "pl-2", "Name": "Two", "CanEdit": True}
        self.jf.playlist_items["pl-2"] = [{"Id": "t2", "PlaylistItemId": "e2"}]

        # Initial catalog loads both playlists
        cat1 = self.mgr.catalog(self.sid)
        self.assertEqual(len(cat1["playlists"]), 2)
        self.assertNotIn("partial", cat1)

        # Single mutation only fetches that playlist, NOT full /Users/u1/Items catalog
        self.jf.calls.clear()
        res = self.mgr.playlist_mutation(
            {"source": self.sid, "action": "add", "playlistId": f"{self.sid}:pl:pl-1", "videoId": f"{self.sid}:t3"}
        )
        self.assertTrue(res["saved"])
        self.assertEqual(len(res["playlist"]["videoIds"]), 2)
        audio_catalog_calls = [c for c in self.jf.calls if c[1].startswith("/Users/u1/Items")]
        self.assertEqual(audio_catalog_calls, [])

        # If refresh of mutated playlist fails, saved=True and refreshPending=True
        self.jf.fail_playlist_ids.add("pl-1")
        res_pending = self.mgr.playlist_mutation(
            {"source": self.sid, "action": "add", "playlistId": f"{self.sid}:pl:pl-1", "videoId": f"{self.sid}:t4"}
        )
        self.assertTrue(res_pending["saved"])
        self.assertTrue(res_pending["refreshPending"])

        # Catalog with one failing playlist preserves cached playlist as stale and keeps healthy playlists
        cat2 = self.mgr.catalog(self.sid)
        self.assertTrue(cat2.get("partial"))
        by_id = {p["id"]: p for p in cat2["playlists"]}
        self.assertIn(f"{self.sid}:pl:pl-1", by_id)
        self.assertTrue(by_id[f"{self.sid}:pl:pl-1"].get("stale"))
        self.assertIn(f"{self.sid}:pl:pl-2", by_id)
        self.assertFalse(by_id[f"{self.sid}:pl:pl-2"].get("stale"))


if __name__ == "__main__":
    unittest.main()
