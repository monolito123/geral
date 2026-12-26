"""People: python3 tools/people/build.py <raw dump> <Rocketbox>/Assets/Avatars <outdir> [name …]
Bones of the face and fingers are folded into head and hand (fingers in a relaxed pose), which leaves 23 bones shared by everybody of one sex.
Per person: <n>_0..2.hm (levels of detail), <n>_c.png (colour atlas: body | head / hair with alpha), <n>_n.png (normals). anim_<sex>.bin/json: movement."""
import sys, os, json, glob, struct, numpy as np, cv2, ctypes as ct; from PIL import Image
from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components
H = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [H, H + "/../veh"]; from rig import *; from common import Vis, _f
RAW, AV, OUT = sys.argv[1:4]; os.makedirs(OUT, exist_ok=True)
SIDE = ["Clavicle", "UpperArm", "Forearm", "Hand", "Thigh", "Calf", "Foot", "Toe0"]; CORE = ["Bip01", "Bip01 Pelvis", "Bip01 Spine", "Bip01 Spine1", "Bip01 Spine2", "Bip01 Neck", "Bip01 Head"] + ["Bip01 %s %s" % (s, b) for s in "LR" for b in SIDE]
WHO = json.load(open(H + "/who.json"))
def clip(n): return Clip("%s/%s" % (RAW, n))
def fill(im, w):
    """push-pull: spreads the known pixels over the empty ones"""
    im = im.astype(np.float32); w = w.astype(np.float32)[..., None]; P = [(im * w, w)]
    while min(P[-1][0].shape[:2]) > 4: a, b = P[-1]; h, k = (a.shape[0] + 1) // 2, (a.shape[1] + 1) // 2; P.append((cv2.resize(a, (k, h), interpolation=cv2.INTER_AREA), cv2.resize(b, (k, h), interpolation=cv2.INTER_AREA)[..., None]))
    r = P[-1][0] / np.maximum(P[-1][1], 1e-6)
    for a, b in reversed(P[:-1]): u = cv2.resize(r, (a.shape[1], a.shape[0]), interpolation=cv2.INTER_LINEAR); k = np.clip(b, 0, 1); r = np.where(b > 1e-3, a / np.maximum(b, 1e-6), 0) * k + u * (1 - k)
    return r
def tga(d, k):
    f = glob.glob(d + "/Textures/*_%s.tga" % k); return np.asarray(Image.open(f[0]))[..., [2, 1, 0, 3][:len(Image.open(f[0]).getbands())]].copy() if f else None
def cover(U, I, n=1024):
    m = np.zeros((n, n), np.uint8)
    for t in I: cv2.fillConvexPoly(m, np.round(U[t] * n * 16).astype(np.int32), 255, shift=4)
    return cv2.dilate(m, np.ones((3, 3)))
def simplify(P, N, U, I, target, err, perm=False, lock=None):
    A = np.c_[N, U * 3].astype(np.float32).copy(order="C"); V = P.astype(np.float32).copy(order="C"); I = I.reshape(-1).astype(np.uint32).copy(); d = np.zeros_like(I); e = ct.c_float(0); w = np.array([.02] * 3 + [.12] * 2, np.float32)
    k = _f(d.ctypes.data, I.ctypes.data, len(I), V.ctypes.data, len(V), 12, A.ctypes.data, 20, w.ctypes.data, 5, None if lock is None else lock.astype(np.uint8).copy().ctypes.data, int(target) * 3, err, 4 | (32 if perm else 0), ct.byref(e)); return d[:k].reshape(-1, 3).astype(np.int64), e.value
def write(path, surfaces):
    Hd = []; B = []
    for n, P, N, U, C, W, J, I in surfaces:
        u, i = np.unique(I, return_inverse=True); I = i.reshape(-1, 3); Hd.append(dict(name=n, nv=len(u), ni=I.size, c=True, u2=False, bw=True, notan=True)); w = np.round(W[u] * 255).astype(int); w[:, 0] += 255 - w.sum(1)
        B += [P[u].astype(np.float32).tobytes(), N[u].astype(np.float32).tobytes(), U[u].astype(np.float32).tobytes(), C[u].astype(np.float32).tobytes(), J[u].astype(np.uint8).tobytes(), w.astype(np.uint8).tobytes(), I.astype(np.int32).tobytes()]
    j = json.dumps(dict(surfaces=Hd, cw=True)).encode(); j += b" " * (-len(j) % 4); open(path, "wb").write(struct.pack("<I", len(j)) + j + b"".join(B)); return [h["ni"] // 3 for h in Hd]
def bare(P, I, dom, s, female):
    """skin or cloth is decided per piece of the pattern (UV island), not per vertex: a beige jumper has the colour of skin, too"""
    k, l = connected_components(coo_matrix((np.ones(I.size), (I.ravel(), np.roll(I, -1, 1).ravel())), (len(P), len(P))), False); A = np.linalg.norm(np.cross(P[I[:, 1]] - P[I[:, 0]], P[I[:, 2]] - P[I[:, 0]]), axis=1) / 2; out = np.zeros(len(P)); li = l[I[:, 0]]; is_ = lambda v, *w: np.isin(v, w).mean()
    B = np.array([x.split()[-1] for x in dom])
    for c in range(k):
        t = li == c
        if not t.any(): continue
        a = A[t].sum() * 1e4; m = (A[t] * s[I[t]].mean(1)).sum() / max(A[t].sum(), 1e-12); v = l == c; b = B[v]
        if is_(b, "Hand") > .5 and m > .5: out[v] = np.where(s[v] > .12, 1, 0)
        elif is_(b, "Forearm", "UpperArm") > .5 and m > .86: out[v] = s[v]
        elif female and is_(b, "Spine1", "Spine2", "Neck") > .5 and m > .4 and a < 110: out[v] = np.maximum(s[v], .9)
        elif female and is_(b, "Foot", "Calf", "Toe0", "Thigh") > .5 and m > .42 and (is_(b, "Calf", "Thigh") > .8 or a < 300): out[v] = s[v]
    return out
def person(name, d):
    a = Avatar(RAW + "/" + name); hero = d.get("hero", False); L = a.rest.copy(); idle = clip(("m" if d["sex"] == "m" else "f") + "_idle_breathe_01"); ql = qmat(idle.q[0])
    for i, n in enumerate(a.names):
        if "Finger" in n: L[i, :3, :3] = ql[idle.ix[n]]
    X = a.fk(L) @ a.inv; bone = np.zeros(len(a.names), int)
    for i, n in enumerate(a.names):
        k = i
        while a.names[k] not in CORE: k = a.parent[k]
        bone[i] = CORE.index(a.names[k])
    S = {}; tex = {k: tga("%s/%s" % (AV, d["dir"]), k) for k in ("body_color", "body_normal", "head_color", "head_normal", "opacity_color", "opacity_normal", "body_specular", "head_specular")}
    box = dict(body=(0, 0, 2 / 3, 1), head=(2 / 3, 0, 1 / 3, .5), opacity=(2 / 3, .5, 1 / 3, .5)); eye = [i for i, n in enumerate(a.names) if n in ("Bip01 REye", "Bip01 LEye")]
    face = tex["head_color"][int(.42 * 2048):int(.47 * 2048), int(.44 * 2048):int(.56 * 2048), :3].reshape(-1, 3).astype(float) / 255; face = np.median(face, 0)
    for n, q in a.surf.items():
        P4 = np.c_[q["P"], np.ones(len(q["P"]))]; M = (X[q["B"]] * q["W"][..., None, None]).sum(1); P = np.einsum("vij,vj->vi", M, P4)[:, :3]; N = np.einsum("vij,vj->vi", M[:, :3, :3], q["N"]); N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-9); U = np.clip(q["U"], .001, .999)
        W = np.zeros((len(P), 23)); np.add.at(W, (np.arange(len(P))[:, None], bone[q["B"]]), q["W"]); J = np.argsort(-W, 1)[:, :4]; w = np.take_along_axis(W, J, 1); w[w < .02] = 0; w /= w.sum(1, keepdims=True); J[w == 0] = 0
        t = tex[n + "_color"]; px = t[np.minimum((U[:, 1] * t.shape[0]).astype(int), t.shape[0] - 1), np.minimum((U[:, 0] * t.shape[1]).astype(int), t.shape[1] - 1), :3].astype(float) / 255 + .02; cr = np.log(px / px.mean(1, keepdims=True)) - np.log((face + .02) / (face + .02).mean()); lum = np.log(px.mean(1) / (face + .02).mean()); s = np.clip(1.6 - np.abs(cr).max(1) / .16, 0, 1) * np.clip(1.6 - np.abs(lum) / .55, 0, 1)
        dom = np.array(CORE)[J[:, 0]]; ok = np.array([any(k in x for k in ("Hand", "Forearm", "UpperArm", "Neck", "Head", "Calf", "Foot", "Spine2", "Clavicle")) for x in dom]); hand = np.array(["Hand" in x for x in dom]); s = s * ok; s = bare(P, q["I"], dom, s, d["sex"] == "f") if n == "body" else s * 0 if n == "opacity" else s
        if n == "head":                               # hair painted on the scalp is no skin: strands are busy, skin is smooth
            g = cv2.cvtColor(t[..., :3], cv2.COLOR_BGR2GRAY).astype(np.float32) / 255 + .02; r = t.shape[0] // 64 | 1; mu = cv2.blur(g, (r, r)); sd = np.sqrt(np.maximum(cv2.blur(g * g, (r, r)) - mu * mu, 0)) / mu; sd = cv2.blur(sd, (r, r))[np.minimum((U[:, 1] * t.shape[0]).astype(int), t.shape[0] - 1), np.minimum((U[:, 0] * t.shape[1]).astype(int), t.shape[1] - 1)]
            e = P[(np.isin(q["B"], eye) * q["W"]).sum(1) > .5].mean(0); up = np.clip((P[:, 1] - e[1] - .035) / .02, 0, 1); back = np.clip((e[2] - .10 - P[:, 2]) / .02, 0, 1) * np.clip((P[:, 1] - e[1] + .10) / .02, 0, 1); s = s * (1 - np.maximum(up, back) * np.clip((sd - .05) / .05, 0, 1))
        ey = (np.isin(q["B"], eye) * q["W"]).sum(1) > .5; g = np.where(ey, 1., 0.)
        if n == "body":                               # leather: shoes (no trainers) and the two leather jackets
            x = np.array([v.split()[-1] for v in dom]); foot = np.isin(x, ("Foot", "Toe0")); g = np.where((s < .3) & ((foot & (d["id"] not in ("m2", "m3", "m6", "f6"))) | (np.isin(x, ("Clavicle", "UpperArm", "Forearm", "Spine", "Spine1", "Spine2", "Hand", "Pelvis")) & (d["id"] in ("hero_f", "f1")) & (px.mean(1) > .13))), .3, 0.)
        b = box[n]; S[n] = [P, N, U, s, g, w, J, q["I"], U * [b[2], b[3]] + [b[0], b[1]]]
    P0 = np.concatenate([S[n][0] for n in ("body", "head")]); T0 = np.concatenate([S["body"][7], S["head"][7] + len(S["body"][0])]); V = Vis(P0, T0, 360, 0., 96)
    if "opacity" in S:                                # hair is lit like a rounded body, not card by card
        h = S["opacity"]; c = S["head"][0][S["head"][4] > .9].mean(0) + [0, .025, -.085]; d_ = h[0] - c; d_[:, 1] = np.where(d_[:, 1] < 0, d_[:, 1] * .15, d_[:, 1]); d_ /= np.maximum(np.linalg.norm(d_, axis=1, keepdims=True), 1e-6); m = h[1] * np.where((h[1] * d_).sum(1) < 0, -1, 1)[:, None]; m = m * .3 + d_; h[1] = m / np.linalg.norm(m, axis=1, keepdims=True)
    for n in S: S[n].append(np.clip(V.ao(S[n][0] + S[n][1] * (.004 if n == "opacity" else 0), S[n][1], .35), .55 if n == "opacity" else .12, 1) ** .85)
    # opaque skin and clothes as one mesh, hair and lashes as a second one
    o = len(S["body"][0]); cat = lambda k: np.concatenate([S["body"][k], S["head"][k]]); P, N, W, J, U, ao = cat(0), cat(1), cat(5), cat(6), cat(8), cat(9); C = np.c_[cat(3), cat(4), np.r_[np.zeros(o), np.ones(len(P) - o)], ao]; I = T0
    lv = [(None, 0)] if hero else [(4200, .004)]; lv += [(2600, .01), (900, .03)] if hero else [(1500, .012), (420, .04)]; out = []
    e = S["head"][0][S["head"][4] > .9].mean(0); q = P - e; face = (np.abs(q[:, 0]) < .058) & (q[:, 2] > -.045) & (((np.abs(q[:, 1]) < .022)) | ((np.abs(q[:, 1] + .068) < .024) & (np.abs(q[:, 0]) < .036))) & (np.arange(len(P)) >= o)      # eyes and mouth keep every point nearby
    for l, (t, e) in enumerate(lv):
        i = I if t is None else simplify(P, N, U, I, t, e, l == 2, face if l == 0 else None)[0]; sf = [("body", P, N, U, C, W, J, i)]
        if "opacity" in S and l < 2: h = S["opacity"]; hc = np.c_[h[3], h[4], np.ones(len(h[0])) * .5, h[9]]; hi = h[7] if l == 0 else simplify(h[0], h[1], h[8], h[7], len(h[7]) * .5, .02)[0]; sf.append(("hair", h[0], h[1], h[8], hc, h[5], h[6], hi))
        out.append(write("%s/%s_%d.hm" % (OUT, d["id"], l), sf))
    # atlases
    k = 2 if hero else 1; ah, aw = 1024 * k, 1536 * k; col = np.zeros((ah, aw, 4), np.float32); nor = np.zeros((ah // 2, aw // 2, 3), np.float32); nor[:] = (0, 128, 128)          # blue: gloss of metal parts (the heroes only)
    def put(im, x, y, w, h, al=None): col[y:y + h, x:x + w, :3] = cv2.resize(im, (w, h), interpolation=cv2.INTER_AREA); col[y:y + h, x:x + w, 3] = 255 if al is None else cv2.resize(al, (w, h), interpolation=cv2.INTER_AREA)
    for n, r in (("body", (0, 0, 1024 * k, 1024 * k)), ("head", (1024 * k, 0, 512 * k, 512 * k))):
        cv = cover(S[n][2], S[n][7]); im = fill(cv2.resize(tex[n + "_color"][..., :3], (1024, 1024), interpolation=cv2.INTER_AREA) if not hero else tex[n + "_color"][..., :3], cv2.resize(cv, (1024, 1024) if not hero else (2048, 2048)) > 127); put(im, *r)
        nm = tex[n + "_normal"]; nm = nm[..., :3].copy(); sp = tex.get(n + "_specular"); nm[..., 0] = 0 if sp is None else sp[..., 1]; nor[r[1] // 2:(r[1] + r[3]) // 2, r[0] // 2:(r[0] + r[2]) // 2] = cv2.resize(nm, (r[2] // 2, r[3] // 2), interpolation=cv2.INTER_AREA)
    if "opacity" in S: t = tex["opacity_color"]; im = fill(cv2.resize(t[..., :3], (1024, 1024), interpolation=cv2.INTER_AREA), cv2.resize(t[..., 3], (1024, 1024), interpolation=cv2.INTER_AREA) > 128); put(im, 1024 * k, 512 * k, 512 * k, 512 * k, t[..., 3])
    else: col[512 * k:, 1024 * k:] = (30, 30, 30, 255)
    cv2.imwrite("%s/%s_c.png" % (OUT, d["id"]), np.clip(col + .5, 0, 255).astype(np.uint8)); cv2.imwrite("%s/%s_n.png" % (OUT, d["id"]), np.clip(nor + .5, 0, 255).astype(np.uint8)); print(name, d["id"], "tris", out, "skin %.2f" % C[:, 0].mean(), "height %.2f" % P[:, 1].max(), flush=True)
def moves(sex):
    """clips resampled, made to loop, forward motion taken out, steps aligned so that phase 0 is the left foot in front"""
    ref = Avatar(RAW + "/" + ("Male_Adult_05" if sex == "m" else "Female_Adult_04")); idx = [ref.ix[n] for n in CORE]; par = [-1 if ref.parent[i] < 0 else CORE.index(ref.names[ref.parent[i]]) for i in idx]; R = ref.rest[idx]; Q = []; X = {}; at = 0
    J = dict(walk=("walk_neutral", 1), walk2=("walk_neutral_01", 1), stroll=("walk_stroll_01" if sex == "m" else "walk_fast_01", 1), jog=("run_neutral", 1), run=("run_fast_01", 1), idle=("idle_breathe_01", 2), look=("idle_look_around_01", 2), stand=("idle_neutral_01", 2), text=("cell_phone_textmessage", 2, 130, 330), talk=("gestic_talk_neutral_01", 2, 60, 420), sit=("sit_chair_breathe_01", 2, 0, 300))
    for k, v in J.items():
        c = clip(sex + "_" + v[0]); ci = [c.ix[n] for n in CORE]; q = c.q[:, ci].copy(); p = c.p[:, ci[0]].copy(); n = c.n - 1; sp = 0.; G = c.fk(c.local()); st = v[1]
        if len(v) > 2:                                # a piece of a long take: its end flows back into its start
            i0, i1 = v[2:]; m = 24; q2 = q[i0:i1].copy(); p2 = p[i0:i1].copy(); t = (np.arange(m) + 1) / (m + 1); t = t * t * (3 - 2 * t); q2[-m:] = slerp(q2[-m:], q[i0 - m:i0] if i0 >= m else np.tile(q[i0], (m, 1, 1)), t[:, None, None]); p2[-m:] = p2[-m:] * (1 - t[:, None]) + (p[i0 - m:i0] if i0 >= m else p[i0]) * t[:, None]; q, p, n = q2, p2, i1 - i0
        else:
            q, p = q[:n], p[:n]; dz = c.p[-1, ci[0]][2] - c.p[0, ci[0]][2]; sp = dz / n * 30
            if abs(sp) > .2:
                p[:, 2] -= np.arange(n) * dz / n; p[:, 2] -= p[:, 2].mean(); lf = G[:n, c.ix["Bip01 L Foot"], 2, 3] - G[:n, c.ix["Bip01 Pelvis"], 2, 3]; r = int(lf.argmax()); q = np.roll(q, -r, 0); p = np.roll(p, -r, 0)
            else: sp = 0.
        q = q[::st]; p = p[::st]
        for i in range(1, len(q)): q[i] = np.where((q[i] * q[i - 1]).sum(-1, keepdims=True) < 0, -q[i], q[i])
        Q.append(np.c_[np.round(q.reshape(len(q), -1) * 32767), np.round(p * 8192)].astype(np.int16)); X[k] = dict(at=at, n=len(q), fps=30 / st, speed=round(float(sp), 3)); at += len(q)
    np.concatenate(Q).tofile("%s/anim_%s.bin" % (OUT, sex)); json.dump(dict(bones=CORE, parent=par, rest=[list(np.round(M[:3].ravel(), 6)) for M in R], clips=X, frames=at), open("%s/anim_%s.json" % (OUT, sex), "w")); print(sex, at, X)
sel = sys.argv[4:]
if not sel or "anim" in sel: moves("m"); moves("f")
for n, d in WHO.items():
    if not sel or d["id"] in sel: person(n, d)
