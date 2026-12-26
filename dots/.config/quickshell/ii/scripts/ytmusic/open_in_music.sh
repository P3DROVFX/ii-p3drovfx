#!/usr/bin/env bash
# Desktop entry wrapper for ii Music.
set -eu
base=$(cd "$(dirname "$0")" && pwd -P)
exec "$base/launch.sh" -- "$@"
