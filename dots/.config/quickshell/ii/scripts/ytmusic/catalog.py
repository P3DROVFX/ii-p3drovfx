import re

from requests import RequestException
from ytmusicapi.exceptions import YTMusicServerError
from ytmusicapi.parsers._utils import parse_duration

import music_tv
import music_web
from account import Account, Failure, music_client
from region import tr
from youtube import YouTube


def video_id(request):
    value = request.get("videoId")
    if not isinstance(value, str) or not re.fullmatch(r"[a-zA-Z0-9_-]{11}", value):
        raise Failure("invalid_video_id")
    return value


def track(
    item,
    album_name=None,
    album_id=None,
    fallback_thumbnail=None,
    fallback_artists=None,
):
    album = item.get("album")
    if isinstance(album, str):
        album = {"name": album}
    elif not isinstance(album, dict):
        album = {}
    artist_names, artist_ids = music_web.parse_artists(
        item.get("artists"), fallback=fallback_artists
    )
    if not artist_names and isinstance(item.get("artist"), str) and item["artist"].strip():
        artist_names = [item["artist"].strip()]
        artist_ids = [None]
    raw_thumbs = (
        item.get("thumbnails")
        if item.get("thumbnails") is not None
        else item.get("thumbnail")
    )
    result = {
        "type": item["resultType"] if item.get("resultType") in ("video", "episode") else "song",
        "videoId": item["videoId"],
        "title": item.get("title"),
        "artists": artist_names,
        "artistIds": artist_ids,
        "album": album.get("name") or album_name,
        "albumId": album.get("id") or album.get("browseId") or album_id,
        "duration": item.get("duration_seconds")
        or parse_duration(item.get("length") or item.get("duration")),
        "thumbnail": music_web.pick_thumbnail(raw_thumbs, fallback=fallback_thumbnail),
        "liked": item.get("likeStatus") == "LIKE" if item.get("likeStatus") else None,
    }
    if item.get("setVideoId"):
        result["setVideoId"] = item["setVideoId"]
    return result


def tracks(items, limit=None, **defaults):
    result = [
        track(item, **defaults)
        for item in items or []
        if item and item.get("videoId") and item.get("isAvailable") is not False
    ]
    return result if limit is None else result[:limit]


def cards(items, limit):
    result = []
    for item in items or []:
        if not item or item.get("isAvailable") is False:
            continue
        if item.get("videoId"):
            result.append(track(item))
        else:
            browse = item.get("browseId") or ""
            # The top result of a search names its artist only in `artists`.
            if not browse and item.get("resultType") == "artist" and item.get("artists"):
                browse = item["artists"][0].get("id") or ""
            playlist = item.get("playlistId")
            if browse.startswith("VL"):
                playlist = browse[2:]
            if browse.startswith(("UC", "MPLA")):
                kind = "artist"
                browse = browse.removeprefix("MPLA")
            elif browse.startswith("MPRE"):
                kind = "album"
            elif browse.startswith("MPSP"):
                kind = "podcast"
            elif playlist or browse.startswith(("VL", "VM", "RD")):
                kind = "playlist"
                if not playlist:
                    playlist = browse[2:] if browse.startswith("VL") else browse
            else:
                continue
            artist_names, artist_ids = music_web.parse_artists(
                item.get("artists"),
                fallback=item.get("author") if kind == "playlist" else None,
            )
            raw_thumbs = (
                item.get("thumbnails")
                if item.get("thumbnails") is not None
                else item.get("thumbnail")
            )
            card = {
                "type": kind,
                "title": item.get("title") or item.get("artist") or item.get("name")
                or (artist_names[0] if kind == "artist" and artist_names else None),
                "browseId": browse or None,
                "playlistId": playlist,
                "thumbnail": music_web.pick_thumbnail(raw_thumbs),
                "artists": artist_names,
                "artistIds": artist_ids,
                "description": item.get("description"),
                "year": item.get("year"),
            }
            if kind == "artist":
                for extra in ("radioId", "shuffleId", "subscribers"):
                    if item.get(extra) is not None:
                        card[extra] = item[extra]
            result.append(card)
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
                personal.append({"title": tr("From your library"), "items": songs})
                seed = songs[0]
                mix = self.browse(
                    self.public, {"op": "radio", "videoId": seed["videoId"]}, limit
                )
                if mix:
                    personal.insert(
                        0, {"title": tr("%1 radio").replace("%1", seed["title"]), "items": mix}
                    )
            if not personal_only and rows > len(personal):
                playlists = music_tv.fetch(api, "playlists", limit)
                if playlists:
                    personal.append({"title": tr("Your playlists"), "items": playlists})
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
                pid = resource(req, "playlistId")
                data = api.get_playlist(pid, limit=limit)
                thumb = music_web.pick_thumbnail(
                    data.get("thumbnails")
                    if data.get("thumbnails") is not None
                    else data.get("thumbnail")
                )
                return {
                    "title": data.get("title"),
                    "playlistId": data.get("id") or pid,
                    "description": data.get("description"),
                    "year": data.get("year"),
                    "trackCount": data.get("trackCount"),
                    "owned": data.get("owned"),
                    "privacy": data.get("privacy"),
                    "thumbnail": thumb,
                    "tracks": tracks(
                        data.get("tracks") or [], limit, fallback_thumbnail=thumb
                    ),
                }
            if op == "album":
                album_id = resource(req, "browseId")
                data = api.get_album(album_id)
                album_title = data.get("title")
                album_thumb = music_web.pick_thumbnail(
                    data.get("thumbnails")
                    if data.get("thumbnails") is not None
                    else data.get("thumbnail")
                )
                album_artist_names, album_artist_ids = music_web.parse_artists(
                    data.get("artists")
                )
                album_limit = limit if req.get("limit") is not None else None
                raw_tracks = data.get("tracks") or []
                audio_playlist = data.get("audioPlaylistId")
                if not raw_tracks and audio_playlist:
                    try:
                        raw_tracks = (
                            api.get_playlist(audio_playlist, limit=album_limit).get(
                                "tracks"
                            )
                            or []
                        )
                    except (YTMusicServerError, RequestException, KeyError):
                        raw_tracks = []
                return {
                    "title": album_title,
                    "browseId": album_id,
                    "playlistId": audio_playlist,
                    "artists": album_artist_names,
                    "artistIds": album_artist_ids,
                    "year": data.get("year"),
                    "trackCount": data.get("trackCount"),
                    "description": data.get("description"),
                    "thumbnail": album_thumb,
                    "liked": data.get("likeStatus") == "LIKE"
                    if data.get("likeStatus")
                    else None,
                    "tracks": tracks(
                        raw_tracks,
                        album_limit,
                        album_name=album_title,
                        album_id=album_id,
                        fallback_thumbnail=album_thumb,
                        fallback_artists=data.get("artists"),
                    ),
                }
            browse_id = resource(req, "browseId")
            data = api.get_artist(browse_id)
            artist_thumb = music_web.pick_thumbnail(
                data.get("thumbnails")
                if data.get("thumbnails") is not None
                else data.get("thumbnail")
            )
            sections = []
            for key in ("songs", "albums", "singles", "videos", "related"):
                section = data.get(key)
                if not section or not section.get("results"):
                    continue
                entry = {"type": key, "items": cards(section["results"], limit)}
                if section.get("browseId"):
                    entry["browseId"] = section["browseId"]
                if section.get("params"):
                    entry["params"] = section["params"]
                sections.append(entry)
            return {
                "title": data.get("name"),
                "browseId": browse_id.removeprefix("MPLA"),
                "channelId": data.get("channelId"),
                "thumbnail": artist_thumb,
                "subscribers": data.get("subscribers"),
                "description": data.get("description"),
                "radioId": data.get("radioId"),
                "shuffleId": data.get("shuffleId"),
                "sections": sections,
            }
        query = req.get("query")
        if not isinstance(query, str) or not 1 <= len(query.strip()) <= 300:
            raise Failure("invalid_query")
        if op == "suggestions":
            return api.get_search_suggestions(query.strip())[:limit]
        category = req.get("filter", "songs")
        if category not in (
            "all", "songs", "artists", "playlists", "albums", "videos", "podcasts", "episodes"
        ):
            raise Failure("invalid_filter")
        # Other languages' parsers drop album/playlist results. Keep the region and search in English.
        if category in ("all", "albums", "playlists", "podcasts", "episodes"):
            if self.search_en is None:
                self.search_en = music_client(language="en")
            api = self.search_en
        if category == "all":
            found = api.search(query.strip(), limit=limit)
            top = next((x for x in found if x.get("category") == "Top result"), None)
            best = cards([top], 1) if top else []
            # Songs listed inside the top result's card leave out the artist: it is the card's.
            if best and best[0]["type"] == "artist":
                for item in found[found.index(top) + 1 :]:
                    if item.get("category"):
                        break
                    if not item.get("artists") and item.get("resultType") in ("song", "video"):
                        item["artists"] = top.get("artists") or []
            rest = cards([x for x in found if x is not top], 50)
            # A mixed page always has a few songs, even when the service sends none.
            if sum(x["type"] == "song" for x in rest) < 4:
                have = {x.get("videoId") for x in rest}
                extra = cards(api.search(query.strip(), filter="songs", limit=8), 8)
                rest += [x for x in extra if x["videoId"] not in have]
            return {"best": best[0] if best else None, "items": rest}
        return cards(api.search(query.strip(), filter=category, limit=limit), limit)
