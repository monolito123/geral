"""jet.py experimental-fighter.glb out/ : the PlayCanvas example fighter (MIT) split into airframe and hinged surfaces, with an undercarriage added. y = 0 is the ground."""
import json; from kit import *
g = G(sys.argv[1]); OUT = sys.argv[2]; os.makedirs(OUT, exist_ok=True); UP = np.array([0, 2.06, 0]); N_ = g.g["nodes"]; par = {c: i for i, x in enumerate(N_) for c in x.get("children", [])}
MOVE = ("canard_L", "canard_R", "elevon_inner_L", "elevon_inner_R", "elevon_outer_L", "elevon_outer_R", "ruddervator_L", "ruddervator_R", "airbrake", "leflap_L", "leflap_R")
MT = {"Canopy": (11, (.10, .072, .032), .03), "Dark": (0, (.02,) * 3, .5), "Metal": (3, (.27, .26, .25), .44), "HotMetal": (3, (.30, .17, .09), .46), "Intake": (0, (.005,) * 3, .9), "Liner": (3, (.07, .055, .045), .55)}
air = {}; rest = {}; pivots = {}
for ni, mi, W in g.world():
    nm = N_[ni].get("name", ""); key = nm if nm in MOVE else "body"
    for m, P, N, U, I in g.prim(mi):
        P, N = xf(W, P, N); P = P + UP; T = I.reshape(-1, 3); T = T if np.linalg.det(W[:3, :3]) > 0 else T[:, ::-1]
        if key != "body" and key not in pivots: H = W; pivots[key] = dict(at=(H[:3, 3] + UP).tolist(), axis=(H[:3, 0] / np.linalg.norm(H[:3, 0])).tolist())
        (air if m == "Airframe" else rest).setdefault(key, []).append((P, N, T, U, m))
def cat(L): o = np.cumsum([0] + [len(l[0]) for l in L]); return np.concatenate([l[0] for l in L]), np.concatenate([l[1] for l in L]), np.concatenate([l[2] + o[i] for i, l in enumerate(L)]), np.concatenate([l[3] for l in L])
allP, _, allT, _ = cat([l for d in (air, rest) for L in d.values() for l in L]); V = Vis(allP.astype(float), allT, res=900)
# undercarriage
K = Kit()
def wheel(at, r, w, tag):
    hw = w / 2; K.look((.02,) * 3, .9, 8); K.lathe(at, (1, 0, 0), [(-hw * .7, r * .52), (-hw, r * .66), (-hw * .96, r * .88), (-hw * .6, r * .985), (0, r), (hw * .6, r * .985), (hw * .96, r * .88), (hw, r * .66), (hw * .7, r * .52)], 26, 60., tag=tag); K.look((.60,) * 3, .35, 3)
    for s in (1, -1): K.lathe(at, (s, 0, 0), [(hw * .68, r * .54), (hw * .74, r * .48), (hw * .4, r * .40), (hw * .45, r * .18), (hw * .8, r * .15), (hw * .82, 0)], 20, tag=tag)
STEEL = ((.72, .73, .74), .22, 3); GREY = ((.42, .43, .44), .5, 0)
K.look(*GREY); K.tube([(0, 1.62, -5.0), (0, .92, -5.12)], .075, 12, tag="gear_n"); K.look(*STEEL); K.tube([(0, .95, -5.115), (0, .50, -5.19)], .048, 12, tag="gear_n"); K.look(*GREY); K.box((0, .50, -5.19), (.14, .05, .05), bev=.02, tag="gear_n"); K.tube([(0, 1.05, -5.09), (0, 1.55, -4.35)], .035, 8, tag="gear_n"); K.look((.80,) * 3, .3, 0); K.box((.0, 1.06, -5.19), (.09, .06, .03), bev=.02, tag="gear_n"); K.look((.9, .92, .95), .1, 4); K.lathe((0, 1.06, -5.215), (0, 0, -1), [(0, .055), (.012, .05), (.02, 0)], 14, tag="gear_n")
for s in (.115, -.115): wheel((s, .30, -5.21), .30, .15, "gear_n")
for s, t in ((1, "gear_r"), (-1, "gear_l")):
    K.look(*GREY); K.tube([(s * .98, 1.55, 2.35), (s * 1.34, .98, 2.30)], .085, 12, tag=t); K.look(*STEEL); K.tube([(s * 1.32, 1.0, 2.30), (s * 1.42, .44, 2.30)], .058, 12, tag=t); K.look(*GREY); K.tube([(s * 1.30, 1.02, 2.30), (s * .75, 1.42, 1.85)], .040, 8, tag=t); K.box((s * 1.43, .42, 2.30), (.07, .06, .07), bev=.02, tag=t); wheel((s * 1.62, .42, 2.30), .42, .26, t); K.look((.03,) * 3, .6); K.tube([(s * 1.24, 1.2, 2.42), (s * 1.42, .8, 2.42), (s * 1.44, .45, 2.36)], .012, 5, tag=t)
def fmt(L, o=np.zeros(3)):
    r = []
    for P, N, T, U, m in L:
        k, c, ro = MT[m]; P, N, T = cut(P, N, T, .004, 0, .5) if m != 'Canopy' else (P, N, T); r.append((P - o, N, T, c, ro, k, V.ao(P, N, two=(m in ("Dark", "HotMetal", "Metal", "Liner")))))
    return r
def out(n, L, meta=None): hm(f"{OUT}/{n}.hm", L, dict(tangents=True, **(meta or {}))); print(n, [len(q[4]) // (3 if np.ndim(q[4]) == 1 else 1) for q in L])
def airs(L, o=np.zeros(3)): P, N, T, U = cat(L); return ("air", P - o, N, U, T, np.c_[np.ones((len(P), 3)), V.ao(P, N, two=True)])
b = join(fmt(rest["body"])); out("body_0", [airs(air["body"]), ("body", *b[:4], b[4])])
P, N, T, U = cat([l for L in air.values() for l in L]); r2 = join(fmt([l for L in rest.values() for l in L])); out("body_1", [("air", P, N, U, T, np.c_[np.ones((len(P), 3)), V.ao(P, N, two=True)]), ("body", *r2[:4], r2[4])], dict(lods=True, lod_angle=60.))
for k in MOVE: out(k, [airs(air[k], np.array(pivots[k]["at"]))])
for t in ("gear_n", "gear_l", "gear_r"):
    L = [p for p in K.parts if p["tag"] == t]; at = np.array({"gear_n": (0, 1.62, -5.0), "gear_l": (-.98, 1.55, 2.35), "gear_r": (.98, 1.55, 2.35)}[t]); X = Vis(*solid(L), res=300); q = join([(p["P"] - at, p["N"], p["T"], p["k"][0], p["k"][1], p["k"][2], np.clip(X.ao(p["P"], p["N"], 1.) * .85, 0, 1)) for p in L]); out(t, [("body", *q[:4], q[4])]); pivots[t] = dict(at=at.tolist(), axis=[1., 0, 0] if t == "gear_n" else [0, 0, 1.])
json.dump(dict(parts=pivots, nozzle=[[-.6, 2.10, 9.29], [.6, 2.10, 9.29]], tips=[[-4.32, 2.08, 5.35], [4.32, 2.08, 5.35]]), open(f"{OUT}/jet.json", "w")); print("bounds", allP.min(0).round(2), allP.max(0).round(2)); print({k: (np.round(v["at"], 2).tolist(), np.round(v["axis"], 2).tolist()) for k, v in pivots.items()})
