"""lampmap.py: light of the street lamps at street level, 4 m per pixel over the city (same frame as yards.webp), 255 = twice the light right under a lamp.
Positions as in src/props.gd _streets()."""
import numpy as np, cv2, os
D = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../data/city/"); c = np.fromfile(D + "cells.bin", np.float32).reshape(-1, 12); W, H = 1792, 1408; OX, OZ = -3760.0, 9720.0; m = np.zeros((H, W), np.float32); n_ = 0
def kernel(k, a, r=30): y, x = np.mgrid[-r:r + 1, -r:r + 1] * 2.0; return k / (x * x + y * y + a) ** 1.5
def splat(x, z, K):
    global n_; n_ += 1; r = K.shape[0] // 2; i, j = int(round((x - OX) / 2 - .5)), int(round((z - OZ) / 2 - .5)); a0, a1, b0, b1 = max(i - r, 0), min(i + r + 1, W), max(j - r, 0), min(j + r + 1, H)
    if a1 > a0 and b1 > b0: m[b0:b1, a0:a1] += K[b0 - j + r:b1 - j + r, a0 - i + r:a1 - i + r]
big, small, old = kernel(165, 30), kernel(90, 20), kernel(34, 11)
for x0, x1, z0, z1, *hw, kind, mask, spec, rad in c:
    a0, a1, b0, b1 = x0 + hw[0], x1 - hw[1], z0 + hw[2], z1 - hw[3]
    for s in range(4):
        L = b1 - b0 if s < 2 else a1 - a0; n = max(int(np.floor(L / 30 + .5)), 1); st = L / n
        for j in range(n):
            t = (j + .5) * st; sc = 1.0 if hw[s] > 8 else .76; q = hw[s] < 4; o = .6 if q else .6 - 2.05 * sc; splat(*((a0 + o, b0 + t), (a1 - o, b0 + t), (a0 + t, b0 + o), (a0 + t, b1 - o))[s], old if q else (big if sc == 1 else small))
print(n_, "lamps", m.max(), m.mean()); cv2.imwrite(D + "lamps.webp", np.clip(cv2.resize(m, (W // 2, H // 2), interpolation=cv2.INTER_AREA) * 127.5 + .5, 0, 255).astype(np.uint8), [cv2.IMWRITE_WEBP_QUALITY, 78]); print(os.path.getsize(D + "lamps.webp"))
