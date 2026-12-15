#!/usr/bin/env bash
# Build and install the native Qt6 MarkdownHighlighter QML plugin for ii Text Editor.
set -euo pipefail

SELF_PATH="$(readlink -f "${BASH_SOURCE[0]}")"
SCRIPT_DIR="$(cd "$(dirname "$SELF_PATH")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
SRC_DIR="$REPO_ROOT/plugins/texteditor-highlighter"
BUILD_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/quickshell/build-texteditor-highlighter"
INSTALL_DIR="$HOME/.local/lib/qt6/qml/TextEditorHighlighter"

cmake -S "$SRC_DIR" -B "$BUILD_DIR" -G Ninja -DCMAKE_BUILD_TYPE=Release
cmake --build "$BUILD_DIR"
mkdir -p "$INSTALL_DIR"
cp -f "$BUILD_DIR/qml/TextEditorHighlighter/"* "$INSTALL_DIR/"
echo "Installed TextEditorHighlighter plugin to $INSTALL_DIR"
