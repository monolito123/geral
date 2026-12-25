"""sites.py: layout of the airfields in their own frame (a = metres along the runway, c = metres across; + is right of the heading) and the houses
of the towns. Writes airports[].strips into world.json and data/city/towns.bin. Then run paved.py and city/green.py.
strip: [type, a0, a1, c0, c1]; type 0 runway, 1 taxiway along a, 2 taxiway along c, 3 apron, 4 car park"""
import json, os, numpy as np; H = os.path.dirname(os.path.abspath(__file__)); D = os.path.join(H, "../../data"); W = json.load(open(f"{D}/world/world.json")); rng = np.random.default_rng(3)
L = dict(
    city=[[0, -1240, 1240, 67.5, 112.5], [1, -1240, 1240, -49, -31]] + [[2, a - 11, a + 11, -31, 67.5] for a in (-1229, -640, 0, 640, 1229)] + [[3, -330, 760, -198, -49], [4, 668, 772, -250, -204]],
    desert=[[0, -390, 750, 14, 44], [3, -330, -120, -88, -26], [2, -230, -214, -26, 14], [1, -390, 200, -26, -14], [2, 184, 200, -14, 14]],
    glacier=[[0, -540, 560, -47, -21], [3, -258, -100, -13, 30], [2, -190, -178, -21, -13]],
    forest=[[0, -540, 545, -57, -31], [3, -478, -330, -23, -4], [2, -410, -398, -31, -23]])
for a in W["airports"]: a["strips"] = L[a["name"]]
# ---- towns: houses along the road, then a second row behind them
T = {t["name"]: t for t in W["towns"]}; O = []; R = [np.array(r["pts"], float) for r in W["roads"]]
def frame(t): a = np.radians(t["deg"]); return np.array([np.cos(a), np.sin(a)]), np.array([np.sin(a), -np.cos(a)])      # right, ahead
for ti, t in enumerate(W["towns"]):
    X, Y = frame(t); c = np.array([t["x"], t["z"]]); hw, hl = t["hw"] * 8 - 14, t["hl"] * 8 - 14; ins = lambda p: abs((p - c) @ X) < hw and abs((p - c) @ Y) < hl
    segs = [(a[[0, 2]], b[[0, 2]]) for r in R for a, b in zip(r[:-1], r[1:]) if ins(a[[0, 2]]) or ins(b[[0, 2]])]; A = np.array([s[0] for s in segs]); B = np.array([s[1] for s in segs])
    def road(p): d = B - A; k = np.clip(((p - A) * d).sum(1) / np.maximum((d * d).sum(1), 1e-6), 0, 1); return np.hypot(*(A + d * k[:, None] - p).T).min()
    mine = []; desert = t["name"] == "desert_town"
    def fits(p, r, m=1.5): return ins(p) and all(np.hypot(*(p - q[0])) > r + q[1] + m for q in mine)
    if not desert:                                                     # the church stands on its own near the middle
        for _ in range(900):
            p = c + X * rng.uniform(-70, 70) + Y * rng.uniform(-70, 70); d = road(p)
            if 17 < d < 30: mine.append((p, 15.)); a, b = min(zip(A, B), key=lambda s: np.hypot(*((s[0] + s[1]) / 2 - p))); t["church"] = [float(p[0]), float(p[1]), float(np.arctan2(*(((a + b) / 2 - p) / np.hypot(*((a + b) / 2 - p)))))]; break
    for row, (lo, step) in enumerate([(6.5, 19.), (33., 23.), (62., 26.), (92., 28.), (122., 30.)]):
        for a, b in zip(A, B):
            u = (b - a) / max(np.hypot(*(b - a)), 1e-6); n = np.array([-u[1], u[0]])
            for s in (-1, 1):
                w, d = (rng.uniform(9, 15), rng.uniform(8, 12)) if desert else (rng.uniform(8, 12.5), rng.uniform(7, 9)); r = max(w, d) * .56; p = a + n * s * (lo + 4.25 + d / 2 + rng.uniform(0, 5 if row else 2)) + u * rng.uniform(-3, 3)
                if rng.random() < (.12 if row == 0 else .55) or not fits(p, r) or road(p) < 5.5 + d / 2 + 2.5: continue
                mine.append((p, r)); ang = np.arctan2(-n[0] * s, -n[1] * s) + (rng.uniform(-.25, .25) if row else 0); f = (1 if rng.random() < .6 else 2) if desert else (2 if rng.random() < .7 else 1)
                O.append([p[0], p[1], w, d, (.35 + f * 3.0 + .6) if desert else .4 + f * 2.75, t["level"], 2 if desert else 6, ang, rng.integers(0, 8), rng.integers(0, 256), (1 if desert else 3) + 16 * 3, ti])
    print(t["name"], len(mine), "buildings", "church" if "church" in t else "")
O = np.array(O, np.float32); O.tofile(f"{D}/city/towns.bin"); json.dump(W, open(f"{D}/world/world.json", "w"), separators=(",", ":"))
