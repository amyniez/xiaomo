# -*- coding: utf-8 -*-
"""
生成 docs/demo.gif：用软件自己的素材合成一段演示动图
（待机 -> 打字 -> 喝茶 -> 睡觉 -> 下班离场）

  python tools/make-demo-gif.py
"""
import os
import math
from PIL import Image, ImageDraw, ImageFont, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "docs", "demo.gif")

CROP = (96, 20, 1304, 1246)     # 四帧共用的裁切框，保证各状态严格对齐
IMG_H = 340                      # 缩放后人物画高度
PAD_X, PAD_TOP, PAD_BOT = 40, 54, 52

FPS = 8
DUR = int(1000 / FPS)

BG_TOP = (250, 248, 244)
BG_BOT = (235, 229, 220)
INK = (62, 58, 54)
MUTED = (150, 142, 132)

FONT = r"C:\Windows\Fonts\msyh.ttc"


def load(name):
    p = os.path.join(ROOT, "assets", "day", name + ".png")
    im = Image.open(p).convert("RGBA").crop(CROP)
    w = int(im.width * IMG_H / im.height)
    return im.resize((w, IMG_H), Image.LANCZOS)


def canvas_size():
    f = load("idle")
    return (f.width + PAD_X * 2, IMG_H + PAD_TOP + PAD_BOT)


def background(size):
    w, h = size
    img = Image.new("RGB", (w, h), BG_BOT)
    d = ImageDraw.Draw(img)
    for y in range(h):
        t = y / max(1, h - 1)
        c = tuple(int(BG_TOP[i] + (BG_BOT[i] - BG_TOP[i]) * t) for i in range(3))
        d.line([(0, y), (w, y)], fill=c)
    # 人物脚下的一层柔和投影
    sh = Image.new("L", (w, h), 0)
    ds = ImageDraw.Draw(sh)
    ds.ellipse([PAD_X + 6, PAD_TOP + IMG_H - 26, w - PAD_X - 6, PAD_TOP + IMG_H + 14], fill=70)
    sh = sh.filter(ImageFilter.GaussianBlur(16))
    img = Image.composite(Image.new("RGB", (w, h), (206, 198, 186)), img, sh)
    return img


def compose(bg, frame):
    out = bg.copy()
    out.paste(frame, (PAD_X, PAD_TOP), frame)
    return out


def label(img, text, sub=None):
    d = ImageDraw.Draw(img)
    f = ImageFont.truetype(FONT, 15)
    fs = ImageFont.truetype(FONT, 11)
    d.text((PAD_X - 4, 18), text, font=f, fill=INK)
    if sub:
        w = d.textlength(text, font=f)
        d.text((PAD_X - 4 + w + 8, 22), sub, font=fs, fill=MUTED)
    return img


def keycap(img, cx, cy, ch, prog):
    """键盘上方的小键帽气泡：上飘 + 淡出"""
    if prog <= 0 or prog >= 1:
        return img
    rise = 16 * prog
    alpha = int(235 * (1 - max(0, prog - 0.55) / 0.45))
    if alpha <= 4:
        return img
    w, h = 26, 30
    x, y = cx - w // 2, cy - h - rise
    layer = Image.new("RGBA", (w + 8, h + 8), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.rounded_rectangle([4, 3, 4 + w, 3 + h], radius=7, fill=(255, 255, 255, alpha),
                        outline=(214, 206, 196, alpha), width=1)
    f = ImageFont.truetype(FONT, 15)
    tw = d.textlength(ch, font=f)
    d.text((4 + w / 2 - tw / 2, 3 + h / 2 - 10), ch, font=f, fill=(60, 56, 52, alpha))
    img.paste(layer, (int(x - 4), int(y - 3)), layer)
    return img


def steam(img, cx, cy, prog, phase):
    """茶杯上方的两缕蒸汽"""
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    for i in range(2):
        p = (prog * 1.6 + phase + i * 0.5) % 1.0
        a = int(120 * math.sin(math.pi * p))
        if a <= 0:
            continue
        r = 5 + 7 * p
        yy = cy - 6 - 26 * p + i * 4
        xx = cx + (6 if i else -5) + 3 * math.sin(p * 6.2)
        d.ellipse([xx - r, yy - r * 0.8, xx + r, yy + r * 0.8], fill=(255, 255, 255, a))
    layer = layer.filter(ImageFilter.GaussianBlur(3))
    img.paste(layer, (0, 0), layer)
    return img


def zzz(img, cx, cy, prog, idx):
    """三个 Z 依次往上飘、放大、淡出"""
    p = prog
    alpha = int(238 * (1 - p) ** 1.15)
    if alpha <= 6:
        return img
    size = 15 + int(13 * p)
    f = ImageFont.truetype(FONT, size)
    xx = cx + 8 + 22 * p + 3 * math.sin(p * 6 + idx)
    yy = cy - 6 - 46 * p
    layer = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.text((xx, yy), "Z", font=f, fill=(86, 82, 78, alpha))
    layer = layer.filter(ImageFilter.GaussianBlur(0.5))
    img.paste(layer, (0, 0), layer)
    return img


def fade_to_bg(img, bg, k):
    return Image.blend(img, bg, k)


def main():
    size = canvas_size()
    bg = background(size)
    frames = []

    f_idle = load("idle")
    f_typing = load("typing")
    f_tea = load("tea")
    f_sleep = load("sleep")

    # 关键坐标（画布坐标）
    kb_cx = PAD_X + int(f_idle.width * 0.55)
    kb_cy = PAD_TOP + int(IMG_H * 0.44)
    cup_cx = PAD_X + int(f_idle.width * 0.13)
    cup_cy = PAD_TOP + int(IMG_H * 0.44)
    head_cx = PAD_X + int(f_idle.width * 0.60)
    head_cy = PAD_TOP + int(IMG_H * 0.24)

    # 1) 待机
    for i in range(10):
        img = compose(bg, f_idle)
        frames.append(label(img, "待机", "idle · 拖住可以挪位置"))

    # 2) 打字（键帽气泡交替）
    chars = ["A", "S", "D", "F"]
    n = 26
    for i in range(n):
        img = compose(bg, f_typing)
        cyc = i % 8
        ch = chars[(i // 3) % len(chars)]
        prog = (cyc / 8.0)
        if cyc < 7:
            img = keycap(img, kb_cx + 8 * math.sin(i * 0.9), kb_cy, ch, prog)
        frames.append(label(img, "打字", "按键有高亮 + 键帽气泡"))

    # 3) 喝茶
    n = 16
    for i in range(n):
        img = compose(bg, f_tea)
        img = steam(img, cup_cx, cup_cy, i / n, 0.0)
        frames.append(label(img, "喝茶", "45 秒没动就端杯"))

    # 4) 睡觉
    n = 14
    for i in range(n):
        img = compose(bg, f_sleep)
        for k in range(3):
            p = ((i / n) * 1.25 + k * 0.34) % 1.0
            img = zzz(img, head_cx, head_cy, p, k)
        frames.append(label(img, "睡觉", "180 秒没人理就趴桌"))

    # 5) 下班离场
    for i in range(1, 7):
        try:
            f = Image.open(os.path.join(ROOT, "assets", "exit", "day", "e%d.png" % i)).convert("RGBA").crop(CROP)
            f = f.resize((int(f.width * IMG_H / f.height), IMG_H), Image.LANCZOS)
        except Exception:
            continue
        for r in range(3):
            img = compose(bg, f)
            if i >= 5:
                img = fade_to_bg(img, bg, 0.30 + 0.2 * (i - 5) + 0.12 * r)
            frames.append(label(img, "下班", "右键 → 退出，不是直接关窗"))

    # 黑场过渡 + 回到待机
    for k in range(4):
        frames.append(fade_to_bg(compose(bg, f_idle), bg, 0.75 - 0.19 * k))

    # 保存 GIF
    pal = [f.convert("P", palette=Image.ADAPTIVE, colors=128) for f in frames]
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    pal[0].save(OUT, save_all=True, append_images=pal[1:], duration=DUR, loop=0, optimize=True, disposal=1)
    print("GIF:", OUT, os.path.getsize(OUT) // 1024, "KB,", len(frames), "帧", size)

    # 同时留一张封面
    cover = os.path.join(ROOT, "docs", "demo-cover.png")
    frames[12].save(cover, optimize=True)
    print("cover:", cover)


if __name__ == "__main__":
    main()
