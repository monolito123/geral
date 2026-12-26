"""Turns a heavy tree (100k+ triangles) into phone-ready levels of detail.

Every branch cluster is drawn orthographically onto two crossed cards that share the branch axis, with albedo, coverage, and
an object-space lighting normal. The whole tree is also drawn from 64 directions of the upper hemisphere for far impostors."""
import numpy as np, numba as nb, cv2

@nb.njit(cache=True, fastmath=True)
def raster(P, N, UV, T, tid, tex, tofs, tw, th, W, H, col, nrm, zb, two):
    """P: x,y in pixels, z towards the viewer. Writes linear colour, normal and depth; alpha test at 0.5."""
    for k in range(len(T)):
        a, b, c = T[k]; x0, y0, z0 = P[a]; x1, y1, z1 = P[b]; x2, y2, z2 = P[c]
        A = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
        if abs(A) < 1e-9: continue
        ix0 = max(int(np.floor(min(x0, x1, x2))), 0); ix1 = min(int(np.ceil(max(x0, x1, x2))), W - 1); iy0 = max(int(np.floor(min(y0, y1, y2))), 0); iy1 = min(int(np.ceil(max(y0, y1, y2))), H - 1)
        t = tid[k]; w = tw[t]; h = th[t]; o = tofs[t]
        for y in range(iy0, iy1 + 1):
            for x in range(ix0, ix1 + 1):
                px = x + .5; py = y + .5
                w1 = ((px - x0) * (y2 - y0) - (x2 - x0) * (py - y0)) / A; w2 = ((x1 - x0) * (py - y0) - (px - x0) * (y1 - y0)) / A; w0 = 1 - w1 - w2
                if w0 < -1e-5 or w1 < -1e-5 or w2 < -1e-5: continue
                z = w0 * z0 + w1 * z1 + w2 * z2
                if z <= zb[y, x]: continue
                u = w0 * UV[a, 0] + w1 * UV[b, 0] + w2 * UV[c, 0]; v = w0 * UV[a, 1] + w1 * UV[b, 1] + w2 * UV[c, 1]
                q = o + (int((v - np.floor(v)) * h) % h) * w + int((u - np.floor(u)) * w) % w
                if tex[q, 3] < .5: continue
                zb[y, x] = z; col[y, x, 0] = tex[q, 0]; col[y, x, 1] = tex[q, 1]; col[y, x, 2] = tex[q, 2]
                for j in range(N.shape[1]): nrm[y, x, j] = w0 * N[a, j] + w1 * N[b, j] + w2 * N[c, j]

class Textures:
    def __init__(s): s.d = []; s.o = []; s.w = []; s.h = []; s.n = 0; s.key = {}
    def add(s, name, rgba, tint=(1, 1, 1)):
        if name in s.key: return s.key[name]
        a = rgba.astype(np.float32) / 255; a[..., :3] = np.clip(a[..., :3] ** 2.2 * np.array(tint, np.float32), 0, 1); s.key[name] = len(s.o)
        s.o.append(s.n); s.w.append(a.shape[1]); s.h.append(a.shape[0]); s.d.append(a.reshape(-1, 4)); s.n += a.shape[0] * a.shape[1]; return s.key[name]
    def pack(s): return np.concatenate(s.d), np.array(s.o), np.array(s.w), np.array(s.h)

class Tree:
    """foliage and small wood go to cards; big wood stays geometry"""
    def __init__(s, P, N, UV, T, tid, kind, tex): s.P, s.N, s.UV, s.T, s.tid, s.kind, s.tex = P.astype(np.float32), N.astype(np.float32), UV.astype(np.float32), T, tid, kind, tex

def view(tree, tris, R, scale, org, W, H, ss=3, light=None):
    """R rows: right, up, towards viewer. Returns linear rgb (dilated), coverage, normal, all W x H."""
    V = tree.P @ R.T.astype(np.float32); Q = np.empty_like(V); Q[:, 0] = (V[:, 0] - org[0]) * scale * ss; Q[:, 1] = (org[1] - V[:, 1]) * scale * ss; Q[:, 2] = V[:, 2]
    col = np.zeros((H * ss, W * ss, 3), np.float32); nrm = np.zeros_like(col); zb = np.full((H * ss, W * ss), -1e9, np.float32); N = light if light is not None else tree.N
    raster(Q, N, tree.UV, tree.T[tris], tree.tid[tris], *tree.tex, W * ss, H * ss, col, nrm, zb, True)
    m = (zb > -1e8).astype(np.float32); f = lambda a: cv2.resize(a, (W, H), interpolation=cv2.INTER_AREA)
    cov = f(m); c = f(col * m[..., None]) ; n = f(nrm * m[..., None]); return c, cov, n, f(np.where(m > 0, zb, 0)[..., None] * 1.0)

def dilate(c, cov, it=9):
    """push-pull fill so that filtering never drags in black"""
    w = cov.astype(np.float32)[..., None]; lev = [(c.astype(np.float32), w)]
    for _ in range(it):
        a, b = lev[-1]
        if min(a.shape[:2]) <= 1: break
        s = (max(a.shape[1] // 2, 1), max(a.shape[0] // 2, 1)); A = cv2.resize(a, s, interpolation=cv2.INTER_AREA); B = cv2.resize(b, s, interpolation=cv2.INTER_AREA); lev.append((A.reshape(s[1], s[0], -1), B.reshape(s[1], s[0], 1)))
    a, b = lev[-1]; r = a / np.maximum(b, 1e-6)
    for a, b in lev[-2::-1]:
        u = cv2.resize(r, (a.shape[1], a.shape[0]), interpolation=cv2.INTER_LINEAR).reshape(a.shape); k = np.clip(b * 4, 0, 1); r = a / np.maximum(b, 1e-6) * k + u * (1 - k)
    return r

def hull(cov, thr=.06, nmax=6):
    """tight convex polygon around the covered pixels, with at most nmax corners, in 0..1 tile coordinates"""
    H, W = cov.shape; ys, xs = np.nonzero(cov > thr)
    if len(xs) < 4: return None
    p = np.concatenate([np.stack([xs + a, ys + b], 1) for a in (0, 1) for b in (0, 1)]).astype(np.int32); h = cv2.convexHull(p)[:, 0].astype(np.float64)
    while len(h) > nmax:
        best = None; n = len(h)
        for i in range(n):
            a, b, c, d = h[i - 1], h[i], h[(i + 1) % n], h[(i + 2) % n]; e, f = b - a, c - d; D = e[0] * f[1] - e[1] * f[0]
            if abs(D) < 1e-9: continue
            t = ((d - a)[0] * f[1] - (d - a)[1] * f[0]) / D; q = a + e * t
            if t < 1 or np.any(q < -.35 * np.array([W, H])) or np.any(q > 1.35 * np.array([W, H])): continue
            ar = abs((c - b)[0] * (q - b)[1] - (c - b)[1] * (q - b)[0]) / 2
            if best is None or ar < best[0]: best = (ar, i, q)
        if best is None: break
        i = best[1]; h[i] = best[2]; h = np.delete(h, (i + 1) % n, 0)
    q = np.array([0, 0, W, 0, W, H, 0, H], float).reshape(4, 2)
    if abs(cv2.contourArea(h.astype(np.float32))) > .97 * W * H or h.min() < 0 or np.any(h.max(0) > (W, H)): h = clip(h, W, H)
    return h / (W, H)

def clip(h, W, H):
    r = [tuple(x) for x in h]
    for ax, lim, sg in ((0, 0, 1), (0, W, -1), (1, 0, 1), (1, H, -1)):
        o = []
        for i in range(len(r)):
            a, b = np.array(r[i - 1]), np.array(r[i]); ia = (a[ax] - lim) * sg >= -1e-9; ib = (b[ax] - lim) * sg >= -1e-9
            if ia != ib: t = (lim - a[ax]) / (b[ax] - a[ax]); o.append(tuple(a + (b - a) * t))
            if ib: o.append(tuple(b))
        r = o
        if not r: break
    return np.array(r) if r else np.array([[0, 0], [W, 0], [W, H], [0, H]], float)

def kmeans(X, w, K, it=14, seed=1, most=60000):
    """centres from a sample when there are very many points"""
    from scipy.spatial import cKDTree; r = np.random.default_rng(seed); Y, v = X, w
    if len(X) > most: i = r.choice(len(X), most, p=w / w.sum()); Y, v = X[i], np.ones(most)
    C = [Y[r.choice(len(Y), p=v / v.sum())]]; d = ((Y - C[0]) ** 2).sum(1)
    for _ in range(K - 1): p = d * v; C.append(Y[r.choice(len(Y), p=p / p.sum())]); d = np.minimum(d, ((Y - C[-1]) ** 2).sum(1))
    C = np.array(C)
    for _ in range(it):
        L = cKDTree(C).query(Y)[1]; m = np.bincount(L, v, K); ok = m > 0
        for k in range(3): C[ok, k] = np.bincount(L, v * Y[:, k], K)[ok] / m[ok]
    return cKDTree(C).query(X)[1]

def occlusion(tree, fol, cell=.45):
    """sky visibility on a grid from the leaf area density"""
    c = tree.P[tree.T[fol]].mean(1); a = np.linalg.norm(np.cross(tree.P[tree.T[fol, 1]] - tree.P[tree.T[fol, 0]], tree.P[tree.T[fol, 2]] - tree.P[tree.T[fol, 0]]), axis=1) / 2
    lo = tree.P.min(0) - 1; n = np.ceil((tree.P.max(0) + 1 - lo) / cell).astype(int); g = np.zeros(n, np.float32); i = ((c - lo) / cell).astype(int); np.add.at(g, tuple(i.T), a); g = cv2.GaussianBlur(g.reshape(n[0], -1), (1, 3), 0).reshape(n) / cell ** 3 * .30
    def f(p):
        o = np.zeros(len(p)); W = 0
        for el in (12, 38, 66, 89):
            for az in range(0, 360, 45 if el < 80 else 360):
                d = np.array([np.cos(np.radians(el)) * np.cos(np.radians(az)), np.sin(np.radians(el)), np.cos(np.radians(el)) * np.sin(np.radians(az))]); t = np.zeros(len(p))
                for s in range(1, 22):
                    q = ((p + d * s * cell - lo) / cell).astype(int); ok = np.all((q >= 0) & (q < n), 1); t[ok] += g[tuple(q[ok].T)] * cell
                w = (.35 + .65 * np.sin(np.radians(el))) * (1 if el < 80 else 5); o += w * np.exp(-t); W += w
        return o / W
    return f

def pack(sz, W):
    """shelf packing; returns positions and the used height"""
    o = np.argsort([-s[1] for s in sz]); x = y = sh = 0; r = [None] * len(sz)
    for i in o:
        w, h = sz[i]
        if x + w > W: y += sh; x = sh = 0
        r[i] = (x, y); x += w; sh = max(sh, h)
    return r, y + sh

def crown_normal(tree, P, lo, hi, k):
    """lighting normal: mostly the shape of the crown, partly the leaf itself"""
    c = np.zeros(3); y0 = lo[1] + (hi[1] - lo[1]) * .35; d = P - np.array([0, 0, 0]); r = np.stack([P[:, 0], (P[:, 1] - y0) / max(hi[1] - y0, 1e-3) * (hi[0] - lo[0]) * .5 * 1.1, P[:, 2]], 1); r /= np.maximum(np.linalg.norm(r, axis=1, keepdims=True), 1e-6); r[:, 1] += .25; return r

def bake_cards(tree, fol, K, ppm, W, seed=1, nmax=6, one=False, soft=.62, thick=1.0):
    """returns dict(atlas rgb/alpha/normal, P, N, UV, I, C)"""
    c = tree.P[tree.T[fol]].mean(1); a = np.linalg.norm(np.cross(tree.P[tree.T[fol, 1]] - tree.P[tree.T[fol, 0]], tree.P[tree.T[fol, 2]] - tree.P[tree.T[fol, 0]]), axis=1) / 2 + 1e-6
    lo, hi = tree.P[tree.T[fol]].reshape(-1, 3).min(0), tree.P[tree.T[fol]].reshape(-1, 3).max(0)
    ang = np.stack([c[:, 0], c[:, 1] * 1.15, c[:, 2]], 1); L = kmeans(ang, a, K, seed=seed); sky = occlusion(tree, fol); rn = crown_normal(tree, tree.P, lo, hi, 0); cards = []
    for k in range(K):
        t = fol[L == k]
        if len(t) < 3: continue
        pts = c[L == k]; w = a[L == k]; m = np.average(pts, 0, w); X = (pts - m) * np.sqrt(w)[:, None]; ev, E = np.linalg.eigh(X.T @ X); e1, e2, e3 = E[:, 2], E[:, 1], E[:, 0]
        for n in ((e3,) if one else (e3, e2)):
            up = e1; ri = np.cross(up, n); R = np.stack([up, np.cross(n, up), n]); V = tree.P[np.unique(tree.T[t])] @ R.T; l, h = np.percentile(V[:, :2], .4, 0) - .02, np.percentile(V[:, :2], 99.6, 0) + .02; s = np.ceil((h - l) * ppm).astype(int) + 4
            zc = np.average(pts @ n, weights=w); cards.append((t, R, l, h, s, zc, m))
    pos, H = pack([tuple(c_[4]) for c_ in cards], W); H = int(np.ceil(H / 4) * 4); rgb = np.zeros((H, W, 3), np.float32); al = np.zeros((H, W), np.float32); nm = np.zeros((H, W, 3), np.float32); PP, UU, II, CC, NN = [], [], [], [], []; nv = 0
    for (t, R, l, h, s, zc, m), (x, y) in zip(cards, pos):
        col, cov, n, _ = view(tree, t, R, ppm, (l[0] - 2 / ppm, h[1] + 2 / ppm), s[0], s[1]); rgb[y:y + s[1], x:x + s[0]] = col; al[y:y + s[1], x:x + s[0]] = cov = 1 - (1 - cov) ** thick
        poly = hull(cov, nmax=nmax)
        if poly is None or len(poly) < 3: continue
        q = np.stack([(l[0] - 2 / ppm) + poly[:, 0] * s[0] / ppm, (h[1] + 2 / ppm) - poly[:, 1] * s[1] / ppm, np.full(len(poly), zc)], 1) @ R
        # lighting normals for the tile: smooth crown shape mixed with the leaf normal turned outwards
        g = np.stack(np.meshgrid((np.arange(s[0]) + .5) / ppm + l[0] - 2 / ppm, h[1] + 2 / ppm - (np.arange(s[1]) + .5) / ppm), -1); w3 = np.concatenate([g, np.full(g.shape[:2] + (1,), zc)], 2) @ R; cr = crown_normal(tree, w3.reshape(-1, 3), lo, hi, 0).reshape(w3.shape); nn = n / np.maximum(np.linalg.norm(n, axis=2, keepdims=True), 1e-5); nn *= np.sign((nn * cr).sum(2, keepdims=True) + 1e-6); z = cr * soft + nn * (1 - soft); nm[y:y + s[1], x:x + s[0]] = z * cov[..., None]
        PP.append(q); UU.append(np.stack([(x + poly[:, 0] * s[0]) / W, (y + poly[:, 1] * s[1]) / H], 1)); II += [[nv, nv + i, nv + i + 1] for i in range(1, len(poly) - 1)]; nv += len(poly)
        ao = sky(q * .8 + m * .2); rad = np.linalg.norm(q[:, [0, 2]], axis=1); CC.append(np.stack([ao, np.clip(rad / max(hi[0], hi[2], 1e-3), 0, 1), np.full(len(q), (m[0] * 3.1 + m[1] * 1.7 + m[2] * 2.3) % 1.0), np.ones(len(q))], 1)); NN.append(crown_normal(tree, q, lo, hi, 0))
    rgb = dilate(rgb, al); nm = dilate(nm, al); nm /= np.maximum(np.linalg.norm(nm, axis=2, keepdims=True), 1e-5); C = np.concatenate(CC); C[:, 0] = np.clip(C[:, 0] / np.percentile(C[:, 0], 96), 0, 1)
    N = np.concatenate(NN); N /= np.linalg.norm(N, axis=1, keepdims=True); return dict(rgb=rgb, a=al, n=nm, P=np.concatenate(PP).astype(np.float32), N=N.astype(np.float32), UV=np.concatenate(UU).astype(np.float32), I=np.array(II, np.int64), C=C.astype(np.float32), sky=sky, tiles=len(cards))

def octa(i, j, n):
    """direction of frame (i,j) in an n x n hemi-octahedral grid"""
    x, y = i / (n - 1) * 2 - 1, j / (n - 1) * 2 - 1; u, v = (x + y) / 2, (x - y) / 2; d = np.array([u, 1 - abs(u) - abs(v), v]); return d / np.linalg.norm(d)

def bake_impostor(tree, all_, n=8, fw=128, fh=256, sky=None, soft=.5, thick=1.0):
    """n x n frames; each covers a width of 2r and a height of 2r' around the centre of the bounding box"""
    lo, hi = tree.P[np.unique(tree.T[all_])].min(0), tree.P[np.unique(tree.T[all_])].max(0); c = np.array([0, (lo[1] + hi[1]) / 2, 0]); r = np.percentile(np.linalg.norm(tree.P[np.unique(tree.T[all_])][:, [0, 2]], axis=1), 99.8); hh = (hi[1] - lo[1]) / 2
    hv = np.sqrt(hh * hh + r * r) * 1.005; hw = r * 1.02; cr = crown_normal(tree, tree.P, lo, hi, 0); nn = tree.N * np.sign((tree.N * cr).sum(1, keepdims=True) + 1e-6); L = (cr * soft + nn * (1 - soft)).astype(np.float32)
    ao = np.ones(len(tree.P), np.float32)
    if sky is not None:
        u = np.unique(tree.T[all_]); q = np.round(tree.P[u] / .4).astype(int); _, f, b = np.unique(q, axis=0, return_index=True, return_inverse=True); s = sky(tree.P[u][f]); s = s / np.percentile(s, 96); ao[u] = np.clip(s, 0, 1)[b.ravel()]
    rgb = np.zeros((n * fh, n * fw, 3), np.float32); al = np.zeros((n * fh, n * fw), np.float32); nm = np.zeros_like(rgb); S = 2; LA = np.concatenate([L, ao[:, None]], 1).astype(np.float32)
    for j in range(n):
        for i in range(n):
            d = octa(i, j, n); up = np.array([0, 1., 0]) - d * d[1]
            if np.linalg.norm(up) < 1e-3: up = np.array([0, 0, -1.])
            up /= np.linalg.norm(up); ri = np.cross(up, d); R = np.stack([ri, up, d]); V = (tree.P - c) @ R.T.astype(np.float32); Q = np.empty_like(V); Q[:, 0] = (V[:, 0] / hw * .5 + .5) * fw * S; Q[:, 1] = (.5 - V[:, 1] / hv * .5) * fh * S; Q[:, 2] = V[:, 2]
            col = np.zeros((fh * S, fw * S, 3), np.float32); nr = np.zeros((fh * S, fw * S, 4), np.float32); zb = np.full((fh * S, fw * S), -1e9, np.float32)
            raster(Q.astype(np.float32), LA, tree.UV, tree.T[all_], tree.tid[all_], *tree.tex, fw * S, fh * S, col, nr, zb, True); a2 = nr[..., 3:]; nr = nr[..., :3]
            m = (zb > -1e8).astype(np.float32)[..., None]; g = lambda a: cv2.resize(a, (fw, fh), interpolation=cv2.INTER_AREA); s = np.s_[j * fh:(j + 1) * fh, i * fw:(i + 1) * fw]
            cv = g(m); co = g(col * a2 * m); no = g(nr * m); cv = cv.reshape(fh, fw); rgb[s] = dilate(co, cv); al[s] = 1 - (1 - cv) ** thick; nm[s] = dilate(no, cv)
    nm /= np.maximum(np.linalg.norm(nm, axis=2, keepdims=True), 1e-5); return dict(rgb=rgb, a=al, n=nm, half=(hw, hv), cy=c[1])
