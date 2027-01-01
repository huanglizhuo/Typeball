#!/usr/bin/env python3
"""Rebuild Design/AppStore/screenshots/ from raw/ (needs Google Chrome and Pillow)."""
import io, subprocess, sys, tempfile
from pathlib import Path
from PIL import Image, ImageCms

ROOT = Path(__file__).resolve().parent
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
W, H, TOP = 1320, 2868, 440          # canvas (iPhone 6.9") and caption area
NAMES = ["type", "pinyin", "autocorrect", "home", "settings"]
CAPTIONS = {
    "zh-Hans": ["每按一键，字球转动敲下", "拼音输入，错拼也能识别", "英文纠错，退格即可恢复",
                "输入内容不会上传", "声音、按键预览、外观都能调"],
    "en-US": ["Every key turns the ball and strikes", "Chinese pinyin that forgives typos",
              "English autocorrect, undone with one backspace", "Nothing you type is uploaded",
              "Tune key sounds, key preview and the look"],
}
# (displayed width, source y0, source y1) — shots 1-3 crop away the status and nav bars.
FRAMES = [(1180, 370, 2800)] * 3 + [(1080, 0, 2634)] * 2   # 4-5 end between two settings rows, above the home indicator
# Image 1: round enlargement of the ball window, real pixels of the same capture.
# Ball centre in raw pixels; it moves with the last letter typed, so check it after a retake.
BALL = {"zh-Hans": (649, 1874), "en-US": (983, 1874)}
ZOOM, LENS, LENS_Y = 2.3, 430, 860   # enlargement over the capture, diameter, canvas y of centre

def lens(raw, x, y):
    k = FRAMES[0][0] / W
    cx = min((W - FRAMES[0][0]) / 2 + x * k, W - 110 - LENS / 2)
    return (f'<div style="position:absolute;left:{cx-LENS/2}px;top:{LENS_Y-LENS/2}px;width:{LENS}px;height:{LENS}px;'
            f'box-sizing:border-box;border-radius:50%;border:4px solid #C9C1B2;overflow:hidden">'
            f'<img src="{raw.as_uri()}" style="position:absolute;width:{W*ZOOM}px;max-width:none;'
            f'left:{LENS/2-4-x*ZOOM}px;top:{LENS/2-4-y*ZOOM}px"></div>')

def page(lang, caption, raw, width, y0, y1, ball=None):
    k = width / W
    return f"""<!doctype html><html lang="{lang}"><meta charset="utf-8"><style>
body{{margin:0;width:{W}px;height:{H}px;overflow:hidden;background:#F8F5EE;color:#211D2E;
 font-family:-apple-system,'SF Pro Display','PingFang SC',sans-serif}}
h1{{margin:0 100px;height:{TOP}px;display:flex;align-items:center;justify-content:center;
 text-align:center;font-size:76px;line-height:1.25;font-weight:600;text-wrap:balance}}
.shot{{margin:0 auto;width:{width}px;height:{round((y1-y0)*k)}px;overflow:hidden;position:relative;
 border-radius:64px}}
.shot img{{display:block;width:{width}px;margin-top:{-y0*k}px}}
.shot::after{{content:"";position:absolute;inset:0;border:3px solid #C9C1B2;border-radius:64px}}
</style><h1><span>{caption}</span></h1><div class="shot"><img src="{raw.as_uri()}"></div>{lens(raw, *ball) if ball else ""}"""

def main():
    srgb = ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes()
    with tempfile.TemporaryDirectory() as tmp:
        for lang, captions in CAPTIONS.items():
            out = ROOT / "screenshots" / lang
            out.mkdir(parents=True, exist_ok=True)
            for i, (name, caption, frame) in enumerate(zip(NAMES, captions, FRAMES), 1):
                stem = f"{i:02d}-{name}"
                html, png = Path(tmp, f"{lang}-{stem}.html"), Path(tmp, f"{lang}-{stem}.png")
                html.write_text(page(lang, caption, ROOT / "raw" / lang / f"{stem}.png", *frame,
                                     ball=BALL[lang] if i == 1 else None))
                subprocess.run([CHROME, "--headless", "--disable-gpu", "--hide-scrollbars",
                                "--force-device-scale-factor=1", "--force-color-profile=srgb",
                                f"--window-size={W},{H}", f"--screenshot={png}", html.as_uri()],
                               check=True, capture_output=True)
                image = Image.open(png).convert("RGB")
                assert image.size == (W, H), image.size
                image.save(out / f"{stem}.png", icc_profile=srgb)
                print(out / f"{stem}.png")

main()
