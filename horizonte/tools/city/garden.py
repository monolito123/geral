"""garden.py out_dir [names]: things around houses: hedges, fences, shrubs, pools, sheds, letter boxes, drives. Same vertex format and atlas as props.py (leaves and wood from the Bistro atlas).
Kinds of their own: 23 pickets cut out of a board, 25 pool water, 26 drive (stretched slab of asphalt, concrete or gravel). Lengths along x; hedge 4 m, fence and picket 4.8 m, drive 1 x 1 m."""
import sys, os, numpy as np; H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H, H + "/../veh"]
import props as Q; from common import Vis, hm; from kit import Kit
rng = np.random.default_rng(4); X0, Y0, S = Q.TILE["hedge"]; WX, WY, WS = Q.TILE["menu"]; uvh = lambda u, v: np.stack([(X0 + np.asarray(u) * S) / Q.AW, (Y0 + np.asarray(v) * S) / Q.AH], -1); uvw = lambda u, v: np.stack([(WX + (.53 + .22 * np.asarray(u)) * WS) / Q.AW, (WY + (.34 + .42 * np.asarray(v)) * WS) / Q.AH], -1)
TUFT = [(.215, .60, .515, .735), (.645, .98, .525, .735), (.02, .45, .775, .995), (.485, .985, .775, .995)]; PATCH = (.515, .985, .015, .485)
def quad(p, n, uv, k): return dict(P=np.array(p, float), N=np.tile(np.array(n, float) / np.linalg.norm(n), (4, 1)) if np.ndim(n[0]) == 0 else np.array(n, float), T=np.array([[0, 1, 2], [0, 2, 3]]), k=k, uv=uv)
LEAF = ((1.25, 1.3, 1.1), .75, 13); LEAF2 = ((1.0, 1.05, .9), .8, 12)
def tuft(c, w, h, yaw, lean=0., i=None, n=None):
    """a sprig standing on c"""
    u0, u1, v0, v1 = TUFT[rng.integers(4) if i is None else i]; a = np.array([np.cos(yaw), 0, -np.sin(yaw)]); f = np.cross(a, [0, 1, 0]); up = np.cos(lean) * np.array([0, 1., 0]) + np.sin(lean) * f; c = np.array(c, float); m = f * .35 + np.array([0, .94, 0]) if n is None else n
    if rng.random() < .5: u0, u1 = u1, u0
    return quad([c - a * w / 2, c + a * w / 2, c + a * w / 2 + up * h, c - a * w / 2 + up * h], m, uvh([u0, u1, u1, u0], [v1, v1, v0, v0]), LEAF)
def leafwall(o, a, b, n, nu, nv, k, bump=.05):
    """a face of leaves: nu x nv cells, each a mirrored piece of the leaf picture"""
    out = []; o, a, b, n = (np.array(v, float) for v in (o, a, b, n)); G = rng.uniform(-1, 1, (nu + 1, nv + 1)) * bump
    for i in range(nu):
        for j in range(nv):
            q = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]; P = [o + a * x / nu + b * y / nv + n * G[x, y] for x, y in q]; u = [PATCH[0], PATCH[1]][:: 1 if (i + j) % 2 else -1]; v = [PATCH[3], PATCH[2]][:: 1 if rng.random() < .7 else -1]; N = [n + (rng.uniform(-1, 1, 3) * .35) + (np.array([0, .45, 0]) if y == nv and n[1] == 0 else 0) for x, y in q]; N = [m / np.linalg.norm(m) for m in N]; out.append(quad(P, N, uvh([u[0], u[1], u[1], u[0]], [v[0], v[0], v[1], v[1]]), k))
    return out
def hedge(l):
    L, D, Hh = 2.0, .34, 1.45; k = LEAF if l == 0 else LEAF2; nu, nv = (6, 2) if l == 0 else (4, 1); p = []; bp = .05 if l == 0 else 0
    p += leafwall((-L, 0, D), (2 * L, 0, 0), (0, Hh, 0), (0, 0, 1), nu, nv, k, bp) + leafwall((L, 0, -D), (-2 * L, 0, 0), (0, Hh, 0), (0, 0, -1), nu, nv, k, bp) + leafwall((-L, Hh, D), (2 * L, 0, 0), (0, 0, -2 * D), (0, 1, 0), nu, 1, k, bp)
    for s in (1, -1): p += leafwall((s * L, 0, s * D), (0, 0, -s * 2 * D), (0, Hh, 0), (s, 0, 0), 1, nv, k, bp)
    if l == 0:
        K = Kit(); K.look((.010, .016, .006), .9, 0); K.box((0, Hh / 2 - .02, 0), (L - .03, Hh / 2 - .04, D - .05)); p += K.parts
        for x in np.linspace(-L + .2, L - .2, 9): p.append(tuft((x + rng.uniform(-.1, .1), Hh - .16, rng.uniform(-.2, .2)), rng.uniform(.6, .85), rng.uniform(.26, .36), rng.uniform(-.5, .5) + (np.pi if rng.random() < .5 else 0)))
        for x in np.linspace(-L + .3, L - .3, 5):
            for s in (0, np.pi): p.append(tuft((x + rng.uniform(-.2, .2), rng.uniform(.35, .9), (D - .02) * (1 if s == 0 else -1)), .8, .36, s, -.35, n=(0, .5, 1 if s == 0 else -1)))
    return p
def shrub(l):
    """crossed sprigs through the middle and a skirt of leaning ones around them"""
    p = []; n, m = ((4, 9) if l == 0 else (3, 0))
    for i in range(n): a = i * np.pi / n + .2; p.append(tuft((0, -.02, 0), 1.12, .86, a, 0., i % 4, n=(0, 1, .15)))
    for i in range(m):
        a = i * 2 * np.pi / m + rng.uniform(-.15, .15); d = np.array([np.cos(a), 0, np.sin(a)]); up = i % 3 == 0; p.append(tuft(d * (.10 if up else .24) + [0, .22 if up else -.04, 0], .85, .60, -a + np.pi / 2 + rng.uniform(-.25, .25), .55 if up else .42, n=d * .75 + np.array([0, .66, 0])))
    return p
def boards(x0, x1, y0, y1, z, t, w, k, l, gap=.006, top=0.):
    """upright boards with wood grain; each gets its own strip of the picture"""
    p = []; n = max(int(round((x1 - x0) / w)), 1); e = np.linspace(x0, x1, n + 1)
    for a, b in zip(e[:-1], e[1:]):
        a += gap / 2; b -= gap / 2; u = rng.uniform(0, .75); du = .16; h = y1 + rng.uniform(-.012, .012); c = rng.uniform(.82, 1.12); kk = (tuple(np.array(k[0]) * c), k[1], 12); T = uvw([u, u + du, u + du, u], [1, 1, 0, 0]); p.append(quad([(a, y0, z + t), (b, y0, z + t), (b, h, z + t), (a, h, z + t)], (0, 0, 1), T, kk)); p.append(quad([(b, y0, z), (a, y0, z), (a, h, z), (b, h, z)], (0, 0, -1), T, kk))
        if l == 0: p.append(quad([(a, h, z + t), (b, h, z + t), (b, h, z), (a, h, z)], (0, 1, 0), T, kk))
    return p
OAK = ((1.25, 1.5, 1.85), .78, 12)
def fence(l):
    K = Kit(); K.look((.115, .082, .055), .8, 0); b = .008 if l == 0 else 0
    for x in (-2.4, 0, 2.4)[: 3 if l == 0 else 0]: K.box((x if abs(x) < 1 else x * .985, .92, -.03), (.045, .92, .045), bev=b)
    for y in (.35, 1.45)[: 2 if l == 0 else 0]: K.box((0, y, -.022), (2.4, .035, .02))
    return K.parts + (boards(-2.4, 2.4, .05, 1.72, .0, .02, .15, OAK, l) if l == 0 else boards(-2.4, 2.4, .02, 1.72, .0, .02, .6, OAK, 1, 0.))
def picket(l):
    K = Kit(); W = (.62, .62, .60)
    if l:
        K.look(W, .55, 23); K.box((0, .48, 0), (2.4, .47, .010)); K.look(W, .55, 0); [K.box((0, y, -.02), (2.4, .03, .012)) for y in (.25, .68)]; return K.parts
    K.look(W, .5, 0)
    out = []
    for x in np.arange(-2.34, 2.4, .12):
        q = np.array([(x - .035, .06), (x + .035, .06), (x + .035, .86), (x, .925), (x - .035, .86)]); T = np.array([[0, 1, 2], [0, 2, 3], [0, 3, 4]])
        for z, n, t in ((.018, 1., T), (.0, -1., T[:, ::-1])): out.append(dict(P=np.c_[q, np.full(5, z)], N=np.tile([0, 0, n], (5, 1)), T=t, k=(W, .5, 0)))
    for y in (.25, .68): K.box((0, y, -.012), (2.4, .032, .014))
    for x in (-2.37, 0): K.box((x, .52, -.05), (.045, .52, .045))
    return K.parts + out
def pool(l):
    K = Kit(); K.look((.52, .50, .46), .7, 0); b = .012 if l == 0 else 0
    for s in (1, -1): K.box((s * 2.18, .055, 0), (.18, .055, 4.36), bev=b); K.box((0, .055, s * 4.18), (2.0, .055, .18), bev=b)
    K.look((.02, .25, .34), .05, 25); K.flat([(-2.0, .062, 4.0), (2.0, .062, 4.0), (2.0, .062, -4.0), (-2.0, .062, -4.0)])
    if l == 0:
        K.look((.60, .61, .62), .18, 3)
        for x in (-.26, .26): K.tube([(x, .05, 4.32), (x, .55, 4.30), (x, .72, 4.16), (x, .60, 3.98), (x, .0, 3.95)], .021, 8)
        K.look((.60, .62, .64), .6, 0)                                              # two loungers
        for z in (-1.6, .1): K.box((3.3, .28, z), (.95, .025, .30), bev=.01); K.box((2.45 + 1.95, .47, z), (.03, .22, .30), bev=.01); [K.box((x, .13, z + s * .25), (.025, .13, .025)) for x in (2.5, 4.1) for s in (1, -1)]
    return K.parts
def shed(l):
    K = Kit(); K.look((.030, .031, .034), .85, 0); p = []; w, d, h = 1.35, 1.05, 1.95
    for s in (1, -1): K.add(np.array([(-w - .16, h - .10, s * (d + .16)), (w + .16, h - .10, s * (d + .16)), (w + .16, h + .52, 0), (-w - .16, h + .52, 0), (-w - .16, h - .15, s * (d + .16)), (w + .16, h - .15, s * (d + .16)), (w + .16, h + .47, 0), (-w - .16, h + .47, 0)]), np.array([[0, 1, 2], [0, 2, 3], [4, 6, 5], [4, 7, 6], [0, 4, 5], [0, 5, 1], [1, 5, 6], [1, 6, 2], [0, 3, 7], [0, 7, 4]]) if s > 0 else np.array([[0, 2, 1], [0, 3, 2], [4, 5, 6], [4, 6, 7], [0, 5, 4], [0, 1, 5], [1, 6, 5], [1, 2, 6], [0, 7, 3], [0, 4, 7]]), 30., orient=False)
    bw = .15 if l == 0 else .9; p += boards(-w, w, .05, h, d - .02, .02, bw, OAK, 1); b = boards(-w, w, .05, h, d - .02, .02, bw, OAK, 1); p += [dict(q, P=q["P"] * [-1, 1, -1], N=q["N"] * [-1, 1, -1]) for q in b]
    for s in (1, -1):
        for q in boards(-d, d, .05, h, w - .02, .02, bw, OAK, 1): P = q["P"]; N = q["N"]; p.append(dict(q, P=np.c_[s * P[:, 2], P[:, 1], -s * P[:, 0]], N=np.c_[s * N[:, 2], N[:, 1], -s * N[:, 0]]))
        g = np.array([(s * (w - .0), h, d), (s * w, h, -d), (s * w, h + .47, 0)]); p.append(dict(P=g, N=np.tile([s, 0, 0], (3, 1)).astype(float), T=np.array([[0, 1, 2]] if s > 0 else [[0, 2, 1]]), k=OAK, uv=uvw([0, .5, .25], [.4, .4, 0])))
    K.look((.05, .075, .07), .6, 0); K.box((.35, .98, d + .012), (.42, .92, .018)); K.look((.02, .025, .03), .1, 0); K.box((-.70, 1.35, d + .012), (.34, .28, .015)); K.look((.6, .6, .58), .5, 0)
    if l == 0: [K.box((-.70 + a, 1.35 + b, d + .022), (c, e, .014)) for a, b, c, e in ((0, .28, .38, .03), (0, -.28, .38, .03), (.35, 0, .03, .30), (-.35, 0, .03, .30), (0, 0, .015, .28))]
    return K.parts + p
def mail(l):
    K = Kit(); K.look((.14, .10, .07), .8, 0); K.box((0, .52, 0), (.045, .52, .045)); K.look((.05, .055, .06), .4, 3); K.box((0, 1.13, .05), (.10, .09, .22), bev=.0 if l else .02); K.look((.45, .03, .025), .5, 0); K.box((.11, 1.20, .0), (.006, .08, .025)); return K.parts
def drive(l):
    K = Kit(); K.look((.5, .5, .5), .9, 26); K.flat([(-.5, .02, .5), (.5, .02, .5), (.5, .02, -.5), (-.5, .02, -.5)]); return K.parts
NAMES = dict(hedge=hedge, shrub=shrub, fence=fence, picket=picket, pool=pool, shed=shed, mail=mail, drive=drive)
if __name__ == "__main__":
    OUT = sys.argv[1]; from auto import glb
    for name in sys.argv[2:] or NAMES:
        for l in (0, 1):
            raw = NAMES[name](l)
            if l == 0: P = np.concatenate([p["P"] for p in raw]); o = np.cumsum([0] + [len(p["P"]) for p in raw]); V = Vis(P, np.concatenate([p["T"] + a for p, a in zip(raw, o)]), res=300, n=96)
            q = Q.simp(raw, V, 0)
            if name in ("hedge", "shrub"):                                    # leaves let light through: soft shading from below only
                for p in q: p["ao"] = np.clip(.45 + .55 * p["P"][:, 1] / 1.2, 0, 1) if p["k"][2] in (12, 13) else p["ao"] * .5
            if name in ("drive", "pool"):
                for p in q: p["ao"] = np.ones(len(p["P"]))
            hm(f"{OUT}/{name}_{l}.hm", [Q.pack(q)]); glb(f"{OUT}/{name}_{l}.glb", q); print(name, l, "size", np.ptp(np.concatenate([p["P"] for p in raw]), 0).round(2).tolist(), "tris", sum(len(p["T"]) for p in q))
