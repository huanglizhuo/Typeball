"""Rebuild the Selectric mechanism layers from the bundled key recordings."""
from pathlib import Path
import numpy as np
from scipy.io import wavfile
from scipy.signal import butter, sosfilt

ROOT = Path(__file__).resolve().parents[1] / "KeyboardAudio" / "Samples"
SR = 48000
rng = np.random.default_rng(315)


def normalized(x):
    return x / max(1e-8, np.max(np.abs(x)))


def band(x, lo, hi):
    return sosfilt(butter(2, [lo, hi], fs=SR, btype="bandpass", output="sos"), x)


def fragment(key, lo, hi, ms):
    rate, x = wavfile.read(ROOT / (key + ".wav"))
    assert rate == SR and x.ndim == 1
    x = band(x.astype(float), lo, hi)
    start = max(0, np.argmax(abs(x)) - 80)
    x = x[start:start + ms * 48]
    return normalized(x) * np.linspace(1, 0, len(x)) ** 1.4


def contact(low, high, decay, modes):
    t = np.arange(round(decay * 6 * 48)) / SR
    x = normalized(band(rng.normal(size=len(t)), low, high)) * np.exp(-1900 * t / decay)
    for freq, gain in modes:
        x += gain * np.sin(2 * np.pi * freq * t) * np.exp(-1000 * t / decay)
    return normalized(x * np.minimum(t * 8000, 1))


def render(name, ms, events):
    mix = np.zeros(ms * 48)
    for offset, level, sample in events:
        start = round(offset * 48)
        dst = mix[start:start + len(sample)]
        dst += level * sample[:len(dst)]
    mix[:16] *= np.linspace(0, 1, 16)
    mix[-240:] *= np.linspace(1, 0, 240)
    wavfile.write(ROOT / ("mech-" + name + ".wav"), SR, np.rint(normalized(mix) * 23170).astype("<i2"))


def tooth():
    return contact(1900, 9300, 2.2, [(1870, .28), (3640, .23), (5415, .17)])


# Acceleration and braking of the selector. The final stop is heavier.
for name, offsets in [("index", [0, 11, 20, 34]), ("turn", [0, 13, 23, 30, 36, 43, 52, 63, 78])]:
    ticks = [(at, rng.uniform(.3, .75), tooth()) for at in offsets]
    ticks += [(offsets[-1], 1, fragment("s", 680, 5200, 14)),
              (1, .22, contact(510, 4130, offsets[-1] / 2, [(525, .11), (1225, .09)]))]
    render(name, offsets[-1] + 15, ticks)

render("ribbon", 37, [(0, 1, contact(2400, 8100, 14, [])), (14, .65, tooth())])
render("impact", 128, [(0, 1, fragment("d", 120, 10300, 48)),
                      (1, .76, contact(320, 5500, 13, [(192, .53), (429, .42), (872, .21)])),
                      (3, .56, fragment("t", 1200, 8500, 34)),
                      (6, .31, fragment("space", 90, 740, 68)),
                      (3, .17, contact(190, 1700, 27, [(147, .65), (316, .59), (521, .27), (1129, .22)]))])
render("spring", 68, [(0, .85, fragment("f", 980, 7600, 22)),
                      (3, .45, contact(1120, 5520, 8, [(1171, .35), (2185, .21)])),
                      (14, .29, tooth()),
                      (5, .17, contact(1500, 3700, 16, [(1522, .5), (2525, .6)]))])
render("feed", 68, [(0, .68, tooth()), (9, .42, tooth()),
                    (34, .83, fragment("k", 550, 4800, 30))])
render("reverse", 84, [(0, .85, fragment("delete", 140, 4210, 45)),
                       (7, .57, contact(240, 3620, 12, [(275, .41), (631, .28)])),
                       (24, .28, tooth()), (37, .49, tooth()),
                       (54, .77, fragment("space", 180, 3900, 28))])
render("platen", 208, [(i, .4, tooth()) for i in range(0, 149, 16)] +
       [(0, .75, fragment("return", 190, 5110, 56)),
        (12, .42, contact(130, 1760, 88, [])), (145, .97, fragment("space", 95, 3120, 58))])
