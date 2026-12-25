"""Step 3: final layers for the game (height, colour, ground control, sun horizons) as compact WebP files."""
import numpy as np, cv2, json, os, sys, shutil
from numba import njit, prange
from PIL import Image
from common import *
DST = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../data/world"); os.makedirs(DST, exist_ok=True)
h = np.load(f"{OUT}/h2.npy"); L = {k: v.astype(np.float32) for k, v in np.load(f"{OUT}/layers1.npz").items()}; mac = np.load(f"{OUT}/mac1.npy").astype(np.float32); rd = np.load(f"{OUT}/roaddist.npy").astype(np.float32)
J = json.load(open(f"{OUT}/roads.json")); lakes = json.load(open(f"{OUT}/lakes.json"))
mac = np.nan_to_num(np.clip(mac, 0.004, 0.95), nan=0.05)
gy, gx = np.gradient(h, CELL); slope = np.hypot(gx, gy); nz = 1 / np.sqrt(1 + slope ** 2)
land = h > 0
sd = cv2.distanceTransform(land.astype(np.uint8), cv2.DIST_L2, 5) - cv2.distanceTransform((~land).astype(np.uint8), cv2.DIST_L2, 5)
lum = mac @ np.array([.3, .6, .1], np.float32)
dw, dune, snow, ndvi, nir = L["dw"], L["dune"], L["snow"], L["ndvi"], L["nir"]
g3 = noise(81, 300, 4); g4 = noise(82, 900, 2)
sh = smooth(1.8, 0.9, blur(slope, 1)) * 0 + 1
# --- vegetation from the infrared bands: dark green = conifers, bright green = meadow and broadleaf
veg = smooth(0.35, 0.62, ndvi) * (1 - dw) * (1 - snow) * land
bright = smooth(0.30, 0.42, nir)
forest = veg * (1 - 0.75 * bright) * smooth(1.35, 0.85, slope) * smooth(1.2, 3.0, sd)
pads = np.zeros((N, N), np.float32)
def rect(a, grow, val=1.0):
    t = np.radians(a["deg"]); u, v, hl, hw = a["u"], a["v"], a["hl"] + grow, a["hw"] + grow; r = int(hl + hw + 4); y0, x0 = max(int(v) - r, 0), max(int(u) - r, 0)
    yy, xx = np.mgrid[y0:int(v) + r, x0:int(u) + r].astype(np.float32); dx, dy = xx - u, yy - v; al = dx * np.sin(t) - dy * np.cos(t); ac = dx * np.cos(t) + dy * np.sin(t)
    m = (np.abs(al) < hl) & (np.abs(ac) < hw); p = pads[y0:int(v) + r, x0:int(u) + r]; p[m] = np.maximum(p[m], val)
for a in J["airports"]: rect(a, 3)
for a in J["towns"]: rect(a, 0)
c = J["city"]; cu, cv_, hu, hv = c["x"] / 8 + 2048, c["z"] / 8 + 2048, c["hx"] / 8, c["hz"] / 8
pads[int(cv_ - hv) - 3:int(cv_ + hv) + 3, int(cu - hu) - 3:int(cu + hu) + 3] = 1
ps = blur(pads, 1.5)
forest *= (1 - smooth(0.1, 0.5, blur(pads, 4))) * smooth(1.6, 3.6, rd)
forest *= 1 - 0.35 * smooth(60, 0, L["plain"]) * (L["plain"] > -60)
bare = (1 - smooth(0.12, 0.42, ndvi)) * (1 - snow) * (1 - dw)
bare = np.maximum(bare, smooth(0.85, 1.35, slope) * (1 - snow * 0.6) * (1 - dw)); bare *= land
snowf = snow * smooth(1.9, 1.15, slope) * land * (h > 60)
beach = smooth(9, 3, sd) * smooth(5.5, 2.2, h) * smooth(0.45, 0.2, blur(slope, 2)) * (h > -8)
sandf = np.clip(np.maximum(dune, 0), 0, 1)
des = np.clip(dw * 0.5 + sandf * 0.5, 0, 1)
# --- colour
snowcol = np.array([0.80, 0.84, 0.90], np.float32)
col = mac.copy()
fr = (forest * (1 - snowf))[..., None]
col *= 1 + 0.30 * veg[..., None]                                    # canopy is a little brighter than raw reflectance
b = beach[..., None]; bc = np.array([0.42, 0.35, 0.245], np.float32) * (1 + 0.12 * g3[..., None]); col = col * (1 - b) + bc * b
dep = np.clip(-h, 0, 200)[..., None]
seab = np.array([0.40, 0.35, 0.25], np.float32) * np.exp(-dep / 14) + np.array([0.075, 0.085, 0.075], np.float32) * (1 - np.exp(-dep / 14)); seab = seab * (1 + 0.25 * g3[..., None])
rocky = smooth(0.5, 0.9, slope)[..., None]; seab = seab * (1 - rocky) + np.array([0.11, 0.105, 0.095], np.float32) * rocky
m = smooth(0.6, -0.6, h)[..., None]; col = col * (1 - m) + seab * m
rk = smooth(1.0, 1.6, slope)[..., None] * (1 - dw[..., None]) * land[..., None]; col = col * (1 - 0.55 * rk) + (np.array([0.17, 0.165, 0.16], np.float32) * (0.8 + 0.5 * np.clip(lum[..., None] * 4, 0, 1))) * 0.55 * rk
grassy = np.array([0.085, 0.105, 0.045], np.float32) * (1 + 0.35 * g3[..., None])
gp = (smooth(0.2, 0.8, blur(pads, 7) + 0.45 * g4 + 0.25 * g3) * (1 - dw))[..., None]; col = col * (1 - 0.85 * gp) + grassy * 0.85 * gp      # settled land: grass, with ragged edges
rdk = smooth(1.25, 0.55, rd)[..., None]; col = col * (1 - 0.72 * rdk) + np.array([0.115, 0.11, 0.105], np.float32) * 0.72 * rdk
for a in J["airports"]:
    save = pads.copy(); pads[:] = 0; rect({**a, "hl": a["hl"] - 4, "hw": 3.2 if a["name"] == "city" else 1.9}, 0); r_ = blur(pads, .7)[..., None]; pads[:] = save
    col = col * (1 - r_) + np.array([0.085, 0.085, 0.09], np.float32) * r_
for k in lakes:
    pass
# sky visibility darkens valleys and gullies a little
occ = np.zeros_like(h)
for s_ in (3, 8, 20): occ += np.clip((blur(h, s_) - h) / (s_ * CELL * 0.9), 0, 1)
occ = 1 - 0.42 * np.clip(occ, 0, 1.2); col *= np.where(land, occ, 1)[..., None]
srgb = np.where(col <= .0031308, col * 12.92, 1.055 * np.clip(col, 0, 1) ** (1 / 2.4) - .055)
rgb8 = (np.clip(srgb, 0, 1) * 255 + 0.5).astype(np.uint8)
# brightness at 8 m, tint at 16 m: what the eye needs and half the memory
f8 = rgb8.astype(np.float32); Y = (f8[..., 0] + 2 * f8[..., 1] + f8[..., 2]) / 4; Co = (f8[..., 0] - f8[..., 2]) / 2 + 128; Cg = (2 * f8[..., 1] - f8[..., 0] - f8[..., 2]) / 4 + 128
Image.fromarray(np.clip(Y + .5, 0, 255).astype(np.uint8)).save(f"{DST}/macro_y.webp", quality=88, method=6)
half = lambda a: np.clip(cv2.resize(a.astype(np.float32), (2048, 2048), interpolation=cv2.INTER_AREA) + .5, 0, 255).astype(np.uint8)
Image.fromarray(np.dstack([half(Co), half(Cg), half(np.where(land, occ, 1) * 255)])).save(f"{DST}/macro_c.webp", quality=92, method=6)
ctl = np.stack([snowf, np.clip(bare + rocky[..., 0] * (h < 0), 0, 1), np.where(beach > des, beach * 1.0, des), np.clip(forest, 0, 1)], -1)
ctl = (np.clip(ctl, 0, 1) * 255 + .5).astype(np.uint8)
c2 = cv2.resize(ctl, (2048, 2048), interpolation=cv2.INTER_AREA)
Image.fromarray(c2[..., :3]).save(f"{DST}/control.webp", quality=92, method=6)
# trees, meadow plants and the strength of the 2 m relief (none on roads, runways and town ground)
rough = (0.16 + 0.5 * smooth(0.12, 0.7, slope) + 0.22 * forest) * (1 - 0.8 * sandf) * (1 - 0.6 * dw * smooth(0.3, 0.1, slope)) * (1 - 0.6 * snowf)
rough = rough * smooth(2.0, 4.5, rd) * (1 - smooth(0.02, 0.4, blur(pads, 3))) * smooth(0.5, 3.0, h) + (h < 0) * 0.35
mead = np.clip(veg * bright, 0, 1); mead = np.maximum(mead, gp[..., 0] * 0.6) * smooth(1.4, 2.6, rd)
Image.fromarray(np.dstack([half(c * 255) for c in (np.clip(forest, 0, 1), mead, np.clip(rough, 0, 1))])).save(f"{DST}/veg.webp", quality=92, method=6)
# --- height, precision adapted to roughness (flat ground 4 cm, crags 35 cm)
LO, RNG = -256.0, 2816.0
q = np.clip((h - LO) / RNG * 65535 + .5, 0, 65535).astype(np.int64)
lap = np.abs(cv2.Laplacian(h, cv2.CV_32F)); B = 16; r = cv2.resize(lap, (N // B, N // B), interpolation=cv2.INTER_AREA); r = cv2.dilate(r, np.ones((2, 2)))
st = np.where(r < 0.35, 1, np.where(r < 1.0, 2, np.where(r < 2.4, 4, 8))); st = cv2.resize(st.astype(np.uint8), (N, N), interpolation=cv2.INTER_NEAREST).astype(np.int64)
st = np.where(h < -12, 16, st); q = np.clip((q + st // 2) // st * st, 0, 65535)
im = np.dstack([(q & 255).astype(np.uint8), (q >> 8).astype(np.uint8), np.zeros((N, N), np.uint8)])      # little-endian, so the game can read it as 16-bit integers
Image.fromarray(im).save(f"{DST}/height.webp", lossless=True, quality=60, method=4)
# --- sea state: how open the water is (blurred water mask) and the distance to the shore
w_ = (h <= 0).astype(np.float32); wl = cv2.resize(w_, (1024, 1024), interpolation=cv2.INTER_AREA); wl = np.pad(wl, 200, constant_values=1.0); op = cv2.GaussianBlur(wl, (0, 0), 34) * .6 + cv2.GaussianBlur(wl, (0, 0), 14) * .4
op = smooth(0.42, 0.93, op[200:-200, 200:-200]); sh_ = np.clip(cv2.resize(-sd, (1024, 1024), interpolation=cv2.INTER_AREA) * 8 / 250, 0, 1)
Image.fromarray((np.dstack([op, sh_, np.zeros_like(op)]) * 255 + .5).astype(np.uint8)).save(f"{DST}/sea.webp", quality=95, method=6)
# --- horizon angles towards four sun azimuths
@njit(parallel=True, cache=True, fastmath=True)
def horizon(h, dx, dy, cell, steps):
    n = h.shape[0]; o = np.zeros((n, n), np.float32)
    for y in prange(n):
        for x in range(n):
            m = 0.0; t = 1.0; b = h[y, x]
            for s in range(steps):
                fx = x + dx * t; fy = y + dy * t
                if fx < 0 or fy < 0 or fx >= n - 1 or fy >= n - 1: break
                ix = int(fx); iy = int(fy); ax = fx - ix; ay = fy - iy
                v = (h[iy, ix] * (1 - ax) + h[iy, ix + 1] * ax) * (1 - ay) + (h[iy + 1, ix] * (1 - ax) + h[iy + 1, ix + 1] * ax) * ay
                a = (v - b) / (t * cell)
                if a > m: m = a
                t *= 1.07; t += 0.35
            o[y, x] = m
    return o
hc = np.maximum(cv2.resize(h, (2048, 2048), interpolation=cv2.INTER_AREA), 0)
H = []
for az in (90, 150, 210, 270):
    a = np.radians(az); t = horizon(hc, np.sin(a), -np.cos(a), 16.0, 58); H.append(blur(np.arctan(t) / (np.pi / 4), 0.7))
H = (np.clip(np.stack(H, -1), 0, 1) ** 0.5 * 255 + .5).astype(np.uint8)
Image.fromarray(H[..., :3]).save(f"{DST}/horizon_a.webp", quality=85, method=6); Image.fromarray(H[..., 3]).save(f"{DST}/horizon_b.webp", quality=85, method=6)
json.dump(dict(size=N, cell=CELL, lo=LO, range=RNG, lakes=[dict(x=(l["u"] - 2048) * 8, z=(l["v"] - 2048) * 8, x0=(l["x0"] - 2048 - 2) * 8, z0=(l["y0"] - 2048 - 2) * 8, x1=(l["x0"] + l["w"] - 2048 + 2) * 8, z1=(l["y0"] + l["h"] - 2048 + 2) * 8, level=l["level"]) for l in lakes],
               city=J["city"], airports=J["airports"], towns=J["towns"], bridge=J["bridge"], roads=J["roads"]), open(f"{DST}/world.json", "w"), separators=(",", ":"))
np.save(f"{OUT}/col.npy", col.astype(np.float16))
for f in sorted(os.listdir(DST)): print(f, round(os.path.getsize(f"{DST}/{f}") / 1e6, 2), "MB")
print("forest %.1f%% snow %.1f%% bare %.1f%% desert %.1f%% of land" % tuple(100 * x[land].mean() for x in (forest, snowf, bare, dw)))
