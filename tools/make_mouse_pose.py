"""把桌上的鼠标「挪到人物手底下」，做成一块可直接叠在 idle 上的贴片。

为什么要挪鼠标而不是挪手：人物的手是整张位图的一部分，硬挪会撕开手臂；
鼠标是一小块深色椭圆、四周都是平坦桌面，抠下来重贴几乎不露痕迹。
做好之后，待机时叠上这块贴片，看起来就是「手搭在鼠标上」；
运行时再让这块贴片随真实鼠标做小幅平移，鼠标就跟着动了。
"""
import os
import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BOX = (520, 330, 800, 610)          # 贴片矩形
x0, y0, x1, y1 = BOX
W, H = x1 - x0, y1 - y0

SRC = (556, 440, 618, 484)          # 鼠标原位
DST_XY = (642, 506)                 # 挪到的手掌下方
ROTATE = 4


def build(tone):
    frame = Image.open(os.path.join(ROOT, f'assets/{tone}/idle.png')).convert('RGBA')
    crop = frame.crop(BOX)
    base = np.array(crop).astype(np.float32)

    # 1. 抠鼠标（含阴影）
    mx0, my0, mx1, my1 = SRC
    m = np.array(frame.crop(SRC)).astype(np.float32)
    lum = m[:, :, :3].mean(axis=2)
    alpha = (lum < 128).astype(np.float32)
    alpha = ndimage.binary_closing(alpha > 0, np.ones((5, 5))).astype(np.float32)
    alpha = ndimage.binary_fill_holes(alpha > 0).astype(np.float32)
    lab, n = ndimage.label(alpha > 0)
    if n:
        sizes = ndimage.sum(alpha > 0, lab, range(1, n + 1))
        keep = np.zeros(n + 1, bool)
        keep[int(np.argmax(sizes)) + 1] = True
        alpha = (keep[lab]).astype(np.float32)
    alpha = ndimage.gaussian_filter(alpha, 1.4)
    m[:, :, 3] = alpha * 255
    mouse = Image.fromarray(m.clip(0, 255).astype(np.uint8)).rotate(
        ROTATE, resample=Image.BICUBIC, expand=True)

    # 2. 用右侧那块干净桌面把鼠标留下的空洞补上（垂直渐变 + 极轻噪点）
    patch_w, patch_h = mx1 - mx0, my1 - my0
    sx0, sy0 = mx0 - x0, my0 - y0
    strip = base[max(0, sy0 - 4):sy0 + patch_h + 4, sx0 + patch_w + 8:sx0 + patch_w + 44, :3]
    top = np.median(strip[:16].reshape(-1, 3), axis=0)
    bot = np.median(strip[-16:].reshape(-1, 3), axis=0)
    t = np.linspace(0, 1, patch_h)[:, None, None]
    fill = top[None, None, :] * (1 - t) + bot[None, None, :] * t
    fill = np.repeat(fill, patch_w, axis=1)
    fill = fill + np.random.default_rng(7).normal(0, 1.4, fill.shape)
    yy, xx = np.mgrid[0:patch_h, 0:patch_w]
    e = np.minimum(np.minimum(xx, patch_w - 1 - xx), np.minimum(yy, patch_h - 1 - yy)).astype(np.float32)
    fe = np.clip(e / 5.0, 0, 1)[:, :, None]
    base[sy0:sy0 + patch_h, sx0:sx0 + patch_w, :3] = (
        fill * fe + base[sy0:sy0 + patch_h, sx0:sx0 + patch_w, :3] * (1 - fe))

    # 3. 鼠标贴到手掌下面
    layer = Image.fromarray(base.clip(0, 255).astype(np.uint8))
    layer.alpha_composite(mouse, (DST_XY[0] - x0, DST_XY[1] - y0))

    out = np.array(layer).astype(np.float32)
    out[:, :, 3] = np.array(crop)[:, :, 3]      # 只保留人物轮廓内的部分
    Image.fromarray(out.clip(0, 255).astype(np.uint8)).save(
        os.path.join(ROOT, f'assets/{tone}/patch_mouse.png'))

    bg = Image.new('RGB', (W, H), (245, 245, 245))
    prev = Image.fromarray(out.clip(0, 255).astype(np.uint8))
    bg.paste(prev, (0, 0), prev)
    bg.resize((520, 520), Image.LANCZOS).save(os.path.join(ROOT, f'docs/_pose_{tone}.png'))
    print(f'{tone}: ok -> assets/{tone}/patch_mouse.png')


if __name__ == '__main__':
    for t in ('day', 'night'):
        build(t)



