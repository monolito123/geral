"""Small modelling kit for the aircraft and the ship: lofts, lathes, tubes, bevelled boxes, aerofoils. Faces are counter-clockwise from outside."""
from common import *
def rot(ax, a):
    ax = np.asarray(ax, float); ax = ax / np.linalg.norm(ax); c, s = np.cos(a), np.sin(a); x, y, z = ax; return np.array([[c + x*x*(1-c), x*y*(1-c) - z*s, x*z*(1-c) + y*s], [y*x*(1-c) + z*s, c + y*y*(1-c), y*z*(1-c) - x*s], [z*x*(1-c) - y*s, z*y*(1-c) + x*s, c + z*z*(1-c)]])
@nb.njit(cache=True)
def _smooth(inv, T, F, A, cosa, nv):
    head = np.full(nv, -1, np.int64); nxt = np.zeros(T.size, np.int64); O = np.zeros((T.shape[0], 3, 3))
    for c in range(T.size): v = inv[T[c // 3, c % 3]]; nxt[c] = head[v]; head[v] = c
    for c in range(T.size):
        f = c // 3; k = head[inv[T[f, c % 3]]]
        while k >= 0:
            g = k // 3
            if F[f, 0] * F[g, 0] + F[f, 1] * F[g, 1] + F[f, 2] * F[g, 2] > cosa:
                for a in range(3): O[f, c % 3, a] += F[g, a] * A[g]
            k = nxt[k]
    return O
def smooth(P, T, deg):
    """corner normals from all faces around a point that lie within the angle; vertices are split where they differ"""
    P = np.asarray(P, float); T = np.asarray(T, np.int64).reshape(-1, 3); a = np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]]); A = np.linalg.norm(a, axis=1); k = A > 1e-10; T, a, A = T[k], a[k], A[k]; F = a / A[:, None]; _, inv = np.unique(np.round(P * 5000).astype(np.int64), axis=0, return_inverse=True); O = _smooth(inv.reshape(-1).astype(np.int64), T, F, A, np.cos(np.radians(deg)), len(P)); N = O.reshape(-1, 3); N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-12)
    Q = P[T.reshape(-1)]; key = np.concatenate([np.round(Q * 5000), np.round(N * 60)], 1).astype(np.int64); _, f, i = np.unique(key, axis=0, return_index=True, return_inverse=True); return Q[f], N[f], i.reshape(-1, 3)
class Kit:
    def __init__(s): s.parts = []; s.k = ((.8,) * 3, .5, 0); s.M = np.eye(4); s.mir = False
    def look(s, c, r=.5, kind=0): s.k = (tuple(np.broadcast_to(c, 3)), r, kind); return s
    def add(s, P, T, deg=35., orient=True, tag=""):
        P = np.asarray(P, float).reshape(-1, 3); T = np.asarray(T, np.int64).reshape(-1, 3)
        if orient:
            a = np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]]); c = P[T].mean(1); o = P[np.unique(T)].mean(0)
            if ((c - o) * a).sum() < 0: T = T[:, ::-1]
        for m in ([1, -1] if s.mir else [1]):
            Q = P @ s.M[:3, :3].T + s.M[:3, 3]; t = T if np.linalg.det(s.M[:3, :3]) > 0 else T[:, ::-1]
            if m < 0: Q = Q * [-1, 1, 1]; t = t[:, ::-1]
            p, n, t = smooth(Q, t, deg); s.parts.append(dict(P=p, N=n, T=t, k=s.k, tag=tag))
    def grid(s, S, close=False, caps=(False, False), deg=35., orient=True, tag=""):
        S = np.asarray(S, float); m, n = S.shape[:2]; P = S.reshape(-1, 3); q = []; N = n if close else n - 1
        for i in range(m - 1):
            for j in range(N): a, b = i * n + j, i * n + (j + 1) % n; q += [(a, a + n, b + n), (a, b + n, b)]
        P = list(P)
        for e, c in ((0, caps[0]), (m - 1, caps[1])):
            if c:
                o = len(P); P.append(S[e].mean(0))
                for j in range(N): a, b = e * n + j, e * n + (j + 1) % n; q.append((a, b, o) if e == 0 else (b, a, o))
        s.add(P, q, deg, orient, tag)
    def lathe(s, at, ax, prof, seg=20, deg=35., tag="", caps=True):
        """prof: (distance along the axis, radius)"""
        ax = np.asarray(ax, float); ax /= np.linalg.norm(ax); u = np.cross(ax, [0, 1, 0] if abs(ax[1]) < .9 else [1, 0, 0]); u /= np.linalg.norm(u); v = np.cross(ax, u); a = np.arange(seg) / seg * 2 * np.pi
        S = np.array([[np.asarray(at) + ax * d + (u * np.cos(t) + v * np.sin(t)) * max(r, 1e-4) for t in a] for d, r in prof]); s.grid(S, True, (caps and prof[0][1] > 1e-3, caps and prof[-1][1] > 1e-3), deg, tag=tag)
    def tube(s, pts, r, seg=8, caps=True, tag="", flat=1.):
        pts = np.asarray(pts, float); r = np.broadcast_to(r, len(pts)); d = np.gradient(pts, axis=0); d /= np.linalg.norm(d, axis=1, keepdims=True); u = np.cross(d[0], [0, 1, 0] if abs(d[0][1]) < .9 else [1, 0, 0]); S = []; a = np.arange(seg) / seg * 2 * np.pi
        for i in range(len(pts)): u = u - d[i] * (u @ d[i]); u /= np.linalg.norm(u); v = np.cross(d[i], u); S.append([pts[i] + (u * np.cos(t) + v * np.sin(t) * flat) * r[i] for t in a])
        s.grid(S, True, (caps, caps), 50., tag=tag)
    def box(s, c, h, R=np.eye(3), bev=0., tag="", taper=1.):
        """bevelled box; taper scales the top"""
        h = np.asarray(h, float); b = min(bev, *(h * .95)) if bev else 0
        if not b: ys = [(-1, 0.), (1, 0.)]
        else: ys = [(-1, b), (-1, 0.), (1, 0.), (1, b)]
        S = []
        for i, (sy, ins) in enumerate(ys):
            y = sy * (h[1] if (ins or not b) else h[1] - b); hx, hz = (h[0] - ins) * (taper if sy > 0 else 1), (h[2] - ins) * (taper if sy > 0 else 1); o = [(-hx + b, -hz), (hx - b, -hz), (hx, -hz + b), (hx, hz - b), (hx - b, hz), (-hx + b, hz), (-hx, hz - b), (-hx, -hz + b)] if b else [(-hx, -hz), (hx, -hz), (hx, hz), (-hx, hz)]; S.append([(x, y, z) for x, z in o])
        S = np.array(S) @ np.asarray(R).T + np.asarray(c, float); s.grid(S, True, (True, True), 46. if b else 20., tag=tag)
    def slab(s, poly, y0, y1, bev=0., deg=30., tag="", top=1.):
        """a flat outline (x, z) between two heights"""
        poly = np.asarray(poly, float); c = poly.mean(0); L = [(y0, 0.), (y1, 0.)] if not bev else [(y0, 0.), (y1 - bev, 0.), (y1, bev)]; S = []
        n = np.roll(poly, -1, 0) - np.roll(poly, 1, 0); n = np.stack([n[:, 1], -n[:, 0]], 1); n /= np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9); n *= np.sign(((poly - c) * n).sum())
        for y, i in L: q = poly - n * i; S.append(np.stack([q[:, 0], np.full(len(q), y), q[:, 1]], 1))
        s.grid(S, True, (False, False), deg, tag=tag); s.flat(S[-1], 1, tag); s.flat(S[0], -1, tag)
    def flat(s, ring, up=1, tag=""):
        """triangulates a simple polygon given as 3-d points lying near a horizontal plane"""
        import mapbox_earcut as me; ring = np.asarray(ring, float); t = me.triangulate_float64(ring[:, [0, 2]], np.array([len(ring)], np.uint32)).reshape(-1, 3).astype(np.int64); a = np.cross(ring[t[:, 1]] - ring[t[:, 0]], ring[t[:, 2]] - ring[t[:, 0]])[:, 1]; t = np.where((a * up > 0)[:, None], t, t[:, ::-1]); s.add(ring, t, 20., False, tag)
def naca(n=14, t=.12, m=.02, p=.4, te=.002):
    """closed outline from the trailing edge over the top to the nose and back below; x 0..1, y up"""
    x = .5 * (1 - np.cos(np.linspace(0, np.pi, n))); yt = 5 * t * (.2969 * np.sqrt(x) - .1260 * x - .3516 * x**2 + .2843 * x**3 - .1036 * x**4) + te * x; yc = np.where(x < p, m / p**2 * (2 * p * x - x * x), m / (1 - p)**2 * (1 - 2 * p + 2 * p * x - x * x)) if m else 0 * x
    return np.concatenate([np.stack([x, yc + yt], 1)[::-1], np.stack([x, yc - yt], 1)[1:]])
def curve(keys, z):
    """smooth interpolation of keyed rows (first column is the parameter)"""
    from scipy.interpolate import PchipInterpolator as I; k = np.array(keys, float); return np.stack([I(k[:, 0], k[:, i])(z) for i in range(1, k.shape[1])], 1)
def bake(parts, V, low=.25, exp=1.): return [(p["P"], p["N"], p["T"], p["k"][0], p["k"][1], p["k"][2], np.clip(V.ao(p["P"], p["N"], low), 0, 1) ** exp) for p in parts]
def solid(parts): o = np.cumsum([0] + [len(p["P"]) for p in parts]); return np.concatenate([p["P"] for p in parts]).astype(np.float64), np.concatenate([p["T"] + o[i] for i, p in enumerate(parts)])
def lod(baked, err, vis=None, drop=0):
    o = []
    for P, N, T, c, r, k, ao in baked:
        if vis is not None:
            t = T[vis_tris(vis, P, T) > drop]
            if not len(t): continue
        else: t = T
        p, n, t = compact(P, N, t); p, n, t = cut(p, n, t, err)
        if len(t): o.append((p, n, t, c, r, k, vis.ao(p, n) if vis is not None else np.ones(len(p))))
    return o
