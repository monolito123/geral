"""reroute.py: leads the roads around the runways (the grading in roads.py knew only the airfield pads, which are level, so no earthworks are needed).
Runs once: world.json remembers it. Afterwards run paved.py and city/green.py again."""
import json, os, numpy as np, cv2; D = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../data/world"); W = json.load(open(f"{D}/world.json"))
if W.get("rerouted"): raise SystemExit("already done")
i = cv2.imread(f"{D}/height.webp", -1); h = (i[..., 1].astype(np.int64) * 256 + i[..., 2]) / 65535 * 2816 - 256
def at(x, z): x, z = x / 8 + 2048, z / 8 + 2048; a, b = int(x), int(z); f, g = x - a, z - b; return (h[b, a] * (1 - f) + h[b, a + 1] * f) * (1 - g) + (h[b + 1, a] * (1 - f) + h[b + 1, a + 1] * f) * g
def spline(P, step=12.):
    P = np.array(P, float); o = []; Q = np.vstack([2 * P[0] - P[1], P, 2 * P[-1] - P[-2]])
    for k in range(1, len(Q) - 2):
        a, b, c, d = Q[k - 1:k + 3]; n = max(int(np.hypot(*(c - b)) / step), 1)
        # centripetal Catmull-Rom, so that corners do not overshoot
        t0 = 0; t1 = t0 + np.hypot(*(b - a)) ** .5; t2 = t1 + np.hypot(*(c - b)) ** .5; t3 = t2 + np.hypot(*(d - c)) ** .5
        for t in np.linspace(t1, t2, n, endpoint=False):
            A1 = (t1 - t) / (t1 - t0) * a + (t - t0) / (t1 - t0) * b; A2 = (t2 - t) / (t2 - t1) * b + (t - t1) / (t2 - t1) * c; A3 = (t3 - t) / (t3 - t2) * c + (t - t2) / (t3 - t2) * d
            B1 = (t2 - t) / (t2 - t0) * A1 + (t - t0) / (t2 - t0) * A2; B2 = (t3 - t) / (t3 - t1) * A2 + (t - t1) / (t3 - t1) * A3; o.append((t2 - t) / (t2 - t1) * B1 + (t - t1) / (t2 - t1) * B2)
    return np.array(o + [P[-1]])
A = {a["name"]: a for a in W["airports"]}; new = []
for road, ap, local, keep in [("cityE-dtown", "city", [(768, -256), (800, -243), (860, -238), (1290, -238), (1362, -222), (1396, -170), (1400, -90), (1400, 90), (1396, 170), (1362, 222), (1290, 238), (210, 238), (120, 242)], 76),
                        ("dtown-deast", "desert", [(-705, 146), (-670, 128), (-600, 119), (-500, 118), (260, 118), (320, 122)], 59), ("gair-pass_", "glacier", [(-258, 0), (-225, 10), (-170, 36), (-110, 51), (-40, 54), (460, 54), (540, 50)], 72)]:
    a = A[ap]; t = np.radians(a["deg"]); r = next(r for r in W["roads"] if r["name"] == road); L = [(a["x"] + al * np.sin(t) + ac * np.cos(t), a["z"] - al * np.cos(t) + ac * np.sin(t)) for al, ac in local]; p = spline(L + [tuple(r["pts"][keep][k] for k in (0, 2)), tuple(r["pts"][keep + 6][k] for k in (0, 2))])
    q = [[round(x, 2), round(at(x, z), 2), round(z, 2)] for x, z in p]; print(road, len(r["pts"]), "->", len(q) + len(r["pts"]) - keep - 7, "heights", min(v[1] for v in q), max(v[1] for v in q)); r["pts"] = q + r["pts"][keep + 7:]; new += q
W["rerouted"] = True; json.dump(W, open(f"{D}/world.json", "w"), separators=(",", ":"))
from PIL import Image; f = np.array(Image.open(f"{D}/flora.webp").convert("RGB"))
for x, y, z in new: u, v = (x / 8 + 2048.5) / 2, (z / 8 + 2048.5) / 2; f[int(v - .7):int(v + .7) + 1, int(u - .7):int(u + .7) + 1, 0] = 0
Image.fromarray(f).save(f"{D}/flora.webp", lossless=True, quality=100, method=6)
