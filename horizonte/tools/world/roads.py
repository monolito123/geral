"""Step 2: settlements, runways, bridge and grade-aware roads; the terrain is cut and filled to match."""
import numpy as np, cv2, json, heapq
from numba import njit
from scipy.spatial import cKDTree
from scipy.ndimage import gaussian_filter1d
from common import *

h = np.load(f"{OUT}/h1.npy").copy(); L = np.load(f"{OUT}/layers1.npz"); fj = L["fj"].astype(np.float32)
UV = lambda x, z: (x / CELL + 2048, z / CELL + 2048)

# ---- flat pads: (u, v, half length, half width, heading deg from north, level, blend cells)
def pad(h, u, v, hl, hw, deg, level, blend):
    a = np.radians(deg); y0, y1, x0, x1 = [int(x) for x in (max(v - hl - blend * 2, 0), min(v + hl + blend * 2, N), max(u - hl - blend * 2, 0), min(u + hl + blend * 2, N))]
    yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32); dx, dy = xx - u, yy - v
    al = dx * np.sin(a) - dy * np.cos(a); ac = dx * np.cos(a) + dy * np.sin(a)
    d = np.hypot(np.maximum(np.abs(al) - hl, 0), np.maximum(np.abs(ac) - hw, 0)); w = smooth(blend, 0.5, d)
    H = h[y0:y1, x0:x1]; k = np.where(H < 0.3, w * (d < 1), w)
    h[y0:y1, x0:x1] = H * (1 - k) + level * k
    return h
def med(u, v, r=12): return float(np.median(h[v - r:v + r, u - r:u + r]))

SITES = {}
plainz = 9.0
city = dict(u=1800, v=3440, hu=215, hv=170)
m = np.zeros((N, N), np.float32); m[city["v"] - city["hv"]:city["v"] + city["hv"], city["u"] - city["hu"]:city["u"] + city["hu"]] = 1
dcity = cv2.distanceTransform((m < .5).astype(np.uint8), cv2.DIST_L2, 5); w = smooth(26, 1, dcity) * (h > 0.5)
h = h * (1 - w) + plainz * w

apts = [dict(name="city", u=2150, v=3440, hl=165, hw=26, deg=0, level=plainz, blend=24),
        dict(name="desert", u=2880, v=2560, hl=95, hw=11, deg=62, level=None, blend=40),
        dict(name="glacier", u=2222, v=1610, hl=72, hw=8, deg=22, level=None, blend=34),
        dict(name="forest", u=760, v=3215, hl=70, hw=9, deg=84, level=None, blend=34)]
towns = [dict(name="desert_town", u=2800, v=2470, hl=34, hw=30, deg=0, level=None, blend=36),
         dict(name="glacier_village", u=2128, v=1748, hl=24, hw=20, deg=20, level=None, blend=26),
         dict(name="forest_town", u=640, v=3290, hl=34, hw=40, deg=0, level=None, blend=36),
         dict(name="north_village", u=420, v=640, hl=22, hw=22, deg=0, level=None, blend=30)]
for p in apts + towns:
    if p["level"] is None: p["level"] = max(round(med(p["u"], p["v"], 14), 1), 4.0)
    h = pad(h, p["u"], p["v"], p["hl"], p["hw"], p["deg"], p["level"], p["blend"])
    print(p["name"], "level", p["level"])

# ---- bridge over the fjord: best narrow crossing with high banks
best = None
for v in range(2960, 3230, 4):
    row = h[v]; us = np.where(fj[v, 1150:1480] > -2)[0] + 1150
    if len(us) < 10: continue
    a, b = us.min(), us.max()
    if b - a > 95: continue
    za, zb = row[a - 12], row[b + 12]
    sc = (b - a) + abs(min(za, 60) - 46) * 1.2 + abs(min(zb, 60) - 46) * 1.2
    if best is None or sc < best[0]: best = (sc, v, a, b, za, zb)
_, bv, ba, bb, za, zb = best; print("bridge v", bv, "span m", (bb - ba) * 8, "banks", za, zb)
DECK = 46.0
WB, EB = (ba - 13, bv), (bb + 13, bv)
for q in (WB, EB): h = pad(h, q[0], q[1], 5, 4, 90, DECK, 16)

# ---- routing on a 32 m grid
F = 4; n = N // F
hs = cv2.resize(blur(h, 1.6), (n, n), interpolation=cv2.INTER_AREA).astype(np.float32)
wat = cv2.resize((h < 1.5).astype(np.float32), (n, n), interpolation=cv2.INTER_AREA) > 0.12
gy, gx = np.gradient(hs, F * CELL); sl = np.hypot(gx, gy)
mt = wat.astype(np.uint8); shore = cv2.distanceTransform(1 - mt, cv2.DIST_L2, 5)
used = np.zeros((n, n), np.uint8)
OFF = np.array([(-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1), (-1, 2), (1, 2), (-1, -2), (1, -2), (-2, 1), (2, 1), (-2, -1), (2, -1)], np.int64)

@njit(cache=True)
def push(H, K, m, k, v):
    H[m] = k; K[m] = v; i = m
    while i > 0:
        p = (i - 1) >> 1
        if H[p] <= H[i]: break
        H[p], H[i] = H[i], H[p]; K[p], K[i] = K[i], K[p]; i = p
    return m + 1
@njit(cache=True)
def pop(H, K, m):
    k, v = H[0], K[0]; m -= 1; H[0] = H[m]; K[0] = K[m]; i = 0
    while True:
        l = 2 * i + 1
        if l >= m: break
        if l + 1 < m and H[l + 1] < H[l]: l += 1
        if H[i] <= H[l]: break
        H[l], H[i] = H[i], H[l]; K[l], K[i] = K[i], K[l]; i = l
    return k, v, m
@njit(cache=True)
def route(hs, sl, wat, shore, used, sy, sx, ty, tx, OFF, cell):
    n = hs.shape[0]; D = np.full(n * n, 1e18); P = np.full(n * n, -1, np.int64)
    H = np.empty(n * n * 8); K = np.empty(n * n * 8, np.int64); m = 0
    D[sy * n + sx] = 0; m = push(H, K, m, 0.0, sy * n + sx); T = ty * n + tx
    while m > 0:
        d, i, m = pop(H, K, m)
        if i == T: break
        if d > D[i]: continue
        y, x = i // n, i % n
        for o in range(16):
            a, b = y + OFF[o, 0], x + OFF[o, 1]
            if a < 1 or b < 1 or a >= n - 1 or b >= n - 1 or wat[a, b]: continue
            L = np.sqrt(float(OFF[o, 0] ** 2 + OFF[o, 1] ** 2)) * cell
            g = abs(hs[a, b] - hs[y, x]) / L
            c = L * (1 + (g / 0.055) ** 2 * 1.6 + (g > 0.11) * 14 + sl[a, b] * 5.0 + (2.0 if shore[a, b] < 1.6 else 0.0))
            if used[a, b]: c = L * 0.45
            j = a * n + b
            if d + c < D[j] and m < H.size - 2:
                D[j] = d + c; P[j] = i; m = push(H, K, m, d + c, j)
    out = []; i = T
    while i >= 0: out.append(i); i = P[i]
    return np.array(out[::-1])

cu, cv_, hu, hv = city["u"], city["v"], city["hu"], city["hv"]
NODES = dict(cityN=(cu, cv_ - hv), cityNW=(cu - hu, cv_ - 130), cityE=(cu + hu, cv_ - 96), airport=(2118, 3344), brE=EB, brW=WB, dtown=(2800, 2470), gvil=(2128, 1748), ftown=(640, 3290), fair=(700, 3222),
             dair=(2845, 2562), gair=(2210, 1640), nvil=(420, 640), dcoast=(3480, 3480), deast=(3600, 2700), dnorth=(3080, 2170), nfj=(1530, 1900), scoast=(2330, 3560), pass_=(2700, 1290))
LINKS = [("cityE", "airport"), ("cityE", "dtown"), ("cityNW", "brE"), ("brW", "ftown"), ("cityN", "gvil"), ("gvil", "gair"), ("dtown", "dair"), ("ftown", "fair"), ("dtown", "dnorth"),
         ("dtown", "deast"), ("deast", "dcoast"), ("dcoast", "scoast"), ("scoast", "cityE"), ("ftown", "nvil"), ("gair", "pass_"), ("dnorth", "gvil"), ("nfj", "brW"), ("nfj", "gvil")]
roads = []
for a, b in LINKS:
    (u0, v0), (u1, v1) = NODES[a], NODES[b]
    p = route(hs, sl, wat, shore, used, int(v0) // F, int(u0) // F, int(v1) // F, int(u1) // F, OFF, F * CELL)
    if len(p) < 2 or p[0] != (int(v0) // F) * n + int(u0) // F: print("NO ROUTE", a, b); continue
    y, x = p // n, p % n; pts = np.stack([(x + .5) * F, (y + .5) * F], 1).astype(np.float64); pts[0] = (u0, v0); pts[-1] = (u1, v1)
    fresh = used[y, x] == 0; used[y, x] = 1
    # split where the route joins an existing road
    seg = []; runs = []
    for i in range(len(p)):
        if fresh[i]: seg.append(i)
        else:
            if len(seg) > 2: runs.append((max(seg[0] - 1, 0), min(seg[-1] + 1, len(p) - 1)))
            seg = []
    if len(seg) > 2: runs.append((max(seg[0] - 1, 0), min(seg[-1] + 1, len(p) - 1)))
    for i0, i1 in runs: roads.append([a + "-" + b, pts[i0:i1 + 1]])

def resample(p, step):
    s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(p, axis=0).T))]); k = max(int(s[-1] / step), 2); t = np.linspace(0, s[-1], k + 1)
    return np.stack([np.interp(t, s, p[:, 0]), np.interp(t, s, p[:, 1])], 1)
def sm(p, sig):
    q = gaussian_filter1d(p, sig, axis=0, mode="nearest"); m = len(p); w = np.clip(np.minimum(np.arange(m), np.arange(m)[::-1]) / (sig * 2.5), 0, 1)[:, None]
    return p * (1 - w) + q * w
out = []; tree_pts = []; hr = blur(h, 0.8)
def samp(p): return cv2.remap(hr, p[:, 0].astype(np.float32).reshape(-1, 1), p[:, 1].astype(np.float32).reshape(-1, 1), cv2.INTER_LINEAR).ravel().astype(np.float64)
for name, p in roads:
    p = resample(p, 1.0); p = sm(p, 9.0); p = resample(p, 1.5); z = samp(p); z = np.maximum(z, 2.6)
    ends = z[[0, -1]].copy()
    zz = sm(z[:, None], 9.0)[:, 0]
    for _ in range(400):                       # limit the grade to 11 %
        dz = np.diff(zz); lim = 0.11 * 12.0; e = np.clip(dz, -lim, lim) - dz
        if np.abs(e).max() < 0.02: break
        zz[1:] += e * .5; zz[:-1] -= e * .5
    out.append([name, p, zz])
# weld ends to roads built earlier
allp = []
for k, (name, p, z) in enumerate(out):
    if allp:
        P = np.concatenate([q[1] for q in out[:k]]); Z = np.concatenate([q[2] for q in out[:k]]); t = cKDTree(P)
        for e in (0, -1):
            d, i = t.query(p[e])
            if d < 9:
                m = min(26, len(p) // 2); w = np.linspace(1, 0, m); idx = np.arange(m) if e == 0 else len(p) - 1 - np.arange(m)
                z[idx] += (Z[i] - z[e]) * w; p[idx] += (P[i] - p[e])[None] * w[:, None]
    allp.append(k)
for q in out:                                # relax the grade again with both ends pinned to the junctions
    z = q[2]; a, b = z[0], z[-1]; L_ = np.maximum(np.hypot(*np.diff(q[1], axis=0).T) * CELL, 1.0)
    for it in range(4000):
        dz = np.diff(z); lim = 0.115 * L_; e = np.clip(dz, -lim, lim) - dz
        if np.abs(e).max() < 0.03: break
        z[1:] += e * .5; z[:-1] -= e * .5; z[0], z[-1] = a, b
    k = sm(z[:, None], 3.0)[:, 0]; q[2] = np.maximum(k, 2.4)
P = np.concatenate([resample(np.column_stack([q[1]]), 0.5) for q in out]); Z = []
for name, p, z in out:
    q = resample(p, 0.5); s = np.linspace(0, len(p) - 1, len(q)); Z.append(np.interp(s, np.arange(len(p)), z))
Z = np.concatenate(Z); tree = cKDTree(P)
yy, xx = np.mgrid[0:N, 0:N]; near = np.ones((N, N), np.uint8); near[np.clip(P[:, 1].round().astype(int), 0, N - 1), np.clip(P[:, 0].round().astype(int), 0, N - 1)] = 0
nd = cv2.distanceTransform(near, cv2.DIST_L2, 5); sel = np.where(nd < 12)
q = np.stack([sel[1], sel[0]], 1).astype(np.float64); d, i = tree.query(q, k=6)
wgt = 1 / (d + .35) ** 2; zr = (Z[i] * wgt).sum(1) / wgt.sum(1); d0 = d[:, 0]
w = smooth(8.5, 1.7, d0); H = h[sel]; H2 = np.where(H < 0.8, H * (1 - w * (d0 < 1.8)) + zr * w * (d0 < 1.8), H * (1 - w) + (zr - 0.12) * w); h[sel] = H2
rd = np.full((N, N), 99, np.float32); rd[sel] = d0

np.save(f"{OUT}/h2.npy", h.astype(np.float32)); np.save(f"{OUT}/roaddist.npy", rd.astype(np.float16))
W = lambda p, z: [[round((a - 2048) * CELL, 1), round(float(c), 2), round((b - 2048) * CELL, 1)] for (a, b), c in zip(p, z)]
js = dict(city=dict(x=(cu - 2048) * CELL, z=(cv_ - 2048) * CELL, hx=hu * CELL, hz=hv * CELL, level=plainz), airports=[{**a, "x": (a["u"] - 2048) * CELL, "z": (a["v"] - 2048) * CELL} for a in apts],
          towns=[{**a, "x": (a["u"] - 2048) * CELL, "z": (a["v"] - 2048) * CELL} for a in towns], bridge=dict(x0=(WB[0] - 2048) * CELL, x1=(EB[0] - 2048) * CELL, z=(bv - 2048) * CELL, deck=DECK, wa=(ba - 2048) * CELL, wb=(bb - 2048) * CELL),
          roads=[dict(name=nm, pts=W(p, z)) for nm, p, z in out])
json.dump(js, open(f"{OUT}/roads.json", "w"))
tot = sum(np.hypot(*np.diff(p, axis=0).T).sum() * CELL for _, p, _ in out)
print("roads", len(out), "km %.1f" % (tot / 1000), "max grade", max((np.abs(np.diff(z)) / np.maximum(np.hypot(*np.diff(p, axis=0).T) * CELL, 1)).max() for _, p, z in out))
vis = np.load(f"{OUT}/mac1.npy").astype(np.float32); vis[rd < 1.3] = (0.5, 0.42, 0.05); np.save(f"{OUT}/mac_dbg.npy", vis.astype(np.float16))
