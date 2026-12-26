"""props.py out_dir [names]: street furniture. Lamp posts, signals, signs, benches, bins and the shelter are modelled here; chairs, tables, menu boards, scooters, planters, bollards and
old lanterns come from the Amazon Lumberyard Bistro (CC BY 4.0). Vertex data as for the vehicles, UV2: place in one shared atlas. Kinds: 0 plain, 3 metal, 11 dark glass, 12 textured, 13 textured with cut-out,
14 textured gloss, 21 lamp glass, 31-33 red, amber, green, 34/35 lights for people on foot. Things stand on y = 0; +z is the side of the street or of the viewer."""
import sys, os, numpy as np; H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H, H + "/../veh"]
from common import Vis, _f, ct, weld, hm; from kit import Kit, rot; import bistro as B; from PIL import Image, ImageDraw, ImageFont
TILE = dict(chair=(0, 0, 512), table=(512, 0, 512), menu=(1024, 0, 512), vespa=(1536, 0, 512), flower=(0, 512, 512), hedge=(512, 512, 512), pot=(1024, 512, 256), bollard=(1280, 512, 256), box=(1024, 768, 256), barrier=(1280, 768, 256), cross=(1536, 512, 256), park=(1792, 512, 256), stop=(1536, 768, 256), limit=(1792, 768, 256)); AW, AH = 2048, 1024
SRC = dict(chair="Wood/Paris_Chair_01", table="Wood/Paris_Table_Terrace", menu="Miscellaneous/MenuSign_01", vespa="Miscellaneous/Vespa", flower="Nature/Foliage_Paris_Flowers", hedge="Nature/Foliage_Bux_Hedges46", pot="Stone/Plantpots", bollard="Metal/Bollards", box="Metal/ElectricBox", barrier="Metal/Sidewalkbarrier")
def sign(k, n=1024):
    im = Image.new("RGBA", (n, n), (120, 124, 128, 255)); d = ImageDraw.Draw(im); f = lambda s: ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", int(s * n)); q = lambda *a: [v * n for v in a]; blue, red, white, black = (18, 74, 150), (178, 20, 26), (236, 238, 238), (16, 16, 18)
    if k in ("cross", "park"): d.rectangle(q(0, 0, 1, 1), fill=white); d.rounded_rectangle(q(.03, .03, .97, .97), .06 * n, fill=blue)
    if k == "park": d.text(q(.5, .5), "P", font=f(.78), fill=white, anchor="mm")
    if k == "cross":
        d.polygon(q(.5, .10, .92, .86, .08, .86), fill=white); d.ellipse(q(.475, .28, .555, .36), fill=black); d.line(q(.515, .36, .49, .56), fill=black, width=int(.062 * n)); d.line(q(.49, .55, .40, .76), fill=black, width=int(.045 * n), joint="curve"); d.line(q(.495, .55, .585, .64, .60, .77), fill=black, width=int(.045 * n), joint="curve"); d.line(q(.51, .40, .41, .47, .39, .56), fill=black, width=int(.032 * n), joint="curve"); d.line(q(.515, .40, .60, .49, .66, .52), fill=black, width=int(.032 * n), joint="curve")
        for x in (.20, .34, .48, .62, .76): d.rectangle(q(x - .03, .79, x + .05, .83), fill=black)
    if k == "stop": d.rectangle(q(0, 0, 1, 1), fill=red); d.ellipse(q(.0, .0, 1, 1), fill=red); d.ellipse(q(.10, .10, .90, .90), fill=blue); [d.line(q(*l), fill=red, width=int(.10 * n)) for l in ((.20, .20, .80, .80), (.80, .20, .20, .80))]
    if k == "limit": d.rectangle(q(0, 0, 1, 1), fill=red); d.ellipse(q(.13, .13, .87, .87), fill=white); d.text(q(.5, .5), "50", font=f(.42), fill=black, anchor="mm")
    return im
def atlas(path):
    W = Image.new("RGBA", (AW, AH))
    for k, (x, y, s) in TILE.items():
        im = Image.open(f"{B.R}/Textures/{SRC[k]}_BaseColor.dds").convert("RGBA") if k in SRC else sign(k)
        if k != "hedge": im.putalpha(255)
        else:
            a = np.asarray(im).astype(float); w = a[..., 3:] / 255; m = (a[..., :3] * w).sum((0, 1)) / w.sum(); a[..., :3] = a[..., :3] * w + m * (1 - w); im = Image.fromarray(np.uint8(a))        # no light fringe around the leaves
        if k == "vespa": a = np.asarray(im).copy(); w = (a[..., :3].min(-1) > 250)[..., None]; a[..., :3] = np.where(w, [120, 120, 122], a[..., :3]); im = Image.fromarray(a)
        W.paste(im.resize((s, s), Image.LANCZOS), (x, y))
    W.save(path)
def tex(name, mats, tile, kind, rough=.6, near=None, r=9e9, wrap=False):
    """parts of a Bistro scene file as one mesh with atlas coordinates; near + r pick one of several"""
    out = []; x, y, s = TILE[tile] if tile else (0, 0, 0)
    for m, P, N, U, I in B.building(name):
        if m not in mats or (near is not None and np.linalg.norm((P.min(0) + P.max(0))[[0, 2]] / 2 - near) > r): continue
        T = I.reshape(-1, 3); P, N, U = P[T.reshape(-1)].astype(float), N[T.reshape(-1)].astype(float), U[T.reshape(-1)].astype(float); T = np.arange(len(P)).reshape(-1, 3)
        if wrap: c = np.floor(U[T].mean(1)); U = U - np.repeat(c, 3, 0)
        U = np.clip(U, .002, .998); g = np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]]); f = (g * N[T].mean(1)).sum(1).sum() < 0; out.append(dict(P=P, N=N, T=T[:, ::-1] if f else T, k=((1, 1, 1), rough, kind), uv=np.c_[(x + U[:, 0] * s) / AW, (y + U[:, 1] * s) / AH] if tile else None))
    assert out, (name, mats); return out
def move(parts, f, n=None):
    return [dict(p, P=f(p["P"]), N=(n or f)(p["N"]) if n else p["N"]) for p in parts]
def turn(parts, a, c=None, floor=True):
    """centre on the origin, turn about y, set on the floor"""
    A = np.concatenate([p["P"] for p in parts]); c = (A.min(0) + A.max(0)) / 2 if c is None else np.asarray(c, float); c[1] = A[:, 1].min() if floor else 0; R = rot((0, 1, 0), a); return [dict(p, P=(p["P"] - c) @ R.T, N=p["N"] @ R.T) for p in parts]
def shift(parts, d, a=0.): R = rot((0, 1, 0), a); return [dict(p, P=p["P"] @ R.T + d, N=p["N"] @ R.T) for p in parts]
def square(parts, hi=None, q=None):
    """angle that makes the footprint (of what lies between the heights hi) as narrow as possible in x"""
    A = np.concatenate([p["P"] for p in parts]); A = A - A.min(0); A = A[(A[:, 1] > hi[0]) & (A[:, 1] < hi[1])] if hi else A; t = np.radians(np.arange(0, 180, .5)); w = [np.ptp(A[:, 0] * np.cos(b) + A[:, 2] * np.sin(b)) for b in t]; return t[int(np.argmin(w))]
def simp(parts, V, err, prune=True, uvw=2.2, target=0, loose=False, aw=1.):
    """decimation with normals, texture coordinates and occlusion as attributes"""
    out = []; g = {}
    for p in parts: g.setdefault((p["k"], p.get("uv") is None), []).append(p)
    for (k, plain), l in g.items():
        o = np.cumsum([0] + [len(q["P"]) for q in l]); P = np.concatenate([q["P"] for q in l]).astype(float); N = np.concatenate([q["N"] for q in l]).astype(float); T = np.concatenate([q["T"] + a for q, a in zip(l, o)]); U = np.zeros((len(P), 2)) - 1. if plain else np.concatenate([q["uv"] for q in l])
        key = np.concatenate([np.round(P * 1e4), np.round(N * 30), np.round(U * 4096)], 1).astype(np.int64); _, f, inv = np.unique(key, axis=0, return_index=True, return_inverse=True); T = inv.reshape(-1)[T]; T = T[(T[:, 0] != T[:, 1]) & (T[:, 1] != T[:, 2]) & (T[:, 0] != T[:, 2])]; P, N, U = P[f], N[f], U[f]; A = V.ao(P, N, .4)
        if err > 0:
            at = np.c_[N, U * uvw * 8, A].astype(np.float32).copy(order="C"); w = np.array([err * 5] * 3 + [err * 6 * (.12 if loose else 1.)] * 2 + [err * 5], np.float32) * aw; I = T.reshape(-1).astype(np.uint32).copy(); v = P.astype(np.float32).copy(order="C"); d = np.zeros_like(I); e = ct.c_float(0); n = _f(d.ctypes.data, I.ctypes.data, len(I), v.ctypes.data, len(v), 12, at.ctypes.data, 24, w.ctypes.data, 6, None, target * 3, err, 4 | (8 if prune else 0) | (32 if loose else 0), ct.byref(e)); T = d[:n].reshape(-1, 3).astype(np.int64)
        if not len(T): continue
        u, j = np.unique(T, return_inverse=True); out.append(dict(P=P[u], N=N[u], T=j.reshape(-1, 3), k=k, uv=None if plain else U[u], ao=np.clip(A[u], 0, 1)))
    return out
def pack(parts, name="body"):
    P = np.concatenate([p["P"] for p in parts]); N = np.concatenate([p["N"] for p in parts]); C = np.concatenate([np.c_[np.tile(np.sqrt(p["k"][0]), (len(p["P"]), 1)), p["ao"]] for p in parts]); U = np.concatenate([np.tile([p["k"][1], p["k"][2]], (len(p["P"]), 1)) for p in parts]); U2 = np.concatenate([p["uv"] if p.get("uv") is not None else np.zeros((len(p["P"]), 2)) - 1. for p in parts]); o = np.cumsum([0] + [len(p["P"]) for p in parts]); return (name, P, N, U, np.concatenate([p["T"] + o[i] for i, p in enumerate(parts)]), C, U2)
STEEL = ((.30, .31, .32), .42, 3); DARK = ((.030, .032, .034), .45, 0); GREEN = ((.018, .040, .030), .40, 0); BLACK = ((.012, .012, .013), .55, 0); WOOD = (.20, .105, .048)
def plate(tile, w, z, y, disc=False, h=None):
    """sign facing +z"""
    x0, y0, s = TILE[tile]; h = h or w
    if disc: a = np.arange(28) / 28 * 2 * np.pi; o = np.c_[np.cos(a), np.sin(a)] * .5
    else: r = .07; o = np.array([(sx * (.5 - r) + r * np.cos(t), sy * (.5 - r) + r * np.sin(t)) for sx, sy, t0 in ((1, 1, 0), (-1, 1, 1), (-1, -1, 2), (1, -1, 3)) for t in (t0 + np.linspace(0, 1, 5)) * np.pi / 2])
    n = len(o); P = np.c_[o[:, 0] * w, o[:, 1] * h + y, np.full(n, z)]; T = np.array([(0, i, i + 1) for i in range(1, n - 1)]); uv = np.c_[(x0 + (.5 + o[:, 0] * .985) * s) / AW, (y0 + (.5 - o[:, 1] * .985) * s) / AH]; N = np.tile([0., 0, 1], (n, 1)); return [dict(P=P, N=N, T=T, k=((1, 1, 1), .35, 14), uv=uv), dict(P=P - [0, 0, .004], N=-N, T=T[:, ::-1], k=((.32, .33, .34), .5, 3))]
# --- lamps: the lit head hangs over the street (+z)
def lamp(l):
    K = Kit(); n = (14, 6)[l]; K.look(*STEEL); K.lathe((0, 0, 0), (0, 1, 0), [(0, .16), (.03, .16), (.045, .105), (.9, .100), (.95, .086), (4., .070), (8.1, .048)] if l == 0 else [(0, .11), (.9, .1), (8.1, .048)], n, 30.)
    a = np.linspace(0, 1, 9 if l == 0 else 4); K.tube(np.c_[a * 0, 8.05 + .80 * np.sin(a * np.pi / 2), 1.75 * a ** 1.5], np.linspace(.048, .033, len(a)), 10 if l == 0 else 4)
    if l == 0: K.look((.27, .28, .29), .45, 3); K.box((0, .62, .098), (.046, .15, .005), bev=.003); K.look(*STEEL); K.lathe((0, 8.02, 0), (0, 1, 0), [(0, .056), (.05, .058), (.06, .05)], n, 30.)
    K.look((.20, .205, .21), .38, 0); K.box((0, 8.885, 2.02), (.135, .045, .36), rot((1, 0, 0), .06), .03 if l == 0 else 0, taper=.62)
    if l == 0: K.lathe((0, 8.92, 1.86), (0, 1, 0), [(0, .05), (.055, .05), (.065, .03)], 8, 30.)
    K.look((1., .80, .52), .2, 21); K.box((0, 8.838, 2.05), (.105, .008, .27), rot((1, 0, 0), .06)); return K.parts
def lantern(l):
    if l == 1:
        A = np.concatenate([p["P"] for p in lantern(0)]); ys = np.array([0, .10, .35, .55, .95, 1.2, 2.2, 3.2, 3.55, 3.8, 4.0, 4.35, 4.55, A[:, 1].max()]) * A[:, 1].max() / A[:, 1].max(); r = np.hypot(A[:, 0], A[:, 2]); K = Kit(); K.look((.021, .027, .026), .42, 0)
        rr = [float(np.percentile(r[np.abs(A[:, 1] - y) < .09], 72)) if (np.abs(A[:, 1] - y) < .09).sum() > 4 else .05 for y in ys]; K.lathe((0, 0, 0), (0, 1, 0), [(float(y), max(q, .012)) for y, q in zip(ys, rr)], 6, 60.); K.look((1., .74, .42), .2, 21); K.lathe((0, 4.22, 0), (0, 1, 0), [(0, .07), (.12, .115), (.30, .10), (.36, .04)], 6, 60.); return K.parts
    P = tex("S1Lamps", ["Streetlight_Metal"], None, 0, .42, near=(3.23, -69.13), r=.12); P = [dict(p, k=((.021, .027, .026), .42, 0)) for p in P]; g = tex("S1Lamps", ["Emissive_StreeLight"], None, 0, .2, near=(3.2, -69.13), r=.25); g = [dict(p, k=((1., .74, .42), .2, 21)) for p in g]; P += g; return turn(P, 0., np.append(np.concatenate([p["P"] for p in P])[:, :1].mean(), [0, 0]) * 0 + [(P[0]["P"][:, 0].min() + P[0]["P"][:, 0].max()) / 2, 0, (P[0]["P"][:, 2].min() + P[0]["P"][:, 2].max()) / 2])
def head(K, c, l, ax="z", big=1.):
    """three lights in a housing that looks towards +z"""
    x, y, z = c; r = .10 * big; K.look(*BLACK); K.box((x, y, z), (.155 * big, .47 * big, .10 * big), bev=.03 if l == 0 else 0)
    if l == 0: K.box((x, y, z - .05), (.24 * big, .56 * big, .006), bev=.004)
    for i, k in enumerate((31, 32, 33)):
        yy = y + (.30 - .30 * i) * big; zz = z + .10 * big; K.look(((.30, .02, .015), (.32, .15, .01), (.01, .22, .10))[i], .15, k); K.lathe((x, yy, zz), (0, 0, 1), [(0, r), (.012, r * .7), (.016, 0.)] if l == 0 else [(.004, r), (.005, 0)], 16 if l == 0 else 6, 60.)
        if l == 0:                                                               # visor
            K.look(*BLACK); a = np.linspace(-.25 * np.pi, 1.25 * np.pi, 13); K.grid([[(x + (r + .008) * np.cos(t), yy + (r + .008) * np.sin(t), zz + d * (1. if q else .0)) for t in a] for q, d in ((0, 0), (1, .13 * big))], deg=60., orient=False); p = K.parts[-1]; K.parts.append(dict(p, N=-p["N"], T=p["T"][:, ::-1]))
def ped(K, c, l):
    """red and green figure, looking towards -x"""
    x, y, z = c; K.look(*BLACK); K.box((x, y, z), (.09, .22, .12), bev=.02 if l == 0 else 0)
    for i, k in enumerate((34, 35)):
        yy = y + .10 - .20 * i; K.look(((.30, .02, .015), (.01, .22, .10))[i], .2, k); K.box((x - .092, yy, z), (.004, .078, .085))
def signal(l, arm):
    K = Kit(); n = (12, 5)[l]; K.look((.16, .165, .17), .45, 3)
    if arm:
        K.lathe((0, 0, 0), (0, 1, 0), [(0, .19), (.04, .19), (.05, .115), (6.05, .080)] if l == 0 else [(0, .12), (6.05, .08)], n, 30.); a = np.linspace(0, 1, 7 if l == 0 else 2); K.tube(np.c_[-6.2 * a, 5.75 + .35 * a ** .8, a * 0], np.linspace(.075, .04, len(a)), 8 if l == 0 else 4); head(K, (-5.55, 5.62, .10), l, big=1.12); head(K, (-2.4, 5.45, .10), l, big=1.12)
    else: K.lathe((0, 0, 0), (0, 1, 0), [(0, .13), (.03, .13), (.04, .062), (3.62, .055), (3.66, .03)] if l == 0 else [(0, .065), (3.6, .055)], n, 30.)
    head(K, (0, 3.02 if not arm else 3.1, .19 if arm else .16), l); ped(K, (-.17, 2.25, 0), l)
    if l == 0: K.look((.55, .40, .02), .45, 0); K.box((-.02, 1.08, .085), (.045, .09, .035), bev=.012); K.look(*STEEL); K.box((-.09, 2.25, 0), (.05, .02, .02)); K.box((0, 3.05, .09), (.03, .25, .05))
    return K.parts
def bench(l):
    K = Kit(); K.mir = True; K.look(*BLACK); x = .72
    prof = [(.30, .0), (.27, .20), (.29, .40), (-.02, .415), (-.10, .42), (-.21, .84)]
    K.tube([(x, y, z) for z, y in prof], .020 if l == 0 else .025, 7 if l == 0 else 4); K.tube([(x, y, z) for z, y in ((-.30, 0), (-.20, .20), (-.08, .41))], .020 if l == 0 else .025, 7 if l == 0 else 4)
    if l == 0: K.tube([(x, y, z) for z, y in ((.28, .40), (.31, .56), (.24, .64), (-.13, .64))], .016, 7); K.box((x, .008, .30), (.03, .008, .045)); K.box((x, .008, -.30), (.03, .008, .045))
    K.mir = False; r = np.random.default_rng(4); f = lambda: np.array(WOOD) * r.uniform(.75, 1.25)
    if l == 0:
        for i in range(5): K.look(f(), .55, 0); K.box((0, .445 + .012 * abs(i - 2) / 2, .27 - .082 * i), (.90, .017, .034), bev=.007)
        for i in range(4): t = i / 3; K.look(f(), .55, 0); K.box((0, .53 + .28 * t, -.118 - .068 * t), (.90, .034, .014), rot((1, 0, 0), -.21), .006)
    else: K.look(WOOD, .55, 0); K.box((0, .445, .10), (.90, .017, .20)); K.box((0, .67, -.15), (.90, .17, .014), rot((1, 0, 0), -.21))
    return K.parts
def bin_(l):
    K = Kit(); n = (22, 8)[l]; K.look(*GREEN); K.lathe((0, 0, 0), (0, 1, 0), [(0, .20), (.05, .20), (.06, .235), (.70, .27), (.715, .285), (.74, .285), (.75, .27)] if l == 0 else [(0, .2), (.06, .235), (.74, .285)], n, 30.)
    if l == 0:
        K.look((.012, .025, .019), .5, 0)
        for a in np.arange(22) / 22 * 2 * np.pi: K.box((.262 * np.cos(a), .385, .262 * np.sin(a)), (.007, .29, .014), rot((0, 1, 0), -a) @ rot((0, 0, 1), -.045))
        K.look(*BLACK); K.lathe((0, .70, 0), (0, 1, 0), [(.0, .26), (.18, .24)], n, 30.); K.look(*GREEN); [K.box((.246 * np.cos(a), .86, .246 * np.sin(a)), (.012, .09, .035), rot((0, 1, 0), -a)) for a in np.arange(4) * np.pi / 2 + .4]
    K.lathe((0, .92 if l == 0 else .74, 0), (0, 1, 0), [(0, .285), (.02, .29), (.07, .25), (.115, .12), (.12, 0)] if l == 0 else [(0, .27), (.18, .285), (.30, .1)], n, 40.)
    return K.parts
def post(l, *plates):
    K = Kit(); K.look((.36, .37, .38), .4, 3); K.lathe((0, 0, 0), (0, 1, 0), [(0, .032), (2.95, .032), (2.96, .0)] if l == 0 else [(0, .035), (2.95, .035)], 10 if l == 0 else 4, 50.); return K.parts + [q for p in plates for q in plate(*p[:1], p[1], .040, p[2], p[3])]
def shelter(l):
    K = Kit(); K.look((.050, .054, .058), .40, 3); b = .01 if l == 0 else 0
    for x in (-1.9, 1.9):
        for z in (-.70, .62): K.box((x, 1.20, z), (.035, 1.20, .035), bev=b)
    K.box((0, 2.44, 0), (2.10, .055, .92), bev=b * 2); K.look((.38, .39, .40), .5, 3); K.box((0, 2.51, 0), (2.02, .02, .84)); K.look((.95, .96, 1.), .3, 21); K.box((0, 2.378, .1), (1.7, .006, .05)); K.look((.050, .054, .058), .40, 3)
    for y in (.18, 2.30): K.box((0, y, -.70), (1.9, .022, .022))
    K.look(np.array(WOOD) * .9, .5, 0); K.box((-.35, .47, -.42), (1.05, .022, .17), bev=b); K.look((.050, .054, .058), .4, 3)
    for x in (-1.1, .4): K.box((x, .23, -.45), (.02, .23, .12))
    K.box((1.9, 1.22, -.04), (.075, .98, .62), bev=b * 2); K.look((.55, .60, .66), .25, 22)           # poster case, lit from inside
    for s in (1, -1): K.box((1.9 + s * .078, 1.22, -.04), (.003, .90, .54))
    G = Kit(); G.look((.5, .6, .6), .05, 0)
    for c, h in (((0, 1.24, -.70), (1.86, 1.03, .004)), ((-1.9, 1.24, -.04), (.004, 1.03, .62))): G.box(c, h)
    return K.parts, G.parts
def chair(l=0):
    p = tex("BistroProps_Props", ["Paris_Chair_01"], "chair", 12, .5, near=C0, r=.02); a = square(p); p = turn(p, a); A = np.concatenate([q["P"] for q in p]); b = A[A[:, 1] > .9].mean(0); t = np.arctan2(b[0], b[2]); return turn(p, -np.round(t / (np.pi / 2)) * np.pi / 2)        # the back is at +z, whoever sits looks to -z
C0 = None
def table(l=0): return turn(tex("BistroProps_Props", ["Paris_Table_Terrace"], "table", 12, .45, near=T0, r=.02), 0.)
def build(name, l):
    if name == "lamp": return lamp(l)
    if name == "lantern": return lantern(l)
    if name == "signals": return signal(l, False)
    if name == "gantry": return signal(l, True)
    if name == "bench": return bench(l)
    if name == "bin": return bin_(l)
    if name == "shelter": return shelter(l)
    if name in ("cross", "park"): return post(l, (name, .60, 2.55, False))
    if name in ("stop", "limit"): return post(l, (name, .60, 2.55, True))
    if name == "terrace":
        t, c = table(), chair(); return t + shift(c, (.05, 0, .74), .12) + shift(c, (-.08, 0, -.76), np.pi - .15)
    if name == "chair": return chair()
    if name == "menu": p = tex("BistroProps_Props", ["MenuSign_01"], "menu", 12, .6, near=(-.6, -4.8), r=.8)[:1]; return turn(p, square(p) + np.pi / 2)
    if name == "vespa": p = tex("BistroProps_Props", ["Vespa", "Vespa_Headlight", "Vespa_Odometer", "Windows_Glass"], "vespa", 14, .32, near=(-3.1, -1.1), r=.9, wrap=True); return turn(p, square(p, (.0, .25)))
    if name == "planter":
        p = turn(tex("BistroProps", ["PlantPots"], "pot", 12, .85, near=P0, r=.02), 0.); q = tex("BistroProps", ["Foliage_Hedges"], "hedge", 13, .8, near=H0, r=.02); A = q[0]["P"]; c = (A.min(0) + A.max(0)) / 2; return p + [dict(k, P=(k["P"] - c) * .92 + [0, .74, 0]) for k in q]
    if name == "flowers":
        p = tex("BistroProps", ["SideWalkBarrier"], "barrier", 12, .5, near=F0, r=.3)[:1]; q = tex("BistroProps", ["Foliage_Paris_Flowers"], "flower", 12, .8, near=F1, r=.3)[:1]; a = square(p); A = p[0]["P"]; c = (A.min(0) + A.max(0)) / 2; b = q[0]["P"]; d = (b.min(0) + b.max(0)) / 2; q = [dict(k, P=k["P"] - d + [c[0], 0 + A[:, 1].max() + .02, c[2]]) for k in q]; return turn(p + q, a + np.pi / 2, c)
    if name == "bollard":
        p = tex("S2Details", ["Bollards"], "bollard", 12, .55); A = p[0]["P"]; x = A[:, 0]; T = p[0]["T"]; m = x[T].mean(1) < x.min() + .5; u, j = np.unique(T[m], return_inverse=True); q = dict(p[0], P=A[u], N=p[0]["N"][u], uv=p[0]["uv"][u], T=j.reshape(-1, 3)); return turn([q], 0.)
    if name == "cabinet": p = tex("S2Details", ["Paris_ElectricBox"], "box", 12, .5); return turn(p, square(p))
ERR = dict(lamp=(0, 0), signals=(0, 0), gantry=(0, 0), bench=(0, 0), bin=(0, 0), shelter=(0, 0), cross=(0, 0), park=(0, 0), stop=(0, 0), limit=(0, 0), lantern=(.0024, .07), terrace=(.0022, .035), chair=(.0014, .014), menu=(.0016, .015), vespa=(.0022, .016), planter=(.004, .03), flowers=(.004, .03), bollard=(.0012, .012), cabinet=(.0005, .01))
def first(name, mat): m = [(P.min(0) + P.max(0))[[0, 2]] / 2 for q, P, N, U, I in B.building(name) if q == mat]; return m
if __name__ == "__main__":
    OUT = sys.argv[1]; os.makedirs(OUT, exist_ok=True); C0 = first("BistroProps_Props", "Paris_Chair_01")[0]; T0 = first("BistroProps_Props", "Paris_Table_Terrace")[0]; P0 = first("BistroProps", "PlantPots")[0]; H0 = first("BistroProps", "Foliage_Hedges")[0]; F0 = first("BistroProps", "SideWalkBarrier")[0]; F1 = first("BistroProps", "Foliage_Paris_Flowers")[0]
    names = sys.argv[2:] or list(ERR)
    if "atlas" in names or len(sys.argv) < 3: atlas(OUT + "/props.png"); names = [n for n in names if n != "atlas"]
    from auto import glb
    for name in names:
        for l in (0, 1):
            raw = build(name, l); pane = None
            if name == "shelter": raw, pane = raw
            if l == 0: P = np.concatenate([p["P"] for p in raw]); o = np.cumsum([0] + [len(p["P"]) for p in raw]); V = Vis(P, np.concatenate([p["T"] + a for p, a in zip(raw, o)]), res=420, n=96)
            q = simp(raw, V, ERR[name][l]); S = [pack(q)]
            if pane: S.append(pack([dict(p, ao=np.ones(len(p["P"])), uv=None) for p in pane], "pane"))
            hm(f"{OUT}/{name}_{l}.hm", S); glb(f"{OUT}/{name}_{l}.glb", q); print(name, l, "size", np.ptp(P, 0).round(2).tolist(), "raw", sum(len(p["T"]) for p in raw), "->", sum(len(p["T"]) for p in q))
