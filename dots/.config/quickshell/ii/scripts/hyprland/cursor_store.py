#!/usr/bin/env python3
"""cursor_store.py -- community cursor pack store over plain git and GitHub.

Mirrors preset_store.py: zero server and zero central index. Community cursors
live in GitHub collection repositories (default: `ii-cursors`) tagged with the
`ii-p3drovfx-cursor` topic, with each cursor under `cursors/<cursor-id>/` and a
root `index.json`. Legacy single-cursor repos (`owner/repo`) remain supported.

Commands emit one JSON object on stdout, failures included:
  auth-status
  discover [--query TEXT] [--limit N] [--force]
  install <owner/repo[:cursor-id]> [--name NAME] [--out-dir DIR]
  check-updates
  update <theme_name> [--out-dir DIR]
  publish --pack <zip-or-dir> [--repo NAME] [--cursor-id ID] [--description TEXT] [--version V] [--private] [--overwrite]
  push-update <theme_name> --pack <zip-or-dir> [--bump patch|minor|major] [--version V] [--notes TEXT]
  installed
  unlink <theme_name>
"""

from __future__ import annotations

import argparse
import datetime
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import time
from urllib.parse import quote, urlencode
import urllib.error
import urllib.request
import zipfile

SCRIPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(SCRIPT_DIR))

import cursor_studio as cs  # noqa: E402

try:
    from PIL import Image, ImageDraw
    HAVE_PILLOW = True
except ImportError:
    Image = None  # type: ignore[assignment]
    ImageDraw = None  # type: ignore[assignment]
    HAVE_PILLOW = False

TOPIC = "ii-p3drovfx-cursor"
MANIFEST_NAME = "cursor-pack.json"
COLLECTION_INDEX_NAME = "index.json"
COLLECTION_FORMAT = "ii-cursor-collection"
README_MARKER = "<!-- ii-cursor-collection -->"
CURSORS_SUBDIR = "cursors"
DEFAULT_REPO_NAME = "ii-cursors"
PREVIEW_NAME = "preview.png"
SLUG_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._\-]{0,38}/[A-Za-z0-9][A-Za-z0-9._\-]{0,99}$")
REPO_NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._\-]{0,99}$")
CURSOR_ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._\-]{0,63}$")
SEMVER_RE = re.compile(r"^v?(\d+)\.(\d+)\.(\d+)$")
CACHE_TTL_SECONDS = 300
MAX_QUERY_LEN = 120


class StoreError(RuntimeError):
    """Structured error whose payload fields are merged into the CLI JSON output."""

    def __init__(self, message: str, **payload: object) -> None:
        super().__init__(message)
        self.payload = dict(payload)


def state_dir() -> Path:
    base = Path(os.environ.get("XDG_STATE_HOME") or (Path.home() / ".local" / "state"))
    out = base / "quickshell" / "cursor-store"
    out.mkdir(parents=True, exist_ok=True)
    return out


def cache_dir() -> Path:
    base = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache"))
    out = base / "quickshell" / "cursor-store"
    out.mkdir(parents=True, exist_ok=True)
    return out


def index_path() -> Path:
    return state_dir() / "index.json"


def _atomic_write_json(path: Path, data: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.parent / f".{path.name}-{os.getpid()}.tmp"
    tmp.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    tmp.replace(path)


def load_index() -> dict:
    p = index_path()
    if not p.is_file():
        return {"version": 1, "themes": {}}
    try:
        data = json.loads(p.read_text(encoding="utf-8"))
        if isinstance(data, dict) and isinstance(data.get("themes"), dict):
            return data
    except (OSError, json.JSONDecodeError):
        pass
    return {"version": 1, "themes": {}}


def save_index(data: dict) -> None:
    _atomic_write_json(index_path(), data)


def validate_cursor_id(raw: str) -> str:
    cid = str(raw or "").strip()
    if not CURSOR_ID_RE.match(cid) or ".." in cid or "/" in cid or "\\" in cid:
        raise ValueError(f"Invalid cursor ID: {raw!r}")
    return cid


def slugify_cursor_id(raw: str) -> str:
    cleaned = re.sub(r"[^a-z0-9._\-]+", "-", str(raw or "").strip().lower()).strip("-._")
    return (cleaned or "cursor")[:64]


def split_slug(raw: str) -> tuple[str, str]:
    """Parse 'owner/repo' or 'owner/repo:cursor-id' into (repo_slug, cursor_id)."""
    text = str(raw or "").strip()
    if ":" in text:
        repo_part, cid_part = text.split(":", 1)
        return validate_slug(repo_part), validate_cursor_id(cid_part)
    return validate_slug(text), ""


def validate_slug(raw: str) -> str:
    slug = str(raw or "").strip()
    if not SLUG_RE.match(slug) or ".." in slug:
        raise ValueError(f"Invalid GitHub repository slug: {raw!r}")
    return slug


def validate_repo_name(raw: str) -> str:
    name = str(raw or "").strip()
    if not REPO_NAME_RE.match(name) or ".." in name:
        raise ValueError(f"Invalid repository name: {raw!r}")
    return name


def parse_version(raw: str) -> tuple[int, int, int] | None:
    m = SEMVER_RE.match(str(raw or "").strip())
    if not m:
        return None
    return (int(m.group(1)), int(m.group(2)), int(m.group(3)))


def bump_version(raw: str, bump: str = "patch") -> str:
    parsed = parse_version(raw)
    if parsed is None:
        return "1.0.0"
    major, minor, patch = parsed
    if bump == "major":
        return f"{major + 1}.0.0"
    if bump == "minor":
        return f"{major}.{minor + 1}.0"
    return f"{major}.{minor}.{patch + 1}"


def is_newer_version(remote_ver: str, local_ver: str, remote_pushed: str = "", local_pushed: str = "") -> bool:
    rv = parse_version(remote_ver)
    lv = parse_version(local_ver)
    if rv is not None and lv is not None and rv != lv:
        return rv > lv
    if remote_pushed and local_pushed:
        return remote_pushed > local_pushed
    return bool(remote_ver and local_ver and remote_ver != local_ver)


def _now_iso() -> str:
    return datetime.datetime.now(datetime.timezone.utc).replace(microsecond=0).isoformat().replace("+00:00", "Z")


# ---------------------------------------------------------------------------
# GitHub access (uses `gh api` when authenticated, otherwise public HTTPS)
# ---------------------------------------------------------------------------

def _gh_available() -> bool:
    return shutil.which("gh") is not None


def _run_gh(args: list[str], cwd: Path | None = None, timeout: int = 30) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["gh", *args],
        cwd=str(cwd) if cwd else None,
        capture_output=True,
        text=True,
        timeout=timeout,
    )


def get_auth_status() -> dict:
    if not _gh_available():
        return {"ok": True, "hasGh": False, "authenticated": False, "login": ""}
    res = _run_gh(["api", "user", "--jq", ".login"], timeout=10)
    if res.returncode == 0 and res.stdout.strip():
        return {"ok": True, "hasGh": True, "authenticated": True, "login": res.stdout.strip()}
    return {"ok": True, "hasGh": True, "authenticated": False, "login": ""}


def _github_get_json(endpoint: str) -> dict:
    """Call GitHub REST API via gh when authenticated, else urllib."""
    if _gh_available():
        res = _run_gh(["api", endpoint], timeout=15)
        if res.returncode == 0 and res.stdout.strip():
            return json.loads(res.stdout)
    url = f"https://api.github.com/{endpoint.lstrip('/')}"
    cs._validate_public_url(url)
    req = urllib.request.Request(
        url,
        headers={
            "Accept": "application/vnd.github+json",
            "User-Agent": "ii-cursor-store/1.0",
        },
    )
    try:
        with urllib.request.urlopen(req, timeout=15) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except urllib.error.HTTPError as exc:
        if exc.code == 403:
            raise RuntimeError("GitHub rate limit reached. Sign in with GitHub or retry shortly.") from exc
        raise RuntimeError(f"GitHub API error ({exc.code}).") from exc


def _run_gh_bytes(args: list[str], timeout: int = 60) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["gh", *args],
        capture_output=True,
        timeout=timeout,
    )


def _fetch_raw_json(slug: str, branch: str, filename: str) -> dict | None:
    if _gh_available():
        endpoint = f"repos/{slug}/contents/{quote(filename, safe='/')}?ref={quote(branch, safe='')}"
        res = _run_gh(["api", endpoint, "-H", "Accept: application/vnd.github.raw+json"], timeout=15)
        if res.returncode == 0 and res.stdout.strip():
            try:
                data = json.loads(res.stdout)
                return data if isinstance(data, dict) else None
            except json.JSONDecodeError:
                return None
    url = f"https://raw.githubusercontent.com/{slug}/{quote(branch, safe='')}/{quote(filename, safe='/')}"
    try:
        cs._validate_public_url(url)
        req = urllib.request.Request(url, headers={"User-Agent": "ii-cursor-store/1.0"})
        with urllib.request.urlopen(req, timeout=10) as resp:
            data = json.loads(resp.read().decode("utf-8"))
            return data if isinstance(data, dict) else None
    except Exception:
        return None


def _cache_key(limit: int) -> Path:
    return cache_dir() / f"discover-topic-{int(limit)}.json"


def _matches_query(query: str, *fields: str) -> bool:
    terms = [t for t in query.strip().lower().split() if t]
    if not terms:
        return True
    haystack = " ".join(str(f or "").lower() for f in fields)
    return all(t in haystack for t in terms)


def _decorate_entry(repo: dict, installed_by_slug: dict[str, dict], query: str = "") -> dict | None:
    """Legacy single-cursor repo decorator (kept for backwards compatibility)."""
    slug = str(repo.get("full_name") or "")
    branch = str(repo.get("default_branch") or "main")
    pushed_at = str(repo.get("pushed_at") or "")
    manifest = repo.get("manifest") if isinstance(repo.get("manifest"), dict) else None
    if manifest is None and slug:
        manifest = _fetch_raw_json(slug, branch, MANIFEST_NAME)
    remote_ver = str((manifest or {}).get("version") or "")
    kind = str((manifest or {}).get("kind") or "")
    name = str(repo.get("name") or slug.split("/")[-1])
    title = str((manifest or {}).get("title") or name or slug)
    author = str((manifest or {}).get("author") or (repo.get("owner") or {}).get("login") or "")
    description = str((manifest or {}).get("comment") or repo.get("description") or "")
    if not _matches_query(query, slug, name, title, description, author):
        return None
    item_count = len((manifest or {}).get("items") or [])
    local = installed_by_slug.get(slug.lower())
    preview_url = (
        f"https://raw.githubusercontent.com/{slug}/{quote(branch, safe='')}/{PREVIEW_NAME}"
        if slug else ""
    )
    return {
        "slug": slug,
        "name": name,
        "title": title,
        "author": author,
        "description": description,
        "stars": int(repo.get("stargazers_count") or 0),
        "updatedAt": pushed_at,
        "branch": branch,
        "version": remote_ver or "1.0.0",
        "kind": kind or ("two" if item_count <= 2 and item_count > 0 else "pack"),
        "itemCount": item_count,
        "htmlUrl": str(repo.get("html_url") or f"https://github.com/{slug}"),
        "previewUrl": preview_url,
        "hasManifest": manifest is not None,
        "installed": local is not None,
        "installedTheme": str(local["theme"]) if local else "",
        "installedVersion": str(local.get("version") or "") if local else "",
        "updateAvailable": (
            is_newer_version(remote_ver, str(local.get("version") or ""), pushed_at, str(local.get("pushedAt") or ""))
            if local else False
        ),
    }


def _decorate_repo_entries(repo: dict, installed_by_slug: dict[str, dict], query: str = "") -> list[dict]:
    """Expand a multi-cursor index.json repository into one card per cursor (fallback: single repo)."""
    col_index = repo.get("collectionIndex") if isinstance(repo.get("collectionIndex"), dict) else None
    cursors_map = col_index.get("cursors") if isinstance(col_index, dict) else None
    if not isinstance(cursors_map, dict) or not cursors_map:
        legacy = _decorate_entry(repo, installed_by_slug, query)
        return [legacy] if legacy is not None else []

    repo_slug = str(repo.get("full_name") or "")
    branch = str(repo.get("default_branch") or "main")
    repo_pushed = str(repo.get("pushed_at") or "")
    owner_login = str((repo.get("owner") or {}).get("login") or "")
    stars = int(repo.get("stargazers_count") or 0)
    out = []
    for cid, meta in sorted(cursors_map.items()):
        if not isinstance(meta, dict):
            continue
        try:
            safe_cid = validate_cursor_id(cid)
        except ValueError:
            continue
        full_slug = f"{repo_slug}:{safe_cid}"
        name = str(meta.get("name") or safe_cid)
        title = str(meta.get("title") or name)
        description = str(meta.get("description") or meta.get("comment") or "")
        author = str(meta.get("author") or owner_login)
        if not _matches_query(query, full_slug, safe_cid, name, title, description, author):
            continue
        remote_ver = str(meta.get("version") or "1.0.0")
        entry_pushed = str(meta.get("pushedAt") or repo_pushed)
        rel_path = str(meta.get("path") or f"{CURSORS_SUBDIR}/{safe_cid}").strip("/")
        rel_preview = str(meta.get("preview") or f"{rel_path}/{PREVIEW_NAME}").strip("/")
        local = installed_by_slug.get(full_slug.lower())
        out.append({
            "slug": full_slug,
            "repoSlug": repo_slug,
            "cursorId": safe_cid,
            "name": name,
            "title": title,
            "author": author,
            "description": description,
            "stars": stars,
            "updatedAt": entry_pushed,
            "branch": branch,
            "version": remote_ver,
            "kind": str(meta.get("kind") or "pack"),
            "itemCount": int(meta.get("itemCount") or 0),
            "htmlUrl": f"https://github.com/{repo_slug}/tree/{quote(branch, safe='')}/{quote(rel_path, safe='/')}",
            "previewUrl": f"https://raw.githubusercontent.com/{repo_slug}/{quote(branch, safe='')}/{quote(rel_preview, safe='/')}",
            "hasManifest": bool(meta.get("hasManifest", False)),
            "installed": local is not None,
            "installedTheme": str(local["theme"]) if local else "",
            "installedVersion": str(local.get("version") or "") if local else "",
            "updateAvailable": (
                is_newer_version(remote_ver, str(local.get("version") or ""), entry_pushed, str(local.get("pushedAt") or ""))
                if local else False
            ),
        })
    return out


def _is_managed_readme(readme_path: Path, repo_name: str) -> bool:
    if not readme_path.exists():
        return True
    try:
        text = readme_path.read_text(encoding="utf-8", errors="replace")
    except OSError:
        return False
    if README_MARKER in text:
        return True
    return text.startswith(f"# {repo_name}\n\nCommunity cursor collection tagged `{TOPIC}`")


def _write_collection_readme(repo_dir: Path, repo_name: str, index_data: dict) -> bool:
    """Write README.md only when absent or previously generated by Cursor Store."""
    readme_path = repo_dir / "README.md"
    if not _is_managed_readme(readme_path, repo_name):
        return False
    cursors = index_data.get("cursors") or {}
    lines = [
        README_MARKER,
        f"# {repo_name}",
        "",
        f"Community cursor collection tagged `{TOPIC}` for **Settings -> Hyprland -> Cursor & icons -> Store**.",
        "",
        "## Cursors",
        "",
    ]
    for cid, meta in sorted(cursors.items()):
        if not isinstance(meta, dict):
            continue
        title = str(meta.get("title") or meta.get("name") or cid)
        ver = str(meta.get("version") or "1.0.0")
        desc = str(meta.get("description") or "").strip()
        rel_path = str(meta.get("path") or f"{CURSORS_SUBDIR}/{cid}").strip("/")
        lines.append(f"### [{title}]({rel_path}) (`v{ver}`)")
        if desc:
            lines.append(desc)
        if (repo_dir / rel_path / PREVIEW_NAME).is_file():
            lines.append(f"\n![{title}]({rel_path}/{PREVIEW_NAME})")
        lines.append("")
    readme_path.write_text("\n".join(lines), encoding="utf-8")
    return True


def _theme_exists_locally(theme_name: str, info: dict) -> bool:
    recorded = str(info.get("installDir") or "").strip()
    if recorded:
        p = Path(recorded).expanduser()
        return p.is_dir() and ((p / "cursors").is_dir() or (p / "hyprcursors").is_dir())
    for root in cs.user_icon_roots():
        cand = root / theme_name
        if cand.is_dir() and ((cand / "cursors").is_dir() or (cand / "hyprcursors").is_dir()):
            return True
    return False


def _prune_missing_themes(index: dict) -> bool:
    """Drop stale entries whose local theme directories were deleted outside the Store."""
    themes = index.get("themes")
    if not isinstance(themes, dict):
        return False
    removed = []
    for theme_name, info in list(themes.items()):
        if not isinstance(info, dict):
            removed.append(theme_name)
            continue
        exists = _theme_exists_locally(theme_name, info)
        if exists:
            continue
        # Keep published-from-zip entries (owned + no recorded installDir) without breaking Apply.
        if info.get("owned") and not info.get("installDir"):
            continue
        removed.append(theme_name)
    for k in removed:
        themes.pop(k, None)
    return bool(removed)


def _installed_by_slug(index: dict) -> dict[str, dict]:
    out: dict[str, dict] = {}
    for theme_name, info in (index.get("themes") or {}).items():
        if not isinstance(info, dict):
            continue
        if not _theme_exists_locally(theme_name, info):
            continue
        slug = str(info.get("slug") or "").lower()
        if slug:
            row = dict(info)
            row["theme"] = theme_name
            out[slug] = row
    return out


# ---------------------------------------------------------------------------
# Preview image generation for publishing
# ---------------------------------------------------------------------------

def _load_xcursor_preview_images(theme_dir: Path, limit: int = 6) -> list:
    """Read distinct cursor shapes from an installed Linux theme's cursors/ folder."""
    cursors_dir = theme_dir / "cursors"
    if not cursors_dir.is_dir():
        return []
    try:
        import cursor_pictures as cp  # noqa: PLC0415
    except Exception:
        return []
    candidates = ("left_ptr", "default", "hand2", "pointer", "xterm", "watch", "crosshair", "fleur")
    seen_targets: set[Path] = set()
    images = []
    for name in candidates:
        p = cursors_dir / name
        if not p.exists():
            continue
        try:
            real = p.resolve()
        except OSError:
            continue
        if real in seen_targets or not real.is_file():
            continue
        seen_targets.add(real)
        try:
            w, h, bgra = cp.read_shape(real)
            rgba = bytearray(len(bgra))
            for i in range(0, len(bgra), 4):
                b, g, r, a = bgra[i : i + 4]
                if a:
                    r = min(255, r * 255 // a)
                    g = min(255, g * 255 // a)
                    b = min(255, b * 255 // a)
                rgba[i : i + 4] = bytes((r, g, b, a))
            images.append(Image.frombytes("RGBA", (w, h), bytes(rgba)))
        except Exception:
            continue
        if len(images) >= limit:
            break
    return images


def generate_preview_image(pack_dir: Path, out_png: Path) -> bool:
    """Render a clean side-by-side preview of the pack's cursors for GitHub & the Store."""
    if not HAVE_PILLOW:
        return False
    manifest_file = pack_dir / MANIFEST_NAME
    assets = []
    if manifest_file.is_file():
        manifest = json.loads(manifest_file.read_text(encoding="utf-8"))
        for entry in (manifest.get("items") or [])[:6]:
            rel = str(entry.get("asset") or "")
            asset = (pack_dir / rel).resolve()
            if pack_dir.resolve() not in asset.parents or not asset.is_file():
                continue
            try:
                frames, _fmt = cs.load_source_frames(asset, max_target_size=128)
                if frames:
                    assets.append(frames[0].image)
            except Exception:
                continue
    if not assets:
        assets = _load_xcursor_preview_images(pack_dir, limit=6)
    if not assets:
        return False

    width, height = 640, 260
    canvas = Image.new("RGBA", (width, height), (24, 24, 27, 255))
    draw = ImageDraw.Draw(canvas)
    # Two-tone backdrop (dark left, warm paper right) so dark & light cursors read clearly.
    draw.rectangle([width // 2, 0, width, height], fill=(242, 239, 232, 255))
    draw.line([(width // 2, 0), (width // 2, height)], fill=(120, 120, 124, 100), width=1)

    count = len(assets)
    slot_w = width // max(1, count)
    target = min(132, max(64, slot_w - 28))
    for i, img in enumerate(assets):
        scaled = img.copy()
        scaled.thumbnail((target, target), Image.Resampling.LANCZOS)
        cx = i * slot_w + (slot_w - scaled.width) // 2
        cy = (height - scaled.height) // 2
        canvas.alpha_composite(scaled, (cx, cy))
    canvas.convert("RGB").save(out_png, "PNG")
    return True


def _copy_linux_theme_for_publish(src_dir: Path, dest_dir: Path) -> None:
    """Copy a compiled Linux cursor theme (preserving safe relative symlinks) into dest_dir."""
    for top in ("index.theme", "cursor.theme", "manifest.hl"):
        cand = src_dir / top
        if cand.is_file() and not cand.is_symlink():
            shutil.copy2(cand, dest_dir / top)
    for folder in ("cursors", "hyprcursors"):
        sub = src_dir / folder
        if sub.is_dir():
            shutil.copytree(sub, dest_dir / folder, symlinks=True, dirs_exist_ok=True)
    # Reject any absolute or escaping symlinks before publishing to GitHub.
    dest_resolved = dest_dir.resolve()
    for entry in dest_dir.rglob("*"):
        if entry.is_symlink():
            target = os.readlink(entry)
            if os.path.isabs(target):
                raise ValueError(f"Refusing to publish absolute symlink: {entry.name} -> {target}")
            resolved = (entry.parent / target).resolve()
            if dest_resolved not in resolved.parents and resolved != dest_resolved:
                raise ValueError(f"Refusing to publish escaping symlink: {entry.name} -> {target}")


def stage_publish_bundle(pack_source: Path, dest_dir: Path, *, description: str = "", version: str = "1.0.0") -> dict:
    """Unpack a portable cursor pack .zip/dir or compiled Linux theme dir into dest_dir ready for git push."""
    dest_dir.mkdir(parents=True, exist_ok=True)
    is_linux_theme = False
    if pack_source.is_dir():
        if (pack_source / MANIFEST_NAME).is_file():
            shutil.copytree(pack_source, dest_dir, dirs_exist_ok=True)
        elif (pack_source / "cursors").is_dir() or (pack_source / "hyprcursors").is_dir():
            is_linux_theme = True
            _copy_linux_theme_for_publish(pack_source, dest_dir)
        else:
            raise ValueError(f"Directory is missing {MANIFEST_NAME} or cursors/: {pack_source}")
    elif zipfile.is_zipfile(pack_source):
        cs.safe_extract_zip(pack_source, dest_dir)
    else:
        raise ValueError(f"Expected a cursor pack .zip or cursor theme folder: {pack_source}")

    if is_linux_theme:
        title = cs._read_theme_title(dest_dir) or pack_source.name
        theme_name = cs.sanitize_theme_name(pack_source.name or title)
        desc = description or f"{title} cursor theme"
        data = {
            "name": theme_name,
            "title": title,
            "comment": desc,
            "version": str(version or "1.0.0"),
            "kind": "linux-theme",
        }
        generate_preview_image(dest_dir, dest_dir / PREVIEW_NAME)
        if not (dest_dir / "README.md").is_file():
            (dest_dir / "README.md").write_text(
                f"# {title}\n\n{desc}\n\n"
                f"![Preview]({PREVIEW_NAME})\n\n"
                f"Tagged `{TOPIC}` for one-click install in **Settings -> Hyprland -> Cursor & icons -> Store**.\n",
                encoding="utf-8",
            )
        return data

    manifest_file = dest_dir / MANIFEST_NAME
    if not manifest_file.is_file():
        # Find manifest one level nested if zipped with a parent folder.
        found = list(dest_dir.rglob(MANIFEST_NAME))
        if not found:
            raise ValueError(f"Archive does not contain {MANIFEST_NAME}. Export it with 'Export pack (.zip)' first.")
        nested = found[0].parent
        for item in list(nested.iterdir()):
            target = dest_dir / item.name
            if target.exists():
                continue
            shutil.move(str(item), str(target))

    data = json.loads(manifest_file.read_text(encoding="utf-8"))
    if description:
        data["comment"] = description
    data["version"] = str(version or data.get("version") or "1.0.0")
    # Ensure no absolute paths exist in the published manifest.
    for item in data.get("items") or []:
        if "path" in item:
            del item["path"]
    manifest_file.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")

    generate_preview_image(dest_dir, dest_dir / PREVIEW_NAME)
    if not (dest_dir / "README.md").is_file():
        title = str(data.get("title") or data.get("name") or "Cursor Pack")
        comment = str(data.get("comment") or "")
        (dest_dir / "README.md").write_text(
            f"# {title}\n\n{comment}\n\n"
            f"Tagged `{TOPIC}` for discovery in **Settings -> Hyprland -> Cursor & icons -> Store**.\n",
            encoding="utf-8",
        )
    return data


# ---------------------------------------------------------------------------
# Subcommands
# ---------------------------------------------------------------------------

def cmd_auth_status(_args: argparse.Namespace) -> dict:
    return get_auth_status()


def _get_remote_repo_info(repo_slug: str) -> dict | None:
    if not _gh_available():
        return None
    res = _run_gh(["repo", "view", repo_slug, "--json", "name,visibility,isPrivate,defaultBranchRef,isEmpty"], timeout=20)
    if res.returncode != 0 or not res.stdout.strip():
        return None
    try:
        info = json.loads(res.stdout)
        return info if isinstance(info, dict) else None
    except json.JSONDecodeError:
        return None


def _download_repo_tarball(repo_slug: str, branch: str, dest_dir: Path, is_private: bool = False) -> Path:
    """Download a repository tarball, using authenticated `gh api` when available or required for private repos."""
    dest_dir.mkdir(parents=True, exist_ok=True)
    if _gh_available():
        res = _run_gh_bytes(["api", f"repos/{repo_slug}/tarball/{quote(branch, safe='')}"], timeout=90)
        if res.returncode == 0 and res.stdout:
            if len(res.stdout) > cs.MAX_DOWNLOAD_BYTES:
                raise ValueError(f"Download exceeded {cs.MAX_DOWNLOAD_BYTES // (1024 * 1024)} MB limit.")
            out_path = dest_dir / f"{repo_slug.split('/')[-1]}.tar.gz"
            out_path.write_bytes(res.stdout)
            return out_path
        if is_private:
            err = (res.stderr or b"").decode("utf-8", errors="replace").strip()
            raise RuntimeError(f"Failed to download private repository {repo_slug}: {err or 'authentication required'}")
    elif is_private:
        raise RuntimeError("GitHub CLI (`gh`) is required to download from private repositories.")
    tar_url = f"https://github.com/{repo_slug}/archive/refs/heads/{quote(branch, safe='')}.tar.gz"
    return cs.fetch_url_to_file(tar_url, dest_dir)


def _git_run(args: list[str], cwd: Path, timeout: int = 60) -> subprocess.CompletedProcess:
    return subprocess.run(
        ["git", *args],
        cwd=str(cwd),
        capture_output=True,
        text=True,
        timeout=timeout,
    )


def _ensure_git_identity(repo_dir: Path, login: str) -> None:
    name_res = _git_run(["config", "user.name"], cwd=repo_dir, timeout=10)
    if name_res.returncode != 0 or not name_res.stdout.strip():
        _git_run(["config", "user.name", login or "ii-cursor-store"], cwd=repo_dir, timeout=10)
    email_res = _git_run(["config", "user.email"], cwd=repo_dir, timeout=10)
    if email_res.returncode != 0 or not email_res.stdout.strip():
        email = f"{login}@users.noreply.github.com" if login else "cursor-store@localhost"
        _git_run(["config", "user.email", email], cwd=repo_dir, timeout=10)


def _load_collection_index(repo_dir: Path, owner_login: str, *, strict: bool = False) -> dict:
    p = repo_dir / COLLECTION_INDEX_NAME
    if p.exists():
        if not p.is_file():
            if strict:
                raise ValueError(f"Repository {COLLECTION_INDEX_NAME} is not a regular file.")
            return {"format": COLLECTION_FORMAT, "schema": 1, "author": owner_login, "cursors": {}}
        try:
            data = json.loads(p.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError) as exc:
            if strict:
                raise ValueError(f"Existing {COLLECTION_INDEX_NAME} is invalid JSON; refusing to modify repository.") from exc
            return {"format": COLLECTION_FORMAT, "schema": 1, "author": owner_login, "cursors": {}}
        if not isinstance(data, dict) or not isinstance(data.get("cursors"), dict):
            if strict:
                raise ValueError(f"Existing {COLLECTION_INDEX_NAME} is not a Cursor Store collection index.")
            return {"format": COLLECTION_FORMAT, "schema": 1, "author": owner_login, "cursors": {}}
        has_marker = data.get("format") == COLLECTION_FORMAT or data.get("schema") == 1
        if strict and not has_marker:
            raise ValueError(f"Existing {COLLECTION_INDEX_NAME} is missing the Cursor Store collection marker.")
        data["format"] = COLLECTION_FORMAT
        data.setdefault("schema", 1)
        return data
    return {"format": COLLECTION_FORMAT, "schema": 1, "author": owner_login, "cursors": {}}


def _build_collection_entry(
    cursor_id: str,
    cursor_dir: Path,
    manifest: dict,
    owner_login: str,
    description: str,
    pushed_at: str,
) -> dict:
    rel_path = f"{CURSORS_SUBDIR}/{cursor_id}"
    item_count = len(manifest.get("items") or [])
    kind = str(manifest.get("kind") or ("two" if 0 < item_count <= 2 else "pack"))
    return {
        "id": cursor_id,
        "name": str(manifest.get("name") or cursor_id),
        "title": str(manifest.get("title") or manifest.get("name") or cursor_id),
        "author": str(manifest.get("author") or owner_login),
        "description": str(description or manifest.get("comment") or ""),
        "version": str(manifest["version"]),
        "kind": kind,
        "itemCount": item_count,
        "hasManifest": (cursor_dir / MANIFEST_NAME).is_file(),
        "path": rel_path,
        "preview": f"{rel_path}/{PREVIEW_NAME}" if (cursor_dir / PREVIEW_NAME).is_file() else "",
        "pushedAt": pushed_at,
    }


def _suggest_rename(dest_root: Path, theme_name: str) -> str:
    base = re.sub(r"\s+", "-", theme_name).strip("-") or "Cursor"
    for n in range(2, 100):
        cand = f"{base[:56]}-{n}"
        if not (dest_root / cand).exists():
            return cand
    return f"{base[:50]}-new"


def cmd_discover(args: argparse.Namespace) -> dict:
    query = str(args.query or "").strip()[:MAX_QUERY_LEN]
    limit = max(1, min(50, int(args.limit)))
    cache_file = _cache_key(limit)
    index = load_index()
    if _prune_missing_themes(index):
        save_index(index)
    by_slug = _installed_by_slug(index)

    cached: dict | None = None
    if cache_file.is_file():
        try:
            cached = json.loads(cache_file.read_text(encoding="utf-8"))
            age = time.time() - cache_file.stat().st_mtime
            if not args.force and age < CACHE_TTL_SECONDS and isinstance(cached, dict):
                rows = []
                for r in (cached.get("rawRepos") or []):
                    if "collectionIndex" in r or "manifest" in r:
                        rows.extend(_decorate_repo_entries(r, by_slug, query))
                    elif _matches_query(query, r.get("slug", ""), r.get("name", ""), r.get("title", ""), r.get("description", ""), r.get("author", "")):
                        rows.append(dict(r))
                return {"ok": True, "cached": True, "results": rows}
        except (OSError, json.JSONDecodeError):
            cached = None

    # Always query GitHub by topic only, then filter cursors locally so cursor IDs/titles
    # inside generic collection repos (e.g. ii-cursors) are never hidden by GitHub repo search.
    endpoint = "search/repositories?" + urlencode({
        "q": f"topic:{TOPIC}",
        "sort": "updated",
        "per_page": str(limit),
    })

    try:
        payload = _github_get_json(endpoint)
    except Exception as exc:
        if cached and isinstance(cached.get("rawRepos"), list):
            rows = []
            for r in cached["rawRepos"]:
                rows.extend(_decorate_repo_entries(r, by_slug, query))
            return {"ok": True, "cached": True, "stale": True, "warning": str(exc), "results": rows}
        raise

    raw_repos = payload.get("items") or []
    results = []
    cached_repos = []
    for repo in raw_repos:
        slug = str(repo.get("full_name") or "")
        branch = str(repo.get("default_branch") or "main")
        col_index = _fetch_raw_json(slug, branch, COLLECTION_INDEX_NAME) if slug else None
        manifest = None
        if col_index is None and slug:
            manifest = _fetch_raw_json(slug, branch, MANIFEST_NAME)
        enriched = {
            "full_name": slug,
            "name": repo.get("name"),
            "description": repo.get("description"),
            "default_branch": branch,
            "pushed_at": repo.get("pushed_at"),
            "stargazers_count": repo.get("stargazers_count"),
            "html_url": repo.get("html_url"),
            "owner": {"login": (repo.get("owner") or {}).get("login") or ""},
            "collectionIndex": col_index,
            "manifest": manifest,
        }
        cached_repos.append(enriched)
        results.extend(_decorate_repo_entries(enriched, by_slug, query))

    _atomic_write_json(cache_file, {"savedAt": _now_iso(), "rawRepos": cached_repos})
    return {"ok": True, "cached": False, "results": results}


def _extract_archive_cursor_dir(archive_path: Path, extract_dir: Path, repo_slug: str, cursor_id: str) -> Path:
    if zipfile.is_zipfile(archive_path):
        cs.safe_extract_zip(archive_path, extract_dir)
    elif tarfile.is_tarfile(archive_path):
        cs.safe_extract_tar(archive_path, extract_dir)
    else:
        raise ValueError(f"Unsupported archive format for {repo_slug}: {archive_path.name}")

    entries = [p for p in extract_dir.iterdir() if p.name != "__MACOSX"]
    archive_root = entries[0] if len(entries) == 1 and entries[0].is_dir() else extract_dir
    safe_cid = validate_cursor_id(cursor_id)
    target = (archive_root / CURSORS_SUBDIR / safe_cid).resolve()
    root_resolved = archive_root.resolve()
    if root_resolved not in target.parents or not target.is_dir():
        raise FileNotFoundError(f"Cursor '{safe_cid}' not found in {repo_slug}.")
    return target


def _install_from_archive(
    slug: str,
    archive_path: Path,
    name_override: str,
    out_dir: Path | None,
    cursor_id: str = "",
    overwrite: bool = False,
) -> dict:
    repo_slug, parsed_cid = split_slug(slug)
    active_cid = validate_cursor_id(cursor_id) if cursor_id else parsed_cid
    full_slug = f"{repo_slug}:{active_cid}" if active_cid else repo_slug

    with tempfile.TemporaryDirectory(prefix="ii-curstore-ex-") as ex_tmp:
        if active_cid:
            target_dir = _extract_archive_cursor_dir(archive_path, Path(ex_tmp), repo_slug, active_cid)
            source_paths = [str(target_dir)]
            default_name = active_cid
            source_url = f"https://github.com/{repo_slug}/tree/main/{CURSORS_SUBDIR}/{active_cid}"
        else:
            source_paths = [str(archive_path)]
            default_name = repo_slug.split("/")[-1]
            source_url = f"https://github.com/{repo_slug}"

        inspected = cs._inspect_resolved_paths(source_paths, source_url=source_url, label_hint=default_name)
        theme_name = cs.validate_theme_name(name_override or inspected.get("suggestedName") or default_name)

        dest_root = (out_dir or cs.icons_dir()).expanduser().resolve()
        final_dir = dest_root / theme_name
        if final_dir.exists() and not overwrite:
            raise StoreError(
                f"A theme named '{theme_name}' already exists locally. Choose Replace, Rename, or Cancel.",
                conflict=True,
                theme=theme_name,
                slug=full_slug,
                existingDir=str(final_dir),
                suggestedRename=_suggest_rename(dest_root, theme_name),
            )

        if inspected["detectedMode"] == "linux-theme":
            ns = argparse.Namespace(
                theme_dir=inspected["linuxThemeDir"],
                name=theme_name,
                out_dir=str(out_dir) if out_dir else "",
                overwrite=overwrite,
            )
            res = cs.cmd_install_theme(ns)
        else:
            meta = inspected.get("packMeta") or {}
            items = []
            for it in inspected.get("items") or []:
                if not it.get("role") or it["role"] == "skip":
                    continue
                items.append({
                    "role": it["role"],
                    "path": it["path"],
                    "keepHotspot": bool(it.get("keepHotspot", it.get("format") in ("cur", "ani"))),
                    "hotspotX": float(it.get("hotspotX", 0.0)),
                    "hotspotY": float(it.get("hotspotY", 0.0)),
                    "bgRemove": str(meta.get("bgRemove") or "none"),
                    "bgTolerance": float(meta.get("bgTolerance", 28.0)),
                    "trimAlpha": bool(meta.get("trimAlpha", False)),
                    "paddingPct": float(meta.get("paddingPct", 0.0)),
                    "rotateDeg": int(it.get("rotateDeg", meta.get("rotateDeg", 0))),
                    "flipX": bool(meta.get("flipX", False)),
                    "shadow": bool(meta.get("shadow", False)),
                    "outlineWidth": 2 if meta.get("outlineEnabled") else 0,
                    "outlineColor": str(meta.get("outlineColor") or "#FFFFFF"),
                })
            spec = {
                "name": theme_name,
                "title": str(meta.get("title") or theme_name),
                "comment": str(meta.get("comment") or f"Installed from {full_slug}"),
                "inherits": str(meta.get("inherits") or "Bibata-Modern-Classic"),
                "sizes": meta.get("sizes") or cs.DEFAULT_SIZES,
                "scaling": str(meta.get("scaling") or "bilinear"),
                "formats": ["xcursor", "hyprcursor"],
                "overwrite": overwrite,
                "twoImageExtraPointerAliases": bool(meta.get("twoImageExtraPointerAliases", True)),
                "items": items,
            }
            res = cs.build_from_spec(spec, target_root=out_dir)

    res["detectedMode"] = inspected["detectedMode"]
    res["version"] = str((inspected.get("packMeta") or {}).get("version") or "1.0.0")
    res["author"] = str((inspected.get("packMeta") or {}).get("author") or repo_slug.split("/")[0])
    res["slug"] = full_slug
    res["repoSlug"] = repo_slug
    res["cursorId"] = active_cid
    return res


def cmd_install(args: argparse.Namespace) -> dict:
    repo_slug, cursor_id = split_slug(args.slug)
    full_slug = f"{repo_slug}:{cursor_id}" if cursor_id else repo_slug
    overwrite = bool(getattr(args, "overwrite", False))

    repo_info = _github_get_json(f"repos/{repo_slug}")
    branch = str(repo_info.get("default_branch") or "main")
    pushed_at = str(repo_info.get("pushed_at") or "")
    is_private = bool(repo_info.get("private"))
    html_url = f"https://github.com/{repo_slug}"
    remote_ver = "1.0.0"

    if cursor_id:
        html_url = f"https://github.com/{repo_slug}/tree/{quote(branch, safe='')}/{CURSORS_SUBDIR}/{quote(cursor_id, safe='')}"
        col_index = _fetch_raw_json(repo_slug, branch, COLLECTION_INDEX_NAME)
        col_meta = ((col_index or {}).get("cursors") or {}).get(cursor_id)
        if isinstance(col_meta, dict) and col_meta.get("version"):
            remote_ver = str(col_meta["version"])
            if col_meta.get("pushedAt"):
                pushed_at = str(col_meta["pushedAt"])
        else:
            manifest = _fetch_raw_json(repo_slug, branch, f"{CURSORS_SUBDIR}/{cursor_id}/{MANIFEST_NAME}")
            remote_ver = str((manifest or {}).get("version") or "1.0.0")
    else:
        manifest = _fetch_raw_json(repo_slug, branch, MANIFEST_NAME)
        remote_ver = str((manifest or {}).get("version") or "1.0.0")

    with tempfile.TemporaryDirectory(prefix="ii-curstore-dl-") as tmp:
        archive = _download_repo_tarball(repo_slug, branch, Path(tmp), is_private=is_private)
        out_dir = Path(args.out_dir) if args.out_dir else None
        res = _install_from_archive(
            repo_slug,
            archive,
            args.name,
            out_dir,
            cursor_id=cursor_id,
            overwrite=overwrite,
        )

    kind = "two" if res.get("detectedMode") == "two" else (
        "linux-theme" if res.get("detectedMode") == "linux-theme" else "pack"
    )
    index = load_index()
    index.setdefault("themes", {})[res["theme"]] = {
        "slug": full_slug,
        "repoSlug": repo_slug,
        "cursorId": cursor_id,
        "branch": branch,
        "version": remote_ver,
        "pushedAt": pushed_at,
        "author": res.get("author", ""),
        "kind": kind,
        "installDir": str(res.get("dir") or ""),
        "installedAt": _now_iso(),
        "htmlUrl": html_url,
    }
    save_index(index)
    res["version"] = remote_ver
    res["pushedAt"] = pushed_at
    return res


def cmd_check_updates(_args: argparse.Namespace) -> dict:
    index = load_index()
    if _prune_missing_themes(index):
        save_index(index)
    themes = index.get("themes") or {}
    updates = {}
    repo_cache: dict[str, tuple[dict, dict | None]] = {}
    for theme_name, info in themes.items():
        slug = str(info.get("slug") or "")
        if not slug:
            continue
        if not _theme_exists_locally(theme_name, info):
            continue
        try:
            repo_slug, cursor_id = split_slug(slug)
            if repo_slug not in repo_cache:
                repo_info = _github_get_json(f"repos/{repo_slug}")
                branch = str(repo_info.get("default_branch") or info.get("branch") or "main")
                col_index = _fetch_raw_json(repo_slug, branch, COLLECTION_INDEX_NAME) if cursor_id else None
                repo_cache[repo_slug] = (repo_info, col_index)
            repo_info, col_index = repo_cache[repo_slug]
            branch = str(repo_info.get("default_branch") or info.get("branch") or "main")
            pushed_at = str(repo_info.get("pushed_at") or "")
            remote_ver = str(info.get("version") or "")

            if cursor_id:
                if col_index is None:
                    col_index = _fetch_raw_json(repo_slug, branch, COLLECTION_INDEX_NAME)
                    repo_cache[repo_slug] = (repo_info, col_index)
                col_meta = ((col_index or {}).get("cursors") or {}).get(cursor_id)
                if isinstance(col_meta, dict):
                    remote_ver = str(col_meta.get("version") or remote_ver)
                    if col_meta.get("pushedAt"):
                        pushed_at = str(col_meta["pushedAt"])
                else:
                    manifest = _fetch_raw_json(repo_slug, branch, f"{CURSORS_SUBDIR}/{cursor_id}/{MANIFEST_NAME}")
                    remote_ver = str((manifest or {}).get("version") or remote_ver)
            else:
                manifest = _fetch_raw_json(repo_slug, branch, MANIFEST_NAME)
                remote_ver = str((manifest or {}).get("version") or remote_ver)

            has_update = is_newer_version(
                remote_ver,
                str(info.get("version") or ""),
                pushed_at,
                str(info.get("pushedAt") or ""),
            )
            updates[theme_name] = {
                "slug": slug,
                "localVersion": str(info.get("version") or ""),
                "remoteVersion": remote_ver,
                "pushedAt": pushed_at,
                "updateAvailable": has_update,
            }
        except Exception as exc:
            updates[theme_name] = {"slug": slug, "updateAvailable": False, "error": str(exc)}
    return {"ok": True, "updates": updates}


def cmd_update(args: argparse.Namespace) -> dict:
    name = cs.validate_theme_name(args.name)
    index = load_index()
    entry = (index.get("themes") or {}).get(name)
    if not entry or not entry.get("slug"):
        raise ValueError(f"Theme {name!r} is not linked to a community repository.")
    # Allow automatic replacement only when updating the exact linked repository and cursor ID.
    repo_slug, cursor_id = split_slug(entry["slug"])
    expected_slug = f"{repo_slug}:{cursor_id}" if cursor_id else repo_slug
    ns = argparse.Namespace(slug=expected_slug, name=name, out_dir=args.out_dir, overwrite=True)
    return cmd_install(ns)


def cmd_publish(args: argparse.Namespace) -> dict:
    auth = get_auth_status()
    if not auth["authenticated"]:
        raise RuntimeError("Sign in to GitHub first before publishing.")
    login = auth["login"]
    repo_name = validate_repo_name(args.repo or DEFAULT_REPO_NAME)
    pack_src = Path(args.pack).expanduser().resolve()
    if not pack_src.exists():
        raise FileNotFoundError(f"Pack file or directory not found: {pack_src}")

    want_private = bool(args.private)
    init_collection = bool(getattr(args, "init_collection", False))
    pushed_at = _now_iso()
    with tempfile.TemporaryDirectory(prefix="ii-curstore-pub-") as tmp:
        tmp_path = Path(tmp)
        bundle_dir = tmp_path / "bundle"
        manifest = stage_publish_bundle(pack_src, bundle_dir, description=args.description, version=args.version)

        raw_cid = str(getattr(args, "cursor_id", "") or "").strip()
        cursor_id = (
            validate_cursor_id(raw_cid)
            if raw_cid
            else validate_cursor_id(slugify_cursor_id(str(manifest.get("name") or pack_src.stem)))
        )
        repo_slug = f"{login}/{repo_name}"
        full_slug = f"{repo_slug}:{cursor_id}"
        remote_info = _get_remote_repo_info(repo_slug)
        remote_exists = remote_info is not None
        remote_private = want_private
        repo_dir = tmp_path / repo_name
        branch = "main"

        if remote_exists:
            remote_private = bool(remote_info.get("isPrivate")) or str(remote_info.get("visibility") or "").upper() == "PRIVATE"
            if want_private and not remote_private:
                raise StoreError(
                    f"Refusing to publish private cursor to existing public repository '{repo_slug}'. "
                    "Choose a different repository name or turn off Private repository.",
                    visibilityConflict=True,
                )
            if not want_private and remote_private:
                raise StoreError(
                    f"Repository '{repo_slug}' is private, but Private repository is turned off. "
                    "Enable Private repository or choose a different public repository name.",
                    visibilityConflict=True,
                )

            clone_res = _run_gh(["repo", "clone", repo_slug, str(repo_dir)], timeout=60)
            if clone_res.returncode != 0:
                raise RuntimeError(f"Failed to clone {repo_slug}: {(clone_res.stderr or clone_res.stdout).strip()}")
            branch_res = _git_run(["rev-parse", "--abbrev-ref", "HEAD"], cwd=repo_dir, timeout=10)
            if branch_res.returncode == 0 and branch_res.stdout.strip() and branch_res.stdout.strip() != "HEAD":
                branch = branch_res.stdout.strip()

            non_git_entries = [p for p in repo_dir.iterdir() if p.name != ".git"]
            index_file = repo_dir / COLLECTION_INDEX_NAME
            if index_file.exists():
                col_index = _load_collection_index(repo_dir, login, strict=True)
            elif non_git_entries and not init_collection:
                raise StoreError(
                    f"Repository '{repo_slug}' already contains files and is not a Cursor Store collection (missing {COLLECTION_INDEX_NAME}). "
                    "Choose another repo name (like ii-cursors) or confirm initializing a collection inside it.",
                    needsInitConfirm=True,
                    repoSlug=repo_slug,
                )
            else:
                col_index = {"format": COLLECTION_FORMAT, "schema": 1, "author": login, "cursors": {}}

            cursor_dir = repo_dir / CURSORS_SUBDIR / cursor_id
            if cursor_dir.exists():
                if not getattr(args, "overwrite", False):
                    raise ValueError(
                        f"Cursor ID '{cursor_id}' already exists in {repo_slug}. "
                        "Pick another ID or enable Replace existing."
                    )
                shutil.rmtree(cursor_dir)
            cursor_dir.parent.mkdir(parents=True, exist_ok=True)
            shutil.copytree(bundle_dir, cursor_dir, symlinks=True)
        else:
            repo_dir.mkdir(parents=True, exist_ok=True)
            cursor_dir = repo_dir / CURSORS_SUBDIR / cursor_id
            cursor_dir.parent.mkdir(parents=True, exist_ok=True)
            shutil.copytree(bundle_dir, cursor_dir, symlinks=True)
            col_index = {"format": COLLECTION_FORMAT, "schema": 1, "author": login, "cursors": {}}

        entry_meta = _build_collection_entry(
            cursor_id,
            cursor_dir,
            manifest,
            login,
            args.description,
            pushed_at,
        )
        col_index.setdefault("cursors", {})[cursor_id] = entry_meta
        _atomic_write_json(repo_dir / COLLECTION_INDEX_NAME, col_index)
        _write_collection_readme(repo_dir, repo_name, col_index)

        if not remote_exists:
            init_res = _git_run(["init", "-b", "main"], cwd=repo_dir, timeout=20)
            if init_res.returncode != 0:
                raise RuntimeError(f"git init failed: {(init_res.stderr or init_res.stdout).strip()}")

        _ensure_git_identity(repo_dir, login)
        add_res = _git_run(["add", "-A"], cwd=repo_dir, timeout=60)
        if add_res.returncode != 0:
            raise RuntimeError(f"git add failed: {(add_res.stderr or add_res.stdout).strip()}")

        action_word = "Update" if remote_exists and getattr(args, "overwrite", False) else "Add"
        commit_res = _git_run(
            ["commit", "-m", f"{action_word} {manifest.get('title', cursor_id)} v{manifest['version']}"],
            cwd=repo_dir,
            timeout=60,
        )
        commit_out = (commit_res.stdout + "\n" + commit_res.stderr).lower()
        did_commit = commit_res.returncode == 0
        if not did_commit and "nothing to commit" not in commit_out:
            raise RuntimeError(f"git commit failed: {(commit_res.stderr or commit_res.stdout).strip()}")

        if remote_exists:
            if did_commit:
                push_res = _git_run(["push", "origin", branch], cwd=repo_dir, timeout=60)
                if push_res.returncode != 0:
                    raise RuntimeError(f"git push failed: {(push_res.stderr or push_res.stdout).strip()}")
        else:
            vis_flag = "--private" if want_private else "--public"
            repo_desc = (
                "Community cursor collection for ii-p3drovfx"
                if repo_name == DEFAULT_REPO_NAME
                else (args.description or f"{manifest.get('title', repo_name)} cursor collection")
            )
            create_args = ["repo", "create", repo_name, vis_flag, "--source", str(repo_dir), "--push"]
            if repo_desc:
                create_args += ["--description", repo_desc]
            res = _run_gh(create_args, cwd=repo_dir, timeout=60)
            if res.returncode != 0:
                raise RuntimeError(f"Failed to create GitHub repo: {(res.stderr or res.stdout).strip()}")

        if not remote_private:
            _run_gh(["repo", "edit", repo_slug, "--add-topic", TOPIC], timeout=20)

    theme_key = cs.sanitize_theme_name(str(manifest.get("name") or cursor_id))
    install_dir = ""
    if pack_src.is_dir() and ((pack_src / "cursors").is_dir() or (pack_src / "hyprcursors").is_dir()):
        allowed_roots = [r.resolve() for r in cs.user_icon_roots()]
        if pack_src.parent.resolve() in allowed_roots:
            install_dir = str(pack_src)

    html_url = f"https://github.com/{repo_slug}/tree/{quote(branch, safe='')}/{CURSORS_SUBDIR}/{quote(cursor_id, safe='')}"
    index = load_index()
    index.setdefault("themes", {})[theme_key] = {
        "slug": full_slug,
        "repoSlug": repo_slug,
        "cursorId": cursor_id,
        "branch": branch,
        "version": str(manifest["version"]),
        "pushedAt": pushed_at,
        "author": login,
        "kind": entry_meta["kind"],
        "installDir": install_dir,
        "installedAt": pushed_at,
        "owned": True,
        "private": remote_private,
        "htmlUrl": html_url,
    }
    save_index(index)
    return {
        "ok": True,
        "slug": full_slug,
        "repoSlug": repo_slug,
        "cursorId": cursor_id,
        "theme": theme_key,
        "version": str(manifest["version"]),
        "htmlUrl": html_url,
        "reusedRepo": remote_exists,
        "private": remote_private,
        "topic": TOPIC if not remote_private else "",
    }


def cmd_push_update(args: argparse.Namespace) -> dict:
    auth = get_auth_status()
    if not auth["authenticated"]:
        raise RuntimeError("Sign in to GitHub first before pushing updates.")
    name = cs.validate_theme_name(args.name)
    index = load_index()
    entry = (index.get("themes") or {}).get(name)
    if not entry or not entry.get("slug"):
        raise ValueError(f"Theme {name!r} is not linked to a GitHub repository.")
    repo_slug, cursor_id = split_slug(entry["slug"])
    full_slug = f"{repo_slug}:{cursor_id}" if cursor_id else repo_slug
    pack_src = Path(args.pack).expanduser().resolve()
    next_ver = args.version or bump_version(str(entry.get("version") or "1.0.0"), args.bump)
    pushed_at = _now_iso()

    with tempfile.TemporaryDirectory(prefix="ii-curstore-upd-") as tmp:
        tmp_path = Path(tmp)
        clone_dir = tmp_path / "repo"
        res = _run_gh(["repo", "clone", repo_slug, str(clone_dir)], timeout=60)
        if res.returncode != 0:
            raise RuntimeError(f"Failed to clone {repo_slug}: {(res.stderr or res.stdout).strip()}")

        if cursor_id:
            col_index = _load_collection_index(clone_dir, auth["login"], strict=True)
            bundle_dir = tmp_path / "bundle"
            manifest = stage_publish_bundle(pack_src, bundle_dir, version=next_ver)
            cursor_dir = clone_dir / CURSORS_SUBDIR / cursor_id
            if cursor_dir.exists():
                shutil.rmtree(cursor_dir)
            cursor_dir.parent.mkdir(parents=True, exist_ok=True)
            shutil.copytree(bundle_dir, cursor_dir, symlinks=True)
            col_index.setdefault("cursors", {})[cursor_id] = _build_collection_entry(
                cursor_id,
                cursor_dir,
                manifest,
                auth["login"],
                str(manifest.get("comment") or ""),
                pushed_at,
            )
            _atomic_write_json(clone_dir / COLLECTION_INDEX_NAME, col_index)
            _write_collection_readme(clone_dir, repo_slug.split("/")[-1], col_index)
        else:
            for old_dir in ("assets", "cursors", "hyprcursors"):
                if (clone_dir / old_dir).is_dir():
                    shutil.rmtree(clone_dir / old_dir)
            manifest = stage_publish_bundle(pack_src, clone_dir, version=next_ver)

        _ensure_git_identity(clone_dir, auth["login"])
        add_res = _git_run(["add", "-A"], cwd=clone_dir, timeout=60)
        if add_res.returncode != 0:
            raise RuntimeError(f"git add failed: {(add_res.stderr or add_res.stdout).strip()}")
        msg = args.notes or f"Update {manifest.get('title', name)} to v{next_ver}"
        commit = _git_run(["commit", "-m", msg], cwd=clone_dir, timeout=60)
        if commit.returncode == 0:
            push = _git_run(["push"], cwd=clone_dir, timeout=60)
            if push.returncode != 0:
                raise RuntimeError(f"git push failed: {(push.stderr or push.stdout).strip()}")
        elif "nothing to commit" not in (commit.stdout + "\n" + commit.stderr).lower():
            raise RuntimeError(f"git commit failed: {(commit.stderr or commit.stdout).strip()}")

    entry["version"] = next_ver
    entry["pushedAt"] = pushed_at
    save_index(index)
    return {"ok": True, "slug": full_slug, "repoSlug": repo_slug, "cursorId": cursor_id, "theme": name, "version": next_ver}


def cmd_installed(_args: argparse.Namespace) -> dict:
    index = load_index()
    if _prune_missing_themes(index):
        save_index(index)
    rows = []
    for name, info in sorted((index.get("themes") or {}).items()):
        row = dict(info)
        row["theme"] = name
        row["localExists"] = _theme_exists_locally(name, info)
        rows.append(row)
    return {"ok": True, "installed": rows}


def cmd_unlink(args: argparse.Namespace) -> dict:
    name = cs.validate_theme_name(args.name)
    index = load_index()
    themes = index.get("themes") or {}
    if name not in themes:
        raise FileNotFoundError(f"No store link found for {name}")
    removed = themes.pop(name)
    save_index(index)
    return {"ok": True, "theme": name, "unlinkedSlug": removed.get("slug", "")}


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="GitHub-backed community cursor pack store.")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("auth-status")

    p_disc = sub.add_parser("discover")
    p_disc.add_argument("--query", default="")
    p_disc.add_argument("--limit", type=int, default=30)
    p_disc.add_argument("--force", action="store_true")

    p_inst = sub.add_parser("install")
    p_inst.add_argument("slug")
    p_inst.add_argument("--name", default="")
    p_inst.add_argument("--out-dir", default="")
    p_inst.add_argument("--overwrite", action="store_true")

    sub.add_parser("check-updates")

    p_upd = sub.add_parser("update")
    p_upd.add_argument("name")
    p_upd.add_argument("--out-dir", default="")

    p_pub = sub.add_parser("publish")
    p_pub.add_argument("--pack", required=True)
    p_pub.add_argument("--repo", default=DEFAULT_REPO_NAME)
    p_pub.add_argument("--cursor-id", default="")
    p_pub.add_argument("--description", default="")
    p_pub.add_argument("--version", default="1.0.0")
    p_pub.add_argument("--private", action="store_true")
    p_pub.add_argument("--overwrite", action="store_true")
    p_pub.add_argument("--init-collection", action="store_true")

    p_push = sub.add_parser("push-update")
    p_push.add_argument("name")
    p_push.add_argument("--pack", required=True)
    p_push.add_argument("--bump", choices=["patch", "minor", "major"], default="patch")
    p_push.add_argument("--version", default="")
    p_push.add_argument("--notes", default="")

    sub.add_parser("installed")

    p_unlink = sub.add_parser("unlink")
    p_unlink.add_argument("name")

    return parser


def main(argv: list[str] | None = None) -> int:
    args = build_parser().parse_args(argv)
    dispatch = {
        "auth-status": cmd_auth_status,
        "discover": cmd_discover,
        "install": cmd_install,
        "check-updates": cmd_check_updates,
        "update": cmd_update,
        "publish": cmd_publish,
        "push-update": cmd_push_update,
        "installed": cmd_installed,
        "unlink": cmd_unlink,
    }
    try:
        print(json.dumps(dispatch[args.cmd](args)))
        return 0
    except StoreError as exc:
        body = {"ok": False, "error": str(exc)}
        body.update(exc.payload)
        print(json.dumps(body))
        return 1
    except Exception as exc:
        print(json.dumps({"ok": False, "error": str(exc)}))
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
