"""Reads the photo-scanned models of Poly Haven (glTF with separate buffer) into plain arrays."""
import json, os, numpy as np
CT = {5120: np.int8, 5121: np.uint8, 5122: np.int16, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}; NC = dict(SCALAR=1, VEC2=2, VEC3=3, VEC4=4, MAT4=16)

class Scan:
    def __init__(s, path):
        s.dir = os.path.dirname(path); s.j = json.load(open(path)); s.b = [np.memmap(os.path.join(s.dir, b["uri"]), np.uint8, "r") for b in s.j["buffers"]]
    def acc(s, i):
        a = s.j["accessors"][i]; v = s.j["bufferViews"][a["bufferView"]]; t = np.dtype(CT[a["componentType"]]); n = NC[a["type"]]; o = v.get("byteOffset", 0) + a.get("byteOffset", 0); st = v.get("byteStride", 0) or t.itemsize * n; b = s.b[v["buffer"]]
        r = np.ndarray((a["count"], n), t, b, o, (st, t.itemsize)); r = np.array(r)
        if a.get("normalized"): r = r.astype(np.float32) / np.iinfo(t).max
        return r[:, 0] if n == 1 else r
    def mat(s, i):
        """name and texture files of a material"""
        m = s.j["materials"][i]; p = m.get("pbrMetallicRoughness", {}); f = lambda t: os.path.join(s.dir, s.j["images"][s.j["textures"][t["index"]]["source"]]["uri"]) if t else None
        return dict(name=m["name"], diff=f(p.get("baseColorTexture")), arm=f(p.get("metallicRoughnessTexture")), nor=f(m.get("normalTexture")), mode=m.get("alphaMode", "OPAQUE"))
    def nodes(s):
        """[(node name, 4x4 matrix, mesh)] of everything in the scene"""
        out = []
        def go(i, M):
            n = s.j["nodes"][i]; L = np.eye(4)
            if "matrix" in n: L = np.array(n["matrix"], float).reshape(4, 4).T
            else:
                if "scale" in n: L = np.diag(list(n["scale"]) + [1.0]) @ L
                if "rotation" in n:
                    x, y, z, w = n["rotation"]; R = np.eye(4); R[:3, :3] = [[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)], [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]]; L = R @ L
                if "translation" in n: T = np.eye(4); T[:3, 3] = n["translation"]; L = T @ L
            W = M @ L
            if "mesh" in n: out.append((n.get("name", ""), W, n["mesh"]))
            for c in n.get("children", []): go(c, W)
        for r in s.j["scenes"][s.j.get("scene", 0)]["nodes"]: go(r, np.eye(4))
        return out
    def parts(s, want=None):
        """[(node name, material index, P, N, UV, T)] in world space, y up"""
        o = []
        for nm, M, m in s.nodes():
            if want and want not in nm: continue
            for p in s.j["meshes"][m]["primitives"]:
                a = p["attributes"]; P = s.acc(a["POSITION"]) @ M[:3, :3].T + M[:3, 3]; N = s.acc(a["NORMAL"]) @ np.linalg.inv(M[:3, :3]); N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9); U = s.acc(a["TEXCOORD_0"]) if "TEXCOORD_0" in a else np.zeros((len(P), 2), np.float32); T = s.acc(p["indices"]).astype(np.int64).reshape(-1, 3)
                o.append((nm, p.get("material", 0), P.astype(np.float32), N.astype(np.float32), U.astype(np.float32), T))
        return o

def place(P, grid=20000.0):
    """one number per place in space"""
    q = np.round(P * grid).astype(np.int64); q -= q.min(0); m = q.max(0) + 1; return np.unique(q[:, 0] * m[1] * m[2] + q[:, 1] * m[2] + q[:, 2], return_inverse=True)[1].ravel()

def single(P, T):
    """drops the inner copy of surfaces that are stored once for each side"""
    i = place(P, 1e5); n = int(i.max()) + 1; k = np.sort(i[T], 1); ok = (k[:, 0] != k[:, 1]) & (k[:, 1] != k[:, 2]); T, k = T[ok], k[ok]; _, a = np.unique(k[:, 0] * n + k[:, 1], return_inverse=True); f = np.unique(a.ravel() * n + k[:, 2], return_index=True)[1]
    if len(f) > .75 * len(T): return T
    T = T[np.sort(f)]; c = P.mean(0); v = np.einsum("ij,ij->i", P[T[:, 0]] - c, np.cross(P[T[:, 1]] - c, P[T[:, 2]] - c)).sum(); return T if v > 0 else T[:, [0, 2, 1]]

def islands(P, T, grid=20000.0):
    """connected pieces of a triangle soup: label per triangle"""
    from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components
    inv = place(P, grid); E = inv[T]; n = inv.max() + 1
    c = connected_components(coo_matrix((np.ones(len(E) * 2, np.int8), (np.r_[E[:, 0], E[:, 1]], np.r_[E[:, 1], E[:, 2]])), (n, n)), directed=False)[1][E[:, 0]]
    return np.unique(c, return_inverse=True)[1].ravel()
