#!/usr/bin/env bash
# Offscreen Dashboard sandbox: temp XDG dirs, seeded study.json/todo.json, an
# empty khal calendar. Grabs each step to $II_DASH_SHOTS (default: a temp dir
# printed at the end) and fails on QML errors.
#   II_DASH_STEPS="overview,tasks,habits" II_DASH_VARIANT=light|dark  run.sh
set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
runtime=$(command -v quickshell)
sandbox=$(mktemp -d /tmp/ii-dashboard-sandbox.XXXXXX)
shots=${II_DASH_SHOTS:-$sandbox/shots}
mkdir -p "$shots"
keep=${II_DASH_KEEP:-0}
[ "$keep" = 1 ] || trap 'rm -rf -- "$sandbox"' EXIT

export II_SANDBOX=1
variant=${II_DASH_VARIANT:-light}
profile="$sandbox/$variant"
cp -as "$repo" "$profile"
entry="$profile/apps/calendar-dashboard-sandbox.qml"
cp "$repo/tests/calendarDashboard/DashboardSandboxProbe.qml" "$profile/apps/DashboardSandboxProbe.qml"
python3 - "$repo/apps/calendar.qml" "$entry" <<'PY'
from pathlib import Path
from sys import argv
source = Path(argv[1]).read_text()
hook = """
    DashboardSandboxProbe {
        calendarWindow: root
        target: rootHost
    }
    Rectangle {
        parent: rootHost
        anchors.fill: parent
        z: -100
        color: Appearance.colors.colLayer0
    }
"""
Path(argv[2]).write_text(source[:source.rfind("}")] + hook + "}\n")
PY

export XDG_CONFIG_HOME="$profile/config" XDG_STATE_HOME="$profile/state"
export XDG_CACHE_HOME="$profile/cache" XDG_DATA_HOME="$profile/data"
export XDG_RUNTIME_DIR="$profile/runtime" QT_QPA_PLATFORM=offscreen
# A zone where it is early afternoon now, so the seeded events are all "today".
if [ -z "${II_DASH_TZ:-}" ]; then
    II_DASH_TZ=$(python3 -c 'import datetime as d; n = (13 - d.datetime.now(d.timezone.utc).hour + 12) % 24 - 12; print("Etc/GMT%+d" % -n if n else "UTC")')
fi
export II_CALENDAR_INITIAL_MODE=dashboard TZ=$II_DASH_TZ
export VDIRSYNCER_CONFIG="$profile/config/vdirsyncer/config"
export II_DASH_SHOTS="$shots" II_DASH_STEPS="${II_DASH_STEPS:-overview}"
mkdir -pm 700 "$XDG_RUNTIME_DIR"
mkdir -p "$XDG_CONFIG_HOME"/{khal,illogical-impulse,vdirsyncer} \
    "$XDG_STATE_HOME"/quickshell/user/{apps,generated} "$profile/store"
: > "$VDIRSYNCER_CONFIG"
printf '{}' > "$XDG_STATE_HOME/quickshell/states.json"
printf '{"items":[]}' > "$XDG_STATE_HOME/quickshell/user/reminders.json"
printf '{}' > "$XDG_STATE_HOME/quickshell/user/generated/google_calendar_colors.json"
printf '{"version":1,"entries":[]}' > "$XDG_STATE_HOME/quickshell/user/timetable-event-notes.json"
cat > "$XDG_CONFIG_HOME/khal/config" <<CONFIG
[calendars]
[[sandbox]]
path = $profile/store
type = calendar
[locale]
local_timezone = $TZ
default_timezone = $TZ
dateformat = %Y-%m-%d
longdateformat = %Y-%m-%d
timeformat = %H:%M
datetimeformat = %Y-%m-%d %H:%M
longdatetimeformat = %Y-%m-%d %H:%M
[sqlite]
path = $profile/khal.db
[default]
default_calendar = sandbox
CONFIG
python3 "$repo/tests/calendarDashboard/seed.py" "$variant" "$profile" "${II_DASH_SEED:-demo}"

# The stand-in for the live shell's IPC comes first.
export PATH="$profile/bin:$PATH"
timeout "${II_DASH_TIMEOUT:-60}" "$runtime" --no-color -p "$entry" > "$profile/check.log" 2>&1 || {
    tail -40 "$profile/check.log"
    exit 1
}
if ! rg -q 'DASHBOARD SANDBOX PASS' "$profile/check.log" ||
    rg 'TypeError|ReferenceError|Binding loop|polish\(\) loop|Unable to assign|failed to load|is not a type|Cannot assign|non-existent|Error:|unavailable|Cannot override|is not installed' "$profile/check.log" |
    sed -E 's@^.*filevfs/qs/@@' | sort -u | rg .; then
    tail -30 "$profile/check.log"
    exit 1
fi
rg 'WARN' "$profile/check.log" | rg -v 'DASHBOARD SANDBOX PASS' | sed -E 's@^.*filevfs/qs/@@' | sort -u | head -20 || true
echo "shots: $shots"
