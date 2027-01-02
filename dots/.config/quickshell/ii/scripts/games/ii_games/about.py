"""All that the shops say of one game, for its own page: what it is, pictures, trailers, reviews and news.

Steam's shop and its public API, which need no key and no account; for the consoles of
Nintendo, its shop; and for the rest, what their launcher wrote on the disk. It is asked one
game at a time, when somebody opens its page, and kept for a few days.
"""

import hashlib
import html
import os
import re
import shutil
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from . import art, library, paths, steam, vdf

KEEP = 3 * 86400  # seconds until it is asked again
GAMES = 40  # that are kept, the last ones that were opened
PICTURES = 12
FORM = 1  # of what is kept
# Steam's names for the languages of the hub.
LANGUAGES = {"pt_br": "brazilian", "pt": "portuguese", "es": "spanish", "fr": "french", "de": "german", "it": "italian", "ru": "russian", "ja": "japanese",
             "ko": "koreana", "zh_tw": "tchinese", "zh": "schinese", "pl": "polish", "tr": "turkish", "uk": "ukrainian", "nl": "dutch"}


def language_of(locale: str) -> str:
    name = locale.split(".")[0].lower()
    return LANGUAGES.get(name) or LANGUAGES.get(name.split("_")[0], "english")


def plain(text) -> str:
    """The words of a page, with its paragraphs and lists, and no address or picture of it."""
    text = re.sub(r"(?is)<(script|style)\b.*?</\1>", "", str(text or ""))
    text = re.sub(r"\s+", " ", text)
    text = re.sub(r"(?i)<li[^>]*>", "\n• ", text)
    text = re.sub(r"(?i)</?(h[1-6]|p|ul|ol|div|table|tr)\b[^>]*>", "\n\n", text)
    text = re.sub(r"(?i)<br\s*/?>", "\n", text)
    text = html.unescape(re.sub(r"<[^>]+>", "", text))
    text = re.sub(r"[ \t\u00a0]+", " ", text)
    text = re.sub(r" ?\n ?", "\n", text)
    return re.sub(r"\n(?=\n+•)", "", re.sub(r"\n{3,}", "\n\n", text)).strip()


def _bbcode(text) -> str:
    """News are written in another way, with [b] and {STEAM_CLAN_IMAGE}."""
    text = re.sub(r"(?is)\[(img|previewyoutube|video)\b.*?\[/\1\]", "", str(text or ""))
    text = re.sub(r"(?i)\[/?(?:\*|[a-z][a-z0-9]*)(?:=[^\]]*)?\]", " ", text)
    return plain(re.sub(r"\{STEAM_CLAN_IMAGE\}\S*|https?://\S+", "", text))


def folder() -> Path:
    return paths.cache_dir() / "about"


def _place(gid: str) -> Path:
    return folder() / hashlib.sha1(gid.encode()).hexdigest()[:16]


def _names(values) -> list[str]:
    out = [(v.get("description") or v.get("name") or "") if isinstance(v, dict) else str(v) for v in values or ()] if isinstance(values, list) else []
    return [v for v in out if v]


def _data(number: str, language: str, **more: str) -> dict:
    found = (art.ask("https://store.steampowered.com/api/appdetails", appids=number, l=language, **more).get(number) or {}).get("data")
    return found if isinstance(found, dict) else {}


def _from_steam(number: str, language: str) -> dict:
    data = _data(number, language)
    if not data.get("name"):
        return {}
    machine = data.get("linux_requirements") or data.get("pc_requirements")
    return {
        "from": "steam", "number": number, "name": str(data["name"]), "short": plain(data.get("short_description")),
        "text": plain(data.get("about_the_game") or data.get("detailed_description")),
        "developers": _names(data.get("developers")), "publishers": _names(data.get("publishers")),
        "date": str((data.get("release_date") or {}).get("date") or ""), "genres": _names(data.get("genres")), "features": _names(data.get("categories")),
        # After the list it explains what the asterisk means.
        "languages": re.sub(r"\n.*", "", plain(data.get("supported_languages"))),
        "needs": plain(machine.get("minimum")) if isinstance(machine, dict) else "", "site": str(data.get("website") or ""),
        "critics": int((data.get("metacritic") or {}).get("score") or 0), "achievements": int((data.get("achievements") or {}).get("total") or 0),
        "pictures": [{"small": str(s.get("path_thumbnail") or ""), "large": str(s.get("path_full") or ""), "file": ""} for s in (data.get("screenshots") or [])[:PICTURES] if isinstance(s, dict)],
        "trailers": [{"name": str(m.get("name") or ""), "url": str(m.get("hls_h264") or m.get("dash_h264") or ((m.get("mp4") or {}).get("max") or "")), "small": str(m.get("thumbnail") or ""), "file": ""}
                     for m in (data.get("movies") or [])[:4] if isinstance(m, dict)],
    }


def _reviews(number: str, language: str) -> dict:
    asked = {"appid": int(number), "languages": [language], "purchase_type": 1, "num_per_page": 4, "display_language": language}
    answer = art.ask("https://api.steampowered.com/IUserReviewsService/GetAppReviews/v1/", input_json=asked).get("response") or {}
    about, out = answer.get("query_summary") or {}, []
    for one in answer.get("reviews") or ():
        text = _bbcode(one.get("review") if isinstance(one, dict) else "")
        if text:
            hours = int(((one.get("author") or {}).get("playtime_forever") or 0)) // 60
            out.append({"text": text[:600], "up": bool(one.get("voted_up")), "hours": hours})
    total = int(about.get("total_reviews") or 0)
    return {"rating": {"text": str(about.get("review_score_desc") or ""), "total": total, "good": round(100 * int(about.get("total_positive") or 0) / total)} if total else None, "reviews": out}


def _news(number: str) -> dict:
    items = (art.ask("https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/", appid=number, count=4, maxlength=500).get("appnews") or {}).get("newsitems") or []
    return {"news": [{"title": plain(n.get("title")), "text": _bbcode(n.get("contents")), "date": int(n.get("date") or 0) * 1000} for n in items if isinstance(n, dict) and n.get("title")]}


def players(number: str) -> int:
    try:
        return int((art.ask("https://api.steampowered.com/ISteamUserStats/GetNumberOfCurrentPlayers/v1/", appid=number).get("response") or {}).get("player_count") or 0)
    except (art.Unreachable, ValueError, TypeError):
        return 0


def unlocked(number: str) -> dict:
    """How many of its achievements the person has, as the client last wrote it."""
    for one in steam.installs():
        for user in steam.users(one.root):
            cache = paths.read_json(user / "config/librarycache/achievement_progress.json", {})
            for entry in (cache.get("mapCache") if isinstance(cache, dict) else None) or ():
                if isinstance(entry, list) and len(entry) == 2 and str(entry[0]) == number and isinstance(entry[1], dict):
                    have, total = vdf.number(entry[1].get("unlocked")), vdf.number(entry[1].get("total"))
                    if total > 0:
                        return {"have": have, "total": total}
    return {}


def _from_nintendo(title: str, language: str) -> dict:
    # The shop of Europe, in the languages it speaks.
    mine = language if language in ("de", "es", "fr", "it", "nl", "pt") else "en"
    found = art.nintendo(title, "*", mine) or (art.nintendo(title, "*") if mine != "en" else None)
    if not found:
        return {}
    most = int(found.get("players_to") or 0)
    return {
        "from": "nintendo", "name": str(found["title"]), "short": plain(found.get("excerpt")), "text": plain(found.get("product_catalog_description_s")),
        "developers": _names([found.get("developer") or ""]), "publishers": _names([found.get("publisher") or ""]), "date": str(found.get("pretty_date_s") or ""),
        "genres": _names(found.get("pretty_game_categories_txt")), "features": [f"1-{most}"] if most > 1 else [],
        "languages": ", ".join(w.strip().capitalize() for w in ",".join(_names(found.get("language_availability"))).split(",") if w.strip()),
        "pictures": [{"small": str(found.get("image_url_h2x1_s") or ""), "large": art.large(found), "file": ""}] if found.get("image_url_h2x1_s") else [],
    }


def _from_launcher(game: dict) -> dict:
    text = str(game.get("description") or "")
    if not text and not game.get("developer"):
        return {}
    return {"from": "launcher", "name": game["title"], "short": text, "developers": _names([game.get("developer") or ""]), "date": str(game.get("year") or ""),
            "genres": [g.strip() for g in str(game.get("genre") or "").split(",") if g.strip()]}


def _asked(game: dict, locale: str) -> dict:
    """The first that knows this game. Raises Unreachable when nobody answers."""
    number, title = str(game.get("appid") or ""), game["title"]
    if not number.isdigit() and game["source"] == "emu" and game.get("system") in art.NINTENDO:
        found = _from_nintendo(title, locale[:2].lower())
        if found:
            return found
    if not number.isdigit() and game["source"] not in ("desktop", "emu"):
        number = art.steam_number(title)
    return (_from_steam(number, language_of(locale)) if number.isdigit() else {}) or _from_launcher(game)


def _forget_old() -> None:
    kept = sorted((p for p in folder().glob("*") if p.is_dir()), key=lambda p: -p.stat().st_mtime)
    for old in kept[GAMES:]:
        shutil.rmtree(old, ignore_errors=True)


def show(gid: str, locale: str, say) -> dict:
    """Says what is known as it comes: what was kept first, then the words, and then the pictures."""
    game = library.details(gid)
    if not game:
        return {"ok": False, "code": "notFound", "error": f"{gid} is not in the library"}
    language, place = language_of(locale), _place(game["id"])
    kept = paths.read_json(place / "about.json", {})
    kept = kept if isinstance(kept, dict) and kept.get("form") == FORM and kept.get("language") == language else {}
    if kept:
        os.utime(place)
        say({"about": kept})
    now = int(time.time())
    if now - kept.get("asked", 0) > KEEP:
        try:
            about = _asked(game, locale)
        except art.Unreachable:
            return {"ok": bool(kept), "code": "offline", "error": "The shops did not answer"}
        about.update(form=FORM, language=language, asked=now)
        say({"about": {**about, "more": about.get("from") == "steam"}})
        place.mkdir(parents=True, exist_ok=True)
        if about.get("from") == "steam":
            about.update(_rest(about["number"], language))
        with ThreadPoolExecutor(max_workers=6) as pool:
            media = about.get("trailers", []) + about.get("pictures", [])
            for one, file in zip(media, pool.map(lambda m: _picture(m["small"], place), media)):
                one["file"] = file
        paths.write_json(place / "about.json", about)
        _forget_old()
        kept = about
        say({"about": kept})
    if kept.get("from") == "steam":
        say({"players": players(kept["number"]), "unlocked": unlocked(kept["number"])})
    return {"ok": True}


def _rest(number: str, language: str) -> dict:
    out = {}
    for part in (lambda: _reviews(number, language), lambda: _news(number)):
        try:
            out.update(part())
        except (art.Unreachable, ValueError, TypeError, AttributeError):
            continue  # a page without its news is still the page
    return out


def _picture(url: str, place: Path) -> str:
    try:
        return art.save(url, "p", place)
    except (art.Unreachable, OSError):
        return ""


def picture(gid: str, index: int) -> dict:
    """One of its pictures, in the size of the screen."""
    game = library.find(gid)
    place = _place(game["id"] if game else gid)
    about = paths.read_json(place / "about.json", {})
    try:
        file = _picture(about["pictures"][index]["large"], place)
    except (KeyError, IndexError, TypeError):
        file = ""
    return {"ok": bool(file), "file": file, "index": index}
