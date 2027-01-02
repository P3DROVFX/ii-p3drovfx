"""What the launchers are downloading now, read from what they write on the disk.

Neither Steam nor Heroic tells anybody else how a download goes, and there is no way to ask
them to pause one. Steam's own counter in the manifest stays still until the end, so what
counts is how much its folder of downloads takes. Heroic writes each step in its log.
"""

import os
import re
import time
from pathlib import Path

from . import heroic, paths, steam

EVERY = 2.0  # seconds
IDLE = 6.0  # the same, when all there is waits
SPEED_OVER = 12.0  # seconds that the speed is measured in: Steam writes in large pieces
OLD = 30  # seconds: a log that says nothing for this long is not of a download that goes on
_PROGRESS = re.compile(r"Progress for (.+?): ([\d.]+)%(?:/([\d.]+ ?[KMGT]?i?B))?(?:/([\d:]+))?(?:.*?Down: ([\d.]+) ?([KMG]?i?B)/s)?")


def _bytes(number: str, unit: str) -> int:
    return int(float(number) * {"K": 1024, "M": 1024 ** 2, "G": 1024 ** 3, "T": 1024 ** 4}.get(unit[:1], 1))


def _seconds(clock: str) -> int:
    out = 0
    for part in clock.split(":"):
        out = out * 60 + int(part or 0)
    return out


class Steam:
    def __init__(self):
        self.known: dict[Path, tuple[int, dict]] = {}
        # { number: [(when, how much)] }, to know the speed.
        self.seen: dict[str, list[tuple[float, int]]] = {}
        self.libraries = [lib for one in steam.installs() for lib in steam.libraries(one.root)[0]]

    def manifests(self):
        for lib in self.libraries:
            for acf in (lib / "steamapps").glob("appmanifest_*.acf"):
                try:
                    stamp = acf.stat().st_mtime_ns
                except OSError:
                    continue
                if self.known.get(acf, (0, {}))[0] != stamp:
                    self.known[acf] = (stamp, steam.manifest(acf))
                yield lib, self.known[acf][1]

    def read(self, now: float) -> list[dict]:
        out = []
        for lib, manifest in self.manifests():
            appid, name = str(manifest.get("appid") or ""), str(manifest.get("name") or "")
            if not steam.is_busy(manifest) or not name or steam.is_tool(appid, name, lib / "steamapps/common" / str(manifest.get("installdir") or "")):
                continue
            progress = steam.progress(manifest, lib)
            done, total = (progress["done"], progress["total"]) if progress else (0, 0)
            seen = self.seen[appid] = [s for s in self.seen.get(appid, []) if now - s[0] <= SPEED_OVER] + [(now, done)]
            took = now - seen[0][0]
            speed = max(0, int((done - seen[0][1]) / took)) if took > 0 else 0
            phase = steam.phase(manifest)
            if phase == "downloading" and not speed and took > SPEED_OVER - EVERY - 1:
                phase = "waiting"  # paused or in the queue: the manifest says the same of both
            out.append({"id": f"steam:{appid}", "title": name, "phase": phase, "done": done, "total": total, "speed": speed,
                        "left": int((total - done) / speed) if speed else 0})
        return out


class Heroic:
    def __init__(self):
        self.roots = [(root, state) for (root, _), state in zip(heroic.roots(), (paths.state_home(), paths.flatpak_app(heroic.APP) / ".local/state")) if root.is_dir()]

    def read(self, now: float) -> list[dict]:
        out = []
        for root, state in self.roots:
            queue = paths.read_json(root / "store/download-manager.json", {})
            waiting = queue.get("queue") if isinstance(queue, dict) else None
            for i, item in enumerate(x for x in (waiting if isinstance(waiting, list) else []) if isinstance(x, dict)):
                params = item.get("params") if isinstance(item.get("params"), dict) else {}
                info = params.get("gameInfo") if isinstance(params.get("gameInfo"), dict) else {}
                app, title = str(params.get("appName") or ""), str(info.get("title") or "")
                if not app:
                    continue
                one = {"id": f"heroic:{params.get('runner') or info.get('runner')}:{app}", "title": title or app, "phase": "waiting", "done": 0, "total": 0, "speed": 0, "left": 0}
                # Only the first of the queue goes on, one after the other.
                out.append({**one, **(self._log(state / "Heroic/logs/heroic.log", title) if i == 0 else {})})
        return out

    def _log(self, log: Path, title: str) -> dict:
        try:
            with open(log, "rb") as file:
                if time.time() - os.fstat(file.fileno()).st_mtime > OLD:
                    return {}
                file.seek(max(0, os.fstat(file.fileno()).st_size - 65536))
                text = file.read().decode("utf-8", "replace")
        except OSError:
            return {}
        last = next((m for m in reversed(list(_PROGRESS.finditer(text))) if m[1] == title), None)
        if not last:
            return {"phase": "downloading"}
        # It says how far it is as a part of a hundred, and not of how much.
        return {"phase": "downloading", "done": int(float(last[2]) * 100), "total": 10000, "speed": _bytes(last[5], last[6]) if last[5] else 0,
                "left": _seconds(last[4]) if last[4] else 0}


def follow(say, patience: float = 0.0) -> dict:
    """Says what is being downloaded each time it changes, until nothing is for `patience` seconds.

    `changed` at the end is whether the library has to be read again.
    """
    readers = [Steam(), Heroic()]
    first, before, last, shell = True, None, time.monotonic(), os.getppid()
    ended: set[str] = set()
    while True:
        now = time.monotonic()
        rows = [row for reader in readers for row in reader.read(now)]
        if rows != before:
            say({"downloads": rows})
        here = {r["id"] for r in rows}
        was = {r["id"] for r in before or ()}
        # One that began or that ended is not as the library has it.
        if not first and here != was:
            ended |= here ^ was
            say({"changed": sorted(here ^ was)})
        before, first = rows, False
        if rows:
            last = now
        elif now - last >= patience:
            return {"ok": True, "changed": sorted(ended)}
        if os.getppid() != shell:
            return {"ok": False, "code": "alone", "error": "Nobody is listening any more"}
        time.sleep(IDLE if rows and all(r["phase"] == "waiting" for r in rows) else EVERY)
