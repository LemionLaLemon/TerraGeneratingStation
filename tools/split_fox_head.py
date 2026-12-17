#!/usr/bin/env python3
"""Splits the fox sheets in imported/ into head-only and body-without-head sheets (same grid), so the
head can be rotated separately in game. Needs Pillow, numpy, scipy.   python3 tools/split_fox_head.py"""
from PIL import Image
import numpy as np
from scipy import ndimage as ndi

SHEETS = {"walk": (4, 3, 12), "idle": (3, 2, 5)}  # cols, rows, frames

for name, (cols, rows, n) in SHEETS.items():
    im = np.array(Image.open(f"imported/{name}-body-sheet.webp").convert("RGBA"))
    head = np.zeros_like(im)
    body = im.copy()
    fw, fh = im.shape[1] / cols, im.shape[0] / rows
    for i in range(n):
        c, r = i % cols, i // cols
        x0, y0, x1, y1 = round(c * fw), round(r * fh), round((c + 1) * fw), round((r + 1) * fh)
        a = im[y0:y1, x0:x1, 3] > 0
        lab, k = ndi.label(ndi.binary_dilation(a > 0, iterations=6))
        best, top = None, 10**9
        for j in range(1, k + 1):
            m = (lab == j) & (im[y0:y1, x0:x1, 3] > 20)
            if m.sum() > 3000:  # real parts, not specks
                ys = np.where(m)[0]
                if ys.min() < top:
                    top, best = ys.min(), j
        hm = (lab == best) & a
        head[y0:y1, x0:x1][hm] = im[y0:y1, x0:x1][hm]
        body[y0:y1, x0:x1][hm] = 0
    Image.fromarray(head).save(f"imported/fox-{name}-head.png")
    Image.fromarray(body).save(f"imported/fox-{name}-nohead.png")
    print(name, "ok")
