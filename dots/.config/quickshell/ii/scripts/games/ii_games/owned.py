"""The games of the Steam account that are not installed, from what the client keeps on this disk.

No key, no password and nobody's session: `packageinfo.vdf` has what the account was given or
bought, and `appinfo` what each thing is called and whether it is a game. Both are only read.
"""

import hashlib
import struct
from pathlib import Path

from . import paths, vdf

PACKAGES = {0x06555627: 24, 0x06555628: 32}  # the format, and the bytes between a package's number and its data
APPS = {0x07564427: 40, 0x07564428: 60, 0x07564429: 60}  # the same, after its size
ONE_TABLE = 0x07564429  # from here on the names of the fields are once in the file
SHARD = 0x0756442A  # since December 2026 there are 256 small files in appcache/appinfo instead of one
SHARD_HEAD = 44
VERSION = 1  # of what is kept in owned.json


def _stamp(files: list[Path]) -> list:
    out = []
    for file in files:
        try:
            found = file.stat()
            out.append([str(file), found.st_mtime_ns, found.st_size])
        except OSError:
            continue
    return out


def packages(data: bytes) -> set[int]:
    """The numbers of everything in the packages of the accounts that were used here."""
    magic = struct.unpack_from("<I", data)[0]
    if magic not in PACKAGES:
        raise ValueError(f"packageinfo.vdf has a format nobody knows: {magic:#010x}")
    out: set[int] = set()
    at = 8
    while at + 4 <= len(data):
        package = struct.unpack_from("<I", data, at)[0]
        if package == 0xFFFFFFFF:
            break
        tree, at = vdf.parse_binary(data, at + 4 + PACKAGES[magic])
        about = next(iter(tree.values()), {})
        # Steam gives the package 0 to everybody: tools, and demos that nobody asked for.
        if package and isinstance(about, dict) and isinstance(about.get("appids"), dict):
            out.update(i for i in about["appids"].values() if isinstance(i, int))
    return out


def apps(file, wanted: set[int]) -> dict[int, dict]:
    """{ number: its `common` part } of the ones that are wanted. The file can have a hundred megabytes, so it is not read whole."""
    magic, _universe = struct.unpack("<II", file.read(8))
    if magic not in APPS:
        raise ValueError(f"appinfo has a format nobody knows: {magic:#010x}")
    names: list[str] | None = None
    if magic >= ONE_TABLE:
        table = struct.unpack("<q", file.read(8))[0]
        first = file.tell()
        file.seek(table)
        count = struct.unpack("<I", file.read(4))[0]
        names = [n.decode("utf-8", "replace").lower() for n in file.read().split(b"\0")[:count]]
        file.seek(first)
    out: dict[int, dict] = {}
    while True:
        head = file.read(8)
        if len(head) < 8 or head[:4] == b"\0\0\0\0":
            return out
        number, size = struct.unpack("<II", head)
        if number not in wanted:
            file.seek(size, 1)
            continue
        tree = vdf.parse_binary(file.read(size), APPS[magic], names, until="common")[0]
        common = (tree.get("appinfo") or {}).get("common")
        if isinstance(common, dict):
            out[number] = common


def shard(data: bytes, wanted: set[int]) -> dict[int, dict]:
    """The same as apps(), from one of the 256 files.

    Its parts are known and not the width of every number, so they are found out: the lengths
    have to add up to the file, and each thing begins with the SHA-1 of the rest of it.
    """
    magic, _universe, _number, _shards, count = struct.unpack_from("<5I", data)
    if magic != SHARD:
        raise ValueError(f"appinfo has a format nobody knows: {magic:#010x}")
    if not count:
        return {}
    for widths in ("QIIQ", "IIQQ", "QIQI", "IQIQ", "QQII", "IQQI"):
        rows, keys, table, payload = struct.unpack_from(f"<{widths}", data, 20)
        if SHARD_HEAD + rows + table + payload == len(data) and data.count(b"\0", SHARD_HEAD + rows, SHARD_HEAD + rows + table) == keys:
            break
    else:
        raise ValueError("the lengths of an appinfo file do not add up")
    start = SHARD_HEAD + rows + table
    names = [n.decode("utf-8", "replace").lower() for n in data[SHARD_HEAD + rows:start].split(b"\0")]
    out = {}
    for number, at in _index(data, rows // count if rows % count == 0 else 0, count, start) or _walk(data, start, names):
        if number in wanted:
            common = (vdf.parse_binary(data, at + 20, names, until="common")[0].get("appinfo") or {}).get("common")
            if isinstance(common, dict):
                out[number] = common
    return out


def _whole(data: bytes, at: int, end: int) -> bool:
    return at + 20 < end <= len(data) and hashlib.sha1(data[at + 20:end]).digest() == data[at:at + 20]


def _index(data: bytes, width: int, count: int, start: int) -> list[tuple[int, int]]:
    """(number, where it begins) of each thing, or nothing when the index is not as expected."""
    for where in range(4, width - 7, 4):
        for kind in ("<QI", "<II", "<QQ"):
            if where + struct.calcsize(kind) > width:
                continue
            first, size = struct.unpack_from(kind, data, SHARD_HEAD + where)
            for base in (start, 0):
                if _whole(data, base + first, base + first + size):
                    rows = range(SHARD_HEAD, SHARD_HEAD + width * count, width)
                    return [(struct.unpack_from("<I", data, row)[0], base + struct.unpack_from(kind, data, row + where)[0]) for row in rows]
    return []


def _walk(data: bytes, at: int, names: list[str]) -> list[tuple[int, int]]:
    """Without the index: they are one after the other. Slower, since each has to be read to know where it ends."""
    out = []
    while at + 20 < len(data):
        tree, end = vdf.parse_binary(data, at + 20, names)
        if not _whole(data, at, end):
            raise ValueError("an appinfo file is not as expected")
        out.append(((tree.get("appinfo") or {}).get("appid", 0), at))
        at = end
    return out


def read(root: Path) -> dict:
    """{ games: { number: { name, os } }, error }. Read again only when Steam has written something."""
    cache = paths.cache_dir() / "owned.json"
    licenses, one = root / "appcache/packageinfo.vdf", root / "appcache/appinfo.vdf"
    if not licenses.is_file():
        return {"games": {}, "error": ""}
    # A client that was updated can leave the old file behind.
    many = sorted((root / "appcache/appinfo").glob("appinfo_*.vdf"))
    stamp = [VERSION, *_stamp([licenses, *(many or [one])])]
    known = paths.read_json(cache, {})
    known = known if isinstance(known, dict) else {}
    mine = known.get(str(root)) or {}
    if mine.get("stamp") == stamp:
        return mine
    try:
        wanted = packages(licenses.read_bytes())
        found: dict[int, dict] = {}
        for file in many:
            found.update(shard(file.read_bytes(), wanted))
        if not many:
            with open(one, "rb") as file:
                found = apps(file, wanted)
    except (OSError, ValueError, struct.error, IndexError) as exc:
        # What was known is better than nothing, and the next time it is tried again.
        return {"games": mine.get("games", {}), "error": f"{type(exc).__name__}: {exc}"}
    games = {str(n): {"name": str(c["name"]), "os": str(c.get("oslist") or "")} for n, c in found.items() if str(c.get("type") or "").lower() == "game" and c.get("name")}
    out = {"stamp": stamp, "games": games, "error": ""}
    paths.write_json(cache, {**known, str(root): out})
    return out


def names_from_the_shop(root: Path) -> bool:
    """For a file nobody knows how to read: what the numbers are called, from Steam's shop. True when it found some."""
    from . import art  # the only part that uses the network
    cache = paths.cache_dir() / "owned.json"
    known = paths.read_json(cache, {})
    mine = (known if isinstance(known, dict) else {}).get(str(root)) or {}
    licenses = root / "appcache/packageinfo.vdf"
    try:
        left = sorted(packages(licenses.read_bytes()) - {int(n) for n in mine.get("seen", [])})
    except (OSError, ValueError, struct.error, IndexError):
        return False
    games, seen = dict(mine.get("games", {})), list(mine.get("seen", []))
    for at in range(0, len(left), 100):
        asked = {"ids": [{"appid": n} for n in left[at:at + 100]], "context": {"language": "english", "country_code": "US"}, "data_request": {}}
        try:
            answer = art.ask("https://api.steampowered.com/IStoreBrowseService/GetItems/v1/", input_json=asked)
        except art.Unreachable:
            break
        for item in (answer.get("response") or {}).get("store_items") or []:
            if isinstance(item, dict) and item.get("name") and item.get("type", 0) == 0 and item.get("appid"):
                games[str(item["appid"])] = {"name": str(item["name"]), "os": ""}
        seen += left[at:at + 100]
    if len(seen) == len(mine.get("seen", [])):
        return False
    paths.write_json(cache, {**known, str(root): {"games": games, "seen": seen}})
    return True
