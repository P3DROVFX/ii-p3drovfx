"""YouTube Music & local audio cache for gapless Dual-Deck DJ mixing.

Stores cached audio files in ~/.cache/ii-p3drovfx/music-mix/audio/<videoId>.<ext>
with a 2.0 GB LRU budget and per-videoId deduplication so prefetch, analysis,
and playback never download the same track twice.
"""

from __future__ import annotations

import glob
import hashlib
import heapq
import os
import re
import shutil
import subprocess
import threading
import time
import urllib.request
from collections import Counter
from concurrent.futures import Future
from pathlib import Path
from typing import Any, Callable

CACHE_ROOT = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache")) / "ii-p3drovfx" / "music-mix"
AUDIO_CACHE_DIR = CACHE_ROOT / "audio"
MAX_CACHE_BYTES = 2 * 1024 * 1024 * 1024  # 2.0 GB LRU cap

_YT_ID_RE = re.compile(r"^[A-Za-z0-9_-]{11}$")
_SAFE_KEY_RE = re.compile(r"[^A-Za-z0-9_-]+")
_AUDIO_EXTS = (".webm", ".m4a", ".opus", ".ogg", ".mp3", ".flac", ".wav")
_UA = (
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
)


def is_youtube_id(video_id: str) -> bool:
    return bool(video_id and _YT_ID_RE.match(video_id))


def _safe_stem(video_id: str) -> str:
    return _SAFE_KEY_RE.sub("_", video_id)[:80]


# Files a deck has open: it reads them again at every seek, so making room must not take them.
# Counted, because the same song can be on deck A, on deck B and in the preview.
_pins: Counter[str] = Counter()
_pins_lock = threading.Lock()


def pin(path: Path) -> None:
    with _pins_lock:
        _pins[str(path)] += 1


def unpin(path: Path) -> None:
    with _pins_lock:
        _pins[str(path)] -= 1
        if _pins[str(path)] <= 0:
            del _pins[str(path)]


def _pinned() -> set[str]:
    with _pins_lock:
        return set(_pins)


_PART_RE = re.compile(r"\.(\d+)\.\d+\.part")


def _is_running(pid: int) -> bool:
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        pass
    return True


# Priorities up to this one belong to songs that play next.
URGENT_PRIORITY = 2
QUEUE_PRIORITY = 5


class AudioCache:
    """Thread-safe audio cache with background prefetch and 2.0 GB LRU eviction."""

    def __init__(
        self,
        cache_dir: Path | None = None,
        max_bytes: int = MAX_CACHE_BYTES,
        worker_script: Path | None = None,
        on_event: Callable[[dict], None] | None = None,
    ):
        self.cache_dir = Path(cache_dir) if cache_dir else AUDIO_CACHE_DIR
        self.cache_dir.mkdir(parents=True, exist_ok=True)
        self.max_bytes = max(64 * 1024 * 1024, int(max_bytes))
        self.worker_script = (
            Path(worker_script)
            if worker_script
            else Path(__file__).resolve().with_name("worker")
        )
        self.on_event = on_event
        self._lock = threading.Lock()
        self._inflight: dict[str, Future] = {}
        self._closed = False
        # Downloads run in priority order. The first two threads only take songs about to
        # play, the second songs of the queue, and only one works through long lists: they
        # never keep the next song waiting, nor take the connection from the rest of the app.
        self._jobs: dict[str, dict[str, Any]] = {}
        self._heap: list[tuple[int, int, str]] = []
        self._seq = 0
        self._work = threading.Condition(self._lock)
        self._resolvers = ["--audio-signed", "--audio"]
        for limit in (URGENT_PRIORITY, URGENT_PRIORITY, QUEUE_PRIORITY, None):
            threading.Thread(target=self._fetch_loop, args=(limit,), name="mix-fetch", daemon=True).start()
        self._sources_lock = threading.Lock()
        self._sources = None
        self._source_revision = None

    def close(self) -> None:
        self._closed = True
        with self._work:
            for job in self._jobs.values():
                job["future"].cancel()
            self._jobs.clear()
            self._heap.clear()
            self._work.notify_all()
        with self._sources_lock:
            if self._sources:
                self._sources.close()
                self._sources = None

    def _emit(self, payload: dict) -> None:
        if self.on_event:
            try:
                self.on_event(payload)
            except Exception:
                pass

    def find_cached(self, video_id: str, local_path: str | None = None) -> Path | None:
        """Return existing local path or cached audio file (touching mtime for LRU)."""
        # Resolve managed IDs before trusting paths or a previous account's cache.
        if video_id.startswith(("local:", "jf-")):
            return None
        if local_path:
            p = Path(local_path)
            if p.is_file() and p.stat().st_size > 1024:
                return p
        if video_id and os.path.sep in video_id:
            p = Path(video_id)
            if p.is_file() and p.stat().st_size > 1024:
                return p
        stem = _safe_stem(video_id)
        for ext in _AUDIO_EXTS:
            candidate = self.cache_dir / f"{stem}{ext}"
            if candidate.is_file() and candidate.stat().st_size > 4096:
                try:
                    os.utime(candidate, None)
                except OSError:
                    pass
                return candidate
        return None

    def ensure(self, video_id: str, local_path: str | None = None, timeout: float = 90.0) -> Path:
        """Ensure audio for video_id is available on disk, downloading if needed."""
        existing = self.find_cached(video_id, local_path)
        if existing:
            return existing
        fut = self.prefetch(video_id, local_path, priority=0)
        return fut.result(timeout=timeout)

    def prefetch(self, video_id: str, local_path: str | None = None, priority: int = 1) -> Future:
        """Schedule a download. Asking again for the same song joins it and can only move it up."""
        existing = self.find_cached(video_id, local_path)
        if existing:
            fut: Future = Future()
            fut.set_result(existing)
            return fut

        with self._work:
            cur = self._inflight.get(video_id)
            if cur is not None and not cur.done():
                job = self._jobs.get(video_id)
                if job and priority < job["priority"]:
                    self._push(video_id, job, priority)
                return cur
            fut = Future()
            if self._closed:
                fut.set_exception(RuntimeError("cache_closed"))
                return fut
            self._inflight[video_id] = fut
            self._push(video_id, {"future": fut, "local": local_path}, priority)
        return fut

    def cancel(self, video_ids) -> set[str]:
        """Forget downloads nobody waits for any more: the ones not started, and not wanted by
        the songs about to play. Returns those it dropped."""
        dropped = {}
        with self._work:
            for vid in video_ids:
                job = self._jobs.get(vid)
                if job and job["priority"] >= QUEUE_PRIORITY:
                    del self._jobs[vid]
                    self._inflight.pop(vid, None)
                    dropped[vid] = job["future"]
        for future in dropped.values():
            future.cancel()
        return set(dropped)

    def _push(self, video_id: str, job: dict[str, Any], priority: int) -> None:
        job["priority"] = priority
        self._jobs[video_id] = job
        self._seq += 1
        heapq.heappush(self._heap, (priority, self._seq, video_id))
        self._work.notify_all()

    def _fetch_loop(self, limit: int | None) -> None:
        while True:
            with self._work:
                while not self._closed and not (self._heap and (limit is None or self._heap[0][0] <= limit)):
                    self._work.wait()
                if self._closed:
                    return
                priority, _seq, video_id = heapq.heappop(self._heap)
                job = self._jobs.get(video_id)
                if job is None or job["priority"] != priority:
                    continue    # moved up or already taken
                del self._jobs[video_id]
            fut = job["future"]
            if not fut.set_running_or_notify_cancel():
                continue
            try:
                result = self._fetch_and_store(video_id, job["local"])
            except BaseException as exc:
                error, result = exc, None
            else:
                error = None
            with self._lock:
                if self._inflight.get(video_id) is fut:
                    del self._inflight[video_id]
            if error is not None:
                fut.set_exception(error)
            else:
                fut.set_result(result)

    def _resolve_source(self, video_id):
        from sources import SourcesManager, _state_dir

        with self._sources_lock:
            if self._closed:
                raise RuntimeError("cache_closed")
            directory = _state_dir()
            files = ("local_index.json", "opened_files.json", "config.json", "local_state.json")
            revision = tuple(p.stat().st_mtime_ns if p.exists() else 0
                             for p in (directory / name for name in files))
            if self._sources is None or revision != self._source_revision:
                if self._sources:
                    self._sources.close()
                self._sources = SourcesManager()
                self._source_revision = revision
            return self._sources.resolve_play(video_id)

    def _source_audio(self, video_id: str) -> Path:
        from sources import _NO_REDIRECT_OPENER

        info = self._resolve_source(video_id)
        url = info["url"]
        local = info["isLocal"]
        if local:
            source = Path(url)
            if "startSeconds" not in info and "endSeconds" not in info:
                return source
            start = float(info.get("startSeconds", 0))
            end = info.get("endSeconds")
            identity = (video_id, url, source.stat().st_mtime_ns, start, end)
        else:
            # Include authentication context in the digest, never in filenames or logs.
            identity = (video_id, url, sorted(info["headers"].items()))
        key = hashlib.sha256(repr(identity).encode()).hexdigest()
        dest = self.cache_dir / (key + (".flac" if local else ".audio"))
        if dest.is_file() and dest.stat().st_size:
            os.utime(dest, None)
            return dest
        part = dest.with_suffix(f".{os.getpid()}.{threading.get_ident()}.part")
        try:
            if local:
                # Materialize just the segment so analysis, seeks, preview and
                # export all use the same track-relative timeline.
                cmd = ["ffmpeg", "-nostdin", "-v", "error", "-ss", str(start), "-i", url]
                if end is not None:
                    if float(end) <= start:
                        raise ValueError("invalid_cue_segment")
                    cmd += ["-t", str(float(end) - start)]
                subprocess.run(cmd + ["-map", "0:a:0", "-map_metadata", "-1", "-f", "flac", "-y", str(part)],
                               check=True, timeout=90, stderr=subprocess.DEVNULL)
            else:
                request = urllib.request.Request(url, headers=info["headers"])
                with _NO_REDIRECT_OPENER.open(request, timeout=25) as response, part.open("xb") as out:
                    os.chmod(part, 0o600)
                    while chunk := response.read(131072):
                        if self._closed:
                            raise RuntimeError("cache_closed")
                        out.write(chunk)
            if not part.stat().st_size:
                raise RuntimeError("empty_audio")
            os.replace(part, dest)
            self._evict_lru()
            return dest
        finally:
            part.unlink(missing_ok=True)

    def _fetch_and_store(self, video_id: str, local_path: str | None = None) -> Path:
        if self._closed:
            raise RuntimeError("cache_closed")
        existing = self.find_cached(video_id, local_path)
        if existing:
            return existing
        if video_id.startswith(("local:", "jf-")):
            try:
                return self._source_audio(video_id)
            except Exception:
                # Signed stream URLs can occur in HTTP exception messages.
                raise RuntimeError("source_unavailable") from None
        if not is_youtube_id(video_id):
            raise FileNotFoundError(f"unsupported_or_missing_track:{video_id}")

        self._emit({"event": "cacheStatus", "videoId": video_id, "state": "downloading"})
        stem = _safe_stem(video_id)
        part = self.cache_dir / f"{stem}.{os.getpid()}.{threading.get_ident()}.part"

        try:
            ext = ""
            # A resolved link can still be refused (403): try the other resolver before
            # yt-dlp, and start with the one that worked last time.
            for flag in list(self._resolvers):
                url = self._resolve_stream_url(video_id, flag)
                ext = self._download_url(url, part) if url else ""
                if ext and part.is_file() and part.stat().st_size >= 4096:
                    if self._resolvers[0] != flag:
                        self._resolvers = [flag] + [f for f in self._resolvers if f != flag]
                    break
            if not ext or not part.is_file() or part.stat().st_size < 4096:
                if part.exists():
                    part.unlink(missing_ok=True)
                ext = self._download_via_ytdlp(video_id, part)
            if not part.is_file() or part.stat().st_size < 4096:
                raise RuntimeError("empty_audio_download")

            final = self.cache_dir / f"{stem}{ext}"
            os.replace(part, final)
            self._evict_lru()
            self.clear_stale_parts()
            self._emit({
                "event": "cacheStatus",
                "videoId": video_id,
                "state": "ready",
                "bytes": final.stat().st_size,
            })
            return final
        except Exception as exc:
            for left in self.cache_dir.glob(f"{glob.escape(part.name)}*"):     # yt-dlp adds an extension
                left.unlink(missing_ok=True)
            self._emit({
                "event": "cacheStatus",
                "videoId": video_id,
                "state": "error",
                "error": str(exc)[:120],
            })
            raise

    def _resolve_stream_url(self, video_id: str, flag: str) -> str | None:
        """Resolve a stream URL with the app's own worker (--audio / --audio-signed)."""
        if self._closed or not self.worker_script.is_file():
            return None
        try:
            proc = subprocess.run(
                [str(self.worker_script), flag, video_id],
                capture_output=True,
                text=True,
                timeout=22,
                check=False,
            )
            if proc.returncode == 0 and proc.stdout:
                first = proc.stdout.splitlines()[0].strip()
                if first.startswith("http://") or first.startswith("https://"):
                    return first
        except Exception:
            pass
        return None

    def _download_url(self, url: str, dest: Path) -> str:
        """Stream-download a resolved YouTube audio URL into dest."""
        req = urllib.request.Request(url, headers={"User-Agent": _UA})
        try:
            with urllib.request.urlopen(req, timeout=25) as resp:
                ctype = (resp.headers.get("Content-Type") or "").lower()
                ext = ".m4a" if "mp4" in ctype or "m4a" in ctype else ".webm"
                with open(dest, "wb") as out:
                    while True:
                        if self._closed:
                            raise RuntimeError("cache_closed")
                        chunk = resp.read(131072)
                        if not chunk:
                            break
                        out.write(chunk)
                return ext
        except Exception:
            return ""

    def _download_via_ytdlp(self, video_id: str, dest_part: Path) -> str:
        """Fallback direct download via yt-dlp when raw HTTP URL fails or expires."""
        if self._closed:
            raise RuntimeError("cache_closed")
        ytdlp = shutil.which("yt-dlp")
        if not ytdlp:
            raise RuntimeError("yt_dlp_missing")
        tmpl = str(dest_part) + ".%(ext)s"
        env = os.environ.copy()
        env.setdefault("NODE_OPTIONS", "--max-old-space-size=384 --max-semi-space-size=4")
        cmd = [
            ytdlp,
            "--ignore-config",
            "--no-playlist",
            "--no-warnings",
            "--no-part",
            "--js-runtimes", "node",
            "--socket-timeout", "10",
            "--retries", "2",
            "-f", "ba[ext=webm]/ba[ext=m4a]/ba/b",
            "-o", tmpl,
            f"https://www.youtube.com/watch?v={video_id}",
        ]
        proc = subprocess.run(cmd, capture_output=True, text=True, timeout=60, env=env, check=False)
        if proc.returncode != 0:
            raise RuntimeError(f"ytdlp_failed:{proc.returncode}")
        prefix = dest_part.name + "."
        for f in self.cache_dir.iterdir():
            if f.name.startswith(prefix) and f.is_file() and f.stat().st_size > 4096:
                ext = f.suffix.lower()
                if ext not in _AUDIO_EXTS:
                    ext = ".webm"
                os.replace(f, dest_part)
                return ext
        raise RuntimeError("ytdlp_no_output")

    def _evict_lru(self) -> None:
        """Enforce 2.0 GB LRU disk budget."""
        try:
            files = []
            total = 0
            pinned = _pinned()
            for f in self.cache_dir.iterdir():
                if ".part" in f.name or not f.is_file():
                    continue
                st = f.stat()
                total += st.st_size
                files.append((st.st_mtime, st.st_size, f))
            if total <= self.max_bytes:
                return
            files.sort(key=lambda x: x[0])  # oldest touched first
            target = int(self.max_bytes * 0.88)
            for _mtime, sz, f in files:
                if total <= target:
                    break
                if str(f) in pinned:
                    continue
                try:
                    f.unlink(missing_ok=True)
                    total -= sz
                except OSError:
                    pass
        except OSError:
            pass

    def stats(self) -> dict:
        total = 0
        count = 0
        try:
            for f in self.cache_dir.iterdir():
                if f.is_file() and ".part" not in f.name:
                    total += f.stat().st_size
                    count += 1
        except OSError:
            pass
        return {
            "dir": str(self.cache_dir),
            "files": count,
            "bytes": total,
            "maxBytes": self.max_bytes,
            "usedRatio": round(total / max(1, self.max_bytes), 4),
        }

    def clear_stale_parts(self) -> None:
        """Remove what a download left behind when its process ended before it did."""
        now = time.time()
        for f in self.cache_dir.iterdir():
            if ".part" not in f.name:
                continue
            owner = _PART_RE.search(f.name)
            try:
                quiet = now - f.stat().st_mtime
                if quiet > 300 or (owner and not _is_running(int(owner[1]))):
                    f.unlink(missing_ok=True)
            except OSError:
                pass
