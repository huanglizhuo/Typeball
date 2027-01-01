"""Horizon-based visibility under each curved metal die, in local die coordinates."""
import os
from pathlib import Path
import numpy as np
from PIL import Image
from shapely import contains_xy

# Two cap heights per tile give the field a gutter even at the widest latitude.
SIZE = 112
IOS = Path(__file__).resolve().parents[2] / 'iOS' / 'MechanicalUI' / 'selectric'
# TYPEBALL_OUT sends an Android-only wheel to the app's assets; grain stays with the iOS shell.
OUTPUT = Path(os.environ.get('TYPEBALL_OUT', IOS))

def visibility(outline, profile):
    axis = (np.arange(SIZE) + .5) * (2 / SIZE) - 1
    x, y = np.meshgrid(axis, -axis)
    heights = np.zeros(x.shape, dtype=np.float32)
    for inset, z, _ in profile:
        if z > 0:
            heights[contains_xy(outline.buffer(inset), x, y)] = z * SIZE / 2

    # Integrate the visible cosine-weighted hemisphere. Keep the first two
    # directional moments so shadows lean away from the key as the ball turns.
    radius = SIZE // 4
    field = np.pad(heights, radius)
    moments = np.zeros((*heights.shape, 3), dtype=np.float32)
    samples = 40
    for angle in np.arange(samples) * (2 * np.pi / samples):
        u, v = np.cos(angle), np.sin(angle)
        horizon = np.zeros_like(heights)
        for r in range(1, radius+1):
            dx, dy = round(r*u), round(-r*v)
            i, j = radius+dy, radius+dx
            slope = field[i:i+SIZE,j:j+SIZE] / np.float32(np.hypot(dx,dy))
            np.maximum(horizon, slope, out=horizon)
        blocked = horizon**2 / (1 + horizon**2)
        moments[:,:,0] += blocked
        moments[:,:,1] += blocked * np.float32(u)
        moments[:,:,2] += blocked * np.float32(v)
    moments /= samples
    moments[:,:,1:] += .5
    return (np.clip(moments,0,1)*255).round().astype(np.uint8)

def grain():
    # Periodic height derivatives for filtered, object-locked satin grain.
    height = np.random.default_rng(347).standard_normal((128,128))
    dx = np.roll(height,1,1) - np.roll(height,-1,1)
    dy = np.roll(height,1,0) - np.roll(height,-1,0)
    data = np.stack((dx*.15,dy*.15,height*.21),axis=-1) + .5
    Image.fromarray((np.clip(data,0,1)*255).round().astype(np.uint8)).save(OUTPUT/'typeball-grain.png')

def bake(pages, outlines, profile):
    if OUTPUT == IOS: grain()
    tiles = {char: visibility(shape,profile) for char,shape in outlines.items()}
    for page, rows in pages.items():
        atlas = np.vstack([np.hstack([tiles[c] for c in row]) for row in rows])
        Image.fromarray(atlas).save(OUTPUT/f'typeball-{page}-occlusion.png')
