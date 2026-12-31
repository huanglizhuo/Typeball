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


def ramp(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def satin():
    """Satin gunmetal (R54.1), in display sRGB. The lens magnifies s to t, so a
    normal at s is lit as the sphere looks at t: the studio stays put behind it."""
    s = np.minimum(np.hypot(x, y), 1)
    t = s * (1 + (1 - s)**2 * (1 + s))
    nx, ny = x * t / np.maximum(s, 1e-6), y * t / np.maximum(s, 1e-6)
    nz = np.sqrt(np.maximum(0, 1 - nx*nx - ny*ny))
    rx, ry = 2 * nz * nx, 2 * nz * ny  # the view ray mirrored in the surface
    top = ramp(0.45, 0.98, ry)
    side = ramp(0.70, 0.99, abs(rx)) * ramp(-0.7, 0.3, ry)
    low = ramp(0.45, 0.98, -ry)
    env = (0.36 + 0.16 * (ry * 0.5 + 0.5) + 0.42 * top + 0.30 * side)[..., None] * [0.95, 0.975, 1.0]
    env = env + low[..., None] * np.multiply([1.0, 0.87, 0.70], 0.24)
    core = 0.42 + 0.58 * ramp(0.10, 0.62, t)  # darker centre behind the ivory letter
    color = env * np.array([0.70, 0.725, 0.745]) * core[..., None]
    rim = (1 - nz)**2.6 * (0.42 + 0.58 * ramp(-0.6, 0.6, ny))
    color += rim[..., None] * [0.62, 0.67, 0.72]
    color *= (1 - 0.38 * ramp(0.35, 1.0, -ny))[..., None]
    return np.clip(1.18 * color**0.94, 0, 1)


Image.fromarray(np.rint(255 * satin()).astype("uint8")).save(output / "typeball-satin.png")


rim = np.exp(-((z - 0.28) / 0.15)**2)[..., None]
sky = np.maximum(0, y)[..., None]

# The type faces are lightly frosted. The polished cut on the very same
# metal has narrower reflections and much darker gaps between them.
nickel = np.array([1.0, 0.895, 0.752])  # the warm cuts around collar and dies
face = 0.56 + panel(-0.24, 0.34, 0.43, 0.25) * 0.44
face += panel(0.10, -0.47, 0.84, 0.24) * 0.18
face += panel(-0.81, 0.19, 0.16, 0.73) * 0.12 + rim * 0.07
save("face", face * np.array([1.0, 0.985, 0.95]))  # bright, nearly neutral nickel

edge = 0.048 + panel(-0.27, 0.49, 0.43, 0.225, 3) * 0.88
edge += panel(0.18, -0.58, 0.66, 0.135) * 0.31
edge += panel(-0.78, 0.10, 0.105, 0.79) * 0.63
edge += panel(0.74, 0.07, 0.09, 0.64) * 0.45
save("edge", edge * nickel + rim * [0.20, 0.23, 0.25])
