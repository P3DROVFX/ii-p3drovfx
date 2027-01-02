#!/usr/bin/env python3
"""Every component can be found by an unpatched Quickshell.

Our build serves the config as file:// URLs, so Qt also finds a component by looking in the
folder of the file that uses it. Stock Quickshell serves it as qs: URLs, where only a qmldir
counts: the one written by hand in the folder, or the one its scanner makes up for folders it
reaches through `import` lines from the entry point. A folder that is only opened by a Loader
has none, and a hand-written one hides whatever it does not list. Both open here and fail with
"X is not a type" for everybody else.

This walks the config with the rules of QmlScanner (src/core/scan.cpp) and reports the uses
that would fail. Exit code 1 when there are any.
"""

import os
import re
import sys
from functools import lru_cache
from pathlib import Path

CONFIG = Path(__file__).resolve().parents[2]
# Folders of the files given to `qs -p`: each is the root of its own `qs` module.
ROOTS = ("", "apps", "apps/settingsApp", "apps/gamesHub")
# Lists of addresses that many files read and only these entry points open.
OPENED_BY = {
    "SettingsPageRegistry": {"shell.qml", "memoryShell.qml", "settings.qml"},
    "BarWidgetRegistry": {"shell.qml", "memoryShell.qml", "settings.qml"},
    "SearchPanelRegistry": {"shell.qml", "memoryShell.qml"},
}
SKIP = {"tests", "scripts", "build", "docs", "node_modules", "__pycache__", ".git"}
STRIP = re.compile(r"/\*.*?\*/|//[^\n]*|\"(?:\\.|[^\"\\\n])*\"|'(?:\\.|[^'\\\n])*'", re.S)


@lru_cache(None)
def raw(path):
    try:
        return Path(path).read_text(encoding="utf-8")
    except OSError:
        return ""


@lru_cache(None)
def words(path):
    """Names used as types: not members (`a.Name`), keys, strings or comments."""
    code = STRIP.sub(lambda m: '""' if m[0][0] in "\"'" else " ", raw(path))
    code = re.sub(r"^\s*(import|pragma)\b.*$", "", code, flags=re.M)
    own = set(re.findall(r"\bcomponent\s+([A-Z]\w*)\s*:", code))
    used = set(re.findall(r"(?<![\w.$])([A-Z]\w*)\s*(?=\{|\.)", code))
    used |= set(re.findall(r"\bcomponent\s+\w+\s*:\s*([A-Z]\w*)", code))
    used |= set(re.findall(r"\bproperty\s+([A-Z]\w*)\s+\w", code))
    used |= set(re.findall(r"\b(?:as|instanceof)\s+([A-Z]\w*)", code))
    return used - own


@lru_cache(None)
def imports(path):
    """(kind, target) of the import lines the scanner reads: those before the first brace."""
    found = []
    for line in raw(path).splitlines():
        line = line.strip()
        if line.startswith("import"):
            module = re.search(r" qs\.([A-Za-z0-9_.]+)", line)
            quoted = re.search(r'"([^"]+)"', line)
            alias = " as " in line
            if module:
                found.append(("module", module[1].replace(".", "/"), alias))
            elif quoted:
                found.append(("path", quoted[1], alias))
        elif "{" in line:
            break
    return found


@lru_cache(None)
def components(folder):
    try:
        names = os.listdir(folder)
    except OSError:
        return {}
    return {n[:-4]: os.path.join(folder, n) for n in names if n[0].isupper() and n.endswith(".qml")}


@lru_cache(None)
def listed(folder):
    """Types of a hand-written qmldir, or None without one."""
    file = os.path.join(folder, "qmldir")
    if not os.path.isfile(file):
        return None
    names = set()
    for line in raw(file).splitlines():
        parts = [p for p in line.split("#")[0].split() if p not in ("singleton", "internal")]
        if len(parts) >= 2 and parts[-1].endswith((".qml", ".js", ".mjs")):
            names.add(parts[0])
    return names


def target(root, file, kind, name):
    if name.startswith("root:"):
        return os.path.normpath(os.path.join(root, name[5:].lstrip("/")))
    return os.path.normpath(os.path.join(root if kind == "module" else os.path.dirname(file), name))


def files_of(root):
    others = {os.path.join(CONFIG, r) for r in ROOTS if r} - {root}
    for folder, subs, names in os.walk(root, followlinks=True):
        subs[:] = [s for s in subs if s not in SKIP and os.path.join(folder, s) not in others]
        for name in names:
            if name.endswith(".qml"):
                yield os.path.join(folder, name)


def entries(root):
    """The files given to `qs -p`: lower case, so the scanner starts there and nowhere else."""
    return sorted(os.path.join(root, n) for n in os.listdir(root) if n.endswith(".qml") and n[0].islower())


def scan(root, entry):
    """Folders that get a synthesized qmldir (or have one), by the path they were reached with."""
    reached, canonical, todo = set(), set(), [root]

    def follow(file):
        for kind, name, _ in imports(file):
            path = target(root, file, kind, name)
            if os.path.isdir(path):
                todo.append(path)

    follow(entry)
    while todo:
        folder = todo.pop()
        real = os.path.realpath(folder)
        if real in canonical:
            continue
        canonical.add(real)
        reached.add(folder)
        for file in components(folder).values():
            follow(file)
    return reached


@lru_cache(None)
def strings(path):
    """Addresses in the file, and the beginnings of those it puts together (`"pages/" + name + ".qml"`)."""
    code = re.sub(r"/\*.*?\*/|(?<!:)//[^\n]*", " ", raw(path), flags=re.S)
    whole = set(re.findall(r"[\"'`/]([\w./-]*\w)\.qml\b", code))
    joined = re.search(r"[\"'`}]\.qml\b", code)
    return whole, set(re.findall(r"[\"'`]([\w.-]+/[\w./-]*?)(?=[\"'`]|\$\{)", code)) if joined else set()


def check(root, entry, by_name):
    """Follows what the entry point can open: by type, by address and by a page's name."""
    reached = scan(root, entry)
    problems, seen, todo = {}, set(), [entry]

    def known(folder):
        by_hand = listed(folder)
        if by_hand is not None:
            return by_hand
        return set(components(folder)) if folder in reached else set()

    while todo:
        file = todo.pop()
        if file in seen:
            continue
        seen.add(file)
        here = os.path.dirname(file)
        visible = set(known(here))
        candidates = dict(components(here))
        everything = dict(components(root))
        for kind, name, alias in imports(file):
            path = target(root, file, kind, name)
            if not os.path.isdir(path):
                continue
            everything.update(components(path))
            by_hand = listed(path)
            for line in raw(os.path.join(path, "qmldir")).splitlines() if by_hand else ():
                parts = line.split()
                if parts and parts[-1].endswith(".qml") and len(parts) > 1:
                    everything[parts[1] if parts[0] in ("singleton", "internal") else parts[0]] = \
                        os.path.normpath(os.path.join(path, parts[-1]))
            if kind == "module" and by_hand is None and path not in reached:
                problems.setdefault((path, "module"), set()).add((file, "qs." + name.replace("/", ".")))
            if not alias:
                visible |= known(path)
                if kind == "path":
                    candidates.update(components(path))
        everything.update(candidates)
        used = words(file)
        todo += [everything[n] for n in used if n in everything]
        # With an alias: `import "x" as X` … X.Name
        for n in re.findall(r"\b[A-Z]\w*\.([A-Z]\w*)\s*\{", raw(file)):
            if n in everything:
                todo.append(everything[n])
        addresses, starts = strings(file)
        opened_by = OPENED_BY.get(os.path.basename(file)[:-4])
        if opened_by and os.path.basename(entry) not in opened_by:
            addresses = starts = ()
        for address in addresses:
            # Another app (lower case) is opened in a process of its own.
            if os.path.basename(address)[0].isupper():
                tail = "/" + address.lstrip("./")
                near = [os.path.normpath(os.path.join(base, address + ".qml")) for base in (here, root)]
                todo += [f for f in near if os.path.isfile(f)][:1] or \
                    [f for f in by_name.get(os.path.basename(address), ()) if f[:-4].endswith(tail)]
        for start in starts:
            for base in (here, root):
                path = os.path.normpath(os.path.join(base, start)) + ("/" if start.endswith("/") else "")
                folder, prefix = os.path.split(path)
                todo += [f for n, f in components(folder).items() if n.startswith(prefix)]
        for name in (used & set(candidates)) - visible - {os.path.basename(file)[:-4]}:
            home = os.path.dirname(candidates[name])
            problems.setdefault((home, "unlisted" if listed(home) is not None else "unreached"), set()).add((file, name))
    return problems, seen


def main():
    found, opened = {}, 0
    for rel in ROOTS:
        root = os.path.join(CONFIG, rel) if rel else str(CONFIG)
        if not os.path.isdir(root):
            continue
        by_name = {}
        for file in files_of(root):
            by_name.setdefault(os.path.basename(file)[:-4], []).append(file)
        for entry in entries(root):
            problems, seen = check(root, entry, by_name)
            opened += len(seen)
            for (home, why), uses in problems.items():
                for file, name in uses:
                    found.setdefault((os.path.relpath(home, CONFIG), why), {}).setdefault(
                        (os.path.relpath(file, CONFIG), name), set()).add(os.path.relpath(entry, CONFIG))
    for (home, why), uses in sorted(found.items()):
        print({
            "unlisted": f"FAIL {home}/qmldir does not list:",
            "unreached": f"FAIL {home}/ is only opened by address: import it from the file that opens it, or give it a qmldir:",
            "module": f"FAIL {home}/ is imported only from files the scanner never sees:",
        }[why])
        for (file, name), by in sorted(uses.items()):
            print(f"       {name}  used by {file}  ({', '.join(sorted(by))})")
    if found:
        print(f"{sum(map(len, found.values()))} uses in {len(found)} folders would fail on stock Quickshell")
        return 1
    print(f"stock Quickshell OK ({opened} files followed)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
