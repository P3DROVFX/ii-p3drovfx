"""Short-lived web operations. Only the login window writes the session."""

import re
import subprocess
from urllib.parse import urlsplit

from requests import RequestException
from ytmusicapi.constants import SUPPORTED_LOCATIONS
from ytmusicapi.exceptions import YTMusicServerError, YTMusicUserError
from ytmusicapi.helpers import initialize_headers
from ytmusicapi.models.content.enums import LikeStatus
from ytmusicapi.navigation import (
    SECTION_LIST_ITEM,
    TAB_CONTENT,
    TWO_COLUMN_RENDERER,
    nav,
)

import region
from account import Failure, music_client


def web_client():
    result = subprocess.run(
        ["secret-tool", "lookup", "application", "ii-ytmusic", "type", "web"],
        timeout=12,
        check=False,
        capture_output=True,
        text=True,
    )
    cookie = result.stdout.strip()
    if result.returncode or not cookie:
        raise Failure("web_login_required")
    headers = initialize_headers()
    headers.update(
        {
            "cookie": cookie,
            "authorization": "SAPISIDHASH",
            "origin": "https://music.youtube.com",
            "x-goog-authuser": "0",
        }
    )
    try:
        api = music_client(auth=headers)
        if api.get_account_info().get("accountName"):
            return api
    except (YTMusicServerError, YTMusicUserError, KeyError, IndexError):
        raise Failure("web_session_unavailable") from None
    raise Failure("web_session_unavailable")


WRITES = {
    "like",
    "saveAlbum",
    "savePlaylist",
    "saveSong",
    "subscribe",
    "playlistCreate",
    "playlistEdit",
    "playlistDelete",
    "playlistAdd",
    "playlistRemove",
    "_recordHistory",
}
PRIVATE = WRITES | {"playlistPermissions", "songLibrary", "uploads", "podcasts"}
OPERATIONS = PRIVATE | {"charts", "moods", "mood", "podcast", "episode"}


def field(req, key, pattern=r"[A-Za-z0-9_-]{2,180}"):
    val = req.get(key)
    if not isinstance(val, str) or not re.fullmatch(pattern, val):
        raise Failure("invalid_request")
    return val


def enabled(req):
    if type(req.get("enabled")) is not bool:
        raise Failure("invalid_request")
    return req["enabled"]


def metadata(req):
    result = {}
    for key, maximum in (("title", 150), ("description", 5000)):
        if key in req:
            val = req[key]
            if not isinstance(val, str) or not val.strip() or len(val) > maximum:
                raise Failure("invalid_request")
            result[key] = val.strip()
    if not result or (req["op"] == "playlistCreate" and "title" not in result):
        raise Failure("invalid_request")
    return result


def accepted(result):
    if result == "STATUS_SUCCEEDED":
        return
    if isinstance(result, dict) and not result.get("error"):
        status = result.get("status")
        if status == "STATUS_SUCCEEDED" or (
            status is None
            and result.get("responseContext")
            and not result.get("alerts")
        ):
            return
    raise Failure("change_unconfirmed")


def owned_playlist(api, key):
    # Empty lists have no song shelf. Ownership is carried by the editable header.
    if not key.startswith("PL"):
        return False
    response = api._send_request("browse", {"browseId": "VL" + key})
    header = nav(
        response,
        [
            *TWO_COLUMN_RENDERER,
            *TAB_CONTENT,
            *SECTION_LIST_ITEM,
            "musicEditablePlaylistDetailHeaderRenderer",
        ],
        True,
    )
    return bool(header and header.get("playlistId") == key)


def change(api, req):
    op = req["op"]
    if op == "_recordHistory":
        song = api.get_song(field(req, "videoId", r"[a-zA-Z0-9_-]{11}"))
        url = (
            song.get("playbackTracking", {})
            .get("videostatsPlaybackUrl", {})
            .get("baseUrl", "")
        )
        target = urlsplit(url)
        if (
            target.scheme != "https"
            or target.hostname
            not in {"www.youtube.com", "music.youtube.com", "s.youtube.com"}
            or target.path != "/api/stats/playback"
        ):
            raise Failure("history_unavailable")
        if api.add_history_item(song).status_code != 204:
            raise Failure("change_unconfirmed")
        return {"accepted": True}
    if op in ("like", "saveAlbum", "savePlaylist", "subscribe"):
        on = enabled(req)
        rating = LikeStatus.LIKE if on else LikeStatus.INDIFFERENT
        if op == "like":
            key = field(req, "videoId", r"[a-zA-Z0-9_-]{11}")
            accepted(api.rate_song(key, rating))
            return {"videoId": key, "liked": on}
        if op == "subscribe":
            key = field(req, "browseId", r"UC[A-Za-z0-9_-]{22}")
            accepted(
                api.subscribe_artist(key) if on else api.unsubscribe_artists([key])
            )
            return {"browseId": key, "subscribed": on}
        if op == "savePlaylist":
            key = field(req, "playlistId")
            if key in ("LM", "SE", "LL", "WL") or key.startswith(("RD", "OLAK")):
                raise Failure("invalid_request")
            if owned_playlist(api, key):
                raise Failure("playlist_read_only")
            accepted(api.rate_playlist(key, rating))
            return {"playlistId": key, "saved": on}
        key = field(req, "browseId", r"MPRE[A-Za-z0-9_-]{2,170}")
        playlist = api.get_album(key).get("audioPlaylistId")
        if not playlist:
            raise Failure("album_unavailable")
        accepted(api.rate_playlist(playlist, rating))
        return {"browseId": key, "saved": on}
    if op in ("songLibrary", "saveSong"):
        key = field(req, "videoId", r"[a-zA-Z0-9_-]{11}")
        track = api.get_watch_playlist(videoId=key, limit=1)["tracks"][0]
        if track.get("videoId") != key:
            raise Failure("content_unavailable")
        tokens = track.get("feedbackTokens") or {}
        saved = bool(track.get("inLibrary"))
        if op == "songLibrary":
            like = track.get("likeStatus")
            return {
                "videoId": key,
                "saved": saved,
                "canSave": bool(tokens),
                "liked": None if like is None else like == "LIKE",
            }
        on = enabled(req)
        if on != saved:
            token = tokens.get("add" if on else "remove")
            if not token:
                raise Failure("change_unconfirmed")
            accepted(api.edit_song_library_status([token]))
        return {"videoId": key, "saved": on}
    if op == "playlistCreate":
        data = metadata(req)
        key = api.create_playlist(
            data["title"], data.get("description", ""), privacy_status="PRIVATE"
        )
        if not isinstance(key, str) or not key.startswith("PL"):
            raise Failure("change_unconfirmed")
        return {"playlistId": key, "privacy": "PRIVATE"}
    key = field(req, "playlistId")
    if op == "playlistDelete" and req.get("confirm") != key:
        raise Failure("confirmation_required")
    # Fetch permissions again on every change, even if QML previously saw an editable list.
    owned = owned_playlist(api, key)
    if op == "playlistPermissions":
        return {"playlistId": key, "canEdit": owned}
    if not owned:
        raise Failure("playlist_read_only")
    if op == "playlistDelete":
        result = api.delete_playlist(key)
    elif op == "playlistEdit":
        result = api.edit_playlist(key, **metadata(req))
    elif op in ("playlistAdd", "playlistRemove"):
        vid = field(req, "videoId", r"[a-zA-Z0-9_-]{11}")
        if op == "playlistAdd":
            result = api.add_playlist_items(key, [vid], duplicates=True)
        else:
            occurrence = field(req, "setVideoId", r"[a-zA-Z0-9_=%+/-]{2,512}")
            result = api.remove_playlist_items(
                key, [{"videoId": vid, "setVideoId": occurrence}]
            )
    else:
        raise Failure("invalid_request")
    accepted(result)
    return {"playlistId": key, "updated": True}


def _normalize_thumbnail_url(raw_url):
    if not isinstance(raw_url, str):
        return None
    url = raw_url.strip()
    if not url:
        return None
    if url.startswith("//"):
        return "https:" + url
    if url.startswith(("https://", "http://")):
        return url
    if ":" not in url:
        return url
    return None


def pick_thumbnail(value, fallback=None):
    """Pick the best valid image URL from ytmusicapi thumbnail shapes."""
    if isinstance(value, str):
        return _normalize_thumbnail_url(value) or fallback
    if isinstance(value, dict):
        if "thumbnails" in value:
            return pick_thumbnail(value.get("thumbnails"), fallback)
        return pick_thumbnail(value.get("url"), fallback)
    if not isinstance(value, list):
        return fallback
    best_url = None
    best_key = (-1, -1)
    for index, entry in enumerate(value):
        if not isinstance(entry, dict):
            continue
        url = _normalize_thumbnail_url(entry.get("url"))
        if not url:
            continue
        width = entry.get("width")
        score = (width if isinstance(width, int) and width > 0 else 0, index)
        if score >= best_key:
            best_key = score
            best_url = url
    return best_url if best_url is not None else fallback


def parse_artists(raw, fallback=None):
    """Return aligned (names, ids) lists from ytmusicapi artist/author shapes."""
    source = raw if raw else fallback
    if isinstance(source, dict):
        source = [source]
    if not isinstance(source, list):
        return [], []
    names, ids = [], []
    for entry in source:
        if isinstance(entry, str):
            name = entry.strip()
            if name:
                names.append(name)
                ids.append(None)
        elif isinstance(entry, dict):
            name = entry.get("name")
            if isinstance(name, str) and name.strip():
                names.append(name.strip())
                raw_id = entry.get("id") or entry.get("browseId")
                if isinstance(raw_id, str) and raw_id.strip():
                    ids.append(raw_id.strip().removeprefix("MPLA"))
                else:
                    ids.append(None)
    return names, ids


def summary(item, kind):
    result = {
        key: item[key]
        for key in (
            "title",
            "videoId",
            "browseId",
            "playlistId",
            "rank",
            "trend",
            "date",
            "duration",
            "params",
        )
        if item.get(key) is not None
    }
    result["type"] = kind
    result["thumbnail"] = pick_thumbnail(
        item.get("thumbnails") if item.get("thumbnails") is not None else item.get("thumbnail")
    )
    if not result.get("title"):
        result["title"] = item.get("artist") or item.get("name")
    return result


def discover(api, req, limit):
    op = req["op"]
    if op == "charts":
        country = field(req, "country", r"[A-Z]{2}") if "country" in req else region.country(SUPPORTED_LOCATIONS)
        charts = api.get_charts(country)
        regions = charts.pop("countries")
        if country not in regions["options"]:
            raise Failure("invalid_country")
        return {
            "countries": regions,
            "sections": [
                {
                    "title": name,
                    "items": [
                        summary(x, "artist" if name == "artists" else "playlist")
                        for x in items[:limit]
                    ],
                }
                for name, items in charts.items()
            ],
        }
    if op == "moods":
        return [
            {"title": name, "items": [summary(x, "mood") for x in items]}
            for name, items in api.get_mood_categories().items()
        ]
    if op == "mood":
        return [
            summary(x, "playlist")
            for x in api.get_mood_playlists(
                field(req, "params", r"[A-Za-z0-9_+%=/\-]{1,2048}")
            )[:limit]
        ]
    if op == "podcasts":
        return [
            summary(x, "podcast") for x in api.get_library_podcasts(limit=limit)[:limit]
        ]
    if op == "podcast":
        pid = field(req, "browseId", r"MPSP[A-Za-z0-9_-]{2,170}")
        show = api.get_podcast(pid, limit=limit)
        return {
            "title": show["title"],
            "browseId": pid,
            "episodes": [summary(x, "episode") for x in show["episodes"][:limit]],
        }
    if op == "episode":
        vid = field(req, "videoId", r"[a-zA-Z0-9_-]{11}")
        episode = api.get_episode(vid)
        return {
            **summary(episode, "episode"),
            "videoId": vid,
            "browseId": episode.get("playlistId"),
        }
    if op == "uploads":
        items = []
        for x in api.get_library_upload_songs(limit=limit)[:limit]:
            names, ids = parse_artists(x.get("artists"))
            items.append({**summary(x, "upload"), "artists": names, "artistIds": ids})
        return items
    raise Failure("invalid_request")


def handle(public, req, limit):
    op = req["op"]
    try:
        api = web_client() if op in PRIVATE else public
        if op in WRITES or op in ("playlistPermissions", "songLibrary"):
            return change(api, req)
        return discover(api, req, limit)
    except RequestException:
        raise Failure(
            "change_unconfirmed" if op in WRITES else "network_error"
        ) from None
    except (YTMusicUserError, YTMusicServerError, KeyError, IndexError):
        raise Failure(
            "change_unconfirmed" if op in WRITES else "content_unavailable"
        ) from None
