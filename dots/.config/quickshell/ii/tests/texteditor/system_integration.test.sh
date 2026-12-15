#!/usr/bin/env bash
# Sandboxed test for scripts/texteditor/system_integration.sh (§10.1).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SCRIPT="$REPO_ROOT/scripts/texteditor/system_integration.sh"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

export HOME="$TMP/home"
export XDG_CONFIG_HOME="$HOME/.config"
export XDG_DATA_HOME="$HOME/.local/share"
export XDG_STATE_HOME="$HOME/.local/state"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$TMP/bin"

# Seed initial mimeapps.list with a previous Markdown & text editor
cat > "$XDG_CONFIG_HOME/mimeapps.list" <<'EOF'
[Default Applications]
text/markdown=org.gnome.TextEditor.desktop;
text/x-markdown=org.gnome.TextEditor.desktop;
text/plain=org.gnome.TextEditor.desktop;
EOF
cp "$XDG_CONFIG_HOME/mimeapps.list" "$TMP/mimeapps.initial"

# Fake xdg-mime reading/writing $XDG_CONFIG_HOME/mimeapps.list
cat > "$TMP/bin/xdg-mime" <<'EOF'
#!/usr/bin/env python3
import os, sys

mimeapps = os.path.join(os.environ["XDG_CONFIG_HOME"], "mimeapps.list")
args = sys.argv[1:]

def load():
    m = {}
    if os.path.isfile(mimeapps):
        for line in open(mimeapps, "r", encoding="utf-8"):
            s = line.strip()
            if "=" in s and not s.startswith("["):
                k, _, v = s.partition("=")
                parts = [p for p in v.split(";") if p]
                if parts:
                    m[k] = parts[0]
    return m

def save(m):
    with open(mimeapps, "w", encoding="utf-8") as f:
        f.write("[Default Applications]\n")
        for k in sorted(m.keys()):
            f.write(f"{k}={m[k]};\n")

if len(args) >= 3 and args[0] == "query" and args[1] == "default":
    print(load().get(args[2], ""))
elif len(args) >= 3 and args[0] == "default":
    desktop = args[1]
    m = load()
    for mime in args[2:]:
        m[mime] = desktop
    save(m)
else:
    sys.exit(2)
EOF
chmod +x "$TMP/bin/xdg-mime"
export PATH="$TMP/bin:$PATH"

check_json() {
    local json="$1"
    local expr="$2"
    python3 -c "import json, sys; d=json.loads(sys.argv[1]); assert ($expr), f'Assertion failed: {d}'" "$json"
}

# 1. Initial status
s0="$(bash "$SCRIPT" status)"
check_json "$s0" "d['ok'] and not d['desktopInstalled'] and not d['defaultMarkdown']"

# 2. Install desktop
s1="$(bash "$SCRIPT" install-desktop)"
check_json "$s1" "d['desktopInstalled'] and d['showInLauncher']"
test -f "$XDG_DATA_HOME/applications/ii-texteditor.desktop"
test -L "$HOME/.local/bin/ii-texteditor"

# 3. Enable default markdown
s2="$(bash "$SCRIPT" enable-default markdown)"
check_json "$s2" "d['defaultMarkdown'] and d['previousMarkdown'] == 'org.gnome.TextEditor.desktop'"

# 4. Enable default text
s3="$(bash "$SCRIPT" enable-default text)"
check_json "$s3" "d['defaultText'] and d['previousText'] == 'org.gnome.TextEditor.desktop'"

# 5. Disable default markdown -> restores org.gnome.TextEditor.desktop
s4="$(bash "$SCRIPT" disable-default markdown)"
check_json "$s4" "not d['defaultMarkdown'] and d['currentMarkdown'] == 'org.gnome.TextEditor.desktop'"

# 6. Uninstall desktop -> disables remaining text default and removes files
s5="$(bash "$SCRIPT" uninstall-desktop)"
check_json "$s5" "not d['desktopInstalled'] and not d['defaultText'] and d['currentText'] == 'org.gnome.TextEditor.desktop'"
test ! -e "$XDG_DATA_HOME/applications/ii-texteditor.desktop"
test ! -e "$HOME/.local/bin/ii-texteditor"

# Verify mimeapps.list matches initial handlers
diff -u <(sort "$TMP/mimeapps.initial") <(sort "$XDG_CONFIG_HOME/mimeapps.list")

echo "system_integration.test.sh: PASS"
