#!/usr/bin/env python3
"""Plays the phone's microphone on this PC's output ("Hear yourself") while it runs.

    hear_yourself.py <source>      e.g. ii-tools-mic
    hear_yourself.py --clean       only remove what an earlier run left behind

The loopback lives exactly as long as this process and its source. module-loopback left to
itself outlives the microphone, moves to the PC's own one and piles up with the next: next to
speakers that howls. Prints "speakers" or "headphones" for the output it plays on, again when
that changes. On speakers it starts quiet, for the same reason.
"""
import json
import os
import signal
import subprocess
import sys

SOURCES = ("ii-tools-mic", "DroidCam-Mic.monitor", "alsa_output.DroidCam-Mic.monitor")
SPEAKER_VOLUME = "35%"  # the scale is cubic: about -27 dB
WORN = {"headphone", "headphones", "headset", "handset", "earpiece", "hands-free"}
ENV = dict(os.environ, LC_ALL="C")


def pactl(*args):
    try:
        return subprocess.run(["pactl", *args], capture_output=True, text=True, env=ENV, timeout=5).stdout
    except (OSError, subprocess.TimeoutExpired):
        return ""


def listed(kind):
    try:
        return json.loads(pactl("-f", "json", "list", kind))
    except ValueError:
        return []


def clean():
    """Only the loopbacks that play the phone: others on this PC are not ours."""
    for line in pactl("list", "short", "modules").splitlines():
        part = line.split("\t")
        if len(part) > 2 and part[1] == "module-loopback" and any(f"source={s}" in part[2].split() for s in SOURCES):
            pactl("unload-module", part[0])


def is_worn(sink):
    """In the ears, as far as the output says. Unknown counts as speakers."""
    port = next((p for p in sink.get("ports") or [] if p.get("name") == sink.get("active_port")), None)
    kind = str((port or {}).get("type") or "").lower()
    name = str(sink.get("active_port") or "").lower()
    form = str((sink.get("properties") or {}).get("device.form_factor") or "").lower()
    if kind and kind not in ("unknown", "analog"):
        return kind in WORN
    return form in WORN or "headphone" in name or "headset" in name


def output_of(module):
    """Our stream's index and the output it plays on now."""
    stream = next((s for s in listed("sink-inputs") if str(s.get("owner_module")) == module), None)
    if not stream:
        return None, None
    return stream["index"], next((s for s in listed("sinks") if s.get("index") == stream.get("sink")), None)


def main():
    clean()
    if sys.argv[1:] == ["--clean"]:
        return 0
    if len(sys.argv) != 2:
        print(__doc__, file=sys.stderr)
        return 2
    source = sys.argv[1]
    # Before the loopback, so nothing that happens meanwhile is missed.
    events = subprocess.Popen(["pactl", "subscribe"], stdout=subprocess.PIPE, text=True, env=ENV)
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(0))
    signal.signal(signal.SIGINT, lambda *_: sys.exit(0))
    try:
        module = pactl("load-module", "module-loopback", f"source={source}", "sink=@DEFAULT_SINK@",
                       "source_dont_move=true").strip()
        if not module:
            return 1
        last = None

        def follow():
            nonlocal last
            index, sink = output_of(module)
            if sink is None:
                return
            now = "headphones" if is_worn(sink) else "speakers"
            if now != last:  # only then: a volume the user sets stays
                pactl("set-sink-input-volume", str(index), SPEAKER_VOLUME if now == "speakers" else "100%")
                last = now
                print(now, flush=True)

        follow()
        for line in events.stdout:
            if "source" in line and "remove" in line and "source-output" not in line:
                if not any(s.get("name") == source for s in listed("sources")):
                    return 0
            elif "'new' on sink-input" in line or "on server" in line or "on sink #" in line or ("sink-input" in line and last is None):
                follow()
        return 1
    finally:
        events.kill()
        clean()


if __name__ == "__main__":
    sys.exit(main())
