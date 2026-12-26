"""bake_trees.py <species ...>  -> $TREES/out/<name>/{lod0,lod1}.glb, atlas PNGs and impostor frames.
Sources: Poly Haven "Pine Forest" (CC0) as decoded from the Babylon.js asset repository, and EZ-Tree (MIT) for broadleaf trees."""
import sys, os, json, base64, time, glob, numpy as np, cv2
S = os.environ.get("SCRATCH", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../build")); sys.path[:0] = [S, os.path.dirname(os.path.abspath(__file__))]
from glbx import G, hm, xf; from cards import *; import extra
from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components; import meshoptimizer as mo, ctypes as ct
_f = mo.simplifier.lib.meshopt_simplifyWithAttributes; _f.restype = ct.c_size_t; _f.argtypes = [ct.c_void_p, ct.c_void_p, ct.c_size_t, ct.c_void_p, ct.c_size_t, ct.c_size_t, ct.c_void_p, ct.c_size_t, ct.c_void_p, ct.c_size_t, ct.c_void_p, ct.c_size_t, ct.c_float, ct.c_uint, ct.c_void_p]
PNG = lambda k: sorted(glob.glob(f"{S}/pine/png/{k:02d}_*.png"))[0]
PHM = dict(pine_twig=(39, 38), fir_twig=(15, 14), pine_bark=(36, 35), fir_bark=(12, 11), pine_dead_branches=(36, 35), fir_dead_branches=(12, 11), fir_sapling_branches=(12, 11), pine_trunk_01=(18, 17), pine_trunk_02=(21, 20), pine_trunk_03=(64, 63), pine_trunk_04=(18, 17), fir_trunk_01=(21, 20), fir_trunk_03=(64, 63))
EZ = f"{S}/npmq/ez/package/src/lib/assets"

SPEC = dict(  # source, height, cards (count, px/m), far cards, wood triangles, atlas width, leaf tint
    pine_a=dict(ph=139, tint=(1.0, 1.25, .85), copies=3, thick=1.5, k0=110, p0=60, k1=26, p1=34, wood=900), pine_b=dict(ph=136, tint=(1.0, 1.25, .85), copies=3, thick=1.5, k0=95, p0=66, k1=22, p1=38, wood=800), pine_c=dict(ph=135, tint=(1.0, 1.25, .85), copies=3, thick=1.5, k0=100, p0=62, k1=24, p1=36, wood=850),
    fir_a=dict(ph=82, copies=4, tint=(.80, .95, .80), thick=1.5, k0=110, p0=66, k1=26, p1=38, wood=700), fir_s=dict(ph=157, regrow=(.12, .55, .50), copies=4, tint=(.80, .95, .80), thick=1.6, k0=54, p0=88, k1=14, p1=52, wood=160, W=1024, big=1), pine_s=dict(ph=154, tint=(1.0, 1.25, .85), copies=3, thick=1.6, k0=48, p0=84, k1=12, p1=50, wood=160, W=1024, big=1),
    oak=dict(ez="oak", split=(4, .52), h=14.5, bark="oak", leaf="oak", tint=(.62, .74, .50), k0=90, p0=62, k1=26, p1=34, wood=1000), ash=dict(ez="ash", split=(4, .50), h=16, bark="willow", leaf="ash", tint=(.60, .72, .46), k0=95, p0=56, k1=26, p1=32, wood=1100),
    aspen=dict(ez="aspen", split=(6, .42), h=13, bark="birch", leaf="aspen", tint=(.80, .84, .52), k0=70, p0=74, k1=20, p1=42, wood=700), bush=dict(ez="bush1", split=(3, .60), h=1.7, bark="oak", leaf="ash", tint=(.52, .62, .42), k0=20, p0=190, k1=6, p1=90, wood=60, W=1024, limbs=7),
    palm=dict(gen='palm', raw=1, wood=420), joshua=dict(gen='joshua', k0=44, p0=150, k1=14, p1=80, wood=700, W=1024, big=1, thick=1.4), saguaro=dict(gen='saguaro', wood=1500, W=1024, big=1),
    sage=dict(ez="bush3", h=1.0, bark="oak", leaf="pine", tint=(1.55, 1.35, 1.35), k0=18, p0=230, k1=6, p1=110, wood=40, W=1024, limbs=5))

def merge(parts):
    P, N, U, I, M = [], [], [], [], []; o = 0
    for m, p, n, u, i in parts: P.append(p); N.append(n); U.append(u); I.append(i.reshape(-1, 3) + o); M += [m] * (len(i) // 3); o += len(p)
    return np.concatenate(P), np.concatenate(N), np.concatenate(U), np.concatenate(I), np.array(M)

def split(p, n, u, i, k, sc, seed=5):
    """Every leaf cluster becomes k smaller ones, turned and tilted at random, so that single leaves come out at their real size."""
    g = np.random.default_rng(seed); V = p.reshape(-1, 4, 3); c = V.mean(1, keepdims=True); a = V - c; w = np.cross(a[:, 0], a[:, 1]); w /= np.maximum(np.linalg.norm(w, axis=1, keepdims=True), 1e-9); P = []; Nn = []
    for q in range(k):
        t = g.uniform(-np.pi, np.pi, (len(V), 1, 1)); b = np.cos(t) * a + np.sin(t) * np.cross(w[:, None], a); x = b[:, :1] / np.linalg.norm(b[:, :1], axis=2, keepdims=True); f = g.normal(0, .55, (len(V), 1, 1)); r = lambda v: v * np.cos(f) + np.cross(np.broadcast_to(x, v.shape), v) * np.sin(f) + x * (v * x).sum(2, keepdims=True) * (1 - np.cos(f))
        o = a[:, :1] * g.uniform(-.75, .75, (len(V), 1, 1)) + a[:, 1:2] * g.uniform(-.75, .75, (len(V), 1, 1)); P.append(c + o + r(b) * sc * g.uniform(.85, 1.2, (len(V), 1, 1))); Nn.append(r(n.reshape(-1, 4, 3)))
    I = i.reshape(-1, 6); I = np.concatenate([I + len(p) * q for q in range(k)]); return np.concatenate(P).reshape(-1, 3).astype(np.float32), np.concatenate(Nn).reshape(-1, 3).astype(np.float32), np.tile(u, (k, 1)), I.ravel()

def source(s):
    tx = Textures(); mats = {}
    if 'gen' in s:
        op = lambda a: np.dstack([a, np.full(a.shape[:2], 255, np.uint8)]); d = f"{S}/trees/out"; W = lambda n, a: (cv2.imwrite(f"{d}/{n}.png", cv2.cvtColor(a, cv2.COLOR_RGBA2BGRA if a.shape[2] == 4 else cv2.COLOR_RGB2BGR)), f"{d}/{n}.png")[1]
        if s['gen'] == 'palm': w, l, im = extra.one_palm(S); tx.add('bark', im['Palme'], (1.25, 1.2, 1.15)); tx.add('leaf', im['Palme_Blaetter'], (1.5, 1.9, 1.3)); mats = dict(bark=dict(base=W('palm_bark', cv2.resize(im['Palme'][..., :3], (512, 512), interpolation=cv2.INTER_AREA))), leaf=dict(base=W('palm_leaf', im['Palme_Blaetter'])))
        elif s['gen'] == 'joshua': w, l = extra.joshua(); b = cv2.cvtColor(cv2.imread(PNG(48)), cv2.COLOR_BGR2RGB); tx.add('bark', op(b), (1.3, 1.15, .95)); tx.add('leaf', op(extra.leaf_tex())); mats = dict(bark=dict(base=PNG(48), normal=PNG(47)))
        else: w = extra.saguaro(); l = (np.zeros((0, 3)), np.zeros((0, 3)), np.zeros((0, 2)), np.zeros((0, 3), int)); t_ = extra.saguaro_tex(); tx.add('bark', op(t_)); mats = dict(bark=dict(base=W('saguaro', t_)))
        P, N, U, T, mt = merge([('bark', w[0], w[1], w[2], w[3].ravel())] + ([('leaf', l[0], l[1], l[2], l[3].ravel())] if len(l[3]) else [])); mt = mt.astype('U24'); N = N / np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-6); return Tree(P, N, U, T.astype(np.int64), np.array([tx.key[m] for m in mt]), mt, tx.pack()), mt == 'leaf', mats
    if 'ph' in s:
        g = G(f"{S}/dec/pine.glb"); M = [w for w in g.world() if w[1] == s['ph']][0][2]; sc = np.linalg.norm(M[:3, 1]); parts = []
        for m, P, N, U, I in g.prim(s['ph']): m = m.replace('_PBR', '').split('.')[0]; parts.append((m, P * sc, N, U, I))
        P, N, U, T, mt = merge(parts); base = P[:, 1].min(); lowv = P[P[:, 1] < base + .8]; P = P - np.array([np.median(lowv[:, 0]), base + .12, np.median(lowv[:, 2])]); mt = mt.astype('U24')
        for m in np.unique(mt):
            b, n = PHM[m]; im = cv2.cvtColor(cv2.imread(PNG(b), cv2.IMREAD_UNCHANGED), cv2.COLOR_BGRA2RGBA if 'twig' in m else cv2.COLOR_BGR2RGB); im = np.dstack([im[..., :3], np.full(im.shape[:2], 255, np.uint8)]); tx.add(m, im, s.get('tint', (1, 1, 1)) if 'twig' in m else (1, 1, 1)); mats[m] = dict(base=PNG(b), normal=PNG(n))
        # the source thins its branches out: lay turned copies of the branch structure over each other (needles are cut to shape, so no alpha).
        # Copies skip the trunk and most bare stems, and heights with few needles get more of them.
        tw = np.char.find(mt.astype(str), 'twig') >= 0; tr = np.char.find(mt.astype(str), 'trunk') >= 0; wd = np.nonzero(~tw)[0]
        if not tr.any():
            q = np.round(P * 2000).astype(np.int64); inv = np.unique(q, axis=0, return_inverse=True)[1].ravel(); E = inv[T[wd]]; n = inv.max() + 1; c = connected_components(coo_matrix((np.ones(len(E) * 2), (np.r_[E[:, 0], E[:, 1]], np.r_[E[:, 1], E[:, 2]])), (n, n)), directed=False)[1][E[:, 0]]
            h = [np.ptp(P[T[wd[c == k]]].reshape(-1, 3)[:, 1]) for k in np.unique(c)]; tr[wd[c == np.unique(c)[int(np.argmax(h))]]] = True
        v = P[np.unique(T[tr])]; v = v[v[:, 1] < v[:, 1].min() + .06 * np.ptp(v[:, 1])]; P = P - np.array([v[:, 0].mean(), 0, v[:, 2].mean()])
        im = tx.d[tx.key[[m for m in np.unique(mt) if 'twig' in m][0]]]; W_ = tx.w[tx.key[[m for m in np.unique(mt) if 'twig' in m][0]]]; uc = U[T].mean(1) % 1; px = im[((uc[:, 1] * W_).astype(int) % W_) * W_ + (uc[:, 0] * W_).astype(int) % W_]; green = tw & (px[:, 1] > px[:, 0] * 1.05)
        # stems that lost their needles are dropped; a top without needles is regrown from a smaller copy of the healthy crown below it
        from scipy.spatial import cKDTree; cen = P[T].mean(1); keep = ~tw | green; st = np.nonzero(tw & ~green)[0]; keep[st] = cKDTree(cen[green]).query(cen[st], distance_upper_bound=.10 * max(P[:, 1].max() / 8, 1))[0] < 1e3; T, mt, tr, tw, green = T[keep], mt[keep], tr[keep], tw[keep], green[keep]
        if 'regrow' in s:
            a_, b_, y0 = s['regrow']; H_ = P[:, 1].max(); c = P[T].mean(1); src = (tw & (c[:, 1] > a_ * H_) & (c[:, 1] < b_ * H_)); XX = [(P, N, U, T, mt, tr, tw, green)]
            for k in range(3):
                u, i = np.unique(T[src], return_inverse=True); q = P[u].copy(); k_ = (1.02 - y0) / (b_ - a_); y2 = y0 * H_ + (q[:, 1] - a_ * H_) * k_; f = np.clip(1.03 - y2 / H_, .02, 1) / (1.03 - q[:, 1] / H_) * .95; th = k * 2.2 + .4; x, z = q[:, 0] * f, q[:, 2] * f; q = np.stack([x * np.cos(th) + z * np.sin(th), y2, z * np.cos(th) - x * np.sin(th)], 1); XX.append((q, N[u], U[u], i.reshape(-1, 3), mt[src], tr[src], tw[src], green[src]))
            o = np.cumsum([0] + [len(x[0]) for x in XX]); T = np.concatenate([x[3] + a for x, a in zip(XX, o)]); P, N, U = (np.concatenate([x[k] for x in XX]) for k in range(3)); mt, tr, tw, green = (np.concatenate([x[k] for x in XX]) for k in (4, 5, 6, 7))
        yc = P[T].mean(1); ar = np.linalg.norm(np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]]), axis=1) / 2; top = P[:, 1].max(); nb_ = 14; bn = np.clip((yc[:, 1] / top * nb_).astype(int), 0, nb_ - 1); rb = np.array([np.percentile(np.hypot(yc[(bn == k) & tw, 0], yc[(bn == k) & tw, 2]), 85) if ((bn == k) & tw).sum() > 20 else .1 for k in range(nb_)]); dn = np.bincount(bn[green], ar[green], nb_) / np.maximum(rb, .25) ** 1.6
        want = np.percentile(dn[dn > 0], 80) * s.get('copies', 1); cp = np.clip(want / np.maximum(dn, 1e-6), 1, s.get('copies', 1) * 3.0)[bn]; X = [(P, N, U, T, mt)]; rg = np.random.default_rng(5); K = int(np.ceil(cp.max()))
        for k in range(1, K):
            th = rg.uniform(0, 6.283) if k >= s['copies'] else 2 * np.pi * (k / s['copies'] + rg.uniform(-.06, .06)); R = np.array([[np.cos(th), 0, np.sin(th)], [0, 1, 0], [-np.sin(th), 0, np.cos(th)]]); r_ = rg.random(len(T)); sel = ~tr & (cp > k) & np.where(tw, green | (r_ < .3), k < 2); ax = np.stack([np.interp(P[:, 1], [0, top], [0, 0]), P[:, 1] * 0, P[:, 1] * 0], 1)
            u, i = np.unique(T[sel], return_inverse=True); q = P[u].copy(); q[:, 1] = q[:, 1] * (1 + rg.uniform(-.05, .03)); q[:, [0, 2]] *= rg.uniform(.80, 1.02); X.append((q @ R.T, N[u] @ R.T, U[u], i.reshape(-1, 3), mt[sel]))
        o = np.cumsum([0] + [len(x[0]) for x in X]); P, N, U = (np.concatenate([x[k] for x in X]) for k in range(3)); T = np.concatenate([x[3] + a for x, a in zip(X, o)]); mt = np.concatenate([x[4] for x in X])
        leaf = np.char.find(mt.astype(str), 'twig') >= 0
    else:
        j = json.load(open(f"{S}/eztrees/{s['ez']}.json")); f = lambda o, k, t, c: np.frombuffer(base64.b64decode(o[k]), t).reshape(-1, c) if c > 1 else np.frombuffer(base64.b64decode(o[k]), t); parts = []
        for m, o in (('bark', j['wood']), ('leaf', j['leaf'])):
            u = f(o, 'u', np.float32, 2).copy(); u[:, 1] = 1 - u[:, 1] if m == 'leaf' else u[:, 1]; parts.append((m, f(o, 'p', np.float32, 3).copy(), f(o, 'n', np.float32, 3).copy(), u, f(o, 'i', np.uint32, 1).astype(np.int64)))
        if 'split' in s: q = parts[1]; parts[1] = ('leaf',) + split(q[1], q[2], q[3], q[4], *s['split'])
        P, N, U, T, mt = merge(parts); k = s['h'] / P[:, 1].max(); P = P * k; P[:, 1] -= .1
        b = f"{EZ}/bark/{s['bark']}_color_1k.jpg"; tx.add('bark', np.dstack([cv2.cvtColor(cv2.imread(b), cv2.COLOR_BGR2RGB), np.full((1024, 1024), 255, np.uint8)]), (.75, .72, .68)); mats['bark'] = dict(base=b, normal=f"{EZ}/bark/{s['bark']}_normal_1k.jpg")
        l = cv2.cvtColor(cv2.imread(f"{EZ}/leaves/{s['leaf']}_color.png", cv2.IMREAD_UNCHANGED), cv2.COLOR_BGRA2RGBA); tx.add('leaf', l, s['tint']); leaf = mt == 'leaf'
    N = N / np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-6); tid = np.array([tx.key[m] for m in mt]); return Tree(P, N, U, T.astype(np.int64), tid, mt, tx.pack()), leaf, mats

def limbs(t, leaf):
    """radius of every wood component"""
    w = np.nonzero(~leaf)[0]; q = np.round(t.P * 2000).astype(np.int64); _, inv = np.unique(q, axis=0, return_inverse=True); inv = inv.ravel(); E = inv[t.T[w]]; n = inv.max() + 1
    c = connected_components(coo_matrix((np.ones(len(E) * 2), (np.r_[E[:, 0], E[:, 1]], np.r_[E[:, 1], E[:, 2]])), (n, n)), directed=False)[1][E[:, 0]]; r = np.zeros(len(w)); A = np.linalg.norm(np.cross(t.P[t.T[w, 1]] - t.P[t.T[w, 0]], t.P[t.T[w, 2]] - t.P[t.T[w, 0]]), axis=1) / 2
    order = np.argsort(c); cs, st = np.unique(c[order], return_index=True)
    for k, a in enumerate(st): 
        ix = order[a:st[k + 1] if k + 1 < len(st) else None]; v = t.P[t.T[w[ix]]].reshape(-1, 3); L = np.linalg.norm(v.max(0) - v.min(0)); r[ix] = A[ix].sum() / (2 * np.pi * max(L, 1e-3))
    return w, r, A

def simplify(P, N, U, T, target):
    u, inv = np.unique(T, return_inverse=True); I = inv.reshape(-1).astype(np.uint32); V = P[u].astype(np.float32).copy(order='C'); 
    if len(I) > target * 3:
        d = np.zeros_like(I); at = np.concatenate([N[u], U[u]], 1).astype(np.float32).copy(order='C'); wt = np.array([.05] * 3 + [.02] * 2, np.float32); k = _f(d.ctypes.data, I.ctypes.data, len(I), V.ctypes.data, len(V), 12, at.ctypes.data, 20, wt.ctypes.data, 5, None, target * 3, .5, 0, None); I = d[:k]
    f, i2 = np.unique(I, return_inverse=True); return V[f], N[u][f], U[u][f], i2.astype(np.int64)

srgb = lambda x: (np.clip(x, 0, 1) ** (1 / 2.2) * 255 + .5).astype(np.uint8)
def write(out, k, rgb, al, nm, half=True):
    cv2.imwrite(f"{out}/{k}_a.png", cv2.cvtColor(np.dstack([srgb(rgb), (np.clip(al, 0, 1) * 255 + .5).astype(np.uint8)]), cv2.COLOR_RGBA2BGRA))
    if nm is not None: n = ((nm * .5 + .5) * 255 + .5).astype(np.uint8); n = cv2.resize(n, None, fx=.5, fy=.5, interpolation=cv2.INTER_AREA) if half else n; cv2.imwrite(f"{out}/{k}_n.png", cv2.cvtColor(n, cv2.COLOR_RGB2BGR))

def raw_cards(t, fol, sky):
    u, i = np.unique(t.T[fol], return_inverse=True); P = t.P[u]; lo, hi = P.min(0), P.max(0); c = P.mean(0); N = P - (c - [0, 1.5, 0]); N /= np.linalg.norm(N, axis=1, keepdims=True); r = np.hypot(P[:, 0] - c[0], P[:, 2] - c[2]); C = np.stack([np.clip(.55 + .45 * r / r.max(), 0, 1), r / r.max(), np.zeros(len(P)), np.ones(len(P))], 1); return dict(P=P, N=N.astype(np.float32), UV=t.UV[u], I=i.reshape(-1, 3), C=C.astype(np.float32), sky=sky, tiles=0)

def run(name):
    t0 = time.time(); s = SPEC[name]; t, leaf, mats = source(s); W = s.get('W', 2048); w, r, A = limbs(t, leaf); out = f"{S}/trees/out/{name}"; os.makedirs(out, exist_ok=True); H = t.P[:, 1].max(); th = s.get('thick', 1.0); HH = 0
    if s.get('raw') or not leaf.any(): keep = np.ones(len(w), bool); fol = np.nonzero(leaf)[0]
    else: thr = max(.022 * H / 20, np.sort(np.unique(r))[-s['limbs']] if 'limbs' in s else 0); keep = r >= thr; keep |= np.char.find(t.kind[w].astype(str), 'trunk') >= 0; fol = np.concatenate([np.nonzero(leaf)[0], w[~keep]])
    wood = w[keep]; c0 = c1 = None; sky = occlusion(t, fol if len(fol) else wood)
    if s.get('raw'): c0 = raw_cards(t, fol, sky); c1 = raw_cards(t, fol, sky); im = cv2.imread(mats['leaf']['base'], cv2.IMREAD_UNCHANGED); cv2.imwrite(f"{out}/card_a.png", im)
    elif len(fol):
        c0 = bake_cards(t, fol, s['k0'], s['p0'], W, thick=th); c1 = bake_cards(t, fol, s['k1'], s['p1'], W, seed=2, nmax=5, thick=th); h0, h1 = c0['a'].shape[0], c1['a'].shape[0]; HH = int(np.ceil((h0 + h1) / 64) * 64); rgb = np.zeros((HH, W, 3), np.float32); al = np.zeros((HH, W), np.float32); nm = np.zeros((HH, W, 3), np.float32)
        for c, o in ((c0, 0), (c1, h0)): h = c['a'].shape[0]; rgb[o:o + h] = c['rgb']; al[o:o + h] = c['a']; nm[o:o + h] = c['n']; c['UV'][:, 1] = (c['UV'][:, 1] * h + o) / HH          # both sets share one atlas
        write(out, 'card', rgb, al, nm)
    tr = {}; rr = r[keep]
    for lod, c, wt in ((0, c0, s['wood']), (1, c1, max(s['wood'] // 9, 24))):
        parts = [('cards', c['P'], c['N'], c['UV'], c['I'].ravel(), c['C'])] if c else []; sel = wood if lod == 0 or c is None else wood[rr >= min(np.percentile(rr, 60), .06 * H / 20)]; ar = {m: np.sum(t.kind[sel] == m) for m in np.unique(t.kind[sel])}; tot = sum(ar.values())
        for m, n in ar.items():
            P, N, U, I = simplify(t.P, t.N, t.UV, t.T[sel[t.kind[sel] == m]], max(int(wt * max(n / tot, .3 if len(ar) > 1 else 1)), 12)); sk = np.clip(sky(P), 0, 1) if len(fol) else np.ones(len(P)); C = np.stack([np.clip(sk * 1.25 + .1, 0, 1), np.clip(np.linalg.norm(P[:, [0, 2]], axis=1) / 6, 0, 1), np.zeros(len(P)), np.zeros(len(P))], 1); parts.append((m, P, N, U, I, C))
        hm(f"{out}/lod{lod}.hm", parts); tr[lod] = [len(p[4]) // 3 for p in parts]; np.savez(f"{out}/lod{lod}.npz", names=np.array([p[0] for p in parts]), **{f"{k}{i}": np.asarray(p[j]) for i, p in enumerate(parts) for j, k in ((1, 'P'), (2, 'N'), (3, 'U'), (4, 'I'), (5, 'C'))})
    im = bake_impostor(t, np.arange(len(t.T)), sky=sky if len(fol) else None, thick=th * 1.15 if th > 1 else 1, **({'fw': 128, 'fh': 256} if W > 1024 or 'big' in s else {'fw': 64, 'fh': 64})); write(out, 'imp', im['rgb'], im['a'], im['n'])
    json.dump(dict(name=name, height=float(H), half=[float(x) for x in im['half']], cy=float(im['cy']), tris=tr, atlas=[W, HH], mats={k: v for k, v in mats.items() if k != 'leaf' and 'twig' not in k}), open(f"{out}/info.json", "w")); print(name, 'h %.1f' % H, 'atlas', W, HH, 'tris', tr, '%.0fs' % (time.time() - t0), flush=True)

CLUMPS = dict(spruce=dict(fir_a=5, fir_s=6, pine_b=1), pine=dict(pine_b=7, fir_a=2, pine_s=2), mixed=dict(elm=3, ash=1, pine_b=2, fir_a=2, aspen=1), broadleaf=dict(elm=6, ash=2, oak=1, aspen=1), aspens=dict(aspen=9, fir_s=2)); SCALE = dict(fir_s=1.45, pine_s=1.0, pine_b=1.15)
def clump(name, R=13.0):
    """a patch of forest as one far impostor, assembled from the finished level-0 trees"""
    t0 = time.time(); g = np.random.default_rng(abs(hash(name)) % 1000 if False else sum(map(ord, name))); tx = Textures(); parts = []; pts = []
    for sp, n in CLUMPS[name].items():
        z = np.load(f"{S}/trees/out/{sp}/lod0.npz"); info = json.load(open(f"{S}/trees/out/{sp}/info.json")); a = cv2.cvtColor(cv2.imread(f"{S}/trees/out/{sp}/card_a.png", -1), cv2.COLOR_BGRA2RGBA); a[..., 3] = np.where(a[..., 3] > 110, 255, 0); tx.add(sp, a)
        for m, v in info['mats'].items(): b = cv2.cvtColor(cv2.imread(v['base']), cv2.COLOR_BGR2RGB); tx.add(sp + '_' + m, np.dstack([b, np.full(b.shape[:2], 255, np.uint8)]))
        for _ in range(n):
            for _t in range(200):
                q = g.uniform(-R, R, 2)
                if np.hypot(*q) < R and all(np.hypot(*(q - o)) > 5.2 for o in pts): break
            pts.append(q); th = g.uniform(0, 6.28); k = g.uniform(.8, 1.12) * SCALE.get(sp, 1); M = np.array([[np.cos(th), 0, np.sin(th)], [0, 1, 0], [-np.sin(th), 0, np.cos(th)]])
            for i, m in enumerate(z['names']): parts.append((sp if m == 'cards' else sp + '_' + m, z[f'P{i}'] @ M.T * k + [q[0], 0, q[1]], z[f'N{i}'] @ M.T, z[f'U{i}'], z[f'I{i}']))
    P, N, U, T, mt = merge(parts); t = Tree(P, N, U, T.astype(np.int64), np.array([tx.key[m] for m in mt]), mt, tx.pack()); im = bake_impostor(t, np.arange(len(T)), sky=occlusion(t, np.arange(len(T)), cell=1.0), fw=128, fh=128, soft=.25); out = f"{S}/trees/out/clump_{name}"; os.makedirs(out, exist_ok=True); write(out, 'imp', im['rgb'], im['a'], im['n'])
    json.dump(dict(name=name, half=[float(x) for x in im['half']], cy=float(im['cy'])), open(f"{out}/info.json", "w")); print('clump', name, len(T), 'tris %.0fs' % (time.time() - t0), flush=True)
if __name__ == "__main__":
    for n in sys.argv[1:]: clump(n[6:]) if n.startswith('clump_') else run(n)
