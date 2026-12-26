"""finish.py: last touches on the plant and paving maps; run after city/green.py. Only ever lowers values, so running it again changes nothing.
- high up and on snow only a few conifers are left, and nothing grows on the steepest walls
- a bare strip along the shore of every lake, so that no grass stands in the water"""
import json, os, cv2, numpy as np
from PIL import Image
D = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../data/world"); W = json.load(open(f"{D}/world.json"))
i = cv2.imread(f"{D}/height.webp", -1); h = (i[..., 1].astype(np.int64) * 256 + i[..., 2]) / 65535 * 2816 - 256
gy, gx = np.gradient(h, 8.0); slope = np.hypot(gx, gy); half = lambda a: a.reshape(2048, 2, 2048, 2).mean((1, 3))
snow = np.asarray(Image.open(f"{D}/control.webp").convert("RGB"))[..., 0] / 255.0; dry = np.asarray(Image.open(f"{D}/control.webp").convert("RGB"))[..., 2] / 255.0; hh, sl = half(h), half(slope)
hi = np.clip(snow + np.clip((hh - 780) / 720, 0, 1) * np.clip(.75 - np.clip((sl - .45) / .5, 0, 1) * .9, 0, 1) * (1 - dry), 0, 1)               # as in terrain.gdshader
f = np.array(Image.open(f"{D}/flora.webp").convert("RGB")); c, d = f[..., 0] >> 4, f[..., 0] & 15; alp = (hi > .22) & (c >= 1) & (c <= 5)
cap = np.round(15 * np.clip(1 - hi * 1.35, 0, 1) ** 1.6 * np.clip((1500 - hh) / 500, 0, 1) * (sl < 1.1)).astype(int); d2 = np.where(alp, np.minimum(d, cap), d); c2 = np.where(alp, 1, c); c2[d2 == 0] = 0
print("alpine cells", int(alp.sum()), "density", int(d[alp].sum()), "->", int(d2[alp].sum())); f[..., 0] = c2 * 16 + d2; Image.fromarray(f).save(f"{D}/flora.webp", lossless=True, quality=100, method=6)
p = np.array(Image.open(f"{D}/paved.webp").convert("L")).astype(np.float32); n = 0
for l in W["lakes"]:
    u0, u1, v0, v1 = (int(round(l[k] / 8)) + 2048 + e for k, e in (("x0", -5), ("x1", 6), ("z0", -5), ("z1", 6))); w = (h[v0:v1, u0:u1] < l["level"] + .25).astype(np.uint8)
    t = cv2.distanceTransform(1 - w, cv2.DIST_L2, 5) * 8 + 4.75; q = p[v0:v1, u0:u1]; m = np.minimum(q, t / 32 * 255); n += int((m < q - .5).sum()); p[v0:v1, u0:u1] = np.where(m < q - .5, m, q)
print("shore cells", n); Image.fromarray(np.clip(p + .5, 0, 255).astype(np.uint8)).save(f"{D}/paved.webp", lossless=True, quality=100, method=6)
