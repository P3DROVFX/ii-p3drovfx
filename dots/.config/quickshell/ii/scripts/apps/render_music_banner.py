#!/usr/bin/env python3
"""Renders the ii Music launch banner (Settings → About & updates) in the live palette.

Same family as the File Manager launch banner and the ii tools one: it borrows the
background and shapes of the first and the feature chips of the second, and only the
copy, the logo and the layout are its own.

Usage:
    python3 scripts/apps/render_music_banner.py            # live colors.json -> generated/apps/
    python3 scripts/apps/render_music_banner.py --default  # default purple
    python3 scripts/apps/render_music_banner.py --update-assets  # repo fallback PNG
"""
import argparse
import hashlib
import importlib.util
import json
import os
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

sys.dont_write_bytecode = True

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
TOOLS_SCRIPT = REPO_ROOT / "scripts" / "apps" / "render_iitools_banner.py"
SOURCE_MONO_SVG = REPO_ROOT / "assets" / "icons" / "ii-music-symbolic.svg"
DEFAULT_BANNER_PNG = REPO_ROOT / "assets" / "banners" / "music-launch-banner.png"

W, H = 1920, 780

TITLE = "ii Music"
SUBTITLE = "All your music, one player"
DESCRIPTION = (
    "YouTube Music, the files on your computer and your own Jellyfin or Subsonic "
    "server in a single Material 3 Expressive app, in the colors of your wallpaper. "
    "Sign in for your library, or just press play as a guest."
)
FEATURES = [
    ("lyrics", "Lyrics"),
    ("radio", "Endless radio"),
    ("queue_music", "Playlists"),
    ("picture_in_picture_alt", "Mini player"),
    ("bar_chart", "Your stats"),
    ("group", "Discord & Last.fm"),
]
HEADLINE = "NEW APP"
CTA = "Click to open ii Music"


def _load(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


tools = _load("iitools_banner", TOOLS_SCRIPT)
rb = tools.rb
rb.W, rb.H = W, H  # the background helpers read the module's canvas size
S = rb.S

OUT_BANNER_PNG = rb.GENERATED_DIR / "music-launch-banner.png"
OUT_META_JSON = rb.GENERATED_DIR / "music-launch-banner.json"
HASHED_SOURCES = [Path(__file__).resolve()]  # a banner built on this one adds its own script


def glyph_image(rgb) -> Image.Image:
    with tempfile.TemporaryDirectory() as td:
        svg, png = Path(td) / "glyph.svg", Path(td) / "glyph.png"
        svg.write_text(rb._recolor_mono_svg(SOURCE_MONO_SVG.read_text(encoding="utf-8"), rb._hex(rgb))
                       .replace('fill="#ffffff"', f'fill="{rb._hex(rgb)}"')
                       .replace('fill="#000000"', f'fill="{rb._hex(rgb)}"'), encoding="utf-8")
        rb.rasterize_svg(svg, png, size=1024)
        return Image.open(png).convert("RGBA")


def render_banner(palette, out_path: Path):
    img = rb.build_background(palette)
    draw = ImageDraw.Draw(img)
    m = 84 * S

    accent_light = rb._rgb(palette, 84, 1.0)
    accent_mid = rb._rgb(palette, 74, 1.0)
    accent_text = rb._rgb(palette, 40, 0.95)
    ink = rb._rgb(palette, 12, 0.85)
    white = (255, 255, 255)
    soft_white = (232, 226, 240)

    # ── Right badge: 9-sided cookie, dark plate, the app's logo ──
    ccx, ccy, cr = W * S - 248 * S, 244 * S, 186 * S
    bloom = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(bloom).polygon(rb.cookie(ccx, ccy, cr * 1.10, lobes=9, depth=0.085), fill=accent_mid + (135,))
    img.alpha_composite(bloom.filter(ImageFilter.GaussianBlur(58 * S)))

    badge = Image.new("RGBA", img.size, (0, 0, 0, 0))
    bd = ImageDraw.Draw(badge)
    bd.polygon(rb.cookie(ccx, ccy, cr, lobes=9, depth=0.085), fill=accent_light + (255,))
    plate = int(cr * 1.32)
    px0, py0 = int(ccx - plate / 2), int(ccy - plate / 2)
    bd.rounded_rectangle((px0, py0, px0 + plate, py0 + plate), radius=int(plate * 0.28), fill=ink + (255,))
    img.alpha_composite(badge)
    gpx = int(plate * 0.74)
    img.alpha_composite(glyph_image(accent_light).resize((gpx, gpx), Image.LANCZOS),
                        (int(ccx - gpx / 2), int(ccy - gpx / 2)))

    left_w = ccx - cr * 1.18 - m  # keep text clear of the badge

    # ── Title, subtitle, description ──
    draw.text((m - 6 * S, 60 * S), TITLE, font=rb.face(152 * S, wdth=115, wght=860, rond=100), fill=white, anchor="lt")
    draw.text((m, 236 * S), SUBTITLE, font=tools.fit_face(draw, SUBTITLE, left_w, 70 * S, wdth=138, wght=230, rond=0),
              fill=white, anchor="lt")
    desc_end = rb.draw_description(
        draw, m, 352 * S, min(left_w, 1130 * S), DESCRIPTION,
        rb.face(32 * S, wdth=104, wght=430, rond=60), soft_white, line_gap=10 * S,
    )

    # ── Bottom-right headline + arrow CTA ──
    right = W * S - m + 4 * S
    head_font = rb.face(122 * S, wdth=120, wght=860, rond=100)
    draw.text((right, H * S - m - 42 * S), HEADLINE, font=head_font, fill=accent_light, anchor="rs")
    ay = H * S - m + 20 * S
    ax1 = right - 6 * S
    ax0, cy = ax1 - 30 * S, ay - 13 * S
    draw.line((ax0, cy, ax1, cy), fill=white, width=4 * S)
    draw.line((ax1 - 12 * S, cy - 11 * S, ax1, cy, ax1 - 12 * S, cy + 11 * S), fill=white, width=4 * S, joint="curve")
    draw.text((ax0 - 14 * S, ay), CTA, font=rb.face(34 * S, wdth=120, wght=520, rond=100), fill=white, anchor="rs")

    # ── Feature chips, flowed in the left column up to the headline ──
    chip_h, gap = 62 * S, 14 * S
    chip_font = rb.face(26 * S, wdth=112, wght=600, rond=100)
    icon_font = tools.symbol_face(30 * S)
    icon_w = 34 * S if icon_font else 0
    flow_w = right - draw.textlength(HEADLINE, font=head_font) - 48 * S - (m - 12 * S)
    rows, cur, cur_w = [], [], 0.0
    for icon, label in FEATURES:
        cw = 22 * S + icon_w + (10 * S if icon_font else 0) + draw.textlength(label, font=chip_font) + 26 * S
        if cur and cur_w + gap + cw > flow_w:
            rows.append(cur)
            cur, cur_w = [], 0.0
        cur_w += (gap if cur else 0) + cw
        cur.append((icon, label, cw))
    if cur:
        rows.append(cur)

    y = max(H * S - m + 22 * S - len(rows) * chip_h - (len(rows) - 1) * gap, desc_end + 26 * S)
    for row in rows:
        x = m - 12 * S
        for icon, label, cw in row:
            draw.rounded_rectangle((x, y, x + cw, y + chip_h), chip_h / 2, fill=white)
            tx = x + 22 * S
            if icon_font:
                draw.text((tx + icon_w / 2, y + chip_h / 2), icon, font=icon_font, fill=accent_text, anchor="mm")
                tx += icon_w + 10 * S
            draw.text((tx, y + chip_h / 2 + 1 * S), label, font=chip_font, fill=accent_text, anchor="lm")
            x += cw + gap
        y += chip_h + gap

    out = img.resize((W, H), Image.LANCZOS).convert("RGB")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    tmp = out_path.with_suffix(".tmp.png")
    out.save(tmp, optimize=True)
    os.replace(tmp, out_path)  # atomic: QML never reads a half-written PNG


def generate(use_default: bool, out_png: Path, force: bool):
    recolor = rb._load_recolor_module()
    colors = None if use_default else recolor.get_colors()
    palette = recolor.Palette(colors or rb.DEFAULT_PURPLE_COLORS)

    src_hash = hashlib.sha256(b"".join(p.read_bytes() for p in (*HASHED_SOURCES, SOURCE_MONO_SVG))).hexdigest()[:12]
    fp = hashlib.sha256(json.dumps({"keys": palette.fingerprint(), "default": use_default, "src": src_hash},
                                   sort_keys=True).encode()).hexdigest()[:16]
    live = out_png == OUT_BANNER_PNG
    if live and not force and out_png.exists():
        try:
            if json.loads(OUT_META_JSON.read_text()).get("hash") == fp:
                print(json.dumps({"ok": True, "cached": True, "banner": str(out_png)}))
                return
        except (OSError, ValueError):
            pass

    render_banner(palette, out_png)
    if live:
        OUT_META_JSON.write_text(json.dumps({"hash": fp}))
    print(json.dumps({"ok": True, "cached": False, "banner": str(out_png)}))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--default", action="store_true", help="Use the default ii purple palette")
    ap.add_argument("--update-assets", action="store_true", help="Write the repo fallback PNG in assets/banners")
    ap.add_argument("--force", action="store_true", help="Skip the cache check")
    args = ap.parse_args()
    if args.update_assets:
        generate(True, DEFAULT_BANNER_PNG, force=True)
    else:
        generate(args.default, OUT_BANNER_PNG, args.force)


if __name__ == "__main__":
    main()
