#!/usr/bin/env python3
"""Generates adaptive Material 3 Expressive icons for dedicated shell apps
(Calculator, Calendar, Clock, Email, ii tools, Notes, Programs, Text Editor, Weather).

Mirrors `scripts/gallery/render_icon.py` and uses the shell's own Material You
icon recolor engine (`scripts/colors/recolor_icons.py`) to render each app into:
  - ~/.local/state/quickshell/user/generated/apps/ii-<app>.{svg,png}
      Tonal Material 3 Expressive icon (primary + secondary + tertiary shades)
      in the active wallpaper palette.
  - ~/.local/state/quickshell/user/generated/apps/ii-<app>-mono.{svg,png}
      Pure monochrome glyph tinted to ToneMap.GLYPH_TONE (for Search / Launcher).
  - ~/.local/state/quickshell/user/generated/apps/ii-<app>-iipack.{svg,png}
      Full ii-icon-pack composite (active ii-plate shape + PLATE_TONE + monochrome glyph).
  - ~/.local/share/icons/DynamicTheme/{apps/scalable,scalable/apps}/ii-<app>.svg
      Synced when ii-icon-pack is the active icon theme.
  - ~/.local/share/icons/hicolor/scalable/apps/ii-<app>.svg
      Fallback XDG icon so desktop entries always resolve cleanly.

Usage:
    python3 scripts/apps/render_app_icons.py                  # live colors.json -> generated/apps/
    python3 scripts/apps/render_app_icons.py --default        # default purple -> generated/apps/
    python3 scripts/apps/render_app_icons.py --update-assets  # update repo assets/icons/ii-*.svg
    python3 scripts/apps/render_app_icons.py --app calendar   # render only one app
"""
import argparse
import hashlib
import importlib.util
import json
import math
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
ASSETS_ICONS_DIR = REPO_ROOT / "assets" / "icons"
GENERATED_DIR = Path.home() / ".local" / "state" / "quickshell" / "user" / "generated" / "apps"
OUT_META_JSON = GENERATED_DIR / "shell-apps-branding.json"

APPS = ("calculator", "calendar", "camera", "clock", "music", "email", "iitools", "monitor", "notes", "programs", "texteditor", "weather")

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

TERTIARY_KEYS = [
    "tertiary", "tertiary_container", "on_tertiary_container",
    "tertiary_fixed", "tertiary_fixed_dim", "on_tertiary_fixed_variant", "on_tertiary",
]


def _load_recolor_module():
    spec = importlib.util.spec_from_file_location("ii_recolor_icons", RECOLOR_SCRIPT)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _hex(rgb: tuple[int, int, int]) -> str:
    return f"#{rgb[0]:02x}{rgb[1]:02x}{rgb[2]:02x}"


def _rgb(palette, tone: float, weight: float) -> tuple[int, int, int]:
    arr = palette.sample(tone, weight)
    return (int(arr[0]), int(arr[1]), int(arr[2]))


class TertiaryRamp:
    """Samples HCT tonal steps for the scheme's tertiary family, falling back to primary."""

    def __init__(self, recolor, palette, colors: dict):
        self._palette = palette
        self._tp = None
        self._fallback_rgb = None
        hc = recolor.Palette._key(colors, TERTIARY_KEYS)
        if hc:
            try:
                from materialyoucolor.palettes.tonal_palette import TonalPalette
                self._tp = TonalPalette.from_hue_and_chroma(hc[0], max(hc[1], 24.0))
            except Exception:
                self._tp = None
        if self._tp is None:
            raw = colors.get("tertiary")
            if isinstance(raw, str) and raw.startswith("#"):
                self._fallback_rgb = recolor._hex_to_rgb(raw)

    def tone(self, t: float) -> str:
        if self._tp is not None:
            argb = self._tp.tone(float(max(0.0, min(100.0, t))))
            return _hex(((argb >> 16) & 255, (argb >> 8) & 255, argb & 255))
        if self._fallback_rgb is not None:
            return _hex(self._fallback_rgb)
        return _hex(_rgb(self._palette, t, 0.90))


def _shades(palette, tertiary: TertiaryRamp) -> dict[str, str]:
    """Build cohesive multi-shade File-Manager-style palette tokens from active colors."""
    return {
        "deepest": _hex(_rgb(palette, 20, 0.95)),  # #362362-like deepest ink/eyelets
        "dark":    _hex(_rgb(palette, 30, 0.92)),  # #50388c-like deep container/header
        "mid":     _hex(_rgb(palette, 42, 0.88)),  # #664ea3-like mid primary
        "vivid":   _hex(_rgb(palette, 54, 0.95)),  # saturated rim of a radial face
        "glow":    _hex(_rgb(palette, 74, 0.90)),  # lit centre of a radial face
        "main":    _hex(_rgb(palette, 80, 0.94)),  # #d1beff-like primary surface
        "line":    _hex(_rgb(palette, 76, 0.72)),  # soft secondary-tinted accent line
        "muted":   _hex(_rgb(palette, 84, 0.35)),  # subtle secondary-tinted line/tile
        "pale":    _hex(_rgb(palette, 90, 0.55)),  # pale inset tile/margin tint
        "paper2":  _hex(_rgb(palette, 93, 0.65)),  # secondary bright paper
        "paper1":  _hex(_rgb(palette, 96, 0.75)),  # brightest front paper
        "s_light": _hex(_rgb(palette, 90, 0.15)),  # secondary highlight fold
        "s_mid":   _hex(_rgb(palette, 58, 0.18)),  # secondary muted line
        "t_mid":   tertiary.tone(58),              # rich tertiary accent pill/bar
        "t_glow":  tertiary.tone(80),              # soft tertiary blush
        "t_pale":  tertiary.tone(92),              # crisp light-on-tertiary accent
    }


def _build_calculator_svg(s: dict[str, str]) -> str:
    """Rounded calculator with a pill display and four operator keys."""
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">
  <rect x="38" y="20" width="180" height="216" rx="48" fill="{s["dark"]}"/>
  <rect x="60" y="42" width="136" height="44" rx="22" fill="{s["paper1"]}"/>
  <rect x="151" y="51" width="25" height="26" rx="11" fill="{s["mid"]}"/>
  <rect x="159" y="57" width="9" height="14" rx="4.5" fill="{s["paper1"]}"/>
  <g fill="{s["main"]}">
    <circle cx="94" cy="125" r="28"/>
    <circle cx="162" cy="125" r="28"/>
    <circle cx="94" cy="191" r="28"/>
  </g>
  <rect x="134" y="163" width="56" height="56" rx="18" fill="{s["t_pale"]}"/>
  <g fill="none" stroke-width="9" stroke-linecap="round">
    <path stroke="{s["dark"]}" d="M81 125h26 M94 112v26 M149 125h26 M84 181l20 20 M84 201l20-20"/>
    <path stroke="{s["t_mid"]}" d="M149 183h26 M149 199h26"/>
  </g>
</svg>
'''


def _build_monitor_svg(s: dict[str, str]) -> str:
    """A chip whose cores are the capsules of the app's processor chart."""
    pins = "".join(f'  <rect x="{x}" y="16" width="16" height="224" rx="8" fill="{s["mid"]}"/>\n'
                   f'  <rect x="16" y="{x}" width="224" height="16" rx="8" fill="{s["mid"]}"/>\n'
                   for x in (80, 120, 160))
    bars = "".join(f'  <rect x="{x}" y="{188 - h}" width="28" height="{h}" rx="14" fill="{c}"/>\n'
                   for x, h, c in ((68, 56, s["main"]), (114, 120, s["t_pale"]), (160, 84, s["paper1"])))
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">
{pins}  <rect x="36" y="36" width="184" height="184" rx="52" fill="{s["dark"]}"/>
{bars}</svg>
'''


def _build_programs_svg(s: dict[str, str]) -> str:
    """A list of programs, one of them on its way out."""
    rows = "".join(
        f'  <rect x="62" y="{y}" width="40" height="40" rx="{rx}" fill="{s["main"]}"/>\n'
        f'  <rect x="116" y="{y + 12}" width="{w}" height="16" rx="8" fill="{s["paper1"]}"/>\n'
        for y, rx, w in ((52, 20, 78), (108, 13, 78), (164, 20, 34)))
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">
  <rect x="32" y="22" width="192" height="212" rx="52" fill="{s["dark"]}"/>
{rows}  <circle cx="190" cy="190" r="50" fill="{s["dark"]}"/>
  <circle cx="190" cy="190" r="42" fill="{s["t_pale"]}"/>
  <path fill="none" stroke="{s["t_mid"]}" stroke-width="15" stroke-linecap="round" d="M170 190h40"/>
</svg>
'''


def _build_iitools_svg(s: dict[str, str]) -> str:
    """The mark of ii tools (ii-iitools-symbolic.svg) on a nine sided cookie, as in the app's header."""
    mark = (ASSETS_ICONS_DIR / "ii-iitools-symbolic.svg").read_text(encoding="utf-8")
    drawing = re.search(r' d="([^"]+)"', mark)[1]
    edge = []
    for i in range(180):
        turn = i * math.tau / 180
        reach = 120 / 1.06 * (1 + 0.06 * math.cos(9 * turn))
        edge.append(f"{128 + reach * math.sin(turn):.1f} {128 - reach * math.cos(turn):.1f}")
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">
  <path fill="{s["dark"]}" d="M{"L".join(edge)}Z"/>
  <path fill="{s["paper1"]}" fill-rule="evenodd" transform="translate(15 15) scale(2.09)" d="{drawing}"/>
</svg>
'''


def _build_calendar_svg(s: dict[str, str]) -> str:
    """Calendar Variant A1 (clean flat-bottom M3E squircle, no 3D bottom stack)."""
    return (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">\n'
        '  <defs>\n'
        '    <filter id="cal-lift" x="-20%" y="-25%" width="140%" height="150%">\n'
        '      <feDropShadow dx="0" dy="4" stdDeviation="4.5" flood-color="#000" flood-opacity=".22"/>\n'
        '    </filter>\n'
        '    <filter id="cal-soft" x="-20%" y="-20%" width="140%" height="140%">\n'
        '      <feDropShadow dx="0" dy="2.5" stdDeviation="3" flood-color="#000" flood-opacity=".18"/>\n'
        '    </filter>\n'
        '    <clipPath id="cal-body"><rect x="30" y="52" width="196" height="178" rx="40"/></clipPath>\n'
        '  </defs>\n'
        '  <g filter="url(#cal-lift)">\n'
        '    <g clip-path="url(#cal-body)">\n'
        f'      <rect x="30" y="52" width="196" height="178" rx="40" fill="{s["paper1"]}"/>\n'
        f'      <rect x="30" y="52" width="196" height="58" fill="{s["dark"]}"/>\n'
        f'      <rect x="30" y="96" width="196" height="14" fill="{s["mid"]}"/>\n'
        f'      <rect x="104" y="80" width="48" height="7" rx="3.5" fill="{s["main"]}" opacity="0.38"/>\n'
        '    </g>\n'
        f'    <circle cx="84" cy="70" r="14" fill="{s["deepest"]}"/>\n'
        f'    <circle cx="172" cy="70" r="14" fill="{s["deepest"]}"/>\n'
        '    <g filter="url(#cal-soft)">\n'
        f'      <rect x="74" y="26" width="20" height="48" rx="10" fill="{s["main"]}"/>\n'
        f'      <rect x="78" y="30" width="6" height="24" rx="3" fill="{s["paper1"]}" opacity="0.65"/>\n'
        f'      <rect x="162" y="26" width="20" height="48" rx="10" fill="{s["main"]}"/>\n'
        f'      <rect x="166" y="30" width="6" height="24" rx="3" fill="{s["paper1"]}" opacity="0.65"/>\n'
        '    </g>\n'
        f'    <rect x="54" y="130" width="38" height="32" rx="11" fill="{s["pale"]}"/>\n'
        f'    <rect x="109" y="130" width="38" height="32" rx="11" fill="{s["muted"]}"/>\n'
        f'    <rect x="164" y="130" width="38" height="32" rx="11" fill="{s["pale"]}"/>\n'
        f'    <rect x="54" y="176" width="38" height="32" rx="11" fill="{s["pale"]}"/>\n'
        '    <g filter="url(#cal-soft)">\n'
        f'      <rect x="109" y="176" width="93" height="32" rx="16" fill="{s["t_mid"]}"/>\n'
        f'      <circle cx="127" cy="192" r="6" fill="{s["t_pale"]}"/>\n'
        f'      <rect x="141" y="188" width="44" height="8" rx="4" fill="{s["t_pale"]}" opacity="0.88"/>\n'
        '    </g>\n'
        '  </g>\n'
        '</svg>\n'
    )


def _build_email_svg(s: dict[str, str]) -> str:
    """Email Variant A (Open Envelope Pocket & Peeking Letter)."""
    return (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">\n'
        '  <defs>\n'
        '    <filter id="mail-lift" x="-20%" y="-20%" width="140%" height="140%">\n'
        '      <feDropShadow dx="0" dy="4" stdDeviation="4.5" flood-color="#000" flood-opacity=".22"/>\n'
        '    </filter>\n'
        '    <filter id="mail-soft" x="-20%" y="-20%" width="140%" height="140%">\n'
        '      <feDropShadow dx="0" dy="3" stdDeviation="3.5" flood-color="#000" flood-opacity=".18"/>\n'
        '    </filter>\n'
        '    <clipPath id="mail-pocket"><rect x="22" y="88" width="212" height="136" rx="34"/></clipPath>\n'
        '  </defs>\n'
        f'  <path d="M22 106 Q22 86 40 76 L112 38 Q128 30 144 38 L216 76 Q234 86 234 106 V190 a34 34 0 0 1 -34 34 H56 a34 34 0 0 1 -34 -34 Z" fill="{s["dark"]}"/>\n'
        '  <g filter="url(#mail-soft)">\n'
        f'    <rect x="48" y="42" width="160" height="128" rx="22" fill="{s["paper1"]}"/>\n'
        f'    <rect x="74" y="68" width="66" height="14" rx="7" fill="{s["t_mid"]}"/>\n'
        f'    <rect x="74" y="94" width="108" height="10" rx="5" fill="{s["s_mid"]}" opacity="0.55"/>\n'
        '  </g>\n'
        '  <g filter="url(#mail-lift)">\n'
        '    <g clip-path="url(#mail-pocket)">\n'
        f'      <path d="M22 92 L114 152 Q128 162 142 152 L234 92 V224 H22 Z" fill="{s["main"]}"/>\n'
        f'      <path d="M22 224 L112 158 Q128 148 144 158 L234 224 Z" fill="{s["s_light"]}" opacity="0.32"/>\n'
        '    </g>\n'
        '  </g>\n'
        '</svg>\n'
    )


def _build_notes_svg(s: dict[str, str]) -> str:
    """Notes Variant A2 (Spiral Ring-Bound Notebook & Peeled Corner)."""
    return (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">\n'
        '  <defs>\n'
        '    <filter id="notes-lift" x="-20%" y="-25%" width="140%" height="150%">\n'
        '      <feDropShadow dx="0" dy="4" stdDeviation="4.5" flood-color="#000" flood-opacity=".24"/>\n'
        '    </filter>\n'
        '    <filter id="notes-soft" x="-20%" y="-20%" width="140%" height="140%">\n'
        '      <feDropShadow dx="0" dy="2.5" stdDeviation="3" flood-color="#000" flood-opacity=".20"/>\n'
        '    </filter>\n'
        '    <clipPath id="notes-sheet">\n'
        '      <path d="M52 68a32 32 0 0 1 32-32h110a32 32 0 0 1 32 32v94c0 9-3.5 17-10 23.5l-36 36c-6.5 6.5-14.5 10-23.5 10H84a32 32 0 0 1-32-32Z"/>\n'
        '    </clipPath>\n'
        '  </defs>\n'
        f'  <rect x="58" y="44" width="168" height="190" rx="32" fill="{s["dark"]}"/>\n'
        '  <g filter="url(#notes-lift)">\n'
        '    <g clip-path="url(#notes-sheet)">\n'
        f'      <rect x="52" y="36" width="174" height="196" fill="{s["paper1"]}"/>\n'
        f'      <rect x="52" y="36" width="32" height="196" fill="{s["pale"]}"/>\n'
        '    </g>\n'
        f'    <circle cx="70" cy="82" r="10" fill="{s["dark"]}"/>\n'
        f'    <circle cx="70" cy="132" r="10" fill="{s["dark"]}"/>\n'
        f'    <circle cx="70" cy="182" r="10" fill="{s["dark"]}"/>\n'
        '    <g filter="url(#notes-soft)">\n'
        f'      <rect x="28" y="73" width="44" height="18" rx="9" fill="{s["main"]}"/>\n'
        f'      <rect x="28" y="123" width="44" height="18" rx="9" fill="{s["main"]}"/>\n'
        f'      <rect x="28" y="173" width="44" height="18" rx="9" fill="{s["main"]}"/>\n'
        '    </g>\n'
        f'    <rect x="98" y="72" width="84" height="18" rx="9" fill="{s["t_mid"]}"/>\n'
        f'    <rect x="98" y="110" width="98" height="12" rx="6" fill="{s["mid"]}"/>\n'
        f'    <rect x="98" y="138" width="82" height="12" rx="6" fill="{s["muted"]}"/>\n'
        f'    <rect x="98" y="166" width="54" height="12" rx="6" fill="{s["muted"]}"/>\n'
        f'    <path filter="url(#notes-soft)" d="M162 231 L226 167 H186 a24 24 0 0 0 -24 24 Z" fill="{s["main"]}"/>\n'
        '  </g>\n'
        '</svg>\n'
    )


def _build_texteditor_svg(s: dict[str, str]) -> str:
    return (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">\n'
        f'  <rect x="24" y="24" width="208" height="208" rx="56" fill="{s["dark"]}"/>\n'
        f'  <rect x="52" y="48" width="152" height="160" rx="28" fill="{s["paper1"]}"/>\n'
        f'  <rect x="74" y="82" width="76" height="14" rx="7" fill="{s["t_mid"]}"/>\n'
        f'  <rect x="74" y="112" width="108" height="10" rx="5" fill="{s["mid"]}"/>\n'
        f'  <rect x="74" y="136" width="96" height="10" rx="5" fill="{s["muted"]}"/>\n'
        f'  <rect x="74" y="160" width="64" height="10" rx="5" fill="{s["muted"]}"/>\n'
        f'  <circle cx="176" cy="176" r="32" fill="{s["main"]}"/>\n'
        f'  <path d="M164 188 L170 172 L185 157 L193 165 L178 180 Z" fill="{s["paper1"]}"/>\n'
        '</svg>\n'
    )


def _build_camera_svg(s: dict[str, str]) -> str:
    """Rounded M3E camera with viewfinder crown, shutter pill, layered lens, and flash dot."""
    return (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">\n'
        '  <defs>\n'
        '    <filter id="cam-lift" x="-20%" y="-20%" width="140%" height="140%">\n'
        '      <feDropShadow dx="0" dy="3" stdDeviation="4" flood-color="#000" flood-opacity=".22"/>\n'
        '    </filter>\n'
        '  </defs>\n'
        f'  <rect x="48" y="54" width="32" height="18" rx="9" fill="{s["t_mid"]}"/>\n'
        f'  <path d="M98 42h60a22 22 0 0 1 20 13l9 19H69l9-19a22 22 0 0 1 20-13Z" fill="{s["mid"]}"/>\n'
        '  <g filter="url(#cam-lift)">\n'
        f'    <rect x="22" y="68" width="212" height="156" rx="44" fill="{s["dark"]}"/>\n'
        f'    <circle cx="196" cy="104" r="11" fill="{s["t_pale"]}"/>\n'
        f'    <circle cx="128" cy="146" r="54" fill="{s["paper1"]}"/>\n'
        f'    <circle cx="128" cy="146" r="40" fill="{s["main"]}"/>\n'
        f'    <circle cx="128" cy="146" r="24" fill="{s["deepest"]}"/>\n'
        f'    <circle cx="139" cy="135" r="8" fill="{s["paper1"]}"/>\n'
        '  </g>\n'
        '</svg>\n'
    )


def _build_clock_svg(s: dict[str, str]) -> str:
    """Analog face at 10:10 with capsule hands and a dot at six."""
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">
  <defs>
    <radialGradient id="clock-face" gradientUnits="userSpaceOnUse" cx="128" cy="128" r="108">
      <stop offset="0" stop-color="{s["glow"]}"/>
      <stop offset="1" stop-color="{s["vivid"]}"/>
    </radialGradient>
    <radialGradient id="clock-minute" gradientUnits="userSpaceOnUse" cx="128" cy="128" r="26">
      <stop offset="0.3" stop-color="{s["t_glow"]}"/>
      <stop offset="1" stop-color="{s["paper1"]}"/>
    </radialGradient>
  </defs>
  <circle cx="128" cy="128" r="108" fill="url(#clock-face)"/>
  <path fill="none" stroke="{s["deepest"]}" stroke-width="42" stroke-linecap="round" d="M128 128L82.97 102"/>
  <path fill="none" stroke="url(#clock-minute)" stroke-width="21" stroke-linecap="round" d="M128 128L199.62 86.65"/>
  <circle cx="128" cy="210.4" r="10.5" fill="{s["pale"]}"/>
</svg>
'''


def _build_music_svg(s: dict[str, str]) -> str:
    svg = (ASSETS_ICONS_DIR / "ii-music-symbolic.svg").read_text(encoding="utf-8")
    backing = f'  <circle cx="128" cy="128" r="100" fill="{s["main"]}"/>\n'
    return _recolor_mono_svg(svg, s["dark"]).replace("  <path", backing + "  <path", 1)


def _build_weather_svg(s: dict[str, str]) -> str:
    """Scalloped sun with two inner discs, blushing at the bottom, behind a cloud."""
    return f'''<?xml version="1.0" encoding="UTF-8"?>
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">
  <defs>
    <linearGradient id="weather-sun" gradientUnits="userSpaceOnUse" x1="128" y1="16" x2="128" y2="240">
      <stop offset="0.45" stop-color="{s["vivid"]}"/>
      <stop offset="1" stop-color="{s["t_glow"]}"/>
    </linearGradient>
    <linearGradient id="weather-disc" gradientUnits="userSpaceOnUse" x1="128" y1="46" x2="128" y2="210">
      <stop offset="0" stop-color="{s["main"]}" stop-opacity="0.6"/>
      <stop offset="1" stop-color="{s["main"]}" stop-opacity="0.15"/>
    </linearGradient>
    <radialGradient id="weather-cloud" gradientUnits="userSpaceOnUse" cx="199" cy="156" r="44">
      <stop offset="0" stop-color="{s["t_pale"]}"/>
      <stop offset="1" stop-color="{s["paper1"]}"/>
    </radialGradient>
  </defs>
  <path fill="url(#weather-sun)" d="M116.5 24.8Q128.0 15.0 139.5 24.8L145.2 29.7Q156.7 39.6 171.8 38.4L179.3 37.8Q194.4 36.6 197.9 51.3L199.7 58.6Q203.2 73.3 216.1 81.2L222.6 85.2Q235.5 93.1 229.7 107.0L226.8 114.0Q221.0 128.0 226.8 142.0L229.7 149.0Q235.5 162.9 222.6 170.8L216.1 174.8Q203.2 182.7 199.7 197.4L197.9 204.7Q194.4 219.4 179.3 218.2L171.8 217.6Q156.7 216.4 145.2 226.3L139.5 231.2Q128.0 241.0 116.5 231.2L110.8 226.3Q99.3 216.4 84.2 217.6L76.7 218.2Q61.6 219.4 58.1 204.7L56.3 197.4Q52.8 182.7 39.9 174.8L33.4 170.8Q20.5 162.9 26.3 149.0L29.2 142.0Q35.0 128.0 29.2 114.0L26.3 107.0Q20.5 93.1 33.4 85.2L39.9 81.2Q52.8 73.3 56.3 58.6L58.1 51.3Q61.6 36.6 76.7 37.8L84.2 38.4Q99.3 39.6 110.8 29.7Z"/>
  <circle cx="128" cy="128" r="82" fill="url(#weather-disc)"/>
  <circle cx="128" cy="128" r="48" fill="url(#weather-disc)"/>
  <path fill="url(#weather-cloud)" d="M148.6 184.8A23.7 23.7 0 0 1 148.6 137.4C153 137.4 156.4 136 157.6 132A42.7 42.7 0 1 1 199.1 184.8Z"/>
</svg>
'''


BUILDERS = {
    "calculator": _build_calculator_svg,
    "calendar": _build_calendar_svg,
    "camera": _build_camera_svg,
    "clock": _build_clock_svg,
    "music": _build_music_svg,
    "email": _build_email_svg,
    "iitools": _build_iitools_svg,
    "monitor": _build_monitor_svg,
    "notes": _build_notes_svg,
    "programs": _build_programs_svg,
    "texteditor": _build_texteditor_svg,
    "weather": _build_weather_svg,
}


def rasterize_svg(svg_path: Path, png_path: Path, size: int = 512):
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


def _recolor_mono_svg(mono_source: str, glyph_hex: str) -> str:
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
    # Compute directly from the live palette with ToneMap's exact plate mix (weight 0.8)
    # so we never sample a stale DynamicTheme while recolor_icons.py is still staging.
    plate_hex = _hex(_rgb(palette, recolor.ToneMap.PLATE_TONE, 0.8))
    inner = mono_svg_recolored
    s = inner.find(">", inner.find("<svg"))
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


def _atomic_write(path: Path, content: str):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(content, encoding="utf-8")
    os.replace(tmp, path)


def _sync_system_icons(recolor, app_id: str, tonal_svg: str, combined_svg: str):
    icon_name = f"ii-{app_id}.svg"
    hicolor_apps = Path.home() / ".local" / "share" / "icons" / "hicolor" / "scalable" / "apps"
    _atomic_write(hicolor_apps / icon_name, tonal_svg)

    cfg = recolor.get_config() or {}
    icon_theme = str(cfg.get("appearance", {}).get("iconTheme", ""))
    if icon_theme != "ii-icon-pack":
        return
    dyn_override = os.environ.get("II_DYNAMIC_THEME_DIR", "").strip()
    dyn_root = Path(dyn_override) if dyn_override else (Path.home() / ".local" / "share" / "icons" / "DynamicTheme")
    for rel in ("apps/scalable", "scalable/apps"):
        dyn_apps = dyn_root / rel
        if dyn_apps.exists():
            _atomic_write(dyn_apps / icon_name, combined_svg)


def generate(apps: list[str], use_default: bool, force: bool = False, update_assets: bool = False):
    recolor = _load_recolor_module()
    colors = None if use_default else recolor.get_colors()
    if not colors:
        colors = DEFAULT_PURPLE_COLORS

    palette = recolor.Palette(colors)
    tertiary = TertiaryRamp(recolor, palette, colors)
    shades = _shades(palette, tertiary)
    plate_d = _detect_ii_plate_shape()

    if update_assets:
        for app_id in apps:
            tonal_svg = BUILDERS[app_id](shades)
            _atomic_write(ASSETS_ICONS_DIR / f"ii-{app_id}.svg", tonal_svg)
        print(json.dumps({"ok": True, "updatedAssets": list(apps)}))
        return

    fp_data = {
        "v": 11,
        "default": use_default,
        "keys": palette.fingerprint(),
        "t": shades["t_mid"],
        "plate": hashlib.sha1(plate_d.encode()).hexdigest()[:10],
    }
    fp_hash = hashlib.sha256(json.dumps(fp_data, sort_keys=True).encode()).hexdigest()[:16]

    def _all_present() -> bool:
        for app_id in apps:
            for suffix in (".svg", ".png", "-mono.svg", "-mono.png", "-iipack.svg", "-iipack.png"):
                if not (GENERATED_DIR / f"ii-{app_id}{suffix}").exists():
                    return False
        return OUT_META_JSON.exists()

    if not force and _all_present():
        try:
            prev = json.loads(OUT_META_JSON.read_text(encoding="utf-8"))
            if prev.get("hash") == fp_hash:
                print(json.dumps({"ok": True, "cached": True, "hash": fp_hash, "apps": list(apps)}))
                return
        except Exception:
            pass

    glyph_hex = _hex(_rgb(palette, recolor.ToneMap.GLYPH_TONE, 1.0))
    plate_glyph_hex = _hex(_rgb(palette, min(94.0, recolor.ToneMap.PLATE_TONE + 62.0), 1.0))
    GENERATED_DIR.mkdir(parents=True, exist_ok=True)
    results = {}

    for app_id in apps:
        out_logo_svg = GENERATED_DIR / f"ii-{app_id}.svg"
        out_logo_png = GENERATED_DIR / f"ii-{app_id}.png"
        out_mono_svg = GENERATED_DIR / f"ii-{app_id}-mono.svg"
        out_mono_png = GENERATED_DIR / f"ii-{app_id}-mono.png"
        out_iipack_svg = GENERATED_DIR / f"ii-{app_id}-iipack.svg"
        out_iipack_png = GENERATED_DIR / f"ii-{app_id}-iipack.png"

        tonal_svg = BUILDERS[app_id](shades)
        _atomic_write(out_logo_svg, tonal_svg)
        tmp_png = out_logo_png.with_suffix(".tmp.png")
        rasterize_svg(out_logo_svg, tmp_png, size=512)
        os.replace(tmp_png, out_logo_png)

        source_mono = ASSETS_ICONS_DIR / f"ii-{app_id}-symbolic.svg"
        iipack_svg = tonal_svg
        if source_mono.exists():
            mono_src = source_mono.read_text(encoding="utf-8")
            mono_recolored = _recolor_mono_svg(mono_src, glyph_hex)
            _atomic_write(out_mono_svg, mono_recolored)
            tmp_mpng = out_mono_png.with_suffix(".tmp.png")
            rasterize_svg(out_mono_svg, tmp_mpng, size=256)
            os.replace(tmp_mpng, out_mono_png)

            plate_mono_recolored = _recolor_mono_svg(mono_src, plate_glyph_hex)
            iipack_svg = _build_ii_icon_pack_svg(recolor, palette, plate_mono_recolored, plate_d)
            _atomic_write(out_iipack_svg, iipack_svg)
            tmp_ippng = out_iipack_png.with_suffix(".tmp.png")
            rasterize_svg(out_iipack_svg, tmp_ippng, size=256)
            os.replace(tmp_ippng, out_iipack_png)

        try:
            _sync_system_icons(recolor, app_id, tonal_svg, iipack_svg)
        except Exception:
            pass

        results[app_id] = {
            "logoPng": str(out_logo_png),
            "monoPng": str(out_mono_png),
            "iiPackPng": str(out_iipack_png),
        }

    _atomic_write(OUT_META_JSON, json.dumps({"hash": fp_hash, "keys": palette.fingerprint(), "apps": list(apps)}, indent=2))
    print(json.dumps({"ok": True, "cached": False, "hash": fp_hash, "results": results}))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--app", choices=APPS, help="Render only a single app")
    ap.add_argument("--default", action="store_true", help="Use default II purple palette")
    ap.add_argument("--update-assets", action="store_true", help="Update repo default assets/icons/ii-*.svg")
    ap.add_argument("--force", action="store_true", help="Skip cache check and regenerate")
    args = ap.parse_args()

    target_apps = [args.app] if args.app else list(APPS)
    generate(target_apps, use_default=(args.default or args.update_assets), force=args.force, update_assets=args.update_assets)


if __name__ == "__main__":
    main()
