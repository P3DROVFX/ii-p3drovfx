#!/usr/bin/env python3
"""Makes the sounds of the gaming mode: `python3 make.py`, in this folder.

Sine waves, a little noise and an echo, and nothing recorded or taken from anywhere. Soft
and glassy, as the menus of consoles are, and short enough not to tire.
"""

import array
import math
import random
import wave
from pathlib import Path

RATE = 32000
NOTE = {n: 440 * 2 ** ((i - 9) / 12) for i, n in enumerate("C Db D Eb E F Gb G Ab A Bb B".split())}


def tone(out, start, length, pitch, loud, attack=0.002, fall=6.0, partials=((1, 1.0),), bend=0.0, side=0.0):
    """Adds a note. `fall` is how fast it goes, `bend` how far its pitch goes in half tones, `side` from -1 to 1."""
    first = int(start * RATE)
    for i in range(int(length * RATE)):
        at = i / RATE
        if first + i >= len(out[0]):
            break
        shape = min(1, at / attack) * math.exp(-fall * at) * min(1, (length - at) / 0.01)
        turn = 2 * math.pi * pitch * (at + bend / 12 * math.log(2) * at * at / (2 * length))
        value = loud * shape * sum(a * math.sin(turn * n) for n, a in partials)
        out[0][first + i] += value * (1 - max(0, side))
        out[1][first + i] += value * (1 + min(0, side))


def air(out, start, length, loud, dark=0.9, seed=7):
    """A breath of noise. `dark` closer to 1 takes away more of the high part."""
    noise, last, first = random.Random(seed), 0.0, int(start * RATE)
    for i in range(min(int(length * RATE), len(out[0]) - first)):
        last = dark * last + (1 - dark) * noise.uniform(-1, 1)
        shape = math.sin(math.pi * i / (length * RATE)) ** 2
        for side in out:
            side[first + i] += loud * shape * last


def echo(out, after, keep, times=4):
    """Each time softer and on the other side: it is what makes it sound like a place."""
    left, right = out
    for n in range(1, times + 1):
        late = int(after * n * RATE)
        for i in range(len(left) - 1, late - 1, -1):
            left[i] += keep ** n * (right if n % 2 else left)[i - late] * 0.5
            right[i] += keep ** n * (left if n % 2 else right)[i - late] * 0.5


def save(name, out, loud):
    most = max(max(map(abs, side)) for side in out) or 1
    both = array.array("h")
    for left, right in zip(*out):
        both += array.array("h", (int(32767 * loud * left / most), int(32767 * loud * right / most)))
    with wave.open(str(Path(__file__).with_name(f"{name}.wav")), "wb") as file:
        file.setnchannels(2)
        file.setsampwidth(2)
        file.setframerate(RATE)
        file.writeframes(both.tobytes())


def empty(length):
    return [[0.0] * int(length * RATE) for _ in range(2)]


GLASS = ((1, 1.0), (2, 0.28), (3, 0.1), (5.4, 0.05))
ROUND = ((1, 1.0), (2, 0.12))


def main():
    out = empty(0.09)
    tone(out, 0, 0.08, NOTE["Eb"] * 2, 0.8, fall=55, partials=ROUND)
    tone(out, 0, 0.03, NOTE["Eb"] * 6, 0.12, fall=140)
    save("move", out, 0.38)

    out = empty(0.34)
    tone(out, 0, 0.2, NOTE["Bb"] * 2, 0.7, fall=20, partials=GLASS, side=-0.3)
    tone(out, 0.055, 0.28, NOTE["F"] * 4, 0.8, fall=15, partials=GLASS, side=0.3)
    save("accept", out, 0.55)

    out = empty(0.3)
    tone(out, 0, 0.22, NOTE["Bb"], 0.8, fall=16, partials=ROUND, bend=2)
    tone(out, 0.05, 0.24, NOTE["F"] * 2, 0.5, fall=15, partials=GLASS)
    air(out, 0, 0.18, 1.2, 0.93)
    save("open", out, 0.5)

    out = empty(0.28)
    tone(out, 0, 0.2, NOTE["F"] * 2, 0.6, fall=20, partials=GLASS)
    tone(out, 0.05, 0.22, NOTE["Bb"], 0.8, fall=16, partials=ROUND, bend=-2)
    save("close", out, 0.45)

    out = empty(0.3)
    air(out, 0, 0.24, 2.2, 0.9)
    tone(out, 0.03, 0.24, NOTE["Ab"] * 2, 0.45, fall=18, partials=GLASS, side=-0.4)
    tone(out, 0.07, 0.22, NOTE["Eb"] * 4, 0.3, fall=20, partials=GLASS, side=0.4)
    save("page", out, 0.45)

    out = empty(0.7)
    for i, n in enumerate((NOTE["Ab"] * 2, NOTE["C"] * 4, NOTE["Eb"] * 4)):
        tone(out, 0.06 * i, 0.45, n, 0.6, fall=9, partials=GLASS, side=(-0.4, 0, 0.4)[i])
    echo(out, 0.09, 0.45)
    save("favorite", out, 0.5)

    out = empty(0.4)
    for start in (0, 0.13):
        tone(out, start, 0.22, NOTE["Db"] / 1, 0.8, fall=16, partials=((1, 1.0), (1.5, 0.3), (2, 0.15)))
    save("error", out, 0.5)

    out = empty(1.7)
    tone(out, 0, 1.3, NOTE["Ab"] / 4, 0.9, attack=0.05, fall=3, partials=ROUND)
    for i, n in enumerate((NOTE["Ab"], NOTE["Eb"] * 2, NOTE["Bb"] * 2, NOTE["C"] * 4)):
        tone(out, 0.07 * i, 1.2, n, 0.45, attack=0.01, fall=4, partials=GLASS, side=(-0.5, 0.3, -0.2, 0.5)[i])
    air(out, 0, 0.9, 2.0, 0.96)
    echo(out, 0.13, 0.5)
    save("launch", out, 0.65)

    # A chord that opens, and a bell over it when it is all there.
    out = empty(3.2)
    for i, n in enumerate((NOTE["Db"] / 2, NOTE["Ab"] / 2, NOTE["F"], NOTE["C"] * 2, NOTE["Eb"] * 2)):
        tone(out, 0.1 * i, 2.8, n, 0.4, attack=0.7, fall=1.1, partials=ROUND, side=(0, -0.5, 0.5, -0.3, 0.3)[i])
        tone(out, 0.1 * i, 2.8, n * 1.003, 0.25, attack=0.9, fall=1.1, partials=ROUND, side=(0, 0.5, -0.5, 0.3, -0.3)[i])
    for i, n in enumerate((NOTE["Ab"] * 2, NOTE["Eb"] * 4)):
        tone(out, 0.75 + 0.16 * i, 1.8, n, 0.3, fall=3, partials=GLASS, side=(-0.4, 0.4)[i])
    air(out, 0, 1.6, 2.5, 0.97)
    echo(out, 0.17, 0.5)
    save("enter", out, 0.7)

    out = empty(1.6)
    for i, n in enumerate((NOTE["Eb"] * 2, NOTE["C"] * 2, NOTE["Ab"], NOTE["Db"])):
        tone(out, 0.09 * i, 1.1, n, 0.45, attack=0.02, fall=4, partials=GLASS, side=(0.5, -0.3, 0.3, 0)[i])
    echo(out, 0.13, 0.45)
    save("leave", out, 0.55)


if __name__ == "__main__":
    main()
