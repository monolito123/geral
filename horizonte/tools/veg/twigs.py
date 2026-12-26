"""twigs.py <species ...>  -> $SCRATCH/trees/out/<name>/{lod0,lod1}.hm, card and impostor pictures

Photo-scanned trees (Poly Haven, CC0; two to four million triangles each) become phone-ready levels of detail. A handful of real twigs
is photographed from the scan at a few millimetres per pixel, and the crown is rebuilt from bent cards that carry these twigs, placed and
turned like the leaf masses they stand for. Every vertex also keeps how much of the sky and of the sun reaches it through the crown
(sky share plus a first-order directional term), so that a crown shades itself for any position of the sun."""
import sys, os, re, json, time, glob, numpy as np, cv2
S = os.environ.get("SCRATCH", "/tmp/claude-0/s/025093515523/scratchpad"); sys.path[:0] = [os.path.dirname(os.path.abspath(__file__))]
from scan import Scan, islands, place, single; from cards import *; from glbx import hm; from bake_trees import _f, write; import ctypes
from scipy.spatial import cKDTree
PH = f"{S}/ph/mdl"

# scan, scale, crown cards near / far, triangles of the wood near / far, limbs that stay geometry, brightness and colour of the leaves
SPEC = dict(
    oak=dict(scan="island_tree_01", scale=2.45, fine=1.75, sink=.30, k0=680, k1=210, wood=2600, wood1=420, limbs=110, mean=(.058, .088, .024)),
    ash=dict(scan="jacaranda_tree", scale=.74, k0=800, k1=240, wood=3400, wood1=620, limbs=26, box=1.6, mean=(.056, .090, .024)),
    aspen=dict(scan="tree_small_02", scale=2.75, alpha=0, fine=1.9, k0=640, k1=190, wood=2200, wood1=380, limbs=120, mean=(.330, .185, .030)),
    elm=dict(scan="tree_small_02", scale=2.75, alpha=0, fine=1.9, k0=640, k1=190, wood=2200, wood1=380, limbs=120, mean=(.066, .100, .026)),
)

def norm(v): return v / np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-9)

def simplify(P, N, U, T, target, border=False, box=0):
    """fewer triangles for scanned wood: corners that share a place and a texture position are joined first, normals are made smooth; box: bark laid on anew from the position"""
    u, i = np.unique(T, return_inverse=True); I = i.reshape(-1, 3); p, t = P[u], U[u] * (0 if box else 1); e = np.ptp(p, 0).max(); a = place(p / e, 1e5); b = place(np.c_[t, t[:, :1] * 0], 8192); _, f, j = np.unique(a * (int(b.max()) + 1) + b, return_index=True, return_inverse=True); p, t, I = p[f], t[f], j.ravel()[I]
    I = I[(I[:, 0] != I[:, 1]) & (I[:, 1] != I[:, 2]) & (I[:, 0] != I[:, 2])]; g = place(p / e, 1e5); fn = np.cross(p[I[:, 1]] - p[I[:, 0]], p[I[:, 2]] - p[I[:, 0]]); n = np.zeros((g.max() + 1, 3)); [np.add.at(n, g[I[:, q]], fn) for q in range(3)]; n = norm(n)[g]
    E = np.r_[I[:, [0, 1]], I[:, [1, 2]]]; dp = np.linalg.norm(p[E[:, 0]] - p[E[:, 1]], axis=1); du = np.linalg.norm(t[E[:, 0]] - t[E[:, 1]], axis=1); uw = np.median(dp[du > 0] / e / du[du > 0]) if (du > 0).any() else 0
    V = np.ascontiguousarray(p, np.float32); A = np.ascontiguousarray(np.c_[n, t], np.float32); W = np.array([.012] * 3 + [uw * .35] * 2, np.float32); X = np.ascontiguousarray(I.ravel(), np.uint32); err = ctypes.c_float()
    for opt in ((1, 33, 41) if border else (0, 32, 40)):      # 1: the open foot of the trunk stays round; 32: across texture seams; 8: drops the smallest pieces
        if len(X) <= target * 3.15: break
        d = np.zeros_like(X); c = _f(d.ctypes.data, X.ctypes.data, len(X), V.ctypes.data, len(V), 12, A.ctypes.data, 20, W.ctypes.data, 5, None, int(target) * 3, 1e9, opt, ctypes.byref(err)); X = np.ascontiguousarray(d[:c], np.uint32)
    f, q = np.unique(X, return_inverse=True); t = np.stack([p[:, 0] + p[:, 2], p[:, 1] + (p[:, 0] - p[:, 2]) * .35], 1) * box if box else t; return V[f], n[f].astype(np.float32), t[f], q.reshape(-1, 3).astype(np.int64)

class Plant:
    """one scan: leaves, twigs that go onto cards, wood that stays geometry"""
    def __init__(s, sp, only=None):
        sc = Scan(f"{PH}/{sp['scan']}/{sp['scan']}.gltf"); s.tx = Textures(); X = []; s.mats = {}
        for nm, mi, P, N, U, T in sc.parts(only):
            m = sc.mat(mi); n = m["name"]; k = "leaf" if re.search(r"lea[fv]|twig|frond", n) else "branch" if "branch" in n else "bark" if "bark" in n else "trunk"; T = single(P, T); c = islands(P, T)
            im = cv2.cvtColor(cv2.imread(m["diff"]), cv2.COLOR_BGR2RGB); a = np.full(im.shape[:2], 255, np.uint8)
            if k == "leaf":
                f = glob.glob(f"{PH}/{sp['scan']}/textures/*leaves_alpha*")
                if f:
                    b = cv2.resize(cv2.imread(f[0], 0), im.shape[1::-1], interpolation=cv2.INTER_AREA); e = cv2.erode(b, np.ones((5, 5), np.uint8)).astype(np.float32) / 255; im = np.clip(dilate(im.astype(np.float32) * (e > .9)[..., None], (e > .9).astype(np.float32)), 0, 255).astype(np.uint8)   # no dark rims
                    if sp.get("alpha", 1): a = b
            s.tx.add(k, np.dstack([im, a]), sp.get("tint", (1, 1, 1)) if k == "leaf" else (1, 1, 1)); X.append((k, P * sp["scale"], N, U, T, c))
            if k != "leaf": s.mats[k] = dict(base=m["diff"], normal=m["nor"], name=f"{sp['scan']}_{k}")
        o = np.cumsum([0] + [len(x[1]) for x in X]); q = np.cumsum([0] + [x[5].max() + 1 for x in X]); s.P, s.N, s.U = (np.concatenate([x[i] for x in X]) for i in (1, 2, 3)); s.T = np.concatenate([x[4] + a for x, a in zip(X, o)]); s.piece = np.concatenate([x[5] + a for x, a in zip(X, q)]); s.kind = np.concatenate([np.full(len(x[4]), x[0]) for x in X])
        w = s.P[np.unique(s.T[(s.kind == "trunk") | (s.kind == "bark")])]; low = w[w[:, 1] < w[:, 1].min() + .04 * np.ptp(s.P[:, 1])]; s.P -= np.array([np.median(low[:, 0]), w[:, 1].min() + sp.get("sink", .10), np.median(low[:, 2])], np.float32); s.H = float(s.P[:, 1].max())
        s.tid = np.array([s.tx.key[k] for k in s.kind]); s.tree = Tree(s.P, s.N, s.U, s.T, s.tid, s.kind, s.tx.pack()); s.cen = s.P[s.T].mean(1); e = np.cross(s.P[s.T[:, 1]] - s.P[s.T[:, 0]], s.P[s.T[:, 2]] - s.P[s.T[:, 0]]); s.area = np.linalg.norm(e, axis=1) / 2 + 1e-9; s.fn = norm(e)
        # branches: the longest stay geometry, the others are drawn onto the cards
        n = s.piece.max() + 1; lo = np.full((n, 3), 1e9, np.float32); hi = -lo
        for k in range(3): np.minimum.at(lo, s.piece, s.P[s.T[:, k]]); np.maximum.at(hi, s.piece, s.P[s.T[:, k]])
        s.size = np.linalg.norm(hi - lo, axis=1); s.pk = np.zeros(n, "U8"); s.pk[s.piece] = s.kind; b = np.nonzero(s.pk == "branch")[0]; b = b[np.argsort(-s.size[b])]; s.keep = np.zeros(n, bool); s.keep[b[:sp.get("limbs", 100)]] = True; s.keep[(s.pk == "trunk") | (s.pk == "bark")] = True

class Air:
    """leaf density on a grid: how light gets through, and which way is out"""
    def __init__(s, p, sel, cell=None, k=.5, cover=1.0):
        s.cell = c = cell or max(np.ptp(p.P[:, [0, 2]]) / 44, .05); P = p.cen[sel]; s.lo = P.min(0) - 3 * c; n = np.ceil((P.max(0) + 3 * c - s.lo) / c).astype(int); g = np.zeros(n, np.float32); i = ((P - s.lo) / c).astype(int); np.add.at(g, tuple(i.T), p.area[sel] * cover); s.n = n
        from scipy.ndimage import gaussian_filter; s.g = gaussian_filter(g, .7) / c ** 3 * k; s.soft = gaussian_filter(g, 1.9); G = np.stack(np.gradient(s.soft), -1); s.out = norm(-G) * np.clip(np.linalg.norm(G, axis=-1, keepdims=True) / np.percentile(np.linalg.norm(G, axis=-1), 90), 0, 1)
    def at(s, f, p):
        from scipy.ndimage import map_coordinates; q = ((p - s.lo) / s.cell - .5).T
        return map_coordinates(f, q, order=1, mode="nearest") if f.ndim == 3 else np.stack([map_coordinates(f[..., k], q, order=1, mode="nearest") for k in range(f.shape[-1])], -1)
    def through(s, p, d):
        t = np.zeros(len(p)); st = s.cell * .9; m = int(np.ceil(np.linalg.norm(s.n) * s.cell / st))
        for k in range(m):
            q = ((p + d * (k + .8) * st - s.lo) / s.cell).astype(int); ok = np.all((q >= 0) & (q < s.n), 1)
            if not ok.any(): break
            t[ok] += s.g[tuple(q[ok].T)] * st
        return np.exp(-t)
    def light(s, p):
        """sky share, and a + b.d fitted to the share of the sun from direction d"""
        D = [];
        for el, m in ((4, 8), (20, 8), (38, 8), (58, 6), (80, 3)):
            for a in range(m): z = 2 * np.pi * (a + .5 * (len(D) % 2)) / m; D.append((np.cos(np.radians(el)) * np.cos(z), np.sin(np.radians(el)), np.cos(np.radians(el)) * np.sin(z)))
        D = np.array(D); V = np.stack([s.through(p, d) for d in D], 1); w = .35 + .65 * D[:, 1]; sky = (V * w).sum(1) / w.sum(); A = np.c_[np.ones(len(D)), D]; c = np.linalg.lstsq(A, V.T, rcond=None)[0].T; return sky, c

def frames(p, leaf, L, K, air, wood, turn=0):
    """one frame per leaf mass: a points away from the wood, n looks at the widest side; turn: at a random side, wide ones more often"""
    out = []; kd = cKDTree(wood); g = np.random.default_rng(turn)
    for k in range(K):
        t = leaf[L == k]
        if len(t) < 6: continue
        c, w = p.cen[t], p.area[t]; m = np.average(c, 0, w); X = (c - m) * np.sqrt(w / w.sum())[:, None]; C = X.T @ X; F = p.fn[t] * np.sqrt(w / w.sum())[:, None]; M = C / np.trace(C) - .45 * F.T @ F; ev, E = np.linalg.eigh(M); n = E[:, 0]; o = air.at(air.out, m[None])[0] + np.array([0, .35, 0]); n = n if n @ o >= 0 else -n
        a = m - wood[kd.query(m)[1]]; a = a - n * (a @ n); ln = np.linalg.norm(a)
        if ln < .10 * np.sqrt(np.trace(C)): a = E[:, 2] * (1 if E[:, 2] @ o >= 0 else -1); a = a - n * (a @ n)
        a = norm(a); b = np.cross(n, a); X3 = p.P[p.T[t]].reshape(-1, 3) - m
        if turn:
            dv, dz = np.ptp(np.percentile(X3 @ b, (3, 97))), np.ptp(np.percentile(X3 @ n, (3, 97))); ph = np.linspace(-1.5, 1.5, 31); q = np.cos(ph) * dv + np.abs(np.sin(ph)) * dz; x = g.choice(ph, p=q / q.sum()); n, b = n * np.cos(x) + b * np.sin(x), b * np.cos(x) - n * np.sin(x)
            if n @ o < 0: n, b = -n, -b
        R = np.stack([a, b, n]); V = X3 @ R.T; lo, hi = np.percentile(V, 1.0, 0), np.percentile(V, 99.0, 0); out.append(dict(t=t, m=m, R=R, lo=lo, hi=hi, area=w.sum(), wh=hi[:2] - lo[:2]))
    return out

def tiles(p, F, small, n, px, seed=3):
    """n typical leaf masses, each drawn square at px pixels: colour, cover, normal and the bend of the card"""
    g = np.random.default_rng(seed); wh = np.array([f["wh"] for f in F]); ar = np.array([f["area"] for f in F]); md = np.median(wh, 0); cost = np.abs(np.log(wh / md)).sum(1) + .8 * np.abs(np.log(ar / np.median(ar))); order = np.argsort(cost + g.uniform(0, .25, len(F))); pick = []; out = []
    for i in order:                                 # not two neighbours: they would look alike
        if all(np.linalg.norm(F[i]["m"] - F[j]["m"]) > .12 * p.H for j in pick): pick.append(i)
        if len(pick) == n * 2: break
    for i in pick:
        f = F[i]; r = max(f["wh"]) * .5 * 1.06; c = (f["lo"] + f["hi"]) / 2; nb = small[np.linalg.norm(p.cen[small] - f["m"], axis=1) < .8 * max(f["wh"])]; far = np.abs((p.P[p.T[nb]] - f["m"]) @ f["R"].T - c)[..., :2].max((1, 2)) > r * .97; nb = nb[~np.isin(p.piece[nb], np.unique(p.piece[nb[far]]))]; nb = nb[cKDTree(p.cen[f["t"]]).query(p.cen[nb])[0] < .16 * r] if len(nb) else nb; tr = np.concatenate([f["t"], nb]); sc = (px - 6) / (2 * r); V = p.tree.P
        # normals of single leaves, seen in the frame of the card
        N = p.N @ f["R"].T.astype(np.float32); keep = p.tree.N; p.tree.N = N.astype(np.float32); org = f["m"] @ f["R"].T; ss = 3 if px > 300 else 4
        col, cov, nm, z = view(p.tree, tr, f["R"], sc, (org[0] + c[0] - px / 2 / sc, org[1] + c[1] + px / 2 / sc), px, px, ss=ss); p.tree.N = keep; z = z[..., 0] if z.ndim == 3 else z
        # leaves behind others get less light; bent card through the leaves
        q = (p.cen[f["t"]] - f["m"]) @ f["R"].T; w = p.area[f["t"]]; A = np.c_[np.ones(len(q)), q[:, 0], q[:, 1], q[:, 0] ** 2, q[:, 1] ** 2, q[:, 0] * q[:, 1]]; W = A * w[:, None]; ft = np.linalg.solve(A.T @ W + np.eye(6) * w.sum() * 1e-3 * r * r, W.T @ q[:, 2])
        yy, xx = np.mgrid[0:px, 0:px]; u = (xx + .5 - px / 2) / sc + c[0]; v = c[1] - (yy + .5 - px / 2) / sc; zz = z / np.maximum(cov, 1e-3) - org[2]; top = cv2.GaussianBlur(np.where(cov > .3, zz, 0).astype(np.float32), (0, 0), px * .035) / np.maximum(cv2.GaussianBlur((cov > .3).astype(np.float32), (0, 0), px * .035), 1e-3)
        occ = 1 - np.clip((top - zz) / (.35 * r), 0, 1) * .42; out.append(dict(f=f, rgb=col * occ[..., None], a=cov, n=nm, r=r, c=c, fit=ft, fill=(cov > .4).mean(), rel=ar[i]))
    out.sort(key=lambda t: -abs(t["fill"] - .5) * 0 + t["fill"]); return out[-n:]

def cards(p, F, TT, box, W, H, air, sp, seed=9, corners=7, grow=1.0):
    """places a twig for every leaf mass"""
    g = np.random.default_rng(seed); P, U, I, N, C, UV2 = [], [], [], [], [], []; nv = 0; mid = np.sqrt(np.median([np.prod(f["wh"]) for f in F]) / np.median([np.prod(t["f"]["wh"]) for t in TT])); polys = [hull(t["a"], thr=.12, nmax=corners) for t in TT]
    for f in F:
        ra = f["wh"][0] / f["wh"][1]; cost = [abs(np.log(ra / (t["f"]["wh"][0] / t["f"]["wh"][1]))) + g.uniform(0, .5) for t in TT]; j = int(np.argmin(cost)); t = TT[j]; s = np.clip(np.sqrt(np.prod(f["wh"]) / np.prod(t["f"]["wh"])) / mid, .80, 1.30) * mid; s *= grow; fl = -1.0 if g.random() < .5 else 1.0; poly = polys[j]; q = np.concatenate([poly.mean(0)[None], poly])
        u = (q[:, 0] - .5) * 2 * t["r"] * TT[j]["pad"]; v = (.5 - q[:, 1]) * 2 * t["r"] * TT[j]["pad"]; uc, vc = u + t["c"][0], v + t["c"][1]; k = t["fit"]; z = k[0] + k[1] * uc + k[2] * vc + k[3] * uc ** 2 + k[4] * vc ** 2 + k[5] * uc * vc; z = np.clip(z, -.45 * t["r"], .45 * t["r"]) * sp.get("bend", 1.0)
        c = (f["lo"] + f["hi"]) / 2; L = np.stack([u * s + c[0], (v * s) * fl + c[1], z * s], 1); w = L @ f["R"] + f["m"]; x0, y0, x1, y1 = box[j]; P.append(w); U.append(np.stack([(x0 + q[:, 0] * (x1 - x0)) / W, (y0 + q[:, 1] * (y1 - y0)) / H], 1)); m = len(q)
        # slope of the bent card
        nx = -(k[1] + 2 * k[3] * uc + k[5] * vc); ny = -(k[2] + 2 * k[4] * vc + k[5] * uc) * fl; nn = norm(np.stack([nx, ny, np.ones(m)], 1)) @ f["R"]; N.append(nn); tri = [[nv, nv + i, nv + i % (m - 1) + 1] for i in range(1, m)]; I += tri if fl > 0 else [[a, c_, b] for a, b, c_ in tri]; nv += m
        C.append(np.stack([np.zeros(m), np.zeros(m), np.full(m, g.random()), np.zeros(m)], 1))
    P, U, N, C, I = np.concatenate(P), np.concatenate(U), np.concatenate(N), np.concatenate(C), np.array(I, np.int64); return finish(p, P, N, U, I, C, air, sp, True)

def cover_of(p, c=None, atlas=None, res=240):
    """share of the crown's outline that is not sky, seen from four sides"""
    if c is None and hasattr(p, "cov"): return p.cov
    if c is None: t = p.tree; tr = np.nonzero(p.kind == "leaf")[0]
    else: tx = Textures(); tx.add("c", atlas); t = Tree(c["P"], c["N"], c["UV"], c["I"], np.zeros(len(c["I"]), int), None, tx.pack()); tr = np.arange(len(c["I"]))
    r = 0
    for z in (15, 60, 105, 150):
        d = np.array([np.sin(np.radians(z)), .12, np.cos(np.radians(z))]); d = norm(d); up = norm(np.array([0, 1., 0]) - d * d[1]); R = np.stack([np.cross(up, d), up, d]); sc = res / (p.H * 1.6); r += view(t, tr, R, sc, (-res / 2 / sc, p.H * 1.15), res, res, ss=3)[1].sum()
    if c is None: p.cov = r
    return r

def finish(p, P, N, U, I, C, air, sp, leaf):
    """light through the crown, soft normals that follow the leaf masses"""
    o = air.at(air.out, P); sky, c = air.light(P + (norm(o) * air.cell * .5 if leaf else N * air.cell * .5))
    if leaf: k = np.linalg.norm(o, axis=1, keepdims=True); cr = norm(o + np.array([0, .22, 0])); sg = np.sign((N * cr).sum(1, keepdims=True) + 1e-6); N = norm(cr * (.35 + .35 * k) + N * sg * sp.get("flat", .42)) * 1.0
    # sky share, vertical part, phase, constant part; the horizontal parts travel as second texture coordinates
    C = np.stack([np.clip(sky, 0, 1), np.clip(c[:, 2] * .5 + .5, 0, 1), C[:, 2], np.clip(c[:, 0] * .5 + .25, 0, 1)], 1); return dict(P=P.astype(np.float32), N=N.astype(np.float32), UV=U.astype(np.float32), I=I, C=C.astype(np.float32), U2=np.clip(c[:, [1, 3]] * .5 + .5, 0, 1).astype(np.float32))

def impostor(p, air, sp, n=8, fw=128, fh=256):
    """n x n views of the whole scan; normals follow the leaf masses, the inside is darker"""
    t = p.tree; used = np.unique(p.T); Pu = p.P[used]; lo, hi = Pu.min(0), Pu.max(0); c = np.array([0, (lo[1] + hi[1]) / 2, 0]); r = np.percentile(np.linalg.norm(Pu[:, [0, 2]], axis=1), 99.8); hh = (hi[1] - lo[1]) / 2; hv = np.sqrt(hh * hh + r * r) * 1.005; hw = r * 1.02
    q = np.round(Pu / (air.cell * .6)).astype(int); _, f, b = np.unique(q, axis=0, return_index=True, return_inverse=True); b = b.ravel(); X = Pu[f]; o = air.at(air.out, X); sky, _ = air.light(X + norm(o) * air.cell * .4); L = np.zeros((len(p.P), 4), np.float32); cr = norm(o + np.array([0, .22, 0]))[b]; nn = p.N[used]; nn = nn * np.sign((nn * cr).sum(1, keepdims=True) + 1e-6); L[used, :3] = norm(cr * .62 + nn * .38)
    s_ = np.clip(sky / np.percentile(sky, 97), 0, 1); L[used, 3] = (.30 + .70 * s_)[b]; rgb = np.zeros((n * fh, n * fw, 3), np.float32); al = np.zeros((n * fh, n * fw), np.float32); nm = np.zeros_like(rgb); SS = 3; col = np.zeros((fh * SS, fw * SS, 3), np.float32); nr = np.zeros((fh * SS, fw * SS, 4), np.float32); zb = np.zeros((fh * SS, fw * SS), np.float32)
    for j in range(n):
        for i in range(n):
            d = octa(i, j, n); up = np.array([0, 1., 0]) - d * d[1]; up = np.array([0, 0, -1.]) if np.linalg.norm(up) < 1e-3 else up; up = norm(up); ri = np.cross(up, d); R = np.stack([ri, up, d]).astype(np.float32); V = (p.P - c.astype(np.float32)) @ R.T; Q = np.empty_like(V); Q[:, 0] = (V[:, 0] / hw * .5 + .5) * fw * SS; Q[:, 1] = (.5 - V[:, 1] / hv * .5) * fh * SS; Q[:, 2] = V[:, 2]
            col[:] = 0; nr[:] = 0; zb[:] = -1e9; raster(Q.astype(np.float32), L, t.UV, t.T, t.tid, *t.tex, fw * SS, fh * SS, col, nr, zb, True); m = (zb > -1e8).astype(np.float32)[..., None]; g = lambda a: cv2.resize(a, (fw, fh), interpolation=cv2.INTER_AREA); s = np.s_[j * fh:(j + 1) * fh, i * fw:(i + 1) * fw]
            cv = g(m).reshape(fh, fw); al[s] = 1 - (1 - cv) ** sp.get("thick", 1.25); rgb[s] = dilate(g(col * nr[..., 3:] * m), cv); nm[s] = dilate(g(nr[..., :3] * m), cv)
    return dict(rgb=rgb, a=al, n=norm(nm), half=(hw, hv), cy=c[1])

def run(name):
    t0 = time.time(); sp = SPEC[name]; p = Plant(sp); out = f"{S}/trees/out/{name}"; os.makedirs(out, exist_ok=True); isleaf = p.kind == "leaf"; small = np.nonzero((p.kind == "branch") & ~p.keep[p.piece])[0]; wood = np.nonzero(~isleaf & p.keep[p.piece])[0]; leaf = np.nonzero(isleaf)[0]
    # leaves are bundled whole
    np_ = p.piece.max() + 1; aw = np.bincount(p.piece[leaf], p.area[leaf], np_); pc = np.stack([np.bincount(p.piece[leaf], p.area[leaf] * p.cen[leaf, k], np_) for k in range(3)], 1) / np.maximum(aw, 1e-12)[:, None]; ids = np.nonzero(aw > 0)[0]
    # colour of the leaves: the scan keeps its variation, the average is set to that of leaves in daylight
    k = p.tx.key["leaf"]; d = p.tx.d[k]; h, w = p.tx.h[k], p.tx.w[k]; uv = p.U[p.T[leaf]].mean(1) % 1; px = d[(uv[:, 1] * h).astype(int) % h * w + (uv[:, 0] * w).astype(int) % w]; ok = px[:, 3] > .5; mean = np.average(px[ok, :3], 0, p.area[leaf][ok]); y = lambda c: c @ np.array([.30, .60, .10])
    if "autumn" in sp or sp["mean"][0] > sp["mean"][1]: lum = y(d[:, :3]) / y(mean); d[:, :3] = np.clip(np.array(sp["mean"]) * (.35 + .65 * lum[:, None]) * (1 + (d[:, :3] / np.maximum(y(d[:, :3])[:, None], 1e-4) / (mean / y(mean)) - 1) * .5), 0, 1)
    else: g = np.array(sp["mean"]) / mean; d[:, :3] = np.clip(d[:, :3] * (g * .75 + .25 * y(np.array(sp["mean"])) / y(mean)), 0, 1)
    if "branch" in p.tx.key: k = p.tx.key["branch"]; p.tx.d[k][:, :3] *= sp.get("stem", .5)
    p.tree.tex = p.tx.pack(); cover = ok.mean(); air = Air(p, leaf, cover=cover); print(name, "%.1f m" % p.H, "leaves", len(ids), "leaf area %.0f m2" % (p.area[leaf].sum() * cover), "scan colour", mean.round(3), "%.0fs" % (time.time() - t0), flush=True)
    W = 2048; H = 1280; rgb = np.zeros((H, W, 3), np.float32); al = np.zeros((H, W), np.float32); nm = np.zeros((H, W, 3), np.float32); wv = p.P[np.unique(p.T[wood])]; L = {}; tr = {}; NT = 8
    for lod, K, px, y0 in ((0, sp["k0"], 512, 0), (1, sp["k1"], 256, 1024)):
        def bundle(K, sd, turn): lab = kmeans(pc[ids], aw[ids], K, it=10, seed=sd); f = np.full(np_, -1); f[ids] = lab; return frames(p, leaf, f[p.piece[leaf]], K, air, wv, turn)
        F = bundle(K, 4 + lod, 7); fine = sp.get("fine", 1.0); TT = tiles(p, bundle(max(int(K / fine ** 2.5), 24), 14 + lod, 0), small, NT, px); box = []
        for i, t in enumerate(TT):
            x, y_ = (i % (W // px)) * px, y0 + (i // (W // px)) * px; s = np.s_[y_:y_ + px, x:x + px]; rgb[s] = dilate(t["rgb"], t["a"]); al[s] = t["a"]; q = t["n"] / np.maximum(t["a"], 1e-3)[..., None]; q = q * np.where(q[..., 2:] < 0, -1, 1); q[..., 2] = np.maximum(q[..., 2], .25); q = norm(q); nm[s] = dilate(q * t["a"][..., None], t["a"]); box.append((x, y_, x + px, y_ + px)); t["pad"] = px / (px - 6.0)
        nc = 7 if lod == 0 else 5; grow = 1.0; atl = np.dstack([(rgb * 255).astype(np.uint8), np.where(al > .42, 255, 0).astype(np.uint8)])
        for _ in range(4):
            c = cards(p, F, TT, box, W, H, air, sp, corners=nc, grow=grow); e = cover_of(p, c, atl) / cover_of(p); grow = float(np.clip(grow * (1 / e) ** .7, .9, 1.7))
        L[lod] = c = cards(p, F, TT, box, W, H, air, sp, corners=nc, grow=grow); print("  level", lod, "grow %.2f cover against scan %.2f" % (grow, cover_of(p, c, atl) / cover_of(p)), "masses", len(F), "size %.2f x %.2f m" % tuple(np.median([f["wh"] for f in F], 0)), "cover", [round(float(t["fill"]), 2) for t in TT], "%.0fs" % (time.time() - t0), flush=True)
    nm = norm(np.where(np.abs(nm).sum(-1, keepdims=True) > 0, nm, [0, 0, 1])); write(out, "card", rgb, al, nm)
    pk = p.piece[wood]; big = np.argsort(-p.size * p.keep)[:max(8, sp.get("limbs", 100) // 6)]
    keep0 = {}
    for lod, n in ((0, sp["wood"]), (1, sp["wood1"])):
        c = L[lod]; parts = [("cards", c["P"], c["N"], c["UV"], c["I"].ravel(), c["C"], c["U2"])]; sel = wood if lod == 0 else wood[np.isin(pk, big)]; ar = {m: p.area[sel[p.kind[sel] == m]].sum() for m in np.unique(p.kind[sel])}
        for m in ar:
            src = (p.P, p.N, p.U, p.T[sel[p.kind[sel] == m]]) if m != "trunk" or lod == 0 else keep0[m]; q = simplify(*src, int(n * (.62 if m == "trunk" else .38) if len(ar) > 1 else n), border=m == "trunk" and lod == 1, box=sp.get("box", 0) if m == "branch" else 0); keep0.setdefault(m, q); w_ = finish(p, q[0], norm(q[1]), q[2], q[3], np.zeros((len(q[0]), 4)), air, sp, False); parts.append((m, w_["P"], w_["N"], w_["UV"], w_["I"].ravel(), w_["C"], w_["U2"]))
        hm(f"{out}/lod{lod}.hm", parts, dict(lods=False, tangents=True, wood=1)); tr[lod] = [len(q[4]) // 3 for q in parts]; np.savez(f"{out}/lod{lod}.npz", names=np.array([q[0] for q in parts]), **{f"{k}{i}": np.asarray(q[j]) for i, q in enumerate(parts) for j, k in ((1, 'P'), (2, 'N'), (3, 'U'), (4, 'I'), (5, 'C'))})
    im = impostor(p, air, sp); write(out, "imp", im["rgb"], im["a"], im["n"]); json.dump(dict(name=name, twig=1, height=p.H, half=[float(x) for x in im["half"]], cy=float(im["cy"]), tris=tr, atlas=[W, H], mats=p.mats), open(f"{out}/info.json", "w")); print(name, "atlas", W, H, "tris", tr, "%.0fs" % (time.time() - t0), flush=True); return p, air

def look(name, p=None, az=(20, 110), res=560):
    """scan and both levels side by side, for the eye"""
    out = f"{S}/trees/out/{name}"; p = p or Plant(SPEC[name]); rows = []; sun = norm(np.array([.5, .7, .45])); a = cv2.cvtColor(cv2.imread(f"{out}/card_a.png", -1), cv2.COLOR_BGRA2RGBA); a[..., 3] = np.where(a[..., 3] > 110, 255, 0)
    def shot(t, R, sc): col, cov, n, _ = view(t, np.arange(len(t.T)), R, sc, (-res / 2 / sc, p.H * 1.04), res, res, ss=2); l = .35 + .65 * np.clip((n / np.maximum(cov, 1e-3)[..., None]) @ sun, 0, 1) * 1.6; c = col * l[..., None] * 3.2 + np.array([.45, .60, .80]) * (1 - cov[..., None]); return (np.clip(c, 0, 1) ** (1 / 2.2) * 255).astype(np.uint8)[..., ::-1]
    T = [p.tree]
    for l in (0, 1):
        z = np.load(f"{out}/lod{l}.npz"); tx = Textures(); X = [[], [], [], [], []]; o = 0
        for i, m in enumerate(z["names"]):
            tx.add(m, a if m == "cards" else np.dstack([(lambda q: cv2.cvtColor(q, cv2.COLOR_BGR2RGB))(cv2.imread(p.mats[m]["base"])), np.full((2048, 2048), 255, np.uint8)])); t = z[f"I{i}"].reshape(-1, 3); X[0].append(z[f"P{i}"]); X[1].append(z[f"N{i}"]); X[2].append(z[f"U{i}"]); X[3].append(t + o); X[4].append(np.full(len(t), tx.key[m])); o += len(z[f"P{i}"])
        X = [np.concatenate(x) for x in X]; T.append(Tree(X[0], X[1], X[2], X[3], X[4], None, tx.pack()))
    for z in az: e = np.radians(4); d = np.array([np.sin(np.radians(z)) * np.cos(e), np.sin(e), np.cos(np.radians(z)) * np.cos(e)]); up = norm(np.array([0, 1., 0]) - d * d[1]); R = np.stack([np.cross(up, d), up, d]); rows.append(np.hstack([shot(t, R, res / (p.H * 1.12) * .92) for t in T]))
    cv2.imwrite(f"{S}/shots/look_{name}.jpg", np.vstack(rows), [1, 90])

if __name__ == "__main__":
    for n in sys.argv[1:]: p, air = run(n); look(n, p)
