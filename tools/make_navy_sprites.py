"""下载 navy 版离场贴片、抠掉白底、覆盖 assets/sprites。"""
import os, urllib.request
import numpy as np
from PIL import Image
from collections import deque

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
JOBS = [
    ('https://aka.doubaocdn.com/s/i3Exmx0eXU', 'stand.png'),
    ('https://aka.doubaocdn.com/s/bGFVjBIb8H', 'walk_a.png'),
    ('https://aka.doubaocdn.com/s/ggqQxVqWaE', 'walk_b.png'),
]


def cut_white(im, tol=18):
    a = np.array(im.convert('RGBA')).astype(np.int16)
    h, w = a.shape[:2]
    rgb = a[:, :, :3]
    # 用边角平均色当背景色
    corners = np.concatenate([rgb[0:6, 0:6].reshape(-1, 3), rgb[0:6, -6:].reshape(-1, 3),
                              rgb[-6:, 0:6].reshape(-1, 3), rgb[-6:, -6:].reshape(-1, 3)])
    bg = corners.mean(axis=0)
    dist = np.abs(rgb - bg).max(axis=2)
    near = dist <= tol
    seen = np.zeros((h, w), bool)
    dq = deque()
    for x in range(w):
        for y in (0, h - 1):
            if near[y, x] and not seen[y, x]:
                seen[y, x] = True; dq.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if near[y, x] and not seen[y, x]:
                seen[y, x] = True; dq.append((y, x))
    while dq:
        y, x = dq.popleft()
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            ny, nx = y + dy, x + dx
            if 0 <= ny < h and 0 <= nx < w and near[ny, nx] and not seen[ny, nx]:
                seen[ny, nx] = True; dq.append((ny, nx))
    a[:, :, 3] = np.where(seen, 0, a[:, :, 3])
    return Image.fromarray(a.astype(np.uint8))


def main():
    bak = os.path.join(ROOT, 'assets', 'sprites_plaid')
    os.makedirs(bak, exist_ok=True)
    for url, name in JOBS:
        tmp = os.path.join(bak, 'orig_' + name)
        dst = os.path.join(ROOT, 'assets', 'sprites', name)
        if not os.path.exists(tmp):
            urllib.request.urlretrieve(url, tmp)
        im = Image.open(tmp)
        out = cut_white(im)
        out.save(dst)
        print(name, im.size, '-> cut done')


if __name__ == '__main__':
    main()
