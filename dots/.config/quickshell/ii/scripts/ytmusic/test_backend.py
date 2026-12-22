import json
import os
import subprocess
import time
import unittest
from pathlib import Path
from unittest.mock import patch

import account
import backend
import catalog
import music_tv


class BackendTests(unittest.TestCase):
    def test_untrusted_input(self):
        player = backend.Player(True)
        for value in (None, 3, "https://example.org", "../file", "abc;rm -rf "):
            with self.assertRaisesRegex(account.Failure, "invalid_video_id"):
                player.handle({"op": "play", "videoId": value})
        self.assertIsNone(player.engine)

    def test_radio(self):
        song = {
            "videoId": "wU26xVT_vBU",
            "length": "5:21",
            "thumbnail": [{"url": "image"}],
        }
        result = catalog.tracks([{}, song, song], 1)
        self.assertEqual(len(result), 1)
        self.assertEqual(result[0]["duration"], 321)
        self.assertEqual(result[0]["thumbnail"], "image")

    @patch("backend.emit")
    def test_error_redaction(self, emit):
        def fail(req):
            raise RuntimeError("private provider response")

        backend.respond(fail, {"id": 7})
        emit.assert_called_once_with(id=7, error="request_failed")

    @patch("account.keyring")
    @patch("account.time.monotonic")
    def test_login(self, clock, keyring):
        clock.return_value = 0
        keyring.return_value = {"client_id": "id", "client_secret": "secret"}
        user = account.Account()
        with patch.object(user, "credentials") as credentials:
            oauth = credentials.return_value
            oauth.get_code.return_value = {
                "device_code": "private",
                "verification_url": "url",
                "user_code": "public",
                "expires_in": 60,
                "interval": 5,
            }
            oauth.token_from_code.side_effect = [
                {"error": "slow_down"},
                {
                    "access_token": "private",
                    "refresh_token": "refresh",
                    "expires_in": 3600,
                    "scope": "https://www.googleapis.com/auth/youtube",
                    "token_type": "Bearer",
                },
            ]
            self.assertNotIn("private", str(user.login()))
            self.assertTrue(user.poll()["pending"])
            oauth.token_from_code.assert_not_called()
            clock.return_value = 6
            self.assertEqual(user.poll()["retryAfter"], 10)
            clock.return_value = 17
            self.assertEqual(user.poll(), {"signedIn": True})
        with patch.object(account.YTMusic, "get_library_songs", return_value=[]):
            self.assertEqual(user.library(10), [])
        self.assertEqual(user.logout(), {"signedIn": False})
        self.assertNotIn("token", keyring.call_args.args[1])

    def test_cards(self):
        rows = catalog.cards(
            [
                {"videoId": "wU26xVT_vBU", "album": "Single"},
                {"browseId": "MPREb_album", "playlistId": "OLAKabc"},
                {"browseId": "VLPLabc"},
                {"browseId": "UCabc"},
            ],
            10,
        )
        self.assertEqual(
            [r["type"] for r in rows], ["song", "album", "playlist", "artist"]
        )
        self.assertEqual(rows[0]["album"], "Single")
        self.assertEqual(rows[2]["playlistId"], "PLabc")

    def test_cards_preserve_ids_and_artist_type(self):
        rows = catalog.cards(
            [
                {
                    "browseId": "MPLAUC" + "a" * 22,
                    "playlistId": "RDEMabc",
                    "radioId": "RDEMabc",
                    "artist": "Artist",
                    "thumbnails": [
                        {"url": "https://img/small.jpg", "width": 60},
                        {"url": None, "width": 544},
                    ],
                },
                {
                    "browseId": "MPREb_album1",
                    "title": "Album",
                    "artists": [
                        {"name": "Main", "id": "UC" + "b" * 22},
                        {"name": "Guest", "browseId": "MPLAUC" + "c" * 22},
                    ],
                    "thumbnail": {"thumbnails": [{"url": "//img/cover.jpg"}]},
                },
                {
                    "browseId": "VLPLxyz",
                    "title": "Playlist",
                    "author": {"name": "Curator", "id": "UC" + "d" * 22},
                    "thumbnails": [{"url": "https://img/pl.jpg"}],
                },
            ],
            10,
        )
        self.assertEqual([r["type"] for r in rows], ["artist", "album", "playlist"])
        self.assertEqual(rows[0]["browseId"], "UC" + "a" * 22)
        self.assertEqual(rows[0]["radioId"], "RDEMabc")
        self.assertEqual(rows[0]["thumbnail"], "https://img/small.jpg")
        self.assertEqual(rows[1]["artists"], ["Main", "Guest"])
        self.assertEqual(rows[1]["artistIds"], ["UC" + "b" * 22, "UC" + "c" * 22])
        self.assertEqual(rows[1]["thumbnail"], "https://img/cover.jpg")
        self.assertEqual(rows[2]["playlistId"], "PLxyz")
        self.assertEqual(rows[2]["artists"], ["Curator"])
        self.assertEqual(rows[2]["artistIds"], ["UC" + "d" * 22])

    def test_album_tracks_complete_with_fallbacks(self):
        service = catalog.Catalog()
        album_id = "MPREb_fullalbum"
        raw_tracks = [
            {
                "videoId": f"vid{i:08d}",
                "title": f"Track {i}",
                "album": "Full Album",
                "thumbnails": None,
                "isAvailable": None if i == 2 else True,
            }
            for i in range(25)
        ]
        raw_tracks.append(
            {
                "videoId": "vid99999999",
                "title": "Unavailable",
                "isAvailable": False,
            }
        )
        album_data = {
            "title": "Full Album",
            "artists": [{"name": "Band", "id": "UC" + "e" * 22}],
            "year": "2024",
            "trackCount": 25,
            "audioPlaylistId": "OLAK5uy_example",
            "likeStatus": "LIKE",
            "thumbnails": [
                {"url": "https://img/a_small.jpg", "width": 120},
                {"url": "https://img/a_big.jpg", "width": 544},
                {"url": ""},
            ],
            "tracks": raw_tracks,
        }
        with patch.object(service.public, "get_album", return_value=album_data):
            result = service.handle({"op": "album", "browseId": album_id})
        self.assertEqual(len(result["tracks"]), 25)
        self.assertEqual(result["browseId"], album_id)
        self.assertEqual(result["playlistId"], "OLAK5uy_example")
        self.assertEqual(result["artistIds"], ["UC" + "e" * 22])
        self.assertEqual(result["thumbnail"], "https://img/a_big.jpg")
        self.assertTrue(result["liked"])
        first = result["tracks"][0]
        self.assertEqual(first["albumId"], album_id)
        self.assertEqual(first["thumbnail"], "https://img/a_big.jpg")
        self.assertEqual(first["artists"], ["Band"])
        self.assertEqual(first["artistIds"], ["UC" + "e" * 22])

    def test_album_empty_tracks_falls_back_to_audio_playlist(self):
        service = catalog.Catalog()
        album_id = "MPREb_emptytracks"
        album_data = {
            "title": "Fallback Album",
            "artists": [{"name": "Solo", "id": "UC" + "f" * 22}],
            "audioPlaylistId": "OLAK5uy_fallback",
            "thumbnails": [{"url": "https://img/album.jpg"}],
            "tracks": [],
        }
        playlist_data = {
            "tracks": [{"videoId": "wU26xVT_vBU", "title": "Recovered"}],
        }
        with (
            patch.object(service.public, "get_album", return_value=album_data),
            patch.object(
                service.public, "get_playlist", return_value=playlist_data
            ) as get_playlist,
        ):
            result = service.handle({"op": "album", "browseId": album_id})
        get_playlist.assert_called_once_with("OLAK5uy_fallback", limit=None)
        self.assertEqual(len(result["tracks"]), 1)
        self.assertEqual(result["tracks"][0]["title"], "Recovered")
        self.assertEqual(result["tracks"][0]["albumId"], album_id)
        self.assertEqual(result["tracks"][0]["thumbnail"], "https://img/album.jpg")

    def test_artist_returns_portrait_and_metadata(self):
        service = catalog.Catalog()
        artist_id = "UC" + "g" * 22
        artist_data = {
            "name": "Example Artist",
            "channelId": artist_id,
            "subscribers": "1.2M",
            "description": "Bio",
            "radioId": "RDEMradio",
            "shuffleId": "RDAObc",
            "thumbnails": [
                {"url": "https://img/p_low.jpg", "width": 226},
                {"url": "https://img/p_hi.jpg", "width": 1080},
                {},
            ],
            "songs": {
                "browseId": "VLPLsongs",
                "results": [
                    {
                        "videoId": "wU26xVT_vBU",
                        "title": "Hit",
                        "artist": "Example Artist",
                        "thumbnails": [{"url": "https://img/song.jpg"}],
                    }
                ],
            },
            "albums": {
                "browseId": artist_id,
                "params": "albumParams",
                "results": [
                    {
                        "title": "LP",
                        "browseId": "MPREb_lp",
                        "thumbnails": [{"url": "https://img/lp.jpg"}],
                    }
                ],
            },
        }
        with patch.object(service.public, "get_artist", return_value=artist_data):
            result = service.handle({"op": "artist", "browseId": "MPLA" + artist_id})
        self.assertEqual(result["title"], "Example Artist")
        self.assertEqual(result["browseId"], artist_id)
        self.assertEqual(result["thumbnail"], "https://img/p_hi.jpg")
        self.assertEqual(result["subscribers"], "1.2M")
        self.assertEqual(result["radioId"], "RDEMradio")
        self.assertEqual(result["shuffleId"], "RDAObc")
        self.assertEqual(result["sections"][0]["browseId"], "VLPLsongs")
        self.assertEqual(result["sections"][0]["items"][0]["artists"], ["Example Artist"])
        self.assertEqual(result["sections"][1]["params"], "albumParams")

    def test_thumbnail_rejects_unsafe_and_blank_urls(self):
        import music_web

        self.assertIsNone(
            music_web.pick_thumbnail(
                [{"url": ""}, {"url": "javascript:alert(1)"}, {"url": None}]
            )
        )
        self.assertEqual(
            music_web.pick_thumbnail(
                [
                    {"url": "https://img/wide.jpg", "width": 544},
                    {"url": "https://img/small.jpg", "width": 60},
                ]
            ),
            "https://img/wide.jpg",
        )
        self.assertEqual(
            music_web.pick_thumbnail("//lh3.googleusercontent.com/abc"),
            "https://lh3.googleusercontent.com/abc",
        )

    def test_tv_tile(self):
        entry = {
            "metadata": {
                "tileMetadataRenderer": {"title": {"runs": [{"text": "Track"}]}}
            },
            "onSelectCommand": {
                "watchEndpoint": {"videoId": "wU26xVT_vBU", "playlistId": "PLabc"}
            },
            "trackingParams": "private",
        }
        self.assertEqual(music_tv.tile(entry, "playlists")["playlistId"], "PLabc")
        song = music_tv.tile(entry, "liked")
        self.assertTrue(song["liked"])
        self.assertEqual(song["title"], "Track")
        self.assertNotIn("private", str(song))

    @patch("account.keyring", side_effect=account.Failure("setup_required"))
    def test_guest(self, _lookup):
        service = catalog.Catalog()
        with patch.object(
            service.public,
            "get_home",
            return_value=[{"title": "Music", "contents": [{"videoId": "wU26xVT_vBU"}]}],
        ):
            self.assertFalse(service.handle({"op": "home"})["personalized"])
        with self.assertRaisesRegex(account.Failure, "login_required"):
            service.handle({"op": "library"})

    @unittest.skipUnless(
        os.getenv("II_YTM_ACCOUNT") == "1", "requires signed-in account"
    )
    def test_account_live(self):
        service = catalog.Catalog()
        home = service.handle({"op": "home", "limit": 5})
        self.assertTrue(home["personalized"])
        self.assertTrue(home["sections"])
        for key in ("songs", "liked", "artists", "albums", "playlists"):
            items = service.handle({"op": "library", "section": key, "limit": 5})
            self.assertLessEqual(len(items), 5)
            if items and items[0].get("playlistId"):
                data = service.handle(
                    {"op": "playlist", "playlistId": items[0]["playlistId"]}
                )
                self.assertIn("tracks", data)
            if items and items[0].get("radioId"):
                self.assertTrue(
                    service.handle({"op": "radio", "radioId": items[0]["radioId"]})
                )

    @unittest.skipUnless(os.getenv("II_YTM_LIVE") == "1", "requires network")
    def test_live(self):
        path = Path(__file__).with_name("backend.py").resolve()
        with subprocess.Popen(
            [path, "--silent"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True
        ) as proc:

            def call(op, **params):
                print(json.dumps(dict(op=op, **params)), file=proc.stdin, flush=True)
                return json.loads(proc.stdout.readline())["result"]

            try:
                song = call("search", query="Daft Punk One More Time", limit=1)[0]
                self.assertTrue(call("radio", videoId=song["videoId"], limit=2))
                call("play", videoId=song["videoId"])
                self.assertEqual(
                    json.loads(proc.stdout.readline()), {"event": "loaded"}
                )
                time.sleep(1)
                self.assertGreater(call("status")["position"], 0)
                call("pause")
                call("seek", value=45)
                call("volume", value=30)
                time.sleep(0.5)
                state = call("status")
                self.assertTrue(state["paused"])
                self.assertAlmostEqual(state["position"], 45, delta=2)
                self.assertEqual(state["volume"], 30)
                call("resume")
                call("stop")
                time.sleep(0.3)
                self.assertTrue(call("status")["idle"])
            finally:
                proc.stdin.close()
                proc.wait(timeout=10)


if __name__ == "__main__":
    unittest.main()
