#!/usr/bin/env python3
"""
Real File Automation Rules engine for Expressive File Manager (Phase 13E).
Shared between File Manager RulesView and the shell's Modes & Routines engine:
  - `python3 rules_engine.py preview` (reads JSON { rule, fileTags } from stdin)
  - `python3 rules_engine.py run <rule_id>` (executes real actions & updates filemanager.json)
Supports custom folders, subfolder recursion, specific extensions, glob patterns,
exact dates (YYYY-MM-DD), schedule metadata, and rich actions (move, copy, rename,
tag, untag, compress, extract, convert, shell, notify, trash). Zero mock data.
"""

import datetime
import fnmatch
import json
import os
import shlex
import shutil
import subprocess
import sys
import tarfile
import time
import zipfile
from pathlib import Path

STATE_PATH = Path.home() / ".local" / "state" / "quickshell" / "user" / "apps" / "filemanager.json"

SKIP_DIRS = {
    ".git", "node_modules", "__pycache__", ".cache", ".venv", "venv",
    ".Trash-1000", "Trash",
}

TYPE_MAP = {
    "PDF": {"pdf"},
    "Image": {"image", "vector"},
    "Video": {"video"},
    "Audio": {"audio"},
    "Document": {"pdf", "doc", "sheet", "slides", "text", "markdown"},
    "Archive": {"archive"},
    "Code": {"code"},
    "Application": {"app"},
    "Disk image": {"iso"},
    "Game ROM": {"rom"},
}

EXT_KIND = {
    # image (comprehensive)
    "png": "image", "jpg": "image", "jpeg": "image", "jfif": "image", "webp": "image",
    "gif": "image", "bmp": "image", "avif": "image", "heic": "image", "heif": "image",
    "jxl": "image", "tiff": "image", "tif": "image", "ico": "image", "icns": "image",
    "raw": "image", "cr2": "image", "nef": "image", "arw": "image", "dng": "image",
    "psd": "image", "xcf": "image", "tga": "image", "dds": "image",
    "svg": "vector", "eps": "vector", "ai": "vector",
    # video
    "mp4": "video", "mkv": "video", "webm": "video", "mov": "video", "avi": "video",
    "m4v": "video", "flv": "video", "wmv": "video", "ts": "video", "ogv": "video",
    # audio
    "mp3": "audio", "flac": "audio", "ogg": "audio", "opus": "audio", "wav": "audio",
    "m4a": "audio", "aac": "audio", "wma": "audio", "aiff": "audio",
    # docs
    "pdf": "pdf",
    "doc": "doc", "docx": "doc", "odt": "doc", "rtf": "doc", "epub": "doc",
    "xls": "sheet", "xlsx": "sheet", "ods": "sheet", "csv": "sheet", "tsv": "sheet",
    "ppt": "slides", "pptx": "slides", "odp": "slides",
    "md": "markdown", "mdx": "markdown",
    "txt": "text", "log": "text",
    # archive
    "zip": "archive", "tar": "archive", "gz": "archive", "xz": "archive", "zst": "archive",
    "bz2": "archive", "7z": "archive", "rar": "archive", "tgz": "archive",
    # code
    "py": "code", "js": "code", "ts": "code", "tsx": "code", "jsx": "code", "qml": "code",
    "cpp": "code", "cc": "code", "c": "code", "h": "code", "hpp": "code", "rs": "code",
    "go": "code", "lua": "code", "sh": "code", "bash": "code", "zsh": "code", "json": "code",
    "yaml": "code", "yml": "code", "toml": "code", "html": "code", "css": "code", "scss": "code",
    # app / iso / rom
    "appimage": "app", "deb": "app", "rpm": "app", "flatpak": "app", "exe": "app", "apk": "app", "msi": "app",
    "iso": "iso", "img": "iso", "dmg": "iso",
    "nsp": "rom", "xci": "rom", "nsz": "rom", "rvz": "rom", "gcm": "rom", "wbfs": "rom",
    "chd": "rom", "cso": "rom", "gba": "rom", "gb": "rom", "gbc": "rom", "sfc": "rom",
    "smc": "rom", "z64": "rom", "n64": "rom", "nds": "rom", "3ds": "rom", "cia": "rom",
}


def kind_of(name: str) -> str:
    low = name.lower()
    if "." not in low:
        return "text"
    return EXT_KIND.get(low.rsplit(".", 1)[-1], "text")


def ext_of(name: str) -> str:
    low = name.lower()
    return low.rsplit(".", 1)[-1] if "." in low else ""


def match_cond(item: dict, cond: dict, now_ms: float, file_tags: dict) -> bool:
    field = str(cond.get("field", "")).lower()
    op = str(cond.get("op", "")).lower()
    val = str(cond.get("value", "")).strip()
    vlow = val.lower()

    if field == "name":
        if not vlow:
            return True
        n = item["name"].lower()
        if op == "starts with":
            return n.startswith(vlow)
        if op == "ends with":
            return n.endswith(vlow)
        if op == "does not contain":
            return vlow not in n
        if op == "matches glob":
            return fnmatch.fnmatch(n, vlow)
        return vlow in n

    if field == "ext":
        if not vlow:
            return True
        wanted = {p.strip().lstrip(".") for p in vlow.replace(";", ",").split(",") if p.strip()}
        if not wanted:
            return True
        hit = item.get("ext", "") in wanted
        return (not hit) if op == "is not" else hit

    if field == "type":
        kinds = TYPE_MAP.get(val, set())
        hit = item["kind"] in kinds
        return (not hit) if op == "is not" else hit

    if field == "size":
        try:
            limit_mb = float(val or 0)
        except ValueError:
            limit_mb = 0.0
        mb = item["size"] / (1024.0 * 1024.0)
        return (mb < limit_mb) if op == "smaller than" else (mb >= limit_mb)

    if field == "age":
        try:
            limit_days = float(val or 0)
        except ValueError:
            limit_days = 0.0
        days = max(0.0, (now_ms - item["mtimeMs"]) / 86400000.0)
        return (days > limit_days) if op == "older than" else (days <= limit_days)

    if field == "date":
        if not val:
            return True
        try:
            target_dt = datetime.datetime.strptime(val[:10], "%Y-%m-%d")
            target_ms = target_dt.timestamp() * 1000.0
        except ValueError:
            return True
        if op == "before":
            return item["mtimeMs"] < target_ms
        if op == "after":
            return item["mtimeMs"] >= target_ms
        # "on" (same calendar day)
        return target_ms <= item["mtimeMs"] < (target_ms + 86400000.0)

    if field == "tag":
        if not vlow:
            return True
        hit = any(str(t).lower() == vlow for t in file_tags.get(item["path"], []))
        return (not hit) if op == "does not have" else hit

    return True


def _expand_dir(p: str) -> str:
    s = str(p or "").strip()
    if s.startswith("file://"):
        s = s[7:]
    return os.path.abspath(os.path.expanduser(s)) if s else ""


def find_matches(rule: dict, file_tags: dict) -> list[dict]:
    folder = _expand_dir(rule.get("folder", ""))
    if not folder or not os.path.isdir(folder):
        return []
    conds = rule.get("conds") or []
    recursive = bool(rule.get("recursive", False))
    now_ms = time.time() * 1000.0
    out: list[dict] = []

    def scan_dir(cur_dir: str, depth: int) -> None:
        if len(out) >= 5000:
            return
        try:
            with os.scandir(cur_dir) as it:
                for entry in it:
                    name = entry.name
                    if name.startswith("."):
                        continue
                    try:
                        if entry.is_dir(follow_symlinks=False):
                            if recursive and depth < 6 and name not in SKIP_DIRS:
                                scan_dir(entry.path, depth + 1)
                            continue
                        if not entry.is_file(follow_symlinks=False):
                            continue
                        st = entry.stat(follow_symlinks=False)
                    except OSError:
                        continue
                    rec = {
                        "path": entry.path,
                        "name": name,
                        "ext": ext_of(name),
                        "size": int(st.st_size),
                        "mtimeMs": int(st.st_mtime * 1000),
                        "kind": kind_of(name),
                    }
                    if all(match_cond(rec, c, now_ms, file_tags) for c in conds):
                        out.append(rec)
                        if len(out) >= 5000:
                            return
        except OSError:
            return

    scan_dir(folder, 0)
    out.sort(key=lambda x: x["mtimeMs"], reverse=True)
    return out


def unique_dest(dest_dir: str, name: str) -> str:
    cand = os.path.join(dest_dir, name)
    if not os.path.exists(cand):
        return cand
    stem, ext = os.path.splitext(name)
    i = 2
    while True:
        cand = os.path.join(dest_dir, f"{stem} ({i}){ext}")
        if not os.path.exists(cand):
            return cand
        i += 1


def execute_rule(rule: dict, state: dict) -> dict:
    file_tags = state.get("fileTags") or {}
    matches = find_matches(rule, file_tags)
    actions = rule.get("actions") or []
    handled: list[dict] = []
    now = datetime.datetime.now()
    now_ms = int(now.timestamp() * 1000)
    today_str = now.strftime("%Y-%m-%d")
    time_str = now.strftime("%H-%M")

    for idx, m in enumerate(matches):
        cur_path = m["path"]
        cur_name = m["name"]
        notes: list[str] = []
        if not os.path.exists(cur_path):
            continue
        for act in actions:
            kind = str(act.get("kind", "")).strip()
            arg = str(act.get("arg") or act.get("to") or act.get("tag") or act.get("message") or "").strip()
            try:
                if kind == "rename" and arg:
                    stem, ext = os.path.splitext(cur_name)
                    new_name = (
                        arg.replace("{date}", today_str)
                        .replace("{year}", now.strftime("%Y"))
                        .replace("{month}", now.strftime("%m"))
                        .replace("{day}", now.strftime("%d"))
                        .replace("{time}", time_str)
                        .replace("{name}", stem)
                        .replace("{ext}", ext.lstrip("."))
                        .replace("{index}", str(idx + 1))
                    )
                    if ext and not new_name.lower().endswith(ext.lower()):
                        new_name += ext
                    dest = unique_dest(os.path.dirname(cur_path), new_name)
                    os.rename(cur_path, dest)
                    cur_path = dest
                    cur_name = os.path.basename(dest)
                    notes.append(f"Renamed to {cur_name}")

                elif kind == "move" and arg:
                    dest_dir = _expand_dir(arg)
                    os.makedirs(dest_dir, exist_ok=True)
                    if os.path.abspath(os.path.dirname(cur_path)) != os.path.abspath(dest_dir):
                        dest = unique_dest(dest_dir, cur_name)
                        shutil.move(cur_path, dest)
                        cur_path = dest
                        notes.append(f"Moved to {os.path.basename(dest_dir) or dest_dir}")

                elif kind == "copy" and arg:
                    dest_dir = _expand_dir(arg)
                    os.makedirs(dest_dir, exist_ok=True)
                    dest = unique_dest(dest_dir, cur_name)
                    shutil.copy2(cur_path, dest)
                    notes.append(f"Copied to {os.path.basename(dest_dir) or dest_dir}")

                elif kind == "tag" and arg:
                    cur_tags = list(file_tags.get(cur_path, []))
                    if arg not in cur_tags:
                        cur_tags.append(arg)
                        file_tags[cur_path] = cur_tags
                    notes.append(f"Tagged {arg}")

                elif kind == "untag" and arg:
                    cur_tags = [t for t in file_tags.get(cur_path, []) if str(t).lower() != arg.lower()]
                    if cur_tags:
                        file_tags[cur_path] = cur_tags
                    else:
                        file_tags.pop(cur_path, None)
                    notes.append(f"Untagged {arg}")

                elif kind == "compress":
                    zip_path = unique_dest(os.path.dirname(cur_path), f"{os.path.splitext(cur_name)[0]}.zip")
                    with zipfile.ZipFile(zip_path, "w", zipfile.ZIP_DEFLATED) as zf:
                        zf.write(cur_path, cur_name)
                    notes.append("Compressed to .zip")

                elif kind == "extract":
                    out_dir = unique_dest(os.path.dirname(cur_path), os.path.splitext(cur_name)[0])
                    if zipfile.is_zipfile(cur_path):
                        os.makedirs(out_dir, exist_ok=True)
                        with zipfile.ZipFile(cur_path, "r") as zf:
                            zf.extractall(out_dir)
                        notes.append(f"Extracted to {os.path.basename(out_dir)}")
                    elif tarfile.is_tarfile(cur_path):
                        os.makedirs(out_dir, exist_ok=True)
                        with tarfile.open(cur_path, "r:*") as tf:
                            tf.extractall(out_dir)
                        notes.append(f"Extracted to {os.path.basename(out_dir)}")

                elif kind == "convert" and arg:
                    fmt = arg.lstrip(".").lower()
                    out_file = unique_dest(os.path.dirname(cur_path), f"{os.path.splitext(cur_name)[0]}.{fmt}")
                    if fmt in {"png", "jpg", "jpeg", "webp", "avif", "gif"} and shutil.which("magick"):
                        subprocess.run(["magick", cur_path, out_file], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                        notes.append(f"Converted to .{fmt}")
                    elif shutil.which("ffmpeg"):
                        subprocess.run(["ffmpeg", "-y", "-i", cur_path, out_file], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                        notes.append(f"Converted to .{fmt}")
                    else:
                        notes.append("Missing magick/ffmpeg")

                elif kind == "shell" and arg:
                    cmd_str = (
                        arg.replace("{path}", shlex.quote(cur_path))
                        .replace("{name}", shlex.quote(cur_name))
                        .replace("{dir}", shlex.quote(os.path.dirname(cur_path)))
                    )
                    subprocess.run(["bash", "-lc", cmd_str], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30)
                    notes.append("Ran command")

                elif kind == "trash":
                    subprocess.run(["gio", "trash", cur_path], check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
                    notes.append("Moved to trash")

                elif kind == "notify":
                    msg = arg or f"{cur_name}: {', '.join(notes) or 'Matched'}"
                    subprocess.run(
                        ["notify-send", "-a", "Files · Rules", str(rule.get("name", "Rule")), msg],
                        check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                    )
                    notes.append("Notified")
            except Exception as exc:
                notes.append(f"Error ({kind}): {exc}")

        handled.append({"when": now_ms, "file": cur_name, "note": " · ".join(notes) or "Matched"})

    state["fileTags"] = file_tags
    if handled:
        rule["runsToday"] = int(rule.get("runsToday", 0)) + len(handled)
        rule["total"] = int(rule.get("total", 0)) + len(handled)
        rule["last"] = now_ms
        hist = list(rule.get("history") or [])
        rule["history"] = (handled + hist)[:50]
    return {"ok": True, "matched": len(matches), "handled": len(handled), "history": handled[:30], "rule": rule}


def main() -> int:
    cmd = sys.argv[1] if len(sys.argv) > 1 else "preview"
    if cmd == "preview":
        payload = json.loads(sys.stdin.read() or "{}")
        rule = payload.get("rule") or payload
        file_tags = payload.get("fileTags") or {}
        matches = find_matches(rule, file_tags)
        print(json.dumps({"ok": True, "count": len(matches), "matches": matches[:30]}))
        return 0

    if cmd == "run" and len(sys.argv) > 2:
        rule_id = sys.argv[2]
        if not STATE_PATH.is_file():
            print(json.dumps({"ok": False, "error": "filemanager.json not found"}))
            return 0
        state = json.loads(STATE_PATH.read_text(encoding="utf-8"))
        rules = state.get("rules") or []
        target = next((r for r in rules if r.get("id") == rule_id), None)
        if not target:
            print(json.dumps({"ok": False, "error": f"Rule {rule_id} not found"}))
            return 0
        res = execute_rule(target, state)
        tmp = STATE_PATH.with_suffix(".tmp")
        tmp.write_text(json.dumps(state, indent=2), encoding="utf-8")
        os.replace(tmp, STATE_PATH)
        print(json.dumps(res))
        return 0

    print(json.dumps({"ok": False, "error": "Unknown command"}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
