"""Precomputed atmosphere tables (transmittance and multiple scattering, after Hillaire 2020), tileable cloud noise and terrain bounds."""
import numpy as np, os, cv2
from numba import njit, prange
from PIL import Image
R = os.path.dirname(os.path.abspath(__file__)); SKY = R + "/../../data/sky"; WLD = R + "/../../data/world"
Rg, Rt = 6360.0, 6460.0
RAY = np.array([5.802, 13.558, 33.1]) * 1e-3; MIE_S = 3.996e-3; MIE_E = 4.44e-3; OZO = np.array([0.650, 1.881, 0.085]) * 1e-3

@njit(cache=True)
def ext(h):
    dr = np.exp(-h / 8.0); dm = np.exp(-h / 1.2); do = max(0.0, 1 - abs(h - 25.0) / 15.0)
    return dr, dm, do
@njit(cache=True)
def tau(r, mu, RAY, MIE_E, OZO, n=80):
    d = -r * mu + np.sqrt(max(r * r * (mu * mu - 1) + 6460.0 ** 2, 0)); g = r * r * (mu * mu - 1) + 6360.0 ** 2
    if mu < 0 and g > 0: return np.array([1e3, 1e3, 1e3])
    s = np.zeros(3); dt = d / n
    for i in range(n):
        t = (i + .5) * dt; h = np.sqrt(r * r + t * t + 2 * r * t * mu) - 6360.0; dr, dm, do = ext(h); s += (RAY * dr + MIE_E * dm + OZO * do) * dt
    return s
TW, TH = 256, 64
def mu_of(u): x = u * 2 - 1; return np.sign(x) * x * x
@njit(parallel=True, cache=True)
def trans(TW, TH, RAY, MIE_E, OZO):
    o = np.zeros((TH, TW, 3), np.float32)
    for j in prange(TH):
        h = 100.0 * (j / (TH - 1)) ** 2
        for i in range(TW):
            x = i / (TW - 1) * 2 - 1; mu = np.sign(x) * x * x; o[j, i] = np.exp(-tau(6360.0 + max(h, 0.001), mu, RAY, MIE_E, OZO))
    return o
@njit(cache=True)
def tlook(T, h, mu):
    H, W = T.shape[:2]; y = np.sqrt(max(h, 0) / 100.0) * (H - 1); x = (np.sign(mu) * np.sqrt(abs(mu)) * .5 + .5) * (W - 1)
    y0 = min(int(y), H - 2); x0 = min(int(x), W - 2); fy = y - y0; fx = x - x0
    return (T[y0, x0] * (1 - fx) + T[y0, x0 + 1] * fx) * (1 - fy) + (T[y0 + 1, x0] * (1 - fx) + T[y0 + 1, x0 + 1] * fx) * fy
@njit(parallel=True, cache=True)
def multi(T, RAY, MIE_S, MIE_E, OZO, n=32):
    o = np.zeros((n, n, 3), np.float32); alb = 0.3
    for j in prange(n):
        h0 = max(100.0 * (j / (n - 1)) ** 2, 0.01); r0 = 6360.0 + h0
        for i in range(n):
            x = i / (n - 1) * 2 - 1; mus = np.sign(x) * x * x; sx, sy = np.sqrt(max(1 - mus * mus, 0)), mus
            L2 = np.zeros(3); F = np.zeros(3); K = 0
            for a in range(8):
                for b in range(8):
                    th = np.arccos(1 - 2 * (a + .5) / 8); ph = 2 * np.pi * (b + .5) / 8; dx, dy, dz = np.sin(th) * np.cos(ph), np.cos(th), np.sin(th) * np.sin(ph)
                    disc = r0 * r0 * (dy * dy - 1) + 6360.0 ** 2; hit = dy < 0 and disc > 0
                    dist = -r0 * dy - np.sqrt(disc) if hit else -r0 * dy + np.sqrt(max(r0 * r0 * (dy * dy - 1) + 6460.0 ** 2, 0))
                    st = 20; dt = dist / st; thr = np.ones(3); L = np.zeros(3); f = np.zeros(3)
                    for s in range(st):
                        t = (s + .5) * dt; px, py, pz = dx * t, r0 + dy * t, dz * t; r = np.sqrt(px * px + py * py + pz * pz); h = r - 6360.0
                        dr, dm, do = ext(h); sc = RAY * dr + MIE_S * dm; ex = RAY * dr + MIE_E * dm + OZO * do; m = (px * sx + py * sy) / r
                        tr = np.exp(-ex * dt); Ts = tlook(T, h, m); S = sc * Ts / (4 * np.pi)
                        L += thr * (S - S * tr) / np.maximum(ex, 1e-9); f += thr * (sc - sc * tr) / np.maximum(ex, 1e-9); thr = thr * tr
                    if hit:
                        px, py = dx * dist, r0 + dy * dist; m = (px * sx + py * sy) / 6360.0
                        L += thr * tlook(T, 0.0, m) * max(m, 0) * alb / np.pi
                    L2 += L; F += f; K += 1
            o[j, i] = (L2 / K) / (1 - np.minimum(F / K, 0.98))
    return o
T = trans(TW, TH, RAY, MIE_E, OZO); M = multi(T, RAY, MIE_S, MIE_E, OZO)
def half(a, f): np.dstack([a, np.ones(a.shape[:2], np.float32)]).astype(np.float16).tofile(f)
half(T, f"{SKY}/transmittance.bin"); half(M, f"{SKY}/multiscatter.bin"); print("T zenith", T[0, -1], "horizon", T[0, 128], "MS noon", M[0, -1])

# --- tileable cloud noise ------------------------------------------------
@njit(parallel=True, cache=True)
def worley(n, c, seed):
    np.random.seed(seed); P = np.zeros((c, c, c, 3))
    state = seed * 7919 + 13
    for z in range(c):
        for y in range(c):
            for x in range(c):
                for k in range(3):
                    state = (state * 1103515245 + 12345) % 2147483648; P[z, y, x, k] = state / 2147483648
    o = np.zeros((n, n, n), np.float32)
    for z in prange(n):
        for y in range(n):
            for x in range(n):
                fx, fy, fz = (x + .5) / n * c, (y + .5) / n * c, (z + .5) / n * c; ix, iy, iz = int(fx), int(fy), int(fz); m = 9.0
                for dz in range(-1, 2):
                    for dy in range(-1, 2):
                        for dx in range(-1, 2):
                            q = P[(iz + dz) % c, (iy + dy) % c, (ix + dx) % c]; a = ix + dx + q[0] - fx; b = iy + dy + q[1] - fy; e = iz + dz + q[2] - fz; m = min(m, a * a + b * b + e * e)
                o[z, y, x] = max(0.0, 1 - np.sqrt(m))
    return o
@njit(parallel=True, cache=True)
def perlin(n, c, seed):
    G = np.zeros((c, c, c, 3)); state = seed * 104729 + 7
    for z in range(c):
        for y in range(c):
            for x in range(c):
                v = np.zeros(3)
                for k in range(3):
                    state = (state * 1103515245 + 12345) % 2147483648; v[k] = state / 1073741824 - 1
                G[z, y, x] = v / max(np.sqrt((v * v).sum()), 1e-6)
    o = np.zeros((n, n, n), np.float32)
    for z in prange(n):
        for y in range(n):
            for x in range(n):
                fx, fy, fz = (x + .5) / n * c, (y + .5) / n * c, (z + .5) / n * c; ix, iy, iz = int(fx), int(fy), int(fz); ax, ay, az = fx - ix, fy - iy, fz - iz
                w = lambda t: t * t * t * (t * (t * 6 - 15) + 10)
                ux, uy, uz = w(ax), w(ay), w(az); s = 0.0
                for dz in range(2):
                    for dy in range(2):
                        for dx in range(2):
                            g = G[(iz + dz) % c, (iy + dy) % c, (ix + dx) % c]
                            s += (g[0] * (ax - dx) + g[1] * (ay - dy) + g[2] * (az - dz)) * (ux if dx else 1 - ux) * (uy if dy else 1 - uy) * (uz if dz else 1 - uz)
                o[z, y, x] = s
    return o
def nrm(a, lo=0.5, hi=99.5): p, q = np.percentile(a, [lo, hi]); return np.clip((a - p) / (q - p), 0, 1)
n = 128
pf = nrm(perlin(n, 4, 1) + .5 * perlin(n, 8, 2) + .25 * perlin(n, 16, 3) + .12 * perlin(n, 32, 4))
w1, w2, w3 = nrm(worley(n, 5, 5)), nrm(worley(n, 11, 6)), nrm(worley(n, 22, 7)); wf = w1 * .62 + w2 * .26 + w3 * .12
rem = lambda v, a, b, c, d: c + (v - a) / (b - a) * (d - c)
base = np.clip(rem(pf, wf - 1, 1.0, 0, 1), 0, 1); base = np.clip(rem(base, (1 - wf) * 0.42, 1.0, 0, 1), 0, 1); base = nrm(base, 0.2, 99.8)
def atlas(v, cols, f, q):
    m = v.shape[0]; rows = m // cols; a = np.zeros((rows * m, cols * m), np.uint8)
    for i in range(m): a[(i // cols) * m:(i // cols + 1) * m, (i % cols) * m:(i % cols + 1) * m] = (v[i] * 255 + .5).astype(np.uint8)
    Image.fromarray(a).save(f, quality=q, method=6)
atlas(base, 16, f"{SKY}/cloud_shape.webp", 90)
d = 32; det = nrm(worley(d, 4, 11) * .6 + worley(d, 8, 12) * .28 + worley(d, 16, 13) * .12); atlas(det, 8, f"{SKY}/cloud_detail.webp", 95)
# tileable weather map: R coverage, G cloud type / height
def tile2(seed, c, n=512, octs=5):
    rng = np.random.default_rng(seed); o = np.zeros((n, n), np.float32); amp = 1
    for _ in range(octs):
        g = rng.random((c, c)).astype(np.float32); g = np.pad(g, 2, mode="wrap"); s = n / c; xs = (np.arange(n, dtype=np.float32) + .5) / s - .5 + 2; mx, my = np.meshgrid(xs, xs)
        o += amp * cv2.remap(g, mx, my, cv2.INTER_CUBIC); amp *= .5; c *= 2
    return nrm(o)
Image.fromarray(np.dstack([(tile2(3, 5) * 255), (tile2(4, 4) * 255), (tile2(5, 9) * 255)]).astype(np.uint8)).save(f"{SKY}/weather.webp", quality=95, method=6)
# --- terrain bounds per 64 m leaf
h = np.asarray(Image.open(f"{WLD}/height.webp")).astype(np.int64); h = h[..., 0] + h[..., 1] * 256
p = np.pad(h, ((1, 2), (1, 2)), mode="edge"); mn = np.full((512, 512), 1 << 20, np.int64); mx = np.zeros((512, 512), np.int64)
for dy in range(-1, 10):
    for dx in range(-1, 10):
        a = p[1 + dy:, 1 + dx:][:4096:8, :4096:8][:512, :512]; a = np.pad(a, ((0, 512 - a.shape[0]), (0, 512 - a.shape[1])), mode="edge"); mn = np.minimum(mn, a); mx = np.maximum(mx, a)
np.stack([mn, mx], -1).astype(np.uint16).tofile(f"{WLD}/bounds.bin")
for f in sorted(os.listdir(SKY)): print(f, os.path.getsize(f"{SKY}/{f}") // 1024, "KB")
