"""green.py: street, garden and square trees (data/city/trees.bin: x, z, kind, scale, angle) and the park's woods, lawns and pond.
Run after city.py; the changes to the world maps are absolute values inside the park, so running it again is harmless."""
import os, json, numpy as np, cv2; H = os.path.dirname(os.path.abspath(__file__)); D = os.path.abspath(H + "/../../data"); rng = np.random.default_rng(5); W = json.load(open(D + "/world/world.json"))
C = np.fromfile(D + "/city/cells.bin", np.float32).reshape(-1, 12); B = np.fromfile(D + "/city/buildings.bin", np.float32).reshape(-1, 11); SW = lambda w: 5.0 if w > 8 else (3.4 if w > 4 else 2.3)
OAK, ASH, ASPEN, PALM = 4, 5, 6, 7; T = []; sw = B[:, 7].astype(int) % 2 == 1; BW, BD = np.where(sw, B[:, 3], B[:, 2]) / 2, np.where(sw, B[:, 2], B[:, 3]) / 2
def free(x, z, r): return not ((np.abs(B[:, 0] - x) < BW + r) & (np.abs(B[:, 1] - z) < BD + r)).any()
def put(x, z, k, s): T.append([x, z, k, s * rng.uniform(.88, 1.12), rng.uniform(0, 2 * np.pi)])
def species(line, horiz, wide): return ([ASH, OAK, ASH] if wide else [ASPEN, ASH, OAK, ASPEN])[int(abs(line) * 7 + horiz) % (3 if wide else 4)]
for q in C:
    x0, x1, z0, z1, wl, wr, wt, wb, kind = q[:9]; kind = int(kind); a0, a1, b0, b1 = x0 + wl, x1 - wr, z0 + wt, z1 - wb
    for side, (line, hw) in enumerate([(x0, wl), (x1, wr), (z0, wt), (z1, wb)]):
        L = (b1 - b0) if side < 2 else (a1 - a0); n = max(round(L / 30), 1); st = L / n; w = SW(hw)
        if kind == 3 and q[10] != 1: continue
        p = {0: .82, 1: .80, 2: .74, 3: .9, 4: .95, 5: .35}[kind] * (1 if hw > 8 or kind in (0, 3, 4) else .72)
        for i in range(n):
            for f in (.27, .73):
                t = (i + f) * st
                if t < 9 or t > L - 9 or rng.random() > p: continue
                o = 1.25 if w > 4 else .95; x, z = {0: (a0 + o, b0 + t), 1: (a1 - o, b0 + t), 2: (a0 + t, b0 + o), 3: (a0 + t, b1 - o)}[side]; k = species(line, side > 1, w > 4); s = {ASH: .54, OAK: .58, ASPEN: .72}[k] if w > 4 else {ASH: .36, OAK: .42, ASPEN: .56}[k]
                if kind in (0, 4): s *= 1.25
                put(x, z, k, s)
    if kind == 0:                                                        # gardens
        for _ in range(int((a1 - a0) * (b1 - b0) / 330)):
            x, z = rng.uniform(a0 + 4.5, a1 - 4.5), rng.uniform(b0 + 4.5, b1 - 4.5)
            back = min(z - b0, b1 - z) > 17
            if free(x, z, 2.6 if back else 2.0) and (back or rng.random() < .35): put(x, z, [ASH, OAK, ASPEN, OAK][rng.integers(4)], rng.uniform(.42, .85) if back else rng.uniform(.32, .5))
    if q[10] == 2:                                                       # plazas: a regular grove
        for x in np.arange(a0 + 13, a1 - 10, 11.):
            for z in np.arange(b0 + 13, b1 - 10, 11.):
                if np.hypot(x - (a0 + a1) / 2, z - (b0 + b1) / 2) > 15: put(x, z, ASH, .52)
    if q[10] == 1:
        for x in np.arange(a0 + 9, a1 - 7, 9.5):
            for z in (b0 + 8.5, b1 - 8.5): put(x, z, ASH, .5)
i = cv2.imread(D + "/world/height.webp", -1); hh = (i[..., 1].astype(np.int64) * 256 + i[..., 2]) / 65535 * 2816 - 256
for x in np.arange(-3680, -290, 13.5):                                   # palms on the sea front
    z = 12482 + 9.2 + 3.2; u, v = int(round(x / 8 + 2048)), int(round(z / 8 + 2048))
    if hh[v:v + 2, u].min() > 7.5 and rng.random() < .9: put(x, z, PALM, .72)
T = np.array(T, np.float32); T.tofile(D + "/city/trees.bin")
# ---- the park: natural ground with groves, lawns and a pond
P = C[C[:, 8] == 4]; x0, x1, z0, z1 = (P[:, 0] + P[:, 4]).min() + 5, (P[:, 1] - P[:, 5]).max() - 5, (P[:, 2] + P[:, 6]).min() + 5, (P[:, 3] - P[:, 7]).max() - 5; mz = [q[3] for q in P if q[3] < z1]
def noise(n, m, f, seed): r = np.random.default_rng(seed); return cv2.resize(r.random((max(n // f, 2), max(m // f, 2))).astype(np.float32), (m, n), interpolation=cv2.INTER_CUBIC)
g = np.arange(4096) * 8. - 16384; X, Z = np.meshgrid(g, g); pc = (-2215., 10610.); pond = np.hypot((X - pc[0]) / 46, (Z - pc[1]) / 74) + .10 * np.sin(np.arctan2(Z - pc[1], X - pc[0]) * 3 + 1)
box = (X > x0) & (X < x1) & (Z > z0) & (Z < z1)
for m in mz: box &= np.abs(Z - m) > 14
lv = 8.55; dip = np.clip((1.25 - pond) / .45, 0, 1); dip = dip * dip * (3 - 2 * dip); n = np.where(box, 9.1 + 1.2 * (noise(4096, 4096, 14, 3) - .5) * (1 - dip) - dip * 3.4, hh); core = cv2.erode(box.astype(np.uint8), np.ones((3, 3), np.uint8)) > 0; n = np.where(box & ~core, 9.05, n)
q = np.clip(np.round((n + 256) / 2816 * 65535), 0, 65535).astype(np.int64); q = np.where(box, q, i[..., 1].astype(np.int64) * 256 + i[..., 2]); i[..., 2] = q & 255; i[..., 1] = q >> 8; cv2.imwrite(D + "/world/height.webp", i, [cv2.IMWRITE_WEBP_QUALITY, 101])
b = np.fromfile(D + "/world/bounds.bin", np.uint16).reshape(512, 512, 2)
for y, x in {(y // 8, x // 8) for y, x in zip(*np.nonzero(box))}: t = q[max(y * 8 - 1, 0):y * 8 + 10, max(x * 8 - 1, 0):x * 8 + 10]; b[y, x] = [t.min(), t.max()]
b.tofile(D + "/world/bounds.bin")
W["lakes"] = [l for l in W["lakes"] if not (abs(l["x"] - pc[0]) < 300 and abs(l["z"] - pc[1]) < 300)] + [dict(x=pc[0], z=pc[1], x0=pc[0] - 80, z0=pc[1] - 110, x1=pc[0] + 80, z1=pc[1] + 110, level=lv)]; W["park"] = [float(v) for v in (x0, x1, z0, z1)]; json.dump(W, open(D + "/world/world.json", "w"), separators=(",", ":"))
from PIL import Image; BS = os.environ.get("SCRATCH", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../build")) + "/base"; os.makedirs(BS, exist_ok=True)
def edit(name, fn, **kw):
    """lossy maps are always edited from the untouched copy, so they are encoded a second time only once"""
    b = f"{BS}/{name}.webp" if "quality" in kw and "lossless" not in kw else f"{D}/world/{name}.webp"
    if not os.path.exists(b): open(b, "wb").write(open(f"{D}/world/{name}.webp", "rb").read())
    a = np.array(Image.open(b).convert("RGB")); fn(a); Image.fromarray(a if name != "macro_y" else a[..., 1]).save(f"{D}/world/{name}.webp", method=6, **kw)
g2 = np.arange(2048) * 16. - 16384; X2, Z2 = np.meshgrid(g2, g2); ins = (X2 > x0 + 6) & (X2 < x1 - 6) & (Z2 > z0 + 6) & (Z2 < z1 - 6); pd2 = np.hypot((X2 - pc[0]) / 46, (Z2 - pc[1]) / 74)
for m in mz: ins &= np.abs(Z2 - m) > 22
wood = noise(2048, 2048, 5, 8); den = np.where(wood > .56, 8, np.where(wood > .42, 2, 0)); den[pd2 < 1.35] = 0
def fl(a):
    r = a[..., 0]; g_ = a[..., 1]; r[ins] = np.where(den[ins] > 0, 4 * 16 + den[ins], 0); g_[ins] = np.where(pd2[ins] < 1.05, 0, 2 * 16 + 1)
    for q in W["airports"] + W["towns"]:                               # nothing wild on runways and in gardens
        t = np.radians(q["deg"]); dx, dz = X2 - q["x"], Z2 - q["z"]; m = (np.abs(dx * np.sin(t) - dz * np.cos(t)) < q["hl"] * 8 + 10) & (np.abs(dx * np.cos(t) + dz * np.sin(t)) < q["hw"] * 8 + 10); r[m] = 0; g_[m] = 0
    k = W["harbour"]; m = (X2 > k["x0"] - 90) & (X2 < k["x1"] + 90) & (Z2 > 12496) & (Z2 < 12950); r[m & ((hh[::2, ::2] < 1.2) | ((X2 > k["x0"] - 20) & (X2 < k["x1"] + 20)))] = 0
edit("flora", fl, lossless=True, quality=100)
def ve(a):
    a[..., 0][ins] = np.where(den[ins] > 4, 120, 20); a[..., 1][ins] = np.where(pd2[ins] < 1.05, 40, 200); a[..., 2][ins] = 8     # forest, meadow, relief
    for q in W["airports"] + W["towns"]:                               # level ground below runways and houses
        t = np.radians(q["deg"]); dx, dz = X2 - q["x"], Z2 - q["z"]; m = (np.abs(dx * np.sin(t) - dz * np.cos(t)) < q["hl"] * 8 + 16) & (np.abs(dx * np.cos(t) + dz * np.sin(t)) < q["hw"] * 8 + 16); a[..., 2][m] = 0
edit("veg", ve, quality=92); nz = noise(4096, 4096, 5, 21); nw = cv2.resize(den.astype(np.float32), (4096, 4096)) / 8
def my(a): a[box] = np.clip(86 + 18 * (nz[box] - .5) - 20 * nw[box], 0, 255).astype(np.uint8)[:, None]
edit("macro_y", my, quality=88); bc = box[::2, ::2]; u, v = int(214 / 16 + 1024), int(10400 / 16 + 1024)
def mc(a): a[bc] = a[v - 6:v + 7, u - 6:u + 7].reshape(-1, 3).mean(0).round().astype(np.uint8)
edit("macro_c", mc, quality=92); e = np.minimum(np.minimum(X - x0, x1 - X), np.minimum(Z - z0, z1 - Z)); 
for m in mz: e = np.minimum(e, np.abs(Z - m) - 10.2)
v2 = np.clip(np.minimum(e * 1.6, 10.5) / 32 * 255, 0, 255).astype(np.uint8)
def pv(a): a[box] = v2[box][:, None]
edit("paved", pv, lossless=True, quality=100)
print(len(T), "trees", np.bincount(T[:, 2].astype(int)).tolist(), "park", [round(v) for v in W["park"]], "lakes", len(W["lakes"]))
