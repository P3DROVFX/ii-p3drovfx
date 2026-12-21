#!/usr/bin/env bash
set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
runtime=$(command -v quickshell)
sandbox=$(mktemp -d /tmp/ii-calendar-sandbox.XXXXXX)
trap 'rm -rf -- "$sandbox"' EXIT

# New configuration and runtime namespace. The host calendar database and
# Wayland compositor are never used. Shared QML sources are read through links.
for variant in light dark-glass; do
    profile="$sandbox/$variant"
    cp -as "$repo" "$profile"
    entry="$profile/apps/calendar-sandbox.qml"
    probe="$profile/apps/CalendarSandboxProbe.qml"
    cp "$repo/tests/calendarSandbox/CalendarSandboxProbe.qml" "$probe"
    python3 - "$repo/apps/calendar.qml" "$entry" <<'PY'
from pathlib import Path
from sys import argv
source = Path(argv[1]).read_text()
hook = """
    CalendarSandboxProbe {
        calendarWindow: root
        banner: authBanner
        dismissControl: dismissButton
        wide: Quickshell.env("II_CALENDAR_SANDBOX_WIDE") === "1"
    }
"""
Path(argv[2]).write_text(source[:source.rfind("}")] + hook + "}\n")
PY

    export XDG_CONFIG_HOME="$profile/config" XDG_STATE_HOME="$profile/state"
    export XDG_CACHE_HOME="$profile/cache" XDG_DATA_HOME="$profile/data"
    export XDG_RUNTIME_DIR="$profile/runtime" QT_QPA_PLATFORM=offscreen
    export QT_QUICK_BACKEND=software II_CALENDAR_INITIAL_MODE=week TZ=UTC
    export VDIRSYNCER_CONFIG="$profile/config/vdirsyncer/config"
    unset WAYLAND_DISPLAY DISPLAY
    export II_CALENDAR_SANDBOX_WIDE=0
    if [[ $variant = dark-glass ]]; then
        export II_CALENDAR_SANDBOX_WIDE=1
    fi
    mkdir -pm 700 "$XDG_RUNTIME_DIR"
    mkdir -p "$XDG_CONFIG_HOME"/{khal,illogical-impulse,vdirsyncer} \
        "$XDG_STATE_HOME"/quickshell/user/{apps,generated} "$profile/store"
    : > "$VDIRSYNCER_CONFIG"
    printf '{}' > "$XDG_STATE_HOME/quickshell/states.json"
    printf '[]' > "$XDG_STATE_HOME/quickshell/user/todo.json"
    printf '{"items":[]}' > "$XDG_STATE_HOME/quickshell/user/reminders.json"
    printf '{}' > "$XDG_STATE_HOME/quickshell/user/generated/google_calendar_colors.json"
    printf '{"version":1,"entries":[]}' > "$XDG_STATE_HOME/quickshell/user/timetable-event-notes.json"
    cat > "$XDG_CONFIG_HOME/khal/config" <<CONFIG
[calendars]
[[sandbox]]
path = $profile/store
type = calendar
[locale]
local_timezone = UTC
default_timezone = UTC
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
    python3 - "$variant" "$XDG_CONFIG_HOME" "$XDG_STATE_HOME" <<'PY'
import json
import sys
from pathlib import Path
variant, config, state = sys.argv[1:]
glass = variant == "dark-glass"
fonts = dict.fromkeys(["main", "numbers", "title", "iconNerd", "monospace", "reading", "expressive"], "Sans Serif")
options = {
    "appearance": {"roundingValue": 24, "sharpMode": False, "animationMultiplier": 0.1, "fonts": fonts,
                   "transparency": {"enable": glass, "backgroundTransparency": .35, "contentTransparency": .65}},
    "calendar": {"holidays": {"enable": False, "showInMonthView": False},
                 "timetable": {"defaultCalendar": "sandbox", "imports": {"enable": False,
                     "gmailIcs": {"enable": False}, "outlook": {"enable": False, "icsAttachments": {"enable": False}}}}},
    "time": {"format": "hh:mm", "firstDayOfWeek": 0},
    "bar": {"sizes": {"height": 40, "width": 40}, "tooltips": {"enableTooltips": False}},
    "dock": {"height": 48},
    "interactions": {"scrolling": {}},
    "search": {"appearance": {"accentPanels": False}},
    "language": {"ui": "en_US"},
}
palette = {
    "darkmode": glass,
    "background": "#200f00" if glass else "#fcf8f4",
    "surface": "#18120e" if glass else "#fcf8f4",
    "surface_container": "#251810" if glass else "#f1ebe4",
    "surface_container_low": "#1f1711" if glass else "#f6f0eb",
    "surface_container_high": "#33251a" if glass else "#ebe1d9",
    "surface_container_highest": "#403126" if glass else "#e5dcd4",
    "on_surface": "#f1e2d8" if glass else "#231913",
    "on_surface_variant": "#d4beb0" if glass else "#594337",
    "primary": "#ffb778" if glass else "#844e24",
    "on_primary": "#46270c" if glass else "#ffffff",
    "primary_container": "#633b17" if glass else "#ffdbc2",
    "on_primary_container": "#ffdcbf" if glass else "#301500",
    "secondary_container": "#594230" if glass else "#ffdeca",
    "on_secondary_container": "#ffdeca" if glass else "#2c1a0f",
}
Path(config, "illogical-impulse/config.json").write_text(json.dumps(options))
Path(state, "quickshell/user/generated/colors.json").write_text(json.dumps(palette))
PY
    echo "Calendar sandbox · $variant"
    timeout 22 "$runtime" --no-color -p "$entry" > "$profile/check.log" 2>&1 || {
        cat "$profile/check.log"
        exit 1
    }
    if ! rg 'CALENDAR SANDBOX PASS' "$profile/check.log" ||
        rg 'CALENDAR SANDBOX FAIL|TypeError|ReferenceError|Binding loop|Unable to assign|failed to load' "$profile/check.log" |
        sed -E 's@^.*filevfs/qs/@@' | sort -u | rg .; then
        cat "$profile/check.log"
        exit 1
    fi
    python3 - "$XDG_STATE_HOME/quickshell/user/apps/calendar.json" <<'PYTEST'
import json
import sys
from pathlib import Path
preferences = json.loads(Path(sys.argv[1]).read_text())
assert preferences["view"] == "month"
assert preferences["month"]["density"] == "comfortable"
PYTEST
done
