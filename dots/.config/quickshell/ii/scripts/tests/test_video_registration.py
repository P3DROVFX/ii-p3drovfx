#!/usr/bin/env python3
"""Static and parse-gate tests for ii Video icon and shell-side registration.

Set II_STAGE to test staged copies under ~/.cache/ii-video-work/stage/ instead
of the live shell files.
"""
from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
STAGE_ROOT = Path(os.environ.get("II_STAGE", "") or REPO_ROOT)

REQUIRED_KEYWORDS = [
    "video", "videos", "vídeo", "player", "filme", "filmes",
    "movie", "movies", "mpv", "watch", "assistir", "série", "reprodutor",
]

STAGED_FILES = [
    "GlobalStates.qml",
    "modules/common/Config.qml",
    "modules/common/ShellActionRegistry.qml",
    "modules/settings/configs/OverlaysConfig.qml",
    "modules/settings/configs/hyprland/HyprShortcutsPage.qml",
    "modules/welcome/WelcomeShellAppsPage.qml",
    "apps/settingsApp/GlobalStates.qml",
    "apps/modules/common/Config.qml",
]


def read_target(rel: str) -> str:
    p = STAGE_ROOT / rel
    assert p.is_file(), f"Missing file: {p}"
    return p.read_text(encoding="utf-8")


def check_icons() -> list[str]:
    errs = []
    sym = REPO_ROOT / "assets/icons/ii-video-symbolic.svg"
    logo = REPO_ROOT / "assets/icons/ii-video.svg"
    for p in (sym, logo):
        if not p.is_file():
            errs.append(f"Missing icon: {p}")
    if sym.is_file():
        txt = sym.read_text(encoding="utf-8")
        if 'viewBox="0 0 256 256"' not in txt:
            errs.append("ii-video-symbolic.svg missing 256 viewBox")
        if 'fill-rule="evenodd"' not in txt:
            errs.append("ii-video-symbolic.svg missing evenodd fill-rule")
        if len(re.findall(r"<path\b", txt)) != 1:
            errs.append("ii-video-symbolic.svg must contain exactly one <path>")
    if logo.is_file():
        txt = logo.read_text(encoding="utf-8")
        if 'viewBox="0 0 256 256"' not in txt:
            errs.append("ii-video.svg missing 256 viewBox")

    render_script = REPO_ROOT / "scripts/video/render_icon.py"
    if not render_script.is_file():
        errs.append(f"Missing script: {render_script}")
    else:
        with tempfile.TemporaryDirectory() as td:
            env = dict(os.environ)
            env["HOME"] = td
            env["XDG_STATE_HOME"] = os.path.join(td, ".local/state")
            env["XDG_DATA_HOME"] = os.path.join(td, ".local/share")
            proc = subprocess.run(
                [sys.executable, str(render_script), "--default", "--dry"],
                env=env, capture_output=True, text=True, timeout=15,
            )
            if proc.returncode != 0:
                errs.append(f"render_icon.py --dry failed: {proc.stderr or proc.stdout}")
            else:
                data = json.loads(proc.stdout)
                if not (data.get("ok") and data.get("dry")):
                    errs.append(f"Unexpected render_icon.py --dry output: {data}")
            if any(Path(td).rglob("*")):
                errs.append("render_icon.py --dry wrote files into temporary HOME")
    return errs


def check_registrations() -> list[str]:
    errs = []

    cfg = read_target("modules/common/Config.qml")
    if not re.search(r"property JsonObject videoApp:\s*JsonObject\s*\{[^}]*property bool enable:\s*true[^}]*property bool openFloating:\s*true", cfg, re.S):
        errs.append("Config.qml missing videoApp { enable: true, openFloating: true }")
    if not re.search(r'property string video:\s*""', cfg):
        errs.append("Config.qml missing appIcons.video")

    gs = read_target("GlobalStates.qml")
    for pat, msg in [
        (r'function openVideoApp\(path = ""\):\s*void', "GlobalStates.qml missing openVideoApp(path = \"\")"),
        (r'scripts/video/launch\.sh', "GlobalStates.qml openVideoApp missing scripts/video/launch.sh"),
        (r'target:\s*"video"', "GlobalStates.qml missing IpcHandler target \"video\""),
        (r'name:\s*"videoOpen"', "GlobalStates.qml missing GlobalShortcut \"videoOpen\""),
    ]:
        if not re.search(pat, gs):
            errs.append(msg)
    ipc_m = re.search(r'IpcHandler\s*\{\s*target:\s*"video"(.*?)\n    \}', gs, re.S)
    if ipc_m:
        body = ipc_m.group(1)
        for fn in ("function open()", "function openPath(path: string)", "function quit()"):
            if fn not in body:
                errs.append(f"GlobalStates.qml video IpcHandler missing {fn}")
    else:
        errs.append("GlobalStates.qml could not parse video IpcHandler block")

    sgs = read_target("apps/settingsApp/GlobalStates.qml")
    if not re.search(r'function openVideoApp\(path = ""\):\s*void', sgs):
        errs.append("apps/settingsApp/GlobalStates.qml missing openVideoApp")
    if '["video", "openPath", target]' not in sgs or '["video", "open"]' not in sgs:
        errs.append("apps/settingsApp/GlobalStates.qml openVideoApp does not forward video IPC")

    reg = read_target("modules/common/ShellActionRegistry.qml")
    for pat, msg in [
        (r'id:\s*"video"', "ShellActionRegistry.qml missing action id \"video\""),
        (r'name:\s*"Video"', "ShellActionRegistry.qml missing name \"Video\""),
        (r'icon:\s*"movie"', "ShellActionRegistry.qml missing icon \"movie\""),
        (r'ii-video\.png', "ShellActionRegistry.qml missing ii-video.png logo"),
        (r'ii-video-symbolic\.svg', "ShellActionRegistry.qml missing ii-video-symbolic.svg fallback"),
        (r'appIds:\s*\[[^\]]*"video"[^\]]*\]', "ShellActionRegistry.qml appIds missing \"video\""),
        (r'actionId === "video"', "ShellActionRegistry.qml trigger missing video dispatch"),
        (r'GlobalStates\.openVideoApp\(""\);', "ShellActionRegistry.qml trigger missing openVideoApp"),
    ]:
        if not re.search(pat, reg):
            errs.append(msg)
    kw_m = re.search(r"video:\s*\[([^\]]+)\]", reg)
    if not kw_m:
        errs.append("ShellActionRegistry.qml missing video keywords")
    else:
        kw_txt = kw_m.group(1)
        for kw in REQUIRED_KEYWORDS:
            if f'"{kw}"' not in kw_txt:
                errs.append(f"ShellActionRegistry.qml missing keyword: {kw}")

    ov = read_target("modules/settings/configs/OverlaysConfig.qml")
    for pat, msg in [
        (r"id:\s*videoCard", "OverlaysConfig.qml missing videoCard"),
        (r"shelf\.gallery,\s*shelf\.video", "OverlaysConfig.qml allCards missing shelf.video after shelf.gallery"),
        (r"property alias video:\s*videoCard", "OverlaysConfig.qml missing shelf alias video"),
        (r"id:\s*videoBrandingProc", "OverlaysConfig.qml missing videoBrandingProc"),
        (r"scripts/video/default_player\.py|/video/default_player\.py", "OverlaysConfig.qml missing default_player.py"),
        (r"quickshell:videoOpen", "OverlaysConfig.qml videoCard missing quickshell:videoOpen lookup"),
        (r"refreshVideoDefaultStatus\(\)", "OverlaysConfig.qml missing cross-refresh after gallery default change"),
        (r"res\.gallery\?\.isDefault", "OverlaysConfig.qml videoDefaultProc missing gallery state sync"),
        (r"videoCard\.width < 360", "OverlaysConfig.qml videoCard missing narrow-width label shortening"),
    ]:
        if not re.search(pat, ov):
            errs.append(msg)

    hs = read_target("modules/settings/configs/hyprland/HyprShortcutsPage.qml")
    if '"globals": ["videoOpen"]' not in hs:
        errs.append("HyprShortcutsPage.qml missing videoOpen row")
    keys = re.findall(r'\{\s*"key":\s*"([^"]+)"', hs)
    if len(keys) != len(set(keys)):
        errs.append(f"HyprShortcutsPage.qml has duplicate keys: {keys}")

    wl = read_target("modules/welcome/WelcomeShellAppsPage.qml")
    for pat, msg in [
        (r'id:\s*"video"', "WelcomeShellAppsPage.qml missing video entry"),
        (r"ii-video\.png", "WelcomeShellAppsPage.qml missing videoGeneratedLogo"),
        (r"Config\.options\.videoApp\.enable = value", "WelcomeShellAppsPage.qml missing setAppEnabled for video"),
        (r'GlobalStates\.openVideoApp\(""\);', "WelcomeShellAppsPage.qml missing openApp for video"),
    ]:
        if not re.search(pat, wl):
            errs.append(msg)

    acfg = read_target("apps/modules/common/Config.qml")
    if '"appIcons.video"' not in acfg:
        errs.append("apps/modules/common/Config.qml missing \"appIcons.video\" in sections")

    return errs


def check_qml_parse() -> list[str]:
    qmlformat = shutil.which("qmlformat")
    if not qmlformat:
        return []
    errs = []
    for rel in STAGED_FILES:
        staged = STAGE_ROOT / rel
        orig = REPO_ROOT / rel
        r_staged = subprocess.run([qmlformat, str(staged)], capture_output=True, text=True, timeout=15)
        r_orig = subprocess.run([qmlformat, str(orig)], capture_output=True, text=True, timeout=15)
        if r_staged.returncode != 0 and r_orig.returncode == 0:
            errs.append(f"qmlformat parse regression in {rel}: {r_staged.stderr.strip()[:300]}")
    return errs


def main() -> int:
    errs = []
    errs.extend(check_icons())
    errs.extend(check_registrations())
    errs.extend(check_qml_parse())
    if errs:
        for e in errs:
            print(f"FAIL: {e}")
        return 1
    print(f"PASS: ii Video registration checks passed (stage={STAGE_ROOT})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
