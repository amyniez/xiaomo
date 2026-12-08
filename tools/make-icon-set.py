"""把选定的极简线稿图做成全套应用图标（PNG 多尺寸 + 多尺寸 ico）。

- 圆角外的白底抠成透明（只从四角 flood fill，不吃线稿）
- 小尺寸先给线条做一次加粗再缩放，16/24/32 才看得清
"""
import os
from collections import deque

import numpy as np
from PIL import Image, ImageFilter

ROOT = r"C:\Users\YiPei\Doubao\chats\2026-12-07\new-chat\mopet"
SRC = os.path.join(os.environ['TEMP'], 'logo_src.png')
MASTER = 1024

im = Image.open(SRC).convert('RGB')
big = im.resize((1536, 1536), Image.LANCZOS) if im.size[0] < 1536 else im

arr = np.array(big).astype(np.int16)
h, w = arr.shape[:2]

# --- 从四角 flood fill 白色区域 ---
white_like = (arr[:, :, 0] > 238) & (arr[:, :, 1] > 238) & (arr[:, :, 2] > 232)
mask = np.zeros((h, w), bool)
q = deque()
for cy, cx in ((0, 0), (0, w - 1), (h - 1, 0), (h - 1, w - 1)):
    if white_like[cy, cx]:
        mask[cy, cx] = True
        q.append((cy, cx))
while q:
    y, x = q.popleft()
    for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
        ny, nx = y + dy, x + dx
        if 0 <= ny < h and 0 <= nx < w and white_like[ny, nx] and not mask[ny, nx]:
            mask[ny, nx] = True
            q.append((ny, nx))

alpha = np.where(mask, 0, 255).astype(np.uint8)
a_img = Image.fromarray(alpha).filter(ImageFilter.GaussianBlur(0.8))
rgba = big.convert('RGBA')
rgba.putalpha(a_img)
print('透明角处理完成，被抠掉的像素占比 %.1f%%' % (mask.mean() * 100))

master = rgba.resize((MASTER, MASTER), Image.LANCZOS)

# --- 小尺寸用的“粗线版”：浅色线条膨胀 ---
rgb = np.array(master.convert('RGB'))
lum = rgb.mean(axis=2)
thick = np.array(Image.fromarray(lum.astype(np.uint8)).filter(ImageFilter.MaxFilter(5)))
boosted = rgb.copy()
gain = np.clip((thick.astype(np.int16) - lum.astype(np.int16)), 0, 255) / 255.0
boosted = (rgb.astype(np.float32) * (1 - gain[..., None]) +
           np.array([246, 240, 228], dtype=np.float32) * gain[..., None]).clip(0, 255).astype(np.uint8)
bold = Image.fromarray(boosted).convert('RGBA')
bold.putalpha(master.getchannel('A'))

SIZES = [16, 24, 32, 48, 64, 128, 256, 512, 1024]
out_dir = os.path.join(ROOT, 'assets', 'icons')
os.makedirs(out_dir, exist_ok=True)

for s in SIZES:
    src_img = bold if s <= 48 else master
    img = src_img.resize((s, s), Image.LANCZOS)
    if s <= 48:
        # 小图再收一点边缘，避免糊成一团灰
        img = img.filter(ImageFilter.UnsharpMask(radius=0.6, percent=70, threshold=0))
    img.save(os.path.join(out_dir, f'icon-{s}.png'))
    print('png', s)

# --- 多尺寸 ico ---
ico_path = os.path.join(out_dir, 'icon.ico')
master.save(ico_path, format='ICO',
            sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
print('ico ->', ico_path, os.path.getsize(ico_path) // 1024, 'KB')

# --- 放到位 ---
targets = {
    'icon.ico': os.path.join(ROOT, 'src-tauri', 'icons', 'icon.ico'),
    'icon.png': os.path.join(ROOT, 'src-tauri', 'icons', 'icon.png'),
    '32x32.png': os.path.join(ROOT, 'src-tauri', 'icons', '32x32.png'),
    '128x128.png': os.path.join(ROOT, 'src-tauri', 'icons', '128x128.png'),
    '128x128@2x.png': os.path.join(ROOT, 'src-tauri', 'icons', '128x128@2x.png'),
}
master.resize((512, 512), Image.LANCZOS).save(targets['icon.png'])
master.resize((32, 32), Image.LANCZOS).save(targets['32x32.png'])
master.resize((128, 128), Image.LANCZOS).save(targets['128x128.png'])
master.resize((256, 256), Image.LANCZOS).save(targets['128x128@2x.png'])
import shutil
shutil.copyfile(ico_path, targets['icon.ico'])
master.resize((512, 512), Image.LANCZOS).save(os.path.join(ROOT, 'assets', 'icon.png'))
print('已替换 src-tauri/icons 与 assets/icon.png')

# --- 预览：各尺寸并排 ---
prev_sizes = [16, 32, 48, 64, 128, 256]
pad = 24
W = sum(s + pad for s in prev_sizes) + pad
H = 256 + pad * 2
sheet = Image.new('RGB', (W, H), (245, 245, 247))
x = pad
for s in prev_sizes:
    img = Image.open(os.path.join(out_dir, f'icon-{s}.png'))
    tile = Image.new('RGBA', (s, s), (0, 0, 0, 0))
    tile.alpha_composite(img)
    sheet.paste(tile, (x, pad + (256 - s) // 2), tile)
    x += s + pad
sheet.save(os.path.join(ROOT, 'docs', 'icon-sizes.png'))
print('预览 -> docs/icon-sizes.png')
