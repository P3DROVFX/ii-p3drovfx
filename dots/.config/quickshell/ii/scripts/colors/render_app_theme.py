#!/usr/bin/env python3
"""Render a configured Matugen app theme from the shell's flat palette."""

import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import tomllib

from matugen_templates import config_path, expand, matugen_command, toml_key, toml_string

HEX_COLOR = re.compile(r"#[0-9a-fA-F]{6}")


def palette_mode(palette: dict) -> str:
    dark = palette.get("darkmode")
    if isinstance(dark, bool):
        return "dark" if dark else "light"
    background = palette.get("background") or palette.get("surface")
    if isinstance(background, str) and HEX_COLOR.fullmatch(background):
        rgb = bytes.fromhex(background[1:])
        return "dark" if min(rgb) + max(rgb) < 255 else "light"
    return "dark"


def render(name: str, palette_path: Path, mode: str) -> None:
    config_file = config_path()
    if not config_file.is_file():
        return
    with config_file.open("rb") as file:
        config = tomllib.load(file)
    template = config.get("templates", {}).get(name)
    if not template:
        return

    palette_text = palette_path.read_text()
    colors = json.loads(palette_text)
    if mode == "auto":
        mode = palette_mode(colors)
    palette = {
        role: value for role, value in colors.items()
        if isinstance(value, str) and HEX_COLOR.fullmatch(value)
    }
    source_color = palette.get("source_color") or palette["primary"]
    output = expand(template["output_path"])
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=f".ii-{name}-", dir=output.parent) as tmp:
        work = Path(tmp)
        rendered = work / f"theme{output.suffix}"
        isolated_config = work / "config.toml"
        dump_path = work / "palette.json"
        lines = ["[config]", "version_check = false", "[config.custom_colors]"]
        for key, value in config.get("config", {}).get("custom_colors", {}).items():
            if isinstance(value, str):
                lines.append(f"{toml_key(key)} = {toml_string(value)}")
        lines += [
            f"[templates.{name}]",
            f"input_path = {toml_string(str(expand(template['input_path'])))}",
            f"output_path = {toml_string(str(rendered))}",
        ]
        isolated_config.write_text("\n".join(lines) + "\n")

        # Supply generated values for roles the flat palette omits.
        command = [*matugen_command(), "--config", str(isolated_config)]
        dump = json.loads(subprocess.check_output([
            *command, "color", "hex", source_color, "--mode", mode, "--dry-run", "-q", "-j", "hex",
        ], text=True))
        # Vesktop chooses its appearance independently of the shell.
        variants = ("default", "dark", "light") if name == "vesktop" else ("default", mode)
        for role, value in palette.items():
            entry = dump["colors"].get(role)
            if entry is not None:
                for variant in variants:
                    entry[variant]["color"] = value
        dump_path.write_text(json.dumps(dump))
        subprocess.run([*command, "json", str(dump_path)], check=True, stdout=subprocess.DEVNULL)

        content = rendered.read_text()
        if not content.strip():
            raise ValueError("Matugen produced an empty theme")
        if name == "vscode":
            theme = json.loads(content)
            if theme.get("type") != mode or not isinstance(theme.get("colors"), dict):
                raise ValueError("Matugen did not produce a VS Code color theme")
        elif name == "lazygit":
            if not isinstance(json.loads(content).get("gui", {}).get("theme"), dict):
                raise ValueError("Matugen did not produce a Lazygit theme")
        elif name == "yazi" and not tomllib.loads(content):
            raise ValueError("Matugen produced an empty Yazi theme")
        if palette_path.read_text() == palette_text:
            os.replace(rendered, output)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("name", choices=["vscode", "yazi", "lazygit", "vesktop", "gtk4", "mpv"])
    parser.add_argument("palette", type=Path)
    parser.add_argument("--mode", choices=["dark", "light", "auto"], required=True)
    args = parser.parse_args()
    try:
        render(args.name, args.palette, args.mode)
    except (OSError, KeyError, ValueError, subprocess.CalledProcessError) as error:
        print(f"[ii {args.name} theme] {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
