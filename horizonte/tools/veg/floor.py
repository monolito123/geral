"""floor.py cards | plants   -> data/flora: the ground layer, made from photo-scanned plants (Poly Haven, CC0)

cards:  patches of meadow, dry grass and forest floor, each composed of a few dozen scanned plants and photographed from 24 degrees above,
        the angle at which one looks at the ground a few steps ahead. The shader lays them out as slanted cards (shaders/tuft.gdshader).
plants: single ferns, nettles, stumps, logs, branches and roots with fewer triangles, all in two shared textures."""
import sys, os, glob, json, numpy as np, cv2
sys.path[:0] = [os.path.dirname(os.path.abspath(__file__))]
from twigs import *
O = f"{S}/trees/out/floor"; os.makedirs(O, exist_ok=True); EL = 24.0; W = 512

def load(a, dry=False, size=1024):
    """every object of a scan: [P, N, UV, T], foot at the origin, and its picture with cut-out"""
    sc = Scan(f"{PH}/{a}/{a}.gltf"); al = glob.glob(f"{PH}/{a}/textures/*_alpha_*"); out = {}; tex = {}
    for nm, mi, P, N, U, T in sc.parts():
        if mi not in tex:
            m = sc.mat(mi); f = glob.glob(f"{PH}/{a}/textures/*dry_diff*"); im = cv2.cvtColor(cv2.imread(f[0] if dry and f else m["diff"]), cv2.COLOR_BGR2RGB); b = cv2.imread(al[0], 0) if al else np.full(im.shape[:2], 255, np.uint8)
            if b.shape != im.shape[:2]: b = cv2.resize(b, im.shape[1::-1], interpolation=cv2.INTER_AREA)
            lin = (im / 255.) ** 2.2; k = (cv2.erode(b, np.ones((3, 3), np.uint8)) / 255.).astype(np.float32); lin = dilate((lin * k[..., None]).astype(np.float32), k); tex[mi] = np.dstack([cv2.resize(lin, (size, size), interpolation=cv2.INTER_AREA), cv2.resize(b / 255., (size, size), interpolation=cv2.INTER_AREA)]).astype(np.float32)
        out.setdefault(nm.replace("_LOD0", ""), []).append((P, N, U, T, (a, dry, mi)))
    r = {}
    for nm, L in out.items():
        P = np.concatenate([l[0] for l in L]); lo = P[P[:, 1] < P[:, 1].min() + .15 * np.ptp(P[:, 1])]; c = np.array([lo[:, 0].mean(), P[:, 1].min(), lo[:, 2].mean()], np.float32); r[nm] = [(p - c, n, u, t, k) for p, n, u, t, k in L]
    return r, {(a, dry, k): v for k, v in tex.items()}

class Set:
    def __init__(s): s.o = {}; s.t = {}
    def add(s, a, dry=False): o, t = load(a, dry); s.o.update({(k + "/dry" if dry else k): v for k, v in o.items()}); s.t.update(t); return s
    def names(s, *w): return [k for k in s.o if any(x in k for x in w) and k.endswith("/dry") == w[0].endswith("/dry")]

def patch(st, spec, seed, rx=.40, rz=.24, H=W, ground=.0):
    """spec: [(object, how many, smallest, largest, tint)]; returns colour, cover and the height of the picture in metres"""
    g = np.random.default_rng(seed); P, L, U, T, I = [], [], [], [], []; o = 0; tx = Textures(); use = []
    for nm, n, a, b, tint in spec:
        for _ in range(n):
            r = np.sqrt(g.random()) * (1 if n > 3 else .7); t = g.random() * 2 * np.pi; s = g.uniform(a, b); y = g.random() * 2 * np.pi; c, q = np.cos(y) * s, np.sin(y) * s; M = np.array([[c, 0, q], [0, s, 0], [-q, 0, c]]); lean = g.normal(0, .10, 2); br = g.uniform(.80, 1.12)
            for p, nn, u, tr, key in st.o[nm]:
                v = p @ M.T; v = v + np.stack([v[:, 1] * lean[0], v[:, 1] * 0 - .01 * s, v[:, 1] * lean[1]], 1); h = v[:, 1:2].copy(); v = v + [r * np.cos(t) * rx, 0, r * np.sin(t) * rz]
                if key not in tx.key: tx.key[key] = len(tx.o); d = st.t[key]; tx.o.append(tx.n); tx.w.append(d.shape[1]); tx.h.append(d.shape[0]); tx.d.append(d.reshape(-1, 4)); tx.n += d.shape[0] * d.shape[1]
                P.append(v); L.append(np.concatenate([h, np.full((len(v), 1), br), np.full((len(v), 1), tint)], 1)); U.append(u); T.append(tr + o); I.append(np.full(len(tr), tx.key[key])); o += len(v)
    P, L, U, T, I = (np.concatenate(x) for x in (P, L, U, T, I)); Hp = np.percentile(P[:, 1], 99.5); e = np.radians(EL); d = np.array([0, np.sin(e), np.cos(e)]); up = norm(np.array([0, 1., 0]) - d * d[1]); R = np.stack([np.cross(up, d), up, d]); sc = W / 1.0; low = -rz * np.sin(e) - .012
    t = Tree(P, L, U, T, I, None, tx.pack()); col, cov, l, _ = view(t, np.arange(len(T)), R, sc, (-.5, low + H / sc), W, H, ss=4, light=L.astype(np.float32)); l = l / np.maximum(cov, 1e-3)[..., None]
    ao = .30 + .70 * np.clip(l[..., 0] / (.55 * Hp), 0, 1) ** .75; c = col / np.maximum(cov, 1e-3)[..., None] * (ao * l[..., 1])[..., None]; w = l[..., 2:3]; c = c * (1 + w * np.array([.9, .25, -.5])); return c, cov, Hp

def cards():
    st = Set()
    for a in ("grass_medium_01", "grass_medium_02", "celandine_01", "shrub_sorrel_01", "nettle_plant", "weed_plant_02", "dandelion_01", "fern_02", "moss_01", "grass_bermuda_01", "flower_heliophila", "shrub_03", "shrub_04"): st.add(a)
    st.add("grass_medium_01", True); st.add("grass_medium_02", True); G1 = lambda k, d="": f"grass_medium_01_{k}{d}"; G2 = lambda k, d="": f"grass_medium_02_{k}{d}"; D = "/dry"; mo = [k for k in st.o if k.startswith("moss_01") and k[-1] not in "ij"]
    big = lambda n, a, b, d="", t=0.: [(G1(k, d), n, a, b, t) for k in ("large_a", "large_b", "large_c", "mid_a", "mid_b", "mid_c")]; sml = lambda n, a, b, d="", t=0.: [(G1(k, d), n, a, b, t) for k in ("small_a", "small_b", "tiny_a", "tiny_f")]; tall = lambda n, a, b, d="", t=0.: [(G1(k, d), n, a, b, t) for k in ("tall_a", "tall_b", "tall_c")]
    T_ = [  # tall ones, 1 m x 0.75 m
        big(3, 1.3, 1.9) + sml(3, 1.2, 1.7) + tall(1, 1.3, 1.8),
        big(2, 1.3, 1.8) + [(G2(k), 2, 1.1, 1.6, 0) for k in "cde"] + tall(3, 1.5, 2.1) + sml(3, 1.2, 1.7),
        big(2, 1.2, 1.7) + sml(3, 1.2, 1.6) + [("dandelion_01_a", 2, 1.0, 1.3, 0), ("dandelion_01_b", 2, 1.0, 1.3, 0), ("celandine_01_c", 3, 1.0, 1.4, 0), ("celandine_01_d", 2, 1.0, 1.4, 0)],
        big(2, 1.3, 1.8) + sml(3, 1.2, 1.6) + tall(1, 1.4, 1.9) + [("flower_heliophila_medium", 2, .7, .95, 0), ("flower_heliophila_small", 3, .9, 1.3, 0), ("shrub_03_a", 2, .9, 1.2, 0)],
        big(2, 1.3, 1.8, D) + sml(2, 1.2, 1.7, D) + big(1, 1.2, 1.7) + tall(1, 1.4, 1.9, D),
        [(G2(k, D), 3, 1.2, 1.7, 0) for k in "cde"] + tall(4, 1.6, 2.3, D) + big(1, 1.3, 1.7, D),
        [("nettle_plant_tall_a", 4, 1.5, 2.2, 0), ("nettle_plant_tall_b", 4, 1.5, 2.2, 0), ("nettle_plant_medium_a", 5, 1.5, 2.1, 0), ("nettle_plant_medium_b", 5, 1.5, 2.1, 0), ("nettle_plant_small_a", 6, 1.5, 2.2, 0)] + tall(1, 1.4, 1.9) + sml(2, 1.3, 1.8),
        [(G2("e", D), 2, 1.0, 1.4, 0), (G2("d", D), 2, .9, 1.3, 0), (G2("b", D), 2, 1.0, 1.5, 0)] + tall(1, 1.4, 1.8, D)]
    B_ = [  # low ones, 1 m x 0.5 m
        [("fern_02_a", 3, .42, .62, 0), ("fern_02_d", 3, .42, .62, 0)] + [(k, 7, 1.6, 2.6, 0) for k in mo] + sml(1, 1.0, 1.4),
        [("celandine_01_a", 7, .8, 1.2, 0), ("celandine_01_b", 8, .8, 1.2, 0), ("celandine_01_e", 6, .8, 1.2, 0), ("celandine_01_c", 1, .9, 1.1, 0)] + sml(1, 1.0, 1.4),
        [("shrub_sorrel_01_" + k, 9, 1.7, 2.5, 0) for k in "bcef"] + [("shrub_sorrel_01_a", 3, 1.7, 2.2, 0), ("shrub_sorrel_01_d", 3, 1.7, 2.2, 0)] + [(k, 4, 1.5, 2.3, 0) for k in mo[:5]],
        [(k, 26, 1.7, 3.0, 0) for k in mo] + sml(1, .9, 1.2) + [("shrub_sorrel_01_b", 3, 1.5, 2.0, 0)],
        [("weed_plant_02_" + k, 3, 1.0, 1.5, 0) for k in "abcde"] + sml(2, 1.0, 1.5) + [("shrub_sorrel_01_c", 4, 1.6, 2.2, 0)],
        [(G1(k), 3, .9, 1.4, 0) for k in ("small_a", "small_b", "mid_c", "tiny_a", "tiny_d", "tiny_e", "tiny_f")] + [("grass_bermuda_01_medium_" + k, 2, 1.3, 1.9, 0) for k in "abdef"],
        [(G1(k), 3, .62, .85, 0) for k in ("large_a", "large_b", "large_c")] + [(G1(k), 4, .6, .85, 0) for k in ("small_a", "small_b", "mid_c")] + [("shrub_sorrel_01_b", 3, 1.0, 1.4, 0)],
        [(G1(k), 3, .62, .85, 0) for k in ("large_a", "large_b", "large_c")] + [(G1(k), 4, .6, .85, 0) for k in ("small_a", "small_b", "mid_b")] + [("dandelion_01_e", 2, .8, 1.0, 0), ("dandelion_01_a", 1, .75, .9, 0)]]
    rgb = np.zeros((1280, 2048, 3), np.float32); al = np.zeros((1280, 2048), np.float32); info = []
    for i, sp in enumerate(T_ + B_):
        t = i < 8; H = 384 if t else 256; x, y = i % 4 * W, (i // 4 * 384 if t else 768 + (i - 8) // 4 * 256); c, a, Hp = patch(st, sp, 40 + i, rz=.22 if t else .26, H=H); a[:3] = 0; a[:, :3] = 0; a[:, -3:] = 0; rgb[y:y + H, x:x + W] = dilate((c * a[..., None]).astype(np.float32), a); al[y:y + H, x:x + W] = a; m = (c * a[..., None]).sum((0, 1)) / a.sum(); info.append([round(float(v), 4) for v in m] + [round(float(Hp), 3)]); print(i, "colour", info[-1][:3], "height %.2f" % Hp, "cover %.2f" % a.mean(), flush=True)
    # albedo of leaves in the open: all kinds share one scale so that their differences stay
    s = np.where(rgb <= .0031308, rgb * 12.92, 1.055 * np.clip(rgb, 1e-6, 1) ** (1 / 2.4) - .055); cv2.imwrite(f"{O}/ground.png", np.dstack([s[..., ::-1] * 255, al * 255]).clip(0, 255).astype(np.uint8)); json.dump(info, open(f"{O}/ground.json", "w")); v = s * al[..., None] + .72 * (1 - al[..., None]); cv2.imwrite(f"{S}/shots/ground_at.jpg", (v[..., ::-1] * 255).clip(0, 255).astype(np.uint8), [1, 88])

# name: (scan, object, triangles near / far)
PLANTS = dict(fern_a=("fern_02", "fern_02_a", 760, 300), fern_b=("fern_02", "fern_02_b", 1300, 520), fern_c=("fern_02", "fern_02_c", 1300, 520), fern_d=("fern_02", "fern_02_d", 760, 300), nettle_a=("nettle_plant", "nettle_plant_tall_a", 900, 380), nettle_b=("nettle_plant", "nettle_plant_medium_a", 760, 320),
              celan_a=("celandine_01", "celandine_01_b", 420, 200), weed_a=("weed_plant_02", "weed_plant_02_a", 420, 200), shrub_a=("shrub_02", "shrub_02_a", 1700, 700), shrub_b=("shrub_02", "shrub_02_d", 1300, 560))
WOOD = dict(trunk_1=("dead_tree_trunk", "", 520, 150), trunk_2=("dead_tree_trunk_02", "", 760, 220), stump_1=("tree_stump_01", "", 700, 200), stump_2=("tree_stump_02", "", 560, 160), root_1=("root_cluster_01", "", 1000, 300), branch_a=("dry_branches_medium_01", "_a", 420, 160), branch_b=("dry_branches_medium_01", "_b", 260, 90), branch_c=("dry_branches_medium_01", "_c", 220, 80), debris_a=("bark_debris_01", "_a", 150, 60), debris_c=("bark_debris_01", "_c", 150, 60))
ROCK = dict(rock_m1=("rock_moss_set_01", "rock01", 620, 150), rock_m2=("rock_moss_set_01", "rock03", 520, 130), rock_m3=("rock_moss_set_01", "rock04", 620, 150), rock_m4=("rock_moss_set_01", "rock05", 620, 150), rock_g1=("rock_moss_set_02", "rock07", 620, 150), rock_g2=("rock_moss_set_02", "rock08", 620, 150), rock_g3=("rock_moss_set_02", "rock12", 620, 150), rock_g4=("rock_moss_set_02", "rock13", 620, 150),
            rock_d1=("namaqualand_boulder_02", "", 900, 220), rock_d2=("namaqualand_boulder_03", "", 620, 150), rock_d3=("namaqualand_boulder_05", "", 620, 150), rock_d4=("namaqualand_boulder_06", "", 620, 150), rock_s1=("boulder_01", "", 800, 200))
SHEET = dict(plants=(2048, 1024, dict(fern_02=(0, 0, 1024), nettle_plant=(1024, 0, 512), shrub_02=(1536, 0, 512), celandine_01=(1024, 512, 512), weed_plant_02=(1536, 512, 512))),
             wood=(2048, 2048, dict(dead_tree_trunk_02=(0, 0, 1024), tree_stump_01=(1024, 0, 1024), dead_tree_trunk=(0, 1024, 1024), root_cluster_01=(1024, 1024, 512), tree_stump_02=(1536, 1024, 512), dry_branches_medium_01=(1024, 1536, 512), bark_debris_01=(1536, 1536, 512))),
             rock=(2048, 2048, dict(rock_moss_set_01=(0, 0, 1024), rock_moss_set_02=(1024, 0, 1024), namaqualand_boulder_02=(0, 1024, 1024), namaqualand_boulder_03=(1024, 1024, 512), namaqualand_boulder_05=(1536, 1024, 512), namaqualand_boulder_06=(1024, 1536, 512), boulder_01=(1536, 1536, 512))))

def sheet(name):
    W_, H_, box = SHEET[name]; A = np.zeros((H_, W_, 4), np.uint8); N = np.zeros((H_, W_, 3), np.uint8); N[:] = (255, 128, 128); cut = name == "plants"; mean = {}
    for a, (x, y, z) in box.items():
        t = f"{PH}/{a}/textures/"; rs = lambda im: cv2.resize(im, (z, z), interpolation=cv2.INTER_AREA); im = (cv2.imread(glob.glob(t + "*_diff_2k.jpg")[0]).astype(np.float32) / 255) ** 2.2; q = glob.glob(t + "*_arm_*"); ao = cv2.imread(q[0])[..., 2].astype(np.float32) / 255 if q else np.ones(im.shape[:2], np.float32)
        if ao.shape != im.shape[:2]: ao = cv2.resize(ao, im.shape[1::-1])
        im = im * (ao ** .7)[..., None]; al = np.ones(im.shape[:2], np.float32)
        if cut: al = cv2.resize(cv2.imread(glob.glob(t + "*_alpha_*")[0], 0), im.shape[1::-1]).astype(np.float32) / 255; k = cv2.erode(al, np.ones((3, 3), np.uint8)); im = dilate(im * k[..., None], k)
        b, al = rs(im), rs(al); mean[a] = [float(v) for v in ((b * al[..., None]).sum((0, 1)) / al.sum())[::-1]]; A[y:y + z, x:x + z, :3] = np.clip(b, 0, 1) ** (1 / 2.2) * 255 + .5; A[y:y + z, x:x + z, 3] = al * 255; n = rs(cv2.imread(glob.glob(t + "*_nor_gl_*")[0])[..., :3]); N[y:y + z, x:x + z] = n
        if cut: A[y:y + 2, x:x + z, 3] = 0; A[y + z - 2:y + z, x:x + z, 3] = 0; A[y:y + z, x:x + 2, 3] = 0; A[y:y + z, x + z - 2:x + z, 3] = 0
    cv2.imwrite(f"{O}/{name}_a.png", A if cut else A[..., :3]); cv2.imwrite(f"{O}/{name}_n.png", cv2.resize(N, (W_ // 2, H_ // 2), interpolation=cv2.INTER_AREA)); return mean

def meshes():
    size, mean, jobs = {}, {}, []; scans = {}
    for sh, L in (("plants", PLANTS), ("wood", WOOD), ("rock", ROCK)):
        ms = sheet(sh); W_, H_, box = SHEET[sh]
        for nm, (a, ob, n0, n1) in L.items():
            sc = scans.setdefault(a, Scan(f"{PH}/{a}/{a}.gltf")); X = [p for p in sc.parts() if not ob or p[0].replace("_LOD0", "").endswith(ob)]; assert X, (nm, [p[0] for p in sc.parts()]); o = np.cumsum([0] + [len(x[2]) for x in X]); P, N, U = (np.concatenate([x[i] for x in X]) for i in (2, 3, 4)); T = single(P, np.concatenate([x[5] + k for x, k in zip(X, o)]))
            if sh == "wood" and nm[:5] in ("trunk", "branc", "debri"):      # lies along x
                q = P - P.mean(0); w, e = np.linalg.eigh(q[:, [0, 2]].T @ q[:, [0, 2]]); d = e[:, 1]; M = np.array([[d[0], 0, d[1]], [0, 1, 0], [-d[1], 0, d[0]]], np.float32); P, N = P @ M.T, N @ M.T
            if nm[:3] == "deb": g = place(P, 140); f = np.unique(g, return_index=True)[1]; P, U = P[f][g], U[f][g]      # splinters: corners closer than 7 mm become one
            u = np.unique(T); lo, hi = P[u].min(0), P[u].max(0); h = hi[1] - lo[1]; sink = dict(plants=.01, wood=.12 if nm[:5] in ("stump", "root_") else .10, rock=.16)[sh] * h; base = P[u][P[u][:, 1] < lo[1] + .2 * h]; c = np.array([(lo[0] + hi[0]) / 2, lo[1] + sink, (lo[2] + hi[2]) / 2]) if sh != "plants" else np.array([base[:, 0].mean(), lo[1] + sink, base[:, 2].mean()]); P = (P - c).astype(np.float32); x, y, z = box[a]
            for l, n in ((0, n0), (1, n1)):
                p, nn, t, tr = simplify(P, N, U, T, n) if len(T) > n * 1.1 else (lambda f, q: (P[f], N[f], U[f], q.reshape(-1, 3)))(*np.unique(T, return_inverse=True)); uv = np.stack([(x + np.clip(t[:, 0], .002, .998) * z) / W_, (y + np.clip(t[:, 1], .002, .998) * z) / H_], 1); r = np.clip(p[:, 1] / max(p[:, 1].max(), 1e-3), 0, 1); nn = norm(nn); m = len(p)
                if sh == "plants": k = .45 + .55 * r ** .8; C = np.stack([k, np.full(m, .5), r * 0 + .3, np.full(m, .75)], 1); nn = norm(nn * np.sign(nn[:, 1:2] + 1e-6) + [0, .5, 0])
                else: k = np.clip(.62 + .38 * (nn[:, 1] * .6 + .7), .5, 1); C = np.stack([k, np.full(m, .5), np.zeros(m), np.full(m, .75)], 1)
                hm(f"{O}/{nm}_{l}.hm", [("cards" if sh == "plants" else "bark", p, nn.astype(np.float32), uv.astype(np.float32), tr.ravel(), C.astype(np.float32), np.full((m, 2), .5, np.float32))], dict(lods=False, tangents=True, **({} if sh == "plants" else dict(wood=1)))); jobs.append(f"{O}/{nm}_{l}.hm=res://data/flora/{nm}_{l}.res"); size.setdefault(nm, [round(float(v), 3) for v in hi - lo]); print(nm, l, len(tr), "size", size[nm], flush=True) if l == 0 else None
            mean[nm] = [round(v, 4) for v in ms[a]]
    D = os.path.abspath(f"{os.path.dirname(os.path.abspath(__file__))}/../../data/flora"); json.dump(dict(size=size, mean=mean, ground=[r[:3] for r in json.load(open(f"{O}/ground.json"))]), open(f"{D}/plants.json", "w"), separators=(",", ":")); open(f"{O}/jobs.txt", "w").write(" ".join(jobs))

if __name__ == "__main__":
    if "plants" in sys.argv: meshes()
    if "cards" in sys.argv: cards()
