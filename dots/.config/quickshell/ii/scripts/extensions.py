#!/usr/bin/env python3
"""Install, update and remove shell extensions for ExtensionManager.qml.

  install <url|user/repo|path> <extensions_dir> <configs_dir>
  update  <id> <extensions_dir>
  read    <path>
  cleanup <path>
  remove  <path> <extensions_dir> <run_cleanup: 0|1>
  discover <cache_file>

Prints one JSON object: {"status": "ok", ...} or {"status": "error", "error": "..."}.
Installing or updating never runs code from the extension; only its declared
`cleanup` command runs, when an enabled extension is turned off or removed.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor

API_VERSION = 1
MANIFEST = "extension.json"
ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9_-]*$")
FILE_KEYS = ("service", "config", "settings")
CLEANUP_TIMEOUT = 60
TOPIC = "ii-extension"
DISCOVER_MAX_AGE = 3600
SEARCH_URL = f"https://api.github.com/search/repositories?q=topic:{TOPIC}+archived:false&sort=stars&per_page=100"
VERIFIED_URL = "https://raw.githubusercontent.com/P3DROVFX/ii-p3drovfx/dev/.github/verified-extensions.json"


class ExtensionError(Exception):
    pass


def git(*args, cwd=None):
    env = dict(os.environ, GIT_TERMINAL_PROMPT="0")
    try:
        done = subprocess.run(["git", *args], cwd=cwd, env=env, capture_output=True, text=True, timeout=120)
    except subprocess.TimeoutExpired:
        raise ExtensionError(f"git {args[0]} timed out")
    except FileNotFoundError:
        raise ExtensionError("git is not installed")
    if done.returncode != 0:
        raise ExtensionError(done.stderr.strip() or f"git {args[0]} failed")
    return done.stdout.strip()


def inside(base, relative):
    """Absolute path of an extension-relative one, refusing anything outside the folder."""
    base = os.path.realpath(base)
    full = os.path.realpath(os.path.join(base, relative))
    if os.path.isabs(relative) or os.path.commonpath([base, full]) != base:
        raise ExtensionError(f"Path leaves the extension folder: {relative}")
    return full


def read_manifest(path, fallback_id):
    try:
        with open(os.path.join(path, MANIFEST), encoding="utf-8") as f:
            manifest = json.load(f)
    except FileNotFoundError:
        raise ExtensionError(f"{MANIFEST} not found at the root of the extension")
    except (ValueError, OSError) as e:
        raise ExtensionError(f"{MANIFEST} is not valid: {e}")
    if not isinstance(manifest, dict):
        raise ExtensionError(f"{MANIFEST} must hold an object")

    if manifest.get("api") != API_VERSION:
        raise ExtensionError(f"Extension needs API {manifest.get('api')}, this shell provides {API_VERSION}")
    if not isinstance(manifest.get("name"), str) or not manifest["name"].strip():
        raise ExtensionError(f"{MANIFEST} is missing: name")
    manifest.setdefault("id", fallback_id)
    if not isinstance(manifest["id"], str) or not ID_RE.match(manifest["id"]):
        raise ExtensionError(f"Invalid extension id: {manifest['id']}")

    for key in FILE_KEYS:
        value = manifest.get(key)
        if value is None:
            continue
        if not isinstance(value, str) or not os.path.isfile(inside(path, value)):
            raise ExtensionError(f"{key} file not found: {value}")
    if not manifest.get("service") and not manifest.get("settings"):
        raise ExtensionError(f"{MANIFEST} needs a service, a settings page, or both")
    translations = manifest.get("translations")
    if translations is not None and (not isinstance(translations, str) or not os.path.isdir(inside(path, translations))):
        raise ExtensionError(f"translations folder not found: {translations}")
    cleanup = manifest.get("cleanup")
    if cleanup is not None and not (isinstance(cleanup, list) and cleanup and all(isinstance(c, str) for c in cleanup)):
        raise ExtensionError("cleanup must be a list of strings")
    return manifest


def result(path, manifest, is_local, commit=""):
    return {"id": manifest["id"], "path": path, "isLocal": is_local, "commit": commit, "manifest": manifest}


def install(source, extensions_dir, configs_dir):
    source = source.strip()
    os.makedirs(extensions_dir, exist_ok=True)
    os.makedirs(configs_dir, exist_ok=True)

    if source.startswith(("/", "~/", "file://")):
        path = os.path.realpath(os.path.expanduser(source.removeprefix("file://")))
        if not os.path.isdir(path):
            raise ExtensionError(f"Folder not found: {path}")
        return result(path, read_manifest(path, os.path.basename(path)), True)

    if re.match(r"^[\w.-]+/[\w.-]+$", source):
        source = f"https://github.com/{source}"
    if not source.startswith(("https://", "git@")):
        raise ExtensionError("Use a GitHub URL, user/repo, or the path of a local folder")
    name = re.sub(r"\.git$", "", source.rstrip("/")).split("/")[-1]

    # Cloned aside, so a repository that is not an extension never reaches its final place.
    staging = tempfile.mkdtemp(prefix=".install-", dir=extensions_dir)
    try:
        clone = os.path.join(staging, "clone")
        git("clone", "--depth", "1", "--", source, clone)
        manifest = read_manifest(clone, name)
        target = os.path.join(extensions_dir, manifest["id"])
        if os.path.lexists(target):
            raise ExtensionError(f"{manifest['id']} is already installed")
        commit = git("rev-parse", "HEAD", cwd=clone)
        os.rename(clone, target)
    finally:
        shutil.rmtree(staging, ignore_errors=True)
    return {**result(target, manifest, False, commit), "repoUrl": source}


def update(ext_id, extensions_dir):
    if not ID_RE.match(ext_id):
        raise ExtensionError(f"Invalid extension id: {ext_id}")
    path = os.path.join(extensions_dir, ext_id)
    if git("status", "--porcelain", "--untracked-files=no", cwd=path):
        raise ExtensionError("The installed copy has local changes; not updating over them")
    before = git("rev-parse", "HEAD", cwd=path)
    git("fetch", "--depth", "1", "origin", "HEAD", cwd=path)
    git("reset", "--hard", "FETCH_HEAD", cwd=path)
    try:
        manifest = read_manifest(path, ext_id)
        if manifest["id"] != ext_id:
            raise ExtensionError(f"The new version changed its id to {manifest['id']}")
    except ExtensionError:
        git("reset", "--hard", before, cwd=path)
        raise
    after = git("rev-parse", "HEAD", cwd=path)
    return {**result(path, manifest, False, after), "changed": after != before}


def cleanup(path):
    command = read_manifest(path, os.path.basename(path)).get("cleanup")
    if not command:
        return {}
    try:
        done = subprocess.run(command, cwd=path, stdin=subprocess.DEVNULL, capture_output=True, text=True,
                              timeout=CLEANUP_TIMEOUT)
    except (OSError, subprocess.TimeoutExpired) as e:
        raise ExtensionError(f"Cleanup failed: {e}")
    if done.returncode != 0:
        raise ExtensionError(f"Cleanup failed: {done.stderr.strip()[-300:] or done.returncode}")
    return {}


def remove(path, extensions_dir, run_cleanup):
    warning = ""
    if run_cleanup:
        try:
            cleanup(path)
        except ExtensionError as e:
            warning = str(e)
    # Only a clone made by install() is ours to delete; a local folder is the author's.
    if os.path.dirname(os.path.realpath(path)) == os.path.realpath(extensions_dir):
        shutil.rmtree(path, ignore_errors=True)
    return {"warning": warning}


def fetch_json(url, limit=4 * 1024 * 1024):
    request = urllib.request.Request(url, headers={"User-Agent": "ii-shell"})
    with urllib.request.urlopen(request, timeout=10) as response:
        return json.loads(response.read(limit))


def plain(value, limit):
    """Text from a stranger's repository: one line, short, and never markup."""
    return " ".join(re.sub(r"[<>]", "", value).split())[:limit] if isinstance(value, str) else ""


def candidate(repo, verified):
    """What the page shows for one repository, or None when this shell could not install it."""
    try:
        full_name = repo["full_name"]
        if not re.match(r"^[\w.-]+/[\w.-]+$", full_name):
            return None
        manifest = fetch_json(f"https://raw.githubusercontent.com/{full_name}/HEAD/{MANIFEST}", 64 * 1024)
        ext_id = manifest.get("id", full_name.split("/")[1])
        name = plain(manifest.get("name"), 60)
        if manifest.get("api") != API_VERSION or not name or not ID_RE.match(ext_id):
            return None
        icon = manifest.get("icon")
        return {
            "id": ext_id,
            "repo": full_name,
            "name": name,
            "description": plain(manifest.get("description"), 200) or plain(repo.get("description"), 200),
            "icon": icon if isinstance(icon, str) and re.match(r"^[a-z0-9_]+$", icon) else "extension",
            "stars": int(repo.get("stargazers_count") or 0),
            "verified": full_name.lower() in verified,
        }
    except (OSError, ValueError, KeyError, TypeError, AttributeError):
        return None


def discover(cache_file):
    """Repositories with the topic whose manifest this shell understands, verified ones first."""
    cached = None
    try:
        with open(cache_file, encoding="utf-8") as f:
            cached = json.load(f)["extensions"]
        if 0 <= time.time() - os.path.getmtime(cache_file) < DISCOVER_MAX_AGE:
            return {"extensions": cached}
    except (OSError, ValueError, KeyError, TypeError):
        pass

    try:
        repos = fetch_json(SEARCH_URL)["items"]
    except (OSError, ValueError, KeyError, TypeError) as e:
        if cached is not None:
            return {"extensions": cached}
        raise ExtensionError(f"Could not reach GitHub: {e}")
    try:
        verified = {name.lower() for name in fetch_json(VERIFIED_URL)}
    except (OSError, ValueError, TypeError, AttributeError):
        verified = set()
    with ThreadPoolExecutor(max_workers=8) as pool:
        found = [entry for entry in pool.map(lambda repo: candidate(repo, verified), repos) if entry]
    found.sort(key=lambda entry: not entry["verified"])

    os.makedirs(os.path.dirname(cache_file), exist_ok=True)
    with open(cache_file + ".tmp", "w", encoding="utf-8") as f:
        json.dump({"extensions": found}, f)
    os.replace(cache_file + ".tmp", cache_file)
    return {"extensions": found}


def main(argv):
    commands = {
        "install": (install, 3),
        "update": (update, 2),
        "read": (lambda p: result(p, read_manifest(p, os.path.basename(p)), True), 1),
        "cleanup": (cleanup, 1),
        "discover": (discover, 1),
        "remove": (lambda p, d, c: remove(p, d, c == "1"), 3),
    }
    command = commands.get(argv[0]) if argv else None
    if not command or len(argv) - 1 != command[1]:
        out = {"status": "error", "error": "Unknown command"}
    else:
        try:
            out = {"status": "ok", **command[0](*argv[1:])}
        except (ExtensionError, OSError) as e:
            out = {"status": "error", "error": str(e)}
    print(json.dumps(out))
    return 0 if out["status"] == "ok" else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
