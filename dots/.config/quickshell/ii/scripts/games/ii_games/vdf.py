"""Valve's two formats: the text one (libraryfolders, appmanifest, localconfig) and the binary one (shortcuts)."""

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


def parse_binary(data: bytes, at: int = 0) -> tuple[dict, int]:
    """Maps of 0 map, 1 string, 2 int32, 7 uint64, 8 end. Raises ValueError when it is cut short."""
    out: dict = {}
    while at < len(data):
        kind = data[at]
        at += 1
        if kind == 8:
            return out, at
        end = data.index(b"\0", at)
        key = data[at:end].decode("utf-8", "replace").lower()
        at = end + 1
        if kind == 0:
            out[key], at = parse_binary(data, at)
        elif kind == 1:
            end = data.index(b"\0", at)
            out[key] = data[at:end].decode("utf-8", "replace")
            at = end + 1
        elif kind in (2, 7):
            size = 4 if kind == 2 else 8
            out[key] = int.from_bytes(data[at:at + size], "little")
            at += size
        else:
            raise ValueError(f"unknown kind {kind}")
    return out, at


def number(value) -> int:
    try:
        return int(value or 0)
    except (TypeError, ValueError):
        return 0
