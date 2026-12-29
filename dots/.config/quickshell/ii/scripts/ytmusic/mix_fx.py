"""DJ effects and transition sounds that sit beside the classic sends of SpecialFXUnit.

Everything is driven by one amount from 0 to 1, works on whole blocks and keeps its state
between them. Inserts replace the deck's signal. Sounds and tails are returned apart, so they
stay after the fader and can ring on once the deck has left."""

from __future__ import annotations

import math
from functools import lru_cache
from typing import Callable

import numpy as np
from scipy import signal

INSERT_FX = ("phaser", "bitcrush", "gate_116", "spinback", "radio")
WET_FX = ("dub_echo", "freeze", "impact", "downlifter", "swell", "snare_build")
EXTRA_FX = INSERT_FX + WET_FX

_GATE = np.array([1, 0, 1, 1, 0, 1, 1, 0] * 2, dtype=np.float64)
_SPIN_SEC = 0.9


def _decay(n: int, rate: int, seconds: float) -> np.ndarray:
    return np.exp(-np.arange(n) / (rate * seconds))


@lru_cache(maxsize=4)
def _hit(kind: str, rate: int) -> np.ndarray:
    """One-shots are synthesized once. Peaks sit around 0.5."""
    rng = np.random.default_rng(7)
    if kind == "snare":
        n = int(rate * 0.22)
        noise = signal.sosfilt(signal.butter(2, [1400, 9000], "band", fs=rate, output="sos"), rng.normal(size=(n, 2)), axis=0)
        tone = np.sin(2 * np.pi * 190 * np.arange(n) / rate) * _decay(n, rate, 0.035)
        out = noise * _decay(n, rate, 0.05)[:, None] * 0.45 + tone[:, None] * 0.5
    else:
        n = int(rate * 2.6)
        t = np.arange(n) / rate
        pitch = 40 + 62 * np.exp(-t / 0.07)
        boom = np.tanh(1.6 * np.sin(2 * np.pi * np.cumsum(pitch) / rate)) * _decay(n, rate, 0.42)
        air = signal.sosfilt(signal.butter(2, [2200, 10000], "band", fs=rate, output="sos"), rng.normal(size=(n, 2)), axis=0)
        out = boom[:, None] * 0.75 + air * _decay(n, rate, 0.55)[:, None] * 0.16
    fade = min(n, int(rate * 0.02))
    out[-fade:] *= np.linspace(1, 0, fade)[:, None]
    return (out * 0.5 / np.max(np.abs(out))).astype(np.float32)


def _lowpass(freq: float, rate: int) -> np.ndarray:
    w = 2 * math.pi * min(freq, rate * 0.45) / rate
    alpha, c = math.sin(w) / 1.6, math.cos(w)
    b = (1 - c) / 2
    return np.array([[b, 2 * b, b, 1 + alpha, -2 * c, 1 - alpha]]) / (1 + alpha)


class ExtraFX:
    def __init__(self, rate: int, seed: int = 11):
        self.rate = rate
        self._rng = np.random.default_rng(seed)
        self._band = signal.butter(1, [260, 2600], "band", fs=rate, output="sos")
        self._air = signal.butter(2, [1800, 9500], "band", fs=rate, output="sos")
        self._speaker = signal.butter(2, [480, 3000], "band", fs=rate, output="sos")
        self._echo = None
        _hit("impact", rate), _hit("snare", rate)   # never synthesize in the audio loop
        self.reset()

    def reset(self) -> None:
        self._name = "none"
        self._amt = 0.0             # amount at the end of the previous block
        self._wet_name = "none"
        self._voices: list[list] = []
        self._armed = True
        self._phase = 0.0
        self._held = np.zeros((1, 2), dtype=np.float32)
        self._hold_pos = 0.0
        self._ap_zi = np.zeros((3, 2, 2))
        self._spk_zi = np.zeros((len(self._speaker), 2, 2))
        self._air_zi = np.zeros((len(self._air), 2, 2))
        self._down_zi = np.zeros((1, 2, 2))
        self._band_zi = np.zeros((len(self._band), 2, 2))
        self._spin = None
        self._spin_pos = 0
        self._pad = None
        self._pad_pos = 0
        self._pad_level = 0.0
        self._echo_pos = 0
        self._echo_level = 0.0
        if self._echo is not None:
            self._echo.fill(0)

    @property
    def tail_active(self) -> bool:
        return bool(self._voices) or self._pad_level > 1e-3 or self._echo_level > 1e-4 or self._wet_name != "none"

    def process(self, name: str, block: np.ndarray, amount: float, bpm: float, beat_phase: float | None,
                recent: Callable[[int], np.ndarray]) -> tuple[np.ndarray, np.ndarray | None]:
        """Return the deck's signal and, when there is any, the sound to add after the fader."""
        n = len(block)
        name = name if name in EXTRA_FX and amount > 0.01 else "none"
        if name != self._name:
            self._change(name, recent)
        start, self._amt = self._amt, (min(1.0, float(amount)) if name != "none" else 0.0)
        ramp = np.linspace(start, self._amt, n, endpoint=False, dtype=np.float64)[:, None]
        step = max(45.0, float(bpm)) / 60.0 / self.rate
        phase = self._phase if beat_phase is None else float(beat_phase)
        self._phase = phase + n * step

        out = block
        if name in INSERT_FX:
            out = getattr(self, f"_{name}")(block, ramp, phase, step).astype(np.float32)
        if name in WET_FX:
            self._wet_name = name
        if not self.tail_active:
            return out, None
        wet = np.zeros((n, 2), dtype=np.float32)
        if self._wet_name in ("swell", "downlifter"):
            wet += self._sweep(n, ramp)
        if name == "impact":
            if self._armed and self._amt >= 0.5:
                self._voices.append([_hit("impact", self.rate), 0, 1.1 * self._amt])
                self._armed = False
            elif self._amt < 0.2:
                self._armed = True
        elif name == "snare_build":
            self._schedule_snares(n, phase, step)
        self._mix_voices(wet)
        if name == "dub_echo" or self._echo_level > 1e-4:
            wet += self._dub(block, ramp if name == "dub_echo" else np.zeros((n, 1)), step)
        if self._pad is not None:
            wet += self._hold_pad(n, self._amt if name == "freeze" else 0.0)
        if name not in WET_FX and max(start, self._amt) < 1e-3:
            self._wet_name = "none"
        return out, wet

    def _change(self, name: str, recent) -> None:
        if name in INSERT_FX or name in WET_FX:
            self._amt = 0.0
        self._armed = True
        self._name = name
        self._spin = None
        if name == "spinback":
            self._spin = recent(int(self.rate * 1.6))[::-1]
            self._spin_pos = 0
        elif name == "freeze":
            self._pad = self._make_pad(recent(int(self.rate * 0.5)))
            self._pad_pos = 0

    # ── Inserts ──
    def _phaser(self, x, ramp, phase, step):
        sweep = 0.5 - 0.5 * math.cos(2 * math.pi * phase / 8)
        w = math.tan(math.pi * 260 * (14 ** sweep) / self.rate)
        a = (w - 1) / (w + 1)
        sos = np.tile([a * a, 2 * a, 1, 1, 2 * a, a * a], (3, 1))
        shifted, self._ap_zi = signal.sosfilt(sos, x, axis=0, zi=self._ap_zi)
        return x * (1 - 0.5 * ramp) + shifted * 0.5 * ramp

    def _bitcrush(self, x, ramp, phase, step):
        amt = self._amt
        hold = 1 + 13 * amt * amt
        at = self._hold_pos + np.arange(len(x)) / hold
        cell = np.floor(at).astype(int)
        # Each cell keeps its first sample. The first one may have started in the last block.
        first = np.ceil((cell - self._hold_pos) * hold).astype(int)
        src = np.vstack([self._held, x])
        crushed = src[np.where(first < 0, 0, np.minimum(first + 1, len(x)))]
        self._held = crushed[-1:].copy()
        self._hold_pos = (at[-1] + 1 / hold) % 1.0
        if self._hold_pos < 1e-9:
            self._hold_pos = 0.0
        levels = 2.0 ** (11 - 6.5 * amt)
        crushed = np.round(crushed * levels) / levels
        mix = np.minimum(1, ramp * 2.5)
        return x * (1 - mix) + crushed * 0.9 * mix

    def _gate_116(self, x, ramp, phase, step):
        at = (phase + np.arange(len(x)) * step) * 4
        cell = np.floor(at).astype(int)
        u = np.minimum(1, (at - cell) / 0.10)
        prev, cur = _GATE[(cell - 1) % 16], _GATE[cell % 16]
        gate = prev + (cur - prev) * u * u * (3 - 2 * u)
        return x * (1 - ramp * (1 - gate[:, None]))

    def _spinback(self, x, ramp, phase, step):
        # The hand throws the record back and it slows down to a stop.
        t = (self._spin_pos + np.arange(len(x))) / (self.rate * _SPIN_SEC)
        self._spin_pos += len(x)
        left = np.maximum(0, 1 - t)
        at = 2.6 * _SPIN_SEC * self.rate * (1 - left ** 1.8) / 1.8
        i = np.minimum(at.astype(int), len(self._spin) - 2)
        f = (at - i)[:, None]
        spun = self._spin[i] * (1 - f) + self._spin[i + 1] * f
        blend = np.minimum(1, t * _SPIN_SEC / 0.012)[:, None]
        return x * (1 - blend) + spun * (np.minimum(1, left * 4)[:, None] * blend)

    def _radio(self, x, ramp, phase, step):
        small, self._spk_zi = signal.sosfilt(self._speaker, x, axis=0, zi=self._spk_zi)
        mono = np.tanh(small.mean(axis=1, keepdims=True) * 2.6) * 0.62
        return x * (1 - ramp) + mono * ramp

    # ── Sounds and tails ──
    def _sweep(self, n, ramp):
        noise = self._rng.normal(size=(n, 2))
        if self._wet_name == "swell":
            out, self._air_zi = signal.sosfilt(self._air, noise, axis=0, zi=self._air_zi)
            return (out * ramp ** 2 * 0.22).astype(np.float32)
        freq = 260 * (34 ** float(ramp[n // 2, 0]))
        out, self._down_zi = signal.sosfilt(_lowpass(freq, self.rate), noise, axis=0, zi=self._down_zi)
        return (out * ramp * 0.10).astype(np.float32)

    def _schedule_snares(self, n, phase, step):
        amt = self._amt
        div = 1.0 if amt < 0.3 else 0.5 if amt < 0.55 else 0.25 if amt < 0.85 else 0.125
        first = math.ceil(phase / div - 1e-9)
        while (offset := (first * div - phase) / step) < n:
            self._voices.append([_hit("snare", self.rate), -int(offset), 0.12 + 0.5 * amt])
            first += 1

    def _mix_voices(self, wet):
        n, alive = len(wet), []
        for voice in self._voices[-8:]:
            sound, pos, gain = voice
            skip = max(0, -pos)
            part = sound[max(0, pos):pos + n]
            wet[skip:skip + len(part)] += part * np.float32(gain)
            voice[1] = pos + n
            if voice[1] < len(sound):
                alive.append(voice)
        self._voices = alive

    def _make_pad(self, chunk):
        """Freeze the sound of the last moment: same spectrum, scrambled phase, no attacks."""
        size = len(chunk) // 2 * 2
        window = np.hanning(size)[:, None]
        spec = np.abs(np.fft.rfft(chunk[:size] * window, axis=0))
        freq = np.fft.rfftfreq(size, 1 / self.rate)[:, None]
        spec = spec * np.clip((freq - 90) / 160, 0, 1) / (1 + (freq / 5200) ** 2)
        grains, hop = 6, size // 2
        loop = np.zeros((grains * hop, 2))
        for g in range(grains):
            turn = np.exp(2j * np.pi * self._rng.random(spec.shape))
            grain = np.fft.irfft(spec * turn, size, axis=0) * window
            loop[(np.arange(size) + g * hop) % len(loop)] += grain
        power = math.sqrt(float(np.mean(chunk ** 2)))
        return (loop * power / max(1e-6, math.sqrt(float(np.mean(loop ** 2))))).astype(np.float32)

    def _hold_pad(self, n, target):
        tau = 0.10 if target > self._pad_level else 0.55
        gain = target + (self._pad_level - target) * np.exp(-np.arange(n) / (tau * self.rate))
        self._pad_level = float(gain[-1])
        out = self._pad[(self._pad_pos + np.arange(n)) % len(self._pad)] * gain[:, None].astype(np.float32)
        self._pad_pos += n
        if target == 0 and self._pad_level < 1e-3:
            self._pad = None
            self._pad_level = 0.0
        return out

    def _dub(self, x, send, step):
        if self._echo is None:
            self._echo = np.zeros((int(self.rate * 1.5), 2), dtype=np.float32)
        size, n = len(self._echo), len(x)
        delay = min(size - n, max(n, round(0.75 / step)))
        at = (self._echo_pos + np.arange(n)) % size
        heard, self._band_zi = signal.sosfilt(self._band, self._echo[(at - delay) % size], axis=0, zi=self._band_zi)
        # Feedback grows with the send, as a hand on the knob of a tape echo.
        feedback = 0.72 + 0.24 * float(send[-1, 0])
        self._echo[at] = np.tanh(x * send + heard[:, ::-1] * feedback)
        self._echo_pos = (self._echo_pos + n) % size
        self._echo_level = float(np.max(np.abs(heard))) if send[-1, 0] <= 0.01 else 1.0
        return (heard * 1.1).astype(np.float32)
