"""old.py: turns the Bistro buildings into the old town of the game: three levels of detail that all draw from one texture array."""
import sys, os, re, glob, json, numpy as np, cv2; H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H, H + "/../veg"]; import bistro; from cards import Textures, Tree, view, dilate
S = os.environ.get("SCRATCH", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../build")); PNG = f"{S}/bis/png"; OUT = f"{S}/bis/out"; os.makedirs(OUT, exist_ok=True)
DROP = {"Foliage_Leaves", "Foliage_Trunk", "Foliage_Flowers", "Foliage_Paris_Flowers", "Foliage_Hedges", "Foliage_Ivy_Branches", "Foliage_Ivy_Leaf", "Book_Covers", "Boulangerie", "Antenna_Metal", "Plastic", "Paris_TrafficSign_A", "MenuSign_02_Mesh", "MenuSign_02_Glass", "Paris_StreetSign_01", "Side_Letters", "Focus", "Spotlight_Glass_Emissive", "StreetLight_Bulb", "Emissive_StreeLight", "Streetlight_Metal", "Pavement_Curbstones", "Pavement_Ground_Wet", "Paris_ElectricBox", "Bistro_Sign_Letters", "Bistro_Sign_Main", "Shopsign_Bakery", "Shopsign_Pharmacy_Emissive", "Shopsign_Book_Store_Emissive"}
def texfile(m):
    f = glob.glob(f"{bistro.R}/Materials/**/{m}.tres", recursive=True); t = open(f[0]).read() if f else ""; ids = {i: os.path.basename(p).rsplit(".", 1)[0] for p, i in re.findall(r'path="([^"]+)" id="([^"]+)"', t)}; a = re.search(r'albedo_texture = ExtResource\("([^"]+)"\)', t); c = re.search(r"albedo_color = Color\(([^)]+)\)", t)
    return ids.get(a[1]) if a else None, [float(x) for x in c[1].split(",")][:3] if c else [1, 1, 1], "transparency" in t
def load(name):
    """[(material, P, N, UV, T)] moved so that the ground is y = 0 and the middle of the plan is the origin"""
    L = [q for q in bistro.building(name) if q[0] not in DROP]; A = np.concatenate([q[1] for q in L]); lo, hi = np.percentile(A, .5, 0), np.percentile(A, 99.5, 0); o = np.array([(lo[0] + hi[0]) / 2, 0, (lo[2] + hi[2]) / 2], np.float32)
    return [(m, P - o, N, U, I.reshape(-1, 3)) for m, P, N, U, I in L]
def tree(L):
    tx = Textures(); P, N, U, T, K = [], [], [], [], []; o = 0
    for m, p, n, u, t in L:
        f, c, al = texfile(m)
        if m not in tx.key:
            im = cv2.imread(f"{PNG}/{f}.png", -1) if f and os.path.exists(f"{PNG}/{f}.png") else np.full((4, 4, 4), 200, np.uint8); im = np.dstack([im[..., 2::-1], im[..., 3] if im.shape[2] == 4 and al else np.full(im.shape[:2], 255, np.uint8)]); im = cv2.resize(im, (512, 512), interpolation=cv2.INTER_AREA) if im.shape[0] > 512 else im; tx.add(m, im, [x ** 2.2 for x in c])
        P.append(p); N.append(n); U.append(u); T.append(t + o); K += [m] * len(t); o += len(p)
    K = np.array(K); return Tree(np.concatenate(P), np.concatenate(N), np.concatenate(U), np.concatenate(T).astype(np.int64), np.array([tx.key[k] for k in K]), K, tx.pack())
SIDES = dict(S=np.array([[1, 0, 0], [0, 1, 0], [0, 0, 1.]]), E=np.array([[0, 0, -1], [0, 1, 0], [1, 0, 0.]]), N=np.array([[-1, 0, 0], [0, 1, 0], [0, 0, -1.]]), W=np.array([[0, 0, 1], [0, 1, 0], [-1, 0, 0.]]), T=np.array([[1, 0, 0], [0, 0, -1], [0, 1, 0.]]))
KEEP = ["S1B1", "S1B2", "S1B3", "S1B4", "S2B1", "S2B2", "S2B3", "S3B1", "S4B1", "S5B1", "S3B3", "S4B3"]
WALL = ("Brick", "Concrete", "Plaster", "Wood_Painted")
def orient(name):
    """turn the main facade towards +z, put its wall at z = 0 and its middle at x = 0"""
    L = load(name); L = [q for q in L if q[0] not in ("Concrete_White", "?")]; A = np.zeros(72)
    for m, P, N, U, T in L:
        if m not in ("Curtains", "Room_Interior", "Wood_Painted_White", "Wood_Painted_Green", "Wood_Painted_Cyan"): continue
        c = np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]]); a = np.linalg.norm(c, axis=1); n = N[T[:, 0]]; k = np.abs(n[:, 1]) < .2; h = (np.degrees(np.arctan2(n[:, 0], n[:, 2])) % 360 / 5).astype(int) % 72; np.add.at(A, h[k], a[k] * (12 if m in ("Curtains", "Room_Interior") else 1))
    A = A + np.roll(A, 1) * .6 + np.roll(A, -1) * .6; b = A.argmax() * 5 + 2.5; W = [(P[T], N[T]) for m, P, N, U, T in L if m.startswith(WALL)]; V = np.concatenate([w[0] for w in W]); NN = np.concatenate([w[1] for w in W]); ar = np.linalg.norm(np.cross(V[:, 1] - V[:, 0], V[:, 2] - V[:, 0]), axis=1); n = NN[:, 0]; an = np.degrees(np.arctan2(n[:, 0], n[:, 2])); d = (an - b + 180) % 360 - 180; k = (np.abs(d) < 7) & (np.abs(n[:, 1]) < .1); b += np.average(d[k], weights=ar[k]) if k.any() else 0
    L += [("Concrete_White", *q[1:]) for q in load(name) if q[0] == "Concrete_White" and name == "S2B3"]
    t = np.radians(-b); R = np.array([[np.cos(t), 0, np.sin(t)], [0, 1, 0], [-np.sin(t), 0, np.cos(t)]], np.float32); L = [(m, P @ R.T, N @ R.T, U, T) for m, P, N, U, T in L]
    F = [(P[T].mean(1), np.linalg.norm(np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]]), axis=1)) for m, P, N, U, T in L if m.startswith(WALL)]; f = [N[T].mean(1)[:, 2] > .95 for m, P, N, U, T in L if m.startswith(WALL)]; z = np.concatenate([a[0][k, 2] for a, k in zip(F, f)]); w = np.concatenate([a[1][k] for a, k in zip(F, f)]); h, e = np.histogram(z, 200, weights=w); z0 = e[h.argmax()] + (e[1] - e[0]) / 2; A = np.concatenate([q[1] for q in L if q[0].startswith(WALL) and q[0] != "Concrete_White"]); x0 = (A[:, 0].min() + A[:, 0].max()) / 2; o = np.array([x0, 0, z0], np.float32)
    return [(m, P - o, N, U, T) for m, P, N, U, T in L]
def front(name, ppm=22):
    t = tree(orient(name)); al = np.ones(len(t.T), bool); r = []; lo, hi = t.P.min(0), t.P.max(0)
    for k in "SWT": 
        R = SIDES[k]; Q = t.P @ R.T; c, a, n, _ = view(t, al, R, ppm, (-15 if k != "W" else -22, 27 if k != "T" else 22), 30 * ppm, 27 * ppm, ss=1); im = c * (.7 + .3 * n[..., 1:2]) * 1.7 + (1 - a[..., None]) * np.array([.35, .5, .75]); im = (np.clip(im, 0, 1) ** (1 / 2.2) * 255).astype(np.uint8)[..., ::-1].copy(); cv2.putText(im, f"{name} {k} x {lo[0]:.1f}..{hi[0]:.1f} z {lo[2]:.1f}..{hi[2]:.1f} h {hi[1]:.1f}", (6, 20), 0, .6, (0, 0, 255), 2); r.append(im)
    return np.concatenate(r, 1)
# ---- texture layers shared by every building of the city: (albedo, normal, roughness)
LAYERS = ["Concrete_Plaster", "Concrete", "Brick_Large_Beige_BLENDSHADER", "Brick_Large_White", "Brick_Small_Red", "Brick_Small_Red_BLENDSHADER", "Concrete_Grooved", "Plaster", "Roofing_Shingle_Grey", "Roofing_Metal_01", "Wood_Brown", "Wood_Painted_White", "Building_Details", "Doors", "Awning_Fabric_Cyan", "Curtains", "Room_Interior", "Glass_Exterior", "Trim_Cornice", "Pavement_Cobblestone_Big_BLENDSHADER", "Pavement_Cobblestone_Small_BLENDSHADER", "Pavement_Brick_BLENDSHADER", "asphalt", "Forge_Metal"]
L_ = {n: i for i, n in enumerate(LAYERS)}; IRON = L_["Forge_Metal"]
def png(n, k="BaseColor"):
    for q in (f"{PNG}/MASTER_{n}_{k}.png", f"{PNG}/{n}_{k}.png"):
        if os.path.exists(q): return q
# material -> layer, target colour (None keeps the layer as it is), box-mapped or not
G = lambda *c: c
MAP = {"Concrete_Smooth": (0, None, 0), "Concrete_Plaster": (0, None, 0), "Concrete_Plaster1": (0, None, 1), "Concrete": (1, None, 0), "Concrete1": (1, None, 0), "Concrete2": (1, None, 1), "Balcony_Concrete": (1, None, 0), "Concrete_Yellow": (0, G(.42, .29, .085), 0), "Brick_Large_Beige": (2, None, 0), "Brick_Large_White": (3, None, 0), "Brick_Small_Red": (4, None, 0), "Brick_Small_Red_Blend": (5, None, 0), "Concrete_Grooved": (6, None, 0), "Plaster": (7, None, 0), "Roofing_Shingle_Grey": (8, None, 0), "Roofing_Shingle_Green": (8, G(.03, .13, .14), 0), "Roofing_Metal_01": (9, None, 0), "Wood_Brown": (10, None, 0), "Wood_Painted_White": (11, G(.42, .42, .40), 0), "Wood_Painted_Green": (11, G(.018, .058, .036), 0), "Wood_Painted_Cyan": (11, G(.33, .52, .60), 1), "Bistro_Main_Door": (11, G(.02, .06, .035), 1), "Balcony_Green_Wood": (11, G(.02, .09, .04), 1), "Balcony_Trims": (11, G(.25, .23, .2), 1), "Balcony_Ornaments": (11, G(.2, .19, .17), 1), "Black_Metal": (11, G(.028, .028, .032), 1), "Metal": (11, G(.2, .2, .21), 1), "Banner_Metal": (11, G(.02, .02, .02), 1), "Bronze": (11, G(.2, .13, .05), 1), "Rollup_Door": (11, G(.24, .24, .25), 1), "Focus_Ornament": (11, G(.05, .04, .03), 1), "Details_Dark": (12, None, 0), "Building_Details": (12, None, 0), "Doors": (13, None, 0), "Awning_Fabric_Red": (14, G(.28, .014, .016), 0), "Awning_Hotel_Fabric": (14, G(.42, .02, .022), 1), "Awning_Fabric_Cyan": (14, None, 0), "Awning_Beams": (11, G(.16, .15, .14), 1), "Curtains": (15, None, 0), "Room_Interior": (16, None, 0), "Glass_Exterior": (17, None, 0), "Windows_Glass": (17, None, 0), "Frosted_Glass": (17, None, 0), "Trim_Cornice": (18, None, 0), "Forge_Metal": (IRON, None, 0), "Concrete_White": (0, None, 1)}
_mean = {}
def mean(i):
    if i not in _mean: a = cv2.imread(png(LAYERS[i]), -1).astype(np.float32)[..., :3][..., ::-1] / 255; _mean[i] = (a ** 2.2).reshape(-1, 3).mean(0)
    return _mean[i]
import meshoptimizer as mo, ctypes as ct
from glbx import hm
_f = mo.simplifier.lib.meshopt_simplifyWithAttributes; _f.restype = ct.c_size_t; _f.argtypes = [ct.c_void_p, ct.c_void_p, ct.c_size_t, ct.c_void_p, ct.c_size_t, ct.c_size_t, ct.c_void_p, ct.c_size_t, ct.c_void_p, ct.c_size_t, ct.c_void_p, ct.c_size_t, ct.c_float, ct.c_uint, ct.c_void_p]
def cut(P, N, U, I, target, err=1., opt=0, wn=.35, wu=.12):
    I = I.reshape(-1).astype(np.uint32).copy(); V = P.astype(np.float32).copy(order="C"); at = np.concatenate([N, U], 1).astype(np.float32).copy(order="C"); w = np.array([wn] * 3 + [wu] * 2, np.float32); d = np.zeros_like(I); e = ct.c_float(0)
    k = _f(d.ctypes.data, I.ctypes.data, len(I), V.ctypes.data, len(V), 12, at.ctypes.data, 20, w.ctypes.data, 5, None, target * 3, err, opt, ct.byref(e)); return d[:k].reshape(-1, 3).astype(np.int64), e.value
def weld(P, N, U, M, T):
    k = np.concatenate([np.round(P * 2000), np.round(N * 50), np.round(U * 1000), M[:, None]], 1).astype(np.int64); _, f, inv = np.unique(k, axis=0, return_index=True, return_inverse=True); T = inv.reshape(-1)[T]; ok = (T[:, 0] != T[:, 1]) & (T[:, 1] != T[:, 2]) & (T[:, 0] != T[:, 2]); return P[f], N[f], U[f], M[f], T[ok]
def dirs(n=96):
    i = np.arange(n) + .5; y = 1 - 2 * i / n; a = np.pi * (1 + 5 ** .5) * i; r = np.sqrt(1 - y * y); return np.stack([r * np.cos(a), y, r * np.sin(a)], 1)
class Vis:
    """which points see which directions, from depth maps of the full-detail building (the ground blocks everything below)"""
    def __init__(s, t, ppm=16):
        s.D = dirs(); s.maps = []; lo, hi = t.P.min(0), t.P.max(0); c = (lo + hi) / 2; r = np.linalg.norm(hi - lo) / 2 + .5; W = int(2 * r * ppm)
        for d in s.D:
            u = np.cross([0, 1, 0], d); u /= max(np.linalg.norm(u), 1e-6); v = np.cross(d, u); R = np.stack([u, v, d]); o = R @ c; Q = t.P @ R.T; q = np.stack([(Q[:, 0] - o[0] + r) * ppm, (o[1] + r - Q[:, 1]) * ppm, Q[:, 2]], 1).astype(np.float32); z = np.full((W, W), -1e9, np.float32); cl = np.zeros((W, W, 3), np.float32); raster(q, t.N, t.UV, t.T, t.tid, *t.tex, W, W, cl, np.zeros_like(cl), z, True); s.maps.append((R, o, r, ppm, z))
    def see(s, P, k, bias):
        R, o, r, m, z = s.maps[k]; Q = P @ R.T; x = np.clip(((Q[:, 0] - o[0] + r) * m).astype(int), 0, z.shape[1] - 1); y = np.clip(((o[1] + r - Q[:, 1]) * m).astype(int), 0, z.shape[0] - 1); return Q[:, 2] + bias >= z[y, x]
    def ao(s, P, N):
        a = np.zeros(len(P)); b = np.zeros(len(P)); q = P + N * .09
        for k, d in enumerate(s.D): w = np.maximum(N @ d, 0) * (1. if d[1] > 0 else .22); a += w * s.see(q, k, .10); b += w
        return a / np.maximum(b, 1e-6)
    def any(s, P): 
        r = np.zeros(len(P), bool)
        for k, d in enumerate(s.D):
            if d[1] > -.6: r |= s.see(P, k, .05)
        return r
from cards import raster
WIN = dict(S2B2="W", S2B3="W", S5B1="WE", S1B1="W", S3B1="W", S2B1="N")   # other sides that have windows
def hull(src, mi):
    """far view: the outline of the walls pulled up to the eaves, with the convex shape of the roof on top"""
    from scipy.spatial import ConvexHull
    W = [(P[T], N[T]) for m, P, N, U, T in src if m.startswith(WALL)]; V = np.concatenate([w[0] for w in W]); nn = np.concatenate([w[1] for w in W]).mean(1); ar = np.linalg.norm(np.cross(V[:, 1] - V[:, 0], V[:, 2] - V[:, 0]), axis=1); k = (np.abs(nn[:, 1]) < .2) & (ar > .4); w = V[k].reshape(-1, 3); a = np.repeat(ar[k], 3)
    R = [P[np.unique(T)] for m, P, N, U, T in src if m.startswith("Roof")]; R = np.concatenate(R) if R else np.zeros((0, 3)); eave = np.percentile(R[:, 1], .5) if len(R) else np.percentile(np.concatenate([P[np.unique(T)] for m, P, N, U, T in src if m == "Concrete_Plaster" or m == "Concrete_Smooth"])[:, 1], 98)
    w = w[w[:, 1] < eave + .5]; q = np.round(w[:, [0, 2]] * 4).astype(np.int32); h = cv2.approxPolyDP(cv2.convexHull(q), 3.0, True)[:, 0] / 4.; h = h[np.argsort(np.arctan2(*(h - h.mean(0)).T))]
    tris = []; nr = []
    for i in range(len(h)):
        a, b = h[i], h[(i + 1) % len(h)]; d = b - a; n = np.array([d[1], 0, -d[0]]); n = n / np.linalg.norm(n); c = np.array([*(a + b) / 2 - h.mean(0)]); n = n if n[0] * c[0] + n[2] * c[1] > 0 else -n; A, B = np.array([a[0], 0, a[1]]), np.array([b[0], 0, b[1]]); E = np.array([0, eave, 0]); tris += [[A, B, B + E], [A, B + E, A + E]]; nr += [n, n]
    top = np.array([[x, eave, z] for x, z in h])
    if len(R):
        H = R[ConvexHull(R).vertices]; keep = []
        for v in H[np.argsort(-H[:, 1])]:
            if all(np.linalg.norm(v - u) > 1.1 for u in keep): keep.append(v)
        top = np.concatenate([top, np.array(keep)])
        H = ConvexHull(top, qhull_options="QJ Pp")
        for f, e in zip(H.simplices, H.equations):
            if e[1] > -.5: tris.append(list(top[f])); nr.append(e[:3])
    else:
        for i in range(1, len(h) - 1): tris.append([top[0], top[i], top[i + 1]]); nr.append(np.array([0, 1., 0]))
    v = np.array(tris); n = np.array(nr); f = (np.cross(v[:, 1] - v[:, 0], v[:, 2] - v[:, 0]) * n).sum(1) < 0; v[f] = v[f][:, ::-1]; P = v.reshape(-1, 3).astype(np.float32); return np.arange(len(P)).reshape(-1, 3), P, np.repeat(n, 3, 0).astype(np.float32), np.zeros((len(P), 2), np.float32), np.full(len(P), mi["Concrete"])
def bake(name, lods=(9000, 2400, 0)):
    import time; t0 = time.time(); src = [q for q in orient(name) if q[0] in MAP]; t = tree(src); vis = Vis(t); C = t.P[t.T].mean(1); nf = np.cross(t.P[t.T[:, 1]] - t.P[t.T[:, 0]], t.P[t.T[:, 2]] - t.P[t.T[:, 0]]); nf /= np.maximum(np.linalg.norm(nf, axis=1, keepdims=True), 1e-9); seen = vis.any(C + nf * .02) | vis.any(C - nf * .02); A3 = np.linalg.norm(np.cross(t.P[t.T[:, 1]] - t.P[t.T[:, 0]], t.P[t.T[:, 2]] - t.P[t.T[:, 0]]), axis=1); L = np.nonzero(~seen & (A3 > .03))[0]; g = np.array([[a, b, 1 - a - b] for a in (.04, .2, .4, .6, .8, .92) for b in (.04, .2, .4, .6, .8, .92) if a + b < .97], np.float32)
    for w in g: C2 = (t.P[t.T[L]] * w[None, :, None]).sum(1); seen[L] |= vis.any(C2 + nf[L] * .02) | vis.any(C2 - nf[L] * .02)
    if 1: pass
    lay = np.array([MAP[k][0] for k in t.kind]); box = np.array([MAP[k][2] for k in t.kind], bool); win = np.isin(lay, (15, 16, 17)); seen |= win; vm = np.zeros(len(t.P), int); mats = sorted(MAP); mi = {m: i for i, m in enumerate(mats)}; vm[t.T.ravel()] = np.repeat([mi[k] for k in t.kind], 3); MB = np.array([MAP[m][2] for m in mats], bool)
    # the four sides and the roof, drawn once: colour, sky visibility, windows
    lo, hi = t.P.min(0), t.P.max(0); tiles = {}; al = np.ones(len(t.T), bool)
    for k, R in SIDES.items():
        q = np.array([[x, y, z] for x in (lo[0], hi[0]) for y in (lo[1], hi[1]) for z in (lo[2], hi[2])]) @ R.T; a, b = q.min(0), q.max(0); m = {"T": 7}.get(k, 20 if (k == "S" or (k in WIN.get(name, ""))) else 8); org = (a[0] - .2, b[1] + .2); W, H = int(np.ceil((b[0] - a[0] + .4) * m)), int(np.ceil((b[1] - a[1] + .4) * m)); ss = 2 if m > 10 else 3; c, cov, n, z = view(t, al, R, m, org, W, H, ss=ss)
        V = (t.P @ R.T).astype(np.float32); Q = np.stack([(V[:, 0] - org[0]) * m, (org[1] - V[:, 1]) * m, V[:, 2]], 1).astype(np.float32); zb = np.full((H, W), -1e9, np.float32); wn = np.zeros((H, W, 3), np.float32); nn = np.zeros((H, W, 4), np.float32); wv = np.zeros(len(t.P), np.float32); wv[t.T[win].ravel()] = 1; raster(Q, np.concatenate([t.N, wv[:, None]], 1).astype(np.float32), t.UV, t.T, t.tid, *t.tex, W, H, wn, nn, zb, True); ok = zb > -1e8; yy, xx = np.nonzero(ok); p = np.stack([org[0] + (xx + .5) / m, org[1] - (yy + .5) / m, zb[ok]], 1) @ R; nr = nn[ok][:, :3]; nr /= np.maximum(np.linalg.norm(nr, axis=1, keepdims=True), 1e-6); fl = (nr @ R[2]) < 0; nr[fl] *= -1; ao = np.ones((H, W), np.float32); ao[ok] = np.maximum(vis.ao(p, nr), .3) if k != 'T' else .55 + .45 * vis.ao(p, nr); w = np.zeros((H, W), np.float32); w[ok] = nn[ok][:, 3]; dl = np.dstack([dilate(c, cov), dilate(np.dstack([cv2.GaussianBlur(ao, (3, 3), .7) * cov, w * cov, cov * 0]), cov)[..., :2]]); tiles[k] = dict(img=dl.astype(np.float32), org=org, m=m, z=zb)
    # levels of detail
    out = []; keep = seen & ~((lay == IRON)); I0 = t.T[keep]; P, N, U, M, T = weld(t.P, t.N, t.UV, vm, I0); U2 = np.where(MB[M][:, None], 0, U); irn = t.T[(lay == IRON)]
    for j, tg in enumerate(lods):
        if j == 0:
            # plain walls stay as they are: only parts with many small triangles are worth reducing
            from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components as cc
            _, w = np.unique(np.round(P * 500).astype(np.int64), axis=0, return_inverse=True); w = w.reshape(-1); E = w[T]; nn = w.max() + 1; c = cc(coo_matrix((np.ones(len(E) * 2), (np.r_[E[:, 0], E[:, 1]], np.r_[E[:, 1], E[:, 2]])), (nn, nn)), directed=False)[1][E[:, 0]]; ar = np.linalg.norm(np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]]), axis=1) / 2; ct = np.bincount(c); ca = np.bincount(c, ar); big = (ca / np.maximum(ct, 1) > .12)[c] | (ar > 1.5); TB, T0 = T[big], T; T = T[~big]; tg = max(tg - len(TB), 4000)
            X, e = cut(P, N, U2, T,  tg, err={"S1B1": .03, "S2B3": .007}.get(name, .02), opt=8, wn=.25, wu=.08); X = np.concatenate([X, TB]); T = T0
        elif j == 1:
            _, f, iv = np.unique(np.concatenate([np.round(P * 400), np.round(N * 2)], 1).astype(np.int64), axis=0, return_index=True, return_inverse=True); T1 = iv.reshape(-1)[T]; T1 = T1[(T1[:, 0] != T1[:, 1]) & (T1[:, 1] != T1[:, 2]) & (T1[:, 0] != T1[:, 2])]; P, N, U, M = P[f], N[f], U[f] * 0, M[f]; X, e = cut(P, N, U, T1, tg, err=.04, opt=8, wn=.06, wu=0)
        else: X, P, N, U, M = hull(src, mi); e = 0
        parts = [(X, P, N, U, M)] + ([(irn, t.P, t.N, t.UV, vm)] if j < 2 and len(irn) else []); surf = []
        for q, (X, p, n, u, mt) in enumerate(parts):
            fn = np.cross(p[X[:, 1]] - p[X[:, 0]], p[X[:, 2]] - p[X[:, 0]]); fa = np.linalg.norm(fn, axis=1); ok = fa > 1e-7; X = X[ok]; fn = fn[ok] / fa[ok][:, None]; FN = n[X].mean(1); sg = np.sign((fn * FN).sum(1)); sg[sg == 0] = 1; fn *= sg[:, None]; fm = mt[X[:, 0]]; c = p[X].mean(1)
            # each face reads the baked side that really shows it
            best = np.full(len(X), -9.); side = np.zeros(len(X), int)
            for k, (s, R) in enumerate(SIDES.items()):
                tl = tiles[s]; Q = c @ R.T; H, W = tl["z"].shape; x = np.clip(((Q[:, 0] - tl["org"][0]) * tl["m"]).astype(int), 0, W - 1); y = np.clip(((tl["org"][1] - Q[:, 1]) * tl["m"]).astype(int), 0, H - 1); gap = tl["z"][y, x] - Q[:, 2]; sc = fn @ R[2] - np.clip(np.abs(gap) - .12, 0, 3) * .8 * (j < 2) + (.12 if s == "S" else 0); g = sc > best; best[g] = sc[g]; side[g] = k
            P3 = p[X].reshape(-1, 3); N3 = n[X].reshape(-1, 3); U3 = u[X].reshape(-1, 2).copy(); m3 = np.repeat(fm, 3); s3 = np.repeat(side, 3); f3 = np.repeat(fn, 3, 0); b3 = MB[m3]; ax = np.abs(f3).argmax(1); bu = np.where((ax == 0)[:, None], P3[:, [2, 1]], np.where((ax == 1)[:, None], P3[:, [0, 2]], P3[:, [0, 1]])) / 2.1; U3[b3] = bu[b3] * [1, -1]
            fl = np.floor(np.minimum.reduceat(U3, np.arange(0, len(U3), 3), axis=0)); U3 = U3 - np.repeat(fl, 3, 0)
            uv2 = np.zeros((len(P3), 2)); 
            for k, (s, R) in enumerate(SIDES.items()): tl = tiles[s]; g = s3 == k; Q = P3[g] @ R.T; uv2[g] = np.stack([(Q[:, 0] - tl["org"][0]) * tl["m"], (tl["org"][1] - Q[:, 1]) * tl["m"]], 1)
            col = np.ones((len(P3), 4), np.float32)
            for m in np.unique(fm): l, tc, _ = MAP[mats[m]]; tn = np.ones(3) if tc is None else np.array(tc) / np.maximum(mean(l), 1e-3); g = m3 == m; col[g, :3] = np.sqrt(np.clip(tn / 4, 0, 1)); col[g, 3] = l / 255
            surf.append((["walls", "iron"][q], P3, N3, U3, col, uv2, s3))
        out.append(surf); print(name, j, "tris", [len(q[1]) // 3 for q in surf], "err %.3f" % e, flush=True)
    import pickle; pickle.dump(dict(tiles={k: dict(img=v["img"]) for k, v in tiles.items()}, lods=out, lo=lo, hi=hi), open(f"{OUT}/{name}.pkl", "wb")); print(name, len(t.T), "->", keep.sum(), "%.0fs" % (time.time() - t0), flush=True)
def panes(P, N, U, C, sd):
    """windows: every corner gets its place on the front of a furnished room (0..1, x + 4 + 2 * sort of room: 0 at home, 1 large, 2 shop); the boxes that stood behind some windows become one pane each"""
    from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components as cc
    l = np.round(C[::3, 3] * 255).astype(int); Q = P.reshape(-1, 3, 3).astype(float); M = N.reshape(-1, 3, 3).mean(1); R = np.zeros((len(P), 2)); keep = np.ones(len(l), bool); new = []; cur = []
    def comps(L):
        T = np.nonzero(np.isin(l, L))[0]
        if not len(T): return
        _, w = np.unique(np.round(Q[T].reshape(-1, 3) * 50).astype(int), axis=0, return_inverse=True); w = w.reshape(-1, 3); g = cc(coo_matrix((np.ones(len(w) * 2), (np.r_[w[:, 0], w[:, 1]], np.r_[w[:, 1], w[:, 2]])), (w.max() + 1,) * 2), directed=False)[1][w[:, 0]]
        for c in np.unique(g): yield T[g == c]
    up = np.array([0, 1., 0])
    # curtains and panes: neighbours in one plane belong to one window
    W = []
    for t in comps((15, 17)):
        q = Q[t].reshape(-1, 3); n = M[t].mean(0)
        if abs(n[1]) > .5 or np.linalg.norm(n) < .5: R[(t[:, None] * 3 + [0, 1, 2]).ravel()] = [4.5, .5]; continue
        n = n * [1, 0, 1]; n /= np.linalg.norm(n); x = np.cross(up, n); W.append([t, n, x, (q @ x).min(), (q @ x).max(), q[:, 1].min(), q[:, 1].max(), (q @ n).mean(), int(l[t[0]])])
    done = [False] * len(W)
    for i, a in enumerate(W):
        if done[i]: continue
        G = [i]; done[i] = True; lo, hi = a[3], a[4]
        for k, b in enumerate(W):
            if not done[k] and a[1] @ b[1] > .97 and abs(a[7] - b[7]) < .3 and b[5] < a[6] and b[6] > a[5] and b[3] < hi + .25 and b[4] > lo - .25 and max(hi, b[4]) - min(lo, b[3]) < 3.4: done[k] = True; G.append(k); lo, hi = min(lo, b[3]), max(hi, b[4])
        y0 = min(W[k][5] for k in G); y1 = max(W[k][6] for k in G); glass = any(W[k][8] == 17 for k in G); shop = y0 < 1.35 and glass; w, h = (5.4, 3.3) if shop else (3.6, 2.7); f = -.02 if shop else (y0 - .85 if y1 - y0 < 1.85 else y0 - .12)
        for k in G: t = (W[k][0][:, None] * 3 + [0, 1, 2]).ravel(); R[t, 0] = np.clip(.5 + (P[t] @ a[2] - (lo + hi) / 2) / w, .003, .997) + (8. if shop else 4.); R[t, 1] = np.clip((P[t, 1] - f) / h, .003, .997); cur.append((a[1], a[2], W[k][3], W[k][4], W[k][5], W[k][6], W[k][7]))
    for t in comps((16,)):
        q = Q[t].reshape(-1, 3); ar = np.linalg.norm(np.cross(Q[t, 1] - Q[t, 0], Q[t, 2] - Q[t, 0]), axis=1); d = (M[t] * ar[:, None]).sum(0) * [1, 0, 1]; keep[t] = False
        if np.linalg.norm(d) < .1: continue
        d = np.eye(3)[np.abs(d).argmax()] * np.sign(d[np.abs(d).argmax()]); x = np.cross(up, d); a, b = (q @ x).min(), (q @ x).max(); y0, y1 = q[:, 1].min(), q[:, 1].max(); z = (q @ d).max()
        for c in cur:
            if c[0] @ d > .9 and c[2] < b and c[3] > a and c[4] < y1 and c[5] > y0 and abs(c[6] - z) < .6: z = min(z, c[6] - .04)
        big = b - a > 3.2; w, h = (b - a, y1 - y0) if big else (3.6, 2.7); f = y0 if big else y0 - .3; K = [(a, y0), (b, y0), (b, y1), (a, y1)]
        for i in (0, 1, 2, 0, 2, 3): new.append((x * K[i][0] + up * K[i][1] + d * (z - .01), d, (np.clip(.5 + (K[i][0] - (a + b) / 2) / w, .003, .997) + (6. if big else 4.), np.clip((K[i][1] - f) / h, .003, .997))))
    k3 = np.repeat(keep, 3); m = len(new); col = np.tile([.5, .5, .5, 16 / 255.], (m, 1)); A = lambda a, b: np.concatenate([a[k3], np.array(b, a.dtype).reshape((m,) + a.shape[1:])]); print("   windows", len(W), "->", len(set(map(tuple, np.round(R[R[:, 0] > 3][:, :1], 2)))), "room panes", m // 6)
    return A(P, [v[0] for v in new]), A(N, [v[1] for v in new]), A(U, np.zeros((m, 2))), A(C, col), A(sd, np.zeros((m, sd.shape[1]))), A(R, [v[2] for v in new])
def pack(names, W=2048):
    import pickle, subprocess, json; D = {n: pickle.load(open(f"{OUT}/{n}.pkl", "rb")) for n in names}; R = sorted(((v["img"].shape[0], v["img"].shape[1], n, k) for n in names for k, v in D[n]["tiles"].items()), reverse=True); at = {}; x = y = h = 0; sky = np.zeros(W, int)
    for hh, ww, n, k in R:                                            # skyline packing
        best = None
        for q in range(0, W - ww - 4, 4):
            t = sky[q:q + ww + 4].max()
            if best is None or t < best[0]: best = (t, q)
        t, q = best; at[n, k] = (q + 2, t + 2); sky[q:q + ww + 4] = t + hh + 4
    H = int(np.ceil(sky.max() / 256) * 256); A = np.zeros((H, W, 4), np.float32); A[..., 3] = .45; cv = np.zeros((H, W), np.float32)
    for hh, ww, n, k in R:
        x, y = at[n, k]; i = D[n]["tiles"][k]["img"]; i = np.pad(i, ((2, 2), (2, 2), (0, 0)), "edge"); a = np.clip(i[..., 3], 0, 1) * .45; w = np.clip(i[..., 4] * 1.0, 0, 1); A[y - 2:y + hh + 2, x - 2:x + ww + 2] = np.dstack([i[..., :3], a * (1 - w) + w]); cv[y - 2:y + hh + 2, x - 2:x + ww + 2] = 1
    A[..., :3] = dilate(A[..., :3] * cv[..., None], cv); im = np.dstack([np.clip(A[..., :3], 0, 1) ** (1 / 2.2), np.clip(A[..., 3], 0, 1)]); cv2.imwrite(f"{OUT}/old_a.png", (im[..., [2, 1, 0, 3]] * 255 + .5).astype(np.uint8)); print("atlas", W, H, "used %.0f%%" % (cv.mean() * 100)); info = {}
    for n in names:
        for j, sf in enumerate(D[n]["lods"]):
            parts = []
            for nm, P, N, U, C, U2, sd in sf:
                rm = None
                if j == 0 and nm == "walls": U2 = np.c_[U2, np.arange(len(U2))]; P, N, U, C, sd2, rm = panes(P, N, U, C, np.c_[sd, U2]); sd, U2 = sd2[:, 0].astype(int), sd2[:, 1:3]
                o = np.array([at[n, k] for k in SIDES])[sd]; uv = (U2 + o) / [W, H]
                if rm is not None: uv = np.where(rm[:, :1] > 3, rm, uv)
                key = np.concatenate([np.round(P * 1000), np.round(N * 60), np.round(U * 1500), np.round(C * 255), np.round(uv * 8192)], 1).astype(np.int64); _, f, inv = np.unique(key, axis=0, return_index=True, return_inverse=True); inv = inv.reshape(-1, 3)
                g = np.cross(P[f][inv[:, 1]] - P[f][inv[:, 0]], P[f][inv[:, 2]] - P[f][inv[:, 0]]); fl = (g * N[f][inv].sum(1)).sum(1) < 0; inv[fl] = inv[fl][:, ::-1]; parts.append((nm, P[f], N[f], (U if j == 0 or nm == "iron" else uv)[f], inv, C[f] if j == 0 or nm == "iron" else None, uv[f] if j == 0 or nm == "iron" else None))
            hm(f"{OUT}/{n}_{j}.hm", parts)
        lo, hi = D[n]["lo"], D[n]["hi"]; info[n] = dict(lo=[round(float(v), 2) for v in lo], hi=[round(float(v), 2) for v in hi])
    json.dump(info, open(f"{OUT}/old.json", "w")); print(json.dumps(info))
if __name__ == "__main__":
    from concurrent.futures import ProcessPoolExecutor
    B = ["S1B1", "S1B2", "S1B3", "S1B4", "S2B1", "S2B2", "S2B3", "S3B1", "S4B1", "S5B1"]
    if sys.argv[1] == "bake":
        with ProcessPoolExecutor(4) as ex: list(ex.map(bake, sys.argv[2:] or B))
    if sys.argv[1] == "pack": pack(B)
