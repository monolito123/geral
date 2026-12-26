#!/usr/bin/env python3
"""Shapes the sea floor and saves space; run last of all tools that touch the heights.
- walls that drop tens of metres within one cell (moles, quays, fjords) get a natural slope below the water: the smooth interpolation of the heights would overshoot there and stick out of the sea
- the deep sea, which nobody sees, is smoothed and stored in coarse steps; steep rock on land needs no centimetres either
- bounds.bin (lowest and highest value of every 64 m field) follows"""
import os, sys, cv2, numpy as np
from PIL import Image
D = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../data/world"); src = sys.argv[1] if len(sys.argv) > 1 else f"{D}/height.webp"
im = cv2.imread(src, -1); q = im[..., 1].astype(np.int64) * 256 + im[..., 2]; U = 2816 / 65535; h = q * U - 256; n = 4096
c, lab, st, _ = cv2.connectedComponentsWithStats((h < -.5).astype(np.uint8), connectivity=8); sea = (st[lab, cv2.CC_STAT_AREA] > 4000) & (lab > 0); print("sea", round(float(sea.mean()), 3), "parts", [int(x) for x in sorted(st[1:, cv2.CC_STAT_AREA])[-6:]])
# a cone of loose rock below every edge: no steeper than 1.1 : 1, seven metres down at the foot of the wall
a = np.minimum(h, -4.0).astype(np.float32); a[~sea & (h < -.5)] = -999.0
for _ in range(26):
    b = a
    for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0), (1, 1), (1, -1), (-1, 1), (-1, -1)):
        s = np.roll(a, (dy, dx), (0, 1)); b = np.maximum(b, s - 8.8 * np.hypot(dx, dy))
    if np.abs(b - a).max() < 1e-3: break
    a = b
g = np.where(sea & (h < -6), np.maximum(h, np.minimum(a, -6.0)), h); print("raised cells", int((g > h + .5).sum()), "most", round(float((g - h).max()), 1))
# deep water: soft, and in steps of 1.4 m
w = np.clip((-20 - g) / 25, 0, 1) * sea; m = sea.astype(np.float32); f = lambda z, s: cv2.GaussianBlur((z * m).astype(np.float32), (0, 0), s) / np.maximum(cv2.GaussianBlur(m, (0, 0), s), 1e-3)
g = g * (1 - w) + np.minimum(f(np.maximum(g, -90), 7), -18) * w; r = np.clip(np.round((g + 256) / U), 0, 65535).astype(np.int64); r = np.where(sea & (np.abs(g - h) > 1e-9), r, q); deep = sea & (g < -30); r = np.where(deep, (r + 16) // 32 * 32, r)
# land: the step follows the steepness of a 256 m field
B = 32; l = r * U - 256; e = (np.abs(np.diff(l, axis=1, append=l[:, -1:])) + np.abs(np.diff(l, axis=0, append=l[-1:]))) / 16; e = e.reshape(n // B, B, n // B, B).mean((1, 3)); k = np.ones_like(e, np.int64); k[e >= .16] = 3; k[e >= .30] = 8; k = np.kron(k, np.ones((B, B), np.int64)); land = ~sea & (l > 30); r = np.where(land, (r + k // 2) // k * k, r); r = np.clip(r, 0, 65535)
d = r * U - 256 - h; print("largest change on land", round(float(np.abs(d[~sea]).max()), 3), "m, sea shallower than 6 m", round(float(np.abs(d[sea & (h > -6)]).max()), 3))
o = np.zeros((n, n, 3), np.uint8); o[..., 0] = r & 255; o[..., 1] = r >> 8; Image.fromarray(o).save(f"{D}/height.webp", lossless=True, quality=100, method=6); print("height.webp", os.path.getsize(f"{D}/height.webp"))
p = np.pad(r, ((1, 2), (1, 2)), "edge"); mn = np.full((512, 512), 1 << 30); mx = np.zeros((512, 512), np.int64)      # one cell more on every side, because the heights are interpolated smoothly
for y in range(11):
    for x in range(11): t = np.pad(p[y::8, x::8], ((0, 1), (0, 1)), "edge")[:512, :512]; mn = np.minimum(mn, t); mx = np.maximum(mx, t)
old = np.fromfile(f"{D}/bounds.bin", np.uint16).reshape(512, 512, 2).astype(np.int64); print("bounds: fields that differ", int((old[..., 0] != mn).sum()), int((old[..., 1] != mx).sum())); np.stack([mn // 32 * 32, np.minimum((mx + 31) // 32 * 32, 65535)], -1).astype(np.uint16).tofile(f"{D}/bounds.bin")      # outwards, in steps of 1.4 m
