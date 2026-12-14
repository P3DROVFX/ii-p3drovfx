#!/usr/bin/env python3
"""Build or refresh a local file-based QML module cache for standalone Settings.

Using QS_NO_FILE_VFS=1 with pre-generated qmldir files skips Quickshell's
138-module VFS scan on every open (~300 ms saved) and allows Qt's .qmlc
bytecode disk cache to kick in on subsequent launches (~540 ms total open).
"""

import hashlib
import os
import re
import shutil
import sys
import tempfile
from pathlib import Path

CACHE_VERSION = "3"
TYPE_FILE = re.compile(r"[A-Z][A-Za-z0-9_]*\.qml\Z")
MODULE_PART = re.compile(r"[A-Za-z_][A-Za-z0-9_]*\Z")
SINGLETON = re.compile(r"^\s*pragma\s+Singleton\b", re.M)
INTERNAL = re.compile(r"^\s*//@\s+pragma\s+Internal\s*$", re.M)
MODULE = re.compile(r"^\s*module\s+(\S+)", re.M)
MANAGED_ENV_PRAGMA = re.compile(
    r"^\s*//@\s+pragma\s+Env\s+(?:QML2_IMPORT_PATH|QS_NO_FILE_VFS|II_SETTINGS_SESSION_URL)=.*\n?",
    re.M,
)
MODULE_TREES = {"modules", "services"}
RUNTIME_LINKS = (
    "assets",
    "defaults",
    "translations",
    "scripts",
    "CONTRIBUTORS.json",
    ".active-branch",
    ".active-commit",
    ".active-fork",
)


def compute_fingerprint(src: Path) -> str:
    h = hashlib.sha256()
    h.update(f"v{CACHE_VERSION}\0".encode())
    h.update(str(src.resolve()).encode())
    h.update(b"\0")
    for name in ("settings.qml", "SettingsSession.qml", "GlobalStates.qml"):
        p = src / name
        if p.exists():
            st = p.stat()
            h.update(f"{name}:{st.st_mtime_ns}:{st.st_size}\n".encode())
    self_path = Path(__file__).resolve()
    if self_path.exists():
        st = self_path.stat()
        h.update(f"builder:{st.st_mtime_ns}:{st.st_size}\n".encode())
    for tree_name in sorted(MODULE_TREES):
        tree = (src / tree_name).resolve()
        if not tree.is_dir():
            continue
        for dirpath, dirnames, filenames in os.walk(tree):
            dirnames[:] = sorted(d for d in dirnames if not d.startswith("."))
            try:
                st = os.stat(dirpath)
                h.update(f"{dirpath}:{st.st_mtime_ns}\n".encode())
                # Editing an existing descriptor does not touch its parent.
                if "qmldir" in filenames:
                    st = os.stat(os.path.join(dirpath, "qmldir"))
                    h.update(f"qmldir:{st.st_mtime_ns}:{st.st_size}\n".encode())
            except OSError:
                pass
    return h.hexdigest()


def qml_descriptor(directory: Path, uri: str | None) -> str:
    desc = directory / "qmldir"
    if desc.is_file():
        text = desc.read_text(encoding="utf-8")
        if MODULE.search(text):
            return text
        return f"module {uri}\n{text}" if uri else text

    entries = [f"module {uri}"] if uri else []
    for file in sorted(directory.iterdir()):
        if not TYPE_FILE.fullmatch(file.name) or not file.is_file():
            continue
        text = file.read_text(encoding="utf-8", errors="ignore")
        if INTERNAL.search(text):
            entries.append(f"internal {file.stem} {file.name}")
        elif SINGLETON.search(text):
            entries.append(f"singleton {file.stem} 1.0 {file.name}")
        else:
            entries.append(f"{file.stem} 1.0 {file.name}")
    return "\n".join(entries) + "\n" if entries else ""


def project_modules(source: Path, target: Path, parts: tuple[str, ...] = ()) -> None:
    target.mkdir(parents=True, exist_ok=True)
    valid_uri = all(MODULE_PART.fullmatch(p) for p in parts)
    uri = ".".join(("qs", *parts)) if valid_uri else None
    qd = qml_descriptor(source, uri)
    if qd:
        (target / "qmldir").write_text(qd, encoding="utf-8")

    for entry in sorted(source.iterdir()):
        if entry.name.startswith(".") or entry.name == "qmldir":
            continue
        dest = target / entry.name
        real = entry.resolve()
        if real.is_dir() and (parts or entry.name in MODULE_TREES):
            project_modules(real, dest, (*parts, entry.name))
        else:
            dest.symlink_to(real, target_is_directory=real.is_dir())


def build_cache(src: Path, cache_dir: Path) -> Path:
    src = src.resolve(strict=True)
    cache_dir.parent.mkdir(parents=True, exist_ok=True)
    stamp_file = cache_dir / ".stamp"
    entry_file = cache_dir / "runtime" / "settings.qml"

    fp = compute_fingerprint(src)
    if entry_file.is_file() and stamp_file.is_file():
        if stamp_file.read_text(encoding="utf-8").strip() == fp:
            return entry_file

    inherited_raw = os.environ.get("QML2_IMPORT_PATH", "")
    qml_root_final = cache_dir / "qml"
    # Never inherit the shell's own local-qml tree (.ii-qml), which provides
    # the shell's GlobalStates and would shadow apps/settingsApp/GlobalStates.qml.
    inherited_parts = [
        p for p in inherited_raw.split(":")
        if p and p != str(qml_root_final) and Path(p).name != ".ii-qml"
    ]
    import_paths = ":".join((str(qml_root_final), *inherited_parts))

    stage = Path(tempfile.mkdtemp(prefix=".ii-settings-qml-", dir=cache_dir.parent))
    try:
        qml_root = stage / "qml"
        runtime = stage / "runtime"
        runtime.mkdir(parents=True)

        project_modules(src, qml_root / "qs")
        # Shared modules import scripts from the shell's apps/ by relative path.
        (qml_root / "qs" / "apps").symlink_to(src.parent, target_is_directory=True)
        (runtime / "qmldir").write_text("module IiSettingsBoot\n", encoding="utf-8")

        # Previews resolve QML via Quickshell.shellPath(), relative to the
        # boot file. Use the same generated descriptors as the session.
        for name in MODULE_TREES:
            (runtime / name).symlink_to(Path("..") / "qml" / "qs" / name, target_is_directory=True)

        for name in RUNTIME_LINKS:
            p = (src / name).resolve()
            if p.exists():
                (runtime / name).symlink_to(p, target_is_directory=p.is_dir())

        # settings.qml imports nothing from the module tree, so a copy of it
        # runs from runtime/ and is told where the session lives.
        # Strip any QML2_IMPORT_PATH pragma injected by build-local-qml.py into
        # apps/settingsApp/settings.qml, otherwise it would appear *after* ours
        # and overwrite QML2_IMPORT_PATH with an empty string.
        boot = MANAGED_ENV_PRAGMA.sub("", (src / "settings.qml").read_text(encoding="utf-8"))
        session_url = (qml_root_final / "qs" / "SettingsSession.qml").as_uri()
        (runtime / "settings.qml").write_text(
            f"""//@ pragma Env QML2_IMPORT_PATH={import_paths}
//@ pragma Env QS_NO_FILE_VFS=1
//@ pragma Env II_SETTINGS_SESSION_URL={session_url}
// Auto-generated by ensure-settings-qml-cache.py from apps/settingsApp/settings.qml.
{boot}""",
            encoding="utf-8",
        )
        (stage / ".stamp").write_text(fp + "\n", encoding="utf-8")
        (stage / ".version").write_text(CACHE_VERSION + "\n", encoding="utf-8")

        old_dir = None
        if cache_dir.exists():
            old_dir = Path(tempfile.mkdtemp(prefix=".ii-settings-old-", dir=cache_dir.parent))
            os.rmdir(old_dir)
            cache_dir.rename(old_dir)
        stage.rename(cache_dir)
        if old_dir is not None:
            shutil.rmtree(old_dir, ignore_errors=True)
    except Exception:
        shutil.rmtree(stage, ignore_errors=True)
        raise

    return entry_file


def main() -> int:
    repo_root = Path(__file__).resolve().parents[2]
    src = Path(sys.argv[1]) if len(sys.argv) > 1 else repo_root / "apps" / "settingsApp"
    default_cache = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache")) / "quickshell" / "ii-settings-qml"
    cache_dir = Path(sys.argv[2]) if len(sys.argv) > 2 else default_cache
    entry = build_cache(src, cache_dir)
    print(entry)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
