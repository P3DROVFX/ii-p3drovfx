import re

from requests import RequestException
from ytmusicapi.exceptions import YTMusicServerError
from ytmusicapi.parsers._utils import parse_duration

import music_tv
import music_web
from account import Account, Failure, music_client
from youtube import YouTube


def video_id(request):
    value = request.get("videoId")
    if not isinstance(value, str) or not re.fullmatch(r"[a-zA-Z0-9_-]{11}", value):
        raise Failure("invalid_video_id")
    return value


def track(item):
    album = item.get("album") or {}
    if isinstance(album, str):
        album = {"name": album}
    return {
        "type": "video" if item.get("resultType") == "video" else "song",
        "videoId": item["videoId"],
        "title": item.get("title"),
        "artists": [a["name"] for a in item.get("artists") or []],
        "artistIds": [a.get("id") for a in item.get("artists") or []],
        "album": album.get("name"),
        "albumId": album.get("id"),
        "duration": item.get("duration_seconds")
        or parse_duration(item.get("length") or item.get("duration")),
        "thumbnail": (item.get("thumbnails") or item.get("thumbnail") or [{}])[-1].get(
            "url"
        ),
        "liked": item.get("likeStatus") == "LIKE" if item.get("likeStatus") else None,
    }


def tracks(items, limit):
    return [
        track(item)
        for item in items
        if item and item.get("videoId") and item.get("isAvailable", True)
    ][:limit]


def cards(items, limit):
    result = []
    for item in items or []:
        if not item or not item.get("isAvailable", True):
            continue
        if item.get("videoId"):
            result.append(track(item))
        else:
            browse = item.get("browseId") or ""
            playlist = item.get("playlistId")
            if browse.startswith("VL"):
                playlist = browse[2:]
            if playlist and not browse.startswith("MPRE"):
                kind = "playlist"
            elif browse.startswith("UC"):
                kind = "artist"
            elif browse.startswith("MPRE"):
                kind = "album"
            else:
                continue
            result.append(
                {
                    "type": kind,
                    "title": item.get("title") or item.get("artist"),
                    "browseId": browse or None,
                    "playlistId": playlist,
                    "thumbnail": (item.get("thumbnails") or [{}])[-1].get("url"),
                    "artists": [a["name"] for a in item.get("artists") or []],
                    "description": item.get("description"),
                    "year": item.get("year"),
                }
            )
        if len(result) >= limit:
            break
    return result


def resource(req, field):
    value = req.get(field)
    if not isinstance(value, str) or not re.fullmatch(r"[A-Za-z0-9_-]{2,180}", value):
        raise Failure("invalid_resource")
    return value


def library(api, section, limit):
    if section == "songs":
        return tracks(
            api.get_library_songs(limit=limit, validate_responses=True), limit
        )
    if section == "liked":
        return tracks(api.get_liked_songs(limit=limit)["tracks"], limit)
    if section == "history":
        return tracks(api.get_history(), limit)
    methods = {
        "playlists": api.get_library_playlists,
        "albums": api.get_library_albums,
        "artists": api.get_library_artists,
    }
    if not isinstance(section, str) or section not in methods:
        raise Failure("invalid_section")
    return cards(methods[section](limit=limit), limit)


class Catalog:
    operations = (
        frozenset(
            (
                "login",
                "poll",
                "logout",
                "account",
                "profile",
                "library",
                "home",
                "personal",
                "radio",
                "related",
                "search",
                "playlist",
                "album",
                "artist",
                "suggestions",
            )
        )
        | music_web.OPERATIONS
    )

    def __init__(self):
        self.account = Account()
        self.public = music_client()
        self.search_en = None

    def handle(self, req):
        op = req["op"]
        if op in ("login", "poll", "logout"):
            return getattr(self.account, op)()
        if op == "account":
            return {"signedIn": self.account.client() is not None}
        limit = req.get("limit", 20)
        if type(limit) is not int or not 1 <= limit <= 50:
            raise Failure("invalid_limit")
        if op in music_web.OPERATIONS:
            return music_web.handle(self.public, req, limit)
        if op == "personal":
            api = self.account.client()
            if api is None:
                return {"sections": []}
            return self.fallback_home(api, req, limit, personal_only=True)
        if op in ("profile", "library"):
            api = self.account.client(required=True)
            section = req.get("section", "songs")
            try:
                if op == "profile":
                    return api.get_account_info()
                return library(api, section, limit)
            except YTMusicServerError:
                if section in music_tv.SECTIONS and op == "library":
                    try:
                        return music_tv.fetch(api, section, limit)
                    except Failure:
                        if section not in ("liked", "playlists"):
                            raise
                fallback = YouTube(api)
                if op == "profile":
                    return fallback.profile()
                if section == "playlists":
                    return fallback.playlists(limit)
                if section == "liked":
                    return fallback.liked(limit)
                raise Failure("music_auth_unavailable") from None
        if op not in ("home", "playlist") or req.get("guest") is True:
            return self.browse(self.public, req, limit)
        api = self.account.client()
        if api is None:
            return self.browse(self.public, req, limit)
        try:
            return self.browse(api, req, limit)
        except YTMusicServerError:
            if op == "home":
                return self.fallback_home(api, req, limit)
            try:
                return self.browse(self.public, req, limit)
            except (YTMusicServerError, KeyError):
                if op != "playlist":
                    raise
                identifier = resource(req, "playlistId")
                try:
                    items = music_tv.fetch(api, "playlist", limit, identifier)
                except Failure:
                    items = YouTube(api).playlist(identifier, limit)
                return {"tracks": items}

    def fallback_home(self, api, req, limit, personal_only=False):
        result = (
            {"sections": []} if personal_only else self.browse(self.public, req, limit)
        )
        rows = req.get("rows", 8)
        personal = []
        try:
            songs = music_tv.fetch(api, "songs", limit)
            if not songs:
                songs = music_tv.fetch(api, "liked", limit)
            if songs:
                personal.append({"title": "Da sua biblioteca", "items": songs})
                seed = songs[0]
                mix = self.browse(
                    self.public, {"op": "radio", "videoId": seed["videoId"]}, limit
                )
                if mix:
                    personal.insert(
                        0, {"title": "Rádio de " + seed["title"], "items": mix}
                    )
            if not personal_only and rows > len(personal):
                playlists = music_tv.fetch(api, "playlists", limit)
                if playlists:
                    personal.append({"title": "Suas playlists", "items": playlists})
        except Failure as exc:
            result["warning"] = str(exc)
        except (RequestException, YTMusicServerError):
            result["warning"] = "recommendations_unavailable"
        if personal:
            result.update(
                personalized=True,
                source="library_radio",
                sections=(personal + result["sections"])[:rows],
            )
        return result

    def browse(self, api, req, limit):
        op = req["op"]
        if op == "home":
            rows = req.get("rows", 8)
            if type(rows) is not int or not 1 <= rows <= 20:
                raise Failure("invalid_rows")
            sections = []
            for row in api.get_home(limit=rows):
                items = cards(row.get("contents"), limit)
                if items:
                    sections.append({"title": row.get("title"), "items": items})
            return {
                "source": "music" if api is not self.public else "public",
                "personalized": api is not self.public,
                "sections": sections[:rows],
            }
        if op == "radio":
            if "radioId" in req:
                return tracks(
                    api.get_watch_playlist(
                        playlistId=resource(req, "radioId"), limit=limit
                    )["tracks"],
                    limit,
                )
            return tracks(
                api.get_watch_playlist(videoId=video_id(req), limit=limit, radio=True)[
                    "tracks"
                ],
                limit,
            )
        if op == "related":
            browse = api.get_watch_playlist(videoId=video_id(req), limit=1).get(
                "related"
            )
            if not browse:
                return []
            songs = [
                item
                for shelf in api.get_song_related(browse)
                if isinstance(shelf.get("contents"), list)
                for item in shelf["contents"]
                if isinstance(item, dict)
            ]
            return tracks(songs, limit)
        if op in ("album", "playlist", "artist"):
            if op == "playlist":
                data = api.get_playlist(resource(req, "playlistId"), limit=limit)
            elif op == "album":
                data = api.get_album(resource(req, "browseId"))
            else:
                data = api.get_artist(resource(req, "browseId"))
                return {
                    "title": data.get("name"),
                    "sections": [
                        {"type": key, "items": cards(data[key]["results"], limit)}
                        for key in ("songs", "albums", "singles", "videos", "related")
                        if data.get(key) and data[key].get("results")
                    ],
                }
            return {
                "title": data.get("title"),
                "tracks": tracks(data["tracks"], limit),
                "thumbnail": (data.get("thumbnails") or [{}])[-1].get("url"),
            }
        query = req.get("query")
        if not isinstance(query, str) or not 1 <= len(query.strip()) <= 300:
            raise Failure("invalid_query")
        if op == "suggestions":
            return api.get_search_suggestions(query.strip())[:limit]
        category = req.get("filter", "songs")
        if category not in ("songs", "artists", "playlists", "albums", "videos"):
            raise Failure("invalid_filter")
        # The pt parser drops album/playlist results. Keep BR region and search these in English.
        if category in ("albums", "playlists"):
            if self.search_en is None:
                self.search_en = music_client(language="en")
            api = self.search_en
        return cards(api.search(query.strip(), filter=category, limit=limit), limit)
