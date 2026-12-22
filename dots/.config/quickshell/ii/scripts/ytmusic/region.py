"""Language and country asked of the service, and the shell's translations (see env.sh)."""

import json
import os
import re
from pathlib import Path

LANG = os.environ.get("II_MUSIC_LANG", "en_US").split(".")[0].replace("-", "_")
COUNTRY = os.environ.get("II_MUSIC_COUNTRY", "")
if not re.fullmatch("[A-Z]{2}", COUNTRY):
    COUNTRY = "US"


def language(supported):
    """The closest language of a client that knows only some of them."""
    if LANG in supported:
        return LANG
    short = LANG.split("_")[0]
    if short == "zh":
        return "zh_CN"
    return short if short in supported else "en"


def country(supported):
    return COUNTRY if COUNTRY in supported else "US"


_texts = None


def tr(text):
    global _texts
    if _texts is None:
        folder = Path(__file__).resolve().parents[2] / "translations"
        try:
            _texts = json.loads((folder / f"{LANG}.json").read_text(encoding="utf-8"))
        except (OSError, ValueError):
            _texts = {}
    value = _texts.get(text)
    return value.removesuffix("/*keep*/") if isinstance(value, str) and value else text
