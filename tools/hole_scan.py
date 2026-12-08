import sys, os, glob
import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = r"C:\Users\YiPei\Doubao\chats\2026-12-07\new-chat\mopet"

def scan(path, min_area=120):
    a = np.array(Image.open(path).convert("RGBA"))
    r, g, b, al = a[..., 0].astype(int), a[..., 1].astype(int), a[..., 2].astype(int), a[..., 3]
    lum = (r + g + b) / 3.0
    light = (al > 200) & (lum > 222) & ((np.maximum(np.maximum(r, g), b) - np.minimum(np.minimum(r, g), b)) < 26)
    lab, n = ndimage.label(light, structure=np.array([[0,1,0],[1,1,1],[0,1,0]]))
    out = []
    border_ids = set(lab[0]) | set(lab[-1]) | set(lab[:,0]) | set(lab[:,-1])
    trans = al < 110
    trans_dil = ndimage.binary_dilation(trans, iterations=2)
    for i in range(1, n + 1):
        if i in border_ids:
            continue
        m = lab == i
        area = int(m.sum())
        if area < min_area:
            continue
        ys, xs = np.where(m)
        out.append(dict(area=area, x0=int(xs.min()), x1=int(xs.max()), y0=int(ys.min()), y1=int(ys.max()),
                        mean=(int(r[m].mean()), int(g[m].mean()), int(b[m].mean())),
                        alpha_edge=bool((m & trans_dil).sum() > 0)))
    out.sort(key=lambda d: -d["area"])
    return out

if __name__ == "__main__":
    files = sorted(glob.glob(os.path.join(ROOT, "assets", "day", "*.png"))) + sorted(glob.glob(os.path.join(ROOT, "assets", "night", "*.png")))
    for f in files:
        print("===", os.path.relpath(f, os.path.join(ROOT, "assets")))
        for d in scan(f)[:12]:
            print("   area=%6d box=(%4d,%4d)-(%4d,%4d) %3dx%-3d mean=%s edge=%s" % (
                d["area"], d["x0"], d["y0"], d["x1"], d["y1"], d["x1"]-d["x0"]+1, d["y1"]-d["y0"]+1, d["mean"], d["alpha_edge"]))
