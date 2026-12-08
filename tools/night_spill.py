"""夜间帧里被台灯照亮、又烘进了图里的不透明亮块，按“白天同位置是什么”来分两种处理：

- 小块的（物与物之间透出来的缝，比如鞋和桌腿之间）→ 直接抠透明，让它真的透出桌面
- 大块的（灯照在墙上的那一片光）→ 改成半透明暖色柔光，不透明也不是死白

白天的 6 张姿势帧取并集当“实体”参照。
"""
import os
import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = r"C:\Users\YiPei\Doubao\chats\2026-12-07\new-chat\mopet"
DAY = os.path.join(ROOT, "assets", "day")
NIGHT = os.path.join(ROOT, "assets", "night")
NAMES = ["idle", "typing", "typing_l", "typing_r", "tea", "sleep"]

ST = np.array([[0, 1, 0], [1, 1, 1], [0, 1, 0]])
GAP_MAX_AREA = 8000      # 小于这个面积当成“缝”
GLOW_ALPHA = 46

obj = None
for n in NAMES:
    a = np.array(Image.open(os.path.join(DAY, n + ".png")).convert("RGBA"))
    m = a[..., 3] > 30
    obj = m if obj is None else (obj | m)

for n in NAMES + ["lamp"]:
    p = os.path.join(NIGHT, n + ".png")
    a = np.array(Image.open(p).convert("RGBA"))
    al = a[..., 3]
    cand = (al > 8) & ~obj
    lab, cnt = ndimage.label(cand, structure=ST)
    cut = 0
    glow = 0
    glow_mask = np.zeros_like(cand)
    for i in range(1, cnt + 1):
        m = lab == i
        area = int(m.sum())
        if area < 60:
            continue
        if area <= GAP_MAX_AREA:
            al[m] = 0
            cut += area
        else:
            a[m, 0] = 255
            a[m, 1] = 243
            a[m, 2] = 214
            al[m] = GLOW_ALPHA
            glow_mask |= m
            glow += area
    if glow_mask.any():
        soft = ndimage.gaussian_filter(al.astype(np.float32), 7)
        zone = ndimage.binary_dilation(glow_mask, iterations=8)
        al = np.where(zone, np.minimum(al, soft), al)
    a[..., 3] = al.clip(0, 255).astype(np.uint8)
    Image.fromarray(a, "RGBA").save(p)
    print(f"{n}: 抠透明 {cut}px, 柔光 {glow}px")
