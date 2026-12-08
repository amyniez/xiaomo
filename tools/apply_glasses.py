"""把 AI 改好的「黑粗框眼镜」头部小图贴回整帧。

只贴「跟原图不一样」的那块（眼镜），边缘羽化；AI 顺手改到的杯口、衣领之类不会被带进来。
"""
import os, sys, json, urllib.request
import numpy as np
from PIL import Image
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BOX = (740, 150, 1090, 500)      # 头部裁剪框（画布坐标）
THR = 14


def feather_mask(shape, sigma=5):
    return np.ones(shape, np.float32)


def apply_one(frame_path, res_url, tmpdir, tag, box=None):
    box = box or BOX
    x0, y0, x1, y1 = box
    w, h = x1 - x0, y1 - y0
    frame = Image.open(frame_path).convert('RGBA')
    orig = np.array(frame.crop(box)).astype(np.float32)

    tmp = os.path.join(tmpdir, 'res_%s.png' % tag)
    if not os.path.exists(tmp):
        urllib.request.urlretrieve(res_url, tmp)
    res = Image.open(tmp).convert('RGBA').resize((w, h), Image.LANCZOS)
    new = np.array(res).astype(np.float32)

    d = np.abs(new[:, :, :3] - orig[:, :, :3]).max(axis=2)
    m = (d > THR).astype(np.float32)
    m = ndimage.binary_closing(m > 0, np.ones((9, 9))).astype(np.float32)
    m = ndimage.binary_dilation(m > 0, np.ones((7, 7))).astype(np.float32)
    m = ndimage.gaussian_filter(m, 3.0)
    m = np.clip(m * 1.25, 0, 1)
    m *= (orig[:, :, 3] > 10)                      # 原图透明处不贴
    alpha = m[:, :, None]

    out = np.array(frame).astype(np.float32)
    region = out[y0:y1, x0:x1]
    blended = new * alpha + region * (1 - alpha)
    blended[:, :, 3] = np.maximum(region[:, :, 3], new[:, :, 3] * alpha[:, :, 0])
    out[y0:y1, x0:x1] = blended
    Image.fromarray(out.clip(0, 255).astype(np.uint8)).save(frame_path)
    return float((m > 0.5).mean())


if __name__ == '__main__':
    jobs = json.load(open(sys.argv[1], encoding='utf-8'))
    tmpdir = os.path.join(os.environ['TEMP'], 'glasses')
    os.makedirs(tmpdir, exist_ok=True)
    for j in jobs:
        cover = apply_one(os.path.join(ROOT, j['path']), j['url'], tmpdir, j['tag'],
                          j.get('box'))
        print(f"{j['path']}: 贴了 {cover * 100:.1f}%")
