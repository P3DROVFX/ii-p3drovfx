"""Exercise account changes against a fake service only."""

import unittest
from unittest.mock import Mock, patch

from requests import Timeout
from ytmusicapi.models.content.enums import LikeStatus

from music_web import Failure, change, handle

VIDEO = "aaaaaaaaaaa"
KEY = "PLexample"
OK = "STATUS_SUCCEEDED"


class Changes(unittest.TestCase):
    def setUp(self):
        self.api = Mock()
        self.owned = patch("music_web.owned_playlist", return_value=True).start()
        self.addCleanup(patch.stopall)
        self.api.get_album.return_value = {"audioPlaylistId": "OLAKexample"}
        for name in (
            "rate_song",
            "rate_playlist",
            "unsubscribe_artists",
            "subscribe_artist",
            "edit_playlist",
            "delete_playlist",
            "add_playlist_items",
            "remove_playlist_items",
        ):
            getattr(self.api, name).return_value = OK

    def send(self, op, **kwargs):
        return change(self.api, dict(op=op, playlistId=KEY, **kwargs))

    def test_ratings(self):
        for on in (True, False):
            rating = LikeStatus.LIKE if on else LikeStatus.INDIFFERENT
            self.send("like", enabled=on, videoId=VIDEO)
            self.api.rate_song.assert_called_with(VIDEO, rating)
            self.send("saveAlbum", enabled=on, browseId="MPREexample")
            self.api.rate_playlist.assert_called_with("OLAKexample", rating)
            artist = "UC" + "a" * 22
            self.send("subscribe", enabled=on, browseId=artist)
            method = self.api.subscribe_artist if on else self.api.unsubscribe_artists
            method.assert_called_once_with(artist if on else [artist])

    def test_save_playlist(self):
        self.owned.return_value = False
        for on in (True, False):
            rating = LikeStatus.LIKE if on else LikeStatus.INDIFFERENT
            res = self.send("savePlaylist", enabled=on)
            self.assertEqual(res, {"playlistId": KEY, "saved": on})
            self.api.rate_playlist.assert_called_with(KEY, rating)

        self.api.rate_playlist.reset_mock()
        for blocked in ("LM", "SE", "LL", "WL", "RDexample", "OLAKexample"):
            with self.assertRaisesRegex(Failure, "invalid_request"):
                change(
                    self.api,
                    {"op": "savePlaylist", "playlistId": blocked, "enabled": True},
                )
        for bad in (
            {"op": "savePlaylist", "playlistId": "x", "enabled": True},
            {"op": "savePlaylist", "playlistId": KEY, "enabled": 1},
            {"op": "savePlaylist", "playlistId": "PL!bad", "enabled": True},
        ):
            with self.assertRaisesRegex(Failure, "invalid_request"):
                change(self.api, bad)
        self.api.rate_playlist.assert_not_called()

        self.owned.return_value = True
        with self.assertRaisesRegex(Failure, "playlist_read_only"):
            self.send("savePlaylist", enabled=True)
        self.api.rate_playlist.assert_not_called()

        self.owned.return_value = False
        self.api.rate_playlist.return_value = {"error": "failed"}
        with self.assertRaisesRegex(Failure, "change_unconfirmed"):
            self.send("savePlaylist", enabled=True)

        req = {"op": "savePlaylist", "playlistId": KEY, "enabled": True}
        with patch("music_web.web_client", return_value=self.api):
            self.api.rate_playlist.side_effect = Timeout
            with self.assertRaisesRegex(Failure, "change_unconfirmed"):
                handle(None, req, 20)
        with (
            patch(
                "music_web.web_client", side_effect=Failure("web_session_unavailable")
            ),
            self.assertRaisesRegex(Failure, "web_session_unavailable"),
        ):
            handle(None, req, 20)

    def test_occurrence(self):
        self.send("playlistAdd", videoId=VIDEO)
        self.api.add_playlist_items.assert_called_once_with(
            KEY, [VIDEO], duplicates=True
        )
        with self.assertRaises(Failure):
            self.send("playlistRemove", videoId=VIDEO)
        self.send("playlistRemove", videoId=VIDEO, setVideoId="item2")
        self.api.remove_playlist_items.assert_called_once_with(
            KEY, [{"videoId": VIDEO, "setVideoId": "item2"}]
        )

    def test_permissions(self):
        self.api.create_playlist.return_value = KEY
        self.send("playlistCreate", title="Example")
        self.api.create_playlist.assert_called_once_with(
            "Example", "", privacy_status="PRIVATE"
        )
        self.send("playlistEdit", title="Changed")
        self.api.edit_playlist.assert_called_once_with(KEY, title="Changed")
        with self.assertRaisesRegex(Failure, "confirmation_required"):
            self.send("playlistDelete", confirm="another")
        self.owned.return_value = False
        with self.assertRaisesRegex(Failure, "playlist_read_only"):
            self.send("playlistDelete", confirm=KEY)
        self.api.delete_playlist.assert_not_called()
        self.owned.return_value = True
        self.send("playlistDelete", confirm=KEY)
        self.api.delete_playlist.assert_called_once_with(KEY)

    def test_history(self):
        self.api.get_song.return_value = {}
        with self.assertRaisesRegex(Failure, "history_unavailable"):
            self.send("_recordHistory", videoId=VIDEO)
        self.api.add_history_item.assert_not_called()
        self.api.get_song.return_value = {
            "playbackTracking": {
                "videostatsPlaybackUrl": {
                    "baseUrl": "https://s.youtube.com/api/stats/playback"
                }
            }
        }
        self.api.add_history_item.return_value.status_code = 204
        self.send("_recordHistory", videoId=VIDEO)
        self.api.add_history_item.assert_called_once()

    def test_failure(self):
        req = {"op": "like", "videoId": VIDEO, "enabled": True}
        with patch("music_web.web_client", return_value=self.api):
            self.api.rate_song.side_effect = Timeout
            with self.assertRaisesRegex(Failure, "change_unconfirmed"):
                handle(None, req, 20)
            self.api.rate_song.assert_called_once()
        with (
            patch(
                "music_web.web_client", side_effect=Failure("web_session_unavailable")
            ),
            self.assertRaisesRegex(Failure, "web_session_unavailable"),
        ):
            handle(None, req, 20)
        with self.assertRaises(Failure):
            self.send("like", enabled=1, videoId=VIDEO)


class WebSessionTests(unittest.TestCase):
    def test_expired_login(self):
        from music_web import web_client

        with (
            patch(
                "music_web.subprocess.run",
                return_value=Mock(stdout="example", returncode=0),
            ),
            patch("music_web.music_client") as client,
        ):
            client.return_value.get_account_info.return_value = {}
            with self.assertRaisesRegex(Failure, "web_session_unavailable"):
                web_client()

    def test_header_without_tracks(self):
        from music_web import owned_playlist

        api = Mock()
        api._send_request.return_value = {
            "contents": {
                "twoColumnBrowseResultsRenderer": {
                    "tabs": [
                        {
                            "tabRenderer": {
                                "content": {
                                    "sectionListRenderer": {
                                        "contents": [
                                            {
                                                "musicEditablePlaylistDetailHeaderRenderer": {
                                                    "playlistId": KEY
                                                }
                                            }
                                        ]
                                    }
                                }
                            }
                        }
                    ]
                }
            }
        }
        self.assertTrue(owned_playlist(api, KEY))
        self.assertFalse(owned_playlist(api, "PLother"))
        api._send_request.return_value = {}
        self.assertFalse(owned_playlist(api, KEY))

    def test_empty_discovery_and_network(self):
        api = Mock()
        api.get_mood_categories.return_value = {}
        self.assertEqual(handle(api, {"op": "moods"}, 10), [])
        api.get_mood_categories.side_effect = Timeout
        with self.assertRaisesRegex(Failure, "network_error"):
            handle(api, {"op": "moods"}, 10)
