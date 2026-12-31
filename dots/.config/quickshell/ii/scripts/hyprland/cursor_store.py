#!/usr/bin/env python3
"""cursor_store.py -- community cursor pack store over plain git and GitHub.

Mirrors preset_store.py: zero server and zero central index. A community cursor
pack is a public GitHub repository carrying a `cursor-pack.json` manifest (or a
prebuilt Linux cursor theme) tagged with the `ii-p3drovfx-cursor` topic.

Commands emit one JSON object on stdout, failures included:
  auth-status
  discover [--query TEXT] [--limit N] [--force]
  install <owner/repo> [--name NAME] [--out-dir DIR]
  check-updates
  update <theme_name> [--out-dir DIR]
  publish --pack <zip-or-dir> --repo NAME [--description TEXT] [--version V] [--private]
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
PREVIEW_NAME = "preview.png"
SLUG_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._\-]{0,38}/[A-Za-z0-9][A-Za-z0-9._\-]{0,99}$")
REPO_NAME_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._\-]{0,99}$")
SEMVER_RE = re.compile(r"^v?(\d+)\.(\d+)\.(\d+)$")
CACHE_TTL_SECONDS = 300
MAX_QUERY_LEN = 120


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


def _fetch_raw_json(slug: str, branch: str, filename: str) -> dict | None:
    url = f"https://raw.githubusercontent.com/{slug}/{quote(branch, safe='')}/{quote(filename, safe='')}"
    try:
        cs._validate_public_url(url)
        req = urllib.request.Request(url, headers={"User-Agent": "ii-cursor-store/1.0"})
        with urllib.request.urlopen(req, timeout=10) as resp:
            data = json.loads(resp.read().decode("utf-8"))
            return data if isinstance(data, dict) else None
    except Exception:
        return None


def _cache_key(query: str, limit: int) -> Path:
    slug = re.sub(r"[^a-z0-9]+", "_", query.lower()).strip("_") or "all"
    return cache_dir() / f"discover-{slug[:40]}-{int(limit)}.json"


def _decorate_entry(repo: dict, installed_by_slug: dict[str, dict]) -> dict:
    slug = str(repo.get("full_name") or "")
    branch = str(repo.get("default_branch") or "main")
    pushed_at = str(repo.get("pushed_at") or "")
    manifest = repo.get("manifest") if isinstance(repo.get("manifest"), dict) else None
    if manifest is None and slug:
        manifest = _fetch_raw_json(slug, branch, MANIFEST_NAME)
    remote_ver = str((manifest or {}).get("version") or "")
    kind = str((manifest or {}).get("kind") or "")
    title = str((manifest or {}).get("title") or repo.get("name") or slug)
    author = str((manifest or {}).get("author") or (repo.get("owner") or {}).get("login") or "")
    description = str((manifest or {}).get("comment") or repo.get("description") or "")
    item_count = len((manifest or {}).get("items") or [])
    local = installed_by_slug.get(slug.lower())
    preview_url = (
        f"https://raw.githubusercontent.com/{slug}/{quote(branch, safe='')}/{PREVIEW_NAME}"
        if slug else ""
    )
    return {
        "slug": slug,
        "name": str(repo.get("name") or slug.split("/")[-1]),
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


def _installed_by_slug(index: dict) -> dict[str, dict]:
    out: dict[str, dict] = {}
    for theme_name, info in (index.get("themes") or {}).items():
        if not isinstance(info, dict):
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


def cmd_discover(args: argparse.Namespace) -> dict:
    query = str(args.query or "").strip()[:MAX_QUERY_LEN]
    limit = max(1, min(50, int(args.limit)))
    cache_file = _cache_key(query, limit)
    index = load_index()
    by_slug = _installed_by_slug(index)

    cached: dict | None = None
    if cache_file.is_file():
        try:
            cached = json.loads(cache_file.read_text(encoding="utf-8"))
            age = time.time() - cache_file.stat().st_mtime
            if not args.force and age < CACHE_TTL_SECONDS and isinstance(cached, dict):
                rows = [
                    _decorate_entry(r, by_slug) if "manifest" in r else dict(r)
                    for r in (cached.get("rawRepos") or [])
                ]
                return {"ok": True, "cached": True, "results": rows}
        except (OSError, json.JSONDecodeError):
            cached = None

    q_parts = [f"topic:{TOPIC}"]
    if query:
        q_parts.append(query)
    endpoint = "search/repositories?" + urlencode({
        "q": " ".join(q_parts),
        "sort": "updated",
        "per_page": str(limit),
    })

    try:
        payload = _github_get_json(endpoint)
    except Exception as exc:
        if cached and isinstance(cached.get("rawRepos"), list):
            rows = [_decorate_entry(r, by_slug) for r in cached["rawRepos"]]
            return {"ok": True, "cached": True, "stale": True, "warning": str(exc), "results": rows}
        raise

    raw_repos = payload.get("items") or []
    results = []
    cached_repos = []
    for repo in raw_repos:
        slug = str(repo.get("full_name") or "")
        branch = str(repo.get("default_branch") or "main")
        manifest = _fetch_raw_json(slug, branch, MANIFEST_NAME) if slug else None
        enriched = {
            "full_name": slug,
            "name": repo.get("name"),
            "description": repo.get("description"),
            "default_branch": branch,
            "pushed_at": repo.get("pushed_at"),
            "stargazers_count": repo.get("stargazers_count"),
            "html_url": repo.get("html_url"),
            "owner": {"login": (repo.get("owner") or {}).get("login") or ""},
            "manifest": manifest,
        }
        cached_repos.append(enriched)
        results.append(_decorate_entry(enriched, by_slug))

    _atomic_write_json(cache_file, {"savedAt": _now_iso(), "rawRepos": cached_repos})
    return {"ok": True, "cached": False, "results": results}


def _install_from_archive(slug: str, archive_path: Path, name_override: str, out_dir: Path | None) -> dict:
    inspected = cs._inspect_resolved_paths([str(archive_path)], source_url=f"https://github.com/{slug}")
    theme_name = cs.validate_theme_name(name_override or inspected.get("suggestedName") or slug.split("/")[-1])

    if inspected["detectedMode"] == "linux-theme":
        ns = argparse.Namespace(
            theme_dir=inspected["linuxThemeDir"],
            name=theme_name,
            out_dir=str(out_dir) if out_dir else "",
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
                "rotateDeg": int(meta.get("rotateDeg", 0)),
                "flipX": bool(meta.get("flipX", False)),
                "shadow": bool(meta.get("shadow", False)),
                "outlineWidth": 2 if meta.get("outlineEnabled") else 0,
                "outlineColor": str(meta.get("outlineColor") or "#FFFFFF"),
            })
        spec = {
            "name": theme_name,
            "title": str(meta.get("title") or theme_name),
            "comment": str(meta.get("comment") or f"Installed from {slug}"),
            "inherits": str(meta.get("inherits") or "Bibata-Modern-Classic"),
            "sizes": meta.get("sizes") or cs.DEFAULT_SIZES,
            "scaling": str(meta.get("scaling") or "bilinear"),
            "formats": ["xcursor", "hyprcursor"],
            "overwrite": True,
            "twoImageExtraPointerAliases": bool(meta.get("twoImageExtraPointerAliases", True)),
            "items": items,
        }
        res = cs.build_from_spec(spec, target_root=out_dir)

    res["detectedMode"] = inspected["detectedMode"]
    res["version"] = str((inspected.get("packMeta") or {}).get("version") or "1.0.0")
    res["author"] = str((inspected.get("packMeta") or {}).get("author") or slug.split("/")[0])
    res["slug"] = slug
    return res


def cmd_install(args: argparse.Namespace) -> dict:
    slug = validate_slug(args.slug)
    repo_info = _github_get_json(f"repos/{slug}")
    branch = str(repo_info.get("default_branch") or "main")
    pushed_at = str(repo_info.get("pushed_at") or "")
    manifest = _fetch_raw_json(slug, branch, MANIFEST_NAME)
    remote_ver = str((manifest or {}).get("version") or "1.0.0")

    zip_url = f"https://github.com/{slug}/archive/refs/heads/{quote(branch, safe='')}.zip"
    with tempfile.TemporaryDirectory(prefix="ii-curstore-dl-") as tmp:
        archive = cs.fetch_url_to_file(zip_url, Path(tmp))
        out_dir = Path(args.out_dir) if args.out_dir else None
        res = _install_from_archive(slug, archive, args.name, out_dir)

    index = load_index()
    index.setdefault("themes", {})[res["theme"]] = {
        "slug": slug,
        "branch": branch,
        "version": remote_ver,
        "pushedAt": pushed_at,
        "author": res.get("author", ""),
        "kind": "two" if res.get("detectedMode") == "two" else "pack",
        "installedAt": _now_iso(),
        "htmlUrl": f"https://github.com/{slug}",
    }
    save_index(index)
    res["version"] = remote_ver
    res["pushedAt"] = pushed_at
    return res


def cmd_check_updates(_args: argparse.Namespace) -> dict:
    index = load_index()
    themes = index.get("themes") or {}
    updates = {}
    for theme_name, info in themes.items():
        slug = str(info.get("slug") or "")
        if not slug:
            continue
        try:
            repo_info = _github_get_json(f"repos/{slug}")
            branch = str(repo_info.get("default_branch") or info.get("branch") or "main")
            pushed_at = str(repo_info.get("pushed_at") or "")
            manifest = _fetch_raw_json(slug, branch, MANIFEST_NAME)
            remote_ver = str((manifest or {}).get("version") or info.get("version") or "")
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
    ns = argparse.Namespace(slug=entry["slug"], name=name, out_dir=args.out_dir)
    return cmd_install(ns)


def cmd_publish(args: argparse.Namespace) -> dict:
    auth = get_auth_status()
    if not auth["authenticated"]:
        raise RuntimeError("Sign in to GitHub first before publishing.")
    repo_name = validate_repo_name(args.repo)
    pack_src = Path(args.pack).expanduser().resolve()
    if not pack_src.exists():
        raise FileNotFoundError(f"Pack file or directory not found: {pack_src}")

    with tempfile.TemporaryDirectory(prefix="ii-curstore-pub-") as tmp:
        stage = Path(tmp) / repo_name
        manifest = stage_publish_bundle(pack_src, stage, description=args.description, version=args.version)

        subprocess.run(["git", "init", "-b", "main"], cwd=str(stage), check=True, stdout=subprocess.DEVNULL)
        subprocess.run(["git", "add", "."], cwd=str(stage), check=True, stdout=subprocess.DEVNULL)
        subprocess.run(
            ["git", "commit", "-m", f"Publish {manifest.get('title', repo_name)} v{manifest['version']}"],
            cwd=str(stage),
            check=True,
            stdout=subprocess.DEVNULL,
        )

        vis_flag = "--private" if args.private else "--public"
        create_args = ["repo", "create", repo_name, vis_flag, "--source", str(stage), "--push"]
        if args.description:
            create_args += ["--description", args.description]
        res = _run_gh(create_args, cwd=stage, timeout=60)
        if res.returncode != 0:
            raise RuntimeError(f"Failed to create GitHub repo: {(res.stderr or res.stdout).strip()}")

        slug = f"{auth['login']}/{repo_name}"
        if not args.private:
            _run_gh(["repo", "edit", slug, "--add-topic", TOPIC], timeout=20)

    theme_key = cs.sanitize_theme_name(str(manifest.get("name") or repo_name))
    index = load_index()
    index.setdefault("themes", {})[theme_key] = {
        "slug": slug,
        "branch": "main",
        "version": str(manifest["version"]),
        "pushedAt": _now_iso(),
        "author": auth["login"],
        "kind": str(manifest.get("kind") or "pack"),
        "installedAt": _now_iso(),
        "owned": True,
        "htmlUrl": f"https://github.com/{slug}",
    }
    save_index(index)
    return {
        "ok": True,
        "slug": slug,
        "theme": theme_key,
        "version": str(manifest["version"]),
        "htmlUrl": f"https://github.com/{slug}",
        "topic": TOPIC if not args.private else "",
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
    slug = validate_slug(entry["slug"])
    pack_src = Path(args.pack).expanduser().resolve()
    next_ver = args.version or bump_version(str(entry.get("version") or "1.0.0"), args.bump)

    with tempfile.TemporaryDirectory(prefix="ii-curstore-upd-") as tmp:
        clone_dir = Path(tmp) / "repo"
        res = _run_gh(["repo", "clone", slug, str(clone_dir)], timeout=60)
        if res.returncode != 0:
            raise RuntimeError(f"Failed to clone {slug}: {(res.stderr or res.stdout).strip()}")
        # Clear old assets before staging updated pack.
        if (clone_dir / "assets").is_dir():
            shutil.rmtree(clone_dir / "assets")
        manifest = stage_publish_bundle(pack_src, clone_dir, version=next_ver)
        subprocess.run(["git", "add", "."], cwd=str(clone_dir), check=True, stdout=subprocess.DEVNULL)
        msg = args.notes or f"Update {manifest.get('title', name)} to v{next_ver}"
        commit = subprocess.run(["git", "commit", "-m", msg], cwd=str(clone_dir), capture_output=True, text=True)
        if commit.returncode == 0:
            push = subprocess.run(["git", "push"], cwd=str(clone_dir), capture_output=True, text=True)
            if push.returncode != 0:
                raise RuntimeError(f"git push failed: {(push.stderr or push.stdout).strip()}")

    entry["version"] = next_ver
    entry["pushedAt"] = _now_iso()
    save_index(index)
    return {"ok": True, "slug": slug, "theme": name, "version": next_ver}


def cmd_installed(_args: argparse.Namespace) -> dict:
    index = load_index()
    rows = []
    for name, info in sorted((index.get("themes") or {}).items()):
        row = dict(info)
        row["theme"] = name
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

    sub.add_parser("check-updates")

    p_upd = sub.add_parser("update")
    p_upd.add_argument("name")
    p_upd.add_argument("--out-dir", default="")

    p_pub = sub.add_parser("publish")
    p_pub.add_argument("--pack", required=True)
    p_pub.add_argument("--repo", required=True)
    p_pub.add_argument("--description", default="")
    p_pub.add_argument("--version", default="1.0.0")
    p_pub.add_argument("--private", action="store_true")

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
    except Exception as exc:
        print(json.dumps({"ok": False, "error": str(exc)}))
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
