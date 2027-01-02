#!/usr/bin/env python3
"""Check that every QML file imports the module of each singleton it uses.

Usage: check_singleton_imports.py
A file that uses GlobalStates without `import qs` loads fine; the ReferenceError
only shows when that line runs, so a button just does nothing. Each shell root
(the ii dir, apps/, apps/settingsApp/) is its own `qs` module tree. Exit status 1
when any file misses an import.
"""
import os
import re
import sys

II = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../.."))
ROOTS = {".": ("apps", "tests", "scripts"), "apps": ("settingsApp", "gamesHub"), "apps/settingsApp": (), "apps/gamesHub": ()}

IMPORT_RE = re.compile(r'^[ \t]*import\s+(qs(?:\.\w+)*|"[^"]+")\s*(?:\d+\.\d+\s*)?(as\s+\w+)?', re.M)
QMLDIR_SINGLETON_RE = re.compile(r"^\s*singleton\s+(\w+)\s", re.M)
USE_RE = re.compile(r"(?<![\w.])([A-Z]\w*)\s*\??\.\w")
SHADOW_RE = re.compile(r"\b(?:id\s*:|property\s+[\w<>.]+|let|const|var|function|component)\s+(\w+)")
STRIP_RE = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\'|`(?:\\.|[^`\\])*`', re.S)


def blank(match):
    text = match.group(0)
    code = " ".join(re.findall(r"\$\{([^}]*)\}", text)) if text.startswith("`") else ""
    return code + "\n" * text.count("\n")


def walk(root, skip):
    for dirpath, dirnames, filenames in os.walk(os.path.join(II, root)):
        rel = os.path.relpath(dirpath, os.path.join(II, root))
        if rel == ".":
            dirnames[:] = [d for d in dirnames if d not in skip]
        dirnames[:] = [d for d in dirnames if not d.startswith(".")]
        yield rel, dirpath, filenames


def module_name(rel):
    return "qs" if rel == "." else "qs." + rel.replace(os.sep, ".")


def singletons(dirpath, filenames):
    qmldir = os.path.join(dirpath, "qmldir")
    if os.path.exists(qmldir):
        return set(QMLDIR_SINGLETON_RE.findall(open(qmldir, encoding="utf-8").read()))
    names = set()
    for name in filenames:
        if name.endswith(".qml"):
            with open(os.path.join(dirpath, name), encoding="utf-8", errors="replace") as f:
                if re.search(r"^pragma\s+Singleton\b", f.read(2000), re.M):
                    names.add(name[:-4])
    return names


def check_root(root, skip):
    owners = {}
    files = []
    for rel, dirpath, filenames in walk(root, skip):
        for name in singletons(dirpath, filenames):
            owners.setdefault(name, set()).add(module_name(rel))
        files += [(rel, os.path.join(dirpath, f)) for f in filenames if f.endswith(".qml")]

    misses = []
    for rel, path in files:
        src = open(path, encoding="utf-8", errors="replace").read()
        visible = {module_name(rel)}
        aliases = set()
        for spec, alias in IMPORT_RE.findall(src):
            if alias:
                aliases.add(alias.split()[1])
                continue
            if spec.startswith('"'):
                target = os.path.normpath(os.path.join(rel, spec.strip('"')))
                visible.add(module_name(target))
            else:
                visible.add(spec)
        body = STRIP_RE.sub(blank, IMPORT_RE.sub(blank, src))
        shadowed = set(SHADOW_RE.findall(body)) | aliases
        reported = set()
        for m in USE_RE.finditer(body):
            name = m.group(1)
            modules = owners.get(name)
            if not modules or name in shadowed or name in reported or modules & visible:
                continue
            reported.add(name)
            line = body.count("\n", 0, m.start()) + 1
            misses.append(f"{os.path.relpath(path, II)}:{line}: {name} needs import {' or '.join(sorted(modules))}")
    return misses


misses = [m for root, skip in ROOTS.items() for m in check_root(root, skip)]
print("\n".join(misses) if misses else "OK: every used singleton is imported")
sys.exit(1 if misses else 0)
