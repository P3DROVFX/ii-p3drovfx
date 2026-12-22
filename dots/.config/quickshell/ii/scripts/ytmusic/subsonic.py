"""OpenSubsonic client (Navidrome, Gonic, Airsonic, Funkwhale…) for sources.py.

It answers the same calls as JellyfinClient, so SourcesManager only picks a client per server.
The password is never kept: what is stored is the salted hash the protocol sends with every
request. That hash also signs in, so no URL with it leaves this process but the stream given
to the player; covers are downloaded to the cache and handed over as files.
"""
from __future__ import annotations

import hashlib
import json
import re
import secrets
import threading
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime
from pathlib import Path
from typing import Any, Callable

PAGE = 500
MAX_PAGES = 2000
SAFE_ID = re.compile(r"^[A-Za-z0-9_-]{1,128}$")
CLIENT = "ii-Music"
API = "1.16.1"


def _list(value: Any) -> list[dict[str, Any]]:
    if isinstance(value, dict):
        value = [value]
    return [v for v in value if isinstance(v, dict)] if isinstance(value, list) else []


def _int(value: Any) -> int:
    try:
        return max(0, int(float(value or 0)))
    except (TypeError, ValueError, OverflowError):
        return 0


def _epoch(value: Any) -> int:
    try:
        text = re.sub(r"\.\d+", "", str(value or "")).replace("Z", "+00:00")
        return int(datetime.fromisoformat(text).timestamp()) if text else 0
    except ValueError:
        return 0


class SubsonicClient:
    kind = "subsonic"

    def __init__(self, error: type[Exception], opener: Any, normalize: Callable[[str], str],
                 badge: Callable[..., str], save_cover: Callable[..., str], cache_dir: Path,
                 on_covers: Callable[[], None]):
        self._error = error
        self._opener = opener
        self._normalize = normalize
        self._badge = badge
        self._save_cover = save_cover
        self._map_path = cache_dir / "subsonic_covers.json"
        self._on_covers = on_covers
        self._lock = threading.Lock()
        self._covers: dict[str, str] | None = None      # "server:coverId" -> file URI
        self._tried: set[str] = set()                   # not asked again in this session
        self._fetching: set[str] = set()
        self._closed = False

    def close(self) -> None:
        self._closed = True

    # ── Transport ────────────────────────────────────────────────────────────
    def _url(self, base: str, method: str, token: str, params: Any = ()) -> str:
        pairs = [("v", API), ("c", CLIENT), ("f", "json")]
        if token:
            salt, digest, user = token.split(":", 2)
            pairs += [("u", user), ("t", digest), ("s", salt)]
        pairs += list(params.items() if isinstance(params, dict) else params)
        return f"{self._normalize(base)}/rest/{method}.view?{urllib.parse.urlencode(pairs)}"

    def _open(self, url: str, timeout: float) -> tuple[bytes, str]:
        req = urllib.request.Request(url, headers={"User-Agent": "ii-Music/1.0"})
        try:
            with self._opener.open(req, timeout=timeout) as resp:
                return resp.read(), str(resp.headers.get("Content-Type") or "")
        except urllib.error.HTTPError as exc:
            code = exc.code
            exc.close()
            raise self._error("auth_failed" if code in (401, 403) else "not_found" if code == 404
                              else "server_error") from None
        except (TimeoutError, urllib.error.URLError, OSError) as exc:
            why = getattr(exc, "reason", exc)
            slow = isinstance(why, TimeoutError) or "timed out" in str(why).lower()
            raise self._error("server_offline", reason="timeout" if slow else "network_error") from None

    def call(self, base: str, method: str, token: str = "", params: Any = (),
             timeout: float = 10.0) -> dict[str, Any]:
        raw, _ = self._open(self._url(base, method, token, params), timeout)
        try:
            body = json.loads(raw.decode("utf-8"))["subsonic-response"]
            ok = body.get("status") == "ok"
        except (ValueError, KeyError, TypeError, AttributeError):
            raise self._error("server_error") from None
        if ok:
            return body
        code = _int((body.get("error") or {}).get("code"))
        # 41: the server cannot check salted hashes (LDAP accounts, mostly).
        raise self._error("token_unsupported" if code == 41 else "auth_failed" if code in (40, 42, 43, 44)
                          else "not_found" if code == 70 else "forbidden" if code == 50 else "server_error")

    # ── Account ──────────────────────────────────────────────────────────────
    def probe(self, raw_url: str) -> dict[str, Any]:
        """Any Subsonic answer will do: without a login the good answer is an error."""
        raw, _ = self._open(self._url(raw_url, "ping", ""), 8.0)
        try:
            body = json.loads(raw.decode("utf-8"))["subsonic-response"]
            name = str(body.get("type") or "")
        except (ValueError, KeyError, TypeError, AttributeError):
            raise self._error("not_found") from None
        return {"type": self.kind, "name": name[:1].upper() + name[1:] or "Subsonic",
                "version": str(body.get("serverVersion") or "").split(" ")[0]}

    def login_password(self, raw_url: str, username: str, password: str) -> dict[str, Any]:
        url = self._normalize(raw_url)
        probe = self.probe(url)
        salt = secrets.token_hex(12)
        token = f"{salt}:{hashlib.md5((password + salt).encode('utf-8')).hexdigest()}:{username}"
        self.call(url, "ping", token)
        return {"url": url, "type": self.kind, "name": probe["name"], "version": probe["version"],
                "username": username, "userId": username, "token": token,
                "libraries": self.libraries(url, username, token)}

    def libraries(self, base_url: str, user_id: str, token: str) -> list[dict[str, Any]]:
        data = self.call(base_url, "getMusicFolders", token)
        return [{"id": str(f["id"]), "name": str(f.get("name") or "Music")}
                for f in _list((data.get("musicFolders") or {}).get("musicFolder")) if f.get("id") is not None]

    # ── Covers ───────────────────────────────────────────────────────────────
    def _cover_map(self) -> dict[str, str]:
        if self._covers is None:
            try:
                data = json.loads(self._map_path.read_text(encoding="utf-8"))
                self._covers = {str(k): str(v) for k, v in data.items()} if isinstance(data, dict) else {}
            except (OSError, ValueError):
                self._covers = {}
        return self._covers

    def _cover(self, server_id: str, cover_id: str) -> str:
        with self._lock:
            uri = self._cover_map().get(f"{server_id}:{cover_id}", "")
        return uri

    def _fetch_covers(self, server_id: str, base: str, token: str, wanted: set[str]) -> None:
        with self._lock:
            known = self._cover_map()
            todo = [c for c in wanted if f"{server_id}:{c}" not in known
                    and f"{server_id}:{c}" not in self._tried]
            if not todo or server_id in self._fetching:
                return
            self._fetching.add(server_id)
            self._tried.update(f"{server_id}:{c}" for c in todo)

        def one(cover_id: str) -> tuple[str, str]:
            if self._closed:
                return cover_id, ""
            try:
                data, mime = self._open(self._url(base, "getCoverArt", token, {"id": cover_id, "size": "512"}), 15.0)
                return cover_id, self._save_cover(data, mime) if mime.startswith("image/") else ""
            except Exception:  # noqa: BLE001 - one bad picture must not stop the others
                return cover_id, ""

        def work() -> None:
            try:
                with ThreadPoolExecutor(4) as pool:
                    got = {f"{server_id}:{c}": uri for c, uri in pool.map(one, todo) if uri}
                with self._lock:
                    self._cover_map().update(got)
                    text = json.dumps(self._covers)
                    tmp = self._map_path.with_suffix(".tmp")
                    try:
                        tmp.write_text(text, encoding="utf-8")
                        tmp.replace(self._map_path)
                    except OSError:
                        pass
            finally:
                with self._lock:
                    self._fetching.discard(server_id)
            if got and not self._closed:
                self._on_covers()

        threading.Thread(target=work, name="ii-covers", daemon=True).start()

    # ── Catalog ──────────────────────────────────────────────────────────────
    def _map_track(self, server_id: str, song: dict[str, Any]) -> dict[str, Any]:
        names = [str(a.get("name")) for a in _list(song.get("artists")) if a.get("name")]
        artist = ", ".join(names) or str(song.get("displayArtist") or song.get("artist") or "") or "Desconhecido"
        path = str(song.get("path") or "")
        folder, _, filename = path.rpartition("/")
        album_id = str(song.get("albumId") or "")
        genres = [g.get("name") for g in _list(song.get("genres"))]
        return {
            "videoId": f"{server_id}:{song['id']}",
            "title": str(song.get("title") or filename or "Sem título"),
            "artist": artist,
            "albumArtist": str(song.get("displayAlbumArtist") or ""),
            "album": str(song.get("album") or ""),
            "albumId": f"{server_id}:album:{album_id}" if SAFE_ID.match(album_id) else "",
            "discNumber": _int(song.get("discNumber")),
            "trackNumber": _int(song.get("track")),
            "durationSeconds": _int(song.get("duration")),
            "thumbnail": self._cover(server_id, str(song.get("coverArt") or "")),
            "folder": folder,
            "filename": filename,
            "format": self._badge(str(song.get("suffix") or ""), _int(song.get("bitDepth")) or None,
                                  _int(song.get("samplingRate")) or None, _int(song.get("bitRate")) * 1000 or None,
                                  str(song.get("suffix") or "")),
            "genre": str(song.get("genre") or (genres[0] if genres else "") or ""),
            "year": _int(song.get("year")),
            "added": _epoch(song.get("created")),
            "playCount": _int(song.get("playCount")),
            "liked": bool(song.get("starred")),
        }

    def _songs(self, base: str, token: str, folder: str = "") -> list[dict[str, Any]]:
        where = {"musicFolderId": folder} if folder else {}
        # An empty search lists everything on OpenSubsonic; older servers want "" in quotes.
        for query in ("", '""'):
            found: dict[str, dict[str, Any]] = {}
            for page in range(MAX_PAGES):
                try:
                    data = self.call(base, "search3", token, {
                        "query": query, "artistCount": 0, "albumCount": 0, "songCount": PAGE,
                        "songOffset": page * PAGE, **where}, 20.0)
                except self._error as exc:
                    if page or getattr(exc, "code", "") != "server_error":
                        raise
                    break
                batch = _list((data.get("searchResult3") or {}).get("song"))
                fresh = [s for s in batch if s.get("id") is not None and str(s["id"]) not in found]
                found.update((str(s["id"]), s) for s in fresh)
                if len(batch) < PAGE or not fresh:
                    break
            if found:
                return list(found.values())
        # Neither worked: walk the albums.
        songs: dict[str, dict[str, Any]] = {}
        for page in range(MAX_PAGES):
            data = self.call(base, "getAlbumList2", token, {
                "type": "alphabeticalByName", "size": PAGE, "offset": page * PAGE, **where}, 20.0)
            albums = [a for a in _list((data.get("albumList2") or {}).get("album")) if a.get("id") is not None]
            for album in albums:
                full = self.call(base, "getAlbum", token, {"id": album["id"]})
                songs.update((str(s["id"]), s) for s in _list((full.get("album") or {}).get("song")) if s.get("id") is not None)
            if len(albums) < PAGE:
                break
        return list(songs.values())

    def catalog(self, server_id: str, base_url: str, user_id: str, token: str,
                enabled_libs: list[str] | None = None, previous_playlists: Any = None,
                previous_playlist_meta: Any = None, previous_history: Any = None, force: bool = False,
                playlist_meta_out: dict[str, Any] | None = None, **_: Any) -> dict[str, Any]:
        songs: dict[str, dict[str, Any]] = {}
        for folder in ([str(x) for x in enabled_libs if x] if enabled_libs is not None else [""]):
            songs.update((str(s["id"]), s) for s in self._songs(base_url, token, folder))
        rows = [s for i, s in songs.items() if SAFE_ID.match(i)]
        played = sorted((s for s in rows if s.get("played")), key=lambda s: _epoch(s["played"]), reverse=True)
        out: dict[str, Any] = {
            "tracks": [self._map_track(server_id, s) for s in rows], "playlists": [],
            "history": [f"{server_id}:{s['id']}" for s in played[:100]],
        }
        before = {str(p.get("id")): p for p in previous_playlists or [] if isinstance(p, dict)}
        meta = previous_playlist_meta if isinstance(previous_playlist_meta, dict) else {}
        fresh_meta: dict[str, Any] = {}
        try:
            for pl in _list((self.call(base_url, "getPlaylists", token).get("playlists") or {}).get("playlist")):
                raw = str(pl.get("id") or "")
                if not SAFE_ID.match(raw):
                    continue
                full_id = f"{server_id}:pl:{raw}"
                revision = f"{pl.get('changed') or ''}|{pl.get('songCount') or 0}|{pl.get('name') or ''}"
                old = before.get(full_id)
                if old and not old.get("stale") and pl.get("changed") and not force \
                        and (meta.get(full_id) or {}).get("revision") == revision:
                    out["playlists"].append(old)
                else:
                    try:
                        out["playlists"].append(self.playlist_dto(server_id, base_url, user_id, token, raw))
                    except self._error:
                        out["partial"] = True
                        if old:
                            out["playlists"].append({**old, "stale": True})
                        continue
                fresh_meta[full_id] = {"revision": revision}
        except self._error:
            out["partial"] = True
            out["playlists"] = [{**p, "stale": True} for p in before.values()]
        if playlist_meta_out is not None:
            playlist_meta_out.clear()
            playlist_meta_out.update(fresh_meta)
        self._fetch_covers(server_id, base_url, token, {str(s["coverArt"]) for s in rows if s.get("coverArt")})
        return out

    # ── Playlists ────────────────────────────────────────────────────────────
    def _playlist(self, base: str, token: str, raw: str) -> tuple[dict[str, Any], list[str]]:
        pl = self.call(base, "getPlaylist", token, {"id": raw}).get("playlist") or {}
        return pl, [str(e.get("id") or "") for e in _list(pl.get("entry"))]

    def playlist_dto(self, server_id: str, base_url: str, user_id: str, token: str, playlist_id: str,
                     pl_meta: Any = None) -> dict[str, Any]:
        raw = playlist_id.removeprefix(f"{server_id}:pl:")
        pl, ids = self._playlist(base_url, token, raw)
        # The protocol removes by position, so an entry is named by it. Unsafe ids keep their
        # place in the count but are not listed.
        rows = [(i, vid) for i, vid in enumerate(ids) if SAFE_ID.match(vid)]
        mine = pl.get("readonly") is not True and str(pl.get("owner") or user_id).lower() == user_id.lower()
        return {"id": f"{server_id}:pl:{raw}", "title": str(pl.get("name") or "Playlist"),
                "videoIds": [f"{server_id}:{vid}" for _, vid in rows], "entryIds": [f"at-{i}" for i, _ in rows],
                "editable": mine, "canDelete": mine, "readOnly": not mine}

    def playlist_action(self, base_url: str, user_id: str, token: str, server_id: str, action: str,
                        title: str, playlist_id: str, video_id: str, entry_id: str = "",
                        video_ids: list[str] | None = None) -> dict[str, Any]:
        raw = playlist_id.removeprefix(f"{server_id}:pl:")
        song = video_id.removeprefix(f"{server_id}:")
        if action == "create":
            if not title.strip():
                raise self._error("invalid_title")
            ids = [v.removeprefix(f"{server_id}:") for v in video_ids] if video_ids is not None else [song]
            ids = [i for i in ids if SAFE_ID.match(i)]
            data = self.call(base_url, "createPlaylist", token,
                             [("name", title.strip()), *(("songId", i) for i in ids[:200])], 20.0)
            new = str((data.get("playlist") or {}).get("id") or "")
            if not new:     # servers before API 1.14 answer with nothing
                for pl in _list((self.call(base_url, "getPlaylists", token).get("playlists") or {}).get("playlist")):
                    if pl.get("name") == title.strip():
                        new = str(pl.get("id") or "")
            # The rest in chunks: every id travels in the URL.
            for at in range(200, len(ids) if new else 0, 200):
                self.call(base_url, "updatePlaylist", token,
                          [("playlistId", new), *(("songIdToAdd", i) for i in ids[at:at + 200])], 20.0)
            return {"playlistId": f"{server_id}:pl:{new}" if new else ""}
        if not SAFE_ID.match(raw):
            raise self._error("invalid_request")
        if action == "delete":
            self.call(base_url, "deletePlaylist", token, {"id": raw})
            return {"deletedPlaylistId": f"{server_id}:pl:{raw}"}
        if not SAFE_ID.match(song):
            raise self._error("invalid_request")
        if action == "add":
            self.call(base_url, "updatePlaylist", token, {"playlistId": raw, "songIdToAdd": song})
        elif action == "remove":
            _, ids = self._playlist(base_url, token, raw)
            places = [i for i, vid in enumerate(ids) if vid == song]
            at = _int(entry_id[3:]) if entry_id.startswith("at-") else -1
            if at not in places:        # the list moved since it was read
                if len(places) > 1:
                    raise self._error("ambiguous_remove")
                if not places:
                    raise self._error("not_found")
                at = places[0]
            self.call(base_url, "updatePlaylist", token, {"playlistId": raw, "songIndexToRemove": at})
        else:
            raise self._error("invalid_action")
        return {"playlistId": f"{server_id}:pl:{raw}"}

    # ── One song ─────────────────────────────────────────────────────────────
    def set_favorite(self, base_url: str, user_id: str, token: str, item_id: str, enabled: bool) -> None:
        self.call(base_url, "star" if enabled else "unstar", token, {"id": item_id})

    def lyrics(self, base_url: str, token: str, item_id: str) -> dict[str, Any]:
        none = {"kind": "unavailable", "lyrics": ""}
        try:
            data = self.call(base_url, "getLyricsBySongId", token, {"id": item_id}, 8.0)
            found = _list((data.get("lyricsList") or {}).get("structuredLyrics"))
        except self._error:
            found = []
        best = next((x for x in found if x.get("synced")), found[0] if found else None)
        if not best:
            try:
                song = self.call(base_url, "getSong", token, {"id": item_id}).get("song") or {}
                data = self.call(base_url, "getLyrics", token, {
                    "artist": song.get("artist") or "", "title": song.get("title") or ""}, 8.0)
                text = str((data.get("lyrics") or {}).get("value") or "").strip()
            except self._error:
                return none
            return {"kind": "plain", "text": text, "lyrics": text} if text else none
        rows = _list(best.get("line"))
        if not best.get("synced"):
            text = "\n".join(str(r.get("value") or "") for r in rows).strip()
            return {"kind": "plain", "text": text, "lyrics": text} if text else none
        shift = int(best.get("offset") or 0)        # positive: the lyrics come sooner
        starts = [max(0, _int(r.get("start")) - shift) for r in rows]
        lines, lrc = [], []
        for i, row in enumerate(rows):
            start, text = starts[i], str(row.get("value") or "")
            end = starts[i + 1] if i + 1 < len(rows) else start + 5000
            lines.append({"startMs": start, "endMs": max(end, start + 1), "text": text})
            lrc.append(f"[{start // 60000:02d}:{start % 60000 // 1000:02d}.{start % 1000 // 10:02d}]{text}")
        return {"kind": "synced", "lines": lines, "lyrics": "\n".join(lrc)} if lines else none

    def related(self, server_id: str, base_url: str, user_id: str, token: str, item_id: str,
                instant_mix: bool = False) -> list[dict[str, Any]]:
        songs: list[dict[str, Any]] = []
        try:
            data = self.call(base_url, "getSimilarSongs", token, {"id": item_id, "count": 20}, 8.0)
            songs = _list((data.get("similarSongs") or {}).get("song"))
        except self._error:
            pass
        if not songs:       # similar songs need Last.fm on the server: the same genre does without
            try:
                song = self.call(base_url, "getSong", token, {"id": item_id}, 8.0).get("song") or {}
                if song.get("genre"):
                    data = self.call(base_url, "getRandomSongs", token, {"size": 20, "genre": song["genre"]}, 8.0)
                    songs = _list((data.get("randomSongs") or {}).get("song"))
            except self._error:
                pass
        return [self._map_track(server_id, s) for s in songs
                if SAFE_ID.match(str(s.get("id") or "")) and str(s["id"]) != item_id]

    def stream_url(self, base_url: str, item_id: str, quality: str, token: str = "") -> str:
        how = {"maxBitRate": quality, "format": "mp3", "estimateContentLength": "true"} \
            if quality in ("320", "128") else {"format": "raw"}
        return self._url(base_url, "stream", token, {"id": item_id, **how})

    def stream_headers(self, token: str) -> dict[str, str]:
        return {}

    def report_playback(self, base_url: str, token: str, item_id: str, event: str, position_sec: float = 0.0,
                        paused: bool = False, quality: str = "original") -> None:
        # "start" says what is playing now; "played" is what counts as a play.
        if event not in ("start", "played"):
            return
        try:
            self.call(base_url, "scrobble", token,
                      {"id": item_id, "submission": "true" if event == "played" else "false"}, 5.0)
        except self._error:
            pass
