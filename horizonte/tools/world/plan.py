"""plan.py: plan of the city for the maps in the game (scratch plan.png, then ktxenc to data/world/plan.ktx2; 2 m per texel, alpha: how much of it covers the satellite colours)."""
import os, json, numpy as np, cv2; H = os.path.dirname(os.path.abspath(__file__)); D = os.path.abspath(H + "/../../data"); X0, Z0, W, S = -3760., 9720., 3584., 2.; HH = 2816.; K = 4
C = np.fromfile(D + "/city/cells.bin", np.float32).reshape(-1, 12); B = np.fromfile(D + "/city/buildings.bin", np.float32).reshape(-1, 11); O = np.fromfile(D + "/city/old.bin", np.float32).reshape(-1, 6) if os.path.exists(D + "/city/old.bin") else np.zeros((0, 6)); T = np.fromfile(D + "/city/trees.bin", np.float32).reshape(-1, 5)
J = json.load(open(D + "/city/old.json")); KIND = ["S1B1", "S1B2", "S1B3", "S1B4", "S2B1", "S2B2", "S2B3", "S3B1", "S4B1", "S5B1"]
w, h = int(W / S) * K // 2, int(HH / S) * K // 2; im = np.zeros((h, w, 4), np.float32); px = lambda x, z: (int(round((x - X0) / S * K / 2)), int(round((z - Z0) / S * K / 2)))
def rect(x0, z0, x1, z1, c, a=1.): p, q = px(x0, z0), px(x1, z1); cv2.rectangle(im, p, q, (*c[::-1], a), -1)
ROAD, WIDE, OLD = (.80, .80, .79), (.93, .88, .74), (.86, .83, .78); GROUND = {0: (.52, .60, .40), 1: (.70, .69, .66), 2: (.72, .71, .69), 3: (.74, .70, .63), 5: (.66, .64, .61)}
for q in C:
    x0, x1, z0, z1, wl, wr, wt, wb, kind = q[:9]; kind = int(kind); f = lambda v: WIDE if v > 8 else (ROAD if v > 4 else OLD)
    rect(x0 - .5, z0, x0 + wl, z1, f(wl)); rect(x1 - wr, z0, x1 + .5, z1, f(wr)); rect(x0, z0 - .5, x1, z0 + wt, f(wt)); rect(x0, z1 - wb, x1, z1 + .5, f(wb))
    if wl > 8 or wr > 8:                                                 # avenues run through
        rect(x0 - .5, z0, x0 + wl, z1, f(wl)); rect(x1 - wr, z0, x1 + .5, z1, f(wr))
    if kind != 4: rect(x0 + wl, z0 + wt, x1 - wr, z1 - wb, GROUND.get(kind, (.6, .6, .6)))
    else:
        for r in ((x0 + wl, z0 + wt, x1 - wr, z0 + wt + 5), (x0 + wl, z1 - wb - 5, x1 - wr, z1 - wb), (x0 + wl, z0 + wt, x0 + wl + 5, z1 - wb), (x1 - wr - 5, z0 + wt, x1 - wr, z1 - wb)): rect(*r, (.74, .73, .70))
sun = np.array([.55, .6])
for sh in (1, 0):
    for b in B:
        r = b[7] * np.pi / 2; c, s = np.cos(r), np.sin(r); hx, hz = b[2] / 2, b[3] / 2; p = np.array([[-hx, -hz], [hx, -hz], [hx, hz], [-hx, hz]]) @ np.array([[c, -s], [s, c]]); top = b[4] + b[5]
        for d in (np.linspace(0, 1, 6) if sh else (0,)):
            q = p + b[:2] + sun * min(top, 90) * .32 * d; v = np.array([px(*k) for k in q], np.int32); t = np.clip(top / 130, 0, 1); col = np.array([.40, .41, .43]) if sh else np.array([.80, .77, .72]) * (1 - t) + np.array([.93, .94, .96]) * t; cv2.fillConvexPoly(im, v, (*col[::-1].tolist(), 1.), cv2.LINE_8)
        if sh == 0: cv2.polylines(im, [v], True, (.50, .51, .53, 1.), 1)
    for o in O:                                                          # the old quarter: ten kinds of houses, turned in steps of 90 degrees
        t = J[KIND[int(o[0])]]; a = o[3] * np.pi / 2; c, s = np.cos(a), np.sin(a); x0, x1, z0, z1 = t["lo"][0] * o[4], t["hi"][0] * o[4], t["lo"][2], t["hi"][2]; p = np.array([[x0, z0], [x1, z0], [x1, z1], [x0, z1]]); p = np.stack([p[:, 0] * c + p[:, 1] * s, -p[:, 0] * s + p[:, 1] * c], 1); col = [(.72, .47, .38), (.66, .62, .58), (.77, .56, .44), (.60, .57, .55), (.74, .66, .54), (.68, .44, .36)][int(o[5]) % 6]
        for d in (np.linspace(0, 1, 4) if sh else (0,)):
            v = np.array([px(*k) for k in p + o[1:3] + sun * 18 * .32 * d], np.int32); cv2.fillConvexPoly(im, v, (.40, .41, .43, 1.) if sh else (*col[::-1], 1.), cv2.LINE_8)
        if sh == 0: cv2.polylines(im, [v], True, (.42, .38, .36, 1.), 1)
for t in T[T[:, 2] != 7]: cv2.circle(im, px(t[0], t[1]), 2, (.24, .45, .33, 1.), -1)
im[..., :3] *= im[..., 3:]; im = cv2.resize(im, (int(W / S), int(HH / S)), interpolation=cv2.INTER_AREA); a = im[..., 3:]; im[..., :3] = np.where(a > .01, im[..., :3] / np.maximum(a, .01), .7); OUT = os.environ.get("SCRATCH", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../build")); cv2.imwrite(OUT + "/plan.png", np.uint8(np.clip(im, 0, 1) * 255 + .5)); print("plan", im.shape, "-> ktx2")
cv2.imwrite(OUT + "/shots/planmap.jpg", np.uint8(np.clip(im[..., :3] * a + (1 - a) * np.array([.2, .35, .25]), 0, 1) * 255), [1, 88])
