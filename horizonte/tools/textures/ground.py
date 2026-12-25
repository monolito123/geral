"""Ground layers: photo scans levelled for tiling, plus an 8-bit height map (integrated from the normal map when none is supplied).
   usage: ground.py <dir with playcanvas/ and terrain3d/ checkouts, optionally polyhaven/> """
import numpy as np, cv2, json, os, sys
from PIL import Image
S = sys.argv[1]; D = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../data/ground"); os.makedirs(D, exist_ok=True)
PC = S + "/playcanvas/examples/assets/textures/"; T3 = S + "/terrain3d/project/demo/assets/textures/"
n = 1024
def rd(f, m="RGB"): return np.asarray(Image.open(f).convert(m).resize((n, n), Image.LANCZOS)).astype(np.float32) / 255
lin = lambda c: np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4); enc = lambda c: np.where(c <= .0031308, c * 12.92, 1.055 * np.maximum(c, 0) ** (1 / 2.4) - .055)
def blurw(a, s): r = int(s * 3) + 1; return cv2.GaussianBlur(np.pad(a, ((r, r), (r, r)) + ((0, 0),) * (a.ndim - 2), mode="wrap"), (0, 0), s)[r:-r, r:-r]
fy, fx = np.meshgrid(np.fft.fftfreq(n), np.fft.fftfreq(n), indexing="ij"); fr = np.hypot(fx, fy) * n
def integrate(nm, flipy=False):
    """height from an OpenGL normal map (x right, y up in the image) by solving Poisson's equation"""
    nz = np.maximum(nm[..., 2] * 2 - 1, .12); gx = -(nm[..., 0] * 2 - 1) / nz; gy = (nm[..., 1] * 2 - 1) / nz * (-1 if flipy else 1)
    X, Y = np.fft.fft2(gx), np.fft.fft2(gy); k = (2 * np.pi) ** 2 * (fx ** 2 + fy ** 2); k[0, 0] = 1
    H = (-2j * np.pi * fx * X - 2j * np.pi * fy * Y) / k; H[0, 0] = 0; return np.fft.ifft2(H * (1 - np.exp(-(fr / 3.0) ** 2))).real
def level(a, s=70, k=0.85):
    l = lin(a); m = blurw(l, s); return np.clip(enc(l * (l.mean((0, 1)) / np.maximum(m, 1e-3)) ** k), 0, 1)
def norm8(h, lo=.3, hi=99.7): p, q = np.percentile(h, [lo, hi]); return np.clip((h - p) / (q - p), 0, 1), float(q - p)
def fbm(seed, c, o=6, g=.5):
    r = np.random.default_rng(seed); t = np.zeros((n, n), np.float32); a = 1.
    for _ in range(o):
        q = r.random((c, c)).astype(np.float32); q = np.pad(q, 3, mode="wrap"); s = n / c; x = (np.arange(n, dtype=np.float32) + .5) / s - .5 + 3; mx, my = np.meshgrid(x, x); t += a * cv2.remap(q, mx, my, cv2.INTER_CUBIC); a *= g; c *= 2
        if c > n // 2: break
    return t
ph = lambda k: (rd(PC + f"terrain/{k}_diff_1k.jpg"), rd(PC + f"terrain/{k}_nor_1k.jpg"))
L = []
def add(name, alb, h, relief, rough, tint=None):
    if tint is not None: a = lin(alb); alb = np.clip(enc(a * (np.array(tint) / a.mean((0, 1))) ** .85), 0, 1)
    h8, _ = norm8(h); Image.fromarray((alb * 255 + .5).astype(np.uint8)).save(f"{D}/{len(L)}_a.webp", quality=84, method=6); Image.fromarray((h8 * 255 + .5).astype(np.uint8)).save(f"{D}/{len(L)}_h.webp", quality=90, method=6)
    L.append(dict(name=name, mean=[round(float(x), 4) for x in lin(alb).mean((0, 1))], relief=relief, rough=rough)); print(len(L) - 1, name, L[-1]["mean"], os.path.getsize(f"{D}/{len(L)-1}_a.webp") // 1024, os.path.getsize(f"{D}/{len(L)-1}_h.webp") // 1024, "KB")
def ta(k): im = np.asarray(Image.open(T3 + k + "_alb_ht.png").resize((n, n), Image.LANCZOS)).astype(np.float32) / 255; return im[..., :3], im[..., 3]
a, h = ta("ground037"); add("grass", level(a), h, 0.030, 0.88, (0.105, 0.125, 0.045))
a, m = ph("sparse_grass"); add("forest_floor", level(a), integrate(m), 0.030, 0.92, (0.072, 0.056, 0.032))
a, h = ta("rock023"); add("cliff", level(a), h, 0.075, 0.80)
a = rd(PC + "rocky_trail_diff_1k.jpg"); g = lin(a) @ np.array([.3, .6, .1]); h = blurw(g, 1.0) - blurw(g, 26); add("scree", level(a), h, 0.045, 0.86, (0.19, 0.175, 0.155))
h = fbm(3, 5, 7, .47) + .18 * np.abs(fbm(8, 40, 3) - 1); w = fbm(9, 256, 2); alb = np.stack([.90 + .02 * (w - .8), .925 + .02 * (w - .8), .955 + .016 * (w - .8)], -1).clip(0, 1); add("snow", alb, h, 0.050, 0.62)
a = rd(PC + "ground092c/color.webp"); h = rd(PC + "ground092c/height.webp", "L"); hs = blurw(h, 1.2); g = lin(a); g = g.mean((0, 1)) * (0.80 + 0.40 * norm8(hs)[0][..., None]) * (0.96 + .08 * fbm(5, 256, 2)[..., None] / 1.5); add("sand", np.clip(enc(g), 0, 1), hs, 0.032, 0.86, (0.44, 0.335, 0.205))
a = rd(PC + "rock_boulder_cracked_diff_1k.jpg"); g = lin(a) @ np.array([.3, .6, .1]); h = blurw(g, 1.2) - blurw(g, 40); add("red_soil", level(a), h, 0.034, 0.90, (0.36, 0.175, 0.085))
a, m = ph("rock_face_03"); add("red_rock", level(a), integrate(m), 0.080, 0.84, (0.33, 0.155, 0.080))
a = rd(PC + "terrain/aerial_rocks_02_diff_1k.jpg"); m = rd(PC + "terrain/aerial_rocks_02_nor_1k.jpg"); add("crag", level(a, 90, .6), integrate(m), 0.060, 0.86, (0.115, 0.115, 0.085))
json.dump(L, open(D + "/ground.json", "w"), indent=1)
