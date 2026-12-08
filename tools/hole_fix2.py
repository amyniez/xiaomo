import os, sys, glob
import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = r"C:\Users\YiPei\Doubao\chats\2026-12-07\new-chat\mopet"

# 合法的白色物件，不动
PROTECT = [
    (315, 680, 805, 890),    # 桌上的白色纸张
    (225, 460, 345, 550),    # 马克杯
]

ST = np.array([[0, 1, 0], [1, 1, 1], [0, 1, 0]])


def fix(path, dry=False):
    img = Image.open(path).convert("RGBA")
    a = np.array(img)
    r, g, b, al = [a[..., i].astype(int) for i in range(4)]
    mx = np.maximum(np.maximum(r, g), b)
    mn = np.minimum(np.minimum(r, g), b)
    white = (al > 200) & (mn >= 246) & ((mx - mn) <= 16)
    lab, n = ndimage.label(white, structure=ST)
    border = set(lab[0]) | set(lab[-1]) | set(lab[:, 0]) | set(lab[:, -1])
    rep = []
    for i, sl in enumerate(ndimage.find_objects(lab), 1):
        if sl is None or i in border:
            continue
        m = lab == i
        area = int(m.sum())
        if area < 55:
            continue
        y0, y1 = sl[0].start, sl[0].stop
        x0, x1 = sl[1].start, sl[1].stop
        if any(not (x1 <= px0 or x0 >= px1 or y1 <= py0 or y0 >= py1)
               for (px0, py0, px1, py1) in PROTECT):
            continue
        vals = a[sl][m[sl]][:, :3].astype(int)
        if vals.std() > 7.0:
            continue
        mmin = vals.min(1)
        flat = float((mmin >= 252).mean())
        if flat >= 0.85 and float(mmin.mean()) >= 252.0:
            # 死平白 = 漏抠的背景口袋，直接抠掉
            a[m, 3] = 0
            ring = ndimage.binary_dilation(m, structure=ST, iterations=1) & ~m & (a[..., 3] > 200)
            a[ring, 3] = np.minimum(a[ring, 3], 120)
            rep.append(("cut ", area, (x0, y0, x1, y1)))
        else:
            # 物体内部的死白（金属高光、接缝反光）用周围颜色补
            solid = (a[..., 3] > 200) & ~ndimage.binary_dilation(m, structure=ST, iterations=2)
            idx = ndimage.distance_transform_edt(~solid, return_distances=False, return_indices=True)
            fill = a[idx[0], idx[1]].copy()
            dark = (fill[..., :3].astype(float) * 0.88).clip(0, 255).astype(np.uint8)
            a[m, :3] = dark[m]
            rep.append(("fill", area, (x0, y0, x1, y1)))
    if not dry:
        Image.fromarray(a, "RGBA").save(path)
    return rep


def close_seams(path):
    """把 1-2px 的透明缝（桌沿、物件接缝）补上，用邻近颜色填充，避免桌宠透出桌面颜色"""
    img = Image.open(path).convert("RGBA")
    a = np.array(img)
    al = a[..., 3]
    opaque = al > 200
    closed = ndimage.binary_closing(opaque, structure=np.ones((3, 3), bool), iterations=1)
    newly = closed & ~opaque
    if not newly.any():
        return 0
    lab, n = ndimage.label(newly, structure=ST)
    keep = np.zeros_like(newly)
    for i in range(1, n + 1):
        m = lab == i
        if int(m.sum()) > 2500:      # 太大的不是缝，是真空隙
            continue
        keep |= m
    if not keep.any():
        return 0
    idx = ndimage.distance_transform_edt(~opaque, return_distances=False, return_indices=True)
    fill = a[idx[0], idx[1]].copy()
    a[keep, :3] = (fill[keep, :3].astype(float) * 0.97).clip(0, 255).astype(np.uint8)
    a[keep, 3] = 255
    Image.fromarray(a, "RGBA").save(path)
    return int(keep.sum())


def soften_lamp(path):
    """台灯金属件上的死白高光（细白线/白块）压成柔和的金属反光，避免出现刺眼的白色"""
    img = Image.open(path).convert("RGBA")
    a = np.array(img)
    x0, y0, x1, y1 = 150, 55, 440, 700
    sub = a[y0:y1, x0:x1]
    al = sub[..., 3]
    r, g, b = sub[..., 0].astype(int), sub[..., 1].astype(int), sub[..., 2].astype(int)
    mn = np.minimum(np.minimum(r, g), b)
    mx = np.maximum(np.maximum(r, g), b)
    hot = (al > 200) & (mn >= 235) & ((mx - mn) <= 20)
    if not hot.any():
        return 0
    solid = (al > 200) & ~ndimage.binary_dilation(hot, structure=ST, iterations=3)
    idx = ndimage.distance_transform_edt(~solid, return_distances=False, return_indices=True)
    fill = sub[idx[0], idx[1]].copy()
    lit = (fill[..., :3].astype(float) * 1.18).clip(0, 255).astype(np.uint8)
    sub[hot, :3] = lit[hot]
    a[y0:y1, x0:x1] = sub
    Image.fromarray(a, "RGBA").save(path)
    return int(hot.sum())

if __name__ == "__main__":
    dry = "-n" in sys.argv
    files = sorted(glob.glob(os.path.join(ROOT, "assets", "day", "*.png"))) + \
            sorted(glob.glob(os.path.join(ROOT, "assets", "night", "*.png")))
    for f in files:
        rep = fix(f, dry=dry)
        seam = 0 if dry else close_seams(f)
        lamp = 0 if dry else soften_lamp(f)
        print(os.path.relpath(f, os.path.join(ROOT, "assets")), "->", len(rep), "fixes",
              sum(r[1] for r in rep), "px, seam", seam, "lamp", lamp)
