#!/usr/bin/env python3
"""Renders the ii tools banner (Settings → Devices & Phone) in the live palette.

Same M3E "feature drop" look as the File Manager launch banner (blurred shapes,
halftone in the light, grain, Google Sans Flex, scalloped logo badge), reusing
its background and shape helpers, with the ii tools copy baked in. Buttons and
the pairing status stay in QML, outside the image, so they remain clickable.

Usage:
    python3 scripts/apps/render_iitools_banner.py            # live colors.json -> generated/apps/
    python3 scripts/apps/render_iitools_banner.py --default  # default purple
    python3 scripts/apps/render_iitools_banner.py --update-assets  # repo fallback PNG
"""
import argparse
import hashlib
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

sys.dont_write_bytecode = True

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
BRANDING_SCRIPT = REPO_ROOT / "scripts" / "filemanager" / "render_branding.py"
SOURCE_MONO_SVG = REPO_ROOT / "assets" / "icons" / "ii-tools-symbolic.svg"
DEFAULT_BANNER_PNG = REPO_ROOT / "assets" / "banners" / "iitools-banner.png"

GENERATED_DIR = Path.home() / ".local" / "state" / "quickshell" / "user" / "generated" / "apps"
OUT_BANNER_PNG = GENERATED_DIR / "iitools-banner.png"
OUT_META_JSON = GENERATED_DIR / "iitools-banner.json"

W, H = 1920, 1000

TITLE = "ii tools"
SUBTITLE = "Your phone and the ii shell, together"
DESCRIPTION = (
    "An app on Android, and a web app on iPhone, iPad and any device with a recent "
    "browser. Both talk to the shell over their own encrypted link, on your network or "
    "Tailscale: control the PC, use the phone as webcam, microphone, second screen and "
    "stream deck, and, on Android, get its calls and notifications here."
)
FEATURES = [
    ("notifications_active", "Live updates"),
    ("videocam", "Webcam"),
    ("mic", "Microphone"),
    ("desktop_windows", "Second screen"),
    ("grid_view", "Stream deck"),
    ("co_present", "Presenter"),
    ("touch_app", "Touchpad"),
    ("call", "Calls"),
    ("content_paste", "Clipboard"),
    ("music_note", "Media"),
]


def _load(name: str, path: Path):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


rb = _load("fm_render_branding", BRANDING_SCRIPT)
# The background helpers read the module's canvas size.
rb.W, rb.H = W, H
S = rb.S


def _symbols_font_path() -> Path | None:
    for fam in ("Material Symbols Rounded", "Material Symbols Outlined"):
        try:
            out = subprocess.check_output(["fc-match", "-f", "%{file}", fam], text=True).strip()
            if out and "Material" in out and Path(out).exists():
                return Path(out)
        except Exception:
            pass
    return None


_SYMBOLS = _symbols_font_path()


def symbol_face(size: float):
    if _SYMBOLS is None:
        return None
    f = ImageFont.truetype(str(_SYMBOLS), int(round(size)), layout_engine=ImageFont.Layout.RAQM)
    try:
        values = []
        for ax in f.get_variation_axes():
            name = ax.get("name", b"").decode("utf-8", errors="ignore").lower()
            default = ax.get("default", 0)
            mn, mx = ax.get("minimum", default), ax.get("maximum", default)
            if "fill" in name:
                v = 1
            elif "weight" in name:
                v = 500
            elif "optical" in name:
                v = max(mn, min(mx, size / S))
            else:
                v = default
            values.append(max(mn, min(mx, float(v))))
        f.set_variation_by_axes(values)
    except Exception:
        pass
    return f


def fit_face(draw, text, max_w, size, **axes):
    f = rb.face(size, **axes)
    while draw.textlength(text, font=f) > max_w and size > 20 * S:
        size -= 2 * S
        f = rb.face(size, **axes)
    return f


def logo_png(palette, glyph_rgb, out_png: Path, size: int = 512):
    svg = SOURCE_MONO_SVG.read_text(encoding="utf-8").replace('fill="#000000"', f'fill="{rb._hex(glyph_rgb)}"')
    tmp_svg = out_png.with_suffix(".svg")
    tmp_svg.write_text(svg, encoding="utf-8")
    rb.rasterize_svg(tmp_svg, out_png, size=size)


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

    # ── Right badge: 9-sided cookie, dark plate, ii tools glyph ──
    ccx, ccy, cr = W * S - 248 * S, 264 * S, 186 * S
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

    with tempfile.TemporaryDirectory() as td:
        glyph_path = Path(td) / "glyph.png"
        logo_png(palette, accent_light, glyph_path)
        glyph = Image.open(glyph_path).convert("RGBA")
        gpx = int(plate * 0.70)
        img.alpha_composite(glyph.resize((gpx, gpx), Image.LANCZOS), (int(ccx - gpx / 2), int(ccy - gpx / 2)))
        small_glyph = glyph.copy()

    left_w = ccx - cr * 1.18 - m  # keep text clear of the badge

    # ── Title, subtitle ──
    draw.text((m - 6 * S, 58 * S), TITLE, font=rb.face(176 * S, wdth=115, wght=860, rond=100), fill=white, anchor="lt")
    sub_font = fit_face(draw, SUBTITLE, left_w, 62 * S, wdth=135, wght=240, rond=0)
    draw.text((m, 262 * S), SUBTITLE, font=sub_font, fill=white, anchor="lt")

    # ── Description ──
    desc_end = rb.draw_description(
        draw, m, 372 * S, min(left_w, 1180 * S), DESCRIPTION,
        rb.face(32 * S, wdth=104, wght=430, rond=60), soft_white, line_gap=10 * S,
    )

    # ── Feature chips (white pills, icon + label), flowed in the left column ──
    chip_h, gap = 62 * S, 14 * S
    chip_font = rb.face(26 * S, wdth=112, wght=600, rond=100)
    icon_font = symbol_face(30 * S)
    icon_w = 34 * S if icon_font else 0
    head_font = rb.face(122 * S, wdth=120, wght=860, rond=100)
    right = W * S - m + 4 * S
    head_left = right - draw.textlength("OUT NOW", font=head_font)
    flow_w = head_left - 48 * S - (m - 12 * S)  # stop short of the headline
    rows, cur, cur_w = [], [], 0.0
    for icon, label in FEATURES:
        cw = 22 * S + icon_w + (10 * S if icon_font else 0) + draw.textlength(label, font=chip_font) + 26 * S
        if cur and cur_w + gap + cw > flow_w:
            rows.append(cur)
            cur, cur_w = [], 0.0
        cur.append((icon, label, cw))
        cur_w += (gap if len(cur) > 1 else 0) + cw
    if cur:
        rows.append(cur)

    y = H * S - m + 10 * S - len(rows) * chip_h - (len(rows) - 1) * gap
    y = max(y, desc_end + 26 * S)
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

    # ── Bottom-right headline: OUT NOW + where it runs ──
    draw.text((right, H * S - m - 42 * S), "OUT NOW", font=head_font, fill=accent_light, anchor="rs")
    cap_font = rb.face(34 * S, wdth=120, wght=520, rond=100)
    cap = "Android · iPhone · iPad · Web"
    cap_y = H * S - m + 20 * S
    draw.text((right - 6 * S, cap_y), cap, font=cap_font, fill=white, anchor="rs")
    # Mini glyph disc before the caption
    disc = 52 * S
    dx1 = right - 6 * S - draw.textlength(cap, font=cap_font) - 16 * S
    dy0 = cap_y - 12 * S - disc / 2 - 1 * S
    draw.ellipse((dx1 - disc, dy0, dx1, dy0 + disc), fill=ink)
    sg = int(disc * 0.62)
    img.alpha_composite(small_glyph.resize((sg, sg), Image.LANCZOS), (int(dx1 - disc / 2 - sg / 2), int(dy0 + disc / 2 - sg / 2)))

    out = img.resize((W, H), Image.LANCZOS).convert("RGB")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    tmp = out_path.with_suffix(".tmp.png")
    out.save(tmp, optimize=True)
    os.replace(tmp, out_path)  # atomic: QML never reads a half-written PNG


def generate(use_default: bool, out_png: Path, force: bool):
    recolor = rb._load_recolor_module()
    colors = None if use_default else recolor.get_colors()
    palette = recolor.Palette(colors or rb.DEFAULT_PURPLE_COLORS)

    src_hash = hashlib.sha256(Path(__file__).read_bytes() + SOURCE_MONO_SVG.read_bytes()).hexdigest()[:12]
    fp = hashlib.sha256(json.dumps({"keys": palette.fingerprint(), "default": use_default, "src": src_hash},
                                   sort_keys=True).encode()).hexdigest()[:16]
    if not force and out_png == OUT_BANNER_PNG and out_png.exists() and OUT_META_JSON.exists():
        try:
            if json.loads(OUT_META_JSON.read_text()).get("hash") == fp:
                print(json.dumps({"ok": True, "cached": True, "banner": str(out_png)}))
                return
        except Exception:
            pass

    render_banner(palette, out_png)
    if out_png == OUT_BANNER_PNG:
        OUT_META_JSON.write_text(json.dumps({"hash": fp}))
    print(json.dumps({"ok": True, "cached": False, "banner": str(out_png)}))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--default", action="store_true", help="Use the default ii purple palette")
    ap.add_argument("--update-assets", action="store_true", help="Write the repo fallback assets/banners/iitools-banner.png")
    ap.add_argument("--force", action="store_true", help="Skip the cache check")
    args = ap.parse_args()
    if args.update_assets:
        generate(True, DEFAULT_BANNER_PNG, force=True)
        return
    generate(args.default, OUT_BANNER_PNG, args.force)


if __name__ == "__main__":
    main()
