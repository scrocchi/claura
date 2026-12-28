#!/usr/bin/env python3
"""Synthesize Claura's recorded-nature loops from noise and sine partials.

Every loop is procedural, seeded and reproducible: no field recordings or
third-party samples. Output: 16 s, mono, 24 kHz, 16-bit WAV, seamless loop,
normalized to -15.8 dB RMS.

    python3 tools/ambiences.py [output-directory]
"""
import sys
import wave
from pathlib import Path

import numpy as np

RATE = 24000
SECONDS = 16
FADE = 1.0  # crossfade used to make the loop seamless
N = int(RATE * SECONDS)
TOTAL = N + int(RATE * FADE)


def one_pole(x, coeff):
    """Low-pass y[n] = y[n-1] + a (x[n] - y[n-1]); coeff may vary per sample."""
    a = np.broadcast_to(np.asarray(coeff, dtype=np.float64), x.shape)
    y = np.empty_like(x)
    acc = 0.0
    for i in range(len(x)):
        acc += a[i] * (x[i] - acc)
        y[i] = acc
    return y


def pink(rng, n):
    white = rng.standard_normal(n)
    spectrum = np.fft.rfft(white)
    freqs = np.fft.rfftfreq(n, 1 / RATE)
    freqs[0] = freqs[1]
    return np.fft.irfft(spectrum / np.sqrt(freqs), n)


def brown(rng, n):
    x = np.cumsum(rng.standard_normal(n))
    return x - one_pole(x, 0.0005)


def slow(rng, n, period):
    """Smooth random modulation between 0 and 1 with the given average period."""
    points = int(n / RATE / period) + 3
    knots = rng.random(points)
    t = np.linspace(0, points - 2, n)
    i = t.astype(int)
    f = t - i
    f = f * f * (3 - 2 * f)
    return knots[i] * (1 - f) + knots[i + 1] * f


def impulses(rng, n, rate, decay_ms, bright):
    out = np.zeros(n)
    count = rng.poisson(rate * n / RATE)
    for start in rng.integers(0, n - RATE // 10, count):
        length = int(RATE * decay_ms / 1000 * (0.5 + rng.random()))
        env = np.exp(-np.linspace(0, 6, length))
        burst = rng.standard_normal(length) * env * (0.3 + rng.random())
        if not bright:
            burst = one_pole(burst, 0.25)
        out[start:start + length] += burst
    return out


def rain(rng):
    hiss = pink(rng, TOTAL)
    hiss = one_pole(hiss - one_pole(hiss, 0.08), 0.35)  # band: no rumble, no glare
    drops = one_pole(impulses(rng, TOTAL, 90, 12, bright=True), 0.5)
    return hiss * (0.8 + 0.2 * slow(rng, TOTAL, 4)) + 0.6 * drops


def wind(rng):
    base = brown(rng, TOTAL) + 0.3 * pink(rng, TOTAL)
    gust = slow(rng, TOTAL, 3.5)
    shaped = one_pole(base, 0.01 + 0.06 * gust)  # gusts open the filter
    return shaped * (0.35 + 0.65 * gust)


def surf(rng):
    t = np.arange(TOTAL) / RATE
    swell = 0.5 + 0.5 * np.sin(2 * np.pi * t / 8.0 + 0.6 * np.sin(2 * np.pi * t / 21))
    swell = swell ** 2.2
    water = pink(rng, TOTAL)
    body = one_pole(water, 0.02 + 0.10 * swell)
    return body * (0.15 + 0.85 * swell)


def fire(rng):
    rumble = one_pole(brown(rng, TOTAL), 0.02) * (0.7 + 0.3 * slow(rng, TOTAL, 2))
    crackle = one_pole(impulses(rng, TOTAL, 14, 6, bright=True), 0.45)
    pops = impulses(rng, TOTAL, 3, 35, bright=False)
    return 0.6 * rumble / (np.abs(rumble).max() + 1e-9) + 0.9 * crackle + 1.2 * pops


def birds(rng):
    out = 0.02 * (pink(rng, TOTAL) - one_pole(pink(rng, TOTAL), 0.05))
    t_call = 0.0
    while t_call < TOTAL / RATE - 1:
        t_call += 0.25 + rng.exponential(0.9)
        voice = rng.integers(0, 3)
        notes = rng.integers(1, 5)
        start = int(t_call * RATE)
        for k in range(notes):
            length = int(RATE * (0.05 + 0.09 * rng.random()))
            if start + length >= TOTAL:
                break
            tt = np.arange(length) / RATE
            f0 = [2600, 3400, 4300][voice] * (0.9 + 0.2 * rng.random())
            sweep = f0 * (1 + (0.35 if k % 2 else -0.25) * tt / tt[-1])
            phase = 2 * np.pi * np.cumsum(sweep) / RATE
            trill = 1 + 0.15 * np.sin(2 * np.pi * (25 + 30 * rng.random()) * tt)
            env = np.sin(np.pi * tt / tt[-1]) ** 2
            out[start:start + length] += 0.5 * env * trill * np.sin(phase)
            start += length + int(RATE * 0.02 * rng.random())
    return out


def loop(x):
    """Crossfade the tail into the head so the loop has no seam."""
    fade = TOTAL - N
    ramp = np.linspace(0, 1, fade)
    head = x[:fade] * ramp + x[N:N + fade] * (1 - ramp)
    return np.concatenate([head, x[fade:N]])


def normalize(x, rms_db=-15.8, ceiling=0.97):
    x = x - x.mean()
    x *= 10 ** (rms_db / 20) / np.sqrt(np.mean(x ** 2))
    peak = np.abs(x).max()
    if peak > ceiling:  # soft-limit rare transients
        x = np.tanh(x / ceiling) * ceiling
    return x


def main():
    out = Path(sys.argv[1] if len(sys.argv) > 1 else Path(__file__).parent.parent / "Sources/ClauraKit/Ambiences")
    out.mkdir(parents=True, exist_ok=True)
    for seed, (name, make) in enumerate([("birds", birds), ("rain", rain), ("surf", surf), ("fire", fire), ("wind", wind)]):
        rng = np.random.default_rng(13610 + seed)
        data = normalize(loop(make(rng)))
        pcm = np.clip(np.round(data * 32767), -32768, 32767).astype("<i2")
        with wave.open(str(out / f"{name}.wav"), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(pcm.tobytes())
        print(name, f"{20 * np.log10(np.sqrt(np.mean(data ** 2))):.1f} dB RMS")


if __name__ == "__main__":
    main()
