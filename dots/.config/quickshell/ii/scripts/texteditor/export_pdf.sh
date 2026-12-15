#!/usr/bin/env bash
# Export Markdown content to PDF via pandoc (only when pandoc is installed).
set -euo pipefail

if ! command -v pandoc >/dev/null 2>&1; then
    echo "pandoc is not installed" >&2
    exit 1
fi

target_path="${1:-}"
content="${2:-}"
if [[ -z "$target_path" ]]; then
    echo "missing target PDF path" >&2
    exit 2
fi

printf '%s' "$content" | pandoc -f gfm -o "$target_path"
