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
