"""用桌子左下角做模板匹配，量出每帧相对 idle 的整数平移，确认帧间是否错位。"""
import numpy as np, os
from PIL import Image
from scipy.signal import fftconvolve

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def gray(p):
    a = np.array(Image.open(p).convert('RGB')).astype(np.float32).mean(axis=2)
    al = np.array(Image.open(p).convert('RGBA'))[:, :, 3].astype(np.float32) / 255.0
    return a * al

def bbox(p):
    al = np.array(Image.open(p).convert('RGBA'))[:, :, 3]
    ys, xs = np.where(al > 20)
    return xs.min(), ys.min(), xs.max(), ys.max(), al.shape

for t in ('day', 'night'):
    refp = os.path.join(ROOT, 'assets', t, 'idle.png')
    ref = gray(refp)
    print('==', t, 'idle bbox', bbox(refp))
    # 模板：桌子左下角一块（含桌腿与桌面边缘，各帧都有）
    ty, tx, th, tw = 780, 120, 180, 200
    tpl = ref[ty:ty + th, tx:tx + tw]
    tpl = tpl - tpl.mean()
    for n in ('typing', 'typing_l', 'typing_r', 'tea', 'sleep'):
        p = os.path.join(ROOT, 'assets', t, n + '.png')
        if not os.path.exists(p):
            continue
        g = gray(p)
        c = fftconvolve(g, tpl[::-1, ::-1], mode='valid')
        iy, ix = np.unravel_index(np.argmax(c), c.shape)
        print(f'  {n:9s} dx={ix - tx:+d} dy={iy - ty:+d}  bbox={bbox(p)[:4]}')
