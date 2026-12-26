"""city.py: lays out the city: avenues, streets, blocks, about seven thousand buildings, the old quarter, and the harbour.
Writes data/city/{cells,buildings,old}.bin and lowers the terrain below the streets (data/world/height.webp, bounds.bin)."""
import sys, os, json, numpy as np, cv2; H = os.path.dirname(os.path.abspath(__file__)); D = os.path.abspath(H + "/../../data"); W = json.load(open(D + "/world/world.json")); rng = np.random.default_rng(11)
S = os.environ.get("SCRATCH", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../build")); BASE = f"{S}/height_base.npy"; OLD = json.load(open(f"{S}/bis/out/old.json")); LEVEL = 9.25; WALK = .15
i = cv2.imread(D + "/world/height.webp", -1)
if not os.path.exists(BASE): np.save(BASE, i)                         # the untouched terrain, so that this script can run again
i = np.load(BASE); hq = i[..., 1].astype(np.int64) * 256 + i[..., 2]; h = hq / 65535 * 2816 - 256
at = lambda x, z: h[np.clip(np.round(np.asarray(z) / 8 + 2048).astype(int), 0, 4095), np.clip(np.round(np.asarray(x) / 8 + 2048).astype(int), 0, 4095)]
AX = [-3690, -3180, -2460, -1984, -1130, -278]; AZ = [9790, 10096, 10368, 11136, 11700, 12482]
#        house 0, midtown 1, downtown 2, old 3, park 4, industry 5
KIND = [[0, 0, 1, 1, 5], [0, 1, 1, 1, 5], [0, 1, 4, 2, 1], [1, 1, 2, 2, 0], [0, 3, 1, 1, 0]]
PITCH = {0: (118, 78), 1: (106, 82), 2: (112, 92), 3: (72, 65), 4: (480, 400), 5: (190, 140)}
HW = dict(ave=9.2, st=5.2, old=3.1); SW = lambda w: 5.0 if w > 8 else (3.4 if w > 4 else 2.3)
def lines(a, b, p, jit):
    n = max(int(round((b - a) / p)), 1); q = np.linspace(a, b, n + 1); q[1:-1] += rng.uniform(-jit, jit, n - 1) * p; return q
cells = []; B = []; O = []; grid = {}
for r in range(5):
    for c in range(5):
        k = KIND[r][c]; px, pz = PITCH[k]; X = lines(AX[c], AX[c + 1], px, .10 if k != 3 else .08); Z = lines(AZ[r], AZ[r + 1], pz, .08 if k != 3 else .07); s = HW["old"] if k == 3 else HW["st"]
        for a in range(len(X) - 1):
            for b in range(len(Z) - 1):
                x0, x1, z0, z1 = X[a], X[a + 1], Z[b], Z[b + 1]; w = [HW["ave"] if a == 0 else s, HW["ave"] if a == len(X) - 2 else s, HW["ave"] if b == 0 else s, HW["ave"] if b == len(Z) - 2 else s]
                gx, gz = np.meshgrid(np.linspace(x0 - w[0] - 6, x1 + w[1] + 6, 7), np.linspace(z0 - w[2] - 6, z1 + w[3] + 6, 7)); ok = at(gx, gz).min() > 8.6
                if ok: cells.append([x0, x1, z0, z1, *w, k, 0, 0, 0])
cells = np.array(cells, np.float32)
# which sides look outwards (no neighbour across the street)?
for q in cells:
    m = 0; cx, cz = (q[0] + q[1]) / 2, (q[2] + q[3]) / 2
    for b, (x, z) in enumerate([(q[0] - 3, cz), (q[1] + 3, cz), (cx, q[2] - 3), (cx, q[3] + 3)]):
        if not ((cells[:, 0] < x) & (cells[:, 1] > x) & (cells[:, 2] < z) & (cells[:, 3] > z)).any(): m |= 1 << b
    q[9] = m
center = np.array([-1600., 11060.]); CD = lambda x, z: np.hypot((x - center[0]) / 1.15, z - center[1])
def add(x, z, w, d, hh, style, rot, tint, base=0., crown=0, free=3): B.append([x, z, w, d, hh, base, style, rot, tint, rng.integers(0, 256), crown + 16 * free])
def split(L, lo, hi):
    n = max(int(round(L / rng.uniform(lo, hi))), 1); f = rng.uniform(.8, 1.2, n); e = np.r_[0, np.cumsum(f / f.sum())] * L; return e
def fill_old(L, corner):
    """a row of real facades that adds up to the length of the street front"""
    wd = {n: v["hi"][0] - v["lo"][0] - .1 for n, v in OLD.items()}; mid = ["S1B1", "S1B2", "S1B3", "S1B4", "S2B1", "S3B1", "S4B1", "S1B3", "S4B1", "S1B4"]; end = ["S5B1", "S2B2", "S2B3", "S2B2"]; best = None
    for _ in range(260):
        q = []; t = 0
        if corner: q = [end[rng.integers(4)]]; t = wd[q[0]]; e = "S2B2" if rng.random() < .5 else "S5B1"; t += wd[e]
        while t < L * .95 and len(q) < 9: m = mid[rng.integers(len(mid))]; t += wd[m]; q.append(m)
        if corner: q.append(e)
        s = L / t; sc = abs(s - 1) * 10 + .8 * max(len(q) - len(set(q)), 0) + .5 * sum(a == b for a, b in zip(q, q[1:]))
        if best is None or sc < best[0]: best = (sc, q, s)
    _, q, s = best; s = float(np.clip(s, .9, 1.1)); x = 0; out = []
    for n in q: lo = OLD[n]["lo"][0]; out.append((n, x - lo * s, s)); x += wd[n] * s
    return out, x
for q in cells:
    x0, x1, z0, z1, wl, wr, wt, wb, k = q[:9]; k = int(k); a0, a1, b0, b1 = x0 + wl + SW(wl), x1 - wr - SW(wr), z0 + wt + SW(wt), z1 - wb - SW(wb); LX, LZ = a1 - a0, b1 - b0; cx, cz = (a0 + a1) / 2, (b0 + b1) / 2; dc = CD(cx, cz)
    if k == 3:
        mid = .5 if abs(cx + 2800) < 40 and abs(cz - 12100) < 40 else 0
        if mid: q[10] = 1; continue                                     # the square of the old quarter
        for side in range(4):                                           # 0 south front, 1 east, 2 north, 3 west; local +z looks at the street
            L = LX if side in (0, 2) else LZ - 2 * 17.5; 
            if L < 9.5: continue
            row, tot = fill_old(L, side in (0, 2)); off = (L - tot) / 2
            for n, x, s in row:
                u = x + off - L / 2; tn = rng.integers(0, 6)
                px, pz = {0: (cx + u, b1), 1: (a1, cz - u), 2: (cx - u, b0), 3: (a0, cz + u)}[side]; O.append([list(OLD).index(n), px, pz, side, s, tn])
    elif k == 1 or k == 2:
        if k == 2 and dc < 620 and rng.random() < .07: q[10] = 2; continue                                        # plazas
        if k == 2:
            ex = split(LX, 40, 62); two = LZ > 60 and rng.random() < .75; ez = split(LZ, 34, 44) if two else np.array([0, LZ])
            for a in range(len(ex) - 1):
                for b in range(len(ez) - 1):
                    w, d = ex[a + 1] - ex[a] - .3, ez[b + 1] - ez[b] - .3; x, z = a0 + (ex[a] + ex[a + 1]) / 2, b0 + (ez[b] + ez[b + 1]) / 2; t = np.clip(1.15 - dc / 640, 0, 1); hh = 26 + 190 * t ** 1.6 * rng.uniform(.35, 1.15) + rng.uniform(0, 26); st = rng.choice([4, 4, 4, 3, 1, 7]); tn = rng.integers(0, 6)
                    if hh > 58:
                        ph = rng.choice([8.4, 12.6, 16.8]); add(x, z, w, d, ph, 1 if st == 1 else rng.choice([3, 4]), 0, tn, 0, 1); s = rng.uniform(3.0, 6.5); w2, d2 = w - 2 * s, d - 2 * s; r = d2 / w2; 
                        if w2 > 46: w2 = 46.
                        if d2 > 42: d2 = 42.
                        if st == 1 or rng.random() < .3:                 # stepped crown
                            h1 = hh * rng.uniform(.62, .78); add(x, z, w2, d2, h1, st, 0, tn, ph - .3, 1); add(x, z, w2 * .76, d2 * .76, max(hh - h1 - ph, 7.), st, 0, tn, h1 + ph - .6, 2)
                        else: add(x, z, w2, d2, hh - ph, st, 0, tn, ph - .3, 2)
                    else: add(x, z, w, d, hh, rng.choice([1, 3, 4, 0]), 0, tn, 0, 1)
        else:
            dp = min(LZ / 2 - 3, rng.uniform(15, 19)); hb = np.clip(1.25 - dc / 1900, .35, 1)
            for side in (0, 2):
                e = split(LX, 15, 25)
                for a in range(len(e) - 1):
                    w = e[a + 1] - e[a] - .08; cn = a == 0 or a == len(e) - 2; fl = int(rng.integers(3, 7) + 3 * hb * rng.random() + cn); st = rng.choice([0, 0, 0, 1, 2, 2, 3, 3 if dc < 1500 else 0]); fh = [3.15, 3.5, 3.1, 3.3][st]; d = dp * rng.uniform(.86, 1.); hh = 4.2 + fl * fh + .9; x = a0 + (e[a] + e[a + 1]) / 2; add(x, b1 - d / 2 if side == 0 else b0 + d / 2, w, d, hh, st, side, rng.integers(0, 8), 0, 0, (((a == 0) + 2 * (a == len(e) - 2)) if side == 0 else (2 * (a == 0) + (a == len(e) - 2))))
            L = LZ - 2 * dp - 4
            if L > 13 and rng.random() < .55:                            # short fronts on the side streets
                for side in (1, 3): d = min(dp, LX / 2 - 6) * rng.uniform(.75, .95); fl = int(rng.integers(3, 6)); st = rng.choice([0, 1, 2, 3]); fh = [3.15, 3.5, 3.1, 3.3][st]; add(a1 - d / 2 if side == 1 else a0 + d / 2, cz, L - .2, d, 4.2 + fl * fh + .9, st, side, rng.integers(0, 8), 0, 0, 0)
    elif k == 0:
        for side in (0, 2):
            e = split(LX, 16, 21)
            for a in range(len(e) - 1):
                w = min(e[a + 1] - e[a] - rng.uniform(4.5, 6.5), 13.5); d = rng.uniform(8.0, 10.5); st = 6; x = a0 + (e[a] + e[a + 1]) / 2 + rng.uniform(-.5, .5); sb = rng.uniform(4.2, 6.5); fl = 2 if rng.random() < .72 else 1
                if w > 6: add(x, b1 - sb - d / 2 if side == 0 else b0 + sb + d / 2, w, d, .35 + fl * 2.75, st, side, rng.integers(0, 8), 0, 3)
    elif k == 5:
        ex = split(LX, 62, 84)
        for a in range(len(ex) - 1):
            if rng.random() < .14: continue
            w = ex[a + 1] - ex[a] - 14; d = LZ - rng.uniform(26, 40); add(a0 + (ex[a] + ex[a + 1]) / 2, cz - rng.uniform(-4, 4), w, d, rng.uniform(8.5, 14), 5, 0, rng.integers(0, 6), 0, 4)
cells.tofile(D + "/city/cells.bin"); B = np.array(B, np.float32); B.tofile(D + "/city/buildings.bin"); O = np.array(O, np.float32); O.tofile(D + "/city/old.bin")
# ---- terrain: 1.1 m lower below the streets, and the harbour cut into the south shore
g = np.arange(4096) * 8. - 2048 * 8.; m = np.zeros((4096, 4096), np.uint8)
for q in cells: a = [int(np.ceil(v / 8 + 2048)) for v in (q[0] - q[4], q[1] + q[5], q[2] - q[6], q[3] + q[7])]; m[a[2]:a[3], a[0]:a[1]] = 1
park = np.zeros_like(m)
for q in cells[cells[:, 8] == 4]: a = [int(np.ceil(v / 8 + 2048)) for v in (q[0] + q[4], q[1] - q[5], q[2] + q[6], q[3] - q[7])]; park[a[2]:a[3], a[0]:a[1]] = 1
m[park > 0] = 0
inner = cv2.erode(m, np.ones((5, 5), np.uint8)) > 0; n = h.copy(); n[inner] = LEVEL - 1.35
P = dict(x0=-3000., x1=-2400., z0=12548., z1=12606., level=2.6, deep=-11.); X, Z = np.meshgrid(g, g); s = lambda a, b, v: (lambda t: t * t * (3 - 2 * t))(np.clip((v - a) / (b - a), 0, 1)); side = s(P["x0"] - 70, P["x0"] - 14, X) * (1 - s(P["x1"] + 14, P["x1"] + 70, X))
f = np.where(Z < P["z0"] + 2, 9.0 + (P["level"] - .55 - 9.0) * s(12500, P["z0"], Z), np.where(Z < P["z1"] - 6, P["level"] - .55, P["deep"])); zone = (Z > 12500) & (Z < 12800); k = side * (1 - s(12720, 12800, Z)) * zone; n = np.where(zone & (k > 0) & ~inner, n + (np.minimum(f, np.where(Z > P["z1"] - 6, np.minimum(n, f), f)) - n) * k, n)
# a breakwater of rubble
bw = np.exp(-((Z - (12868 + (X + 2700) * .10)) / 11.) ** 2) * s(-3080, -3040, X) * (1 - s(-2600, -2560, X)); n = np.maximum(n, np.where(bw > .02, -14 + 18.5 * np.clip(bw * 1.25, 0, 1), -999))
q = np.clip(np.round((n + 256) / 2816 * 65535), 0, 65535).astype(np.int64); o = i.copy(); o[..., 2] = q & 255; o[..., 1] = q >> 8; cv2.imwrite(D + "/world/height.webp", o, [cv2.IMWRITE_WEBP_QUALITY, 101]); chk = cv2.imread(D + "/world/height.webp", -1); assert (chk == o).all()
b = np.fromfile(D + "/world/bounds.bin", np.uint16).reshape(512, 512, 2)
for y, x in {(y // 8, x // 8) for y, x in zip(*np.nonzero(q != hq))}: t = q[max(y * 8 - 1, 0):y * 8 + 10, max(x * 8 - 1, 0):x * 8 + 10]; b[y, x] = [min(b[y, x, 0], t.min()), max(b[y, x, 1], t.max())]
b.tofile(D + "/world/bounds.bin"); W["harbour"] = P; W["city"]["street"] = LEVEL; W["city"]["center"] = center.tolist(); json.dump(W, open(D + "/world/world.json", "w"), separators=(",", ":"))
print(len(cells), "cells;", len(B), "buildings, styles", np.bincount(B[:, 6].astype(int)).tolist(), "tallest", (B[:, 4] + B[:, 5]).max().round(), ";", len(O), "old-town houses", np.bincount(O[:, 0].astype(int)).tolist(), "; terrain cells changed", int((q != hq).sum()))
# plan
sc = .42; T = lambda x, z: (int((x + 3800) * sc), int((z - 9680) * sc)); c = np.full((int(3220 * sc), int(3700 * sc), 3), 60, np.uint8); hh = cv2.resize(n[3258:3661, 1573:2036], (c.shape[1], c.shape[0])); c[hh < 0] = (120, 80, 30); COL = {0: (90, 130, 90), 1: (120, 120, 120), 2: (150, 130, 120), 3: (110, 130, 160), 4: (60, 140, 60), 5: (100, 110, 120)}
for q in cells: cv2.rectangle(c, T(q[0] - q[4], q[2] - q[6]), T(q[1] + q[5], q[3] + q[7]), (40, 40, 40), -1)
for q in cells: cv2.rectangle(c, T(q[0] + q[4], q[2] + q[6]), T(q[1] - q[5], q[3] - q[7]), COL[int(q[8])], -1)
SC = [(60, 70, 160), (170, 200, 215), (150, 190, 220), (170, 170, 170), (220, 180, 120), (140, 140, 150), (120, 160, 200), (90, 90, 100)]
for x, z, w, d, hh, bs, st, *_ in B: v = min(.55 + (hh + bs) / 160, 1.15); cv2.rectangle(c, T(x - w / 2, z - d / 2), T(x + w / 2, z + d / 2), tuple(int(min(t * v, 255)) for t in SC[int(st)]), -1)
for t, x, z, r, s, _ in O: L = OLD[list(OLD)[int(t)]]; lo, hi = L["lo"], L["hi"]; p = np.array([[lo[0], lo[2]], [hi[0], lo[2]], [hi[0], 0], [lo[0], 0]]) * [s, 1]; a = r * np.pi / 2; p = p @ np.array([[np.cos(a), -np.sin(a)], [np.sin(a), np.cos(a)]]); cv2.fillPoly(c, [np.array([T(x + u, z + v) for u, v in p], np.int32)], (90, 120, 200)); cv2.polylines(c, [np.array([T(x + u, z + v) for u, v in p], np.int32)], True, (30, 40, 70), 1)
cv2.imwrite(f"{S}/shots/plan.png", c)
