#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")"
python3 ../apps/render_app_icons.py --app music --force
python3 default_music.py install
desktop-file-validate "${XDG_DATA_HOME:-$HOME/.local/share}/applications/ii-music.desktop"
