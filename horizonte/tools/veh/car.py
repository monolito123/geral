"""car.py CarConcept.glb out/ : the Khronos concept car (CC BY 4.0, Eric Chadwick / Darmstadt Graphics Group) reduced to three levels of detail.
The nose is turned to -z. Writes car_0 (body, glass), car_1, car_2, wheel_0, wheel_1, steer and car.json."""
import json; from common import *
g = G(sys.argv[1]); OUT = sys.argv[2]; os.makedirs(OUT, exist_ok=True)
M = {"Mechanical": (0, (.045,) * 3, .55), None: (0, (.012,) * 3, .7), "Interior 1": (10, (.014, .013, .013), .55), "Floormat": (0, (.012,) * 3, .9), "Hardware": (3, (.52,) * 3, .35), "Interior 3 Carmine": (10, (.20, .012, .008), .5), "Interior 2": (10, (.022, .021, .02), .6), "Dashboard": (7, (.9, .30, .02), .5), "License": (0, (.62, .62, .58), .5), "Paint 2 Carmine": (2, (.02,) * 3, .3), "Paint 1 Carmine": (1, (1, 1, 1), .25),
     "Signallight": (6, (.55, .20, .01), .3), "Brakelight": (5, (.42, .008, .006), .25), "Headlight": (4, (.80, .84, .88), .15), "Mirror": (9, (.9,) * 3, .02), "Brake": (0, (.50, .015, .01), .3), "Disc": (3, (.45,) * 3, .4), "Tireside": (8, (.022,) * 3, .85), "Tiretread": (8, (.016,) * 3, .95), "Rim2": (3, (.70, .71, .73), .16), "Rim1": (0, (.012,) * 3, .35), "Panel Sides": (10, (.014, .013, .013), .55), "Glass": (20, (.02, .03, .03), .02)}
parts = []
for ni, mi, W in g.world():
    nd = g.g["nodes"][ni]; name = nd.get("name", "?")
    for p in g.g["meshes"][mi]["primitives"]:
        a = p["attributes"]; P = g.acc(a["POSITION"]).astype(np.float32); N = g.acc(a["NORMAL"]).astype(np.float32); T = g.acc(p["indices"]).ravel().astype(np.int64).reshape(-1, 3); m = g.g["materials"][p["material"]].get("name") if "material" in p else None; P, N = xf(W, P, N)
        if np.linalg.det(W[:3, :3]) < 0: T = T[:, ::-1]
        parts.append(dict(name=name, mat=m, P=P * [-1, 1, -1], N=N * [-1, 1, -1], T=T, k=M[m]))
wheels = [p for p in parts if p["name"].startswith("Wheel") or (p["mat"] or "").startswith("Tire")]; body = [p for p in parts if not any(p is w for w in wheels) and p["name"] != "Axles"]; tyre = [p for p in wheels if p["mat"] == "Tiretread"]
cen = sorted([((p["P"].min(0) + p["P"].max(0)) / 2).tolist() for p in tyre], key=lambda c: (c[2], c[0])); print("wheel centres", np.round(cen, 3).tolist())
allP = np.concatenate([p["P"] for p in body]); lo, hi = allP.min(0), allP.max(0); print("body", lo.round(3), hi.round(3))
def scene(L): o = np.cumsum([0] + [len(p["P"]) for p in L]); return np.concatenate([p["P"] for p in L]).astype(np.float64), np.concatenate([p["T"] + o[i] for i, p in enumerate(L)])
solid = [p for p in parts if p["k"][0] != 20]; V = Vis(*scene(solid), res=700); VO = Vis(*scene(parts), res=700)              # with and without glass
isglass = lambda p: p["k"][0] == 20
inner = lambda p: p["name"].startswith("Interior") or p["name"] in ("Engine",)
def level(err, err_in, see_through, drop=0):
    o = []; gl = []
    for p in body:
        if p["name"].startswith("InteriorSteeringWheel") or p["name"].startswith("InteriorSteeringHandle") or p["name"] == "InteriorSteeringEmblem":
            if see_through: continue
        T = p["T"]; e = err_in if inner(p) else err
        if "Wipers" in p["name"]: e = max(err * 2.5, .003)
        P, N, T = weld(p["P"], p["N"], T); s = vis_tris(V if see_through else VO, P, T); T = T[s > drop] if not isglass(p) else T
        if not len(T): continue
        P, N, T = compact(P, N, T); P, N, T = cut(P, N, T, e)
        if not len(T): continue
        k, c, r = p["k"]; ao = V.ao(P, N) if not isglass(p) else np.ones(len(P))
        if see_through and inner(p): ao = ao * .75
        if isglass(p) and see_through: gl.append((P, N, T, c, r, 0, ao))
        else: o.append((P, N, T, c if k != 20 else (.012, .016, .017), r, k if k != 20 else 11, ao))
    return o, gl
def out(n, *surf): hm(f"{OUT}/{n}.hm", [(nm, *join(s)[:4], join(s)[4]) for nm, s in surf if s]); print(n, [sum(len(p[2]) for p in s) for _, s in surf])
a, b = level(.0007, .0030, True); out("car_0", ("body", a), ("glass", b)); a, _ = level(.009, .02, False, 1); out("car_1", ("body", a)); a, _ = level(.035, .05, False, 4)
# the far car carries its own wheels
wl = [p for p in wheels if abs((p["P"].min(0) + p["P"].max(0))[0] / 2 - cen[2][0]) < .25 and abs((p["P"].min(0) + p["P"].max(0))[2] / 2 - cen[2][2]) < .3]; c0 = np.array(cen[2]); print("wheel parts", [(p["name"], p["mat"], len(p["T"])) for p in wl])
def wheel(err, drop):
    Q = [dict(p, P=p["P"] - c0) for p in wl]; X = Vis(*scene(Q), res=420, ground=-9); o = []
    for p in Q:
        P, N, T = weld(p["P"], p["N"], p["T"]); T = T[vis_tris(X, P, T) > drop]; P, N, T = compact(P, N, T); P, N, T = cut(P, N, T, err); k, c, r = p["k"]; ao = np.clip(X.ao(P, N, low=1.), 0, 1) ** .8 if len(P) else np.zeros(0)
        if len(T): o.append((P, N, T, c, r, k, ao))
    return o
w0 = wheel(.0016, 2); out("wheel_0", ("body", w0)); w1 = wheel(.012, 4); out("wheel_1", ("body", w1)); w2 = wheel(.045, 8)
f = a[:]
for c in cen:
    s = 1 if c[0] * c0[0] > 0 else -1
    for P, N, T, *r in w2: f.append((P * [s, 1, 1] + c, N * [s, 1, 1], T if s > 0 else T[:, ::-1], *r))
out("car_2", ("body", f))
st = [p for p in body if p["name"].startswith("InteriorSteeringWheel") or p["name"].startswith("InteriorSteeringHandle") or p["name"] == "InteriorSteeringEmblem"]; rim = np.concatenate([p["P"] for p in st if "Wheel" in p["name"]]); sc = rim.mean(0); u, s_, vt = np.linalg.svd(rim - sc, full_matrices=False); ax = vt[2] * np.sign(vt[2][2]); o = []
for p in st: P, N, T = cut(p["P"], p["N"], p["T"], .0015); o.append((P - sc, N, T, p["k"][1], p["k"][2], p["k"][0], V.ao(P, N) * .8))
out("steer", ("body", o)); r = tyre[0]["P"]; rad = max((r.max(0) - r.min(0))[1:]) / 2; rad = float(np.linalg.norm((wl[[p["mat"] for p in wl].index("Tiretread")]["P"] - c0)[:, 1:], axis=1).max())
json.dump(dict(wheels=cen, radius=rad, steer=sc.tolist(), steer_axis=ax.tolist(), lo=lo.tolist(), hi=hi.tolist()), open(f"{OUT}/car.json", "w")); print("radius", rad, "steer", sc, ax)
