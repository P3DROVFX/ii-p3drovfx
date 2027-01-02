#!/usr/bin/env python3
"""Build a named Quickshell ii profile backed by standard file-based QML modules."""

import argparse
import json
import os
import re
import shutil
import tempfile
from pathlib import Path


TYPE_FILE = re.compile(r"[A-Z][A-Za-z0-9_]*\.qml\Z")
MODULE_PART = re.compile(r"[A-Za-z_][A-Za-z0-9_]*\Z")
SINGLETON = re.compile(r"^\s*pragma\s+Singleton\b", re.M)
INTERNAL = re.compile(r"^\s*//@\s+pragma\s+Internal\s*$", re.M)
MODULE = re.compile(r"^\s*module\s+(\S+)", re.M)
MODULE_TREES = {"modules", "panelFamilies", "services"}
RUNTIME_DOTFILES = {".env", ".active-remote", ".active-branch", ".active-fork", ".active-commit", ".active-local"}
LOCAL_ENTRIES = {"shell.qml", "gameMode.qml", "gamesHub.qml", "killDialog.qml", "memoryShell.qml"}


def qml_descriptor(source, uri):
    descriptor = source / "qmldir"
    if descriptor.is_file():
        text = descriptor.read_text(encoding="utf-8")
        module = MODULE.search(text)
        if module:
            return text
        return f"module {uri}\n{text}" if uri else text

    entries = [f"module {uri}"] if uri else []
    for file in sorted(source.iterdir()):
        if not TYPE_FILE.fullmatch(file.name) or not file.is_file():
            continue
        text = file.read_text(encoding="utf-8")
        if INTERNAL.search(text):
            entries.append(f"internal {file.stem} {file.name}")
        elif SINGLETON.search(text):
            entries.append(f"singleton {file.stem} 1.0 {file.name}")
        else:
            entries.append(f"{file.stem} 1.0 {file.name}")
    return "\n".join(entries) + "\n" if entries else ""


def link_entry(target, entry, relocatable):
    path = os.path.relpath(entry, start=target.parent) if relocatable else entry
    target.symlink_to(path, target_is_directory=entry.is_dir())


def project_modules(source, target, relocatable, parts=()):
    target.mkdir()
    valid_uri = all(MODULE_PART.fullmatch(part) for part in parts)
    uri = ".".join(("qs", *parts)) if valid_uri else None
    qmldir = qml_descriptor(source, uri)
    if qmldir:
        (target / "qmldir").write_text(qmldir, encoding="utf-8")
    for entry in sorted(source.iterdir()):
        if entry.name.startswith(".") or entry.name == "qmldir":
            continue
        dest = target / entry.name
        if entry.is_dir() and not entry.is_symlink() and (parts or entry.name in MODULE_TREES):
            project_modules(entry, dest, relocatable, (*parts, entry.name))
        else:
            link_entry(dest, entry, relocatable)


def write_entry(source, runtime, modules, module_path, import_paths):
    text = source.read_text(encoding="utf-8")
    pragmas = "\n".join(line for line in text.splitlines() if line.startswith("//@ pragma "))
    name = f"{source.stem}Session.qml"
    session, count = re.subn(r"^ShellRoot\s*\{", "Scope {", text, count=1, flags=re.M)
    if source.name == "shell.qml" and count != 1:
        raise ValueError("shell.qml must have a ShellRoot entry point")
    (modules / name).write_text(session, encoding="utf-8")
    entry_url = (module_path / "qs" / name).as_uri()
    (runtime / source.name).write_text(
        f"""{pragmas}
//@ pragma Env QML2_IMPORT_PATH={import_paths}
//@ pragma Env QS_NO_FILE_VFS=1
// The external modules are rebuilt by build-local-qml.py.
import Quickshell

ShellRoot {{
    LazyLoader {{
        source: {json.dumps(entry_url)}
        active: source !== ""
    }}
}}
""",
        encoding="utf-8",
    )


def project_apps(source, target, inherited, relocatable):
    target.mkdir()
    for entry in source.iterdir():
        dest = target / entry.name
        if entry.suffix == ".qml" and entry.name[0].islower() and entry.is_file():
            text = entry.read_text(encoding="utf-8")
            # The standalone apps have their own qs module and GlobalStates.
            dest.write_text(f"//@ pragma Env QML2_IMPORT_PATH={inherited}\n{text}", encoding="utf-8")
        elif entry.name == "settingsApp" and entry.is_dir():
            project_apps(entry, dest, inherited, relocatable)
        else:
            link_entry(dest, entry, relocatable)


def build_profile(source, output, install_root=None):
    source = source.resolve(strict=True)
    output = output.parent.resolve() / output.name
    if output.exists() or output.is_symlink():
        raise FileExistsError(f"output already exists: {output}")
    if output.is_relative_to(source):
        raise ValueError("the output must be outside the source configuration")

    module_path = install_root.absolute() / ".ii-qml" if install_root else output / "qml"
    if ":" in str(module_path) or "\n" in str(module_path):
        raise ValueError("the output path cannot contain a colon or newline")
    inherited_value = os.environ.get("QML2_IMPORT_PATH", "")
    if "\n" in inherited_value or "\r" in inherited_value:
        raise ValueError("QML2_IMPORT_PATH cannot contain a newline")
    # Settings runs the updater with the currently deployed profile's environment.
    # The installed path is stable, so remove it before restoring the app import path.
    paths = [path for path in inherited_value.split(":") if path and path != str(module_path)]
    inherited = ":".join(paths)
    import_paths = ":".join((str(module_path), *paths))
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=".ii-local-qml-", dir=output.parent) as temp:
        stage = Path(temp) / "profile"
        if install_root:
            runtime = stage
            snapshot = stage / ".ii-source"
            shutil.copytree(source, snapshot, symlinks=True)
            source = snapshot
            modules = stage / ".ii-qml"
        else:
            runtime = stage / "quickshell" / "ii"
            modules = stage / "qml"
        runtime.mkdir(parents=True, exist_ok=True)
        modules.mkdir()
        relocatable = install_root is not None
        project_modules(source, modules / "qs", relocatable)
        (runtime / ".ii-local-qml").touch()
        # Avoid synthesizing an empty qs module for the bootstrap. In particular,
        # quickshell-ii-git registers synthesized URIs ahead of local resolution.
        (runtime / "qmldir").write_text("module IiBoot\n", encoding="utf-8")
        for entry in sorted(source.iterdir()):
            if entry.name.startswith(".") and entry.name not in RUNTIME_DOTFILES:
                continue
            if entry.name == "qmldir" or TYPE_FILE.fullmatch(entry.name):
                continue
            if entry.name in LOCAL_ENTRIES:
                write_entry(entry, runtime, modules / "qs", module_path, import_paths)
                continue
            if entry.name == "apps" and entry.is_dir():
                project_apps(entry, runtime / "apps", inherited, relocatable)
                continue
            target = modules / "qs" / entry.name if entry.name in MODULE_TREES else entry
            if not install_root and entry.name in MODULE_TREES:
                target = module_path / "qs" / entry.name
            link_entry(runtime / entry.name, target, relocatable)
        stage.rename(output)
    return output if install_root else output / "quickshell" / "ii"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=Path(__file__).resolve().parents[2])
    parser.add_argument("--output", required=True, type=Path, help="new directory for the generated profile")
    parser.add_argument("--install-root", type=Path, help="final ii path for a self-contained staged install")
    args = parser.parse_args()
    try:
        print(build_profile(args.source, args.output, args.install_root))
    except (OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")


if __name__ == "__main__":
    main()
