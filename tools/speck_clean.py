"""清掉画面上零散的纯白小点（AI 生成时在轮廓边缘、发丝、桌沿留下的白屑）。

判据：近纯白(mn>=244) 的连通块，面积小、且大部分边缘紧贴透明区 -> 直接抠掉。
面积大或离透明区远的白（比如纸张、金属高光）保留。
"""
import sys, glob, os
import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def clean(path):
    im = Image.open(path).convert('RGBA')
    a = np.array(im)
    rgb = a[:, :, :3].astype(np.int16)
    al = a[:, :, 3]
    mn = rgb.min(axis=2)
    white = (al > 0) & (mn >= 244)
    lab, n = ndimage.label(white, structure=np.ones((3, 3), bool))
    if n == 0:
        return 0
    trans = al == 0
    # 每个白块边界上与透明像素相邻的比例
    near_t = ndimage.binary_dilation(trans, np.ones((3, 3), bool))
    sizes = ndimage.sum(white, lab, range(1, n + 1))
    touch = ndimage.sum(white & near_t, lab, range(1, n + 1))
    meanmn = ndimage.mean(mn.astype(np.float32), lab, range(1, n + 1))
    killed = 0
    remove_lab = []
    for i in range(n):
        s = sizes[i]
        if s <= 0:
            continue
        ratio = touch[i] / s
        if (s <= 160 and ratio >= 0.42) or (s <= 30 and meanmn[i] >= 248 and ratio >= 0.2):
            remove_lab.append(i + 1)
            killed += int(s)
    if remove_lab:
        m = np.isin(lab, remove_lab)
        a[m, 3] = 0
        Image.fromarray(a).save(path)
    return killed

total = 0
files = sorted(glob.glob(os.path.join(ROOT, 'assets', 'day', '*.png')) +
               glob.glob(os.path.join(ROOT, 'assets', 'night', '*.png')) +
               glob.glob(os.path.join(ROOT, 'assets', 'exit', '*', '*.png')))
for f in files:
    k = clean(f)
    total += k
    print(f'{os.path.relpath(f, ROOT)}  specks={k}')
print('total', total)
