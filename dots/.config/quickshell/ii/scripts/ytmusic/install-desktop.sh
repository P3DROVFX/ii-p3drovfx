#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")"
apps="${XDG_DATA_HOME:-$HOME/.local/share}/applications"
python3 ../apps/render_app_icons.py --app music --force
desktop-file-validate ii-music.desktop
install -Dm644 ii-music.desktop "$apps/ii-music.desktop"
if command -v update-desktop-database >/dev/null; then
    update-desktop-database "$apps"
fi
