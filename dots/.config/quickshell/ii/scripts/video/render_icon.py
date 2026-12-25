#!/usr/bin/env python3
"""Generates the adaptive Material 3 Expressive Video icon.

Reuses the shared icon helpers from `scripts/gallery/render_icon.py` and the
shell's own `scripts/colors/recolor_icons.py` palette engine to render:
  - <state>/quickshell/user/generated/apps/ii-video.{svg,png}
  - <state>/quickshell/user/generated/apps/ii-video-mono.{svg,png}
  - <state>/quickshell/user/generated/apps/ii-video-iipack.{svg,png}
  - <data>/icons/hicolor/scalable/apps/ii-video.svg
  - <data>/icons/DynamicTheme/{apps/scalable,scalable/apps}/ii-video.svg (when ii-icon-pack is active)

Usage:
    python3 scripts/video/render_icon.py                  # live colors.json -> generated/apps/
    python3 scripts/video/render_icon.py --default        # default purple -> generated/apps/
    python3 scripts/video/render_icon.py --update-assets  # update assets/icons/ii-video.svg
    python3 scripts/video/render_icon.py --dry            # compute and print JSON without writing files
"""
from __future__ import annotations

import argparse
import hashlib
import importlib.util
import json
import os
import re
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
GALLERY_RENDER_SCRIPT = REPO_ROOT / "scripts" / "gallery" / "render_icon.py"
SOURCE_MONO_SVG = REPO_ROOT / "assets" / "icons" / "ii-video-symbolic.svg"
DEFAULT_LOGO_SVG = REPO_ROOT / "assets" / "icons" / "ii-video.svg"


def _load_gallery_render():
    spec = importlib.util.spec_from_file_location("ii_gallery_render_icon", GALLERY_RENDER_SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _generated_dir() -> Path:
    xdg_state = os.environ.get("XDG_STATE_HOME", "").strip()
    state_root = Path(xdg_state) if xdg_state else (Path.home() / ".local" / "state")
    return state_root / "quickshell" / "user" / "generated" / "apps"


def _data_home() -> Path:
    xdg_data = os.environ.get("XDG_DATA_HOME", "").strip()
    return Path(xdg_data) if xdg_data else (Path.home() / ".local" / "share")


def _detect_plate_shape(gal) -> str:
    pack_root = _data_home() / "icons" / "ii-icon-pack"
    sample_dir = pack_root / "apps" / "scalable"
    if sample_dir.exists():
        for cand in ("firefox.svg", "kitty.svg", "code.svg", "org.gnome.Nautilus.svg", "dolphin.svg"):
            p = sample_dir / cand
            if p.exists():
                txt = p.read_text(encoding="utf-8", errors="ignore")
                m = re.search(r'<path[^>]*class="ii-plate"[^>]*d="([^"]+)"', txt)
                if m:
                    return m.group(1)
    return gal.DEFAULT_PLATE_D


def _extract_subpaths(mono_svg: str) -> tuple[str, str]:
    """Extract outer frame subpath and inner play-triangle subpath from ii-video-symbolic.svg."""
    m = re.search(r'<path[^>]*d="([^"]+)"', mono_svg)
    if not m:
        raise ValueError(f"Could not find path data in {SOURCE_MONO_SVG}")
    d = re.sub(r"\s+", " ", m.group(1)).strip()
    parts = [p.strip() for p in re.split(r"(?=\bM)", d) if p.strip()]
    if len(parts) < 2:
        raise ValueError("Expected frame and play-triangle subpaths in ii-video-symbolic.svg")
    return parts[0], " ".join(parts[1:])


def _build_tonal_logo_svg(gal, palette) -> str:
    """Build the coloured Material You logo matching the camera/music/gallery app logos."""
    mono_src = SOURCE_MONO_SVG.read_text(encoding="utf-8")
    body_d, tri_d = _extract_subpaths(mono_src)
    col_body = gal._hex(gal._rgb(palette, 32, 0.92))
    col_glow = gal._hex(gal._rgb(palette, 50, 0.85))
    col_play = gal._hex(gal._rgb(palette, 95, 0.96))

    return (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">\n'
        '  <defs>\n'
        '    <filter id="vid-lift" x="-20%" y="-20%" width="140%" height="140%">\n'
        '      <feDropShadow dx="0" dy="3" stdDeviation="4" flood-color="#000" flood-opacity=".22"/>\n'
        '    </filter>\n'
        '  </defs>\n'
        f'  <path d="{body_d}" transform="translate(0, 6)" fill="{col_glow}" opacity="0.45"/>\n'
        '  <g filter="url(#vid-lift)">\n'
        f'    <path d="{body_d}" fill="{col_body}"/>\n'
        f'    <path d="{tri_d}" fill="{col_play}"/>\n'
        '  </g>\n'
        '</svg>\n'
    )


def _sync_system_icons(recolor, tonal_svg: str, combined_svg: str):
    data_home = _data_home()
    hicolor_apps = data_home / "icons" / "hicolor" / "scalable" / "apps"
    hicolor_apps.mkdir(parents=True, exist_ok=True)
    htarget = hicolor_apps / "ii-video.svg"
    htmp = htarget.with_suffix(".tmp.svg")
    htmp.write_text(tonal_svg, encoding="utf-8")
    os.replace(htmp, htarget)

    cfg = recolor.get_config() or {}
    icon_theme = str(cfg.get("appearance", {}).get("iconTheme", ""))
    if icon_theme != "ii-icon-pack":
        return
    dyn_override = os.environ.get("II_DYNAMIC_THEME_DIR", "").strip()
    dyn_root = Path(dyn_override) if dyn_override else (data_home / "icons" / "DynamicTheme")
    for rel in ("apps/scalable", "scalable/apps"):
        dyn_apps = dyn_root / rel
        if dyn_apps.exists():
            target = dyn_apps / "ii-video.svg"
            tmp = target.with_suffix(".tmp.svg")
            tmp.write_text(combined_svg, encoding="utf-8")
            os.replace(tmp, target)


def generate(use_default: bool, out_logo_svg: Path | None = None, out_logo_png: Path | None = None,
             force: bool = False, dry: bool = False):
    gal = _load_gallery_render()
    recolor = gal._load_recolor_module()
    colors = None if use_default else recolor.get_colors()
    if not colors:
        colors = gal.DEFAULT_PURPLE_COLORS

    gen_dir = _generated_dir()
    default_out_svg = gen_dir / "ii-video.svg"
    default_out_png = gen_dir / "ii-video.png"
    target_svg = out_logo_svg if out_logo_svg is not None else default_out_svg
    target_png = out_logo_png if out_logo_png is not None else default_out_png
    out_mono_svg = gen_dir / "ii-video-mono.svg"
    out_mono_png = gen_dir / "ii-video-mono.png"
    out_iipack_svg = gen_dir / "ii-video-iipack.svg"
    out_iipack_png = gen_dir / "ii-video-iipack.png"
    out_meta_json = gen_dir / "video-branding.json"

    palette = recolor.Palette(colors)
    plate_d = _detect_plate_shape(gal)
    fp_data = {
        "v": 1,
        "default": use_default,
        "keys": palette.fingerprint(),
        "plate": hashlib.sha1(plate_d.encode()).hexdigest()[:10],
    }
    fp_hash = hashlib.sha256(json.dumps(fp_data, sort_keys=True).encode()).hexdigest()[:16]

    tonal_svg = _build_tonal_logo_svg(gal, palette)

    if dry:
        print(json.dumps({
            "ok": True,
            "dry": True,
            "hash": fp_hash,
            "logoSvg": str(target_svg),
            "logoPng": str(target_png),
            "monoSvg": str(out_mono_svg),
            "monoPng": str(out_mono_png),
            "iiPackSvg": str(out_iipack_svg),
            "iiPackPng": str(out_iipack_png),
            "svgBytes": len(tonal_svg.encode("utf-8")),
        }))
        return

    is_full_run = (target_svg == default_out_svg)
    if (
        not force
        and is_full_run
        and target_svg.exists()
        and target_png.exists()
        and out_mono_svg.exists()
        and out_mono_png.exists()
        and out_iipack_svg.exists()
        and out_iipack_png.exists()
        and out_meta_json.exists()
    ):
        try:
            prev = json.loads(out_meta_json.read_text(encoding="utf-8"))
            if prev.get("hash") == fp_hash:
                print(json.dumps({
                    "ok": True,
                    "cached": True,
                    "hash": fp_hash,
                    "logoSvg": str(target_svg),
                    "logoPng": str(target_png),
                    "monoPng": str(out_mono_png),
                    "iiPackPng": str(out_iipack_png),
                }))
                return
        except Exception:
            pass

    target_svg.parent.mkdir(parents=True, exist_ok=True)
    tmp_svg = target_svg.with_suffix(".tmp.svg")
    tmp_svg.write_text(tonal_svg, encoding="utf-8")
    os.replace(tmp_svg, target_svg)

    target_png.parent.mkdir(parents=True, exist_ok=True)
    tmp_png = target_png.with_suffix(".tmp.png")
    gal.rasterize_svg(target_svg, tmp_png, size=512)
    os.replace(tmp_png, target_png)

    if is_full_run and SOURCE_MONO_SVG.exists():
        mono_src = SOURCE_MONO_SVG.read_text(encoding="utf-8")
        glyph_hex = gal._hex(gal._rgb(palette, recolor.ToneMap.GLYPH_TONE, 1.0))
        mono_recolored = gal._recolor_mono_svg(mono_src, glyph_hex)
        tmp_msvg = out_mono_svg.with_suffix(".tmp.svg")
        tmp_msvg.write_text(mono_recolored, encoding="utf-8")
        os.replace(tmp_msvg, out_mono_svg)
        tmp_mpng = out_mono_png.with_suffix(".tmp.png")
        gal.rasterize_svg(out_mono_svg, tmp_mpng, size=256)
        os.replace(tmp_mpng, out_mono_png)

        plate_glyph_hex = gal._hex(gal._rgb(palette, min(94.0, recolor.ToneMap.PLATE_TONE + 62.0), 1.0))
        plate_mono_recolored = gal._recolor_mono_svg(mono_src, plate_glyph_hex)
        iipack_svg = gal._build_ii_icon_pack_svg(recolor, palette, plate_mono_recolored, plate_d)
        tmp_ipsvg = out_iipack_svg.with_suffix(".tmp.svg")
        tmp_ipsvg.write_text(iipack_svg, encoding="utf-8")
        os.replace(tmp_ipsvg, out_iipack_svg)
        tmp_ippng = out_iipack_png.with_suffix(".tmp.png")
        gal.rasterize_svg(out_iipack_svg, tmp_ippng, size=256)
        os.replace(tmp_ippng, out_iipack_png)

        try:
            _sync_system_icons(recolor, tonal_svg, iipack_svg)
        except Exception:
            pass

        out_meta_json.parent.mkdir(parents=True, exist_ok=True)
        out_meta_json.write_text(json.dumps({"hash": fp_hash, "keys": palette.fingerprint()}, indent=2), encoding="utf-8")

    print(json.dumps({
        "ok": True,
        "cached": False,
        "hash": fp_hash,
        "logoSvg": str(target_svg),
        "logoPng": str(target_png),
        "monoPng": str(out_mono_png),
        "iiPackPng": str(out_iipack_png),
    }))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--default", action="store_true", help="Use default II purple palette")
    ap.add_argument("--update-assets", action="store_true", help="Update repo default assets/icons/ii-video.svg")
    ap.add_argument("--force", action="store_true", help="Skip cache check and regenerate")
    ap.add_argument("--dry", action="store_true", help="Print output metadata without writing any files")
    args = ap.parse_args()

    if args.update_assets:
        with tempfile.TemporaryDirectory() as td:
            tmp_png = Path(td) / "ii-video.png"
            generate(True, DEFAULT_LOGO_SVG, tmp_png, force=True, dry=args.dry)
        return

    generate(args.default, force=args.force, dry=args.dry)


if __name__ == "__main__":
    main()
