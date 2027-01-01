#!/usr/bin/env python3
"""Rebuild graphics/ and screenshots/ from raw/ (needs Google Chrome and Pillow)."""
import subprocess, tempfile
from pathlib import Path
from PIL import Image, ImageCms

ROOT = Path(__file__).resolve().parent
TYPEBALL = ROOT.parent / "Typeball"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
SRGB = ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes()
W, H, TOP, RAW_W = 1080, 1920, 320, 1280   # canvas, caption area (17%), capture width
NAMES = ["type", "pinyin", "autocorrect", "home", "settings"]
CAPTIONS = {
    "en-US": ["Every key turns the ball and strikes", "Chinese pinyin that forgives typos",
              "English autocorrect, undone with one backspace", "Nothing you type is uploaded",
              "Tune key sounds, key preview and the look"],
    "zh-CN": ["每按一键，字球转动敲下", "拼音输入，错拼也能识别", "英文纠错，退格即可恢复",
              "输入内容不会上传", "声音、按键预览、外观都能调"],
}
# (displayed width, source y0, source y1): 1-3 drop the toolbar, empty paper and nav bar;
# 4-5 drop the status bar and end between two settings cards, above the home indicator.
FRAMES = [(1020, 870, 2760)] * 3 + [(810, 150, 2600)] * 2
# Image 1: round enlargement of the ball window, real pixels of the same capture.
# Ball centre in raw pixels; it moves with the last letter typed, so check it after a retake.
BALL = {"en-US": (989, 1919), "zh-CN": (660, 1919)}
ZOOM, LENS, LENS_Y = 2.3, 360, 520   # enlargement over the capture, diameter, canvas y of centre

def lens(raw, x, y):
    width = FRAMES[0][0]
    cx = min((W - width) / 2 + x * width / RAW_W, W - 80 - LENS / 2)
    return (f'<div style="position:absolute;left:{cx-LENS/2}px;top:{LENS_Y-LENS/2}px;width:{LENS}px;height:{LENS}px;'
            f'box-sizing:border-box;border-radius:50%;border:4px solid #C9C1B2;overflow:hidden">'
            f'<img src="{raw.as_uri()}" style="position:absolute;width:{W*ZOOM}px;max-width:none;'
            f'left:{LENS/2-4-x*W/RAW_W*ZOOM}px;top:{LENS/2-4-y*W/RAW_W*ZOOM}px"></div>')

def head(lang, width, height):
    return f"""<!doctype html><html lang="{lang}"><meta charset="utf-8"><style>
body{{margin:0;width:{width}px;height:{height}px;overflow:hidden;background:#F8F5EE;color:#211D2E;
 font-family:-apple-system,'SF Pro Display','PingFang SC',sans-serif}}</style>"""

def screenshot(lang, caption, raw, width, y0, y1, ball=None):
    k = width / RAW_W
    return head(lang, W, H) + f"""<style>
h1{{margin:0 70px;height:{TOP}px;display:flex;align-items:center;justify-content:center;
 text-align:center;font-size:64px;line-height:1.25;font-weight:600;text-wrap:balance}}
.shot{{margin:0 auto;width:{width}px;height:{round((y1-y0)*k)}px;overflow:hidden;position:relative;
 border-radius:48px}}
.shot img{{display:block;width:{width}px;margin-top:{-y0*k}px}}
.shot::after{{content:"";position:absolute;inset:0;border:3px solid #C9C1B2;border-radius:48px}}
</style><h1><span>{caption}</span></h1><div class="shot"><img src="{raw.as_uri()}"></div>{lens(raw, *ball) if ball else ""}"""

def feature(lang, line):
    # Crop of raw/feature-ball.png (render_ball.py): the ball in its carriage.
    x0, y0, cw, ch = 325, 70, 1365, 1060
    pw, ph = 540, 420
    k = ph / ch
    return head(lang, 1024, 500) + f"""<style>
@font-face{{font-family:Zilla;src:url("{(TYPEBALL / 'fonts/ZillaSlab-SemiBold.ttf').as_uri()}")}}
.text{{position:absolute;left:64px;top:0;height:500px;width:350px;display:flex;flex-direction:column;
 justify-content:center}}
h1{{margin:0;font:90px/1 Zilla,serif}}
i{{width:64px;height:8px;background:#D4452F;margin:26px 0}}
p{{margin:0;font-size:28px;line-height:1.4;text-wrap:balance}}
.ball{{position:absolute;left:434px;top:40px;width:{pw}px;height:{ph}px;border-radius:32px;overflow:hidden}}
.ball img{{position:absolute;width:{2020*k}px;left:{pw/2-(x0+cw/2)*k}px;top:{-y0*k}px}}
</style><div class="text"><h1>Typeball</h1><i></i><p>{line}</p></div>
<div class="ball"><img src="{(ROOT / 'raw/feature-ball.png').as_uri()}"></div>"""

def render(tmp, html, width, height, out):
    page, png = Path(tmp, "page.html"), Path(tmp, "page.png")
    page.write_text(html)
    # Headless Chrome keeps part of a short window for itself: ask for more, then crop.
    subprocess.run([CHROME, "--headless", "--disable-gpu", "--hide-scrollbars",
                    "--force-device-scale-factor=1", "--force-color-profile=srgb",
                    f"--window-size={width},{height+200}", f"--screenshot={png}", page.as_uri()],
                   check=True, capture_output=True)
    out.parent.mkdir(parents=True, exist_ok=True)
    Image.open(png).convert("RGB").crop((0, 0, width, height)).save(out, icc_profile=SRGB, optimize=True)
    print(out.relative_to(ROOT))

def icon():
    # Same look as the launcher icon (Design/Typeball/Icon/export.sh), full square for Play.
    art = Image.open(TYPEBALL / "Icon/appicon.png").convert("RGBA")
    full = Image.alpha_composite(Image.new("RGBA", art.size, "#EFEBE2"), art)
    out = ROOT / "graphics/icon.png"
    out.parent.mkdir(parents=True, exist_ok=True)
    full.resize((512, 512), Image.LANCZOS).save(out, icc_profile=SRGB, optimize=True)
    print(out.relative_to(ROOT))

def main():
    icon()
    with tempfile.TemporaryDirectory() as tmp:
        for lang, captions in CAPTIONS.items():
            render(tmp, feature(lang, captions[0]), 1024, 500, ROOT / "graphics" / lang / "feature.png")
            for i, (name, caption, frame) in enumerate(zip(NAMES, captions, FRAMES), 1):
                stem = f"{i:02d}-{name}"
                html = screenshot(lang, caption, ROOT / "raw" / lang / f"{stem}.png", *frame,
                                  ball=BALL[lang] if i == 1 else None)
                render(tmp, html, W, H, ROOT / "screenshots" / lang / "phoneScreenshots" / f"{stem}.png")

main()
