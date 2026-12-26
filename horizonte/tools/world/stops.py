"""stops.py: a road that simply stops gets a small turning place. Lists those ends in world.json ("stops": number of the road, 1 for its last point, 0 for its first)
and lowers the distance map (paved.webp) around them, so that no grass, stones or trees stand there. Run after finish.py; running it again changes nothing."""
import os, json, numpy as np; from PIL import Image
D = os.path.abspath(os.path.dirname(os.path.abspath(__file__)) + "/../../data/world"); W = json.load(open(f"{D}/world.json")); R = [np.array(r["pts"], np.float64)[:, [0, 2]] for r in W["roads"]]; c, br = W["city"], W["bridge"]
TURN = 7.0; HALF = 4.25          # radius of the place and half width of a road, as in src/roads.gd

def to_road(p, P):
    a, d = P[:-1], P[1:] - P[:-1]; t = np.clip(((p - a) * d).sum(1) / np.maximum((d * d).sum(1), 1e-9), 0, 1); return np.hypot(*(a + d * t[:, None] - p).T).min()

def to_strips(p):
    m = 1e9
    for a in W["airports"]:
        t = np.radians(a["deg"]); dx, dz = p[0] - a["x"], p[1] - a["z"]; al, ac = dx * np.sin(t) - dz * np.cos(t), dx * np.cos(t) + dz * np.sin(t)
        for _, a0, a1, c0, c1 in a.get("strips", []): m = min(m, np.hypot(max(a0 - al, al - a1, 0), max(c0 - ac, ac - c1, 0)))
    return m

stops = []
for i, P in enumerate(R):
    for last in (0, 1):
        p = P[-1 if last else 0]
        if abs(p[0] - c["x"]) < c["hx"] + 30 and abs(p[1] - c["z"]) < c["hz"] + 30: continue
        if abs(p[1] - br["z"]) < 30 and br["x0"] - 40 < p[0] < br["x1"] + 40: continue
        if min(to_road(p, Q) for k, Q in enumerate(R) if k != i) < 9.0 or to_strips(p) < 7.0: continue
        stops.append([i, last]); print(W["roads"][i]["name"], "last" if last else "first", np.round(p, 1))
W["stops"] = stops; json.dump(W, open(f"{D}/world.json", "w"), separators=(",", ":"))
m = np.array(Image.open(f"{D}/paved.webp").convert("L")).astype(np.float32); was = m.copy(); n = m.shape[0]
for i, last in stops:
    x, z = R[i][-1 if last else 0]; u, v = x / W["cell"] + n / 2, z / W["cell"] + n / 2; u0, v0 = int(u) - 5, int(v) - 5; vv, uu = np.mgrid[v0:v0 + 12, u0:u0 + 12]
    d = np.maximum(np.hypot(uu - u, vv - v) * W["cell"] - (TURN - HALF), 0) / 32 * 255; m[v0:v0 + 12, u0:u0 + 12] = np.minimum(m[v0:v0 + 12, u0:u0 + 12], np.round(d))
if (m != was).any(): Image.fromarray(np.clip(m, 0, 255).astype(np.uint8)).save(f"{D}/paved.webp", lossless=True, quality=100, method=6)
print(len(stops), "stops,", int((m != was).sum()), "cells changed")
