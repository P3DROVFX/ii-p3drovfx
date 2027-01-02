"""Valve's two formats: the text one (libraryfolders, appmanifest, localconfig) and the binary one (shortcuts, appinfo)."""

import re

_TOKEN = re.compile(r'"((?:\\.|[^"\\])*)"|([{}])|//[^\n]*|([^\s{}"]+)')
_ESCAPE = re.compile(r"\\(.)")


def _unescape(text: str) -> str:
    return _ESCAPE.sub(lambda m: {"n": "\n", "t": "\t"}.get(m.group(1), m.group(1)), text) if "\\" in text else text


def parse_text(text: str) -> dict:
    """Nested dicts with lower case keys: Valve writes "LastPlayed" and "lastplayed" for the same thing.

    Kept by level. Reading the pairs as one flat list mixes up the "name" of a game
    with the "name" of something inside it.
    """
    root: dict = {}
    stack = [root]
    key = None
    for m in _TOKEN.finditer(text):
        quoted, brace, bare = m.groups()
        if brace == "{":
            child: dict = {}
            if key is not None:
                known = stack[-1].get(key)
                if isinstance(known, dict):
                    child = known
                stack[-1][key] = child
            stack.append(child)
            key = None
        elif brace == "}":
            if len(stack) > 1:
                stack.pop()
            key = None
        elif quoted is None and bare is None:
            continue  # a comment
        else:
            word = _unescape(quoted) if quoted is not None else bare
            if key is None:
                key = word.lower()
            else:
                stack[-1][key] = word
                key = None
    return root


_FIXED = {2: 4, 3: 4, 4: 4, 6: 4, 7: 8, 10: 8}  # int32, float32, pointer, colour, uint64, int64


class _Found(Exception):
    """The branch that was wanted is read, and the rest of the file is not worth the time."""


def parse_binary(data: bytes, at: int = 0, names: list[str] | None = None, until: str = "") -> tuple[dict, int]:
    """Nested dicts with lower case keys, and where they end. Raises ValueError when it is cut short.

    With `names`, the keys are numbers in that list. `until` stops once the map of that name
    is read, wherever it is: what is after it is not looked at.
    """
    root: dict = {}
    try:
        return root, _branch(data, at, names, until, root)
    except _Found:
        return root, len(data)


def _branch(data: bytes, at: int, names: list[str] | None, until: str, out: dict) -> int:
    while at < len(data):
        kind = data[at]
        at += 1
        if kind in (8, 11):
            return at
        if names is None:
            end = data.index(b"\0", at)
            key = data[at:end].decode("utf-8", "replace").lower()
            at = end + 1
        else:
            key = names[int.from_bytes(data[at:at + 4], "little")]
            at += 4
        if kind == 0:
            child: dict = {}
            out[key] = child
            at = _branch(data, at, names, until, child)
            if until and key == until:
                raise _Found
        elif kind == 1:
            end = data.index(b"\0", at)
            out[key] = data[at:end].decode("utf-8", "replace")
            at = end + 1
        elif kind in _FIXED:
            out[key] = int.from_bytes(data[at:at + _FIXED[kind]], "little")
            at += _FIXED[kind]
        else:
            raise ValueError(f"unknown kind {kind}")
    return at


def number(value) -> int:
    try:
        return int(value or 0)
    except (TypeError, ValueError):
        return 0
