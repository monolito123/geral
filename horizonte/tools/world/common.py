"""Shared helpers for the world build. World grid: 4096 x 4096 cells of 8 m (32.768 km)."""
import numpy as np, cv2, os
N = 4096
CELL = 8.0
GEO = os.environ.get("GEO", "/tmp/horizonte-geo")
OUT = os.environ.get("WORLD_OUT", GEO + "/world")
os.makedirs(OUT, exist_ok=True)

def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)

def noise(seed, cells, octaves=5, gain=0.5, n=N):
    """fBm value noise in roughly -1..1, 'cells' features across the map at the first octave."""
    rng = np.random.default_rng(seed)
    out = np.zeros((n, n), np.float32); amp = 1.0; tot = 0.0; c = cells
    for _ in range(octaves):
        g = rng.random((int(c) + 3, int(c) + 3), np.float32) * 2 - 1
        s = n / c
        xs = (np.arange(n, dtype=np.float32) / s) + 1.0
        mx, my = np.meshgrid(xs, xs)
        out += amp * cv2.remap(g, mx, my, cv2.INTER_CUBIC, borderMode=cv2.BORDER_REFLECT)
        tot += amp; amp *= gain; c *= 2
        if c > n / 2: break
    return out / tot * 1.6

def poly_sdf(pts, n=N, warp=None):
    """Signed distance in cells, positive inside the polygon. Optional (du,dv) warp fields."""
    m = np.zeros((n, n), np.uint8)
    cv2.fillPoly(m, [np.asarray(pts, np.int32)], 1)
    d = cv2.distanceTransform(m, cv2.DIST_L2, 5) - cv2.distanceTransform(1 - m, cv2.DIST_L2, 5)
    if warp is not None:
        gx, gy = np.meshgrid(np.arange(n, dtype=np.float32), np.arange(n, dtype=np.float32))
        d = cv2.remap(d, gx + warp[0], gy + warp[1], cv2.INTER_LINEAR, borderMode=cv2.BORDER_REPLICATE)
    return d

def line_dist(pts, n=N):
    m = np.ones((n, n), np.uint8)
    cv2.polylines(m, [np.asarray(pts, np.int32)], False, 0, 1)
    return cv2.distanceTransform(m, cv2.DIST_L2, 5)

def blur(a, s):
    return cv2.GaussianBlur(a, (0, 0), s)

def hillshade(h, cell=CELL, light=(-0.62, -0.45, 0.64)):
    gy, gx = np.gradient(h, cell)
    n = np.stack([-gx, -gy, np.ones_like(h)], -1); n /= np.linalg.norm(n, axis=-1, keepdims=True)
    return np.clip(n @ np.array(light, np.float32), 0, 1)
