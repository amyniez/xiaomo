"""测量各帧相对 idle 的平移偏移，看是不是每帧位置都不一样。"""
import numpy as np, os, sys
from PIL import Image
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def load(p):
    a = np.array(Image.open(p).convert('RGBA')).astype(np.float32)
    return a

def shift_of(ref, img):
    # 用 alpha 轮廓 + 灰度一起做相位相关
    g1 = ref[:, :, 3] / 255.0
    g2 = img[:, :, 3] / 255.0
    f1 = np.fft.rfft2(g1)
    f2 = np.fft.rfft2(g2)
    R = f1 * np.conj(f2)
    R /= np.maximum(np.abs(R), 1e-8)
    c = np.fft.irfft2(R, s=g1.shape)
    idx = np.unravel_index(np.argmax(c), c.shape)
    dy, dx = idx
    if dy > g1.shape[0] // 2: dy -= g1.shape[0]
    if dx > g1.shape[1] // 2: dx -= g1.shape[1]
    return dx, dy, float(c.max())

for t in ('day', 'night'):
    ref = load(os.path.join(ROOT, 'assets', t, 'idle.png'))
    print(f'== {t} ==')
    for n in ('typing', 'typing_l', 'typing_r', 'tea', 'sleep'):
        p = os.path.join(ROOT, 'assets', t, n + '.png')
        if not os.path.exists(p):
            continue
        img = load(p)
        print(f'  {n:9s}', shift_of(ref, img))
