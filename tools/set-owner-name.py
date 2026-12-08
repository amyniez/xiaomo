# -*- coding: utf-8 -*-
"""
把显示器背面便利贴上的名字换成自己的。

用法：
    python tools/set-owner-name.py "Lin Chen"        # 写进所有白天/夜间帧
    python tools/set-owner-name.py "林辰" --preview   # 只出预览图，不动素材
    python tools/set-owner-name.py --restore         # 还原（从 .namebak）

实现说明：
  贴纸在 1400x1250 画布上的位置固定，形状是平行四边形（透视极轻），
  所以用两个边向量定义仿射，把纸面展开成正面图 -> 擦字 -> 写字 -> 仿射贴回。
  不做两次透视，避免角点顺序错导致文字被拉歪。
"""
import os
import sys
import shutil
import numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# 便利贴四角（1400x1250 画布坐标）：左上、右上、右下、左下
QUAD = [(323.0, 249.0), (426.8, 285.6), (433.7, 373.6), (329.9, 337.0)]

FRAMES = [
    r"assets\day\idle.png", r"assets\day\sleep.png", r"assets\day\tea.png",
    r"assets\day\typing.png", r"assets\day\typing_l.png", r"assets\day\typing_r.png",
    r"assets\night\idle.png", r"assets\night\sleep.png", r"assets\night\tea.png",
    r"assets\night\typing.png", r"assets\night\typing_l.png", r"assets\night\typing_r.png",
]

FONT_EN = r"C:\Windows\Fonts\segoesc.ttf"
FONT_CN = r"C:\Windows\Fonts\simkai.ttf"
INK = (56, 54, 74)

SCALE = 3.2        # 展开图相对原图的放大倍数（写字更清晰）
PAD = 10           # 回贴时的外扩像素，避免边缘接缝


def affine_from_quad(quad, scale=SCALE, pad=PAD):
    """返回: 展开图尺寸, 展开图坐标->画布坐标 的 3x3 矩阵(A), A 的逆(B)"""
    tl, tr, br, bl = [np.array(p, float) for p in quad]
    u = (tr - tl)                    # 水平边向量
    v = (bl - tl)                    # 垂直边向量
    W = int(round(np.hypot(*u) * scale))
    H = int(round(np.hypot(*v) * scale))
    us = u / np.hypot(*u) / scale    # 展开图 1px 对应的画布位移
    vs = v / np.hypot(*v) / scale
    A = np.array([[us[0], vs[0], tl[0]],
                  [us[1], vs[1], tl[1]],
                  [0.0,   0.0,   1.0]])
    return (W, H), A, np.linalg.inv(A)


def unfold(img, size, A):
    """按仿射从画布采出正面纸面图。变换系数是 展开图坐标 -> 画布坐标。"""
    c = (A[0, 0], A[0, 1], A[0, 2],
         A[1, 0], A[1, 1], A[1, 2])
    return img.convert("RGB").transform(size, Image.AFFINE, c, Image.BICUBIC)


def erase_text(flat):
    """逐行中位色填掉手写字迹，只保留纸面本身的明暗渐变。"""
    a = np.asarray(flat).astype(np.float32)
    g = a.mean(axis=2)
    row_med = np.median(g, axis=1, keepdims=True)
    mask = g < row_med * 0.88
    m = Image.fromarray((mask * 255).astype(np.uint8))
    m = m.filter(ImageFilter.MaxFilter(13)).filter(ImageFilter.GaussianBlur(4))

    out = a.copy()
    for y in range(a.shape[0]):
        rg = g[y]
        paper = rg >= np.median(rg) * 0.96      # 只取纸面亮部，避开字迹
        if paper.sum() < 8:
            paper = rg >= np.median(rg)
        out[y] = np.median(a[y][paper], axis=0)

    # 加回纸面纹理：按行做很轻的噪声，避免死平
    rng = np.random.default_rng(7)
    noise = rng.normal(0, 2.2, out.shape[:2])[:, :, None]
    out = np.clip(out + noise, 0, 255)

    clean = Image.fromarray(out.astype(np.uint8)).filter(ImageFilter.GaussianBlur(0.8))
    return Image.composite(clean, flat.convert("RGB"), m), m


def draw_name(flat, name):
    W, H = flat.size
    words = name.split()
    if len(words) >= 2:
        lines = [" ".join(words[:-1]), words[-1]]
    else:
        lines = [name]
    cn = any(ord(c) > 127 for c in name)
    font_path = FONT_CN if (cn and os.path.exists(FONT_CN)) else FONT_EN

    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)

    longest = max(lines, key=len)
    size = int(H * 0.225)
    while size > 12:
        f = ImageFont.truetype(font_path, size)
        if d.textlength(longest, font=f) <= W * 0.70:
            break
        size -= 2
    f = ImageFont.truetype(font_path, size)
    lh = int(size * 1.24)
    total = lh * len(lines)
    y = (H - total) // 2
    for ln in lines:
        tw = d.textlength(ln, font=f)
        d.text(((W - tw) / 2, y), ln, font=f, fill=INK + (255,))
        y += lh

    layer = layer.rotate(-1.6, resample=Image.BICUBIC, center=(W / 2, H / 2))
    layer = layer.filter(ImageFilter.GaussianBlur(0.5))

    out = flat.convert("RGBA")
    out.alpha_composite(layer)
    tmask = layer.split()[-1].filter(ImageFilter.MaxFilter(3)).filter(ImageFilter.GaussianBlur(1.5))
    return out.convert("RGB"), tmask


def paste_back(img, flat_new, size, Binv, quad, alpha):
    xs = [p[0] for p in quad]; ys = [p[1] for p in quad]
    bx0 = int(max(0, min(xs) - PAD)); bx1 = int(min(img.width, max(xs) + PAD))
    by0 = int(max(0, min(ys) - PAD)); by1 = int(min(img.height, max(ys) + PAD))
    rw, rh = bx1 - bx0, by1 - by0

    # 输出=ROI 局部像素，源=展开图像素；先把局部坐标平移成画布坐标
    c = (Binv[0, 0], Binv[0, 1], Binv[0, 0] * bx0 + Binv[0, 1] * by0 + Binv[0, 2],
         Binv[1, 0], Binv[1, 1], Binv[1, 0] * bx0 + Binv[1, 1] * by0 + Binv[1, 2])

    warped = flat_new.transform((rw, rh), Image.AFFINE, c, Image.BICUBIC)
    white = alpha.transform((rw, rh), Image.AFFINE, c, Image.BILINEAR)
    white = white.filter(ImageFilter.GaussianBlur(0.8))

    base = img.convert("RGB").crop((bx0, by0, bx1, by1))
    merged = Image.composite(warped, base, white)
    out = img.convert("RGB").copy()
    out.paste(merged, (bx0, by0))
    return out


def process(img, name, preview_path=None):
    size, A, Binv = affine_from_quad(QUAD)
    flat = unfold(img, size, A)
    flat, amask = erase_text(flat)
    if name:
        flat, tmask = draw_name(flat, name)
        amask = Image.fromarray(__import__("numpy").maximum(
            __import__("numpy").asarray(amask), __import__("numpy").asarray(tmask)).astype("uint8"))
    out = paste_back(img, flat, size, Binv, QUAD, amask)
    if preview_path:
        x0 = int(min(p[0] for p in QUAD)) - 70
        y0 = int(min(p[1] for p in QUAD)) - 60
        x1 = int(max(p[0] for p in QUAD)) + 60
        y1 = int(max(p[1] for p in QUAD)) + 50
        crop = out.crop((max(0, x0), max(0, y0), x1, y1))
        crop = crop.resize((crop.width * 2, crop.height * 2), Image.LANCZOS)
        crop.save(preview_path, optimize=True)
    return out


def main():
    args = [a for a in sys.argv[1:]]
    if "--restore" in args:
        n = 0
        for rel in FRAMES:
            p = os.path.join(ROOT, rel); bak = p + ".namebak"
            if os.path.exists(bak):
                shutil.copy2(bak, p); n += 1
        print("restored", n)
        return

    name = " ".join(a for a in args if not a.startswith("--")).strip()
    preview = "--preview" in args

    if preview:
        src = os.path.join(ROOT, FRAMES[0])
        img = Image.open(src)
        dst = os.path.join(ROOT, "docs", "note-preview.png")
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        process(img, name or "Jackson Zhao", dst)
        print("preview ->", dst)
        return

    if not name:
        print("用法: python tools/set-owner-name.py \"你的名字\" [--preview]")
        return
    done = 0
    for rel in FRAMES:
        p = os.path.join(ROOT, rel)
        if not os.path.exists(p):
            continue
        bak = p + ".namebak"
        if not os.path.exists(bak):
            shutil.copy2(p, bak)
        out = process(Image.open(bak), name)
        out.save(p, optimize=True)
        done += 1
    print("updated", done, "frames ->", name)


if __name__ == "__main__":
    main()
