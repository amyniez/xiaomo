"""从「手放鼠标」的 AI 改图里只取发生变化的区域，做成可直接叠在 idle 帧上的贴片。

和 apply_glasses.py 同一套思路：拿改图跟原图逐像素比，差异大的地方留 alpha，其余全透明；
边缘羽化，避免贴片边界出现硬边。裁剪框必须与图生成时用的框一致。
"""
import os, sys, json, urllib.request
import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BOX = (520, 330, 800, 610)   # 280x280，与生成时的正方形裁剪一致
THR = 18


def build(frame_path, res_url, out_path, tmpdir, tag):
    x0, y0, x1, y1 = BOX
    w, h = x1 - x0, y1 - y0
    frame = Image.open(frame_path).convert('RGBA')
    orig = np.array(frame.crop(BOX)).astype(np.float32)

    tmp = os.path.join(tmpdir, 'mouse_%s.png' % tag)
    if not os.path.exists(tmp):
        urllib.request.urlretrieve(res_url, tmp)
    res = Image.open(tmp).convert('RGBA').resize((w, h), Image.LANCZOS)
    new = np.array(res).astype(np.float32)

    d = np.abs(new[:, :, :3] - orig[:, :, :3]).max(axis=2)

    def skin(a):
        r, g, b = a[:, :, 0], a[:, :, 1], a[:, :, 2]
        return (r > 130) & (r - g > 18) & (g - b > 4) & (r - b > 25)

    # 手移动后，旧位置和新位置都要覆盖：旧位置要抹掉手，新位置要放手，
    # 两边都靠“肤色”定位，比整块差异遮罩干净得多。
    hand = skin(new) | skin(orig)
    hand = ndimage.binary_closing(hand, np.ones((13, 13)))
    hand = ndimage.binary_dilation(hand, np.ones((11, 11)))
    m = ndimage.gaussian_filter(hand.astype(np.float32), 3.0)
    m = np.clip(m * 1.35, 0, 1)
    m *= (orig[:, :, 3] > 10)                 # 原图透明处不贴，避免把白底带进来

    solid = (m > 0.5)
    solid = ndimage.binary_erosion(solid, np.ones((3, 3)))
    alpha = np.maximum(m, ndimage.gaussian_filter(solid.astype(np.float32), 1.0)) * (orig[:, :, 3] / 255.0)

    out = new.copy()
    out[:, :, 3] = np.clip(alpha, 0, 1) * 255
    Image.fromarray(out.clip(0, 255).astype(np.uint8)).save(out_path)

    # 预览：合成到原帧上看效果
    comp = np.array(frame).astype(np.float32)
    a = out[:, :, 3:4] / 255.0
    comp[y0:y1, x0:x1, :3] = out[:, :, :3] * a + comp[y0:y1, x0:x1, :3] * (1 - a)
    prev = Image.fromarray(comp.clip(0, 255).astype(np.uint8)).crop(BOX)
    bg = Image.new('RGB', prev.size, (245, 245, 245))
    bg.paste(prev, (0, 0), prev)
    bg.resize((520, 520), Image.LANCZOS).save(os.path.join(ROOT, 'docs', '_mouse_%s.png' % tag))
    return float((alpha > 0.5).mean())


if __name__ == '__main__':
    tmpdir = os.path.join(os.environ['TEMP'], 'mousehand')
    os.makedirs(tmpdir, exist_ok=True)
    jobs = json.load(open(sys.argv[1], encoding='utf-8'))
    for j in jobs:
        cover = build(os.path.join(ROOT, j['path']), j['url'],
                      os.path.join(ROOT, j['out']), tmpdir, j['tag'])
        print(f"{j['out']}: 实心覆盖 {cover * 100:.1f}%")
