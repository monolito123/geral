"""plants.py: the ground layer. Draws the grass tuft atlas and collects scanned ferns, rocks, logs and roots (Poly Haven, CC0) into data/flora."""
import sys, os, json, glob, re, subprocess, numpy as np, cv2
S = os.environ.get("SCRATCH", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../build")); H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H]; from glbx import G, hm
P = os.path.abspath(f"{H}/../.."); D = f"{P}/data/flora"; O = f"{S}/trees/out/plants"; os.makedirs(O, exist_ok=True); rng = np.random.default_rng(11); PNG = lambda k: sorted(glob.glob(f"{S}/pine/png/{k:02d}_*.png"))[0]
Q = 3; T = 512                                   # supersampling, tile size

def blade(col, cov, x0, h, lean, w, c0, c1, c2, shade, curl=0., seg=13):
    t = np.linspace(0, 1, seg + 1); x = x0 + lean * t ** 1.8 + curl * np.sin(t * 3.1) ; y = T * .985 - h * (t - .16 * abs(lean) / max(h, 1) * t ** 3); ww = w * np.clip(1.05 - t ** 2.2, .04, 1) * (0.75 + .25 * np.minimum(t * 5, 1))
    dx, dy = np.gradient(x), np.gradient(y); l = np.hypot(dx, dy) + 1e-6; nx, ny = -dy / l, dx / l
    for s in (-1, 1):
        for i in range(seg):
            tt = (i + .5) / seg; c = (c0 * (1 - tt / .45) + c1 * tt / .45) if tt < .45 else (c1 * (1 - (tt - .45) / .55) + c2 * (tt - .45) / .55); c = c * shade * (1.12 if s > 0 else .84) * (.42 + .58 * min(tt * 2.2, 1))
            q = np.array([[x[i], y[i]], [x[i + 1], y[i + 1]], [x[i + 1] + s * nx[i + 1] * ww[i + 1] / 2, y[i + 1] + s * ny[i + 1] * ww[i + 1] / 2], [x[i] + s * nx[i] * ww[i] / 2, y[i] + s * ny[i] * ww[i] / 2]]) * Q
            q = np.round(q * 16).astype(np.int32); cv2.fillConvexPoly(col, q, tuple(float(v) for v in c), cv2.LINE_AA, 4); cv2.fillConvexPoly(cov, q, 1.0, cv2.LINE_AA, 4)
    return x[-1], y[-1], x, y

def ell(col, cov, x, y, a, b, ang, c):
    p = (int(x * Q * 16), int(y * Q * 16)); ax = (max(int(a * Q * 16), 8), max(int(b * Q * 16), 8)); cv2.ellipse(col, p, ax, ang, 0, 360, tuple(float(v) for v in c), -1, cv2.LINE_AA, 4); cv2.ellipse(cov, p, ax, ang, 0, 360, 1.0, -1, cv2.LINE_AA, 4)

V = lambda *a: np.array(a, np.float64)           # linear-ish colours, RGB
def tuft(n, hmin, hmax, wide, dry, stems=0, flowers=None, w=(3.2, 6.0), spread=.8):
    col = np.zeros((T * Q, T * Q, 3), np.float32); cov = np.zeros((T * Q, T * Q), np.float32); order = np.sort(rng.random(n))
    for z in order:
        u = np.clip(rng.normal(0, .36), -1, 1); x0 = T / 2 + u * wide * T / 2 * .72; h = T * rng.uniform(hmin, hmax) * (1 - .42 * abs(u) ** 1.5); d = rng.random() < dry; j = rng.uniform(.82, 1.2)
        g = [V(.10, .13, .035), V(.135, .235, .045), V(.23, .30, .075)] if not d else [V(.17, .13, .06), V(.42, .33, .14), V(.62, .52, .27)]; hue = rng.uniform(-.12, .12); m = V(1 + hue, 1, 1 - hue * .5) * j
        blade(col, cov, x0, h, (u * .75 + rng.normal(0, .35)) * h * spread * .62, rng.uniform(*w), g[0] * m, g[1] * m, g[2] * m, .50 + .56 * z, rng.normal(0, 4))
    for _ in range(stems):
        u = rng.uniform(-.7, .7); h = T * hmax * rng.uniform(1.05, 1.32); x0 = T / 2 + u * wide * T * .3; ln = (u * .5 + rng.normal(0, .2)) * h * .5; c = V(.40, .36, .16) * rng.uniform(.8, 1.15)
        if flowers is None or rng.random() < .25:
            _, _, xs, ys = blade(col, cov, x0, h, ln, 1.9, c * .6, c, c * 1.15, 1.)
            for k in range(26): i = rng.uniform(.70, 1.) * 13; a = int(i); f = i - a; b = min(a + 1, 13); px, py = xs[a] * (1 - f) + xs[b] * f, ys[a] * (1 - f) + ys[b] * f; r = 1.25 - i / 13; ell(col, cov, px + rng.normal(0, 7 * r), py, 5.2, 1.7, rng.uniform(-115, -55), V(.50, .41, .22) * rng.uniform(.7, 1.25))
        else:
            c = V(.13, .22, .05); ex, ey, _, _ = blade(col, cov, x0, h * .86, ln * .7, 1.8, c * .6, c, c, 1.); f = flowers[rng.integers(len(flowers))]; r = rng.uniform(4.6, 7.2); sq = rng.uniform(.45, .85)
            for k in range(9): a = k / 9 * 2 * np.pi; ell(col, cov, ex + np.cos(a) * r * .8, ey + np.sin(a) * r * .8 * sq, r * .62, r * .34, np.degrees(np.arctan2(np.sin(a) * sq, np.cos(a))), f * rng.uniform(.78, 1.05))
            ell(col, cov, ex, ey, r * .42, r * .42 * sq, 0, V(.62, .42, .05))
    a = cv2.resize(cov, (T, T), interpolation=cv2.INTER_AREA); c = cv2.resize(col, (T, T), interpolation=cv2.INTER_AREA) / np.maximum(a[..., None], 1e-3); return c, np.clip(a, 0, 1)

def bleed(c, a, it=60):
    m = (a > .25).astype(np.float32); o = c * m[..., None]
    for k in range(it):
        b = cv2.blur(np.dstack([o, m]), (5, 5)); f = (m < .5) & (b[..., 3] > 1e-3); o[f] = b[f, :3] / b[f, 3:4]; m[f] = 1
    mean = (c * a[..., None]).sum((0, 1)) / a.sum(); o[m < .5] = mean; return o

def grass():
    W = V(.86, .86, .82); Y = V(.88, .62, .05); L = V(.42, .25, .68); R = V(.70, .10, .07)
    A = [tuft(150, .30, .62, .96, .04), tuft(130, .38, .74, .92, .10, 5), tuft(105, .42, .72, .86, .10, 11, [W, W, Y]), tuft(105, .40, .70, .86, .08, 11, [Y, L, L, R]),
         tuft(130, .40, .74, .92, .62, 6), tuft(105, .46, .80, .84, .94, 15), tuft(80, .22, .50, .96, .30, 0, None, (3.5, 7.)), tuft(62, .36, .70, .70, .88, 7, None, (2., 3.6), 1.15)]
    rows = []
    for r in (0, 4): rows.append(np.concatenate([np.dstack([bleed(*A[r + k]), A[r + k][1]]) for k in range(4)], 1))
    im = np.concatenate(rows, 0); im[:2] = im[:2] * [1, 1, 1, 0]; im[T:T + 2, :, 3] = 0
    for k in range(5): im[:, max(k * T - 2, 0):k * T + 2, 3] = 0
    rgb = np.where(im[..., :3] <= .0031308, im[..., :3] * 12.92, 1.055 * np.clip(im[..., :3], 1e-6, 1) ** (1 / 2.4) - .055); o = np.dstack([rgb[..., ::-1], im[..., 3]]); cv2.imwrite(f"{O}/grass.png", np.clip(o * 255 + .5, 0, 255).astype(np.uint8))
    m = [((a[1][..., None] * a[0]).sum((0, 1)) / a[1].sum()).round(4).tolist() for a in A]; print("tile colour", m); return m

def tex(name, base, nrm, size, alpha=False):
    im = cv2.imread(PNG(base), cv2.IMREAD_UNCHANGED); im = im if alpha else im[..., :3]
    if alpha and im.shape[2] == 4: a = im[..., 3] / 255.; im = np.dstack([bleed(im[..., :3].astype(np.float32), a, 24), a * 255]).clip(0, 255).astype(np.uint8)
    cv2.imwrite(f"{O}/{name}_a.png", cv2.resize(im, (size, size), interpolation=cv2.INTER_AREA) if im.shape[0] > size else im); n = cv2.imread(PNG(nrm))[..., :3]; cv2.imwrite(f"{O}/{name}_n.png", cv2.resize(n, (size, size), interpolation=cv2.INTER_AREA) if n.shape[0] > size else n)

def meshes():
    g = G(f"{S}/dec/pine.glb"); w = {}; jobs = []; info = {}
    for i, m, M in g.world(): w.setdefault(m, []).append(M)
    for name, m, mat, sink in [("fern_0", 99, "fern", 0), ("fern_1", 100, "fern", 0), ("fern_2", 101, "fern", 0), ("rock_0", 108, "rocks", .16), ("rock_1", 107, "rocks", .18), ("rock_2", 103, "rocks", .18), ("rock_3", 104, "rocks", .16), ("rock_4", 106, "rocks", .16), ("stone_0", 4, "stones", .2), ("stone_1", 6, "stones", .2), ("stone_2", 1, "stones", .2), ("log_0", 152, "log", .14), ("log_1", 148, "dead", .1), ("root_0", 140, "root", .1)]:
        sc = np.median([np.linalg.norm(M[:3, 1]) for M in w[m]]); parts = []
        for _, p, n, u, ix in g.prim(m):
            p = p * sc; c = (p.min(0) + p.max(0)) / 2; h = np.ptp(p[:, 1]); p = p - [c[0], p[:, 1].min() + sink * h, c[2]]; r = np.hypot(p[:, 0], p[:, 2]).max(); y = np.clip(p[:, 1] / max(h, 1e-3), 0, 1)
            C = np.stack([np.clip(.35 + .8 * y + (.25 * np.hypot(p[:, 0], p[:, 2]) / r if mat == "fern" else .3), 0, 1), np.hypot(p[:, 0], p[:, 2]) / r if mat == "fern" else y * 0, rng.random(len(p)) * 0 + .3, np.ones(len(p))], 1); parts.append(("cards" if mat == "fern" else mat, p, n, u, ix, C)); size = np.ptp(p, 0)
        hm(f"{O}/{name}.hm", parts, dict(lods=False, tangents=False, cw=False) if False else dict(lods=0)); jobs.append(f"{O}/{name}.hm=res://data/flora/{name}.mz"); info[name] = [round(float(x), 3) for x in size]; print(name, info[name], sum(len(q[4]) // 3 for q in parts), "tris, seen x", len(w[m]))
    return jobs, info

if __name__ == "__main__":
    lum = grass(); tex("fern", 24, 23, 512, True); tex("rocks", 27, 26, 1024); tex("stones", 4, 3, 512); tex("log", 51, 50, 512); tex("dead", 48, 47, 512); tex("root", 42, 41, 512); jobs, info = meshes()
    k = [("grass", "a")] + [(n, s) for n in ("fern", "rocks", "stones", "log", "dead", "root") for s in "an"]; subprocess.run(["xargs", "-P4", "-L1", f"{S}/ktxenc.sh"], input="\n".join(f"{O}/{n}{'' if n == 'grass' else '_' + s}.png {D}/{n}_{s}.ktx2 170" for n, s in k), text=True)
    r = subprocess.run([f"{S}/engine/godot", "--headless", "--path", P, "--script", "res://tools/godot/meshes.gd", "--"] + jobs, capture_output=True, text=True); print("\n".join(l for l in (r.stdout + r.stderr).splitlines() if re.match(r"ok|FAIL|SCRIPT|ERROR", l))); json.dump(dict(size=info, mean=lum), open(f"{D}/plants.json", "w"), separators=(",", ":"))
    print("plants %.2f MB" % (sum(os.path.getsize(f) for n in ("grass", "fern", "rock", "stone", "log", "dead", "root") for f in glob.glob(f"{D}/{n}*")) / 1e6))
