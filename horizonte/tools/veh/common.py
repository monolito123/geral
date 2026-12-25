"""Shared by the vehicle tools: reading glTF parts, decimation, baked sky occlusion, and output for tools/godot/meshes.gd.
Vertex format: COLOR.rgb sqrt(base colour), COLOR.a occlusion; UV (roughness, kind).
Kinds: 0 plain, 1 paint, 2 second paint, 3 metal, 4 headlight, 5 brake light, 6 indicator, 7 instruments, 8 rubber, 9 mirror, 10 leather, 11 dark glass, 12 panel lines."""
import sys, os, ctypes as ct, numpy as np, numba as nb; H = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, H + "/../veg"); from glbx import G, xf, hm
import meshoptimizer; from meshoptimizer import _loader  # noqa
_l = _loader.lib; _f = _l.meshopt_simplifyWithAttributes; _f.restype = ct.c_size_t; _f.argtypes = [ct.c_void_p, ct.c_void_p, ct.c_size_t, ct.c_void_p, ct.c_size_t, ct.c_size_t, ct.c_void_p, ct.c_size_t, ct.c_void_p, ct.c_size_t, ct.c_void_p, ct.c_size_t, ct.c_float, ct.c_uint, ct.POINTER(ct.c_float)]
def weld(P, N, T, p=1e-4, n=40):
    k = np.concatenate([np.round(P / p), np.round(N * n)], 1).astype(np.int64); _, f, inv = np.unique(k, axis=0, return_index=True, return_inverse=True); T = inv.reshape(-1)[T.reshape(-1, 3)]; ok = (T[:, 0] != T[:, 1]) & (T[:, 1] != T[:, 2]) & (T[:, 0] != T[:, 2]); return P[f], N[f], T[ok]
def compact(P, N, T):
    u, i = np.unique(T, return_inverse=True); return P[u], N[u], i.reshape(-1, 3)
def cut(P, N, T, err, target=0, wn=.5):
    """err in metres; keeps separate shells but drops those smaller than the error"""
    P, N, T = weld(P, N, T); 
    if len(T) < 5: return P, N, T
    I = T.reshape(-1).astype(np.uint32).copy(); V = P.astype(np.float32).copy(order="C"); A = N.astype(np.float32).copy(order="C"); w = np.array([wn * err * 6] * 3, np.float32); d = np.zeros_like(I); e = ct.c_float(0)
    k = _f(d.ctypes.data, I.ctypes.data, len(I), V.ctypes.data, len(V), 12, A.ctypes.data, 12, w.ctypes.data, 3, None, target * 3, err, 4 | 8, ct.byref(e)); return compact(P, N, d[:k].reshape(-1, 3).astype(np.int64))
def dirs(n=128): i = np.arange(n) + .5; y = 1 - 2 * i / n; a = np.pi * (1 + 5 ** .5) * i; r = np.sqrt(1 - y * y); return np.stack([r * np.cos(a), y, r * np.sin(a)], 1)
@nb.njit(cache=True)
def zfill(q, T, z):
    H, W = z.shape
    for k in range(len(T)):
        x0, y0, z0 = q[T[k, 0]]; x1, y1, z1 = q[T[k, 1]]; x2, y2, z2 = q[T[k, 2]]; D = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
        if abs(D) < 1e-9: continue
        for y in range(max(int(min(y0, y1, y2)), 0), min(int(max(y0, y1, y2)) + 2, H)):
            for x in range(max(int(min(x0, x1, x2)), 0), min(int(max(x0, x1, x2)) + 2, W)):
                a = ((x1 - x) * (y2 - y) - (x2 - x) * (y1 - y)) / D; b = ((x2 - x) * (y0 - y) - (x0 - x) * (y2 - y)) / D; c = 1 - a - b
                if a >= -.001 and b >= -.001 and c >= -.001:
                    v = a * z0 + b * z1 + c * z2
                    if v > z[y, x]: z[y, x] = v
class Vis:
    def __init__(s, P, T, res=420, ground=0., n=128):
        s.D = dirs(n); lo, hi = P.min(0), P.max(0); s.c = (lo + hi) / 2; s.r = np.linalg.norm(hi - lo) / 2 * 1.03; s.k = res / (2 * s.r); s.m = []; s.g = ground; s.px = 1 / s.k
        for d in s.D:
            u = np.cross([0, 1, .001], d); u /= np.linalg.norm(u); R = np.stack([u, np.cross(d, u), d]); q = (P - s.c) @ R.T; q[:, :2] = (q[:, :2] + s.r) * s.k; z = np.full((res, res), -1e9); zfill(q, T, z); s.m.append((R, z))
    def see(s, P, i, bias):
        R, z = s.m[i]; q = (P - s.c) @ R.T; x = np.clip(np.round((q[:, 0] + s.r) * s.k).astype(int), 0, z.shape[1] - 1); y = np.clip(np.round((q[:, 1] + s.r) * s.k).astype(int), 0, z.shape[0] - 1); return q[:, 2] + bias >= z[y, x]
    def ao(s, P, N, low=.25, two=False):
        """share of the sky seen; what looks at the ground counts for less, and the ground is darker below the body"""
        a = np.zeros(len(P)); b = np.zeros(len(P)); q = P + N * s.px * 1.6
        for i, d in enumerate(s.D):
            w = N @ d; w = np.abs(w) if two else np.maximum(w, 0); v = s.see(q, i, s.px * 1.2) * (1. if d[1] > 0 else low); a += w * v; b += w * (1 if d[1] > 0 else low)
        return a / np.maximum(b, 1e-6)
    def seen(s, P): 
        r = np.zeros(len(P), int)
        for i, d in enumerate(s.D):
            if d[1] > -.35: r += s.see(P, i, s.px * 1.5)
        return r
def vis_tris(V, P, T, pts=((1/3, 1/3), (.7, .15), (.15, .7), (.15, .15))):
    r = np.zeros(len(T), int)
    for a, b in pts: r = np.maximum(r, V.seen(P[T[:, 0]] * a + P[T[:, 1]] * b + P[T[:, 2]] * (1 - a - b)))
    return r
def join(parts):
    """parts: (P, N, T, colour, roughness, kind, ao) -> one surface"""
    P = np.concatenate([p[0] for p in parts]); N = np.concatenate([p[1] for p in parts]); C = np.concatenate([np.c_[np.tile(np.sqrt(np.clip(p[3], 0, 1)), (len(p[0]), 1)), p[6]] for p in parts]); U = np.concatenate([np.tile([p[4], p[5]], (len(p[0]), 1)) for p in parts]); o = np.cumsum([0] + [len(p[0]) for p in parts]); T = np.concatenate([p[2] + o[i] for i, p in enumerate(parts)]); return P, N, U, T, C
