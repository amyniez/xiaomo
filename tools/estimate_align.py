"""用 SSD 模板匹配估计每帧相对 idle 的 (缩放, dx, dy)。

思路：从 idle 取一块高信息量的模板（书堆），在候选缩放 s 下把待测帧缩放 1/s，
再在 ±60px 内滑窗求平方差，取最小者。SSD 用 FFT 计算，稳定且不会像 NCC 那样炸。
"""
import numpy as np, os, json
from PIL import Image
from scipy.signal import fftconvolve
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# 模板区：书堆（纹理强、每帧都有、且不会被手遮住）
TPL = (566, 596, 250, 175)  # x,y,w,h


def gray(path):
    a = np.array(Image.open(path).convert('RGBA')).astype(np.float32)
    return a[:, :, :3].mean(axis=2) * (a[:, :, 3] / 255.0)


def best_shift(ref_patch, img, span=60):
    t = ref_patch - ref_patch.mean()
    t2 = (t ** 2).sum()
    corr = fftconvolve(img, t[::-1, ::-1], mode='valid')
    s1 = fftconvolve(img, np.ones_like(t), mode='valid')
    s2 = fftconvolve(img ** 2, np.ones_like(t), mode='valid')
    ssd = s2 - 2 * corr + t2  # 模板已去均值，等价（常数项抵消）
    h, w = ssd.shape
    cy, cx = h // 2, w // 2
    y0, y1 = max(0, cy - span), min(h, cy + span)
    x0, x1 = max(0, cx - span), min(w, cx + span)
    sub = ssd[y0:y1, x0:x1]
    iy, ix = np.unravel_index(np.argmin(sub), sub.shape)
    return x0 + ix, y0 + iy, float(sub[iy, ix] / t2)


def estimate(refp, framep, scales=np.arange(0.96, 1.041, 0.004)):
    ref = gray(refp)
    f0 = gray(framep)
    px, py, pw, ph = TPL
    tpl = ref[py:py + ph, px:px + pw]
    best = None
    for s in scales:
        f = ndimage.zoom(f0, 1.0 / s, order=1)
        sx, sy, cost = best_shift(tpl, f)
        # f 是 frame 缩了 1/s 的结果：frame 坐标 = zoomed 坐标 * s
        if best is None or cost < best[3]:
            best = (s, sx * s, sy * s, cost)
    return best


if __name__ == '__main__':
    out = {}
    for t in ('day', 'night'):
        refp = os.path.join(ROOT, 'assets', t, 'idle.png')
        print('==', t)
        for n in ('typing', 'typing_l', 'typing_r', 'tea', 'sleep'):
            p = os.path.join(ROOT, 'assets', t, n + '.png')
            if not os.path.exists(p):
                continue
            s, dx, dy, cost = estimate(refp, p)
            print(f'  {n:9s} scale={s:.3f} dx={dx - TPL[0]:+.1f} dy={dy - TPL[1]:+.1f} cost={cost:.4f}')
            out[f'{t}/{n}'] = dict(scale=float(s), dx=float(dx - TPL[0]), dy=float(dy - TPL[1]))
    json.dump(out, open(os.path.join(ROOT, 'tools', 'frame_align.json'), 'w'), indent=1)
    print('-> tools/frame_align.json')
