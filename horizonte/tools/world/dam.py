"""dam.py: puts country roads that would run at or below a lake's level on an embankment. Runs once: world.json remembers it."""
import json, os, numpy as np, cv2; from scipy.spatial import cKDTree
D = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../data/world"); W = json.load(open(f"{D}/world.json"))
if W.get("dams"): raise SystemExit("already done")
im = cv2.imread(f"{D}/height.webp", -1); q = im[..., 1].astype(np.int64) * 256 + im[..., 2]; h = q / 65535 * 2816 - 256; h0 = h.copy(); n = 0
def at(x, z): x, z = x / 8 + 2048, z / 8 + 2048; a, b = x.astype(int), z.astype(int); f, g = x - a, z - b; return (h[b, a] * (1 - f) + h[b, a + 1] * f) * (1 - g) + (h[b + 1, a] * (1 - f) + h[b + 1, a + 1] * f) * g
for r in W["roads"]:
    P = np.array(r["pts"], float); s = np.r_[0, np.cumsum(np.hypot(np.diff(P[:, 0]), np.diff(P[:, 2])))]; t = np.arange(0, s[-1], 3.0); X = np.stack([np.interp(t, s, P[:, k]) for k in (0, 1, 2)], 1); y = at(X[:, 0], X[:, 2])
    for l in W["lakes"]:
        near = (X[:, 0] > l["x0"] - 60) & (X[:, 0] < l["x1"] + 60) & (X[:, 2] > l["z0"] - 60) & (X[:, 2] < l["z1"] + 60); low = near & (y < l["level"] + 1.3)
        if not low.any(): continue
        want = l["level"] + 1.9; lo = t[low]; d = np.clip(np.maximum(lo.min() - 18 - t, t - lo.max() - 18), 0, None); c = want - 0.045 * d; Y = np.maximum(y, c)
        for _ in range(12): Y[1:-1] = np.maximum((Y[:-2] + 2 * Y[1:-1] + Y[2:]) / 4, y[1:-1])
        up = Y > y + 0.02; T = cKDTree(X[:, [0, 2]]); a = X[up]; u0, u1 = int(a[:, 0].min() / 8 + 2048) - 5, int(a[:, 0].max() / 8 + 2048) + 6; v0, v1 = int(a[:, 2].min() / 8 + 2048) - 5, int(a[:, 2].max() / 8 + 2048) + 6
        vv, uu = np.mgrid[v0:v1, u0:u1]; dist, i = T.query(np.stack([(uu - 2048) * 8.0, (vv - 2048) * 8.0], -1)); k = np.clip((dist - 10.5) / 16.0, 0, 1); k = k * k * (3 - 2 * k); tgt = (Y[i] - 0.05) * (1 - k) + (h[v0:v1, u0:u1] - 0.0) * k
        h[v0:v1, u0:u1] = np.where(up[i], np.maximum(h[v0:v1, u0:u1], tgt), h[v0:v1, u0:u1]); print(r["name"], "lake level", l["level"], "raised", int(up.sum()) * 3, "m, by up to %.2f m" % (Y - y).max()); n += 1
        for p in r["pts"]: j = T.query((p[0], p[2]))[1]; p[1] = round(max(p[1], float(Y[j])), 2) if up[j] else p[1]
c = np.abs(h - h0) > 1e-6; e = np.round((h[c] + 256) / 2816 * 65535).astype(np.int64); q[c] = e; im[..., 1] = q // 256; im[..., 2] = q % 256; print("cells", int(c.sum()), "max", float((h - h0).max()))
from PIL import Image; Image.fromarray(im[..., [2, 1, 0]][..., :3]).save(f"{D}/height.webp", lossless=True, quality=100, method=6); W["dams"] = n; json.dump(W, open(f"{D}/world.json", "w"), separators=(",", ":"))
