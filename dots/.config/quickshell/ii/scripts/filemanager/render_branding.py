#!/usr/bin/env python3
"""Generates the recolored File Manager logo and dynamic launch banner.

Uses the shell's own Material You icon recolor engine (`scripts/colors/recolor_icons.py`)
to reconstruct `assets/icons/files-logo.svg` in either:
  - the live shell palette (`~/.local/state/quickshell/user/generated/colors.json`), or
  - the default II purple palette (matching the ii-tools release banner aesthetic).

Also renders the widescreen File Manager launch banner (1920x780) in the same M3E
"feature drop" style (blurred M3E shapes, hexagonal halftone in light, fine grain,
Google Sans Flex variable typography, white highlight chips, scalloped logo badge),
with distinct shape composition, placement, and app-launch copy.

Usage:
    python3 scripts/filemanager/render_branding.py                  # live colors.json -> generated/apps/
    python3 scripts/filemanager/render_branding.py --default        # default purple -> generated/apps/
    python3 scripts/filemanager/render_branding.py --update-assets  # update repo default SVG + PNG banner
"""
import argparse
import hashlib
import importlib.util
import json
import math
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

sys.dont_write_bytecode = True

REPO_ROOT = Path(__file__).resolve().parent.parent.parent
RECOLOR_SCRIPT = REPO_ROOT / "scripts" / "colors" / "recolor_icons.py"
SOURCE_LOGO_SVG = REPO_ROOT / "assets" / "icons" / "files-logo.svg"
SOURCE_MONO_SVG = REPO_ROOT / "assets" / "icons" / "ii-filemanager-symbolic.svg"
DEFAULT_LOGO_SVG = REPO_ROOT / "assets" / "icons" / "ii-filemanager.svg"
DEFAULT_BANNER_PNG = REPO_ROOT / "assets" / "banners" / "filemanager-launch-banner.png"

GENERATED_DIR = Path.home() / ".local" / "state" / "quickshell" / "user" / "generated" / "apps"
OUT_LOGO_SVG = GENERATED_DIR / "ii-filemanager.svg"
OUT_LOGO_PNG = GENERATED_DIR / "ii-filemanager.png"
OUT_MONO_SVG = GENERATED_DIR / "ii-filemanager-mono.svg"
OUT_MONO_PNG = GENERATED_DIR / "ii-filemanager-mono.png"
OUT_IIPACK_SVG = GENERATED_DIR / "ii-filemanager-iipack.svg"
OUT_IIPACK_PNG = GENERATED_DIR / "ii-filemanager-iipack.png"
OUT_BANNER_PNG = GENERATED_DIR / "filemanager-launch-banner.png"
OUT_META_JSON = GENERATED_DIR / "filemanager-branding.json"

# Default II purple palette (matches the ii-tools banner violet/lavender family)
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

W, H = 1920, 780
S = 2  # supersampling factor for crisp curves and hairlines
L = 8  # light-field downscale factor (all blur anyway)


def _load_recolor_module():
    spec = importlib.util.spec_from_file_location("ii_recolor_icons", RECOLOR_SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _find_font() -> Path:
    candidates = [
        Path("/usr/share/fonts/google-sans-flex-vf-fonts/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf"),
        Path("/usr/share/fonts/ii-sddm-theme-fonts/GooglSansFlex/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf"),
        Path("/usr/share/fonts/TTF/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf"),
        Path.home() / ".local/share/fonts/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf",
    ]
    for c in candidates:
        if c.exists():
            return c
    # Fallback via fc-match
    try:
        out = subprocess.check_output(["fc-match", "-f", "%{file}", "Google Sans Flex"], text=True).strip()
        if out and Path(out).exists():
            return Path(out)
    except Exception:
        pass
    try:
        out = subprocess.check_output(["fc-match", "-f", "%{file}", "sans-serif"], text=True).strip()
        if out and Path(out).exists():
            return Path(out)
    except Exception:
        pass
    return Path("/usr/share/fonts/Adwaita/AdwaitaSans-Regular.ttf")


_FONT_PATH = _find_font()


def face(size: float, wdth: float = 100, wght: float = 400, rond: float = 0, slnt: float = 0):
    f = ImageFont.truetype(str(_FONT_PATH), int(round(size)))
    try:
        axes = f.get_variation_axes()
        # Match axis values by tag order (GRAD, ROND, opsz, slnt, wdth, wght — or subset)
        values = []
        for ax in axes:
            name = ax.get("name", b"").decode("utf-8", errors="ignore").lower()
            default = ax.get("default", 0)
            mn, mx = ax.get("minimum", default), ax.get("maximum", default)
            if "width" in name or name == "wdth":
                v = wdth
            elif "weight" in name or name == "wght":
                v = wght
            elif "round" in name or name == "rond":
                v = rond
            elif "slant" in name or name == "slnt":
                v = slnt
            elif "optical" in name or name == "opsz":
                v = max(mn, min(mx, size / S))
            else:
                v = default
            values.append(max(mn, min(mx, float(v))))
        if values:
            f.set_variation_by_axes(values)
    except Exception:
        pass
    return f


def rasterize_svg(svg_path: Path, png_path: Path, size: int = 512):
    """Render SVG (with filters and clipPaths) cleanly to RGBA PNG."""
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


# ── M3E Shapes ───────────────────────────────────────────────────────────────

def polar(cx, cy, r, fn, n=720, sx=1.0, rot=0.0):
    pts = []
    for i in range(n):
        t = (i / n) * 2.0 * math.pi
        rad = r * fn(t)
        x = rad * math.cos(t) * sx
        y = rad * math.sin(t)
        if rot:
            cr, sr = math.cos(rot), math.sin(rot)
            x, y = x * cr - y * sr, x * sr + y * cr
        pts.append((cx + x, cy + y))
    return pts


def cookie(cx, cy, r, lobes=9, depth=0.085, sx=1.0, rot=0.0):
    return polar(cx, cy, r, lambda t: 1.0 + depth * math.cos(lobes * t), sx=sx, rot=rot)


def clover(cx, cy, r, rot=0.0):
    return polar(cx, cy, r, lambda t: 0.78 + 0.22 * (math.cos(2.0 * t) ** 2), rot=rot)


def soft_burst(cx, cy, r, lobes=10, depth=0.11, rot=0.0):
    return polar(cx, cy, r, lambda t: 1.0 + depth * math.cos(lobes * t), rot=rot)


def gradient(w, h, c0, c1, angle):
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    t = (xs / w - 0.5) * math.cos(angle) + (ys / h - 0.5) * math.sin(angle)
    t = np.clip(t * 1.4 + 0.5, 0.0, 1.0)[..., None]
    return np.array(c0, np.float32) * (1.0 - t) + np.array(c1, np.float32) * t


def _rgb(palette, tone: float, weight: float) -> tuple[int, int, int]:
    arr = palette.sample(tone, weight)
    return (int(arr[0]), int(arr[1]), int(arr[2]))


def build_light_field(palette):
    """Blurred M3E shapes in the active shell palette (distinct layout from ii-tools)."""
    w, h = W // L, H // L
    acc = np.zeros((h, w, 3), np.float32)

    # Derive dynamic light stops from the Material You tonal palette
    c_deep = _rgb(palette, 18, 0.95)
    c_mid = _rgb(palette, 36, 1.0)
    c_bright = _rgb(palette, 60, 1.0)
    c_sec_dark = _rgb(palette, 22, 0.25)
    c_sec_mid = _rgb(palette, 44, 0.40)
    c_warm = _rgb(palette, 48, 0.80)

    shapes = [
        # Large 4-leaf clover sweeping from the upper-right toward the center
        (clover(w * 0.78, h * 0.28, h * 0.62, rot=0.42), c_mid, c_bright, -1.7, 36, 0.74, (0.72, 0.36)),
        # Diagonal pill rising from bottom-left across the highlights column
        (None, c_sec_dark, c_mid, -0.5, 38, 0.52, (0.14, 0.78)),
        # Soft-burst glow anchoring the bottom-right launch CTA
        (soft_burst(w * 0.86, h * 1.02, h * 0.44, lobes=10, depth=0.10), c_deep, c_warm, 2.2, 30, 0.62, (0.80, 0.86)),
        # Small 7-sided cookie peeking behind the top-left header
        (cookie(w * 0.10, h * 0.04, h * 0.24, lobes=7, depth=0.09), c_sec_mid, c_deep, 0.9, 28, 0.42, (0.12, 0.14)),
    ]

    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    aspect = W / float(H)
    for outline, c0, c1, angle, blur, strength, (lx, ly) in shapes:
        mask = Image.new("L", (w, h), 0)
        d = ImageDraw.Draw(mask)
        if outline is None:
            bar = Image.new("L", (int(w * 0.56), int(h * 0.26)), 0)
            ImageDraw.Draw(bar).rounded_rectangle((0, 0, bar.width - 1, bar.height - 1), bar.height // 2, fill=255)
            bar = bar.rotate(15, expand=True, resample=Image.BICUBIC)
            mask.paste(bar, (int(-w * 0.08), int(h * 0.52)), bar)
        else:
            d.polygon(outline, fill=255)
        mask = mask.filter(ImageFilter.GaussianBlur(blur / L))
        m = np.asarray(mask, np.float32)[..., None] / 255.0
        lit = np.exp(-(((xs / w - lx) * aspect) ** 2 + (ys / h - ly) ** 2) / (2.0 * 0.26 ** 2))[..., None]
        colour = gradient(w, h, c0, c1, angle)
        colour += (255.0 - colour) * lit * 0.20
        acc += colour * m * strength * (0.38 + 0.62 * lit)
    return acc


def upscale(arr, size):
    out = [np.asarray(Image.fromarray(arr[..., c]).resize(size, Image.BICUBIC)) for c in range(arr.shape[2])]
    return np.stack(out, axis=-1)


def halftone(glow, pitch):
    h, w = glow.shape
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    row = np.floor(ys / pitch)
    xs = xs + (row % 2) * pitch / 2.0
    dx = (xs % pitch) - pitch / 2.0
    dy = (ys % pitch) - pitch / 2.0
    dist = np.sqrt(dx * dx + dy * dy)
    r = pitch * 0.35 * np.clip(glow, 0.0, 1.0) ** 0.8
    return np.clip(r - dist + 0.75, 0.0, 1.0) * (r > 0.4)


def build_background(palette):
    w, h = W * S, H * S
    base_rgb = np.array(_rgb(palette, 4.5, 0.75), np.float32)
    glow = upscale(build_light_field(palette), (w, h))
    base = base_rgb + glow
    lum = glow.max(axis=2) / 160.0
    dots = halftone(np.clip(lum, 0.0, 1.0) ** 1.25, pitch=13.0 * S)
    tint = np.clip(glow * 1.85 + 28.0, 0.0, 255.0)
    base += (tint - base) * (dots * 0.30 * np.clip(lum * 1.5, 0.0, 1.0))[..., None]
    rng = np.random.default_rng(42)
    base += rng.normal(0.0, 4.6, (h, w, 1)).astype(np.float32)
    return Image.fromarray(np.clip(base, 0, 255).astype(np.uint8)).convert("RGBA")


def draw_description(draw, x0, y0, max_w, text, font, fill, line_gap):
    """Wrap and draw a short body paragraph cleanly within max_w."""
    words = text.split()
    lines = []
    cur = ""
    for word in words:
        trial = (cur + " " + word).strip()
        if cur and draw.textlength(trial, font=font) > max_w:
            lines.append(cur)
            cur = word
        else:
            cur = trial
    if cur:
        lines.append(cur)
    y = y0
    ascent, descent = font.getmetrics()
    step = ascent + descent + line_gap
    for line in lines:
        draw.text((x0, y), line, font=font, fill=fill, anchor="lt")
        y += step
    return y


def render_banner(palette, logo_png_path: Path, out_path: Path):
    img = build_background(palette)
    draw = ImageDraw.Draw(img)
    m = 84 * S

    accent_light = _rgb(palette, 84, 1.0)
    accent_mid = _rgb(palette, 74, 1.0)
    accent_text = _rgb(palette, 40, 0.95)
    ink = _rgb(palette, 12, 0.85)
    white = (255, 255, 255)
    soft_white = (232, 226, 240)

    # Right-side focal badge: 9-sided expressive cookie holding the File Manager logo
    ccx, ccy, cr = W * S - 248 * S, 244 * S, 186 * S
    bloom = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(bloom).polygon(cookie(ccx, ccy, cr * 1.10, lobes=9, depth=0.085), fill=accent_mid + (135,))
    img.alpha_composite(bloom.filter(ImageFilter.GaussianBlur(58 * S)))

    badge_layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    ImageDraw.Draw(badge_layer).polygon(cookie(ccx, ccy, cr, lobes=9, depth=0.085), fill=accent_light + (255,))
    # Inner dark squircle plate so the light folder front pops cleanly inside the cookie
    plate_sz = int(cr * 1.32)
    px0, py0 = int(ccx - plate_sz / 2), int(ccy - plate_sz / 2)
    ImageDraw.Draw(badge_layer).rounded_rectangle(
        (px0, py0, px0 + plate_sz, py0 + plate_sz),
        radius=int(plate_sz * 0.28),
        fill=_rgb(palette, 12, 0.85) + (255,),
    )
    img.alpha_composite(badge_layer)

    logo_px = int(plate_sz * 0.80)
    logo = Image.open(logo_png_path).convert("RGBA").resize((logo_px, logo_px), Image.LANCZOS)
    img.alpha_composite(logo, (int(ccx - logo_px / 2), int(ccy - logo_px / 2)))

    # Title + hairline subtitle (sized so it stays cleanly clear of the right badge)
    draw.text(
        (m - 4 * S, 64 * S),
        "File Manager",
        font=face(144 * S, wdth=115, wght=860, rond=100),
        fill=white,
        anchor="lt",
    )
    draw.text(
        (m, 232 * S),
        "Expressive Files for II",
        font=face(78 * S, wdth=140, wght=230, rond=0),
        fill=white,
        anchor="lt",
    )

    # Concise app description (replaces feature chips)
    desc = (
        "A standalone Material 3 Expressive file manager built for II — "
        "bringing tabs, dual panes, smart folders, workspaces, automation rules, "
        "Git integration and phone SFTP together in one fast window."
    )
    draw_description(
        draw,
        m,
        366 * S,
        1040 * S,
        desc,
        face(34 * S, wdth=104, wght=430, rond=60),
        soft_white,
        line_gap=10 * S,
    )

    # Bottom-left pill: mini logo + standalone badge
    footer_text = "Standalone App  ·  Material 3 Expressive"
    fy, fh = H * S - m - 26 * S, 78 * S
    foot_font = face(30 * S, wdth=118, wght=580, rond=100)
    fw = fh + 20 * S + draw.textlength(footer_text, font=foot_font) + 38 * S
    draw.rounded_rectangle((m - 12 * S, fy, m - 12 * S + fw, fy + fh), fh / 2, fill=white)
    small_plate = int(fh - 16 * S)
    spx, spy = int(m - 4 * S), int(fy + (fh - small_plate) / 2)
    draw.ellipse((spx, spy, spx + small_plate, spy + small_plate), fill=ink)
    small_sz = int(small_plate * 0.78)
    small_logo = Image.open(logo_png_path).convert("RGBA").resize((small_sz, small_sz), Image.LANCZOS)
    img.alpha_composite(small_logo, (int(spx + (small_plate - small_sz) / 2), int(spy + (small_plate - small_sz) / 2)))
    draw.text(
        (spx + small_plate + 18 * S, fy + fh / 2 + 1 * S),
        footer_text,
        font=foot_font,
        fill=accent_text,
        anchor="lm",
    )

    # Bottom-right launch headline + arrow CTA
    right = W * S - m + 4 * S
    draw.text(
        (right, H * S - m - 42 * S),
        "NEW APP",
        font=face(122 * S, wdth=120, wght=860, rond=100),
        fill=accent_light,
        anchor="rs",
    )
    ay = H * S - m + 20 * S
    ax1 = right - 6 * S
    ax0 = ax1 - 30 * S
    cy = ay - 13 * S
    draw.line((ax0, cy, ax1, cy), fill=white, width=4 * S)
    draw.line((ax1 - 12 * S, cy - 11 * S, ax1, cy, ax1 - 12 * S, cy + 11 * S), fill=white, width=4 * S, joint="curve")
    draw.text(
        (ax0 - 14 * S, ay),
        "Click to launch File Manager",
        font=face(34 * S, wdth=120, wght=520, rond=100),
        fill=white,
        anchor="rs",
    )

    out = img.resize((W, H), Image.LANCZOS).convert("RGB")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    # Atomic write so QML Image never reads a half-written PNG
    tmp = out_path.with_suffix(".tmp.png")
    out.save(tmp, optimize=True)
    os.replace(tmp, out_path)


def _hex(rgb: tuple[int, int, int]) -> str:
    return f"#{rgb[0]:02x}{rgb[1]:02x}{rgb[2]:02x}"


def _recolor_mono_svg(mono_source: str, glyph_hex: str) -> str:
    """Recolor the monochrome glyph fills while leaving black/white mask cutouts intact."""
    # Only replace fills outside <defs>...</defs> so SVG masks stay pure white/black.
    head, sep, tail = mono_source.partition("</defs>")
    if not sep:
        return mono_source.replace('fill="#ffffff"', f'fill="{glyph_hex}"')
    return head + sep + tail.replace('fill="#ffffff"', f'fill="{glyph_hex}"')


def _detect_ii_plate_shape() -> str:
    pack_root = Path.home() / ".local" / "share" / "icons" / "ii-icon-pack"
    sample_dir = pack_root / "apps" / "scalable"
    if sample_dir.exists():
        import re as _re
        for cand in ("firefox.svg", "kitty.svg", "code.svg", "org.gnome.Nautilus.svg", "dolphin.svg"):
            p = sample_dir / cand
            if p.exists():
                txt = p.read_text(encoding="utf-8", errors="ignore")
                m = _re.search(r'<path[^>]*class="ii-plate"[^>]*d="([^"]+)"', txt)
                if m:
                    return m.group(1)
    return "M96 8C25.6 8 8 25.6 8 96S25.6 184 96 184S184 166.4 184 96S166.4 8 96 8Z"


def _build_ii_icon_pack_svg(recolor, palette, mono_svg_recolored: str, plate_d: str) -> str:
    """Build the full ii-icon-pack composite SVG (active ii-plate at PLATE_TONE + monochrome glyph)."""
    # Compute directly from the live palette with ToneMap's exact plate mix (weight 0.8)
    # so we never sample a stale DynamicTheme while recolor_icons.py is still staging.
    plate_hex = _hex(_rgb(palette, recolor.ToneMap.PLATE_TONE, 0.8))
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


def _sync_hicolor(tonal_svg: str):
    """The icon of ii-filemanager.desktop under any theme that has none of its own, tinted like
    those of the other shell apps."""
    target = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share") / "icons/hicolor/scalable/apps/ii-filemanager.svg"
    target.parent.mkdir(parents=True, exist_ok=True)
    tmp = target.with_suffix(".tmp.svg")
    tmp.write_text(tonal_svg, encoding="utf-8")
    os.replace(tmp, target)


def _sync_ii_icon_pack_theme(recolor, combined_svg: str):
    """When ii-icon-pack is the active icon theme, update DynamicTheme's ii-filemanager.svg
    with the pack's active plate shape and recolored monochrome glyph."""
    cfg = recolor.get_config() or {}
    icon_theme = str(cfg.get("appearance", {}).get("iconTheme", ""))
    if icon_theme != "ii-icon-pack":
        return
    dyn_override = os.environ.get("II_DYNAMIC_THEME_DIR", "").strip()
    dyn_root = Path(dyn_override) if dyn_override else (Path.home() / ".local" / "share" / "icons" / "DynamicTheme")
    for rel in ("apps/scalable", "scalable/apps"):
        dyn_apps = dyn_root / rel
        if dyn_apps.exists():
            target = dyn_apps / "ii-filemanager.svg"
            tmp = target.with_suffix(".tmp.svg")
            tmp.write_text(combined_svg, encoding="utf-8")
            os.replace(tmp, target)


def generate(use_default: bool, out_logo_svg: Path, out_logo_png: Path, out_banner_png: Path, force: bool = False):
    recolor = _load_recolor_module()
    colors = None if use_default else recolor.get_colors()
    if not colors:
        colors = DEFAULT_PURPLE_COLORS

    palette = recolor.Palette(colors)
    plate_d = _detect_ii_plate_shape()
    fp_data = {
        "v": 5,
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
        and out_banner_png.exists()
        and OUT_META_JSON.exists()
    ):
        try:
            prev = json.loads(OUT_META_JSON.read_text())
            if prev.get("hash") == fp_hash:
                print(json.dumps({"ok": True, "cached": True, "hash": fp_hash, "logoSvg": str(out_logo_svg), "logoPng": str(out_logo_png), "monoPng": str(OUT_MONO_PNG), "banner": str(out_banner_png)}))
                return
        except Exception:
            pass

    svg_source = SOURCE_LOGO_SVG.read_text(encoding="utf-8")
    recolored_svg = recolor.recolor_svg(svg_source, recolor.ToneMap(), palette, contextual=False)

    out_logo_svg.parent.mkdir(parents=True, exist_ok=True)
    tmp_svg = out_logo_svg.with_suffix(".tmp.svg")
    tmp_svg.write_text(recolored_svg, encoding="utf-8")
    os.replace(tmp_svg, out_logo_svg)

    if out_logo_svg == OUT_LOGO_SVG:
        _sync_hicolor(recolored_svg)

    out_logo_png.parent.mkdir(parents=True, exist_ok=True)
    tmp_png = out_logo_png.with_suffix(".tmp.png")
    rasterize_svg(out_logo_svg, tmp_png, size=512)
    os.replace(tmp_png, out_logo_png)

    # Generate monochrome glyph + full ii-icon-pack plate composite (for themed icons / Dock)
    if out_logo_svg == OUT_LOGO_SVG and SOURCE_MONO_SVG.exists():
        mono_src = SOURCE_MONO_SVG.read_text(encoding="utf-8")
        glyph_hex = _hex(_rgb(palette, recolor.ToneMap.GLYPH_TONE, 1.0))
        mono_recolored = _recolor_mono_svg(mono_src, glyph_hex)
        tmp_msvg = OUT_MONO_SVG.with_suffix(".tmp.svg")
        tmp_msvg.write_text(mono_recolored, encoding="utf-8")
        os.replace(tmp_msvg, OUT_MONO_SVG)
        tmp_mpng = OUT_MONO_PNG.with_suffix(".tmp.png")
        rasterize_svg(OUT_MONO_SVG, tmp_mpng, size=256)
        os.replace(tmp_mpng, OUT_MONO_PNG)

        # Match recolor_icons.py's plate glyph highlight tone (~92) so the glyph on top of
        # the ii-plate matches all other ii-icon-pack icons in DynamicTheme.
        plate_glyph_hex = _hex(_rgb(palette, min(94.0, recolor.ToneMap.PLATE_TONE + 62.0), 1.0))
        plate_mono_recolored = _recolor_mono_svg(mono_src, plate_glyph_hex)
        iipack_svg = _build_ii_icon_pack_svg(recolor, palette, plate_mono_recolored, plate_d)
        tmp_ipsvg = OUT_IIPACK_SVG.with_suffix(".tmp.svg")
        tmp_ipsvg.write_text(iipack_svg, encoding="utf-8")
        os.replace(tmp_ipsvg, OUT_IIPACK_SVG)
        tmp_ippng = OUT_IIPACK_PNG.with_suffix(".tmp.png")
        rasterize_svg(OUT_IIPACK_SVG, tmp_ippng, size=256)
        os.replace(tmp_ippng, OUT_IIPACK_PNG)
        try:
            _sync_ii_icon_pack_theme(recolor, iipack_svg)
        except Exception:
            pass

    render_banner(palette, out_logo_png, out_banner_png)

    if out_logo_svg == OUT_LOGO_SVG:
        OUT_META_JSON.parent.mkdir(parents=True, exist_ok=True)
        OUT_META_JSON.write_text(json.dumps({"hash": fp_hash, "keys": palette.fingerprint()}, indent=2))

    print(json.dumps({"ok": True, "cached": False, "hash": fp_hash, "logoSvg": str(out_logo_svg), "logoPng": str(out_logo_png), "monoPng": str(OUT_MONO_PNG), "banner": str(out_banner_png)}))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--default", action="store_true", help="Use default II purple palette")
    ap.add_argument("--update-assets", action="store_true", help="Update repo default assets/icons/ii-filemanager.svg and assets/banners/filemanager-launch-banner.png")
    ap.add_argument("--force", action="store_true", help="Skip cache check and regenerate")
    args = ap.parse_args()

    if args.update_assets:
        with tempfile.TemporaryDirectory() as td:
            tmp_png = Path(td) / "ii-filemanager.png"
            generate(True, DEFAULT_LOGO_SVG, tmp_png, DEFAULT_BANNER_PNG, force=True)
        return

    generate(args.default, OUT_LOGO_SVG, OUT_LOGO_PNG, OUT_BANNER_PNG, force=args.force)


if __name__ == "__main__":
    main()
