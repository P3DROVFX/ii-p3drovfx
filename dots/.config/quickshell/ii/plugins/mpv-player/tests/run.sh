#!/usr/bin/env bash
set -euo pipefail

TESTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/ii-video-work"
PLUGIN_PREFIX="$WORK_DIR/qml"
TEST_BUILD="$WORK_DIR/test-build"
MEDIA_DIR="$WORK_DIR/test-media"
RUN_DIR="$WORK_DIR/test-runtime"

mkdir -p "$MEDIA_DIR" "$RUN_DIR"
chmod 700 "$RUN_DIR"

# Generate synthetic test media (idempotent)
if [[ ! -f "$MEDIA_DIR/sample.mkv" ]]; then
    cat > "$MEDIA_DIR/chapters.ffmeta" <<'EOF'
;FFMETADATA1
[CHAPTER]
TIMEBASE=1/1000
START=0
END=2000
title=Part 1
[CHAPTER]
TIMEBASE=1/1000
START=2000
END=4000
title=Part 2
EOF
    cat > "$MEDIA_DIR/sub1.srt" <<'EOF'
1
00:00:00,000 --> 00:00:03,500
Subtitle Track 1
EOF
    cat > "$MEDIA_DIR/sub2.srt" <<'EOF'
1
00:00:00,000 --> 00:00:03,500
Subtitle Track 2
EOF
    cat > "$MEDIA_DIR/ext.srt" <<'EOF'
1
00:00:00,000 --> 00:00:03,500
External Subtitle
EOF
    ffmpeg -y -hide_banner -loglevel error \
        -f lavfi -i testsrc2=duration=4:size=320x180:rate=25 \
        -f lavfi -i sine=frequency=440:duration=4 \
        -f lavfi -i sine=frequency=880:duration=4 \
        -i "$MEDIA_DIR/sub1.srt" \
        -i "$MEDIA_DIR/sub2.srt" \
        -i "$MEDIA_DIR/chapters.ffmeta" \
        -map 0:v -map 1:a -map 2:a -map 3:s -map 4:s -map_metadata 5 \
        -c:v libx264 -preset ultrafast -g 25 -pix_fmt yuv420p \
        -c:a aac -c:s srt \
        -metadata:s:a:0 language=eng -metadata:s:a:0 title="English" \
        -metadata:s:a:1 language=por -metadata:s:a:1 title="Portugues" \
        -metadata:s:s:0 language=eng -metadata:s:s:1 language=por \
        "$MEDIA_DIR/sample.mkv"
fi

if [[ ! -f "$MEDIA_DIR/sample.webm" ]]; then
    ffmpeg -y -hide_banner -loglevel error \
        -f lavfi -i testsrc=duration=2:size=320x180:rate=25 \
        -f lavfi -i sine=frequency=330:duration=2 \
        -c:v libvpx -b:v 200k -g 25 -c:a libvorbis \
        "$MEDIA_DIR/sample.webm"
fi

head -c 8192 "$MEDIA_DIR/sample.mkv" > "$MEDIA_DIR/truncated.mkv"
echo "not a video file" > "$MEDIA_DIR/notvideo.txt"

# Build test runner
generator=()
command -v ninja >/dev/null && generator=(-G Ninja)
cmake -S "$TESTS_DIR" -B "$TEST_BUILD" "${generator[@]}" -DCMAKE_BUILD_TYPE=Release >/dev/null
cmake --build "$TEST_BUILD" -j4 >/dev/null

# Run inside isolated dbus + headless kwin_wayland
XDG_RUNTIME_DIR="$RUN_DIR" \
HOME="$RUN_DIR/home" \
XDG_CONFIG_HOME="$RUN_DIR/config" \
XDG_CACHE_HOME="$RUN_DIR/cache" \
QML_IMPORT_PATH="$PLUGIN_PREFIX" \
II_VIDEO_AO=null \
dbus-run-session -- bash -c '
    mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME"
    kwin_wayland --virtual --no-lockscreen --no-global-shortcuts --socket ii-video-test >/dev/null 2>&1 &
    KWIN_PID=$!
    trap "kill $KWIN_PID 2>/dev/null || true; wait $KWIN_PID 2>/dev/null || true" EXIT

    for _ in $(seq 1 50); do
        [[ -S "$XDG_RUNTIME_DIR/ii-video-test" ]] && break
        sleep 0.1
    done

    export WAYLAND_DISPLAY=ii-video-test
    export QT_QPA_PLATFORM=wayland

    echo "=== OpenGL RHI full suite ==="
    QSG_RHI_BACKEND=opengl "'"$TEST_BUILD"'/mpvplayer_test" "'"$MEDIA_DIR"'"

    echo "=== Software RHI fallback check ==="
    QT_QUICK_BACKEND=software "'"$TEST_BUILD"'/mpvplayer_test" --test-software
'
