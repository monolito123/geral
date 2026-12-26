"""houses.py: what makes houses a neighbourhood: garages and front gables (house kinds 6 to 10), drives, garden paths and patios (data/city/yards.webp: distance to their edge, 2 m per texel),
hedges, fences, shrubs, pools, sheds, garden trees, cars at home; the same for the towns; paths, benches and lanterns of the park. Writes data/city/gardens.bin, rows of 8 floats:
kind, x, y, z, yaw, scale x, scale z, value. Run after city.py, sites.py and green.py; untouched copies of what it changes stay in $SCRATCH/base."""
import os, json, numpy as np, cv2; H = os.path.dirname(os.path.abspath(__file__)); D = os.path.abspath(H + "/../../data"); BS = os.environ.get("SCRATCH", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../build")) + "/base"; W = json.load(open(D + "/world/world.json")); rng = np.random.default_rng(12)
HEDGE, FENCE, PICKET, SHRUB, POOL, SHED, DRIVE, CAR, TERRACE, BENCH, BIN, MAIL, LANTERN, TREE, WALL = 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 20, 30
def fresh(name, n, col):
    """the file as city.py or sites.py wrote it: plain houses (kind 3) only"""
    a = np.fromfile(f"{D}/city/{name}.bin", np.float32).reshape(-1, n); b = f"{BS}/{name}0.bin"
    if not np.isin(a[:, col].astype(int) % 16, [6, 7, 8, 9, 10]).any(): a.tofile(b)
    return np.fromfile(b, np.float32).reshape(-1, n)
C = np.fromfile(D + "/city/cells.bin", np.float32).reshape(-1, 12); B = fresh("buildings", 11, 10); T = fresh("towns", 12, 10); G = []; Y = 9.25 + .15; SW = lambda w: 5.0 if w > 8 else (3.4 if w > 4 else 2.3)
def put(k, x, z, yaw=0., sx=1., sz=1., v=0., y=Y): G.append([k, x, y, z, yaw, sx, sz, v])
UNIT = {HEDGE: 4.0, FENCE: 4.8, PICKET: 4.8}; TALL = {HEDGE: 1.45, FENCE: 1.75, PICKET: .95}
def line(k, a, b, y=Y, ok=None, wall=True):
    """a row of hedge or fence from a to b, whole pieces slightly stretched"""
    a, b = np.array(a, float), np.array(b, float); L = np.hypot(*(b - a)); n = max(int(round(L / UNIT[k])), 1); u = (b - a) / max(L, 1e-6); yaw = np.arctan2(-u[1], u[0])
    if L < 1.2: return
    for i in range(n):
        c = a + u * L * (i + .5) / n
        if ok is None or ok(c, L / n / 2, u): put(k, c[0], c[1], yaw, L / n / UNIT[k], 1., rng.random(), y); wall and ok is not None and put(WALL, c[0], c[1], yaw, L / n / 2, .3 if k == HEDGE else .06, TALL[k], y)
    if wall and ok is None: c = (a + b) / 2; put(WALL, c[0], c[1], yaw, L / 2, .3 if k == HEDGE else .06, TALL[k], y)
rects = []                                                                  # drives, paths, patios: x0 x1 z0 z1
gone = []                                                                   # no trees here: x, z, half x, half z
def suburb(q):
    x0, x1, z0, z1, wl, wr, wt, wb = q[:8]; a0, a1, b0, b1 = x0 + wl + SW(wl), x1 - wr - SW(wr), z0 + wt + SW(wt), z1 - wb - SW(wb); mid = (z0 + wt + z1 - wb) / 2; style = rng.choice([HEDGE, HEDGE, FENCE, FENCE, PICKET])
    m = np.nonzero((B[:, 0] > x0) & (B[:, 0] < x1) & (B[:, 1] > z0) & (B[:, 1] < z1) & (B[:, 6] == 6))[0]
    for side in (0, 2):
        r = m[B[m, 7].astype(int) == side]; r = r[np.argsort(B[r, 0])]; f = 1. if side == 0 else -1.; road = b1 if side == 0 else b0; kerb = z1 - wb if side == 0 else z0 + wt
        if not len(r): continue
        X = B[r, 0]; e = np.concatenate([[a0], (X[1:] + X[:-1]) / 2, [a1]])
        for i, h in enumerate(r):
            l, rr = e[i], e[i + 1]; x, z, w, d = B[h, :4]; free_ = [x - w / 2 - l, rr - x - w / 2]; rk = 3; right = rng.random() < .5; gar = rng.random() < .62 and rr - l > w + 4.6; low = B[h, 4] < 4.0
            if gar: w = min(w, rr - l - 5.3); x = l + 1.1 + w / 2 if right else rr - 1.1 - w / 2; B[h, 0] = x; B[h, 2] = w; rk = 6 if (right == (side == 0)) else 7
            if rng.random() < .5 and w > 8.2: rk = 8 if rk == 3 else rk + 3
            B[h, 10] = 48 + rk; front = z + f * d / 2; s = 1. if right else -1.
            if gar: g = x + s * (w / 2 + 1.55); rects.append((g - 1.5, g + 1.5, *sorted((front - f * .8, kerb + f * 0)))); gone.append((g, front - f * 3.5, 2.2, 3.6)); dx = g
            else: dx = x + s * (w / 2 + (min(free_[1 if right else 0], 2.6) / 2)); dx = dx if min(free_[1 if right else 0], 2.6) > 2.3 else x + s * (w / 2 - 1.4); rects.append((dx - 1.3, dx + 1.3, *sorted((front + f * .15, kerb))))
            if rng.random() < .5 and abs(road - front) > 4.6: put(CAR, dx + rng.uniform(-.1, .1), front + f * (abs(kerb - front) - SW(5.2) - 2.35 if abs(kerb - front) < 9.2 else 2.7), (0 if side == 0 else np.pi) + (np.pi if rng.random() < .6 else 0) + rng.uniform(-.03, .03), 1, 1, rng.random())
            door = x + .2 * f; p = -3760 + (np.floor((door + 3760) / 2) + .5) * 2; p = np.clip(p, x - w / 2 + .8, x + w / 2 - .8); rects.append((p - .7, p + .7, *sorted((front, kerb)))); back = z - f * d / 2; pw = rng.uniform(1.6, 2.6); px = x + rng.uniform(-1, 1) * max(w / 2 - pw - .5, 0); pd = rng.uniform(2.6, 3.6)
            if rng.random() < .8: rects.append((px - pw, px + pw, *sorted((back, back - f * pd)))); gone.append((px, back - f * pd / 2, pw + .8, pd / 2 + .8)); rng.random() < .55 and put(TERRACE, px, back - f * (pd / 2 + .2), rng.uniform(0, 6))
            deep = abs(back - mid); k = style if rng.random() < .7 else rng.choice([HEDGE, FENCE]); tall = k if k != PICKET else (FENCE if rng.random() < .6 else PICKET)
            if i > 0: line(tall, (l, front - f * 1.2), (l, mid + f * .05)); gone.append((l, (front + mid) / 2, 1.0, abs(front - mid) / 2))
            if i == 0: line(tall, (l + .5, front - f * 1.2), (l + .5, mid)); gone.append((l + .5, (front + mid) / 2, 1.0, abs(front - mid) / 2))
            if i == len(r) - 1: line(tall, (rr - .5, front - f * 1.2), (rr - .5, mid)); gone.append((rr - .5, (front + mid) / 2, 1.0, abs(front - mid) / 2))
            if side == 0: line(tall, (l + (.5 if i == 0 else 0), mid), (rr - (.5 if i == len(r) - 1 else 0), mid)); gone.append(((l + rr) / 2, mid, (rr - l) / 2, 1.0))
            u = rng.random()                                                 # the front garden
            if u < .42 and abs(road - front) > 2.4:
                kk = PICKET if style in (PICKET, FENCE) or rng.random() < .4 else HEDGE; zf = road - f * .35; cut = sorted([(dx - 1.7, dx + 1.7), (p - .95, p + .95)]); t = l + .1
                for c0, c1 in cut + [(rr - .1, rr)]:
                    if c0 - t > 1.4: line(kk, (t, zf), (c0, zf), wall=False)
                    t = max(t, c1)
                gone.append(((l + rr) / 2, zf, (rr - l) / 2, .9))
            for _ in range(rng.integers(2, 6)):                              # shrubs against the house and in the corners
                sx = rng.uniform(l + .8, rr - .8); at = front + f * rng.uniform(.75, 1.1) if x - w / 2 < sx < x + w / 2 else road - f * rng.uniform(.9, 2.); s_ = rng.uniform(.75, 1.25)
                if all(not (r0 - .7 < sx < r1 + .7 and s0 - .6 < at < s1 + .6) for r0, r1, s0, s1 in rects[-4:]): put(SHRUB, sx, at, rng.uniform(0, 6.28), s_, s_, rng.random())
            for _ in range(rng.integers(1, 5)): s_ = rng.uniform(.8, 1.6); put(SHRUB, rng.uniform(l + 1, rr - 1), mid + f * rng.uniform(1.0, 2.2), rng.uniform(0, 6.28), s_, s_, rng.random())
            if deep > 15 and rr - l > 13 and rng.random() < .17: cx = np.clip(x + rng.uniform(-3, 3), l + 3.4, rr - 5.6); cz = back - f * (pd + 6.0); put(POOL, cx, cz, 0 if rng.random() < .5 else np.pi); gone.append((cx, cz, 5.4, 6.5)); put(WALL, cx, cz, 0, 2.3, 4.3, .10)
            elif deep > 11 and rng.random() < .42: cx = l + 2.4 if rng.random() < .5 else rr - 2.4; cz = mid + f * 2.0; put(SHED, cx, cz, (0 if side == 0 else np.pi) + rng.uniform(-.05, .05)); put(WALL, cx, cz, 0, 1.4, 1.1, 2.2); gone.append((cx, cz, 3.0, 2.8))
            if rng.random() < .5: put(MAIL, p + 1.1, road - f * .25, 0 if side == 0 else np.pi)
for q in C[C[:, 8] == 0]: suburb(q)
n_sub = len(G)
# ---- towns ---------------------------------------------------------------------------------------------------------------
R = [np.array(r["pts"], float) for r in W["roads"]]
for ti, t in enumerate(W["towns"]):
    m = np.nonzero(T[:, 11].astype(int) == ti)[0]; H_ = T[m]; lv = float(t["level"]); a = np.radians(t["deg"]); ax, ay = np.array([np.cos(a), np.sin(a)]), np.array([np.sin(a), -np.cos(a)]); c = np.array([t["x"], t["z"]]); ins = lambda p, g=0.: abs((p - c) @ ax) < t["hw"] * 8 - 6 - g and abs((p - c) @ ay) < t["hl"] * 8 - 6 - g; desert = t["name"] == "desert_town"
    seg = [(p[[0, 2]], q[[0, 2]]) for r in R for p, q in zip(r[:-1], r[1:]) if ins(p[[0, 2]], -30) or ins(q[[0, 2]], -30)]; A, E = np.array([s[0] for s in seg]), np.array([s[1] for s in seg])
    def near(p): d = E - A; k = np.clip(((p - A) * d).sum(1) / np.maximum((d * d).sum(1), 1e-6), 0, 1); q = A + d * k[:, None]; j = np.hypot(*(q - p).T).argmin(); return np.hypot(*(q[j] - p)), q[j]
    def inside(p, h, g): u = p - h[:2]; s, k = np.sin(h[7]), np.cos(h[7]); return abs(u[0] * k - u[1] * s) < h[2] / 2 + g and abs(u[0] * s + u[1] * k) < h[3] / 2 + g
    ch = np.array(t["church"][:2]) if "church" in t else c + 1e6; done = []
    def ok(p, half, u): return ins(p) and near(p)[0] > 6.2 and np.hypot(*(p - ch)) > 17 and not any(inside(p, h, 1.0) for h in H_) and all(np.hypot(*(p - q)) > 1.5 for q in done)
    for j, h in zip(m, H_):
        p, w, d, yaw = h[:2].astype(float), float(h[2]), float(h[3]), float(h[7]); X, Z = np.array([np.cos(yaw), -np.sin(yaw)]), np.array([np.sin(yaw), np.cos(yaw)]); L = lambda x, z: p + X * x + Z * z; dist, q = near(L(0, d / 2)); front = dist < 19
        if desert:                                                            # a concrete forecourt with cars, palms and desert scrub
            if front and dist > 5.5:
                n = dist - 4.4; put(DRIVE, *L(0, d / 2 + n / 2), yaw, w + 2.5, n, .4, lv)
                for x in np.arange(-w / 2 + 1.3, w / 2 - 1, 2.8):
                    if rng.random() < .34 and n > 5.2: put(CAR, *L(x, d / 2 + 2.9), yaw + (np.pi if rng.random() < .5 else 0) + rng.uniform(-.04, .04), 1, 1, rng.random(), lv)
            for _ in range(rng.integers(0, 3)):
                s_ = L(rng.choice([-1, 1]) * (w / 2 + rng.uniform(1.6, 3.2)), rng.uniform(-d / 2, d / 2 + 2))
                if ok(s_, 0, 0): put(TREE + 7, *s_, rng.uniform(0, 6.28), rng.uniform(.5, .8), 1, 0, lv) if rng.random() < .55 else put(SHRUB, *s_, rng.uniform(0, 6), rng.uniform(.8, 1.3), 1, .97, lv)
            if rng.random() < .5: put(BIN, *L(w / 2 + .7, -d / 2 + 1.), yaw, 1, 1, 0, lv)
            continue
        right = rng.random() < .5; s = 1 if right else -1; side = L(s * (w / 2 + 1.6), d / 2 - 3.5); gar = w > 8.4 and ins(side) and not any(inside(side, k, 3.0) for k in H_ if k is not h and not np.allclose(k[:2], h[:2])) and near(side)[0] > 9 and rng.random() < .6; rk = 3 + (3 if right else 4) * gar
        if rng.random() < .55 and w > 8.2: rk = 8 if rk == 3 else rk + 3
        T[j, 10] = 48 + rk; gx = s * (w / 2 + 1.55) if gar else s * (w / 2 + 1.6)
        if front:
            dd, qq = near(L(gx, d / 2)); n = dd - 4.3
            if n > 1.5: put(DRIVE, *L(gx, d / 2 - .8 + (n + .8) / 2), yaw, 3.0, n + .8 + .5, .9, lv); (rng.random() < .55 and n > 4.8) and put(CAR, *L(gx, d / 2 + 2.7), yaw + (np.pi if rng.random() < .6 else 0), 1, 1, rng.random(), lv)
            dd, qq = near(L(.2, d / 2)); n = dd - 4.3
            if n > 1.5: put(DRIVE, *L(.2, d / 2 + n / 2), yaw, 1.5, n + .5, .9, lv)
        k = rng.choice([HEDGE, HEDGE, FENCE, PICKET, PICKET]); x0, x1, zf, zb = -w / 2 - (4.4 if s < 0 else 2.6), w / 2 + (4.4 if s > 0 else 2.6), d / 2 + (min(dist - 6.4, 4.5) if front else 4.5), -d / 2 - rng.uniform(8, 12)
        new = len(G); fr = PICKET if k != HEDGE else k
        if rng.random() < .85: line(k, L(x0, zf), L(x0, zb), lv, ok); line(k, L(x0, zb), L(x1, zb), lv, ok); line(k, L(x1, zb), L(x1, zf), lv, ok)
        if zf > d / 2 + 1.6 and rng.random() < .8:
            cut = sorted([(gx - 1.7, gx + 1.7), (-.75, 1.15)]) if front else [(-.75, 1.15)]; u = x0
            for c0, c1 in cut + [(x1, x1)]:
                if c0 - u > 1.3: line(fr, L(u, zf), L(c0, zf), lv, ok)
                u = max(u, c1)
        done += [np.array([g[1], g[3]]) for g in G[new:] if g[0] < 3]
        for _ in range(rng.integers(2, 6)):
            x, z = rng.uniform(-w / 2, w / 2), d / 2 + rng.uniform(.8, 1.2)
            if rng.random() < .45: x, z = rng.uniform(x0 + 1, x1 - 1), rng.uniform(zb + 1, -d / 2 - 1.5)
            if abs(x - .2) > 1.5 and abs(x - gx) > 2 and ok(L(x, z), 0, 0) or (abs(x - .2) > 1.5 and z < 0): s_ = rng.uniform(.75, 1.3); put(SHRUB, *L(x, z), rng.uniform(0, 6), s_, s_, rng.random(), lv)
        for _ in range(rng.integers(1, 4)):
            x, z = rng.uniform(x0 + 1.5, x1 - 1.5), rng.uniform(zb + 1.5, -d / 2 - 3) if rng.random() < .75 else d / 2 + 3
            if ok(L(x, z), 0, 0) and not any(inside(L(x, z), k_, 2.6) for k_ in H_) and abs(x - gx) > 3: put(TREE + int(rng.choice([4, 5, 6, 6, 4])), *L(x, z), rng.uniform(0, 6.28), rng.uniform(.38, .8), 1, 0, lv)
        if rng.random() < .3: v = L(x0 + 2.2, zb + 1.8); ok(v, 0, 0) and (put(SHED, *v, yaw, 1, 1, 0, lv), put(WALL, *v, yaw, 1.4, 1.1, 2.2, lv))
        if rng.random() < .35: put(TERRACE, *L(rng.uniform(-2, 2), -d / 2 - 2.2), rng.uniform(0, 6), 1, 1, 0, lv)
        if front and rng.random() < .6 and dist > 7.5: v = L(gx - s * 2.0, d / 2 + dist - 5.6); near(v)[0] > 5.2 and put(MAIL, *v, yaw, 1, 1, 0, lv)
    for _ in range(26 if not desert else 34):                                  # trees on the common ground
        v = c + ax * rng.uniform(-1, 1) * (t["hw"] * 8 - 12) + ay * rng.uniform(-1, 1) * (t["hl"] * 8 - 12)
        if near(v)[0] > 8 and not any(inside(v, k_, 4) for k_ in H_) and np.hypot(*(v - ch)) > 19 and all(np.hypot(*(v - q)) > 3 for q in done): put(TREE + (7 if desert else int(rng.choice([4, 5, 6]))), *v, rng.uniform(0, 6.28), rng.uniform(.55, 1.0) * (.75 if desert else 1), 1, 0, lv)
n_town = len(G) - n_sub
# ---- the park: a ring, a walk around the pond, an avenue and two diagonals ---------------------------------------------------
x0, x1, z0, z1 = W["park"]; pc = np.array([-2215., 10610.]); i = cv2.imread(D + "/world/height.webp", -1); hh = (i[..., 1].astype(np.int64) * 256 + i[..., 2]) / 65535 * 2816 - 256; mz = [q[3] for q in C[C[:, 8] == 4] if q[3] < z1 + 5][:1]
def ground(x, z): u, v = x / 8 + 2048, z / 8 + 2048; a, b = int(np.floor(u)), int(np.floor(v)); f, g = u - a, v - b; return (hh[b, a] * (1 - f) + hh[b, a + 1] * f) * (1 - g) + (hh[b + 1, a] * (1 - f) + hh[b + 1, a + 1] * f) * g
def spline(p, n=14):
    p = np.array(p, float); q = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]]); o = []
    for k in range(1, len(q) - 2):
        for s in np.linspace(0, 1, n, endpoint=False): o.append(.5 * ((2 * q[k]) + (q[k + 1] - q[k - 1]) * s + (2 * q[k - 1] - 5 * q[k] + 4 * q[k + 1] - q[k + 2]) * s * s + (3 * q[k] - q[k - 1] - 3 * q[k + 1] + q[k + 2]) * s ** 3))
    return np.array(o + [p[-1]])
ring = lambda a, b, c, d, r: np.array([(cx + r * np.cos(t), cz + r * np.sin(t)) for cx, cz, t0 in ((b - r, c + r, -1), (b - r, d - r, 0), (a + r, d - r, 1), (a + r, c + r, 2), (b - r, c + r, 3)) for t in (t0 + np.linspace(0, 1, 7)) * np.pi / 2][:-6]); cm = (x0 + x1) / 2; zm = mz[0]
an = np.linspace(0, 2 * np.pi, 60); pond = np.c_[pc[0] + np.cos(an) * 66, pc[1] + np.sin(an) * 97]
paths = [(ring(x0 + 16, x1 - 16, z0 + 16, zm - 22, 40), 1.7), (ring(x0 + 16, x1 - 16, zm + 22, z1 - 16, 40), 1.7), (pond, 1.5), (spline([(cm, z0 - 6), (cm + 6, z0 + 60), pond[43], ]), 2.0), (spline([pond[15], (cm - 4, zm - 60), (cm, zm - 9)]), 2.0), (spline([(cm, zm + 9), (cm + 8, zm + 110), (cm - 14, zm + 230), (cm, z1 + 6)]), 2.0), (spline([(x0 - 6, zm + 40), (x0 + 90, zm + 120), (cm + 5, zm + 175), (x1 - 90, zm + 260), (x1 + 6, z1 - 40)]), 1.6), (spline([(x1 + 6, zm + 50), (x1 - 80, zm + 100), (cm + 5, zm + 175), (x0 + 80, zm + 270), (x0 - 6, z1 - 50)]), 1.6), (spline([(x0 - 6, 10500.), (x0 + 60, 10520.), pond[27]]), 1.6), (spline([(x1 + 6, 10700.), (x1 - 70, 10670.), pond[3]]), 1.6)]; plaza = (cm + 5, zm + 175, 12.)
for P, w in paths:
    s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(P, axis=0).T))]); at = lambda t: (np.array([np.interp(t, s, P[:, 0]), np.interp(t, s, P[:, 1])]), np.array([np.interp(t + .5, s, P[:, 0]) - np.interp(t - .5, s, P[:, 0]), np.interp(t + .5, s, P[:, 1]) - np.interp(t - .5, s, P[:, 1])])); t = 12.; k = 0
    while t < s[-1] - 8:
        p, u = at(t); u = u / max(np.hypot(*u), 1e-6); n = np.array([-u[1], u[0]]) * (1 if k % 2 else -1); k += 1
        for kind, o, dt in ((LANTERN, w + .7, 0.), (BENCH, w + .75, 6.5), (BIN, w + .7, 8.4)):
            if kind != LANTERN and rng.random() > (.62 if kind == BENCH else .3): continue
            p, u = at(t + dt); u = u / max(np.hypot(*u), 1e-6); n2 = np.array([-u[1], u[0]]) * (1 if k % 2 else -1); v = p + n2 * o
            if x0 + 4 < v[0] < x1 - 4 and z0 + 4 < v[1] < z1 - 4 and abs(v[1] - zm) > 14 and np.hypot((v[0] - pc[0]) / 50, (v[1] - pc[1]) / 78) > 1.05 and np.hypot(v[0] - plaza[0], v[1] - plaza[1]) > plaza[2] + 1: put(kind, v[0], v[1], np.arctan2(-n2[0], -n2[1]), 1, 1, 0, ground(*v))
        t += rng.uniform(27, 33)
for k in range(10): a = k * np.pi / 5; v = np.array(plaza[:2]) + np.array([np.sin(a), np.cos(a)]) * 10.6; put(BENCH if k % 2 else SHRUB, v[0], v[1], a + np.pi, 1.4 if k % 2 == 0 else 1, 1, .3, ground(*v))
# ---- the map of drives and paths
w, h, K = 1792, 1408, 8; im = np.zeros((h * 4, w * 4), np.uint8); px = lambda x, z: (int(round((x + 3760) / 2 * 4 * 16)), int(round((z - 9720) / 2 * 4 * 16)))
for P, wd in paths: cv2.polylines(im, [np.array([px(*p) for p in P], np.int32)], False, 255, int(round(wd * 2 / .5)), cv2.LINE_8, 4)
cv2.circle(im, px(*plaza[:2]), int(plaza[2] * 2 * 16), 255, -1, cv2.LINE_8, 4)
sd = cv2.distanceTransform(im, cv2.DIST_L2, 5) - cv2.distanceTransform(255 - im, cv2.DIST_L2, 5); sd = cv2.resize(sd * .5, (w, h), interpolation=cv2.INTER_AREA); X, Z = np.meshgrid(-3760 + (np.arange(w) + .5) * 2, 9720 + (np.arange(h) + .5) * 2); sd = np.where((X > x0 - 9) & (X < x1 + 9) & (Z > z0 - 9) & (Z < z1 + 9), sd, -99)
for a0, a1, b0, b1 in rects:
    u0, u1, v0, v1 = int((a0 + 3760) / 2) - 5, int((a1 + 3760) / 2) + 6, int((b0 - 9720) / 2) - 5, int((b1 - 9720) / 2) + 6; s = np.s_[v0:v1, u0:u1]; dx = np.abs(X[s] - (a0 + a1) / 2) - (a1 - a0) / 2; dz = np.abs(Z[s] - (b0 + b1) / 2) - (b1 - b0) / 2; sd[s] = np.maximum(sd[s], -np.maximum(dx, dz))
q = np.uint8(np.clip(np.round(sd / 6 * 127 + 128), 0, 255)); cv2.imwrite(D + "/city/yards.webp", q, [cv2.IMWRITE_WEBP_QUALITY, 101])
# ---- trees that would stand on drives, hedges, pools
F = np.fromfile(D + "/city/trees.bin", np.float32).reshape(-1, 5); os.path.exists(BS + "/trees0.bin") or F.tofile(BS + "/trees0.bin"); Q = np.array(gone + [((a + b) / 2, (c_ + d_) / 2, (b - a) / 2 + .8, (d_ - c_) / 2 + .5) for a, b, c_, d_ in rects]); bad = np.zeros(len(F), bool); cell = np.zeros(len(F), bool)
for q in C[C[:, 8] == 0]: cell |= (F[:, 0] > q[0] + q[4] + SW(q[4]) + 1) & (F[:, 0] < q[1] - q[5] - SW(q[5]) - 1) & (F[:, 1] > q[2] + q[6] + SW(q[6]) + 1) & (F[:, 1] < q[3] - q[7] - SW(q[7]) - 1)
for x, z, a, b in Q: bad |= (np.abs(F[:, 0] - x) < a) & (np.abs(F[:, 1] - z) < b)
F[~(bad & cell)].tofile(D + "/city/trees.bin")
G = np.array(G, np.float32); G.tofile(D + "/city/gardens.bin"); B.tofile(D + "/city/buildings.bin"); T.tofile(D + "/city/towns.bin")
print(len(G), "rows", n_sub, "suburbs", n_town, "towns; kinds", dict(zip(*[v.tolist() for v in np.unique(G[:, 0].astype(int), return_counts=True)])), "; trees kept", int((~(bad & cell)).sum()), "of", len(F), "; yards", os.path.getsize(D + "/city/yards.webp") // 1024, "KB; house kinds", np.bincount(B[:, 10].astype(int) % 16).tolist())
