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
VERSION = 2  # of what is kept in owned.json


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


# The start of a shard: the format, the universe, its number, how many there are, how many apps are in
# it, the bytes of the index, the names and their bytes, the bytes of the data, and two sums.
_HEAD = struct.Struct("<11I")
# A row of its index, up to the numbers of the things it comes with: what the app is, where, its size…
_ROW = struct.Struct("<6IQB20s2IBI")
_ROW_END = 3 * 4 + 1  # when it can be played, in three ways; the countries are a text after them


def shard(data: bytes, wanted: set[int]) -> dict[int, dict]:
    """The same as apps(), from one of the 256 files."""
    if len(data) < _HEAD.size:
        raise ValueError(f"an appinfo file has only {len(data)} bytes")
    magic, _universe, _number, _shards, count, rows, _names, table, _size, _, _ = _HEAD.unpack_from(data)
    if magic != SHARD:
        raise ValueError(f"appinfo has a format nobody knows: {magic:#010x}")
    if not count:
        return {}
    start = _HEAD.size + rows + table
    if start > len(data):
        raise ValueError("the lengths of an appinfo file do not add up")
    names = [n.decode("utf-8", "replace").lower() for n in data[_HEAD.size + rows:start].split(b"\0")]
    out = {}
    for number, at in _index(data[_HEAD.size:_HEAD.size + rows], count, data, start) or _walk(data, start, names):
        if number in wanted:
            common = (vdf.parse_binary(data, at + 20, names, until="common")[0].get("appinfo") or {}).get("common")
            if isinstance(common, dict):
                out[number] = common
    return out


def _index(index: bytes, count: int, data: bytes, start: int) -> list[tuple[int, int]]:
    """(number, where it begins) of each app, or nothing when the index is not as expected."""
    found, at = [], 0
    try:
        for _ in range(count):
            row = _ROW.unpack_from(index, at)
            found.append((row[0], row[1], row[2]))
            at = index.index(b"\0", at + _ROW.size + 4 * row[-1] + _ROW_END) + 1
    except (struct.error, ValueError):
        return []
    # From the start of the data, or of the file: the first one says, since it begins with the sum of itself.
    first, size = found[0][1:]
    for base in (start, 0):
        if _whole(data, base + first, base + first + size) or _whole(data, base + first, base + first + 20 + size):
            return [(number, base + where) for number, where, _ in found]
    return []


def _whole(data: bytes, at: int, end: int) -> bool:
    return at + 20 < end <= len(data) and hashlib.sha1(data[at + 20:end]).digest() == data[at:at + 20]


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


def _files(root: Path) -> tuple[Path, list[Path]]:
    """The licenses, and where the names are: many files, or the one of before."""
    # A client that was updated can leave the old file behind.
    many = sorted((root / "appcache/appinfo").glob("appinfo_*.vdf"))
    return root / "appcache/packageinfo.vdf", many or [root / "appcache/appinfo.vdf"]


def _seen_by_steam(root: Path) -> set[int]:
    """What the client keeps something about, for when its licenses cannot be read: pictures, and options of each user."""
    out = {int(p.name.split("_")[0]) for p in (root / "appcache/librarycache").glob("*") if p.name.split("_")[0].isdigit()}
    for settings in root.glob("userdata/*/config/localconfig.vdf"):
        try:
            # Only the numbers are looked at.
            tree = vdf.parse_text(settings.read_text(encoding="utf-8", errors="replace"))
        except (OSError, ValueError, IndexError):
            continue
        for key in ("userlocalconfigstore", "software", "valve", "steam", "apps"):
            tree = tree.get(key) if isinstance(tree, dict) else None
        out.update(int(k) for k in tree or () if str(k).isdigit())
    return out


def _wanted(root: Path) -> tuple[set[int], str]:
    """The numbers of what the account has, and what went wrong with the licenses."""
    licenses = root / "appcache/packageinfo.vdf"
    if not licenses.is_file():
        return set(), ""
    try:
        found = packages(licenses.read_bytes())
        seen = set() if found else _seen_by_steam(root)
        return found or seen, "packageinfo.vdf has no package of an account" if seen else ""
    except (OSError, ValueError, struct.error, IndexError) as exc:
        return _seen_by_steam(root), f"{type(exc).__name__}: {exc}"


def read(root: Path) -> dict:
    """{ games: { number: { name, os } }, owned, error }. Read again only when Steam has written something.

    `owned` is how many things the account has, games or not. With none, nobody signed in here.
    """
    cache = paths.cache_dir() / "owned.json"
    licenses, names = _files(root)
    if not licenses.is_file():
        return {"games": {}, "owned": 0, "error": ""}
    stamp = [VERSION, *_stamp([licenses, *names])]
    known = paths.read_json(cache, {})
    known = known if isinstance(known, dict) else {}
    mine = known.get(str(root)) or {}
    if mine.get("stamp") == stamp:
        return mine
    wanted, wrong = _wanted(root)
    found: dict[int, dict] = {}
    for file in names:
        # One that is being written does not take the other 255 with it.
        try:
            if file.parent.name == "appinfo":
                found.update(shard(file.read_bytes(), wanted))
            else:
                with open(file, "rb") as one:
                    found.update(apps(one, wanted))
        except (OSError, ValueError, struct.error, IndexError) as exc:
            wrong = wrong or f"{type(exc).__name__}: {exc}"
    games = {str(n): {"name": str(c["name"]), "os": str(c.get("oslist") or "")} for n, c in found.items() if str(c.get("type") or "").lower() == "game" and c.get("name")}
    if wrong or wanted and not found:
        # What was known is better than nothing, and the next time it is tried again.
        return {"games": {**mine.get("games", {}), **games}, "owned": len(wanted), "error": wrong or "none of what the account has is in appinfo"}
    out = {"stamp": stamp, "games": games, "owned": len(wanted), "error": ""}
    paths.write_json(cache, {**known, str(root): out})
    return out


def explain(root: Path) -> list[str]:
    """For `doctor`: each step, with the first bytes of each file. Nothing that says whose account it is."""
    licenses, names = _files(root)
    out = []
    for file in [licenses, *names[:2]]:
        try:
            with open(file, "rb") as one:
                head = one.read(48)
            out.append(f"{file.name}: {file.stat().st_size} bytes, begins with {head[:48].hex(' ', 4) if file.parent.name == 'appinfo' else head[:8].hex(' ', 4)}")
        except OSError as exc:
            out.append(f"{file.name}: {exc.strerror}")
    if len(names) > 2:
        out.append(f"{len(names)} files of names")
    wanted, wrong = _wanted(root)
    out.append(f"licenses: {len(wanted)} things" + (f", from what the client has seen because of {wrong}" if wrong else ""))
    account = read(root)
    out.append(f"names: {len(account['games'])} games" + (f", error: {account['error']}" if account["error"] else ""))
    return out


def names_from_the_shop(root: Path) -> bool:
    """For a file nobody knows how to read: what the numbers are called, from Steam's shop. True when it found some."""
    from . import art  # the only part that uses the network
    cache = paths.cache_dir() / "owned.json"
    known = paths.read_json(cache, {})
    mine = (known if isinstance(known, dict) else {}).get(str(root)) or {}
    left = sorted(_wanted(root)[0] - {int(n) for n in mine.get("seen", [])})
    games, seen = dict(mine.get("games", {})), list(mine.get("seen", []))
    for at in range(0, len(left), 100):
        asked = {"ids": [{"appid": n} for n in left[at:at + 100]], "context": {"language": "english", "country_code": "US"}, "data_request": {}}
        try:
            answer = art.ask("https://api.steampowered.com/IStoreBrowseService/GetItems/v1/", input_json=asked)
        except art.Unreachable:
            break
        if not isinstance(answer.get("response"), dict):
            break
        for item in (answer.get("response") or {}).get("store_items") or []:
            if isinstance(item, dict) and item.get("name") and item.get("type", 0) == 0 and item.get("appid"):
                games[str(item["appid"])] = {"name": str(item["name"]), "os": ""}
        seen += left[at:at + 100]
    if len(seen) == len(mine.get("seen", [])):
        return False
    paths.write_json(cache, {**known, str(root): {"games": games, "seen": seen}})
    return True
