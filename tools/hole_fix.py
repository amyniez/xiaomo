import sys, os, glob, json
import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = r"C:\Users\YiPei\Doubao\chats\2026-12-07\new-chat\mopet"

# 保护区域（画布坐标）：纸张、杯子、鞋底、椅面、灯罩灯泡、显示器屏幕，避免误伤合法的白色
PROTECT = [
    (315, 690, 800, 880),   # 桌上的白色纸张
    (225, 465, 340, 545),   # 马克杯
    (760, 900, 960, 1120),  # 运动鞋白底
    (1020, 200, 1320, 1000),# 米色椅子
    (200, 60, 400, 240),    # 台灯灯罩
]

def analyze(path):
    a = np.array(Image.open(path).convert("RGBA"))
    r, g, b, al = a[..., 0].astype(int), a[..., 1].astype(int), a[..., 2].astype(int), a[..., 3]
    mx = np.maximum(np.maximum(r, g), b); mn = np.minimum(np.minimum(r, g), b)
    cand = (al > 200) & (mn > 238) & ((mx - mn) < 14)
    lab, n = ndimage.label(cand, structure=np.array([[0,1,0],[1,1,1],[0,1,0]]))
    border = set(lab[0]) | set(lab[-1]) | set(lab[:,0]) | set(lab[:,-1])
    keep = np.zeros(lab.shape, bool)
    info = []
    for sl, i in zip(ndimage.find_objects(lab), range(1, n+1)):
        if sl is None or i in border: continue
        m = lab == i
        area = int(m.sum())
        if area < 60: continue
        y0, y1 = sl[0].start, sl[0].stop; x0, x1 = sl[1].start, sl[1].stop
        if any(not (x1 <= px0 or x0 >= px1 or y1 <= py0 or y0 >= py1) for (px0, py0, px1, py1) in PROTECT):
            continue
        vals = np.stack([r[m], g[m], b[m]], 1)
        std = float(vals.std())
        if std > 6.0:      # 有明暗过渡的（纸、鞋底等）留着
            continue
        fill = area / float((x1-x0)*(y1-y0))
        keep |= m
        info.append(dict(area=area, box=(x0, y0, x1, y1), std=round(std,2), fill=round(fill,2)))
    return a, keep, info

def debug(src, dst):
    a, keep, info = analyze(src)
    comp = Image.new("RGBA", (a.shape[1], a.shape[0]), (18, 122, 92, 255))
    comp.alpha_composite(Image.fromarray(a, "RGBA"))
    arr = np.array(comp)
    arr[keep] = [255, 0, 200, 255]
    Image.fromarray(arr, "RGBA").save(dst)
    return info

if __name__ == "__main__":
    for f in sorted(glob.glob(os.path.join(ROOT, "assets", "day", "*.png"))):
        name = os.path.splitext(os.path.basename(f))[0]
        info = debug(f, os.path.join(ROOT, "docs", "_holes_%s.png" % name))
        print(name, len(info), "total px", sum(d["area"] for d in info))
        for d in sorted(info, key=lambda d: -d["area"])[:8]:
            print("   ", d)
