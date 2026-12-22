"""Foley from the project's own recordings plus mechanical resonance, motor and paper feed."""

import sys
from pathlib import Path

import numpy as np
import soundfile as sf
from scipy.signal import butter, sosfilt

from score import BEATS, END, FPS, LEFT, STEP, advance

R = 48000
D = Path(__file__).resolve().parent
out = Path(sys.argv[1])
rng = np.random.default_rng(61)
mix = np.zeros((END * R // FPS, 2))


def track(t, w, gain, pan=0):
    n = round(t * R)
    mix[n : n + len(w)] += w[:, None] * gain * np.sqrt([1 - pan, 1 + pan])


def time(sec):
    return np.arange(round(sec * R)) / R


def band(x, lo, hi):
    return sosfilt(butter(2, [lo, hi], btype="bandpass", fs=R, output="sos"), x)


def sample(t, key, gain, pan=0, pitch=1):
    wave, sr = sf.read(D.parents[3] / "iOS" / "KeyboardAudio" / "Samples" / (key + ".wav"))
    assert sr == R
    w = np.interp(np.arange(0, len(wave), pitch), np.arange(len(wave)), wave)
    w[-120:] *= np.linspace(1, 0, 120)
    track(t - np.argmax(abs(w) > 0.08) / R, w / np.max(abs(w)), gain, pan)


def click(t, freq, gain, pan, decay=0.018):
    u = time(0.14)
    w = (
        0.6 * np.sin(2 * np.pi * freq * u)
        + 0.37 * np.sin(2 * np.pi * freq * 2.62 * u)
        + band(rng.normal(size=len(u)), 800, 7900)
    )
    track(t, w * np.exp(-u / decay), gain, pan)


def drive(t, sec, level, pan):
    u = time(sec)
    env = np.sin(np.pi * u / sec) ** 0.7
    phase = np.cumsum((95 + 123 * env) * 2 * np.pi / R)
    friction = band(rng.normal(size=len(u)), 380, 3600)
    track(t, (0.4 * np.sin(phase) + 0.2 * np.sin(phase * 2.02) + friction) * env, level, pan)


col = 0
for f, k, ch in BEATS:
    t = (f - 1) / FPS
    pan = (LEFT + STEP * col - 195) / 480
    key = ch.lower() if ch else k.lower()
    if ch == "!":
        key = "exclamation"
    if k == "123":
        key = "numbers" if f == 321 else "letters"
    if ch:
        drive(t - 0.135, 0.127, 0.029, pan)
        click(t - 0.067, 335, 0.094, pan, 0.012)
        sample(t, key, 0.62, pan, rng.uniform(0.972, 1.028))
        click(t, 1550, 0.085, pan, 0.009)
        click(t + 0.106, 485, 0.053, pan)
    else:
        sample(t, key, 0.53, pan, 0.88 if k in ("Space", "Return") else 1)
        if k == "Return":
            drive(t + 0.018, 0.475, 0.12, pan)
            u = time(0.33)
            track(t + 0.042, band(rng.normal(size=len(u)), 1300, 7300) * np.sin(np.pi * u / 0.33), 0.044)
            for j in range(8):
                click(t + 0.053 + j * 0.038, 340, 0.045, -j * 0.024, 0.01)
            sample(t + 0.424, "space", 0.35, -0.25, 0.73)
            click(t + 0.427, 126, 0.14, -0.25, 0.031)
        elif k == "Space":
            click(t, 142, 0.13, pan, 0.034)
            click(t + 0.14, 247, 0.081, pan)
        elif k == "Delete":
            for j in range(3):
                click(t + 0.024 + j * 0.041, 711 - j * 113, 0.085, pan, 0.011)
        elif k == "Shift":
            click(t + 0.037, 555, 0.092, pan)
            click(t + 0.402, 356, 0.06, pan)
        else:
            drive(t - 0.023, 0.214, 0.079, pan)
            click(t + 0.126, 540, 0.11, pan)
    col = advance(k, ch, col)
dry = mix.copy()
for delay, g in [(701, 0.079), (1144, 0.046), (2122, 0.024), (2924, 0.017)]:
    mix[delay:] += g * dry[:-delay, ::-1]
mix = np.tanh(mix * 1.26)
sf.write(out / "Mechanism.wav", mix * 0.83 / abs(mix).max(), R, subtype="PCM_16")
