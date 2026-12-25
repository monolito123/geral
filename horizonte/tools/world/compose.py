"""Step 1: blend real elevation and satellite reflectance into one island. Writes height and layers."""
import numpy as np, cv2, sys
from common import *

def load(r, b):
    a = np.load(f"{GEO}/raw/{r}_{b}.npy").astype(np.float32); m = np.isnan(a)
    if b != "dem" and m.any():                                  # a few missing satellite pixels: take the local mean
        w = blur((~m).astype(np.float32), 2.5); f = blur(np.where(m, 0, a), 2.5); a = np.where(m, f / np.maximum(w, 1e-3), a)
    if r == "A" and b != "dem":                                  # two satellite tiles meet at row 2274: match their gain and fade the correction out
        lo, hi = a[2262:2272], a[2277:2287]; g = np.log(np.median(lo, 0) / np.median(hi, 0)); g = cv2.GaussianBlur(np.clip(g, -.35, .35)[None], (0, 0), 90)[0]
        y = np.arange(a.shape[0], dtype=np.float32); k = np.where(y >= 2274, 0.5 * np.exp(-((y - 2274) / 260) ** 2), -0.5 * np.exp(-((y - 2274) / 260) ** 2))
        a = a * np.exp(g[None] * k[:, None])
    return a

U, V = np.meshgrid(np.arange(N, dtype=np.float32), np.arange(N, dtype=np.float32))
wx = noise(11, 14, 6) * 60; wy = noise(12, 14, 6) * 60       # coast warp

# ---------------------------------------------------------------- region A: North Cascades
AX, AY = 100, -170                                          # world (u,v) = A(u+AX, v+AY)
def sampleA(a):
    M = np.float32([[1, 0, -AX], [0, 1, -AY]])
    return cv2.warpAffine(a, M, (N, N), flags=cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT)
dA = load("A", "dem")
bad = np.isnan(dA)
idx = np.where(~bad, np.arange(dA.shape[1])[None, :], 1 << 30).argmin(1) if bad.any() else None
for y in np.where(bad.any(1))[0]:
    good = np.where(~bad[y])[0]
    if len(good): dA[y, bad[y]] = np.interp(np.where(bad[y])[0], good, dA[y, good])
A = {k: sampleA(load("A", k) / 1e4) for k in ("B02", "B03", "B04", "B08", "B11")}
hA = sampleA(dA)
ndwi = (A["B03"] - A["B08"]) / (A["B03"] + A["B08"] + 1e-3)
ndsi = (A["B03"] - A["B11"]) / (A["B03"] + A["B11"] + 1e-3)
snow = smooth(0.35, 0.6, ndsi) * smooth(0.12, 0.3, A["B04"])
waterA = ((ndwi > 0.05) & (A["B08"] < 0.09) & (snow < 0.3)).astype(np.uint8)
waterA = cv2.morphologyEx(waterA, cv2.MORPH_OPEN, np.ones((3, 3), np.uint8))

# fjord: the two real lakes joined and lowered to sea level
nl, lab, st, _ = cv2.connectedComponentsWithStats(waterA)
lake = np.zeros((N, N), np.uint8)
for i in range(1, nl):
    x, y, w, h, area = st[i]
    if area > 3000 and x > 1100 and x < 2200 and y > 1600 and y < 3400: lake |= (lab == i).astype(np.uint8)
path = [(1235, 3420), (1246, 3300), (1258, 3235), (1285, 3140), (1310, 3000), (1345, 2850), (1385, 2700), (1440, 2590),
        (1510, 2500), (1575, 2380), (1590, 2200), (1610, 2010), (1680, 1910), (1830, 1870), (1980, 1820), (2075, 1775)]
pd = line_dist(path)
wob = noise(5, 60, 4) * 7
fj = np.maximum((cv2.distanceTransform(lake, cv2.DIST_L2, 5) - cv2.distanceTransform(1 - lake, cv2.DIST_L2, 5)), 30 + wob - pd)
fj = np.maximum(fj, (55 + wob - line_dist([(1235, 3420), (1246, 3300)])))
print("lake px", int(lake.sum()))
hz = 0.72 * (hA - 55.0)
lakeZ = blur(np.where(fj > 0, hz, 0).astype(np.float32), 40) / np.maximum(blur((fj > 0).astype(np.float32), 40), 1e-3)
hz -= np.where(fj > -260, lakeZ, 0) * smooth(-230, 0, fj)
hz = np.where(hz < 14, 3 + 11 * np.exp(np.clip((hz - 14) / 11.0, -40, 0)), hz)       # valley floors settle just above the sea
hz *= 1.0

# gentler, snow-free hills between the city and the desert
soft = smooth(2550, 2950, V + 0.25 * (U - 1700)) * smooth(1350, 1650, U)
hz = np.where(hz > 0, hz * (1 - 0.42 * soft), hz)
warm = np.clip(smooth(2450, 2850, V) + smooth(900, 700, hz) * 0.0, 0, 1)
snow0 = snow.copy(); snow = snow * (1 - warm)

# ---------------------------------------------------------------- region B: Monument Valley mesas
Bs = 1.3333; B0 = (480, 1430); Bu, Bv = 2345, 2045                    # B = B0 + (world-(Bu,Bv))*Bs
mx = B0[0] + (U - Bu) * Bs; my = B0[1] + (V - Bv) * Bs
def sampleB(a): return cv2.remap(a, mx, my, cv2.INTER_AREA if False else cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT)
dB = load("B", "dem"); dB = cv2.GaussianBlur(dB, (0, 0), 0.45)
low = cv2.erode(cv2.resize(dB, None, fx=0.1, fy=0.1, interpolation=cv2.INTER_AREA), np.ones((25, 25)))
low = cv2.resize(cv2.GaussianBlur(low, (0, 0), 12), (dB.shape[1], dB.shape[0]), interpolation=cv2.INTER_CUBIC)
hB = sampleB(dB - low)
hB = 42 + hB * 0.82
Bc = {k: sampleB(cv2.GaussianBlur(load("B", k) / 1e4, (0, 0), 0.5)) for k in ("B02", "B03", "B04", "B08")}

# ---------------------------------------------------------------- region C: Great Sand Dunes
c0 = (1050, 235, 1905, 1525)
def rot(a): return np.rot90(a[c0[1]:c0[3], c0[0]:c0[2]], 1).copy()      # 1290 wide x 855 high
dC = rot(load("C", "dem"))
hh, ww = dC.shape
border = np.concatenate([dC[0], dC[-1], dC[:, 0], dC[:, -1]])
yy, xx = np.mgrid[0:hh, 0:ww].astype(np.float32)
bx = np.concatenate([xx[0], xx[-1], xx[:, 0], xx[:, -1]]); by = np.concatenate([yy[0], yy[-1], yy[:, 0], yy[:, -1]])
co, *_ = np.linalg.lstsq(np.stack([bx, by, np.ones_like(bx)], 1), border, rcond=None)
dC = dC - (co[0] * xx + co[1] * yy + co[2])
Cu, Cv = 2395, 2850
hC = np.full((N, N), np.nan, np.float32); hC[Cv:Cv + hh, Cu:Cu + ww] = dC
inC = np.zeros((N, N), np.uint8); inC[Cv:Cv + hh, Cu:Cu + ww] = 1
edgeC = cv2.distanceTransform(inC, cv2.DIST_L2, 5)
wC = smooth(5, 95, edgeC + noise(21, 40, 4) * 28 * (edgeC > 0))
hC = np.where(np.isnan(hC), 0, hC)
print("dune relief", np.percentile(dC, [1, 50, 99]))
Cc = {}
for k in ("B02", "B03", "B04", "B08"):
    t = rot(load("C", k) / 1e4); f = np.full((N, N), np.nan, np.float32); f[Cv:Cv + hh, Cu:Cu + ww] = t; Cc[k] = np.where(np.isnan(f), np.nanmedian(t), f)
hSand = 22 + (hC + 18) * wC * 1.0

# ---------------------------------------------------------------- masks
n1 = noise(61, 7, 7); n2 = noise(62, 7, 7); n3 = noise(63, 26, 6)
desert = poly_sdf([(2290, 2330), (2440, 2150), (2760, 2060), (3200, 2010), (3700, 2030), (4095, 1980), (4095, 4095), (2450, 4095), (2380, 3500), (2330, 3050), (2350, 2700)], warp=(n1 * 150, n2 * 150))
dw = smooth(-90, 70, desert + n3 * 85)
dunesd = poly_sdf([(2470, 2960), (2700, 2900), (3050, 2935), (3380, 2905), (3640, 2990), (3660, 3300), (3690, 3710), (2440, 3710), (2420, 3300)], warp=(n2 * 90, n1 * 90))
dune = smooth(-45, 45, dunesd + n3 * 60) 
dune = np.minimum(dune, smooth(12, 90, edgeC + n3 * 45))
hD = hB * (1 - dune) + (16 + (hC + 22)) * dune
hn = np.where(hD < 12, 6 + 6 * np.exp(np.clip((hD - 12) / 6.0, -40, 0)), hD); hD = hn
CITY = [(1475, 3345), (1640, 3225), (2010, 3215), (2235, 3250), (2275, 3500), (2235, 3630), (1800, 3655), (1590, 3600), (1470, 3470)]
plain = poly_sdf(CITY, warp=(n1 * 30, n2 * 30))
pw = smooth(-190, 5, plain + n3 * 30 * (plain < -20))
h = hz * (1 - dw) + hD * dw
h = h * (1 - pw) + (9.0 + 14 * smooth(40, -160, plain)) * pw

# coast: the relief is lowered towards the edge of the map, so ridges become capes and valleys become inlets
box = poly_sdf([(330, 560), (620, 330), (1180, 420), (1700, 270), (2300, 380), (2820, 250), (3350, 400), (3720, 560), (3760, 1050), (3640, 1500), (3800, 2050), (3700, 2500), (3820, 2950), (3740, 3330), (3480, 3640), (3050, 3560),
                (2650, 3700), (2330, 3660), (2235, 3650), (1800, 3672), (1590, 3617), (1465, 3480), (1395, 3370), (1310, 3300), (1180, 3300), (1080, 3400), (900, 3500), (640, 3640), (330, 3560), (150, 3230), (420, 2900), (290, 2550), (180, 2250), (330, 1950), (200, 1500), (300, 1050)],
               warp=(n1 * 170, n2 * 170))
keep = smooth(40, 130, np.maximum(plain, 0) + 130 * (plain > 0))
box = np.where(plain > 0, np.maximum(box, plain), box)
sub = np.clip((230 - box) / 230.0, 0, None)
D = 190 * sub ** 2.2 + 1500 * np.clip(sub - 1.15, 0, None) ** 1.3
D = D * (1 - 0.72 * dw) * np.where(box > 0, 1 - pw, 1)
h = h - D
edge = np.minimum.reduce([U, N - 1 - U, V - 60, N - 1 - V]) + n3 * 40
h = np.minimum(h, -60 + 2400 * smooth(70, 330, edge))
land = np.where(h > 0, 1, 0).astype(np.uint8)
# drop specks, keep the main island
nl, lab, st, _ = cv2.connectedComponentsWithStats(land); big = 1 + st[1:, 4].argmax()
for i in range(1, nl):
    if i != big and st[i, 4] < 500: h[lab == i] = -4
land = (h > 0).astype(np.uint8)
sd = cv2.distanceTransform(land, cv2.DIST_L2, 5) - cv2.distanceTransform(1 - land, cv2.DIST_L2, 5)
# beaches where the coast is gentle, cliffs where it is steep
slope = blur(np.hypot(*np.gradient(np.maximum(h, 0), CELL)), 6)
gentle = 1 - smooth(0.16, 0.42, slope)
bz = np.where(sd > 0, 0.5 + sd * 0.55, h)
h = np.where((sd > 0) & (sd < 14), h * (1 - gentle * smooth(14, 4, sd)) + np.minimum(h, bz) * gentle * smooth(14, 4, sd), h)
off = -sd
shelf = -(0.5 + off * 0.55)
deep = np.minimum(h, -(3 + off * 0.75))
h = np.where(sd <= 0, np.maximum(shelf * gentle + (1 - gentle) * np.minimum(shelf * 2.2, deep), deep) * smooth(60, 6, off) + deep * (1 - smooth(60, 6, off)), h)
h = np.maximum(h, -200 + noise(41, 60, 5) * 14)

fz = -4 - 62 * smooth(0, 20, fj)
h = np.where((fj > 0) & (V < 3460), np.minimum(h, fz), h)
bank = smooth(-8, 0, fj)
h = np.where((fj <= 0) & (fj > -8) & (h > 0), h * (1 - bank) + np.minimum(h, 1.2) * bank, h)

# islands: real hills and their own real colours
isl = []
def island(cu, cv, r, su, sv, scale, zs):
    y0, y1, x0, x1 = max(cv - 3 * r, 0), min(cv + 3 * r, N), max(cu - 3 * r, 0), min(cu + 3 * r, N)
    yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
    ang = np.arctan2(yy - cv, xx - cu); d = np.hypot(xx - cu, yy - cv)
    nn = n3[y0:y1, x0:x1] * 0.6 + n1[y0:y1, x0:x1] * 0.3
    s = r * (1 + 0.3 * np.sin(ang * 2 + cu) + 0.18 * np.sin(ang * 3 + cv) + nn) - d
    mxx, myy = su + (xx - cu) * scale, sv + (yy - cv) * scale
    src = cv2.remap(dA, mxx, myy, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT)
    src = (src - np.percentile(src, 10)) * zs * smooth(0, r * 0.9, s)
    top = 0.5 + np.clip(s, 0, 12) * 0.5 + np.maximum(src, 0)
    H = h[y0:y1, x0:x1]
    flo = np.maximum(H, -(0.5 - s * 0.7) - 60 * smooth(0, 90, -s))
    h[y0:y1, x0:x1] = np.where(s > 0, np.maximum(top, H), np.where(H < 0, flo, H))
    isl.append((y0, y1, x0, x1, s, mxx, myy))
for i in [(560, 3850, 85, 700, 2700, 1.0, .5), (880, 3900, 52, 2300, 2900, 1.0, .5), (1430, 3890, 46, 900, 2500, 1, .45), (3790, 3790, 62, 1200, 2600, 1, .5),
          (3985, 1330, 52, 1700, 2200, 1, .45), (95, 1650, 50, 700, 2300, 1, .5), (1500, 115, 48, 1500, 2500, 1, .5), (2560, 3930, 40, 800, 3000, 1, .45), (3960, 2680, 40, 1000, 2900, 1, .5)]: island(*i)

# small alpine lakes, flat in the survey already
lakes = []
nl, lab, st, ce = cv2.connectedComponentsWithStats(waterA)
for i in range(1, nl):
    x, y, w, hh_, area = st[i]
    if area < 45 or area > 4000 or w > 160 or hh_ > 160: continue
    m = lab == i; z = float(np.median(h[m]))
    if z < 25 or h[m].std() > 6 or dw[m].mean() > 0.2 or fj[m].max() > -20: continue
    dist = cv2.distanceTransform(m[y - 2:y + hh_ + 2, x - 2:x + w + 2].astype(np.uint8), cv2.DIST_L2, 5) if y > 2 and x > 2 else None
    if dist is None: continue
    sub_ = h[y - 2:y + hh_ + 2, x - 2:x + w + 2]; mm = m[y - 2:y + hh_ + 2, x - 2:x + w + 2]
    sub_[mm] = z - 1.0 - np.minimum(dist[mm] * 1.5, 14)
    lakes.append(dict(u=float(ce[i][0]), v=float(ce[i][1]), x0=int(x), y0=int(y), w=int(w), h=int(hh_), level=round(z, 2), area=int(area)))
lakes.sort(key=lambda l: -l["area"]); print("lakes", len(lakes), [(l["area"], round(l["level"])) for l in lakes[:12]])
import json; json.dump(lakes, open(f"{OUT}/lakes.json", "w"))
land = cv2.distanceTransform((h > 0).astype(np.uint8), cv2.DIST_L2, 5) - cv2.distanceTransform((h <= 0).astype(np.uint8), cv2.DIST_L2, 5)
np.save(f"{OUT}/h1.npy", h.astype(np.float32))

# ---------------------------------------------------------------- reflectance, evened out for the sun at capture time
def topo(rgb, d, cell, az, el, c):
    gy, gx = np.gradient(cv2.GaussianBlur(d, (0, 0), 0.8), cell); nz = 1 / np.sqrt(gx * gx + gy * gy + 1); nx, ny = -gx * nz, -gy * nz
    a, e = np.radians(az), np.radians(el)
    ci = np.clip(nx * np.sin(a) * np.cos(e) - ny * np.cos(a) * np.cos(e) + nz * np.sin(e), 0, 1)
    k = (np.sin(e) + c) / (ci + c)
    return rgb * np.clip(k, 0.6, 1.9)[..., None]
alp = np.stack([0.075 + 0 * U, 0.082 + 0 * U, 0.048 + 0 * U], -1) * (1 + 0.5 * noise(77, 200, 5))[..., None]
rA = topo(np.stack([A["B04"], A["B03"], A["B02"]], -1), hA, 8 / 0.55, 153, 60.5, 0.35)
kw = np.clip((snow0 - snow) * 1.6, 0, 1)[..., None]; rA = rA * (1 - kw) + np.minimum(rA, alp) * kw
rB = np.stack([Bc["B04"], Bc["B03"], Bc["B02"]], -1)
rC = np.stack([Cc["B04"], Cc["B03"], Cc["B02"]], -1)
gB = rB.reshape(-1, 3).mean(0); target = np.array([0.36, 0.205, 0.105], np.float32)
rC = rC / np.nanmedian(rC[Cv + 100:Cv + 700, Cu + 200:Cu + 1000].reshape(-1, 3), 0) * target
rB = rB * np.array([1.05, 1.0, 0.95], np.float32)
sandc = rB * (1 - dune[..., None]) + rC * dune[..., None]
mac = rA * (1 - dw[..., None]) + sandc * dw[..., None]
nirA = A["B08"].copy(); rn = load("A", "B08") / 1e4; r4 = load("A", "B04") / 1e4; raw = np.stack([r4, load("A", "B03") / 1e4, load("A", "B02") / 1e4], -1)
for (y0, y1, x0, x1, sd_, mxx, myy) in isl:
    k = smooth(-6, 2, sd_)[..., None]
    mac[y0:y1, x0:x1] = mac[y0:y1, x0:x1] * (1 - k) + cv2.remap(raw, mxx, myy, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT) * k
    A["B08"][y0:y1, x0:x1] = np.where(k[..., 0] > 0.5, cv2.remap(rn, mxx, myy, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT), A["B08"][y0:y1, x0:x1])
    A["B04"][y0:y1, x0:x1] = np.where(k[..., 0] > 0.5, cv2.remap(r4, mxx, myy, cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT), A["B04"][y0:y1, x0:x1])
    dw[y0:y1, x0:x1] *= 1 - k[..., 0]; dune[y0:y1, x0:x1] *= 1 - k[..., 0]; snow[y0:y1, x0:x1] *= 1 - k[..., 0]
ndvi = np.clip((A["B08"] - A["B04"]) / (A["B08"] + A["B04"] + 1e-3), -1, 1)
np.savez(f"{OUT}/layers1.npz", land=land.astype(np.float16), fj=np.clip(fj, -500, 500).astype(np.float16), dw=dw.astype(np.float16), dune=dune.astype(np.float16), snow=snow.astype(np.float16),
         ndvi=ndvi.astype(np.float16), nir=A["B08"].astype(np.float16), edgeC=edgeC.astype(np.float16), waterA=waterA, plain=plain.astype(np.float16), pw=pw.astype(np.float16))
np.save(f"{OUT}/mac1.npy", mac.astype(np.float16))
print("height", h.min(), h.max(), "land km2 %.0f" % ((h > 0).sum() * 64 / 1e6))
