"""Ground layers from photo scans of polyhaven.com (CC0): colour levelled for tiling, plus an 8-bit height map that carries the
relief of the scan's own normal map.   usage: polyhaven.py <dir> tex 1k Diffuse,Displacement,nor_gl <ids>; walls.py <models> <walls>; ground.py <dir> <walls>"""
import numpy as np, cv2, json, os, sys
from PIL import Image
S = sys.argv[1]; D = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../data/ground"); os.makedirs(D, exist_ok=True); n = 1024
def rd(i, m, mode="RGB"):
    f = next(f"{S}/{i}/{m}_1k.{e}" for e in ("jpg", "png") if os.path.exists(f"{S}/{i}/{m}_1k.{e}")); im = Image.open(f)
    if mode == "L": a = np.asarray(im).astype(np.float32); a = a[..., 0] if a.ndim > 2 else a; a = a / (65535 if a.max() > 255 else 255); return cv2.resize(a, (n, n), interpolation=cv2.INTER_AREA)
    return np.asarray(im.convert(mode).resize((n, n), Image.LANCZOS)).astype(np.float32) / 255
lin = lambda c: np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4); enc = lambda c: np.where(c <= .0031308, c * 12.92, 1.055 * np.maximum(c, 0) ** (1 / 2.4) - .055)
def blurw(a, s): r = int(s * 3) + 1; return cv2.GaussianBlur(np.pad(a, ((r, r), (r, r)) + ((0, 0),) * (a.ndim - 2), mode="wrap"), (0, 0), s)[r:-r, r:-r]
fy, fx = np.meshgrid(np.fft.fftfreq(n), np.fft.fftfreq(n), indexing="ij"); fr = np.hypot(fx, fy) * n
def integrate(nm):
    """height in pixels from an OpenGL normal map (x right, y up in the image) by solving Poisson's equation"""
    nz = np.maximum(nm[..., 2] * 2 - 1, .15); gx = -(nm[..., 0] * 2 - 1) / nz; gy = (nm[..., 1] * 2 - 1) / nz; gx -= gx.mean(); gy -= gy.mean()
    X, Y = np.fft.fft2(gx), np.fft.fft2(gy); k = (2 * np.pi) ** 2 * (fx ** 2 + fy ** 2); k[0, 0] = 1; H = (-2j * np.pi * fx * X - 2j * np.pi * fy * Y) / k; H[0, 0] = 0; return np.fft.ifft2(H * (1 - np.exp(-(fr / 3.0) ** 2))).real
def level(a, s, k):
    l = lin(a); m = blurw(l, s); return l * (l.mean((0, 1)) / np.maximum(m, 1e-3)) ** k
def fbm(seed, c, o=6, g=.5, ax=1):
    r = np.random.default_rng(seed); t = np.zeros((n, n), np.float32); a = 1.
    for _ in range(o):
        q = r.random((c, c * ax)).astype(np.float32); q = np.pad(q, 3, mode="wrap"); y = (np.arange(n, dtype=np.float32) + .5) * c / n - .5 + 3; x = (np.arange(n, dtype=np.float32) + .5) * c * ax / n - .5 + 3; mx, my = np.meshgrid(x, y); t += a * (cv2.remap(q, mx, my, cv2.INTER_CUBIC) - .5); a *= g; c *= 2
        if c * ax > n // 2: break
    return t
L = []
def add(name, tile, l, h, rough, tint=None, keep=.85, q=(78, 82), relief=1.0):
    """l: linear colour, h: height in pixels; relief: exaggeration of the slopes"""
    if tint is not None: l = l * (np.array(tint) / l.mean((0, 1))) ** keep
    lo, hi = np.percentile(h, [.15, 99.85]); h8 = np.clip((h - lo) / (hi - lo), 0, 1); i = len(L); alb = np.clip(enc(np.clip(l, 0, 1)), 0, 1)
    Image.fromarray((alb * 255 + .5).astype(np.uint8)).save(f"{D}/{i}_a.webp", quality=q[0], method=6); Image.fromarray((h8 * 255 + .5).astype(np.uint8)).save(f"{D}/{i}_h.webp", quality=q[1], method=6)
    L.append(dict(name=name, tile=tile, mean=[round(float(x), 4) for x in lin(alb).mean((0, 1))], bump=round(float((hi - lo) / n * relief), 5), rough=rough)); print(i, name, L[-1]["mean"], "relief %.0f px" % (hi - lo), os.path.getsize(f"{D}/{i}_a.webp") // 1024, os.path.getsize(f"{D}/{i}_h.webp") // 1024, "KB")
def scan(name, i, tile, rough, tint=None, keep=.85, s=80, k=.8, relief=1.0, turn=False, low=0.0, q=(78, 82)):
    l = level(rd(i, "diffuse"), s, k); h = integrate(rd(i, "nor_gl"))
    if low: d = rd(i, "displacement", "L"); d = blurw(d - blurw(d, 200), 3); h = h + d / d.std() * h.std() * low
    if turn: l = np.rot90(l).copy(); h = np.rot90(h).copy()
    add(name, tile, l, h, rough, tint, keep, q, relief)
def wall(name, f, tile, rough, tint, keep=.5, q=(80, 84)):
    """cliff tiles of walls.py: colour, depth in metres and the slopes as two extra pictures"""
    l = lin(np.asarray(Image.open(f"{sys.argv[2]}/{f}_a.png").convert("RGB")).astype(np.float32) / 255); z = np.load(f"{sys.argv[2]}/{f}_z.npy").astype(np.float32); i = len(L); px = tile / n
    add(name, tile, l, z / px, rough, tint, keep, q); lo, hi = np.percentile(z, [.15, 99.85]); L[-1]["depth"] = round(float(hi - lo), 3); z = blurw(z, .7); d = np.stack([np.roll(z, 1, 1) - np.roll(z, -1, 1), np.roll(z, 1, 0) - np.roll(z, -1, 0)], -1) / (2 * px); v = d / np.sqrt((d ** 2).sum(-1, keepdims=True) + 1)
    for k, c in enumerate("xy"): Image.fromarray(((v[..., k] * .5 + .5).clip(0, 1) * 255 + .5).astype(np.uint8)).save(f"{D}/{i}_{c}.webp", quality=84, method=6)
# close range
scan("grass", "leafy_grass", 2.3, .90, (.100, .118, .042), .9)
scan("forest_floor", "forest_leaves_02", 3.4, .93, (.105, .075, .034), .7, s=60, relief=1.2)
scan("cliff", "rock_boulder_dry", 3.6, .82, (.27, .262, .25), .8, s=60, low=.3)
scan("scree", "rocks_ground_01", 2.6, .86, (.205, .19, .168), .8, relief=1.15)
h = integrate(rd("snow_02", "nor_gl")); h = h - blurw(h, 30); h = np.tanh(h / (1.3 * h.std())) * 1.3 * h.std(); r = np.maximum(fbm(8, 6, 4, .5, 4), 0); r = r - blurw(r, 60); g = level(rd("snow_02", "diffuse"), 40, 1.0); g = g / g.mean((0, 1)); add("snow", 2.4, np.array([.85, .875, .915]) * (1 + (g - 1) * .5).clip(.8, 1.1), h * 1.6 + r / r.std() * 2.2, .62)      # the grain of the scan without its footprints, and fine ripples
scan("sand", "dense_sand", 2.2, .88, (.46, .355, .225), .95, s=30, k=1.0, relief=.7)
scan("red_soil", "dry_ground_rocks", 4.0, .90, (.36, .195, .098), .8, relief=1.1)
scan("red_rock", "cliff_side", 4.2, .84, (.33, .168, .090), .55, s=140, k=.6, low=.3)
scan("crag", "mossy_rock", 3.6, .86, (.135, .135, .085), .5, s=90)
scan("gravel", "gravel_ground_01", 2.6, .92, (.27, .225, .165), .7)
# the middle distance: aerial scans at their true size
scan("meadow_far", "aerial_grass_rock", 17.0, .92, (.110, .125, .046), .8, s=110, k=.6, relief=1.2)
scan("crag_far", "aerial_rocks_02", 50.0, .88, (.125, .125, .080), .5, s=140, k=.6, relief=1.3)
wall("wall", "wall", 48.0, .84, (.27, .262, .25))
scan("desert_far", "aerial_ground_rock", 22.0, .90, (.37, .21, .115), .85, s=110, k=.7, relief=1.5)
scan("dune", "aerial_beach_01", 26.0, .88, (.46, .355, .225), 1.0, s=60, k=1.0, relief=1.6)
scan("snow_far", "snow_field_aerial", 80.0, .62, (.80, .83, .87), 1.0, s=60, k=1.0)
wall("red_wall", "redwall", 48.0, .86, (.33, .168, .090))
json.dump(L, open(D + "/ground.json", "w"), indent=1)
