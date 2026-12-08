"""把离场六帧上那张黄色便利贴抹掉。

回退到 17:49 的那套素材后，画面里没有便利贴了，但离场帧（当时按带便利贴的场景做的）
还原样贴着，退出瞬间会突然多出一张便签。这里只在显示器背板那块矩形里做行内插值填充。
"""
import os
import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BOX = (305, 235, 445, 395)          # 显示器背板上的便利贴区域（画布坐标）
GROW = 4


def yellow_mask(rgb):
    r, g, b = rgb[:, :, 0].astype(int), rgb[:, :, 1].astype(int), rgb[:, :, 2].astype(int)
    return (r > 140) & (g > 130) & (r - b > 55)


def build_mask(path):
    im = Image.open(path).convert('RGBA')
    a = np.array(im)
    rgb = a[:, :, :3]
    m = np.zeros(a.shape[:2], bool)
    x0, y0, x1, y1 = BOX
    sub = yellow_mask(rgb[y0:y1, x0:x1])
    m[y0:y1, x0:x1] = sub
    m = ndimage.binary_dilation(m, np.ones((GROW * 2 + 1, GROW * 2 + 1)))
    return m


def inpaint_rows(arr, mask):
    out = arr.copy()
    h, w = mask.shape
    x0, y0, x1, y1 = BOX
    for y in range(y0 - GROW - 2, min(y1 + GROW + 2, h)):
        row_mask = mask[y, x0:x1]
        if not row_mask.any():
            continue
        xs = np.arange(x0, x1)
        good = xs[~row_mask]
        if len(good) < 4:
            continue
        for ch in range(3):
            vals = arr[y, good, ch].astype(float)
            filled = np.interp(xs, good, vals)
            sel = row_mask
            out[y, x0:x1, ch][sel] = filled[sel]
    return out


def main():
    day_mask = build_mask(os.path.join(ROOT, 'assets', 'exit', 'day', 'e1.png'))
    print('便利贴像素数', int(day_mask.sum()))
    for tone in ('day', 'night'):
        for i in range(1, 7):
            p = os.path.join(ROOT, 'assets', 'exit', tone, f'e{i}.png')
            im = Image.open(p).convert('RGBA')
            arr = np.array(im)
            fixed = inpaint_rows(arr, day_mask)
            # 轻微模糊让插值带子和背板融合，再补一点噪声
            alpha = arr[:, :, 3]
            blur = np.array(Image.fromarray(fixed[:, :, :3].astype(np.uint8)).filter(
                __import__('PIL.ImageFilter', fromlist=['GaussianBlur']).GaussianBlur(1.1)))
            m3 = day_mask[:, :, None]
            rgb = np.where(m3, blur, arr[:, :, :3])
            noise = (np.random.default_rng(i).normal(0, 2.0, rgb[:, :, 0].shape))[:, :, None]
            rgb = np.where(m3, rgb + noise, rgb)
            out = np.dstack([np.clip(rgb, 0, 255), alpha]).astype(np.uint8)
            Image.fromarray(out, 'RGBA').save(p)
            print('fixed', tone, f'e{i}')

    # 空场景（建离场帧用的底图）也一起擦掉，以后再重建不会把便签带回来
    sp = os.path.join(ROOT, 'assets', 'sprites', 'empty_scene.png')
    if os.path.exists(sp):
        im = Image.open(sp).convert('RGBA')
        arr = np.array(im)
        sx = im.size[0] / 1400.0
        m = np.zeros(arr.shape[:2], bool)
        x0, y0, x1, y1 = [int(v * sx) for v in BOX]
        m[y0:y1, x0:x1] = yellow_mask(arr[:, :, :3][y0:y1, x0:x1])
        m = ndimage.binary_dilation(m, np.ones((GROW * 2 + 1, GROW * 2 + 1)))
        fixed = inpaint_rows(arr, m)
        blur = np.array(Image.fromarray(fixed[:, :, :3].astype(np.uint8)).filter(
            __import__('PIL.ImageFilter', fromlist=['GaussianBlur']).GaussianBlur(1.1)))
        rgb = np.where(m[:, :, None], blur, arr[:, :, :3])
        out = np.dstack([rgb, arr[:, :, 3]]).astype(np.uint8)
        Image.fromarray(out, 'RGBA').save(sp)
        print('fixed empty_scene')


if __name__ == '__main__':
    main()
