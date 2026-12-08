"""给 typing_l / typing_r 生成“只动手部”的贴片。

做法：把目标帧和底图（typing）做差，只保留连成片的差异区域（手/手臂），
再把这块差异图做腐蚀-膨胀去毛刺 + 高斯羽化，得到 alpha。这样贴片只在手真正动过的
地方覆盖底图，其余位置完全透明 —— 不会出现接缝，也不会因为两帧的透视差异让书本、
桌沿出现重影。
"""
import os, json
import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RECT = (470, 340, 1010, 640)
MIN_AREA = 1200
DIFF_T = 10


def load(p):
    return np.array(Image.open(p).convert('RGBA')).astype(np.float32)


def make_mask(base, src):
    d = np.abs(src[:, :, :3] - base[:, :, :3]).max(axis=2)
    m = d > DIFF_T
    m &= (src[:, :, 3] > 40) & (base[:, :, 3] > 40)
    m = ndimage.binary_opening(m, np.ones((5, 5)))
    lab, n = ndimage.label(m, np.ones((3, 3)))
    if n:
        sizes = ndimage.sum(m, lab, range(1, n + 1))
        keep = [i + 1 for i, s in enumerate(sizes) if s >= MIN_AREA]
        m = np.isin(lab, keep)
    m = ndimage.binary_closing(m, np.ones((15, 15)))
    m = ndimage.binary_dilation(m, np.ones((11, 11)))
    a = ndimage.gaussian_filter(m.astype(np.float32), 9)
    a = np.clip(a * 1.15, 0, 1)
    return a


def main():
    x0, y0, x1, y1 = RECT
    info = {'rect': RECT}
    for tone in ('day', 'night'):
        base = load(os.path.join(ROOT, 'assets', tone, 'typing.png'))
        for tag in ('l', 'r'):
            src = load(os.path.join(ROOT, 'assets', tone, f'typing_{tag}.png'))
            a = make_mask(base, src)
            crop = src[y0:y1, x0:x1].copy()
            crop[:, :, 3] *= a[y0:y1, x0:x1]
            out = os.path.join(ROOT, 'assets', tone, f'patch_{tag}.png')
            Image.fromarray(crop.clip(0, 255).astype(np.uint8)).save(out)
            cover = float((a[y0:y1, x0:x1] > 0.5).mean())
            print(f'{tone} patch_{tag}: 覆盖 {cover * 100:.1f}% 的贴片区')
            info[f'{tone}_{tag}'] = {'cover': round(cover, 3)}
    json.dump(info, open(os.path.join(ROOT, 'assets', 'hands.json'), 'w'), indent=1)


if __name__ == '__main__':
    main()
