"""Lyrics for a downloaded song, from the sources "Automatic" uses in Now playing.

Same order as apps/services/LyricsService.qml: word-timed answers first (BetterLyrics,
lrcmux, NetEase), then line-synced (BetterLyrics, LRCLib, YouTube Music), then plain text
(the same three, and Genius when its key is set). A source that fails counts as empty.
The result is LRC or plain text, which every player reads from the tags: only the line
times are kept.
"""

from __future__ import annotations

import json
import re
import subprocess
import threading
import time
import unicodedata
import urllib.parse
from pathlib import Path
from typing import Any

TIMEOUT = 12
DEADLINE = 25
# A recording of another length has other timings.
DURATION_TOLERANCE = 4
GENIUS_SCRIPT = Path(__file__).resolve().parent.parent / "lyrics" / "genius-lyrics.js"
EDITION_RE = re.compile(r"\b(remaster(ed)?|deluxe|bonus|expanded|edition|live|mono|stereo|anniversary|edit|mix|rework)\b", re.I)
CREDIT_RE = re.compile(r"^\s*(作词|作曲|编曲|制作人|制作|混音|母带|和声|吉他|贝斯|鼓|录音|监制|出品|词|曲|lyrics?|lyricist|composer|producer|written by|arranger)\s*[:：]", re.I)
VOICE_RE = re.compile(r"^(?:v1000|v1|v2|both|duet|bg|background)\s*:\s*", re.I)

Line = tuple[int, str]  # start in ms, text


def clean_title(raw: Any) -> str:
    """Without "(Official Video)", "[4K]" or "- Remastered 2011"."""
    title = str(raw or "").strip()
    text = re.sub(r"\s*[(\[{][^)\]}]*[)\]}]\s*", " ", title)
    main, _, suffix = text.partition(" - ")
    if suffix and EDITION_RE.search(suffix):
        text = main
    return " ".join(text.split()) or title


def first_artist(raw: Any) -> str:
    return re.split(r",| & | x | feat\.? | ft\.? | featuring ", str(raw or ""), maxsplit=1, flags=re.I)[0].strip()


def match_key(text: Any) -> str:
    plain = unicodedata.normalize("NFKC", str(text or "")).casefold()
    core = re.sub(r"\b(feat|ft)\b\.?.*$", " ", clean_title(plain))
    return re.sub(r"[\W_]+", "", core) or re.sub(r"[\W_]+", "", plain)


def to_lrc(lines: list[Line]) -> str:
    return "\n".join(f"[{ms // 60000:02d}:{ms % 60000 // 1000:02d}.{ms % 1000 // 10:02d}]{text}" for ms, text in lines)


def parse_lrcmux(data: Any, duration: float) -> list[Line]:
    if not isinstance(data, dict) or (data.get("meta") or {}).get("level") != "word":
        return []
    length = float((data.get("track") or {}).get("duration") or 0)
    if duration > 0 and length > 0 and abs(length - duration) > DURATION_TOLERANCE:
        return []
    return _sung((line.get("start"), "".join(str(w.get("text") or "") for w in line.get("words") or []))
                 for line in data.get("lines") or [])


def parse_yrc(yrc: Any) -> list[Line]:
    heads = (re.match(r"\[(\d+),\d+\](.*)", raw) for raw in str(yrc or "").splitlines())
    return _sung((m.group(1), re.sub(r"\(\d+,\d+,\d+\)", "", m.group(2))) for m in heads if m)


def _sung(rows: Any) -> list[Line]:
    out: list[Line] = []
    for start, raw in rows:
        text = VOICE_RE.sub("", " ".join(str(raw).split())).strip()
        if text and not CREDIT_RE.match(text):
            out.append((max(0, int(float(start or 0))), text))
    return sorted(out, key=lambda line: line[0])


def pick_netease(data: Any, title: str, artist: str, duration: float) -> int:
    """Closest-length hit with this title and artist; a wrong song is worse than none."""
    want, by = match_key(title), match_key(artist)
    best, best_off = 0, float("inf")
    for song in ((data or {}).get("result") or {}).get("songs") or []:
        names = [match_key(a.get("name")) for a in song.get("artists") or []]
        if match_key(song.get("name")) != want or not any(n and (n in by or by in n) for n in names):
            continue
        off = abs(float(song.get("duration") or 0) / 1000 - duration) if duration > 0 else 0
        if off <= DURATION_TOLERANCE and off < best_off:
            best, best_off = int(song.get("id") or 0), off
    return best


def pick_lrclib(results: Any, title: str, artist: str, duration: float) -> tuple[str, str]:
    """(synced, plain) of the closest version of this song."""
    want, by = match_key(title), match_key(artist)
    synced, plain = ("", float("inf")), ("", float("inf"))
    for item in results if isinstance(results, list) else []:
        found = match_key(item.get("artistName"))
        if item.get("instrumental") or match_key(item.get("trackName")) != want or not found:
            continue
        if by not in found and found not in by:
            continue
        off = abs(float(item.get("duration") or 0) - duration) if duration > 0 else 0
        timed, text = str(item.get("syncedLyrics") or "").strip(), str(item.get("plainLyrics") or "").strip()
        if timed and off <= DURATION_TOLERANCE and off < synced[1]:
            synced = (timed, off)
        # The words of another version are still right.
        if text and off < plain[1]:
            plain = (text, off)
    return synced[0], plain[0]


class Finder:
    def __init__(self, track: dict[str, Any], artist: str, duration: float, network: dict[str, Any]) -> None:
        self.video_id = str(track.get("videoId") or "")
        self.title = clean_title(track.get("title"))
        self.artist = first_artist(artist)
        self.duration = duration
        self.proxy = str(network.get("proxy") or "")
        self.genius_key = str(network.get("geniusKey") or "")

    def get(self, url: str, **query: Any) -> Any:
        # curl, like the QML providers: yt-dlp's client hangs on BetterLyrics' "not here" answers.
        command = ["curl", "-sfL", "-m", str(TIMEOUT), "-A", "Mozilla/5.0"]
        if self.proxy:
            command += ["-x", self.proxy]
        try:
            reply = subprocess.run([*command, f"{url}?{urllib.parse.urlencode(query)}"], capture_output=True, timeout=TIMEOUT + 3)
            return json.loads(reply.stdout)
        except (OSError, ValueError, subprocess.SubprocessError):
            return None

    def betterlyrics(self) -> tuple[bool, list[Line], str]:
        """(has word timing, lines, plain text)"""
        import sources

        seconds = round(self.duration)
        for length in ([seconds, seconds + 1, seconds - 1, None] if seconds > 0 else [None]):
            query = {"s": self.title, "a": self.artist} | ({"d": length} if length else {})
            ttml = str((self.get("https://api.betterlyrics.org/getLyrics", **query) or {}).get("ttml") or "")
            parsed = sources.parse_lyrics_text(ttml)
            if parsed["kind"] == "unavailable":
                continue
            rows = parsed.get("lines") or []
            lines = _sung((row["startMs"], row["text"]) for row in rows)
            timed = len({ms for ms, _ in lines}) > 1
            return timed and any(row.get("words") for row in rows), lines if timed else [], str(parsed.get("lyrics") or "")
        return False, [], ""

    def lrcmux(self) -> list[Line]:
        query = {"title": self.title, "artist": self.artist, "level": "word", "strict": "true"}
        if self.duration > 0:
            query["duration"] = str(round(self.duration))
        return parse_lrcmux(self.get("https://api.lrcmux.dev/get", **query), self.duration)

    def netease(self) -> list[Line]:
        found = self.get("https://music.163.com/api/search/get", s=f"{self.title} {self.artist}", type=1, limit=10)
        song = pick_netease(found, self.title, self.artist, self.duration)
        data = self.get("https://music.163.com/api/song/lyric/v1", id=song, lv=1, yv=1) if song else None
        return parse_yrc(((data or {}).get("yrc") or {}).get("lyric"))

    def lrclib(self) -> tuple[str, str]:
        found = self.get("https://lrclib.net/api/search", track_name=self.title, artist_name=self.artist)
        return pick_lrclib(found, self.title, self.artist, self.duration)

    def youtube(self) -> tuple[list[Line], str]:
        try:
            from ytmusicapi import YTMusic

            api = YTMusic(proxies={"http": self.proxy, "https": self.proxy} if self.proxy else None)
            page = api.get_watch_playlist(videoId=self.video_id).get("lyrics")
            data = api.get_lyrics(page, timestamps=True) if page else None
            text = (data or {}).get("lyrics") or ""
            if isinstance(text, str):
                return [], text.strip()
            lines = _sung((line.start_time, line.text) for line in text)
            return lines, "\n".join(line for _, line in lines)
        except Exception:
            return [], ""

    def genius(self) -> str:
        if not self.genius_key:
            return ""
        try:
            # The key is an argument of the script, as when Now playing runs it.
            text = subprocess.run(["node", str(GENIUS_SCRIPT), self.genius_key, self.title, self.artist],
                                  capture_output=True, text=True, timeout=25).stdout
        except (OSError, subprocess.SubprocessError):
            return ""
        # First line is the page title; bracketed lines are section tags.
        return "\n".join(line for line in text.split("\n")[1:] if not re.fullmatch(r"\s*\[.*\]\s*", line)).strip()


def find(track: dict[str, Any], artist: str, duration: float, network: dict[str, Any]) -> tuple[str, str]:
    """(LRC or plain text, source name), or ("", "")."""
    finder = Finder(track, artist, duration, network)
    if not finder.title or not finder.artist:
        return "", ""
    # Asked together, as some take several seconds to say no; the order below still decides.
    # Daemon threads: cancelling the download does not wait for them.
    asked = {name: _Answer(ask, empty) for name, ask, empty in (
        ("better", finder.betterlyrics, (False, [], "")), ("lrcmux", finder.lrcmux, []),
        ("netease", finder.netease, []), ("lrclib", finder.lrclib, ("", "")), ("youtube", finder.youtube, ([], "")))}
    words, better, better_plain = asked["better"].get()
    if words:
        return to_lrc(better), "BetterLyrics"
    for name, label in (("lrcmux", "lrcmux"), ("netease", "NetEase")):
        lines = asked[name].get()
        if lines:
            return to_lrc(lines), label
    if better:
        return to_lrc(better), "BetterLyrics"
    synced, lrclib_plain = asked["lrclib"].get()
    if synced:
        return synced, "LRCLib"
    youtube, youtube_plain = asked["youtube"].get()
    if youtube:
        return to_lrc(youtube), "YouTube Music"
    for label, text in (("BetterLyrics", better_plain), ("LRCLib", lrclib_plain), ("YouTube Music", youtube_plain)):
        if text:
            return text, label
    text = finder.genius()
    return text, "Genius" if text else ""


class _Answer:
    """One source's answer, `empty` when it fails or is still silent at the deadline."""

    def __init__(self, ask: Any, empty: Any) -> None:
        self.value, self.deadline = empty, time.monotonic() + DEADLINE

        def run() -> None:
            try:
                self.value = ask()
            except Exception:
                pass

        self.thread = threading.Thread(target=run, daemon=True)
        self.thread.start()

    def get(self) -> Any:
        self.thread.join(max(0.0, self.deadline - time.monotonic()))
        return self.value
