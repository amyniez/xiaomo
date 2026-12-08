"""夜间帧的“背景”要透明：AI 把台灯照出来的那片奶白光烘进了图里，
抠图时它被灯罩、显示器、桌面围住，泛洪进不去，于是变成一块死的白色。

做法：拿白天 6 张姿势帧的并集当作“实体轮廓”，夜里凡是落在轮廓外的像素一律透明。
灯光的柔和感由 fix-lamp.ps1 里程序画的暖光层负责，不再靠这张死白块。

注意：必须在 fix-lamp.ps1 之前跑，否则会把程序画的柔光层一起抹掉。
"""
import os
import numpy as np
from PIL import Image

ROOT = r"C:\Users\YiPei\Doubao\chats\2026-12-07\new-chat\mopet"
DAY = os.path.join(ROOT, "assets", "day")
NIGHT = os.path.join(ROOT, "assets", "night")
NAMES = ["idle", "typing", "typing_l", "typing_r", "tea", "sleep"]

obj = None
for n in NAMES:
    a = np.array(Image.open(os.path.join(DAY, n + ".png")).convert("RGBA"))
    m = a[..., 3] > 30
    obj = m if obj is None else (obj | m)

for n in NAMES:
    p = os.path.join(NIGHT, n + ".png")
    a = np.array(Image.open(p).convert("RGBA"))
    al = a[..., 3]
    before = int((al > 30).sum())
    al[~obj] = 0
    a[..., 3] = al
    Image.fromarray(a, "RGBA").save(p)
    print(f"{n}: 清掉轮廓外 {before - int((al > 30).sum())}px")

# 开灯帧：人物伸手去拧灯，手臂是白天帧里没有的新轮廓，用亮度保护（手臂是深色，光斑是亮的）
p = os.path.join(NIGHT, "lamp.png")
a = np.array(Image.open(p).convert("RGBA")).astype(int)
al = a[..., 3]
lum = 0.299 * a[..., 0] + 0.587 * a[..., 1] + 0.114 * a[..., 2]
kill = (al > 0) & ~obj & (lum >= 200)
al[kill] = 0
a[..., 3] = al
Image.fromarray(a.astype(np.uint8), "RGBA").save(p)
print(f"lamp: 清掉高亮度背景 {int(kill.sum())}px")
