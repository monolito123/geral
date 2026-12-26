"""Reading the dumps of dump.gd and forward kinematics on numpy arrays."""
import json, numpy as np
def m34(a): M = np.eye(4); M[:3] = np.array(a, float).reshape(3, 4); return M
def qmat(q):
    x, y, z, w = np.moveaxis(np.asarray(q, float), -1, 0); return np.stack([np.stack([1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], -1), np.stack([2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)], -1), np.stack([2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)], -1)], -2)
def matq(M):
    M = np.asarray(M, float); t = np.stack([1 + M[..., 0, 0] - M[..., 1, 1] - M[..., 2, 2], 1 - M[..., 0, 0] + M[..., 1, 1] - M[..., 2, 2], 1 - M[..., 0, 0] - M[..., 1, 1] + M[..., 2, 2], 1 + M[..., 0, 0] + M[..., 1, 1] + M[..., 2, 2]], -1); k = t.argmax(-1); s = np.sqrt(np.maximum(np.take_along_axis(t, k[..., None], -1)[..., 0], 1e-12)) * 2; q = np.zeros(M.shape[:-2] + (4,)); a = M
    c = [np.stack([s / 4, (a[..., 0, 1] + a[..., 1, 0]) / s, (a[..., 0, 2] + a[..., 2, 0]) / s, (a[..., 2, 1] - a[..., 1, 2]) / s], -1), np.stack([(a[..., 0, 1] + a[..., 1, 0]) / s, s / 4, (a[..., 1, 2] + a[..., 2, 1]) / s, (a[..., 0, 2] - a[..., 2, 0]) / s], -1), np.stack([(a[..., 0, 2] + a[..., 2, 0]) / s, (a[..., 1, 2] + a[..., 2, 1]) / s, s / 4, (a[..., 1, 0] - a[..., 0, 1]) / s], -1), np.stack([(a[..., 2, 1] - a[..., 1, 2]) / s, (a[..., 0, 2] - a[..., 2, 0]) / s, (a[..., 1, 0] - a[..., 0, 1]) / s, s / 4], -1)]
    for i in range(4): q[k == i] = c[i][k == i]
    return q / np.linalg.norm(q, axis=-1, keepdims=True)
def slerp(a, b, t):
    d = (a * b).sum(-1, keepdims=True); b = np.where(d < 0, -b, b); q = a * (1 - t) + b * t; return q / np.linalg.norm(q, axis=-1, keepdims=True)
class Avatar:
    def __init__(s, f):
        h = json.load(open(f + ".json")); b = np.fromfile(f + ".bin", np.uint8); o = 0; s.names = [x["n"] for x in h["bones"]]; s.parent = [x["p"] for x in h["bones"]]; s.rest = np.stack([m34(x["rest"]) for x in h["bones"]]); s.ix = {n: i for i, n in enumerate(s.names)}; s.at = m34(h["at"]); s.surf = {}
        bb = np.array([x["b"] for x in h["binds"]]); s.inv = np.tile(np.eye(4), (len(s.names), 1, 1))
        for x in h["binds"]: s.inv[x["b"]] = m34(x["m"])
        for q in h["surfaces"]:
            nv, ni, w = q["nv"], q["ni"], q["w"]
            def g(t, n, c): nonlocal o; a = np.frombuffer(b[o:o + 4 * n * c].tobytes(), t).reshape(n, c) if c > 1 else np.frombuffer(b[o:o + 4 * n].tobytes(), t); o += 4 * n * c; return a
            P = g(np.float32, nv, 3); N = g(np.float32, nv, 3); U = g(np.float32, nv, 2); B = g(np.int32, nv, w); W = g(np.float32, nv, w); I = g(np.int32, ni, 1).reshape(-1, 3); s.surf[q["name"].split("_")[1]] = dict(P=P, N=N, U=U, B=bb[B], W=W, I=I)
        s.glob = s.fk(s.rest)
    def fk(s, L):
        G = np.zeros_like(L)
        for i, p in enumerate(s.parent): G[..., i, :, :] = L[..., i, :, :] if p < 0 else G[..., p, :, :] @ L[..., i, :, :]
        return G
class Clip:
    def __init__(s, f):
        h = json.load(open(f + ".json")); s.names = [x["n"] for x in h["bones"]]; s.parent = [x["p"] for x in h["bones"]]; s.ix = {n: i for i, n in enumerate(s.names)}; s.n = h["frames"]; a = np.fromfile(f + ".bin", np.float32).reshape(s.n, len(s.names), 7).astype(float); s.q = a[..., :4]; s.p = a[..., 4:]; s.rest = np.stack([m34(x["rest"]) for x in h["bones"]])
    def local(s): L = np.tile(np.eye(4), s.q.shape[:2] + (1, 1)); L[..., :3, :3] = qmat(s.q); L[..., :3, 3] = s.p; return L
    fk = Avatar.fk
