"""flora.py: what grows where, for the scatter system. flora.webp (2048 x 2048, lossless, one texel = 16 m)
R = tree class * 16 + density 0..15, G = ground plant class * 16 + density 0..15."""
import json; from common import *; from PIL import Image
DST = os.environ.get("DST", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../data/world"))
h = np.load(f"{OUT}/h2.npy"); rd = np.load(f"{OUT}/roaddist.npy"); L = np.load(f"{OUT}/layers1.npz"); dw, dune = L["dw"].astype(np.float32), np.clip(L["dune"].astype(np.float32), 0, 1); W = json.load(open(f"{DST}/world.json"))
veg = np.asarray(Image.open(f"{DST}/veg.webp")).astype(np.float32) / 255; ctl = np.asarray(Image.open(f"{DST}/control.webp")).astype(np.float32) / 255; M = N // 2
half = lambda a, f=cv2.INTER_AREA: cv2.resize(a.astype(np.float32), (M, M), interpolation=f)
gy, gx = np.gradient(h, CELL); slope = half(np.hypot(gx, gy)); land = h > 0; sd = cv2.distanceTransform(land.astype(np.uint8), cv2.DIST_L2, 5) * CELL; hh, sdh = half(h), half(sd); dry, dn = half(dw), half(dune)
n1, n2, n3 = (cv2.resize(noise(s, f, 4), (M, M), interpolation=cv2.INTER_AREA) for s, f in ((301, 260), (302, 90), (303, 24)))
road = rd.reshape(M, 2, M, 2).min((1, 3)) * CELL; f, mead, snow, bare = veg[..., 0], veg[..., 1], ctl[..., 0], ctl[..., 1]
yy, xx = np.mgrid[0:M, 0:M]; X, Z = (xx * 2 + 1 - 2048.0) * 8, (yy * 2 + 1 - 2048.0) * 8
def near(a, hx, hz): return np.hypot(np.maximum(np.abs(X - a["x"]) - hx, 0), np.maximum(np.abs(Z - a["z"]) - hz, 0))
c = W["city"]; dc = near(c, c["hx"], c["hz"]); pads = dc < 14
for a in W["airports"] + W["towns"]:
    t = np.radians(a["deg"]); dx, dz = X - a["x"], Z - a["z"]; al, ac = dx * np.sin(t) - dz * np.cos(t), dx * np.cos(t) + dz * np.sin(t); g = 26 if a in W["airports"] else 6; pads |= (np.abs(al) < a["hl"] * 8 + g * (8 if a in W["airports"] else 1)) & (np.abs(ac) < a["hw"] * 8 + g)
b = W["bridge"]; pads |= (X > b["x0"] - 60) & (X < b["x1"] + 60) & (np.abs(Z - b["z"]) < 24)
lake = np.zeros((M, M), bool)
for l in W["lakes"]: lake |= (X > l["x0"] - 8) & (X < l["x1"] + 8) & (Z > l["z0"] - 8) & (Z < l["z1"] + 8) & (hh < l["level"] + .6)
ok = (half(land, cv2.INTER_AREA) > .99) & ~pads & ~lake & (road > 15) & (hh > 2.2)
# trees
cls = np.zeros((M, M), np.uint8); den = np.zeros((M, M), np.float32); q = hh + 260 * n1 + 90 * n2
wood = f > .06; cls[wood] = 3; cls[wood & (q > 330)] = 2; cls[wood & (q > 620)] = 1; cls[wood & (q > 330) & (n2 > .42)] = 5; cls[wood & (q < 120) & (n2 < .1)] = 4; cls[wood & (Z < -7000) & (q > 200)] = 1
den = np.clip(f * 1.25, 0, 1) * (.80 + .28 * n3) * wood
m = (mead > .35) & ~wood & (slope < .55) & (snow < .2); lone = np.where(n3 > .52, .20, .035); cls[m] = np.where(hh[m] > 700, 1, np.where(n2[m] > .25, 5, 4)); den[m] = lone[m]                     # single trees and groves in the meadows
d = (dry > .45) & (dn < .25) & (slope < .75) & (snow < .1) & ~wood; cls[d] = 6; den[d] = (.055 + .16 * np.clip(n2 + .15, 0, 1) + .05 * np.clip(n3, 0, 1))[d]
warm = cv2.GaussianBlur(np.maximum(dry, dn), (0, 0), 60); p = (sdh < 170) & (hh < 22) & (slope < .5) & (warm > .22); cls[p] = 7; den[p] = np.clip(.10 + .55 * n3 + .25 * n2, 0, .7)[p]
den = np.where(ok, den, 0); D = np.clip(np.round(den * 15), 0, 15).astype(np.uint8); D[(den > .02) & (D == 0)] = 1; cls[D == 0] = 0
# ground plants: 1 forest floor, 2 meadow, 3 desert scrub, 4 scree and boulders, 5 beach
gc = np.zeros((M, M), np.uint8); gd = np.zeros((M, M), np.float32); ok2 = (half(land) > .99) & ~pads & ~lake & (road > 9) & (hh > 1.2)
gc[:] = 2; gd[:] = .10 + .30 * np.clip(n3, 0, 1); s = (bare > .45) | (slope > .8) | (hh > 1500); gc[s] = 4; gd[s] = (.18 + .5 * np.clip(n3 + .1, 0, 1))[s]; s = f > .25; gc[s] = 1; gd[s] = (.45 + .4 * n3)[s]; s = dry > .45; gc[s] = 3; gd[s] = (.42 + .45 * n3)[s] * (1 - dn[s]) * (slope[s] < .9) + .02; s = (sdh < 40) & (hh < 5); gc[s] = 5; gd[s] = .16
gd = np.where(ok2 & (snow < .5), gd, np.where(ok2, .05, 0)); gc[snow >= .5] = 4; G = np.clip(np.round(gd * 15), 0, 15).astype(np.uint8); gc[G == 0] = 0
Image.fromarray(np.dstack([cls * 16 + D, gc * 16 + G, np.zeros_like(D)])).save(f"{DST}/flora.webp", lossless=True, quality=100, method=6)
tot = [(k, int(D[cls == k].sum() / 16 * 256 / 36)) for k in range(1, 8)]; print("trees per class", tot, "total %.2f M" % (sum(t for _, t in tot) / 1e6), os.path.getsize(f"{DST}/flora.webp") // 1024, "KB")
