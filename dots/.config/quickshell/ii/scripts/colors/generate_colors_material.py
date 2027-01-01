#!/usr/bin/env -S\_/bin/sh\_-c\_"source\_\$(eval\_echo\_\$ILLOGICAL_IMPULSE_VIRTUAL_ENV)/bin/activate&&exec\_python\_-E\_"\$0"\_"\$@""
import argparse
import math
import json
import re
import sys
from PIL import Image
from materialyoucolor.quantize import QuantizeCelebi
from materialyoucolor.score.score import Score
from materialyoucolor.hct import Hct
from materialyoucolor.dynamiccolor.material_dynamic_colors import MaterialDynamicColors
from materialyoucolor.utils.color_utils import (rgba_from_argb, argb_from_rgb, argb_from_rgba)
from materialyoucolor.utils.math_utils import (sanitize_degrees_double, difference_degrees, rotation_direction)

parser = argparse.ArgumentParser(description='Color generation script')
parser.add_argument('--path', type=str, default=None, help='generate colorscheme from image')
parser.add_argument('--size', type=int , default=128 , help='bitmap image size')
parser.add_argument('--color', type=str, default=None, help='generate colorscheme from color')
parser.add_argument('--palette', type=argparse.FileType('r'), help='use the shell\'s flat colors.json for terminal colors')
parser.add_argument('--palette-mode', choices=['dark', 'light'], help='shell mode when it differs from the terminal mode')
parser.add_argument('--mode', type=str, choices=['dark', 'light'], default='dark', help='dark or light mode')
parser.add_argument('--scheme', type=str, default='vibrant', help='material scheme to use')
parser.add_argument('--smart', action='store_true', default=False, help='decide scheme type based on image color')
parser.add_argument('--transparency', type=str, choices=['opaque', 'transparent'], default='opaque', help='enable transparency')
parser.add_argument('--termscheme', type=str, default=None, help='JSON file containg the terminal scheme for generating term colors')
parser.add_argument('--harmony', type=float , default=0.8, help='(0-1) Color hue shift towards accent')
parser.add_argument('--harmonize_threshold', type=float , default=100, help='(0-180) Max threshold angle to limit color hue shift')
parser.add_argument('--term_fg_boost', type=float , default=0.35, help='Make terminal foreground more different from the background')
parser.add_argument('--blend_bg_fg', action='store_true', default=False, help='Shift terminal background or foreground towards accent')
parser.add_argument('--cache', type=str, default=None, help='file path to store the generated color')
parser.add_argument('--debug', action='store_true', default=False, help='debug mode')
parser.add_argument('--preview', action='store_true', help='preview the generated colorscheme and returns three accent colors to be previewed in the UI')
parser.add_argument('--all-previews', type=str, default=None, help='generate preview colors for all schemes and save to json file')
parser.add_argument('--request-token', type=str, default=None, help='file whose content must still equal --request-value when the all-previews write completes')
parser.add_argument('--request-value', type=str, default=None, help='token this invocation was launched with, used to detect a superseding wallpaper switch')
args = parser.parse_args()

rgba_to_hex = lambda rgba: "#{:02X}{:02X}{:02X}".format(rgba[0], rgba[1], rgba[2])
argb_to_hex = lambda argb: "#{:02X}{:02X}{:02X}".format(*map(round, rgba_from_argb(argb)))
hex_to_argb = lambda hex_code: argb_from_rgb(int(hex_code[1:3], 16), int(hex_code[3:5], 16), int(hex_code[5:], 16))
display_color = lambda rgba : "\x1B[38;2;{};{};{}m{}\x1B[0m".format(rgba[0], rgba[1], rgba[2], "\x1b[7m   \x1b[7m")

def calculate_optimal_size (width: int, height: int, bitmap_size: int) -> (int, int):
    image_area = width * height;
    bitmap_area = bitmap_size ** 2
    scale = math.sqrt(bitmap_area/image_area) if image_area > bitmap_area else 1
    new_width = round(width * scale)
    new_height = round(height * scale)
    if new_width == 0:
        new_width = 1
    if new_height == 0:
        new_height = 1
    return new_width, new_height

def harmonize (design_color: int, source_color: int, threshold: float = 35, harmony: float = 0.5) -> int:
    from_hct = Hct.from_int(design_color)
    to_hct = Hct.from_int(source_color)
    difference_degrees_ = difference_degrees(from_hct.hue, to_hct.hue)
    rotation_degrees = min(difference_degrees_ * harmony, threshold)
    output_hue = sanitize_degrees_double(
        from_hct.hue + rotation_degrees * rotation_direction(from_hct.hue, to_hct.hue)
    )
    return Hct.from_hct(output_hue, from_hct.chroma, from_hct.tone).to_int()

def boost_chroma_tone (argb: int, chroma: float = 1, tone: float = 1) -> int:
    hct = Hct.from_int(argb)
    return Hct.from_hct(hct.hue, hct.chroma * chroma, hct.tone * tone).to_int()

def resolve_auto_scheme(image_path):
    """Mirror switchwall's `auto` handling: pick the scheme from the image's
    colourfulness via scheme_for_image.py (single source of truth). Without an
    image, or if that helper can't be imported, fall back to tonal spot."""
    if not image_path:
        return 'scheme-tonal-spot'
    try:
        import os as _os
        _dir = _os.path.dirname(_os.path.abspath(__file__))
        if _dir not in sys.path:
            sys.path.insert(0, _dir)
        import scheme_for_image
        img = scheme_for_image.load_and_resize_image(image_path)
        if img is None:
            return 'scheme-tonal-spot'
        return scheme_for_image.pick_scheme(scheme_for_image.image_colorfulness(img))
    except Exception as e:
        print(f"Auto scheme detection failed ({e}); using tonal spot", file=sys.stderr)
        return 'scheme-tonal-spot'

darkmode = (args.mode == 'dark')
transparent = (args.transparency == 'transparent')

palette = {}
if args.palette is not None:
    with args.palette as file:
        palette = {
            re.sub(r'_([a-z])', lambda match: match[1].upper(), role): value
            for role, value in json.load(file).items()
            if isinstance(value, str) and re.fullmatch(r'#[0-9a-fA-F]{6}', value)
        }
    if 'primary' not in palette:
        parser.error('--palette requires a primary color')

def _open_image_compat(path):
    try:
        return Image.open(path)
    except Exception:
        import io
        import subprocess
        png_bytes = subprocess.check_output(
            ["ffmpeg", "-v", "error", "-nostdin", "-i", path, "-frames:v", "1", "-f", "image2pipe", "-vcodec", "png", "-"],
            stderr=subprocess.DEVNULL,
        )
        return Image.open(io.BytesIO(png_bytes))

if palette:
    hct = Hct.from_int(hex_to_argb(palette['primary']))
elif args.path is not None:
    image = _open_image_compat(args.path)

    if image.format == "GIF":
        image.seek(1)

    if image.mode in ["L", "P"]:
        image = image.convert('RGB')
    wsize, hsize = image.size
    wsize_new, hsize_new = calculate_optimal_size(wsize, hsize, args.size)
    if wsize_new < wsize or hsize_new < hsize:
        image = image.resize((wsize_new, hsize_new), Image.Resampling.BICUBIC)
    colors = QuantizeCelebi(list(image.getdata()), 128)
    argb = Score.score(colors)[0]

    if args.cache is not None:
        with open(args.cache, 'w') as file:
            file.write(argb_to_hex(argb))
    hct = Hct.from_int(argb)
    if(args.smart):
        if(hct.chroma < 20):
            args.scheme = 'neutral'
elif args.color is not None:
    argb = hex_to_argb(args.color)
    hct = Hct.from_int(argb)
else:
    import os
    config_file = os.path.expanduser("~/.config/illogical-impulse/config.json")
    wall_path = None
    if os.path.isfile(config_file):
        try:
            with open(config_file, 'r') as f:
                c_data = json.load(f)
                wall_path = c_data.get("background", {}).get("wallpaperPath")
        except Exception:
            pass
    if wall_path and os.path.isfile(wall_path):
        try:
            image = _open_image_compat(wall_path)
            if image.format == "GIF":
                image.seek(1)
            if image.mode in ["L", "P"]:
                image = image.convert('RGB')
            wsize, hsize = image.size
            wsize_new, hsize_new = calculate_optimal_size(wsize, hsize, args.size)
            if wsize_new < wsize or hsize_new < hsize:
                image = image.resize((wsize_new, hsize_new), Image.Resampling.BICUBIC)
            colors = QuantizeCelebi(list(image.getdata()), 128)
            argb = Score.score(colors)[0]
            hct = Hct.from_int(argb)
        except Exception:
            argb = hex_to_argb("#3b82f6")
            hct = Hct.from_int(argb)
    else:
        argb = hex_to_argb("#3b82f6")
        hct = Hct.from_int(argb)

if args.all_previews:
    import os
    auto_scheme = resolve_auto_scheme(args.path)

    def get_scheme_class(name):
        if name == 'scheme-auto':
            name = auto_scheme
        if name == 'scheme-tonal-spot':
            from materialyoucolor.scheme.scheme_tonal_spot import SchemeTonalSpot as S
        elif name == 'scheme-fruit-salad':
            from materialyoucolor.scheme.scheme_fruit_salad import SchemeFruitSalad as S
        elif name == 'scheme-expressive':
            from materialyoucolor.scheme.scheme_expressive import SchemeExpressive as S
        elif name == 'scheme-monochrome':
            from materialyoucolor.scheme.scheme_monochrome import SchemeMonochrome as S
        elif name == 'scheme-rainbow':
            from materialyoucolor.scheme.scheme_rainbow import SchemeRainbow as S
        elif name == 'scheme-neutral':
            from materialyoucolor.scheme.scheme_neutral import SchemeNeutral as S
        elif name in ('scheme-fidelity', 'scheme-intense'):
            from materialyoucolor.scheme.scheme_fidelity import SchemeFidelity as S
        elif name == 'scheme-content':
            from materialyoucolor.scheme.scheme_content import SchemeContent as S
        elif name == 'scheme-vibrant':
            from materialyoucolor.scheme.scheme_vibrant import SchemeVibrant as S
        else:
            from materialyoucolor.scheme.scheme_tonal_spot import SchemeTonalSpot as S
        return S

    all_schemes = ['scheme-auto', 'scheme-content', 'scheme-tonal-spot', 'scheme-fidelity', 'scheme-intense', 'scheme-vibrant', 'scheme-fruit-salad', 'scheme-expressive', 'scheme-rainbow', 'scheme-neutral', 'scheme-monochrome']
    previews = {}
    for s_name in all_schemes:
        SClass = get_scheme_class(s_name)
        s_obj = SClass(hct, darkmode, 0.0)
        m_colors = {}
        for c_key in vars(MaterialDynamicColors).keys():
            c_item = getattr(MaterialDynamicColors, c_key)
            if hasattr(c_item, "get_hct"):
                m_colors[c_key] = rgba_to_hex(c_item.get_hct(s_obj).to_rgba())

        if s_name == 'scheme-intense':
            _intense_accent_tokens = ['primary', 'primaryContainer', 'secondary']
            _accent_factor = 3.0 if not darkmode else 2.5
            for token in _intense_accent_tokens:
                if token in m_colors:
                    argb_val = hex_to_argb(m_colors[token])
                    m_colors[token] = argb_to_hex(boost_chroma_tone(argb_val, chroma=_accent_factor))

        previews[s_name] = {
            "primary": m_colors.get("primary", "transparent"),
            "primary_container": m_colors.get("primaryContainer", "transparent"),
            "secondary": m_colors.get("secondary", "transparent"),
            "tertiary": m_colors.get("tertiary", "transparent")
        }

    if args.request_token and args.request_value:
        try:
            with open(args.request_token, 'r') as f:
                current_token = f.read().strip()
        except Exception:
            current_token = None
        try:
            is_stale = current_token is not None and int(current_token) > int(args.request_value)
        except ValueError:
            is_stale = False
        if is_stale:
            print(
                "Skipping stale all-previews write (superseded by a newer wallpaper change)",
                file=sys.stderr,
            )
            sys.exit(75)

    try:
        out_dir = os.path.dirname(args.all_previews)
        if out_dir:
            os.makedirs(out_dir, exist_ok=True)
        tmp_path = args.all_previews + ".tmp"
        with open(tmp_path, 'w') as f:
            json.dump(previews, f, indent=2)
        os.replace(tmp_path, args.all_previews)
    except Exception as e:
        print(f"Error saving all previews: {e}")

if args.scheme == 'scheme-auto':
    args.scheme = resolve_auto_scheme(args.path)

if args.scheme == 'scheme-fruit-salad':
    from materialyoucolor.scheme.scheme_fruit_salad import SchemeFruitSalad as Scheme
elif args.scheme == 'scheme-expressive':
    from materialyoucolor.scheme.scheme_expressive import SchemeExpressive as Scheme
elif args.scheme == 'scheme-monochrome':
    from materialyoucolor.scheme.scheme_monochrome import SchemeMonochrome as Scheme
elif args.scheme == 'scheme-rainbow':
    from materialyoucolor.scheme.scheme_rainbow import SchemeRainbow as Scheme
elif args.scheme == 'scheme-tonal-spot':
    from materialyoucolor.scheme.scheme_tonal_spot import SchemeTonalSpot as Scheme
elif args.scheme == 'scheme-neutral':
    from materialyoucolor.scheme.scheme_neutral import SchemeNeutral as Scheme
elif args.scheme == 'scheme-fidelity':
    from materialyoucolor.scheme.scheme_fidelity import SchemeFidelity as Scheme
elif args.scheme == 'scheme-content':
    from materialyoucolor.scheme.scheme_content import SchemeContent as Scheme
elif args.scheme == 'scheme-vibrant':
    from materialyoucolor.scheme.scheme_vibrant import SchemeVibrant as Scheme
elif args.scheme == 'scheme-intense':
    from materialyoucolor.scheme.scheme_fidelity import SchemeFidelity as Scheme
else:
    from materialyoucolor.scheme.scheme_tonal_spot import SchemeTonalSpot as Scheme
# Generate
scheme = Scheme(hct, darkmode, 0.0)

material_colors = {}
term_colors = {}

for color in vars(MaterialDynamicColors).keys():
    color_name = getattr(MaterialDynamicColors, color)
    if hasattr(color_name, "get_hct"):
        rgba = color_name.get_hct(scheme).to_rgba()
        material_colors[color] = rgba_to_hex(rgba)

if args.scheme == 'scheme-intense':
    _intense_surface_tokens = [
        'background', 'surface', 'surfaceBright',
        'surfaceContainer', 'surfaceContainerHigh', 'surfaceContainerHighest',
        'surfaceContainerLow', 'surfaceContainerLowest', 'surfaceDim',
        'surfaceVariant',
    ]
    _surface_factor = 10.0 if not darkmode else 7.0
    for token in _intense_surface_tokens:
        if token in material_colors:
            argb = hex_to_argb(material_colors[token])
            material_colors[token] = argb_to_hex(boost_chroma_tone(argb, chroma=_surface_factor))
    _intense_accent_tokens = [
        'primary', 'primaryContainer', 'primaryFixed', 'primaryFixedDim',
        'secondary', 'secondaryContainer', 'secondaryFixed', 'secondaryFixedDim',
        'tertiary', 'tertiaryContainer', 'tertiaryFixed', 'tertiaryFixedDim',
    ]
    _accent_factor = 3.0 if not darkmode else 2.5
    for token in _intense_accent_tokens:
        if token in material_colors:
            argb = hex_to_argb(material_colors[token])
            material_colors[token] = argb_to_hex(boost_chroma_tone(argb, chroma=_accent_factor))

# Extended material
if darkmode == True:
    material_colors['success'] = '#B5CCBA'
    material_colors['onSuccess'] = '#213528'
    material_colors['successContainer'] = '#374B3E'
    material_colors['onSuccessContainer'] = '#D1E9D6'
else:
    material_colors['success'] = '#4F6354'
    material_colors['onSuccess'] = '#FFFFFF'
    material_colors['successContainer'] = '#D1E8D5'
    material_colors['onSuccessContainer'] = '#0C1F13'

if args.preview:
    print(json.dumps({
        "primary": material_colors.get("primary"),
        "primary_container": material_colors.get("primaryContainer"),
        "secondary": material_colors.get("secondary"),
        "tertiary": material_colors.get("tertiary")
    }))
    exit(0)

# Terminal Colors
use_palette_roles = palette and (args.palette_mode or args.mode) == args.mode
if use_palette_roles:
    material_colors.update(palette)

if args.termscheme is not None:
    with open(args.termscheme, 'r') as f:
        json_termscheme = f.read()
    term_source_colors = json.loads(json_termscheme)['dark' if darkmode else 'light']

    primary_color_argb = hex_to_argb(palette.get('primary', material_colors.get('primary_paletteKeyColor', '#ffffff')))
    
for color, val in term_source_colors.items():
        if(args.scheme == 'monochrome') :
            term_colors[color] = val
            continue
        if args.blend_bg_fg and color == "term0":
            harmonized = boost_chroma_tone(hex_to_argb(material_colors['surfaceContainerLow']), 1.2, 0.95)
        elif args.blend_bg_fg and color == "term15":
            harmonized = boost_chroma_tone(hex_to_argb(material_colors['onSurface']), 3, 1)
        else:
            harmonized = harmonize(hex_to_argb(val), primary_color_argb, args.harmonize_threshold, args.harmony)
            harmonized = boost_chroma_tone(harmonized, 1, 1 + (args.term_fg_boost * (1 if darkmode else -1)))
        term_colors[color] = argb_to_hex(harmonized)

if use_palette_roles:
    term_colors['term0'] = palette.get('surface', palette.get('background', term_colors['term0']))
    term_colors['term7'] = palette.get('onSurface', palette.get('onBackground', term_colors['term7']))

# Define high-contrast semantic mappings to prevent invisible text in light mode
if darkmode:
    term_colors['term_bg'] = term_colors['term0']
    term_colors['term_fg'] = term_colors['term7']
    term_colors['ansi0'] = term_colors['term0']
    term_colors['ansi7'] = term_colors['term7']
    term_colors['ansi8'] = term_colors['term8']
    term_colors['ansi15'] = term_colors['term15']
else:
    term_colors['term_bg'] = term_colors['term0']      # light background
    term_colors['term_fg'] = term_colors['term7']      # dark foreground
    term_colors['ansi0'] = term_colors['term7']        # dark black
    term_colors['ansi7'] = term_colors['term0']        # light white
    term_colors['ansi8'] = term_colors['term8']        # dark grey
    term_colors['ansi15'] = term_colors['term0']       # light white



if args.debug == False:
    print(f"$darkmode: {darkmode};")
    print(f"$transparent: {transparent};")
    for color, code in material_colors.items():
        print(f"${color}: {code};")
    for color, code in term_colors.items():
        print(f"${color}: {code};")
else:
    if args.path is not None:
        print('\n--------------Image properties-----------------')
        print(f"Image size: {wsize} x {hsize}")
        print(f"Resized image: {wsize_new} x {hsize_new}")
    print('\n---------------Selected color------------------')
    print(f"Dark mode: {darkmode}")
    print(f"Scheme: {args.scheme}")
    print(f"Accent color: {display_color(rgba_from_argb(argb))} {argb_to_hex(argb)}")
    print(f"HCT: {hct.hue:.2f}  {hct.chroma:.2f}  {hct.tone:.2f}")
    print('\n---------------Material colors-----------------')
    for color, code in material_colors.items():
        rgba = rgba_from_argb(hex_to_argb(code))
        print(f"{color.ljust(32)} : {display_color(rgba)}  {code}")
    print('\n----------Harmonize terminal colors------------')
    for color, code in term_colors.items():
        rgba = rgba_from_argb(hex_to_argb(code))
        code_source = term_source_colors[color]
        rgba_source = rgba_from_argb(hex_to_argb(code_source))
        print(f"{color.ljust(6)} : {display_color(rgba_source)} {code_source} --> {display_color(rgba)} {code}")
    print('-----------------------------------------------')
