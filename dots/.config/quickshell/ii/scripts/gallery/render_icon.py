#!/usr/bin/env python3
"""Generates the adaptive Material 3 Expressive monochromatic Gallery icon.

Uses the shell's own Material You icon recolor engine (`scripts/colors/recolor_icons.py`)
to render Variant A (Squircle Stack landscape) into:
  - ~/.local/state/quickshell/user/generated/apps/ii-gallery.{svg,png}
      Tonal monochromatic Material You icon in the active wallpaper palette.
  - ~/.local/state/quickshell/user/generated/apps/ii-gallery-mono.{svg,png}
      Pure monochrome glyph tinted to ToneMap.GLYPH_TONE (for Launcher / themed UI).
  - ~/.local/state/quickshell/user/generated/apps/ii-gallery-iipack.{svg,png}
      Full ii-icon-pack composite (active ii-plate shape + PLATE_TONE + monochrome glyph).
  - ~/.local/share/icons/DynamicTheme/{apps/scalable,scalable/apps}/ii-gallery.svg
      Synced when ii-icon-pack is the active icon theme.
  - ~/.local/share/icons/hicolor/scalable/apps/ii-gallery.svg
      Fallback XDG icon so ii-gallery.desktop always resolves cleanly.

Usage:
    python3 scripts/gallery/render_icon.py                  # live colors.json -> generated/apps/
    python3 scripts/gallery/render_icon.py --default        # default purple -> generated/apps/
    python3 scripts/gallery/render_icon.py --update-assets  # update repo default assets/icons/ii-gallery.svg
"""
import argparse
import hashlib
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
RECOLOR_SCRIPT = REPO_ROOT / "scripts" / "colors" / "recolor_icons.py"
SOURCE_MONO_SVG = REPO_ROOT / "assets" / "icons" / "ii-gallery-symbolic.svg"
DEFAULT_LOGO_SVG = REPO_ROOT / "assets" / "icons" / "ii-gallery.svg"

GENERATED_DIR = Path.home() / ".local" / "state" / "quickshell" / "user" / "generated" / "apps"
OUT_LOGO_SVG = GENERATED_DIR / "ii-gallery.svg"
OUT_LOGO_PNG = GENERATED_DIR / "ii-gallery.png"
OUT_MONO_SVG = GENERATED_DIR / "ii-gallery-mono.svg"
OUT_MONO_PNG = GENERATED_DIR / "ii-gallery-mono.png"
OUT_IIPACK_SVG = GENERATED_DIR / "ii-gallery-iipack.svg"
OUT_IIPACK_PNG = GENERATED_DIR / "ii-gallery-iipack.png"
OUT_META_JSON = GENERATED_DIR / "gallery-branding.json"

DEFAULT_PURPLE_COLORS = {
    "primary": "#ccbdff",
    "primary_container": "#4f378b",
    "on_primary": "#381e72",
    "on_primary_container": "#eaddff",
    "primary_fixed": "#eaddff",
    "primary_fixed_dim": "#ccbdff",
    "on_primary_fixed_variant": "#4f378b",
    "inverse_primary": "#6750a4",
    "surface_tint": "#ccbdff",
    "secondary": "#ccc2dc",
    "secondary_container": "#4a4458",
    "on_secondary": "#332d41",
    "on_secondary_container": "#e8def8",
    "secondary_fixed": "#e8def8",
    "secondary_fixed_dim": "#ccc2dc",
    "on_secondary_fixed_variant": "#4a4458",
    "tertiary": "#efb8c8",
    "tertiary_container": "#633b48",
    "on_tertiary": "#492532",
    "on_tertiary_container": "#ffd8e4",
}

DEFAULT_PLATE_D = "M96 8C25.6 8 8 25.6 8 96S25.6 184 96 184S184 166.4 184 96S166.4 8 96 8Z"


def _load_recolor_module():
    spec = importlib.util.spec_from_file_location("ii_recolor_icons", RECOLOR_SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _rgb(palette, tone: float, weight: float) -> tuple[int, int, int]:
    arr = palette.sample(tone, weight)
    return (int(arr[0]), int(arr[1]), int(arr[2]))


def _hex(rgb: tuple[int, int, int]) -> str:
    return f"#{rgb[0]:02x}{rgb[1]:02x}{rgb[2]:02x}"


def rasterize_svg(svg_path: Path, png_path: Path, size: int = 512):
    """Render SVG cleanly to RGBA PNG."""
    resvg = shutil.which("resvg")
    if resvg:
        subprocess.run(
            [resvg, "-w", str(size), "-h", str(size), str(svg_path), str(png_path)],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        return
    rsvg = shutil.which("rsvg-convert")
    if rsvg:
        subprocess.run(
            [rsvg, "-w", str(size), "-h", str(size), "-o", str(png_path), str(svg_path)],
            check=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        return
    raise RuntimeError("Neither resvg nor rsvg-convert is installed")


def _build_tonal_monochrome_svg(palette) -> str:
    """Build the Material You monochromatic tonal Variant A SVG.

    Uses a single primary hue across four harmonious tonal steps so it reads
    cleanly on both dark surfaces (dock/launcher) and light accent badges (AppCard).
    """
    col_sky = _hex(_rgb(palette, 28, 0.90))
    col_back_card = _hex(_rgb(palette, 48, 0.85))
    col_back_hill = _hex(_rgb(palette, 72, 0.92))
    col_front = _hex(_rgb(palette, 92, 0.96))

    return (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">\n'
        '  <defs>\n'
        '    <filter id="gal-lift" x="-20%" y="-20%" width="140%" height="140%">\n'
        '      <feDropShadow dx="0" dy="3" stdDeviation="4" flood-color="#000" flood-opacity=".22"/>\n'
        '    </filter>\n'
        '    <clipPath id="gal-frame">\n'
        '      <rect x="34" y="48" width="188" height="176" rx="44"/>\n'
        '    </clipPath>\n'
        '    <mask id="gal-back-cut">\n'
        '      <rect width="256" height="256" fill="#ffffff"/>\n'
        '      <rect x="24" y="38" width="208" height="196" rx="52" fill="#000000"/>\n'
        '    </mask>\n'
        '  </defs>\n'
        '  <!-- Peeking back photo card -->\n'
        '  <g mask="url(#gal-back-cut)">\n'
        f'    <rect x="52" y="24" width="152" height="120" rx="34" fill="{col_back_card}"/>\n'
        '  </g>\n'
        '  <!-- Main M3E squircle photo frame with minimalist landscape -->\n'
        '  <g filter="url(#gal-lift)">\n'
        '    <g clip-path="url(#gal-frame)">\n'
        f'      <rect x="34" y="48" width="188" height="176" rx="44" fill="{col_sky}"/>\n'
        f'      <path d="M 110 228 L 110 162 Q 168 112 228 160 L 228 228 Z" fill="{col_back_hill}"/>\n'
        f'      <path d="M 28 228 L 28 164 Q 88 106 144 166 Q 164 188 188 176 Q 208 166 228 182 L 228 228 Z" fill="{col_front}"/>\n'
        f'      <circle cx="173" cy="98" r="19" fill="{col_front}"/>\n'
        '    </g>\n'
        '  </g>\n'
        '</svg>\n'
    )


def _recolor_mono_svg(mono_source: str, glyph_hex: str) -> str:
    """Recolor monochrome glyph fills while leaving black/white mask cutouts intact."""
    head, sep, tail = mono_source.partition("</defs>")
    if not sep:
        return mono_source.replace('fill="#ffffff"', f'fill="{glyph_hex}"')
    return head + sep + tail.replace('fill="#ffffff"', f'fill="{glyph_hex}"')


def _detect_ii_plate_shape() -> str:
    pack_root = Path.home() / ".local" / "share" / "icons" / "ii-icon-pack"
    sample_dir = pack_root / "apps" / "scalable"
    if sample_dir.exists():
        for cand in ("firefox.svg", "kitty.svg", "code.svg", "org.gnome.Nautilus.svg", "dolphin.svg"):
            p = sample_dir / cand
            if p.exists():
                txt = p.read_text(encoding="utf-8", errors="ignore")
                m = re.search(r'<path[^>]*class="ii-plate"[^>]*d="([^"]+)"', txt)
                if m:
                    return m.group(1)
    return DEFAULT_PLATE_D


def _build_ii_icon_pack_svg(recolor, palette, mono_svg_recolored: str, plate_d: str) -> str:
    """Build the full ii-icon-pack composite SVG (active ii-plate at PLATE_TONE + monochrome glyph)."""
    plate_hex = _hex(_rgb(palette, recolor.ToneMap.PLATE_TONE, 0.85))
    dyn_sample_dir = Path.home() / ".local" / "share" / "icons" / "DynamicTheme" / "apps" / "scalable"
    if dyn_sample_dir.exists():
        for cand in ("firefox.svg", "kitty.svg", "code.svg", "org.gnome.Nautilus.svg", "dolphin.svg"):
            p = dyn_sample_dir / cand
            if p.exists():
                txt = p.read_text(encoding="utf-8", errors="ignore")
                m = re.search(r'<path[^>]*class="ii-plate"[^>]*fill="(#[0-9a-fA-F]{6})"', txt)
                if m:
                    plate_hex = m.group(1)
                    break
    inner = mono_svg_recolored
    s = inner.find(">")
    e = inner.rfind("</svg>")
    if s != -1 and e != -1:
        inner = inner[s + 1:e]
    return (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 192 192" width="192" height="192">\n'
        f'  <path class="ii-plate" d="{plate_d}" fill="{plate_hex}"/>\n'
        '  <g transform="translate(40, 40) scale(0.4375)">\n'
        f'{inner}\n'
        '  </g>\n'
        '</svg>\n'
    )


def _sync_system_icons(recolor, tonal_svg: str, combined_svg: str):
    """Install hicolor fallback and update DynamicTheme's ii-gallery.svg when ii-icon-pack is active."""
    hicolor_apps = Path.home() / ".local" / "share" / "icons" / "hicolor" / "scalable" / "apps"
    hicolor_apps.mkdir(parents=True, exist_ok=True)
    htarget = hicolor_apps / "ii-gallery.svg"
    htmp = htarget.with_suffix(".tmp.svg")
    htmp.write_text(tonal_svg, encoding="utf-8")
    os.replace(htmp, htarget)

    cfg = recolor.get_config() or {}
    icon_theme = str(cfg.get("appearance", {}).get("iconTheme", ""))
    if icon_theme != "ii-icon-pack":
        return
    dyn_root = Path.home() / ".local" / "share" / "icons" / "DynamicTheme"
    for rel in ("apps/scalable", "scalable/apps"):
        dyn_apps = dyn_root / rel
        if dyn_apps.exists():
            target = dyn_apps / "ii-gallery.svg"
            tmp = target.with_suffix(".tmp.svg")
            tmp.write_text(combined_svg, encoding="utf-8")
            os.replace(tmp, target)


def generate(use_default: bool, out_logo_svg: Path, out_logo_png: Path, force: bool = False):
    recolor = _load_recolor_module()
    colors = None if use_default else recolor.get_colors()
    if not colors:
        colors = DEFAULT_PURPLE_COLORS

    palette = recolor.Palette(colors)
    plate_d = _detect_ii_plate_shape()
    fp_data = {
        "v": 1,
        "default": use_default,
        "keys": palette.fingerprint(),
        "plate": hashlib.sha1(plate_d.encode()).hexdigest()[:10],
    }
    fp_hash = hashlib.sha256(json.dumps(fp_data, sort_keys=True).encode()).hexdigest()[:16]

    if (
        not force
        and out_logo_svg == OUT_LOGO_SVG
        and out_logo_svg.exists()
        and out_logo_png.exists()
        and OUT_MONO_SVG.exists()
        and OUT_MONO_PNG.exists()
        and OUT_IIPACK_SVG.exists()
        and OUT_IIPACK_PNG.exists()
        and OUT_META_JSON.exists()
    ):
        try:
            prev = json.loads(OUT_META_JSON.read_text())
            if prev.get("hash") == fp_hash:
                print(json.dumps({
                    "ok": True,
                    "cached": True,
                    "hash": fp_hash,
                    "logoSvg": str(out_logo_svg),
                    "logoPng": str(out_logo_png),
                    "monoPng": str(OUT_MONO_PNG),
                    "iiPackPng": str(OUT_IIPACK_PNG),
                }))
                return
        except Exception:
            pass

    tonal_svg = _build_tonal_monochrome_svg(palette)
    out_logo_svg.parent.mkdir(parents=True, exist_ok=True)
    tmp_svg = out_logo_svg.with_suffix(".tmp.svg")
    tmp_svg.write_text(tonal_svg, encoding="utf-8")
    os.replace(tmp_svg, out_logo_svg)

    out_logo_png.parent.mkdir(parents=True, exist_ok=True)
    tmp_png = out_logo_png.with_suffix(".tmp.png")
    rasterize_svg(out_logo_svg, tmp_png, size=512)
    os.replace(tmp_png, out_logo_png)

    if out_logo_svg == OUT_LOGO_SVG and SOURCE_MONO_SVG.exists():
        glyph_hex = _hex(_rgb(palette, recolor.ToneMap.GLYPH_TONE, 1.0))
        mono_recolored = _recolor_mono_svg(SOURCE_MONO_SVG.read_text(encoding="utf-8"), glyph_hex)
        tmp_msvg = OUT_MONO_SVG.with_suffix(".tmp.svg")
        tmp_msvg.write_text(mono_recolored, encoding="utf-8")
        os.replace(tmp_msvg, OUT_MONO_SVG)
        tmp_mpng = OUT_MONO_PNG.with_suffix(".tmp.png")
        rasterize_svg(OUT_MONO_SVG, tmp_mpng, size=256)
        os.replace(tmp_mpng, OUT_MONO_PNG)

        iipack_svg = _build_ii_icon_pack_svg(recolor, palette, mono_recolored, plate_d)
        tmp_ipsvg = OUT_IIPACK_SVG.with_suffix(".tmp.svg")
        tmp_ipsvg.write_text(iipack_svg, encoding="utf-8")
        os.replace(tmp_ipsvg, OUT_IIPACK_SVG)
        tmp_ippng = OUT_IIPACK_PNG.with_suffix(".tmp.png")
        rasterize_svg(OUT_IIPACK_SVG, tmp_ippng, size=256)
        os.replace(tmp_ippng, OUT_IIPACK_PNG)

        try:
            _sync_system_icons(recolor, tonal_svg, iipack_svg)
        except Exception:
            pass

        OUT_META_JSON.parent.mkdir(parents=True, exist_ok=True)
        OUT_META_JSON.write_text(json.dumps({"hash": fp_hash, "keys": palette.fingerprint()}, indent=2))

    print(json.dumps({
        "ok": True,
        "cached": False,
        "hash": fp_hash,
        "logoSvg": str(out_logo_svg),
        "logoPng": str(out_logo_png),
        "monoPng": str(OUT_MONO_PNG),
        "iiPackPng": str(OUT_IIPACK_PNG),
    }))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--default", action="store_true", help="Use default II purple palette")
    ap.add_argument("--update-assets", action="store_true", help="Update repo default assets/icons/ii-gallery.svg")
    ap.add_argument("--force", action="store_true", help="Skip cache check and regenerate")
    args = ap.parse_args()

    if args.update_assets:
        with tempfile.TemporaryDirectory() as td:
            tmp_png = Path(td) / "ii-gallery.png"
            generate(True, DEFAULT_LOGO_SVG, tmp_png, force=True)
        return

    generate(args.default, OUT_LOGO_SVG, OUT_LOGO_PNG, force=args.force)


if __name__ == "__main__":
    main()
