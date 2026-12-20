"""TV music library support for OAuth sessions (ytmusicapi issue #813)."""

from copy import copy, deepcopy
from urllib.parse import urlencode

from ytmusicapi.exceptions import YTMusicServerError
from ytmusicapi.parsers._utils import parse_duration

from account import Failure
from music_web import pick_thumbnail

SECTIONS = {
    "songs": "FEmusic_liked_videos",
    "liked": "VLLM",
    "playlists": "FEmusic_liked_playlists",
    "artists": "FEmusic_library_corpus_artists",
    "albums": "FEmusic_liked_albums",
}


def find(data, key):
    if isinstance(data, dict):
        if key in data:
            yield data[key]
        else:
            for value in data.values():
                yield from find(value, key)
    elif isinstance(data, list):
        for value in data:
            yield from find(value, key)


def tile(item, section):
    meta = item.get("metadata", {}).get("tileMetadataRenderer", {})
    title = meta.get("title", {})
    name = title.get("simpleText") or "".join(
        run.get("text", "") for run in title.get("runs", [])
    )
    command = item.get("onSelectCommand", {})
    header = item.get("header", {}).get("tileHeaderRenderer", {})
    result = {
        "title": name,
        "thumbnail": pick_thumbnail(header.get("thumbnail")),
    }
    lines = meta.get("lines", [])
    parts = list(find(lines[:1], "simpleText"))
    watch = command.get("watchEndpoint", {})
    if section in ("songs", "liked", "playlist"):
        video = watch.get("videoId")
        if not video:
            return None
        time = next(find(header, "thumbnailOverlayTimeStatusRenderer"), {})
        duration = time.get("text", {}).get("simpleText")
        return {
            **result,
            "type": "song",
            "videoId": video,
            "duration": parse_duration(duration)
            if duration and duration.replace(":", "").isdigit()
            else None,
            "artists": parts[:1],
            "album": None,
            "liked": True if section == "liked" else None,
        }
    browse = command.get("browseEndpoint", {}).get("browseId", "")
    playlist = (
        browse.removeprefix("VL")
        if browse.startswith("VL")
        else watch.get("playlistId")
        or command.get("watchPlaylistEndpoint", {}).get("playlistId")
    )
    if not playlist:
        return None
    if section == "artists":
        return {**result, "type": "artist", "radioId": playlist}
    return {
        **result,
        "type": "album" if section == "albums" else "playlist",
        "playlistId": playlist,
        "description": "".join(parts),
    }


def fetch(api, section, limit, playlist_id=None):
    # Isolate client metadata while sharing the OAuth refresh lifecycle.
    tv = copy(api)
    tv.context = deepcopy(api.context)
    tv.context["context"]["client"].update(
        clientName="TVHTML5", clientVersion="7.20250923.13.00"
    )
    browse = "VL" + playlist_id if playlist_id else SECTIONS[section]
    result = []
    next_page = ""
    seen = set()
    while next_page not in seen and len(seen) < 5:
        seen.add(next_page)
        try:
            data = tv._send_request("browse", {"browseId": browse}, next_page)
        except YTMusicServerError:
            if result:
                break
            raise Failure("music_auth_unavailable") from None
        content = data.get("contents") or data.get("continuationContents")
        for entry in find(content, "tileRenderer"):
            card = tile(entry, section)
            if card:
                result.append(card)
            if len(result) >= limit:
                return result
        token = next(find(content, "nextContinuationData"), {}).get("continuation")
        if not token:
            break
        next_page = "&" + urlencode({"continuation": token, "ctoken": token})
    return result
