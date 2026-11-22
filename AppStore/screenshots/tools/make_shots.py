#!/usr/bin/env python3
"""Make App Store screenshot sets from raw captures.

Usage: python3 make_shots.py <raw_dir> <out_dir> <width>x<height>

<raw_dir> holds raw captures named NN-name.png (any size, same aspect as the
target). For each one this writes:
  <out_dir>/plain/NN-name.png     resized to the exact size, opaque sRGB, no alpha
  <out_dir>/captioned/NN-name.png caption on top, screenshot below, same size
Captions come from captions.json next to this script (keyed by NN-name).
"""
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont, ImageCms

HERE = Path(__file__).resolve().parent
CANVAS = (233, 238, 232)   # CalmCanvas light
INK = (34, 54, 46)         # CalmInk light
ACCENT = (52, 90, 73)      # CalmAccent light
FONT = "/System/Library/Fonts/SFNSRounded.ttf"
FONT_FALLBACK = "/System/Library/Fonts/SFNS.ttf"


def font(size, weight="Semibold"):
    for path in (FONT, FONT_FALLBACK):
        try:
            f = ImageFont.truetype(path, size)
            try:
                f.set_variation_by_name(weight)
            except Exception:
                pass
            return f
        except OSError:
            continue
    return ImageFont.load_default()


def opaque_srgb(img):
    srgb = ImageCms.createProfile("sRGB")
    icc = img.info.get("icc_profile")
    if icc:
        try:
            src = ImageCms.ImageCmsProfile(__import__("io").BytesIO(icc))
            img = ImageCms.profileToProfile(img.convert("RGB") if img.mode not in ("RGB", "RGBA") else img,
                                            src, srgb, outputMode="RGB" if img.mode != "RGBA" else "RGBA")
        except Exception:
            pass
    if img.mode in ("RGBA", "LA", "P"):
        img = img.convert("RGBA")
        bg = Image.new("RGB", img.size, CANVAS)
        bg.paste(img, mask=img.split()[-1])
        img = bg
    return img.convert("RGB")


def save(img, path):
    path.parent.mkdir(parents=True, exist_ok=True)
    srgb = ImageCms.ImageCmsProfile(ImageCms.createProfile("sRGB")).tobytes()
    img.save(path, "PNG", icc_profile=srgb, optimize=True)


def captioned(shot, size, title, sub):
    w, h = size
    out = Image.new("RGB", size, CANVAS)
    d = ImageDraw.Draw(out)
    top = int(h * 0.055)
    unit = min(w, int(h * 0.46))  # portrait-equivalent width, keeps landscape captions sane
    tf = font(int(unit * 0.075), "Bold")
    sf = font(int(unit * 0.040), "Medium")
    tb = d.textbbox((0, 0), title, font=tf)
    d.text(((w - (tb[2] - tb[0])) / 2, top), title, font=tf, fill=INK)
    y = top + (tb[3] - tb[1]) + int(unit * 0.04)
    if sub:
        sb = d.textbbox((0, 0), sub, font=sf)
        d.text(((w - (sb[2] - sb[0])) / 2, y), sub, font=sf, fill=ACCENT)
        y += (sb[3] - sb[1])
    y += int(unit * 0.09)
    avail_h = h - y - int(h * 0.035)
    scale = min(avail_h / shot.height, (w * 0.86) / shot.width)
    sw, sh = int(shot.width * scale), int(shot.height * scale)
    small = shot.resize((sw, sh), Image.LANCZOS)
    radius = int(min(sw, sh) * 0.09)
    mask = Image.new("L", (sw, sh), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, sw - 1, sh - 1), radius, fill=255)
    x = (w - sw) // 2
    border = int(unit * 0.006)
    d.rounded_rectangle((x - border, y - border, x + sw + border, y + sh + border),
                        radius + border, fill=(206, 216, 207))
    out.paste(small, (x, y), mask)
    return out


def main():
    raw_dir, out_dir, dims = Path(sys.argv[1]), Path(sys.argv[2]), sys.argv[3]
    size = tuple(int(v) for v in dims.lower().split("x"))
    captions = json.loads((HERE / "captions.json").read_text())
    for src in sorted(raw_dir.glob("*.png")):
        img = opaque_srgb(Image.open(src))
        if abs(img.width / img.height - size[0] / size[1]) > 0.01:
            print(f"skip {src.name}: aspect {img.size} does not match {size}")
            continue
        plain = img if img.size == size else img.resize(size, Image.LANCZOS)
        save(plain, out_dir / "plain" / src.name)
        cap = captions.get(src.stem)
        if cap:
            save(captioned(img, size, cap["title"], cap.get("subtitle", "")), out_dir / "captioned" / src.name)
        print(f"ok {src.name} -> {size}")


if __name__ == "__main__":
    main()
