"""Two seamless 48 m tiles of cliff from photo-scanned cliffs of polyhaven.com (CC0): the scans are drawn from the front with their depth and
quilted together along the least visible seams.  usage: walls.py <folder with the models> <out folder> -> wall/redwall _a.png (colour), _z.npy (depth in metres)"""
import sys, os, json, numpy as np, cv2, numba as nb
M, O = sys.argv[1], sys.argv[2]; os.makedirs(O, exist_ok=True); SIZE, N = 48.0, 1024; PX = N / SIZE
lin = lambda c: np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4); enc = lambda c: np.where(c <= .0031308, c * 12.92, 1.055 * np.maximum(c, 0) ** (1 / 2.4) - .055)

def load(a):
    g = json.load(open(f"{M}/{a}/{a}.gltf")); B = [open(f"{M}/{a}/{b['uri']}", "rb").read() for b in g["buffers"]]; T = {5121: np.uint8, 5123: np.uint16, 5125: np.uint32, 5126: np.float32}; C = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}
    def acc(i):
        q = g["accessors"][i]; v = g["bufferViews"][q["bufferView"]]; o = v.get("byteOffset", 0) + q.get("byteOffset", 0); n = C[q["type"]]; t = T[q["componentType"]]; st = v.get("byteStride", 0)
        if st and st != n * np.dtype(t).itemsize: r = np.frombuffer(B[v["buffer"]], np.uint8, count=st * (q["count"] - 1) + n * np.dtype(t).itemsize, offset=o); return np.lib.stride_tricks.as_strided(r, (q["count"], n * np.dtype(t).itemsize), (st, 1)).copy().view(t).reshape(-1, n)
        return np.frombuffer(B[v["buffer"]], t, count=q["count"] * n, offset=o).reshape(-1, n)
    p = g["meshes"][0]["primitives"][0]; tx = g["textures"][g["materials"][p["material"]]["pbrMetallicRoughness"]["baseColorTexture"]["index"]]["source"]
    im = cv2.cvtColor(cv2.imread(f"{M}/{a}/{g['images'][tx]['uri']}"), cv2.COLOR_BGR2RGB); return acc(p["attributes"]["POSITION"]).astype(np.float64), acc(p["attributes"]["TEXCOORD_0"]).astype(np.float64), acc(p["indices"]).reshape(-1, 3).astype(np.int64), im

@nb.njit(cache=True, fastmath=True)
def raster(P, U, T, im, W, H, z, col):
    ih, iw = im.shape[0], im.shape[1]
    for t in range(len(T)):
        a, b, c = T[t]; x0, y0, x1, y1, x2, y2 = P[a, 0], P[a, 1], P[b, 0], P[b, 1], P[c, 0], P[c, 1]; ar = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)
        if abs(ar) < 1e-12: continue
        for y in range(max(int(np.floor(min(y0, y1, y2))), 0), min(int(np.ceil(max(y0, y1, y2))) + 1, H)):
            for x in range(max(int(np.floor(min(x0, x1, x2))), 0), min(int(np.ceil(max(x0, x1, x2))) + 1, W)):
                u = ((x1 - x) * (y2 - y) - (x2 - x) * (y1 - y)) / ar; v = ((x2 - x) * (y0 - y) - (x0 - x) * (y2 - y)) / ar; w = 1 - u - v
                if u < -.02 or v < -.02 or w < -.02: continue
                d = u * P[a, 2] + v * P[b, 2] + w * P[c, 2]
                if d > z[y, x]:
                    z[y, x] = d; s = (u * U[a, 0] + v * U[b, 0] + w * U[c, 0]) % 1.0; r = (u * U[a, 1] + v * U[b, 1] + w * U[c, 1]) % 1.0; q = im[min(int(r * ih), ih - 1), min(int(s * iw), iw - 1)]
                    for k in range(3): col[y, x, k] = q[k]

def strip(a, x0, x1, y0, y1, scale, turn=True, mean=(.27, .262, .25), low=9.0, keep=.8, green=.6, hue=.78):
    """front view of part of a scan (metres of the scan), enlarged by scale; the wall is stood upright first. rows from the top"""
    P, U, T, im = load(a); s = (P[:, 0] > x0) & (P[:, 0] < x1) & (P[:, 1] > y0) & (P[:, 1] < y1)
    if turn:                                       # lean of the wall: slope of z over y
        y, z = P[s, 1], P[s, 2]; k = np.polyfit(y, z, 1)[0]; an = np.arctan(k); c, d = np.cos(an), np.sin(an); my = (y0 + y1) / 2; yy = P[:, 1] - my; P[:, 1], P[:, 2] = c * yy + d * P[:, 2], -d * yy + c * P[:, 2]; h = (y1 - y0) / 2 / c; y0, y1 = -h, h; q = P[s, 1]; o = q.mean() ; y0 += o; y1 += o
    f = PX * scale * 2; W, H = int((x1 - x0) * f), int((y1 - y0) * f); Q = np.stack([(P[:, 0] - x0) * f, (y1 - P[:, 1]) * f, P[:, 2] * scale], 1); z = np.full((H, W), -1e9); col = np.zeros((H, W, 3), np.float32); raster(Q, U, T, im, W, H, z, col)
    hole = (z < -1e8).astype(np.uint8); print(a, W // 2, H // 2, "holes %.2f%%" % (hole.mean() * 100))
    if hole.any(): z = np.where(hole, 0, z); w = 1 - hole.astype(np.float64); zf = z.copy(); cf = col.copy(); r = 3.0
    while hole.any():                              # fill from the rim
        k = cv2.GaussianBlur(w, (0, 0), r); zb = cv2.GaussianBlur(z * w, (0, 0), r) / np.maximum(k, 1e-6); cb = cv2.GaussianBlur(col * w[..., None].astype(np.float32), (0, 0), r) / np.maximum(k, 1e-6)[..., None]; m = (hole > 0) & (k > 1e-3); zf[m] = zb[m]; cf[m] = cb[m]; z, col = zf.copy(), cf.astype(np.float32).copy(); hole[m] = 0; w = 1 - hole.astype(np.float64); r *= 1.5
    z = cv2.resize(z, (W // 2, H // 2), interpolation=cv2.INTER_AREA); l = lin(cv2.resize(col, (W // 2, H // 2), interpolation=cv2.INTER_AREA) / 255.0)
    b = lambda q, m: cv2.GaussianBlur(q, (0, 0), m * PX, borderType=cv2.BORDER_REFLECT); z = z - b(z, low); z -= z.mean()
    if green: g = np.clip((l[..., 1] - l[..., 0]) / (l.sum(-1) + 1e-4) * 9 + .35, 0, 1) * green; g = cv2.GaussianBlur(g, (0, 0), 1.0)[..., None]; y = l @ [.3, .6, .1]; l = l * (1 - g) + g * y[..., None] * np.array(mean) / np.dot(mean, [.3, .6, .1])
    y = l @ [.3, .6, .1]; l = l * ((y.mean() / np.maximum(b(y, 3.0), 1e-3)) ** keep)[..., None]; c = l / np.maximum(l @ [.3, .6, .1], 1e-4)[..., None]; c = c * (1 - hue) + hue * np.array(mean) / np.dot(mean, [.3, .6, .1])      # softer colour differences
    y = l @ [.3, .6, .1]; y = y / y.mean() * np.dot(mean, [.3, .6, .1]); return np.dstack([c * y[..., None], z]).astype(np.float32)

def cut(e):
    """least-cost path from top to bottom through e (rows x overlap): column per row"""
    h, w = e.shape; e = e + (e.mean() * 2 + .05) * np.abs(np.linspace(-1, 1, w))[None] ** 6; c = e.copy()      # not along the rim
    for i in range(1, h): p = np.pad(c[i - 1], 1, constant_values=1e9); c[i] += np.minimum(np.minimum(p[:-2], p[1:-1]), p[2:])
    r = np.zeros(h, int); r[-1] = c[-1].argmin()
    for i in range(h - 2, -1, -1): a = max(r[i + 1] - 1, 0); r[i] = a + c[i, a:min(r[i + 1] + 2, w)].argmin()
    return r

def quilt(src, cols, rows, ov, seed, tries=90):
    rng = np.random.default_rng(seed); sx, sy = N // cols, -(-N // rows); out = np.zeros((N, N, 4), np.float32); have = np.zeros((N, N), bool); W, H = sx + ov, sy + ov; wt = np.array([3.2, 3.2, 3.2, .22]); src = src + [s[:, ::-1] for s in src]; last = []
    for j in range(rows):
        y0 = j * N // rows; off = int(rng.integers(0, sx))
        for i in range(cols):
            x0 = i * sx + off; yy = (np.arange(H) + y0) % N; xx = (np.arange(W) + x0) % N; old = out[np.ix_(yy, xx)]; kn = have[np.ix_(yy, xx)]; best = None
            for t in range(tries):
                k = int(rng.integers(len(src))); s = src[k]
                if s.shape[0] < H or s.shape[1] < W: continue
                a, b = int(rng.integers(s.shape[0] - H + 1)), int(rng.integers(s.shape[1] - W + 1)); q = s[a:a + H, b:b + W]; d = 0.0
                if kn.any(): e = (((q - old)[kn] * wt) ** 2).sum(-1); d = float(e.mean())
                pen = sum(1.5 for l in last[-5:] if l[0] % (len(src) // 2) == k % (len(src) // 2) and abs(l[1] - a) < H * .5 and abs((l[2] if l[0] == k else s.shape[1] - W - l[2]) - b) < W * .6)
                if best is None or d + pen < best[0]: best = (d + pen, k, a, b)
            _, k, a, b = best; last.append((k, a, b)); q = src[k][a:a + H, b:b + W]; e = ((q - old) * wt) ** 2; e = e.sum(-1); m = np.ones((H, W), np.float32)
            if kn[H // 2, :ov].all(): r = cut(np.where(kn[:, :ov], e[:, :ov], .0)); m *= (np.arange(W)[None] >= r[:, None]) | ~kn
            if kn[H // 2, -ov:].all(): r = cut(np.where(kn[:, -ov:], e[:, -ov:], .0)) + W - ov; m *= (np.arange(W)[None] < r[:, None]) | ~kn
            if kn[:ov, W // 2].all(): r = cut(np.where(kn[:ov], e[:ov], .0).T); m *= ((np.arange(H)[None] >= r[:, None]) | ~kn.T).T
            if kn[-ov:, W // 2].all(): r = cut(np.where(kn[-ov:], e[-ov:], .0).T) + H - ov; m *= ((np.arange(H)[None] < r[:, None]) | ~kn.T).T
            f = np.maximum(cv2.GaussianBlur(m, (0, 0), 2.2), ~kn); fz = np.maximum(cv2.GaussianBlur(m, (0, 0), 6.0), ~kn); n = old.copy(); n[..., :3] = old[..., :3] * (1 - f[..., None]) + q[..., :3] * f[..., None]; n[..., 3] = old[..., 3] * (1 - fz) + q[..., 3] * fz; out[np.ix_(yy, xx)] = n; have[np.ix_(yy, xx)] = True
    print("covered", have.mean()); return out

def show(f, t):
    z = t[..., 3]; gy, gx = np.gradient(z * PX); n = np.dstack([-gx, gy, np.ones_like(z)]); n /= np.linalg.norm(n, axis=-1, keepdims=True); s = np.clip(n @ (np.array([.5, .6, .62]) / np.linalg.norm([.5, .6, .62])), 0, 1); c = enc(np.clip(t[..., :3] * (.25 + 1.2 * s[..., None]), 0, 1)); cv2.imwrite(f, (np.tile(c, (1, 2, 1))[..., ::-1] * 255).astype(np.uint8), [1, 88])

if __name__ == "__main__":
    G = [strip("coastal_cliff_02", -16, 20, .9, 8.7, 1.62, hue=.9), strip("coastal_cliff_01", 6, 46, 1.6, 8.9, 1.72, hue=.9), strip("coastal_cliff_02", -3, 20, 1.2, 8.6, 1.9, hue=.9), strip("coastal_cliff_04", -46, -13, .9, 8.8, 1.62, hue=.9), strip("coastal_cliff_02", -16, 20, .9, 8.7, 1.62, hue=.9)]
    R = [strip("namaqualand_cliff_02", -7.4, 6.4, .4, 5.9, 2.3, mean=(.33, .168, .09)), strip("namaqualand_cliff_02", -3, 9, 1.6, 6.4, 2.6, mean=(.33, .168, .09)), strip("namaqualand_cliff_02", -7.4, 4, .4, 5.0, 2.9, mean=(.33, .168, .09)), strip("coastal_cliff_02", -16, 20, .9, 8.7, 1.62, mean=(.33, .168, .09))]
    for n, s, sd in (("wall", G, 5), ("redwall", R, 9)):
        t = quilt(s, 4, 5, 56, sd); cv2.imwrite(f"{O}/{n}_a.png", cv2.cvtColor((enc(np.clip(t[..., :3], 0, 1)) * 255 + .5).astype(np.uint8), cv2.COLOR_RGB2BGR)); np.save(f"{O}/{n}_z.npy", t[..., 3]); show(f"{O}/{n}_view.jpg", t); print(n, "depth", np.percentile(t[..., 3], [.2, 50, 99.8]).round(2), "mean", t[..., :3].mean((0, 1)).round(3))
