"""auto.py out/ [name ...] : everyday vehicles for the traffic (own models): hatchback, saloon, estate, SUV, pickup, van, bus.
A body is two stacks of level curves (closed outlines seen from above at rising heights): the tub up to the belt line and the greenhouse up to the roof, each closed by a crowned cap.
Windows, lamps, grille and panel gaps are cut exactly along outlines given on the unrolled surface. Nose at -z, ground at y = 0. Wheel vertices carry their centre in UV2 so that the shader can turn them."""
from kit import *
from kit import _smooth
import json, shapely
from shapely.geometry import Polygon, LineString, box as rect, Point
from shapely import affinity as aff
from shapely.ops import unary_union as union
from scipy.interpolate import PchipInterpolator as Pchip, LinearNDInterpolator as Lin
# --- materials: colour, roughness, kind (see common.py)
MAT = dict(paint=((1, 1, 1), .10, 1), glass=((.010, .013, .014), .03, 11), black=((.016, .016, .017), .55, 8), gloss=((.008, .008, .009), .10, 11), chrome=((.60, .61, .63), .14, 3), lamp=((.80, .84, .88), .05, 4), tail=((.36, .008, .006), .10, 5), amber=((.50, .16, .01), .12, 6), gap=((.004, .004, .004), .9, 8), liner=((.010, .010, .010), .95, 8),
    white=((.72, .73, .72), .30, 0), plate=((.62, .63, .60), .45, 0), tyre=((.020, .020, .020), .9, 8), rim=((.50, .51, .53), .26, 3), dark=((.03, .03, .032), .4, 0), disc=((.36, .36, .37), .4, 3), red=((.42, .010, .008), .2, 0), led=((.95, .42, .03), .4, 7), house=((.05, .055, .06), .08, 11), trim=((.10, .10, .105), .5, 8), enamel=((1, 1, 1), .22, 14), lens=((.50, .50, .51), .12, 11))
IDS = list(MAT); HOLE = 99
# --- level curves
def quarter(a, b, p, n, k=.45):
    """superellipse from the middle of the front (0, -b) round the corner to the side (a, 0); points crowd where it turns"""
    u = np.linspace(0, np.pi / 2, 4001); x = a * np.sin(u) ** (2 / p); z = -b * np.cos(u) ** (2 / p); d = np.hypot(np.diff(x), np.diff(z)); L = np.r_[0, np.cumsum(d)]; h = np.unwrap(np.arctan2(np.diff(z), np.diff(x))); t = np.r_[0, np.cumsum(np.abs(np.diff(h, prepend=h[0])))]; w = (1 - k) * L / L[-1] + k * t / max(t[-1], 1e-9); i = np.linspace(0, 1, n); return np.interp(i, w, x), np.interp(i, w, z)
def levels(rows, zs, zc, nf, nr, m):
    """rows: half width, front z, rear z, front and rear exponent, heights at the stations zs (the first and last follow the ends) -> grid of points, rows bottom to top"""
    S = []
    for a, zf, zr, pf, pr, *ys in rows:
        x0, z0 = quarter(a, zc - zf, pf, nf); x1, z1 = quarter(a, zr - zc, pr, nr); x = np.r_[x0, x1[::-1][1:]]; z = np.r_[z0, -z1[::-1][1:]] + zc; s = np.array(zs, float); s[0], s[-1] = min(zf, s[1] - .05), max(zr, s[-2] + .05); S.append(np.stack([x, Pchip(s, ys)(z), z], 1))
    S = np.array(S); L = np.r_[0, np.cumsum(np.linalg.norm(np.diff(S, axis=0), axis=2).mean(1))]; q = []
    for i in range(len(L) - 1): k = max(int(round((L[i + 1] - L[i]) / L[-1] * m)), 2); q += list(np.linspace(L[i], L[i + 1], k, endpoint=False))
    q = np.array(q + [L[-1]]); return Pchip(L, S, axis=0)(q), q
def cap(row, crown, n, rim=.42):
    """closes a level curve with ever smaller outlines round a spine; crown(z) is the height in the middle"""
    x, y, z = row.T; zf, zr = z.min(), z.max(); k = np.linspace(0, 1, n + 1)[1:, None]; X = x * (1 - k); Z = z + (np.clip(z, zf + rim, zr - rim) - z) * k; o = np.argsort(z, kind="stable"); W = np.maximum(np.interp(Z, z[o], x[o]), 1e-3); return np.stack([X, np.interp(Z, z[o], y[o]) + crown(Z) * (1 - np.clip(X / W, 0, 1) ** 2), Z], 2)
class Skin:
    """right half of a surface as triangles with smooth normals, unrolled coordinates per vertex, a label (material) and a zone per triangle"""
    def __init__(s, G, U, Z, deg=38.):
        m, n = G.shape[:2]; i = np.arange(m * n).reshape(m, n); a, b, c, d = i[:-1, :-1].ravel(), i[:-1, 1:].ravel(), i[1:, 1:].ravel(), i[1:, :-1].ravel(); T = np.concatenate([np.stack([a, c, b], 1), np.stack([a, d, c], 1)]); z = np.repeat(np.asarray(Z), n - 1); z = np.r_[z, z]
        P = G.reshape(-1, 3).astype(float); U = np.asarray(U, float).reshape(-1, 2); F = np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]]); k = np.linalg.norm(F, axis=1) > 1e-9; T, z = T[k], z[k]; n = len(P); Q = np.concatenate([P, P * [-1, 1, 1]]); T2 = np.concatenate([T, T[:, ::-1] + n]); F = np.cross(Q[T2[:, 1]] - Q[T2[:, 0]], Q[T2[:, 2]] - Q[T2[:, 0]]); A = np.linalg.norm(F, axis=1); F = F / A[:, None]
        _, inv = np.unique(np.round(Q * 5000).astype(np.int64), axis=0, return_inverse=True); inv = inv.reshape(-1).astype(np.int64); O = _smooth(inv, T2.astype(np.int64), F, A, np.cos(np.radians(deg)), int(inv.max()) + 1)[:len(T)]; O /= np.maximum(np.linalg.norm(O, axis=2, keepdims=True), 1e-9)
        s.N = O.reshape(-1, 3); s.P = P[T.reshape(-1)]; s.U = U[T.reshape(-1)]; s.T = np.arange(len(s.P)).reshape(-1, 3); s.L = np.zeros(len(T), int); s.Z = z
    def paint(s, shape, label, q=None, zone=None, only=None, over=None):
        """cuts the outline into the triangles and labels what lies inside. q: other coordinates than the unrolled ones (rear: from the middle of the rear, side, plan), only: function of points and normals of a triangle, over: labels that may be replaced"""
        if shape.is_empty: return s
        lab = HOLE if label == "hole" else IDS.index(label); q = s.U if q is None else np.stack([s.S - s.U[:, 0], s.U[:, 1]], 1) if q == "rear" else s.P[:, [2, 1]] if q == "side" else s.P[:, [0, 2]]; tri = q[s.T]; b = shape.bounds; ar = ((tri[:, 1, 0] - tri[:, 0, 0]) * (tri[:, 2, 1] - tri[:, 0, 1]) - (tri[:, 2, 0] - tri[:, 0, 0]) * (tri[:, 1, 1] - tri[:, 0, 1])) / 2; c = (tri.max(1) >= [b[0], b[1]]).all(1) & (tri.min(1) <= [b[2], b[3]]).all(1) & (np.abs(ar) > 1e-10) & (s.L != HOLE)
        if zone is not None: c &= s.Z == zone
        if only is not None: c &= only(s.P[s.T].mean(1), s.N[s.T].mean(1))
        if over is not None: c &= np.isin(s.L, [IDS.index(x) for x in over])
        k = np.where(c)[0]
        if not len(k): return s
        shapely.prepare(shape); g = shapely.polygons(tri[k]); inn = shapely.contains(shape, g); touch = shapely.intersects(shape, g) & ~inn; s.L[k[inn]] = lab; gone = np.zeros(len(s.T), bool); P, N, U, T, L, Z = [], [], [], [], [], []; o = len(s.P)
        for i, a in zip(k[touch], g[touch]):
            x = a.intersection(shape)
            if x.area < a.area * 1e-4: continue
            if x.area > a.area * .9999: s.L[i] = lab; continue
            gone[i] = True
            for piece, l in ((x, lab), (a.difference(shape), s.L[i])):
                for h in getattr(piece, "geoms", [piece]):
                    if h.geom_type != "Polygon" or h.area < a.area * 1e-5: continue
                    v, t = fill(h); w = bary(tri[i], v); j = s.T[i]; t = t if ar[i] > 0 else t[:, ::-1]; P.append(w @ s.P[j]); m = w @ s.N[j]; N.append(m / np.maximum(np.linalg.norm(m, axis=1, keepdims=True), 1e-9)); U.append(w @ s.U[j]); T.append(t + o); L += [l] * len(t); Z += [s.Z[i]] * len(t); o += len(v)
        if P: s.P = np.concatenate([s.P, *P]); s.N = np.concatenate([s.N, *N]); s.U = np.concatenate([s.U, *U]); s.T = np.concatenate([s.T[~gone], *T]); s.L = np.r_[s.L[~gone], np.array(L, int)]; s.Z = np.r_[s.Z[~gone], np.array(Z, int)]
        return s
    def parts(s, tag, small=()):
        o = []
        for l in np.unique(s.L):
            if l == HOLE: continue
            P, N, T = compact(s.P, s.N, s.T[s.L == l]); N = N.copy(); N[np.abs(P[:, 0]) < 1e-5, 0] = 0; N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9); o.append(dict(P=P, N=N, T=T, k=MAT[IDS[l]], tag=tag + ("|small" if IDS[l] in small else "")))
        return o
def fill(h):
    import mapbox_earcut as me
    R = [np.array(h.exterior.coords)[:-1, :2]] + [np.array(r.coords)[:-1, :2] for r in h.interiors]; v = np.concatenate(R); t = me.triangulate_float64(v, np.cumsum([len(r) for r in R]).astype(np.uint32)).reshape(-1, 3).astype(np.int64); a = v[t]; f = (a[:, 1, 0] - a[:, 0, 0]) * (a[:, 2, 1] - a[:, 0, 1]) - (a[:, 2, 0] - a[:, 0, 0]) * (a[:, 1, 1] - a[:, 0, 1]); return v, np.where((f > 0)[:, None], t, t[:, ::-1])
def bary(t, v):
    a, b, c = t; d = (b[0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (b[1] - a[1]); u = ((v[:, 0] - a[0]) * (c[1] - a[1]) - (c[0] - a[0]) * (v[:, 1] - a[1])) / d; w = ((b[0] - a[0]) * (v[:, 1] - a[1]) - (v[:, 0] - a[0]) * (b[1] - a[1])) / d; return np.stack([1 - u - w, u, w], 1)
def rnd(pts, r=0.): p = Polygon(pts); return p.buffer(-r, quad_segs=5).buffer(r, quad_segs=5) if r else p
def seam(pts, w=.0032, r=0.):
    l = LineString(pts)
    if r: l = LineString(round_line(pts, r))
    return l.buffer(w, cap_style="flat", join_style="mitre")
def round_line(pts, r, n=5):
    p = np.asarray(pts, float); o = [p[0]]
    for a, b, c in zip(p[:-2], p[1:-1], p[2:]):
        u = a - b; v = c - b; lu, lv = np.linalg.norm(u), np.linalg.norm(v); d = min(r, lu * .45, lv * .45); q0, q1 = b + u / lu * d, b + v / lv * d; o += [(1 - t) ** 2 * q0 + 2 * t * (1 - t) * b + t * t * q1 for t in np.linspace(0, 1, n)]
    return np.array(o + [p[-1]])
def step(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
def sculpt(G, o):
    """hollows the doors between the wheels and draws a crease, so that the wings stand out"""
    if "hollow" not in o: return G
    d, y0, h, z0, z1, cy, cd = o["hollow"]; G = G.copy(); x, y, z = G[..., 0], G[..., 1], G[..., 2]; w = step(z0 - .22, z0 + .22, z) * (1 - step(z1 - .25, z1 + .25, z)) * step(.55, .8, x / o["tub"][3][0]); G[..., 0] = x - d * w * np.exp(-((y - y0) / h) ** 2) + cd * w * np.exp(-((y - cy) / .035) ** 2); return G
class Body:
    """the two stacks of a vehicle"""
    def __init__(s, o):
        s.o = o; zs, zc = o["zs"], o.get("zc", 0.); G, q = levels(o["tub"], zs, zc, 34, 34, 34); G = sculpt(G, o); s.zc = zc; s.mid = G[np.abs(G[:, 34, 1] - o.get("mid", .55)).argmin()]; d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(s.mid, axis=0), axis=1))]; s.S = d[-1]; cr = Pchip(*np.array(o["crown"]).T, extrapolate=False); crown = lambda z: np.nan_to_num(cr(np.clip(z, cr.x[0], cr.x[-1])))
        s.crown = crown; top = cap(G[-1], crown, 9); fl = cap(G[0], lambda z: 0 * z, 4)[::-1]; m = len(G); s.G = G; U = [np.stack([d, np.zeros_like(d)], 1)] * len(fl) + [np.stack([d, r[:, 1]], 1) for r in G] + [np.stack([d, r[:, 1]], 1) for r in top]
        s.tub = Skin(np.concatenate([fl, G, top]), np.array(U), [2] * len(fl) + [0] * (m - 1) + [1] * len(top)); side = G.reshape(-1, 3); k = side[:, 0] > o.get("tubx", .5); s.sx = Lin(side[k][:, [2, 1]], side[k][:, 0]); s.d = d; s.tub.S = s.S
        H, q = levels(o["glass"], o["gs"], o.get("gc", .3), 34, 34, 20); e = np.r_[0, np.cumsum(np.linalg.norm(np.diff(H[0], axis=0), axis=1))]; s.H = H; s.e = e; s.E = e[-1]; s.q = q; s.h = q[-1]; rc = Pchip(*np.array(o["roof"]).T, extrapolate=False); rf = cap(H[-1], lambda z: np.nan_to_num(rc(np.clip(z, rc.x[0], rc.x[-1]))), 9); s.roofy = lambda z: np.interp(z, H[-1][:, 2], H[-1][:, 1]) + np.nan_to_num(rc(np.clip(z, rc.x[0], rc.x[-1])))
        U = [np.stack([e, np.full(len(e), v)], 1) for v in q] + [np.stack([e, np.full(len(e), 9.)], 1)] * len(rf); s.top = Skin(np.concatenate([H, rf]), np.array(U), [0] * (len(H) - 1) + [1] * len(rf)); s.top.S = s.E; t = np.gradient(H[0], axis=0); s.ang = np.degrees(np.arctan2(t[:, 2], t[:, 0]))      # 0: faces the front, 90: the side, 180: the rear
        g = H.reshape(-1, 3); k = g[:, 0] > o.get("tubx", .5) * .8; s.gx = Lin(g[k][:, [2, 1]], g[k][:, 0])
    def sa(s, a): return float(np.interp(a, s.ang, s.e))                                 # unrolled position where the greenhouse faces this way
    def sz(s, z): i = len(s.e) // 2; j = np.argsort(s.H[0][:, 2]); return float(np.interp(z, s.H[0][j, 2], s.e[j]))
    def at(s, t, y, rear=False):
        """point and normal on the tub at the unrolled position t (from the middle of the front or rear) and height y"""
        t = s.S - t if rear else t; P = np.array([[np.interp(t, s.d, r[:, i]) for i in range(3)] for r in s.G]); p = np.array([np.interp(y, P[:, 1], P[:, i]) for i in range(3)]); h = .02; a = np.array([np.interp(y, P[:, 1], [np.interp(t + h, s.d, r[:, i]) for r in s.G]) - np.interp(y, P[:, 1], [np.interp(t - h, s.d, r[:, i]) for r in s.G]) for i in range(3)]); b = np.array([np.interp(y + h, P[:, 1], P[:, i]) - np.interp(y - h, P[:, 1], P[:, i]) for i in range(3)]); n = np.cross(b, a); return p, n / np.linalg.norm(n)
SIDE = lambda P, N: N[:, 0] > .45
def circ(x, y, r, n=20): return Point(x, y).buffer(r, quad_segs=n // 4)
# --- wheels: outer face towards +x, centre at the origin
def wheel(r, rr, w, style="five", lod=0):
    K = Kit(); h = w / 2
    if lod == 2: K.look(*MAT["tyre"]); K.lathe((0, 0, 0), (1, 0, 0), [(-h, rr), (-h * .8, r), (h * .8, r), (h, rr)], 12, 60.); K.look((.20, .20, .21), .4, 0); K.lathe((0, 0, 0), (1, 0, 0), [(h * .85, rr), (h * .86, rr * .5), (h * .8, .0)], 12, 80.); return K.parts
    n = 36 if lod == 0 else 18; K.look(*MAT["tyre"]); t = r - rr
    K.lathe((0, 0, 0), (1, 0, 0), [(-h + .004, rr), (-h, rr + t * .45), (-h + .010, r - .022), (-h + .030, r - .005), (-h * .45, r), (h * .45, r), (h - .030, r - .005), (h - .010, r - .022), (h, rr + t * .45), (h - .002, rr + .012), (h - .010, rr)] if lod == 0 else [(-h, rr), (-h + .012, r - .010), (h - .012, r - .010), (h, rr + t * .4), (h - .006, rr)], n, 42., caps=False)
    if style == "bus": K.look((.30, .30, .31), .45, 3); K.lathe((0, 0, 0), (1, 0, 0), [(h - .010, rr), (h - .016, rr - .02), (h - .10, rr - .035), (h - .13, rr * .62), (h - .125, rr * .50), (h - .03, rr * .46), (h - .02, rr * .30), (h - .015, 0)], n, 40.)
    elif style == "steel":
        K.look((.34, .35, .36), .38, 0); K.lathe((0, 0, 0), (1, 0, 0), [(h - .006, rr), (h - .012, rr - .012), (h - .020, rr * .80), (h - .008, rr * .60), (h - .006, rr * .30), (h - .010, 0)], n, 40.)
        if lod == 0:
            K.look(*MAT["liner"])
            for a in np.arange(8) / 8 * 2 * np.pi: K.lathe((h - .0165, rr * .80 * np.cos(a), rr * .80 * np.sin(a)), (1, 0, 0), [(0, .020), (.0035, .019)], 10, 20.)
    else:
        K.look(*MAT["liner"]); K.lathe((0, 0, 0), (1, 0, 0), [(h - .085, rr - .022), (h - .088, .0)] if lod else [(-h + .02, rr - .026), (h - .115, rr - .030), (h - .118, .0)], n, 40.); K.look(*MAT["rim"])
        if lod == 0:
            K.lathe((0, 0, 0), (1, 0, 0), [(h - .010, rr + .001), (h - .003, rr - .002), (h - .004, rr - .010), (h - .016, rr - .016), (h - .055, rr - .024), (h - .115, rr - .030)], n, 40., caps=False); K.look(*MAT["disc"]); K.lathe((h - .105, 0, 0), (1, 0, 0), [(0, rr * .74), (.012, rr * .74), (.013, rr * .36), (.03, rr * .34)], 28, 30.); K.look((.09, .09, .095), .5, 0); K.box((h - .078, rr * .40, rr * .38), (.030, .042, .040), rot((1, 0, 0), .78), .012)
        else: K.lathe((0, 0, 0), (1, 0, 0), [(h - .006, rr), (h - .010, rr - .020), (h - .085, rr - .022)], n, 40., caps=False)
        K.look(*MAT["rim"]); N = dict(five=5, ten=10, seven=7, twin=5)[style]; q = np.linspace(.040, rr - .006, 5 if lod == 0 else 3); tw = [-.13, .13] if style == "twin" else [0.]
        for i in range(N):
            for o in tw:
                a = i / N * 2 * np.pi + .3; S = []
                for ro in q:
                    f = (ro - q[0]) / (q[-1] - q[0]); wd = (dict(five=.030, ten=.013, seven=.021, twin=.015)[style]) * (1.18 - .42 * f + .30 * f ** 4); xf = h - .030 + .022 * f ** 1.6 - (.012 if f > .98 else 0); b_ = a + o * (.55 + .45 * f); e = np.array([0, np.cos(b_), np.sin(b_)]); u = np.array([0, -np.sin(b_), np.cos(b_)]); X = np.array([1., 0, 0]); c = e * ro
                    S.append([c + u * wd + X * (xf - .032), c + u * wd + X * (xf - .006), c + u * wd * .72 + X * xf, c - u * wd * .72 + X * xf, c - u * wd + X * (xf - .006), c - u * wd + X * (xf - .032)] if lod == 0 else [c + u * wd + X * (xf - .02), c + u * wd * .9 + X * xf, c - u * wd * .9 + X * xf, c - u * wd + X * (xf - .02)])
                K.grid(S, False, deg=38., orient=False); p = K.parts[-1]; m = (p["N"][:, 0] * 1.).mean()
                if m < 0: p["N"] = -p["N"]; p["T"] = p["T"][:, ::-1]
        K.lathe((0, 0, 0), (1, 0, 0), [(h - .06, .052), (h - .024, .052), (h - .016, .044), (h - .015, .030), (h - .017, 0)], 18 if lod == 0 else 8, 38.); K.look(*MAT["house"]); 
        if lod == 0: K.lathe((0, 0, 0), (1, 0, 0), [(h - .0155, .028), (h - .0135, .026), (h - .013, 0)], 16, 30.)
    return K.parts
def wheels(o, lod):
    out = []
    for z, r, w, x in o["wheels"]:
        for p in wheel(r, o["rim"] * r, w, o.get("wstyle", "five"), lod):
            for m in (1, -1):
                P = p["P"] * [m, 1, 1] + [m * x, r, z]; out.append(dict(P=P, N=p["N"] * [m, 1, 1], T=p["T"] if m > 0 else p["T"][:, ::-1], k=p["k"], tag="wheel", u2=(z, m * (np.floor(x * 100) + r))))
    return out
def arch(b, K, z, r, yc, inner, kind, lod, lip=.030, gap=.052):
    """round opening with a rolled lip, and the dark wheel house behind it"""
    R = r + gap; b.tub.paint(circ(z, yc, R, 72), "hole", "side", zone=0, only=SIDE); b.tub.paint(rect(inner, z - R, 3, z + R), "hole", "plan", zone=2); ys = b.o.get("sill", .22) + .02; f = np.arcsin(np.clip((ys - yc) / R, -1, 1)); n = {0: 33, 1: 15, 2: 9}[lod]; ph = np.linspace(f, np.pi - f, n); c, s = np.cos(ph), np.sin(ph)
    def X(q):
        v = b.sx(z + q * c, yc + q * s); g = ~np.isnan(v); return np.interp(np.arange(n), np.where(g)[0], v[g])
    x0 = X(R + lip); L = [(R + lip, .0, x0), (R + lip * .55, lip * .28, X(R + lip * .55)), (R + .003, lip * .34, X(R + .003)), (R - .005, lip * .15, None), (R - .007, -.055, None)]
    if lod == 2: L = [(R + lip * .3, .004, X(R + lip * .3)), (R - .005, .0, None), (R - .007, -.10, None)]
    S = []; last = None
    for q, d, x in L: last = x if x is not None else last; S.append(np.stack([last + d, yc + q * s, z + q * c], 1))
    K.look(*MAT[kind]); K.mir = True; K.grid(S, deg=40., orient=False, tag="arch"); K.look(*MAT["liner"]); e = S[-1]; i = e.copy(); i[:, 0] = inner; K.grid([e, i], deg=40., orient=False, tag="arch"); m = i.copy(); m[:, 1] = np.minimum(i[:, 1], yc); K.grid([i, m], deg=40., orient=False, tag="arch"); K.mir = False
# --- reduction: the whole vehicle at once, so that neighbouring materials stay together
def reduce(parts, V, err, prune=0, aow=1.):
    g = {}
    for p in parts: g.setdefault((p["k"], p.get("u2")), []).append(p)
    parts = [dict(P=np.concatenate([q["P"] for q in l]), N=np.concatenate([q["N"] for q in l]), T=np.concatenate([q["T"] + o for q, o in zip(l, np.cumsum([0] + [len(q["P"]) for q in l]))]), k=k, **({"u2": u} if u else {})) for (k, u), l in g.items()]; P, N, A, I, W = [], [], [], [], []; o = 0
    for i, p in enumerate(parts):
        q, n, t = weld(np.asarray(p["P"], float), np.asarray(p["N"], float), p["T"]); P.append(q); N.append(n); A.append(V.ao(q, n, .35)); I.append(t + o); W.append(np.full(len(q), i)); o += len(q)
    P, N, A, I, W = np.concatenate(P), np.concatenate(N), np.concatenate(A), np.concatenate(I), np.concatenate(W); idx = I.reshape(-1).astype(np.uint32).copy(); v = P.astype(np.float32).copy(order="C"); at = np.c_[N, A].astype(np.float32).copy(order="C"); w = np.array([err * 6] * 3 + [err * 5 * aow], np.float32); d = np.zeros_like(idx); e = ct.c_float(0)
    k = _f(d.ctypes.data, idx.ctypes.data, len(idx), v.ctypes.data, len(v), 12, at.ctypes.data, 16, w.ctypes.data, 4, None, 0, err, 4 | prune, ct.byref(e)); T = d[:k].reshape(-1, 3).astype(np.int64); out = []
    for i, p in enumerate(parts):
        t = T[W[T[:, 0]] == i]
        if not len(t): continue
        u, j = np.unique(t, return_inverse=True); out.append(dict(p, P=P[u], N=N[u], T=j.reshape(-1, 3), ao=np.clip(A[u], 0, 1)))
    return out
from common import _f
def pack(parts):
    """-> name, P, N, UV, T, COLOR, UV2"""
    P = np.concatenate([p["P"] for p in parts]); N = np.concatenate([p["N"] for p in parts]); C = np.concatenate([np.c_[np.tile(np.sqrt(p["k"][0]), (len(p["P"]), 1)), p["ao"]] for p in parts]); U = np.concatenate([np.tile([p["k"][1], p["k"][2]], (len(p["P"]), 1)) for p in parts]); U2 = np.concatenate([np.tile(p.get("u2", (0., 0.)), (len(p["P"]), 1)) for p in parts]); o = np.cumsum([0] + [len(p["P"]) for p in parts]); return ("body", P, N, U, np.concatenate([p["T"] + o[i] for i, p in enumerate(parts)]), C, U2)
def glb(path, parts, paint=(.30, .02, .02)):
    """preview for any glTF viewer"""
    import struct; J = dict(asset=dict(version="2.0"), scene=0, scenes=[dict(nodes=[0])], nodes=[dict(mesh=0)], meshes=[dict(primitives=[])], materials=[], accessors=[], bufferViews=[], buffers=[]); B = b""
    def acc(a, t, ty):
        nonlocal B; b = a.tobytes(); J["bufferViews"].append(dict(buffer=0, byteOffset=len(B), byteLength=len(b))); B += b + b"\0" * (-len(b) % 4); d = dict(bufferView=len(J["bufferViews"]) - 1, componentType=t, count=len(a), type=ty)
        if ty == "VEC3": d.update(min=a.min(0).tolist(), max=a.max(0).tolist())
        J["accessors"].append(d); return len(J["accessors"]) - 1
    for p in parts:
        c, r, k = p["k"]; c = paint if k in (1, 14) else c; J["materials"].append(dict(pbrMetallicRoughness=dict(baseColorFactor=[*map(float, c), 1.], metallicFactor=1. if k == 3 else (.35 if k == 1 else 0.), roughnessFactor=max(float(r), .08)), emissiveFactor=[.5, .5, .5] if k == 4 else [0, 0, 0])); a = p.get("ao", np.ones(len(p["P"])))
        J["meshes"][0]["primitives"].append(dict(attributes=dict(POSITION=acc(np.asarray(p["P"], np.float32), 5126, "VEC3"), NORMAL=acc(np.asarray(p["N"], np.float32), 5126, "VEC3"), COLOR_0=acc(np.repeat(a[:, None], 3, 1).astype(np.float32), 5126, "VEC3")), indices=acc(np.asarray(p["T"]).reshape(-1).astype(np.uint32), 5125, "SCALAR"), material=len(J["materials"]) - 1))
    J["buffers"] = [dict(byteLength=len(B))]; j = json.dumps(J).encode(); j += b" " * (-len(j) % 4); open(path, "wb").write(struct.pack("<III", 0x46546C67, 2, 28 + len(j) + len(B)) + struct.pack("<II", len(j), 0x4E4F534A) + j + struct.pack("<II", len(B), 0x004E4942) + B)
# --- the vehicles: level curves are (half width, front z, rear z, front exponent, rear exponent, heights at the stations)
CARS = {}
CARS["hatch"] = dict(wheels=[(-1.25, .317, .205, .780), (1.31, .317, .205, .780)], rim=.71, wstyle="twin", sill=.20, zs=[-2.05, -1.55, -.95, 0., 1.2, 2.05], hollow=(.020, .56, .17, -.72, .82, .735, .006),
    tub=[(.760, -1.86, 1.86, 4.2, 6, .205, .20, .19, .19, .20, .27), (.838, -1.985, 1.955, 4.0, 6, .215, .205, .195, .195, .205, .285), (.870, -2.030, 2.015, 4.0, 6, .33, .33, .33, .33, .34, .40), (.886, -2.050, 2.040, 4.0, 6, .50, .51, .52, .53, .54, .56), (.882, -2.040, 2.040, 4.0, 6, .625, .68, .72, .75, .77, .75), (.870, -2.010, 2.025, 4.0, 6, .705, .785, .845, .875, .90, .885), (.850, -1.965, 1.990, 4.0, 6, .745, .835, .900, .930, .955, .965), (.806, -1.885, 1.955, 4.0, 6, .768, .862, .925, .955, .982, 1.0)],
    crown=[(-1.9, .0), (-1.6, .045), (-.95, .062), (0, .03), (2., .0)], gs=[-1.02, -.4, .3, 1.1, 1.95], gc=.45,
    glass=[(.802, -1.03, 1.945, 3.4, 6, .945, .925, .945, .965, .985), (.772, -.815, 1.880, 3.5, 6, 1.075, 1.065, 1.085, 1.10, 1.115), (.722, -.565, 1.790, 3.7, 6, 1.215, 1.215, 1.24, 1.245, 1.24), (.652, -.335, 1.690, 4.0, 6, 1.335, 1.355, 1.375, 1.365, 1.345), (.600, -.225, 1.625, 4.2, 6, 1.383, 1.413, 1.428, 1.412, 1.385), (.545, -.150, 1.585, 4.2, 6, 1.402, 1.440, 1.453, 1.435, 1.403)],
    roof=[(-.2, .006), (.2, .020), (1.0, .020), (1.6, .0)], shield=(52, 70), dlo=[(1.60, .030), (1.40, -.115)], pillars=[(.235, .045), (1.10, .014)], back=(133, .07, -.16), doors=(-.80, .235, 1.18), yh=(.80, .84), mirror=(-.62, .945), wipers=True,
    face=[("black", [(-1, .600), (.42, .618), (.50, .650), (.44, .682), (-1, .682)], .010, 2), ("black", [(-1, .245), (.60, .255), (.67, .30), (.56, .42), (-1, .42)], .03, 2), ("black", [(.75, .275), (.93, .31), (.92, .42), (.78, .45)], .02, 1), ("house", [(.46, .632), (.70, .618), (.98, .690), (1.10, .772), (.95, .768), (.62, .725), (.46, .698)], .012, 2), ("lamp", [(.49, .643), (.70, .630), (.95, .697), (.94, .708), (.70, .642), (.49, .655)], 0, 1)],
    eyes=[(.605, .683, .024), (.735, .697, .026)], tails=[("tail", [(.50, .775), (.78, .770), (1.04, .845), (1.02, .925), (.80, .935), (.52, .905)], .015, 2), ("white", [(.53, .80), (.70, .795), (.70, .825), (.53, .825)], 0, 0), ("amber", [(.72, .795), (.86, .81), (.86, .84), (.72, .825)], 0, 0), ("black", [(-1, .285), (.64, .285), (.74, .35), (.62, .43), (-1, .43)], .02, 2), ("red", [(.64, .462), (.80, .47), (.80, .492), (.64, .484)], 0, 0)],
    gate=[(-1, .505), (.50, .505), (.60, .60), (.63, .80), (.60, .99)], plates=(.505, .665), pipe=[(.52, .275)], slats=[.63, .652], badge=(.735, .80))
SAL = dict(wheels=[(-1.42, .335, .225, .805), (1.40, .335, .225, .805)], rim=.72, wstyle="five", sill=.19, zs=[-2.34, -1.7, -1.02, .1, 1.35, 2.38], hollow=(.024, .55, .17, -.86, .90, .725, .006),
    tub=[(.790, -2.12, 2.16, 4.2, 6, .20, .19, .18, .18, .19, .27), (.872, -2.26, 2.28, 4.0, 6, .205, .195, .185, .185, .20, .285), (.904, -2.315, 2.345, 4.0, 6, .32, .32, .32, .32, .33, .39), (.920, -2.340, 2.375, 4.0, 6, .48, .50, .51, .52, .53, .55), (.916, -2.325, 2.380, 4.0, 6, .60, .66, .70, .73, .76, .77), (.904, -2.290, 2.370, 4.0, 6, .675, .760, .820, .850, .885, .930), (.882, -2.240, 2.340, 4.0, 6, .710, .805, .875, .905, .940, 1.000), (.838, -2.150, 2.290, 4.0, 6, .730, .830, .900, .930, .968, 1.035)],
    crown=[(-2.2, .0), (-1.8, .045), (-1.02, .06), (0, .03), (1.7, .03), (2.0, .034), (2.3, .0)], gs=[-1.08, -.4, .3, 1.0, 1.75], gc=.35,
    glass=[(.832, -1.09, 1.76, 3.4, 4.5, .925, .905, .925, .945, .995), (.802, -.86, 1.57, 3.5, 4.5, 1.055, 1.045, 1.065, 1.080, 1.110), (.750, -.59, 1.35, 3.7, 4.6, 1.195, 1.195, 1.215, 1.220, 1.225), (.680, -.34, 1.13, 4.0, 5, 1.315, 1.335, 1.350, 1.340, 1.325), (.628, -.22, 1.01, 4.2, 5, 1.362, 1.392, 1.403, 1.388, 1.372), (.572, -.14, .94, 4.2, 5, 1.382, 1.418, 1.430, 1.412, 1.392)],
    roof=[(-.2, .006), (.3, .020), (.8, .016), (1., .0)], shield=(52, 70), dlo=[(1.27, .030), (1.02, -.115)], pillars=[(.27, .042)], back=(136, .035, -.085), doors=(-.90, .27, 1.16), yh=(.775, .815), mirror=(-.68, .915), wipers=True,
    face=[("black", [(-1, .455), (.36, .455), (.44, .50), (.40, .665), (-1, .665)], .03, 2), ("black", [(-1, .235), (.62, .245), (.72, .29), (.60, .385), (-1, .385)], .03, 2), ("black", [(.80, .26), (1.0, .29), (.98, .39), (.83, .42)], .02, 1), ("house", [(.45, .590), (.72, .588), (1.04, .660), (1.17, .737), (.98, .728), (.66, .688), (.45, .672)], .012, 2), ("lamp", [(.48, .600), (.72, .600), (1.02, .669), (1.01, .680), (.72, .612), (.48, .612)], 0, 1), ("chrome", [(-1, .450), (.365, .450), (.452, .497), (.408, .672), (-1, .672)], .03, 1)],
    eyes=[(.600, .647, .025), (.745, .660, .026)], tails=[("tail", [(.42, .855), (.80, .845), (1.12, .885), (1.10, .945), (.80, .955), (.42, .930)], .012, 2), ("white", [(.45, .872), (.62, .868), (.62, .890), (.45, .894)], 0, 0), ("amber", [(.66, .867), (.82, .864), (.82, .886), (.66, .888)], 0, 0), ("black", [(-1, .285), (.66, .285), (.78, .34), (.66, .40), (-1, .40)], .02, 2), ("red", [(.70, .455), (.86, .463), (.86, .483), (.70, .475)], 0, 0)],
    gate=[(-1, .655), (.40, .655), (.55, .70), (.60, .86), (.66, .99)], plates=(.325, .745), pipe=[(.60, .275)], slats=[.485, .515, .545, .575, .605, .635], badge=(.700, .90))
CARS["saloon"] = SAL
CARS["estate"] = dict(SAL, wstyle="ten", zs=SAL["zs"], crown=[(-2.2, .0), (-1.8, .045), (-1.02, .06), (0, .03), (2.3, .0)], gs=[-1.08, -.4, .3, 1.3, 2.28], gc=.5,
    glass=[(.832, -1.09, 2.285, 3.4, 6, .925, .905, .925, .955, 1.02), (.802, -.86, 2.225, 3.5, 6, 1.055, 1.045, 1.065, 1.085, 1.13), (.750, -.59, 2.145, 3.7, 6, 1.195, 1.195, 1.215, 1.225, 1.24), (.680, -.34, 2.055, 4.0, 6, 1.315, 1.335, 1.355, 1.350, 1.34), (.628, -.22, 1.99, 4.2, 6, 1.362, 1.392, 1.410, 1.402, 1.382), (.572, -.14, 1.95, 4.2, 6, 1.382, 1.418, 1.437, 1.427, 1.402)],
    roof=[(-.2, .006), (.3, .020), (1.3, .020), (1.95, .0)], dlo=[(1.98, .035), (1.80, -.115)], pillars=[(.27, .042), (1.22, .035)], back=(133, .06, -.15), rails=(-.05, 1.75), gate=[(-1, .655), (.52, .655), (.64, .72), (.68, .90), (.66, 1.02)],
    face=SAL["face"][1:3] + [("house", [(.50, .575), (.76, .575), (1.04, .650), (1.15, .735), (.96, .722), (.68, .680), (.50, .668)], .012, 2), ("lamp", [(.955, .655), (1.02, .672), (1.11, .727), (1.05, .722)], 0, 1), ("black", [(-1, .520), (.43, .530), (.50, .575), (.47, .665), (-1, .665)], .02, 2)], slats=[.545, .575, .605, .635], eyes=[(.605, .627, .030), (.755, .640, .032)])
CARS["suv"] = dict(wheels=[(-1.34, .365, .235, .820), (1.34, .365, .235, .820)], rim=.70, wstyle="ten", sill=.26, archkind="black", zs=[-2.24, -1.65, -.98, 0, 1.3, 2.3], hollow=(.022, .66, .19, -.76, .78, .865, .007),
    tub=[(.800, -2.02, 2.06, 4.4, 6, .26, .25, .24, .24, .25, .34), (.885, -2.165, 2.20, 4.2, 6, .27, .26, .25, .25, .26, .36), (.922, -2.215, 2.26, 4.2, 6, .41, .41, .40, .40, .41, .49), (.940, -2.24, 2.295, 4.2, 6, .60, .62, .63, .64, .65, .67), (.936, -2.235, 2.30, 4.2, 6, .76, .82, .85, .87, .89, .89), (.924, -2.205, 2.285, 4.2, 6, .87, .95, .99, 1.01, 1.03, 1.03), (.902, -2.16, 2.255, 4.2, 6, .915, 1.0, 1.05, 1.07, 1.09, 1.11), (.858, -2.08, 2.22, 4.2, 6, .94, 1.03, 1.08, 1.10, 1.12, 1.15)],
    crown=[(-2.1, .0), (-1.7, .045), (-.98, .06), (0, .03), (2.2, .0)], gs=[-1.05, -.45, .3, 1.2, 2.15], gc=.5,
    glass=[(.852, -1.06, 2.20, 3.5, 6, 1.10, 1.075, 1.095, 1.115, 1.135), (.826, -.86, 2.14, 3.6, 6, 1.24, 1.225, 1.245, 1.26, 1.27), (.780, -.63, 2.06, 3.8, 6, 1.39, 1.39, 1.41, 1.415, 1.41), (.716, -.42, 1.97, 4.1, 6, 1.515, 1.535, 1.55, 1.545, 1.525), (.668, -.31, 1.90, 4.3, 6, 1.57, 1.605, 1.617, 1.605, 1.58), (.612, -.22, 1.86, 4.3, 6, 1.595, 1.637, 1.65, 1.635, 1.605)],
    roof=[(-.2, .006), (.3, .020), (1.3, .020), (1.9, .0)], shield=(52, 70), dlo=[(1.90, .035), (1.74, -.12)], pillars=[(.24, .045), (1.12, .035)], back=(133, .07, -.17), doors=(-.80, .24, 1.13), yh=(.925, .965), mirror=(-.64, 1.105), wipers=True, rails=(-.05, 1.65), clad=.385,
    face=[("black", [(-1, .565), (.46, .575), (.54, .62), (.48, .80), (-1, .80)], .025, 2), ("black", [(-1, .30), (.70, .31), (.80, .36), (.66, .50), (-1, .50)], .03, 2), ("house", [(.56, .735), (.80, .745), (1.06, .815), (1.16, .905), (.98, .895), (.74, .835), (.56, .815)], .012, 2), ("lamp", [(.59, .748), (.80, .758), (1.04, .825), (1.03, .838), (.80, .771), (.59, .760)], 0, 1), ("house", [(.82, .40), (1.0, .42), (1.0, .50), (.86, .52)], .015, 1)],
    eyes=[(.675, .798, .027), (.815, .815, .029), (.925, .465, .030)], tails=[("tail", [(.46, .885), (.82, .875), (1.08, .935), (1.06, 1.045), (.86, 1.055), (.78, .960), (.46, .960)], .012, 2), ("white", [(.50, .902), (.66, .900), (.66, .925), (.50, .927)], 0, 0), ("amber", [(.70, .900), (.84, .905), (.84, .930), (.70, .925)], 0, 0), ("black", [(-1, .35), (.96, .35), (1.05, .42), (1.0, .56), (-1, .56)], .02, 2), ("red", [(.72, .50), (.92, .51), (.92, .535), (.72, .525)], 0, 0)],
    gate=[(-1, .60), (.60, .60), (.68, .70), (.70, .95), (.66, 1.14)], plates=(.40, .775), pipe=[(.60, .345)], slats=[.61, .655, .70, .745], badge=(.845, 1.0))
FL = lambda y: (y,) * 6
CARS["van"] = dict(wheels=[(-1.66, .345, .225, .875), (1.66, .345, .225, .875)], rim=.62, wstyle="steel", sill=.24, archkind="black", inner=.60, zs=[-2.62, -2.25, -1.98, 0, 1.5, 2.93], mid=.7,
    tub=[(.860, -2.38, 2.72, 4.5, 10, .24, .23, .22, .22, .22, .30), (.955, -2.54, 2.85, 4.4, 10, .25, .24, .23, .23, .235, .32), (.985, -2.60, 2.90, 4.4, 10, .42, .41, .40, .40, .40, .45), (1.0, -2.62, 2.925, 4.4, 10, .66, .66, .66, .66, .66, .66), (.998, -2.60, 2.93, 4.4, 10, .86, .92, .93, .93, .93, .93), (.992, -2.545, 2.93, 4.4, 10, .985, 1.09, 1.12, 1.12, 1.12, 1.12), (.989, -2.47, 2.93, 4.4, 10, 1.045, 1.165, 1.20, 1.19, 1.19, 1.19), (.985, -2.36, 2.93, 4.4, 10, 1.07, 1.21, 1.25, 1.24, 1.24, 1.24)],
    crown=[(-2.4, .0), (-2.2, .045), (-1.98, .055), (-1, .0), (2.9, 0)], gs=[-2.0, -1.3, 0, 1.5, 2.93], gc=.6,
    glass=[(.9895, -2.045, 2.932, 3.4, 10, 1.200, 1.196, 1.196, 1.196, 1.196), (.979, -1.78, 2.925, 3.6, 10, 1.50, 1.49, 1.49, 1.49, 1.49), (.962, -1.53, 2.91, 3.9, 10, 1.78, 1.78, 1.78, 1.78, 1.78), (.935, -1.32, 2.885, 4.2, 10, 2.02, 2.05, 2.06, 2.06, 2.05), (.905, -1.20, 2.86, 4.5, 10, 2.14, 2.20, 2.23, 2.23, 2.21), (.840, -1.10, 2.82, 4.5, 10, 2.22, 2.30, 2.335, 2.335, 2.31)],
    roof=[(-1.1, .008), (0, .04), (2.8, .0)], shield=(50, 72), doors=(-1.72, -.62, None), yh=(1.02, 1.06), mirror=(-1.50, 1.30), wipers=True, clad=.36,
    face=[("black", [(-1, .63), (.44, .64), (.52, .68), (.50, .80), (-1, .80)], .02, 2), ("black", [(-1, .27), (.95, .29), (1.06, .36), (1.02, .54), (-1, .54)], .03, 2), ("house", [(.58, .745), (.86, .735), (1.05, .80), (1.10, .955), (.90, .940), (.62, .860)], .02, 2), ("lamp", [(.61, .757), (.86, .748), (1.04, .81), (1.03, .823), (.86, .761), (.61, .770)], 0, 1)],
    eyes=[(.725, .815, .034), (.885, .850, .036)], tails=[("tail", [(.90, .80), (1.06, .80), (1.06, 1.16), (.90, 1.16)], .01, 2), ("white", [(.915, .90), (1.045, .90), (1.045, .97), (.915, .97)], 0, 0), ("amber", [(.915, .98), (1.045, .98), (1.045, 1.05), (.915, 1.05)], 0, 0), ("black", [(-1, .33), (1.1, .33), (1.1, .50), (-1, .50)], .01, 2)], gate=[(-1, .56), (.84, .56), (.84, 1.24)], plates=(.46, .70), slats=[.675, .715, .755], badge=(.875, 1.12), cargo=True)
CARS["bus"] = dict(wheels=[(-3.25, .485, .285, 1.115), (2.75, .485, .285, 1.115)], rim=.60, wstyle="bus", sill=.32, inner=.72, tubx=.9, zs=[-5.95, -4, -1, 2, 4, 5.95], mid=.8, zc=0.,
    tub=[(1.15, -5.80, 5.85, 7, 14, *FL(.32)), (1.235, -5.90, 5.92, 7, 14, *FL(.33)), (1.268, -5.945, 5.945, 7, 14, *FL(.48)), (1.275, -5.96, 5.95, 7, 14, *FL(.72)), (1.275, -5.955, 5.95, 7, 14, *FL(.95))], crown=[(-5.9, 0), (0, 0), (5.9, 0)], gs=[-5.9, -3, 0, 3, 5.9], gc=0.,
    glass=[(1.2765, -5.958, 5.952, 7, 14, *FL(.935)[:5]), (1.273, -5.92, 5.95, 7, 14, *FL(1.5)[:5]), (1.264, -5.86, 5.94, 7, 14, *FL(2.05)[:5]), (1.246, -5.80, 5.925, 7, 14, *FL(2.55)[:5]), (1.215, -5.73, 5.90, 7, 14, *FL(2.83)[:5]), (1.14, -5.62, 5.84, 7, 14, *FL(2.98)[:5])], roof=[(-5.7, .0), (-5, .05), (5, .05), (5.9, .0)],
    face=[("black", [(-1, .40), (.95, .40), (1.05, .46), (1.0, .56), (-1, .56)], .02, 2), ("house", [(.80, .62), (1.22, .62), (1.34, .70), (1.32, .82), (.84, .80)], .03, 2)], eyes=[(.93, .71, .048), (1.09, .715, .048), (1.22, .72, .036)], tails=[("tail", [(1.02, .70), (1.20, .70), (1.20, .92), (1.02, .92)], .01, 2), ("black", [(-1, .36), (1.1, .36), (1.1, .50), (-1, .50)], .01, 2), ("black", [(-1, .60), (.90, .60), (.90, .90), (-1, .90)], .02, 1)], plates=(.455, .55), asym=True)
CARS["pickup"] = dict(wheels=[(-1.62, .385, .245, .815), (1.58, .385, .245, .815)], rim=.62, wstyle="seven", sill=.34, archkind="black", zs=[-2.52, -1.9, -1.15, 0, 1.4, 2.75], hollow=(.018, .74, .20, -1.02, 1.0, .93, .006),
    tub=[(.800, -2.28, 2.60, 5, 9, .36, .34, .33, .33, .34, .42), (.885, -2.44, 2.69, 4.8, 9, .37, .35, .34, .34, .35, .43), (.918, -2.495, 2.735, 4.8, 9, .50, .49, .48, .48, .49, .55), (.935, -2.52, 2.75, 4.8, 9, .70, .71, .72, .73, .74, .74), (.932, -2.515, 2.75, 4.8, 9, .87, .92, .94, .95, .96, .96), (.922, -2.485, 2.745, 4.8, 9, .985, 1.045, 1.075, 1.085, 1.09, 1.09), (.905, -2.44, 2.735, 4.8, 9, 1.03, 1.095, 1.13, 1.14, 1.145, 1.145), (.868, -2.36, 2.70, 4.8, 9, 1.055, 1.12, 1.155, 1.165, 1.17, 1.17)],
    crown=[(-2.35, .0), (-2.0, .040), (-1.15, .055), (0, .0), (2.7, .0)], gs=[-1.2, -.7, -.1, .4, .92], gc=-.1,
    glass=[(.858, -1.22, .90, 3.8, 7, 1.165, 1.145, 1.155, 1.16, 1.165), (.836, -1.05, .885, 3.9, 7, 1.31, 1.30, 1.31, 1.31, 1.31), (.796, -.86, .86, 4.1, 7, 1.465, 1.47, 1.475, 1.47, 1.465), (.742, -.68, .82, 4.3, 7, 1.605, 1.625, 1.63, 1.625, 1.61), (.700, -.57, .785, 4.5, 7, 1.67, 1.70, 1.705, 1.70, 1.68), (.645, -.48, .74, 4.5, 7, 1.70, 1.735, 1.742, 1.735, 1.71)],
    roof=[(-.5, .006), (0, .022), (.7, .0)], shield=(51, 70), dlo=[(.68, .035), (.60, -.12)], pillars=[(.05, .045)], back=(152, .09, -.17), doors=(-1.02, .05, .88), yh=(.99, 1.03), mirror=(-.84, 1.185), wipers=True, clad=.44,
    face=[("black", [(-1, .66), (.52, .665), (.60, .71), (.58, .955), (-1, .955)], .03, 2), ("black", [(-1, .38), (.90, .39), (1.0, .45), (.92, .585), (-1, .585)], .03, 2), ("house", [(.64, .80), (.92, .81), (1.10, .86), (1.13, .985), (.96, .985), (.64, .95)], .015, 2), ("lamp", [(.67, .812), (.92, .824), (1.08, .868), (1.07, .882), (.92, .838), (.67, .826)], 0, 1), ("chrome", [(-1, .652), (.525, .657), (.612, .706), (.592, .965), (-1, .965)], .03, 1)],
    eyes=[(.755, .885, .034), (.900, .895, .034), (1.0, .50, .034)], tails=[("tail", [(.80, .80), (.98, .80), (.98, 1.08), (.80, 1.08)], .012, 2), ("white", [(.815, .90), (.955, .90), (.955, .955), (.815, .955)], 0, 0), ("amber", [(.815, .962), (.955, .962), (.955, 1.01), (.815, 1.01)], 0, 0), ("black", [(-1, .44), (1.0, .44), (1.06, .50), (1.02, .60), (-1, .60)], .015, 2)], gate=[(-1, .645), (.76, .645), (.76, 1.17)], plates=(.485, .52), slats=[.71, .765, .82, .875, .925], badge=(.81, .92), bed=(1.0, 2.62, .74, .745))
FONT = {c: r for c, r in zip("0123456789ACENTROLS ", ("0E1111111111 0E", "040C04040404 0E", "0E1101020408 1F", "1F0204020111 0E", "02060A121F02 02", "1F101E010111 0E", "0608101E1111 0E", "1F0102040808 08", "0E11110E1111 0E", "0E11110F0102 0C", "0E11111F1111 11", "0E1110101011 0E", "1F10101E1010 1F", "11191513111111", "1F0404040404 04", "1E11111E1412 11", "0E1111111111 0E", "101010101010 1F", "0F10100E0101 1E", "000000000000 00"))}
def dots(K, text, c, u, v, px, col):
    """letters of a display as bars of dots; u to the right and v up when read"""
    c, u, v = map(lambda q: np.asarray(q, float), (c, u, v)); n = np.cross(u, v); K.look(*col); x0 = -(len(text) * 6 - 1) / 2; S = []
    for i, ch in enumerate(text):
        h = FONT[ch].replace(" ", ""); rows = [int(h[2 * k:2 * k + 2], 16) for k in range(7)]
        for k, r in enumerate(rows):
            j = 0
            while j < 5:
                if r >> (4 - j) & 1:
                    e = j
                    while e < 5 and r >> (4 - e) & 1: e += 1
                    a = c + u * (x0 + i * 6 + j) * px + v * (3 - k - .42) * px; b = c + u * (x0 + i * 6 + e - .1) * px + v * (3 - k - .42) * px; d = v * .84 * px; K.parts.append(dict(P=np.array([a, b, b + d, a + d]), N=np.tile(n, (4, 1)), T=np.array([[0, 1, 2], [0, 2, 3]]), k=K.k, tag="fine")); j = e
                else: j += 1
def pod(K, c, h, n):
    """mirror housing: rounded front, flat back"""
    a = np.arange(n) / n * 2 * np.pi + .26; e = lambda v: np.sign(v) * np.abs(v) ** .62; S = [[(c[0] + h[0] * r * e(np.cos(t)) - .10 * d, c[1] + h[1] * r * e(np.sin(t)), c[2] + d) for t in a] for d, r in ((h[2] * .82, .92), (h[2] * .74, 1.), (h[2] * .1, 1.), (-h[2] * .5, .86), (-h[2] * .88, .58), (-h[2], .2))]; K.grid(S, True, (True, True), 50., tag="fit")
def dress(name, b, K, lod, sd=1):
    """windows, lamps, gaps and fittings of one side (sd = 1 right, -1 left when they differ)"""
    o = b.o; T, G = b.tub, b.top; f = lod == 0; h = b.h; Y = lambda v: v if v > 0 else h + v
    for lab, p, r, m in sorted(o["face"], key=lambda q: q[0] != "chrome"):
        if lod <= m: T.paint(rnd(p, r), lab, zone=0)
    for lab, p, r, m in o["tails"]:
        if lod <= m: T.paint(rnd(p, r), lab, q="rear", zone=0)
    if f:
        for t, y, r in o["eyes"]: T.paint(circ(t, y, r + .009, 20), "lens", zone=0); T.paint(circ(t, y, r, 20), "lamp", zone=0)
    if name != "bus":
        sA, sB = b.sa(o["shield"][0]), b.sa(o["shield"][1])
        if lod < 2: G.paint(rnd([(-1, .030), (sA, .030), (sA - .01, h - .072), (-1, h - .052)], .03), "gloss", zone=0)
        G.paint(rnd([(-1, .055), (sA - .025, .055), (sA - .035, h - .095), (-1, h - .075)], .05), "glass", zone=0)
    if "dlo" in o:
        (z0, y0), (z1, y1) = o["dlo"]; d = rnd([(sB, y0), (b.sz(z0), y0), (b.sz(z1), Y(y1)), (sB + .015, Y(y1) + .008)], .035); 
        if lod < 2: G.paint(d.buffer(.014), "gloss" if name in ("hatch", "suv", "pickup") else "chrome", zone=0)
        G.paint(d, "glass", zone=0)
        if lod < 2:
            for z, w in o["pillars"]: G.paint(seam([(b.sz(z), 0), (b.sz(z), h)], w).intersection(d.buffer(.004)), "black", zone=0)
    if "back" in o: a, y0, y1 = o["back"]; e = b.E - b.sa(a); r = rnd([(-1, y0), (e, y0), (e - .02, Y(y1) - .01), (-1, Y(y1))], .05); G.paint(r.buffer(.018), "gloss", q="rear", zone=0) if lod < 2 else None; G.paint(r, "glass", q="rear", zone=0)
    if o.get("clad"): T.paint(rect(-9, 0, 9, o["clad"]), "black", q="side", zone=0, only=lambda P, N: np.abs(P[:, 2]) < abs(o["wheels"][0][0]) + .2, over=["paint"])
    # gaps
    if f:
        ring = np.array([(r[0], r[2]) for r in b.G[-1] if r[2] < o["gs"][0] + .35]); T.paint(LineString(ring).buffer(.0034, cap_style="flat"), "gap", q="plan", only=lambda P, N: N[:, 1] > .3) if name != "bus" else None
        if "gate" in o: T.paint(seam(o["gate"], .0034, .05), "gap", q="rear", zone=0, over=["paint", "black"])
        if "doors" in o and name not in ("van",):
            z0, z1, z2 = o["doors"]; ys = o["sill"] + (.17 if o.get("clad") else .065); yb = 1.6; w = o["wheels"][1]; R = w[1] + .085; yc = w[1] + .012; ar = [(w[0] - R * np.cos(t), yc + R * np.sin(t)) for t in np.linspace(1.18, .12, 9)]; ar = [(z, y) for z, y in ar if y > ys + .03]
            for l in ([(z0 + .02, yb), (z0, o["yh"][0] + .02), (z0 + .035, ys + .16), (z0 + .06, ys), (z1, ys)], [(z1, yb), (z1, ys)], [(z1, ys), (ar[-1][0] - .04, ys)] + ar[::-1] + [(z2, yc + R * .93 + .12), (z2 + .015, yb)]): T.paint(seam(l, .0034, .05), "gap", q="side", zone=0, only=SIDE, over=["paint", "black"])
            for z in (z1 - .115, z2 - .13 if z2 < 1.05 or name in ("hatch", "suv") else z2 - .15):
                y = o["yh"][0] + .012 * (z > z1); x = float(b.sx(z, y)); T.paint(aff.scale(circ(z, y, .055, 20), 1.25, .52), "lens" if False else "black", q="side", zone=0, only=SIDE, over=["paint"]); K.mir = True; K.look(*MAT["paint"]); K.box((x + .012, y + .004, z), (.008, .013, .082), bev=.006, tag="fine"); K.mir = False
        if name not in ("bus", "van", "pickup"): T.paint(rnd([(1.44 + (.12 if name in ("saloon", "estate") else 0), o["yh"][0] - .115), (1.58 + (.12 if name in ("saloon", "estate") else 0), o["yh"][0] - .115), (1.58 + (.12 if name in ("saloon", "estate") else 0), o["yh"][0] + .01), (1.44 + (.12 if name in ("saloon", "estate") else 0), o["yh"][0] + .01)], .03).exterior.buffer(.0028), "gap", q="side", zone=0, only=SIDE)
    # fittings
    K.look(*MAT["plate"]); rp, rr = o["plates"]
    if lod < 2:
        for y, r in ((rp, False), (rr, True)):
            p, n = b.at(0., y, r); z = p[2] + (.008 if r else -.008); K.look(*MAT["plate"]); K.box((0, y, z), (.26, .055, .006), bev=.004 if f else 0, tag="")
            if f: dots(K, "R42 0C75".replace("R", "A")[:7], (0, y - .002, z + (.0072 if r else -.0072)), (1, 0, 0) if r else (-1, 0, 0), (0, 1, 0), .0105, ((.02, .02, .03), .5, 0))
    if f and "slats" in o:
        K.mir = False; w = {"hatch": .43, "saloon": .37, "estate": .44, "suv": .47, "van": .46, "pickup": .53}[name]
        for y in o["slats"]:
            t = np.linspace(-w, w, 9); P = [b.at(abs(q), y)[0] * [np.sign(q) if q else 1, 1, 1] for q in t]; K.look(*MAT["trim"]); K.tube([p - [0, 0, .002] for p in P], .0055, 5, tag="fine")
    if f and "badge" in o:
        for y, r in ((o["badge"][0], False), (o["badge"][1], True)): p, n = b.at(0., y, r); K.look(*MAT["chrome"]); K.lathe(p - n * .004, n, [(0, .040), (.008, .038), (.010, .030)], 18, 30., tag="fine")
    if "mirror" in o:
        z, y = o["mirror"]; x = float(b.sx(z, min(y - .04, b.G[-1][:, 1].max() - .02))); q = 1.35 if name in ("van", "pickup") else 1.; K.mir = True; K.look(*MAT["black"]); K.box((x + .045, y + .02, z + .01), (.065, .014, .03), rot((0, 0, 1), .25), .008 if f else 0, tag="fit"); K.look(*(MAT["paint"] if name != "van" else MAT["black"])); pod(K, (x + .125, y + .075 * q, z), (.094, .064 * q ** 1.6, .062), 12 if f else 7); K.look((.85,) * 3, .03, 9)
        if f: K.box((x + .125, y + .075 * q, z + .049), (.078, .049 * q ** 1.6, .004), rot((0, 1, 0), -.10), .003, tag="fine")
        K.mir = False
    if f and o.get("wipers"):
        K.look(*MAT["black"])
        for e0, e1 in ((.05, .62), (-.58, .02)):
            pt = lambda e, v: np.array([np.interp(v, b.q, [np.interp(abs(e), b.e, r[:, i]) for r in b.H]) for i in range(3)]) * [np.sign(e) if e else 1, 1, 1]; K.tube([pt(e0 + (e1 - e0) * t, .062 + .05 * t) + [0, .010, -.008] for t in np.linspace(0, 1, 7)], .0065, 5, tag="fine"); K.tube([pt(e1 * .98, .02) + [0, .012, -.012], pt((e0 + e1) / 2, .088) + [0, .022, -.016]], .006, 5, tag="fine")
    if name not in ("bus", "van") and lod < 2: z = o["dlo"][1][0] - .10 if name != "saloon" else .86; y = float(b.roofy(z)); K.look(*MAT["paint"]); K.grid([[(-.026 * w, y + v, z - .075 + .10 * v / .055), (0, y + v, z - .09 + .10 * v / .055), (.026 * w, y + v, z - .075 + .10 * v / .055), (.028 * w, y + v, z + .06), (-.028 * w, y + v, z + .06)] for v, w in ((-.015, 1.), (.02, .75), (.048, .22))], True, (False, True), 40., tag="fit")
    for x, y in o.get("pipe", ()):
        if f: K.mir = name in ("saloon", "estate"); zr = b.at(x, y + .05, True)[0][2]; K.look((.35, .35, .36), .3, 3); K.lathe((x, y - .012, zr - .10), (0, 0, 1), [(0, .034), (.115, .034), (.115, .029), (.03, .028)], 14, 30., tag="fine", caps=False); K.look(*MAT["liner"]); K.lathe((x, y - .012, zr - .10), (0, 0, 1), [(.03, .028), (.031, 0)], 14, 30., tag="fine"); K.mir = False
    if "rails" in o and lod < 2:
        z = np.linspace(*o["rails"], 9 if f else 4); K.mir = True; K.look((.42, .43, .44), .3, 3); x = [np.interp(q, b.H[-1][:, 2], b.H[-1][:, 0]) - .015 for q in z]; y = [np.interp(q, b.H[-1][:, 2], b.H[-1][:, 1]) + (.045 if 0 < i < len(z) - 1 else .004) for i, q in enumerate(z)]; K.tube(np.stack([x, y, z], 1), .013, 7 if f else 4, tag="fit"); K.mir = False
    if name == "van": van(b, K, lod)
    if name == "bus": bus(b, K, lod, sd)
    if "bed" in o: bed(b, K, lod)
def van(b, K, lod):
    T, G, h = b.tub, b.top, b.h; w = rnd([(b.sa(76), .035), (b.sz(-.74), .035), (b.sz(-.74), .70), (b.sz(-1.05), .72), (b.sa(76) + .10, .72)], .04)
    if lod < 2: G.paint(w.buffer(.016), "gloss", zone=0)
    G.paint(w, "glass", zone=0); r = rnd([(.10, .10), (.74, .10), (.72, .72), (.10, .72)], .05)
    if lod < 2: G.paint(r.buffer(.016), "gloss", q="rear", zone=0)
    G.paint(r, "glass", q="rear", zone=0)
    if lod: return
    q = lambda sk, l, wd=.0036: getattr(b, sk).paint(seam(l, wd, .05), "gap", q="side", zone=0, only=SIDE, over=["paint", "black"])
    for sk in ("tub", "top"):
        q(sk, [(-1.78, .75), (-1.80, 1.22), (-1.30, 1.98), (-.62, 2.02), (-.62, .40), (-1.22, .40)]); q(sk, [(-.62, .40), (.62, .40), (.62, 2.08), (-.60, 2.08)])
    b.tub.paint(rect(.66, 1.015, 1.95, 1.05), "black", q="side", zone=0, only=SIDE); b.top.paint(rect(-.0036, -1, .0036, .85), "gap", q="rear", zone=0); b.tub.paint(rect(-.0036, .56, .0036, 2), "gap", q="rear", zone=0, over=["paint"])
    for z, y in ((-.74, 1.02), (.50, 1.04)): x = float(b.sx(z, y)); K.mir = True; K.look(*MAT["black"]); K.box((x + .012, y, z), (.010, .017, .085), bev=.007, tag="fine"); K.mir = False
def bed(b, K, lod):
    z0, z1, w, y0 = b.o["bed"]; yt = 1.17; b.tub.paint(rect(-9, z0, w, z1), "hole", q="plan", zone=1); K.look(*MAT["black"]); K.mir = True; K.grid([[(w, yt + .002, z) for z in (z0, z1)], [(w, y0, z) for z in (z0, z1)]], deg=20., orient=False, tag="bed"); K.grid([[(0, yt + .002, z1), (w, yt + .002, z1)][::-1], [(0, y0, z1), (w, y0, z1)][::-1]], deg=20., orient=False, tag="bed"); K.grid([[(0, yt + .002, z0), (w, yt + .002, z0)], [(0, y0, z0), (w, y0, z0)]], deg=20., orient=False, tag="bed"); K.grid([[(0, y0, z0), (0, y0, z1)], [(w, y0, z0), (w, y0, z1)]], deg=20., orient=False, tag="bed")
    for p in K.parts[-8:]:
        c = p["P"].mean(0); m = np.array([0, 1.0, (z0 + z1) / 2]) - c
        if (p["N"].mean(0) * m).sum() < 0: p["N"] = -p["N"]; p["T"] = p["T"][:, ::-1]
    if lod == 0:
        K.mir = False; K.look((.020, .020, .021), .8, 8)
        for x in np.linspace(-w + .08, w - .08, 11): K.box((x, y0 + .006, (z0 + z1) / 2), (.022, .006, (z1 - z0) / 2 - .02), tag="fine")
def bus(b, K, lod, sd):
    T, G, h = b.tub, b.top, b.h; sA = b.sa(62); K.mir = False
    G.paint(rnd([(-1, .0), (sA, .0), (sA, 1.80), (-1, 1.80)], .06), "gloss", zone=0); G.paint(rnd([(-1, .02), (sA - .03, .02), (sA - .03, 1.42), (-1, 1.42)], .08), "glass", zone=0); r = rnd([(-1, .35), (1.0, .35), (.98, 1.35), (-1, 1.35)], .08); G.paint(r, "glass", q="rear", zone=0)
    doors = [(-5.62, -4.42), (-.95, .55)] if sd > 0 else []; band = rnd([(-5.72 if sd < 0 else -4.36, .28 + .95), (5.35, .28 + .95), (5.35, 2.42), (-5.72 if sd < 0 else -4.36, 2.42)], .06); G.paint(band, "gloss", q="side", zone=0, only=SIDE)
    if lod < 2:
        e = np.linspace(-4.36 if sd > 0 else -5.70, 5.33, 8 if sd > 0 else 9)
        for a, c in zip(e[:-1], e[1:]):
            if not any(a < q1 and c > q0 for q0, q1 in doors): G.paint(rnd([(a + .035, 1.25), (c - .035, 1.25), (c - .035, 2.40), (a + .035, 2.40)], .04), "glass", q="side", zone=0, only=SIDE)
    for z0, z1 in doors:
        for sk in ("tub", "top"):
            p = rnd([(z0, .40), (z1, .40), (z1, 2.44), (z0, 2.44)], .04); S = getattr(b, sk); S.paint(p, "gloss", q="side", zone=0, only=SIDE)
            if lod < 2:
                for a, c in ((z0 + .05, (z0 + z1) / 2 - .025), ((z0 + z1) / 2 + .025, z1 - .05)): S.paint(rnd([(a, .50), (c, .50), (c, 2.36), (a, 2.36)], .05), "glass", q="side", zone=0, only=SIDE)
    b.tub.paint(rect(-9, .32, 9, .40), "black", q="side", zone=0, only=SIDE, over=["paint"])
    if lod == 0:
        for z in (-2.3, -1.4, .9, 1.7, 3.7, 4.6): b.tub.paint(LineString([(z, .42), (z, .93)]).buffer(.004, cap_style="flat"), "gap", q="side", zone=0, only=SIDE, over=["paint"])
        b.tub.paint(rect(-9, .905, 9, .912), "gap", q="side", zone=0, only=SIDE, over=["paint"])
    if sd < 0: return
    if lod < 2: K.look(*MAT["house"]); p = np.array([0, 2.60, -5.79]); K.box((0, 2.61, -5.775), (.74, .115, .02), tag="fit")
    if lod == 0: dots(K, "12 CENTRO", (0, 2.61, -5.797), (-1, 0, 0), (0, 1, 0), .0255, MAT["led"])
    K.look(*MAT["white"]); K.grid([[(-w, y, -1.6 + d), (w, y, -1.6 + d), (w, y, 2.4 - d), (-w, y, 2.4 - d)] for y, w, d in ((2.98, .80, 0), (3.17, .78, .05), (3.215, .70, .16))], True, (False, True), 30., tag="fit")
    if lod < 2:
        for m in (1, -1): K.look(*MAT["black"]); K.tube([(m * 1.12, 2.72, -5.72), (m * 1.25, 2.70, -6.02), (m * 1.27, 2.52, -6.12)], .022, 6, tag="fit"); K.box((m * 1.28, 2.24, -6.12), (.10, .24, .055), bev=.03 if lod == 0 else 0, tag="fit"); K.look((.85,) * 3, .03, 9); K.box((m * 1.28, 2.24, -6.064), (.085, .215, .004), tag="fine") if lod == 0 else None
    if lod == 0:
        K.look(*MAT["black"])
        for m in (1, -1): K.tube([(m * .10, .99, -5.985), (m * .62, 1.55, -5.955)], .012, 5, tag="fine"); K.tube([(m * .30, 1.62, -5.945), (m * .95, 1.45, -5.93)], .012, 5, tag="fine")
def make(name, lod, dbg=False):
    o = CARS[name]; K = Kit(); full = []
    for sd in ((1, -1) if o.get("asym") else (0,)):
        b = Body(o)
        if dbg and sd >= 0: print(name, "tub S %.2f" % b.S); print("  t,x,z:", " ".join("%.2f:%.2f,%.2f" % (b.d[i], b.mid[i, 0], b.mid[i, 2]) for i in range(0, len(b.d), 4))); print("  glass E %.2f h %.2f:" % (b.E, b.h), " ".join("%.2f(%.0f):%.2f,%.2f" % (b.e[i], b.ang[i], b.H[0][i, 0], b.H[0][i, 2]) for i in range(0, len(b.e), 4)))
        n0 = len(K.parts); dress(name, b, K, lod, sd)
        for z, r, w, x in o["wheels"]: arch(b, K, z, r, r + .012, o.get("inner", .52), o.get("archkind", "paint"), lod)
        if sd < 0: K.parts = K.parts[:n0]
        half = b.tub.parts("tub") + b.top.parts("top"); m = [dict(p, P=p["P"] * [-1, 1, 1], N=p["N"] * [-1, 1, 1], T=p["T"][:, ::-1]) for p in half]; full += half + m if sd == 0 else (half if sd > 0 else m)
    return full + K.parts + wheels(o, lod)
ERR = dict(bus=(.0014, .012, .05), van=(.0012, .010, .04))
if __name__ == "__main__":
    OUT = sys.argv[1]; os.makedirs(OUT, exist_ok=True); info = {}
    for name in sys.argv[2:] or list(CARS):
        ref = make(name, 0, True); P, T = solid(ref); V = Vis(P, T, res=620); size = P.max(0) - P.min(0); n = []
        for lod, err in enumerate(ERR.get(name, (.0011, .009, .034))):
            raw = make(name, lod) if lod else ref; rim = [p for p in raw if p.get("tag") == "wheel"]; q = reduce([p for p in raw if p.get("tag") != "wheel"], V, err, 8 if lod else 0) + reduce(rim, V, (.0009, .0012, .004)[lod]); n.append(sum(len(p["T"]) for p in q)); glb(f"{OUT}/{name}_{lod}.glb", q, (.35, .03, .02)); hm(f"{OUT}/{name}_{lod}.hm", [pack(q)])
        print(name, "size", size.round(2), "raw", len(T), "triangles", n); o = CARS[name]; json.dump(dict(lo=P.min(0).tolist(), hi=P.max(0).tolist(), axles=[w[0] for w in o["wheels"]], r=o["wheels"][0][1]), open(f"{OUT}/{name}.json", "w"))
