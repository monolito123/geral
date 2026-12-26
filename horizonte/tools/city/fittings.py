"""fittings.py <Poly Haven models> <out> [names] (first acfront.py into <out>): what hangs on house fronts (awnings, projecting signs, balconies, fire escapes, air conditioners, down pipes) and scanned things of the pavement (hydrants,
cabinets, bin bags, a covered car). Scans: Poly Haven (CC0), the rest is modelled here. The wall is the plane z = 0, +z is the street, y = 0 the pavement or the floor of the storey.
Kinds for street.gdshader: 0 plain, 15 textured from the second sheet (fit.png), 18 colour of the instance, 19 pane from afar, 24 railing from afar (UV2: metres along and up, roughness: distance of the bars), 28 fabric of awnings, 29 face of a projecting sign, 30 its rim."""
import sys, os, numpy as np; H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H, H + "/../veh", H + "/../veg"]
import props as Q; from props import simp, pack, turn, shift; from common import Vis, hm; from kit import Kit, rot; from scan import Scan; from PIL import Image
TILE = dict(ac=(0, 0, 512), acr=(512, 0, 512), hydrant=(1024, 0, 512), box1=(1536, 0, 512), box2=(0, 512, 512), car=(512, 512, 512), bag=(1024, 512, 512), aged=(1536, 512, 256)); AW, AH = 2048, 1024
R = ""
def scan(name): return Scan(f"{R}/{name}/{name}.gltf")
def atlas(path):
    W = Image.new("RGB", (AW, AH), (60, 60, 60)); lin = lambda i: (np.asarray(Image.open(i).convert("RGB")).astype(np.float32) / 255) ** 2.2
    def put(tile, s, m, gain=1., sat=1.):
        d = s.mat(m); c = lin(d["diff"]); a = np.asarray(Image.open(d["arm"]).convert("RGB")).astype(np.float32)[..., :1] / 255; g = c.mean(-1, keepdims=True); c = np.clip((g + (c - g) * sat) * gain * (.25 + .75 * a), 0, 1); x, y, n = TILE[tile]; W.paste(Image.fromarray(np.uint8(c ** (1 / 2.2) * 255 + .5)).resize((n, n), Image.LANCZOS), (x, y))
    for t, i in (("ac", 0), ("acr", 1)): x, y, n = TILE[t]; W.paste(Image.open(f"{os.path.dirname(path)}/ac_{i}.png").convert("RGB").crop((14, 9, 766, 499)).resize((n, n), Image.LANCZOS), (x, y))
    s = scan("fire_hydrant"); put("hydrant", s, 0); put("aged", s, 1); put("box1", scan("utility_box_01"), 0, .85); put("box2", scan("utility_box_02"), 0, .85); put("car", scan("covered_car"), 0, 1.5); put("bag", scan("trashbag"), 0, 1.2); W.save(path)
def part(p, tile, rough):
    x, y, n = TILE[tile]; nm, m, P, N, U, T = p; U = U - np.floor(U.min(0) + 1e-4); U = np.clip(U, .003, .997); return dict(P=P.astype(float), N=N.astype(float), T=T, k=((1, 1, 1), rough, 15), uv=np.c_[(x + U[:, 0] * n) / AW, (y + U[:, 1] * n) / AH])
IRON = ((.022, .023, .025), .50, 0); STONE = ((.36, .345, .31), .85, 0); ZINC = ((.27, .275, .28), .45, 0)
def awning(l):
    K = Kit(); w = 2.4; z0, z1, y0, y1 = .17, 1.42, 3.11, 2.60; K.look((.40, .40, .39), .4, 0); K.box((0, 3.10, .09), (w + .03, .055, .09), bev=.03 if l == 0 else 0); K.box((0, y1 - .02, z1 + .01), (w, .022, .026)); K.look((1, 1, 1), .85, 28); nx, nz = (10, 4) if l == 0 else (1, 1)
    f = lambda x, t: (x, y0 + (y1 - y0) * t - .05 * np.sin(np.pi * t) * (l == 0), z0 + (z1 - z0) * t); G = np.array([[f(x, t) for x in np.linspace(-w, w, nx + 1)] for t in np.linspace(0, 1, nz + 1)])
    n = np.array([0, z1 - z0, y0 - y1]); n /= np.linalg.norm(n)
    def sheet(G, n):                                                                       # both sides
        m, c = G.shape[:2]; P = G.reshape(-1, 3); T = np.array([t for i in range(m - 1) for j in range(c - 1) for t in ((i * c + j, (i + 1) * c + j, (i + 1) * c + j + 1), (i * c + j, (i + 1) * c + j + 1, i * c + j + 1))]); a = np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]]).sum(0) @ n
        for s in (1, -1): K.parts.append(dict(P=P + n * .002 * s, N=np.tile(n * s, (len(P), 1)), T=T if a * s > 0 else T[:, ::-1], k=K.k, uv=np.zeros((len(P), 2))))
    sheet(G, n); xs = np.linspace(-w, w, 41 if l == 0 else 2); s = .045 * np.abs(np.sin(np.pi * xs / .24)) if l == 0 else xs * 0; sheet(np.array([[(x, y1 - .01, z1 + .036) for x in xs], [(x, y1 - .20 - b, z1 + .040) for x, b in zip(xs, s)]]), np.array([0, 0, 1.]))
    if l == 0:
        K.look((.34, .34, .335), .4, 0)
        for m in (1, -1): K.tube([(m * 1.75, 3.00, .14), (m * .95, 2.70, .80), (m * 1.75, y1 - .045, z1 - .03)], .018, 5)
    return K.parts
def emblem(l):
    K = Kit(); n = (32, 12)[l]; y, z, r = 3.60, .60, .31; K.look(*IRON); K.tube([(0, 3.99, .10), (0, 3.99, .96)], .013, 5 if l == 0 else 3)
    if l == 0:
        for d in (-.16, .16): K.tube([(0, 3.99, z + d), (0, y + np.sqrt(r * r - d * d), z + d)], .006, 4)
        K.tube([(0, 3.72, .12), (0, 3.80, .20), (0, 3.97, .28)], .009, 4)
    K.look((1, 1, 1), .4, 30); K.lathe((-.028, y, z), (1, 0, 0), [(0, r), (.056, r)], n, 30., caps=False); a = np.arange(n) / n * 2 * np.pi
    for s in (1, -1): P = np.c_[np.full(n, .028 * s), y + r * np.sin(a), z + r * np.cos(a)]; T = np.array([(0, i, i + 1) for i in range(1, n - 1)]); c = np.cross(P[T[0, 1]] - P[T[0, 0]], P[T[0, 2]] - P[T[0, 0]])[0]; K.parts.append(dict(P=P, N=np.tile([float(s), 0, 0], (n, 1)), T=T if c * s > 0 else T[:, ::-1], k=((1, 1, 1), .35, 29), uv=np.c_[.5 - s * (P[:, 2] - z) / r * .5, .5 - (P[:, 1] - y) / r * .5]))
    return K.parts
def sheets(K, w, d, y0, y1, k):
    """front and sides as single sheets seen from both sides"""
    for A, B, n in (((-w, d), (w, d), (0, 1)), ((w, d), (w, 0.), (1, 0)), ((-w, 0.), (-w, d), (-1, 0))):
        L = np.hypot(A[0] - B[0], A[1] - B[1]); P = np.array([(A[0], y0, A[1]), (B[0], y0, B[1]), (B[0], y1, B[1]), (A[0], y1, A[1])]); uv = np.array([(0, y0), (L, y0), (L, y1), (0, y1)])
        for s in (1, -1): K.parts.append(dict(P=P, N=np.tile([s * n[0], 0., s * n[1]], (4, 1)), T=np.array([(0, 1, 2), (0, 2, 3)])[:, ::s], k=k, uv=uv))
def rails(K, w, d, l, y0=.08, y1=1.02, step=.108, r=.0085, wall=0.):
    """railing around a platform: front at z = d, half width w"""
    if l: return sheets(K, w, d, y0 - .01, y1 + .012, (IRON[0], step * 2, 24))
    K.look(*IRON); K.box((0, y1, d), (w + .012, .012, .020)); K.box((0, y0, d), (w, .009, .012)); n = int(2 * w / step) if l == 0 else 9; m = max(int((d - wall) / step), 1) if l == 0 else 3
    for s in (1, -1): K.box((s * w, y1, (d + wall) / 2), (.020, .012, (d - wall) / 2)); K.box((s * w, y0, (d + wall) / 2), (.012, .009, (d - wall) / 2))
    def bar(x, z, q=r):
        o = [(x - q, z - q), (x + q, z - q), (x + q, z + q), (x - q, z + q)]; K.grid([[(a, y0, b) for a, b in o], [(a, y1, b) for a, b in o]], True, (False, False), 20.)
    for i in range(n + 1): x = -w + 2 * w * i / n; bar(x, d, r * (1.7 if i in (0, n) else (1. if l == 0 else 1.25)))
    for i in range(1, m): [bar(s * w, wall + (d - wall) * i / m, r if l == 0 else r * 1.25) for s in (1, -1)]
def balcony(l):
    K = Kit(); w, d = 1.0, .92; K.look(*STONE); K.box((0, -.06, d / 2 + .02), (w + .05, .055, d / 2 + .05), bev=.012 if l == 0 else 0)
    if l == 0:
        K.box((0, -.145, d / 2 - .01), (w, .03, d / 2), bev=.01)
        for s in (1, -1): K.grid([[(s * .72 + a, -.175 - b, z) for z, b in ((.02, .0), (.62, .0), (.60, .07), (.30, .13), (.10, .30), (.02, .34))] for a in (-.07, .07)], True, (True, True), 30.)
    else: [K.grid([[(s * .72 + a, -.115 - b, z) for z, b in ((.02, .0), (.62, .0), (.02, .38))] for a in (-.07, .07)], True, (True, True), 30.) for s in (1, -1)]
    rails(K, w, d - .02, l); return K.parts
def loggia(l):
    """balcony with a solid parapet and a handrail on top"""
    K = Kit(); w, d = 1.0, 1.08; b = .012 if l == 0 else 0
    if l: K.look((1, 1, 1), .8, 18); K.box((0, -.08, d / 2 + .04), (w + .055, .072, d / 2 + .05)); sheets(K, w + .055, d + .09, -.10, .866, ((1, 1, 1), .8, 18)); K.look((.30, .31, .32), .42, 0); K.box((0, 1.02, d + .035), (w + .03, .016, .022)); return K.parts
    K.look((1, 1, 1), .8, 18); K.box((0, -.075, d / 2 + .02), (w + .05, .07, d / 2 + .05), bev=b); K.box((0, .355, d + .040), (w + .056, .512, .05), bev=b)
    for s in (1, -1): K.box((s * (w + .008), .355, d / 2), (.05, .512, d / 2 - .005), bev=b)
    K.look((.30, .31, .32), .42, 0); K.box((0, 1.02, d + .035), (w + .03, .016, .022))
    for s in (1, -1): K.box((s * (w - .005), 1.02, d / 2), (.022, .016, d / 2))
    if l == 0: [K.box((x, .94, d + .035), (.012, .08, .012)) for x in (-w + .05, -.33, .33, w - .05)]
    return K.parts
def glass(l):
    """balcony with a balustrade of glass"""
    K = Kit(); w, d = 1.0, 1.08; b = .012 if l == 0 else 0; K.look((1, 1, 1), .8, 18); K.box((0, -.075, d / 2 + .02), (w + .05, .07, d / 2 + .05), bev=b); K.look((.30, .31, .32), .42, 0); K.box((0, 1.05, d), (w + .02, .016, .026))
    for s in (1, -1): K.box((s * w, 1.05, d / 2), (.026, .016, d / 2)); K.box((s * w, .52, d), (.014, .52, .014)); l or K.box((s * w, .52, .03), (.014, .52, .014))
    if l == 0: [K.box((x, .52, d - .012), (.014, .52, .012)) for x in (-.34, .34)]
    if l: sheets(K, w, d, .10, .98, ((.105, .135, .125), .08, 19)); return K.parts
    G = Kit(); G.look((.105, .135, .125), .08, 19)
    for x, h in ((-.67, .31), (0, .31), (.67, .31)): G.box((x, .55, d), (h, .43, .005))
    for s in (1, -1): G.box((s * w, .55, d / 2), (.005, .43, d / 2 - .06))
    return K.parts, G.parts
def escape(l):
    """one storey (3.15 m) of a fire escape: platform with a hatch, railing, flight of steps up to the next one"""
    K = Kit(); w, d = 1.80, 1.02; K.look(*IRON)
    if l == 0:
        for i in range(10): z = .07 + i * .100; b = z > .52; K.box(((-.42 if b else 0), -.012, z), (w - (.42 if b else 0), .010, .026))
        for x in (-1.75, -.6, .6, 1.75): K.box((x, -.045, d / 2), (.018, .024, d / 2))
    else: K.box((0, -.015, .28), (w, .012, .24)); K.box((-.42, -.015, .76), (w - .42, .012, .24))
    K.box((0, -.035, d), (w + .02, .035, .012)); [K.box((s * w, -.035, d / 2), (.012, .035, d / 2)) for s in (1, -1)]
    if l == 0:
        for x in (-1.5, 1.5): K.tube([(x, -.06, d - .08), (x, -.75, .02)], .014, 4)                     # struts
    rails(K, w, d - .01, l, .10, 1.0, .20, .008); a, b = np.array([-1.10, 0., .77]), np.array([.98, 3.12, .77])
    for z in (.55, .98): K.grid([[p + [0, s, z - .77] for s in (-.09, .05)] for p in (a, b)] + [[p + [.012, s, z - .765] for s in (-.09, .05)] for p in (b, a)], deg=20., orient=False); K.grid([[p + [0, s, z - .77] for s in (.05, -.09)] for p in (a, b)], deg=20., orient=False)
    n = 13 if l == 0 else 5
    for i in range(1, n): p = a + (b - a) * i / n; K.box(p, (.10 if l == 0 else .14, .008, .21))
    if l == 0: K.tube([a + [.12, .85, .21], b + [.02, .55, .21]], .011, 4); [K.tube([a + (b - a) * t + [.02, 0, .21], a + (b - a) * t + [.11, .82, .21]], .007, 3) for t in (.08, .5, .85)]
    return K.parts
def pipe(l): K = Kit(); K.look(*ZINC); K.lathe((0, 0, .085), (0, 1, 0), [(0, .052), (1, .052)], (10, 4)[l], 50., caps=False); return K.parts
def aircon(l, rust=False):
    """the scanned unit as a box that carries its picture (acfront.py), on brackets"""
    K = Kit(); x, y, n = TILE["acr" if rust else "ac"]; K.look((1, 1, 1), .55, 15); K.box((0, .335, .185), (.377, .246, .145), bev=.012 if l == 0 else 0); p = K.parts[0]; f = p["N"][:, 2] > .5; u = np.where(f, .5 + p["P"][:, 0] / .754, .86 + p["P"][:, 2] * .15); v = np.where(f, .5 - (p["P"][:, 1] - .335) / .492, .5 - (p["P"][:, 1] - .335) * .8); p["uv"] = np.c_[(x + np.clip(u, .004, .996) * n) / AW, (y + np.clip(v, .004, .996) * n) / AH]
    if l == 0:
        K.look((.25, .25, .25), .6, 0)
        for s in (1, -1): K.box((s * .27, .070, .17), (.016, .014, .17)); K.box((s * .27, -.01, .010), (.016, .10, .008)); K.tube([(s * .27, -.08, .02), (s * .27, .06, .26)], .009, 4)
        K.look((.33, .32, .29), .7, 0); K.tube([(.30, .30, .03), (.42, .24, .025), (.43, -.05, .02), (.43, -.55, .02)], .017, 5)
    return K.parts
def hydrant(l): return turn([part(p, "hydrant", .45) for p in scan("fire_hydrant").parts() if "aged" not in p[0] and not (l and "chain" in p[0])], 0.)
def aged(l): return turn([part(p, "aged", .6) for p in scan("fire_hydrant").parts() if "aged" in p[0] and not (l and "chain" in p[0])], 0.)
def box1(l): return turn([part(p, "box1", .55) for p in scan("utility_box_01").parts()], 0.)
def box2(l): return turn([part(p, "box2", .55) for p in scan("utility_box_02").parts()], 0.)
def bags(l):
    b = turn([part(p, "bag", .22) for p in scan("trashbag").parts()], 0.); o = []
    for x, z, y, a, s in ((-.38, .02, 0, .3, 1.25), (.30, .10, 0, 2.1, 1.35), (-.02, -.30, 0, 4.0, 1.15), (.92, -.02, 0, 5.2, 1.1), (-.05, -.02, .50, 1.2, 1.0)): o += [dict(p, P=p["P"] * s + [x, y, z]) for p in shift(b, (0, 0, 0), a)]
    return o
def cover(l): return turn([part(p, "car", .8) for p in scan("covered_car").parts() if not (l and "wheel" in p[0])], 0.)
MAKE = dict(awning=awning, emblem=emblem, balcony=balcony, loggia=loggia, glass=glass, escape=escape, pipe=pipe, aircon=aircon, acrust=lambda l: aircon(l, True), hydrant=hydrant, aged=aged, box1=box1, box2=box2, bags=bags, cover=cover)
ERR = dict(hydrant=((.004, 1500), (.03, 260)), aged=((.004, 1500), (.03, 260)), box1=((.004, 500), (.08, 60)), box2=((.004, 560), (.08, 70)), bags=((.02, 1800), (.12, 260)), cover=((.02, 2200), (.10, 420)))
if __name__ == "__main__":
    R = sys.argv[1]; OUT = sys.argv[2]; os.makedirs(OUT, exist_ok=True); names = sys.argv[3:] or ["atlas"] + list(MAKE)
    if "atlas" in names: atlas(OUT + "/fit.png"); names.remove("atlas")
    from auto import glb
    for name in names:
        for l in (0, 1):
            raw = MAKE[name](l); pane = None
            if isinstance(raw, tuple): raw, pane = raw
            for p in raw: p.setdefault("tag", "")
            if l == 0 or name not in ERR: P = np.concatenate([p["P"] for p in raw]); o = np.cumsum([0] + [len(p["P"]) for p in raw]); V = Vis(P, np.concatenate([p["T"] + a for p, a in zip(raw, o)]), res=360, n=96)
            e, t = ERR.get(name, ((0, 0), (0, 0)))[l]; q = simp(raw, V, e, target=t, loose=True, aw=.5 if l == 0 else .22); hm(f"{OUT}/{name}_{l}.hm", [pack(q)] + ([pack([dict(p, ao=np.ones(len(p["P"])), uv=None) for p in pane], "pane")] if pane else [])); glb(f"{OUT}/{name}_{l}.glb", q); print(name, l, "size", np.ptp(np.concatenate([p["P"] for p in q]), 0).round(2).tolist(), "raw", sum(len(p["T"]) for p in raw), "->", sum(len(p["T"]) for p in q), flush=True)
