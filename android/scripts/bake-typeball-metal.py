"""Bake the typeball's three view-normal lookup tables (MatCaps).

Run python3 scripts/bake-typeball-metal.py with NumPy and Pillow. The studio
is fixed to the camera. Surface grain, cast shadows and ink stay on the mesh.
"""
from pathlib import Path

import numpy as np
from PIL import Image

# One set for both apps: Android's build copies the iOS folder into its assets.
output = Path(__file__).resolve().parents[2] / "iOS/MechanicalUI/selectric"
size = 256
# Inverse of the shader's 0.48 disc projection, sampled at texel centers.
axis = ((np.arange(size) + 0.5) / size - 0.5) / 0.48
x, y = np.meshgrid(axis, -axis)
z = np.sqrt(np.maximum(0, 1 - x*x - y*y))


def panel(cx, cy, width, height, power=2):
    """Soft light card with independent horizontal and vertical falloff."""
    distance = abs((x - cx) / width)**power + abs((y - cy) / height)**power
    return np.exp(-distance)[..., None]


def save(name, radiance):
    light = np.clip(radiance, 0, 1)
    srgb = np.where(light < 0.0031308, 12.92 * light, 1.055 * light**(1/2.4) - 0.055)
    Image.fromarray(np.rint(255 * srgb).astype("uint8")).save(output / f"typeball-{name}.png")


# Blue-black steel. A broad cool ceiling, a soft rectangular key above the
# magnifier and warm light reflected from the lower carriage.
sky = np.maximum(0, y)[..., None]
rim = np.exp(-((z - 0.28) / 0.15)**2)[..., None]
steel = [0.011, 0.018, 0.028] + sky * [0.041, 0.062, 0.084]
steel += panel(-0.23, 0.48, 0.54, 0.44) * [0.124, 0.159, 0.184]
steel += panel(-0.21, 0.49, 0.31, 0.26, 2.4) * [0.394, 0.416, 0.424]
steel += panel(-0.84, 0.28, 0.12, 0.58) * [0.067, 0.077, 0.082]
steel += panel(0.86, 0.16, 0.09, 0.39) * [0.048, 0.051, 0.050]
steel += panel(0.14, -0.54, 0.65, 0.23) * [0.032, 0.026, 0.020]
steel += rim * [0.041, 0.047, 0.052]
save("satin", steel)

# The type faces are lightly frosted. The polished cut on the very same
# metal has narrower reflections and much darker gaps between them.
nickel = np.array([1.0, 0.895, 0.752])
face = 0.215 + panel(-0.24, 0.34, 0.43, 0.25) * 0.74
face += panel(0.10, -0.47, 0.84, 0.24) * 0.18
face += panel(-0.81, 0.19, 0.16, 0.73) * 0.12 + rim * 0.07
save("face", face * nickel + sky * [0.025, 0.035, 0.052])

edge = 0.048 + panel(-0.27, 0.49, 0.43, 0.225, 3) * 0.88
edge += panel(0.18, -0.58, 0.66, 0.135) * 0.31
edge += panel(-0.78, 0.10, 0.105, 0.79) * 0.63
edge += panel(0.74, 0.07, 0.09, 0.64) * 0.45
save("edge", edge * nickel + rim * [0.20, 0.23, 0.25])
