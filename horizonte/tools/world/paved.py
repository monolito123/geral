"""paved.py: distance in metres (0..32 -> 0..255) to the nearest road centre line, 0 on runways, towns and city ground."""
import json, numba as nb; from common import *; from PIL import Image
DST = os.environ.get("DST", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../data/world")); W = json.load(open(f"{DST}/world.json"))
D = np.full((N, N), 32.0, np.float32)
@nb.njit(cache=True)
def seg(D, x0, z0, x1, z1):
    n = D.shape[0]; dx, dz = x1 - x0, z1 - z0; L = dx * dx + dz * dz + 1e-9
    for v in range(max(int((min(z0, z1) - 34) / 8 + 2048), 0), min(int((max(z0, z1) + 34) / 8 + 2049), n)):
        for u in range(max(int((min(x0, x1) - 34) / 8 + 2048), 0), min(int((max(x0, x1) + 34) / 8 + 2049), n)):
            x, z = (u - 2048) * 8.0, (v - 2048) * 8.0; t = min(max(((x - x0) * dx + (z - z0) * dz) / L, 0.0), 1.0); d = np.sqrt((x - x0 - t * dx) ** 2 + (z - z0 - t * dz) ** 2)
            if d < D[v, u]: D[v, u] = d
for r in W["roads"]:
    p = np.array(r["pts"], np.float64)
    for a, b in zip(p[:-1], p[1:]): seg(D, a[0], a[2], b[0], b[2])
vv, uu = np.mgrid[0:N, 0:N].astype(np.float32); X, Z = (uu - 2048) * 8, (vv - 2048) * 8
def box(x, z, hx, hz, deg=0.0):
    t = np.radians(deg); dx, dz = X - x, Z - z; al, ac = dx * np.sin(t) - dz * np.cos(t), dx * np.cos(t) + dz * np.sin(t); return np.hypot(np.maximum(np.abs(ac) - hx, 0), np.maximum(np.abs(al) - hz, 0))
c = W["city"]; D = np.minimum(D, box(c["x"], c["z"], c["hx"] - 6, c["hz"] - 6))
for a in W["airports"] + W["towns"]: D = np.where((D > 10.5) & (box(a["x"], a["z"], a["hw"] * 8 + 8, a["hl"] * 8 + 8, a["deg"]) <= 0), 10.5, D)          # mown grass
for a in W["airports"]:
    t = np.radians(a["deg"]); dx, dz = X - a["x"], Z - a["z"]; al, ac = dx * np.sin(t) - dz * np.cos(t), dx * np.cos(t) + dz * np.sin(t)
    for _, a0, a1, c0, c1 in a.get("strips", []): D = np.minimum(D, np.hypot(np.maximum(np.maximum(a0 - al, al - a1), 0), np.maximum(np.maximum(c0 - ac, ac - c1), 0)))
h = W.get("harbour")
if h: D = np.minimum(D, box((h["x0"] + h["x1"]) / 2, (h["z0"] + h["z1"]) / 2, (h["x1"] - h["x0"]) / 2, (h["z1"] - h["z0"]) / 2))
Image.fromarray(np.clip(D / 32 * 255 + .5, 0, 255).astype(np.uint8)).save(f"{DST}/paved.webp", lossless=True, quality=100, method=6); print("paved", os.path.getsize(f"{DST}/paved.webp") // 1024, "KB; within 5 m: %.2f km2" % ((D < 5).sum() * 64e-6))
