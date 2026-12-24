#!/usr/bin/env python3
"""Renders the "ii tools on iPhone and iPad" banner (Settings → About & updates) in the
live palette: the layout of the ii Music launch banner with its own copy and logo.

Usage:
    python3 scripts/apps/render_iitools_launch_banner.py            # live colors.json -> generated/apps/
    python3 scripts/apps/render_iitools_launch_banner.py --default  # default purple
    python3 scripts/apps/render_iitools_launch_banner.py --update-assets  # repo fallback PNG
"""
import importlib.util
import sys
from pathlib import Path

sys.dont_write_bytecode = True

HERE = Path(__file__).resolve()
spec = importlib.util.spec_from_file_location("launch_banner", HERE.parent / "render_music_banner.py")
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)

base.TITLE = "ii tools"
base.SUBTITLE = "Now on iPhone and iPad"
base.DESCRIPTION = (
    "Nothing to get from the App Store: your PC serves it to the browser, encrypted, over "
    "your own Wi-Fi. Control the PC, its music and its sound, use the touchpad and send "
    "files. Connecting takes four steps."
)
# The steps, in order: how it works at a glance.
base.FEATURES = [
    ("qr_code_scanner", "1. Scan the code"),
    ("verified_user", "2. Trust your PC"),
    ("add_to_home_screen", "3. Add to Home Screen"),
    ("check_circle", "4. Approve on the PC"),
]
base.HEADLINE = "WEB APP"
base.CTA = "Click to connect yours"
base.SOURCE_MONO_SVG = base.REPO_ROOT / "assets" / "icons" / "ii-tools-symbolic.svg"
base.DEFAULT_BANNER_PNG = base.REPO_ROOT / "assets" / "banners" / "iitools-launch-banner.png"
base.OUT_BANNER_PNG = base.rb.GENERATED_DIR / "iitools-launch-banner.png"
base.OUT_META_JSON = base.rb.GENERATED_DIR / "iitools-launch-banner.json"
base.HASHED_SOURCES.append(HERE)

if __name__ == "__main__":
    base.main()
