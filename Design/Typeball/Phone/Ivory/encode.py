"""Join cached Blender passes at 1:1 pixel scale and mux the mechanical score."""

import json
import subprocess
import sys
from functools import lru_cache
from pathlib import Path

import cv2

from score import END, FPS

root = Path(sys.argv[1])
output = Path(sys.argv[3]).resolve() if len(sys.argv) > 3 else Path(__file__).resolve().parent


@lru_cache(24)
def read(name):
    image = cv2.imread(str(root / (name + ".png")))
    if image is None:
        raise OSError(name)
    return image


def compose(n, data):
    names = data["frames"][n - 1]
    frame = read(names[0]).copy()
    for name in names[1:]:
        tile = read(name)
        _, (x, y, X, Y), _ = data["plan"][name]
        assert tile.shape == (Y - y, X - x, 3), (name, tile.shape)
        # Exclude the very outer pixels of each border render (Cycles filter footprint).
        trim = 0 if name.startswith("paper") else 3
        frame[y + trim : Y - trim, x + trim : X - trim] = tile[trim : Y - y - trim, trim : X - x - trim]
    return frame


def movie(file, width, height, frames, audio):
    cmd = [
        "ffmpeg",
        "-loglevel",
        "error",
        "-y",
        "-f",
        "rawvideo",
        "-pix_fmt",
        "bgr24",
        "-s",
        f"{width}x{height}",
        "-r",
        str(FPS),
        "-i",
        "pipe:0",
        "-i",
        str(root / "Mechanism.wav"),
        "-af",
        audio,
        "-vf",
        "scale=out_color_matrix=bt709:out_range=tv",
        "-c:v",
        "libx264",
        "-crf",
        "13",
        "-preset",
        "medium",
        "-pix_fmt",
        "yuv420p",
        "-colorspace",
        "bt709",
        "-color_primaries",
        "bt709",
        "-color_trc",
        "bt709",
        "-c:a",
        "aac",
        "-b:a",
        "192k",
        "-movflags",
        "+faststart",
        str(output / file),
    ]
    with subprocess.Popen(cmd, stdin=subprocess.PIPE) as p:
        for im in frames:
            assert im.shape == (height, width, 3)
            p.stdin.write(im.tobytes())
        p.stdin.close()
        if p.wait():
            raise RuntimeError("Encoding failed")


if __name__ == "__main__":
    mode = sys.argv[2]
    if mode == "macro":
        names = json.loads((root / "macro.json").read_text())
        movie(
            "Ivory-Detail.mp4",
            1440,
            360,
            map(read, names),
            "atrim=start_sample=212800:end_sample=340800,asetpts=PTS-STARTPTS,asetrate=24000,aresample=48000,afade=t=in:d=0.05,afade=t=out:st=5.18:d=0.15",
        )
    else:
        data = json.loads((root / "plan.json").read_text())
        if mode == "main":
            assert len(data["frames"]) == END
            movie("Ivory.mp4", 1200, 1320, (compose(n, data) for n in range(1, END + 1)), "anull")
            cv2.imwrite(str(output / "Ivory.png"), compose(END, data))
        else:
            cv2.imwrite(str(root / "check.png"), compose(int(mode), data))
