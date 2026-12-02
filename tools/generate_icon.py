# -*- coding: utf-8 -*-
"""生成带中国元素的睡眠监测 App 图标（iOS 全尺寸）。

设计：深黛蓝夜空 + 金色弯月 + 朱红印章「眠」+ 金色祥云纹 + 点点金星。
在 2048x2048 上渲染主图，再缩放到 iOS 所需的全部尺寸。
"""
import os
import math
import random

import numpy as np
from PIL import Image, ImageDraw, ImageFont

S = 2048  # 主图尺寸（高分辨率渲染，缩放后抗锯齿更好）

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "SleepMonitor", "Assets.xcassets", "AppIcon.appiconset"))

# 中文字体（优先楷体，更接近传统书写）
FONT_CANDIDATES = [
    r"C:\Windows\Fonts\STKAITI.TTF",
    r"C:\Windows\Fonts\simkai.ttf",
    r"C:\Windows\Fonts\STZHONGS.TTF",
    r"C:\Windows\Fonts\simsun.ttc",
    r"C:\Windows\Fonts\msyh.ttc",
]
FONT = next((f for f in FONT_CANDIDATES if os.path.exists(f)), None)
if FONT is None:
    raise SystemExit("未找到中文字体")


def make_background():
    """深黛蓝垂直渐变 + 中心微光。"""
    top = np.array([0x1E, 0x30, 0x66], dtype=np.float32)   # 黛蓝
    bot = np.array([0x0C, 0x14, 0x30], dtype=np.float32)   # 深夜蓝
    t = np.linspace(0.0, 1.0, S, dtype=np.float32)[:, None]
    grad = top[None, :] + (bot - top)[None, :] * t          # (S, 3)
    arr = np.repeat(grad[:, None, :], S, axis=1)            # (S, S, 3)

    yy, xx = np.mgrid[0:S, 0:S].astype(np.float32)
    d2 = (xx - 1000.0) ** 2 + (yy - 860.0) ** 2
    glow = np.exp(-d2 / (2.0 * 700.0 ** 2))[..., None]
    glow_color = np.array([0x3A, 0x52, 0x9C], dtype=np.float32)  # 稍亮的靛蓝
    arr = arr + glow * (glow_color - arr)
    return np.clip(arr, 0, 255).astype(np.uint8)


def draw_clouds(draw):
    """金色祥云纹（螺旋卷云），淡淡地铺在背景上。"""
    gold = (0xF6, 0xC4, 0x53)

    def spiral(cx, cy, scale, alpha, start_angle, direction):
        pts = []
        turns = 1.9
        steps = 260
        for i in range(steps):
            f = i / (steps - 1)
            th = start_angle + direction * f * turns * 2 * math.pi
            r = (8 + 64 * f) * scale
            pts.append((cx + r * math.cos(th), cy + r * math.sin(th)))
        draw.line(pts, fill=gold + (alpha,), width=max(2, int(14 * scale)), joint="curve")

    # 两处淡淡的卷云，分别在左上、右下
    spiral(330, 330, 1.5, 70, 2.4, -1)
    spiral(1720, 1650, 1.2, 60, 0.9, 1)


def draw_stars(draw):
    rng = random.Random(20261130)
    for _ in range(64):
        x = rng.randint(60, S - 60)
        y = rng.randint(40, int(S * 0.72))
        r = rng.randint(3, 10)
        alpha = rng.randint(60, 200)
        draw.ellipse([x - r, y - r, x + r, y + r], fill=(0xF6, 0xC4, 0x53, alpha))


def make_crescent_mask():
    """金月掩膜：大圆减去偏移圆，得到开口向右的弯月。"""
    mask = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(mask)
    R = 560
    cx, cy = 990, 850
    d.ellipse([cx - R, cy - R, cx + R, cy + R], fill=255)
    r = 560
    ox, oy = 1320, 800
    d.ellipse([ox - r, oy - r, ox + r, oy + r], fill=0)
    return mask


def make_gold_layer():
    """金色渐变图层（弯月用）。"""
    top = np.array([0xFF, 0xE0, 0x82], dtype=np.float32)
    bot = np.array([0xE4, 0xA0, 0x1A], dtype=np.float32)
    t = np.linspace(0.0, 1.0, S, dtype=np.float32)[:, None]
    grad = top[None, :] + (bot - top)[None, :] * t
    arr = np.repeat(grad[:, None, :], S, axis=1)
    return Image.fromarray(arr.astype(np.uint8), "RGB")


def draw_seal(draw):
    """朱红印章「眠」。"""
    x0, y0, x1, y1 = 1510, 1520, 1920, 1930
    draw.rounded_rectangle([x0, y0, x1, y1], radius=48, fill=(0xC6, 0x28, 0x28, 255))
    inset = 28
    draw.rounded_rectangle(
        [x0 + inset, y0 + inset, x1 - inset, y1 - inset],
        radius=34, outline=(255, 255, 255, 255), width=12,
    )
    font = ImageFont.truetype(FONT, 300)
    draw.text(((x0 + x1) / 2, (y0 + y1) / 2), "眠", font=font, fill=(255, 255, 255, 255), anchor="mm")


def main():
    arr = make_background()
    base = Image.fromarray(arr, "RGB").convert("RGBA")

    # 祥云（透明图层叠加上去）
    overlay = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    draw_clouds(ImageDraw.Draw(overlay))
    base = Image.alpha_composite(base, overlay)

    draw = ImageDraw.Draw(base)
    draw_stars(draw)

    base.paste(make_gold_layer(), (0, 0), make_crescent_mask())

    draw = ImageDraw.Draw(base)
    draw_seal(draw)

    final = base.convert("RGB")

    os.makedirs(OUT, exist_ok=True)
    sizes = {
        "icon-20.png": 20, "icon-20@2x.png": 40, "icon-20@3x.png": 60,
        "icon-29.png": 29, "icon-29@2x.png": 58, "icon-29@3x.png": 87,
        "icon-40.png": 40, "icon-40@2x.png": 80, "icon-40@3x.png": 120,
        "icon-60@2x.png": 120, "icon-60@3x.png": 180,
        "icon-1024.png": 1024,
    }
    for name, size in sizes.items():
        final.resize((size, size), Image.LANCZOS).save(os.path.join(OUT, name))
    # 另存一张预览图方便查看
    final.resize((512, 512), Image.LANCZOS).save(os.path.join(HERE, "icon_preview.png"))
    print("OK ->", OUT)


if __name__ == "__main__":
    main()
