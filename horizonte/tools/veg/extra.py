"""Species that do not come from the forest scan: Joshua tree and saguaro (built here), palm (Elin, CC BY 4.0)."""
import numpy as np, cv2, io, os
from PIL import Image
def tube(pts, rad, nseg, v0=0., tile=1.2, cap=True):
    pts = np.array(pts, float); rad = np.array(rad, float); P, N, U, I = [], [], [], []; t = np.gradient(pts, axis=0); t /= np.linalg.norm(t, axis=1, keepdims=True); a = np.cross(t[0], [.3, .1, 1.]); a /= np.linalg.norm(a); L = np.r_[0, np.cumsum(np.linalg.norm(np.diff(pts, axis=0), axis=1))]
    for k in range(len(pts)):
        a = a - t[k] * (a @ t[k]); a /= np.linalg.norm(a); b = np.cross(t[k], a)
        for s in range(nseg + 1): c = 2 * np.pi * s / nseg; d = a * np.cos(c) + b * np.sin(c); P.append(pts[k] + d * rad[k]); N.append(d); U.append((s / nseg, v0 + L[k] / tile))
    n = nseg + 1
    for k in range(len(pts) - 1):
        for s in range(nseg): i = k * n + s; I += [[i, i + n, i + 1], [i + 1, i + n, i + n + 1]]
    return np.array(P), np.array(N), np.array(U), np.array(I)
def cat(L):
    o = 0; R = [[], [], [], []]
    for p, n, u, i in L: R[0].append(p); R[1].append(n); R[2].append(u); R[3].append(np.asarray(i) + o); o += len(p)
    return [np.concatenate(r) for r in R]
def joshua(seed=7):
    g = np.random.default_rng(seed); wood, leaf = [], []
    def rosette(p, d, s):
        P, U, I = [], [], []; b = np.cross(d, [.2, .9, .4]); b /= np.linalg.norm(b); c = np.cross(d, b)
        for k in range(95):
            t = (k + .5) / 95; ang = k * 2.39996; el = np.radians(88 - 150 * t ** .9) ; v = d * np.sin(el) + (b * np.cos(ang) + c * np.sin(ang)) * np.cos(el); v /= np.linalg.norm(v); w = np.cross(v, d); w /= max(np.linalg.norm(w), 1e-4); l = s * g.uniform(.8, 1.1) * (.75 + .4 * np.sin(np.pi * min(t * 1.2, 1))); q = p - d * s * .75 * t; o = len(P); dead = t > .66; ww = .012 + .010 * s
            P += [q - w * ww, q + w * ww, q + v * l]; u = .75 if dead else .25; U += [(u - .2, .95), (u + .2, .95), (u, .05)]; I.append([o, o + 1, o + 2])
        P = np.array(P); N = P - (p - d * s * .4); N /= np.linalg.norm(N, axis=1, keepdims=True); leaf.append((P, N, np.array(U), np.array(I)))
    def limb(p, d, r, L, lev):
        pts, rr = [p], [r]; n = 5
        for k in range(n): d = d + g.normal(0, .10, 3) + np.array([0, .10, 0]); d /= np.linalg.norm(d); p = p + d * L / n; pts.append(p); rr.append(r * (1 - .28 * (k + 1) / n))
        wood.append(tube([pts[0] - (pts[1] - pts[0]) * .25] + pts, [rr[0] * .9] + rr, 9 if lev == 0 else 7))
        if lev >= 5 or (lev >= 3 and g.random() < .25): rosette(p, d, g.uniform(.27, .38)); return
        for k in range(2 if g.random() < .7 else 3):
            e = np.cross(d, g.normal(0, 1, 3)); e /= np.linalg.norm(e); q = d * .72 + e * g.uniform(.5, .85) + np.array([0, .18, 0]); limb(p, q / np.linalg.norm(q), rr[-1] * .86, L * g.uniform(.66, .90), lev + 1)
    limb(np.array([0, -.15, 0]), np.array([0, 1., 0]), .17, 1.35, 0); a, b = cat(wood), cat(leaf); return a, b
def saguaro(seed=2, ribs=17, seg=26):
    g = np.random.default_rng(seed); L = []
    def col(pts, rad, rib, v0=0):
        p, n, u, i = tube(pts, rad, rib * 2, tile=.5, v0=v0); m = rib * 2 + 1; k = np.arange(len(p)) % m; c = np.array(pts)[np.arange(len(p)) // m]; d = np.where(k % 2 == 0, 1.0, .80)[:, None]; r = np.array(rad)[np.arange(len(p)) // m][:, None]; p = c + n * r * d; nx = np.roll(n, 1, 0) * .5 + np.roll(n, -1, 0) * .5; u[:, 0] = k / 2.; return p, n, u, i
    H = 6.6; y = np.r_[np.linspace(-.2, H - .35, seg - 6), H - .35 + .35 * np.sin(np.linspace(.25, 1.5, 6))]; r = np.r_[np.interp(np.linspace(0, 1, seg - 6), [0, .12, .55, 1], [.21, .235, .27, .235]), .235 * np.cos(np.linspace(.25, 1.5, 6))]; L.append(col([(.05 * np.sin(q * .7), q, .04 * np.sin(q * .9)) for q in y], np.maximum(r, .015), ribs))
    for h, az, up, rr in ((2.6, .4, 2.3, .155), (3.1, 2.7, 1.7, .15), (3.7, 4.6, 1.2, .13)):
        d = np.array([np.cos(az), 0, np.sin(az)]); b = np.array([.02, h, 0]) + d * .15; pts = [b, b + d * .22 + [0, .02, 0], b + d * .42 + [0, .10, 0], b + d * .55 + [0, .28, 0], b + d * .58 + [0, .55, 0]] + [b + d * .58 + [0, .55 + up * t, 0] for t in (.3, .6, .85)]; e = pts[-1]; pts += [e + np.array([0, .16 * np.sin(q), 0]) for q in (.5, 1.0, 1.5)]; rd = [rr * .8, rr * .9, rr, rr * 1.03, rr * 1.05, rr * 1.05, rr * 1.03, rr, rr * .85, rr * .55, .012]; L.append(col(pts, rd, 11))
    return cat(L)
def saguaro_tex():
    s = 256; y, x = np.mgrid[0:s, 0:s] / s; g = np.random.default_rng(1); rib = np.cos(x * 2 * np.pi) * .5 + .5; n = cv2.GaussianBlur(g.random((s, s)).astype(np.float32), (0, 0), 3); n = (n - n.min()) / np.ptp(n); c = np.array([.115, .165, .070]) * (.55 + .75 * rib[..., None]) * (.8 + .4 * n[..., None])
    for k in range(9):
        cy = (k + .5) / 9 * s
        for _ in range(26): a = g.uniform(0, 6.28); l = g.uniform(5, 17); p = (int(g.normal(0, 1.5)) , int(cy + g.normal(0, 2))); q = (int(p[0] + np.cos(a) * l), int(p[1] + np.sin(a) * l * .8)); im = c.astype(np.float32); [cv2.line(im, (p[0] + o, p[1]), (q[0] + o, q[1]), (.46, .41, .30), 1, cv2.LINE_AA) for o in (0, s)]; c = im
    return (np.clip(c, 0, 1) ** (1 / 2.2) * 255).astype(np.uint8)
def leaf_tex():
    im = np.zeros((64, 64, 3), np.float32); g = np.random.default_rng(3); im[:, :32] = (.17, .215, .115); im[:, 32:] = (.30, .235, .150); im *= (.75 + .5 * g.random((64, 64, 1))) * np.linspace(1.15, .75, 64)[:, None, None]; return (np.clip(im, 0, 1) ** (1 / 2.2) * 255).astype(np.uint8)
def palm(S):
    from glbx import G; g = G(f"{S}/dec/island.glb"); W = g.world(); o = {}
    for n, m, M in W:
        nm = g.g['meshes'][m]['name']
        if nm in ("Object_17", "Object_18"):
            for mt, P, N, U, I in g.prim(m):
                Q = P @ M[:3, :3].T + M[:3, 3]; Nn = N @ np.linalg.inv(M[:3, :3]); Nn /= np.linalg.norm(Nn, axis=1, keepdims=True); o[mt] = (Q, Nn, U, I.reshape(-1, 3))
    im = {}
    for m in g.g['materials']:
        if m['name'] in ('Palme', 'Palme_Blaetter'):
            t = g.g['textures'][m['pbrMetallicRoughness']['baseColorTexture']['index']]; k = t.get('source', t.get('extensions', {}).get('EXT_texture_webp', {}).get('source')); v = g.g['bufferViews'][g.g['images'][k]['bufferView']]; s = g.o + v.get('byteOffset', 0); im[m['name']] = np.asarray(Image.open(io.BytesIO(g.b[s:s + v['byteLength']])).convert('RGBA'))
    return o, im
def one_palm(S):
    """the taller of the two trunks, without the sand at its foot"""
    from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components
    o, im = palm(S); a, b = o['Palme'], o['Palme_Blaetter']; c = a[0][a[3]].mean(1); left = c[:, 0] < .2; k = im['Palme_Blaetter']; tx = im['Palme']; sand = c[:, 1] < c[:, 1].min() + .62
    lc = b[0][b[3]].mean(1); top = c[(c[:, 1] > c[:, 1].max() - .5)].mean(0); big = np.hypot(c[:, 0] - top[0], c[:, 2] - top[2]) < 9; side = (c[:, 0] < .6) if top[0] < 0 else (c[:, 0] > -.6); lt = np.hypot(lc[:, 0] - top[0], lc[:, 2] - top[2]) < 2.75
    wood = (a[0], a[1], a[2], a[3][side & ~sand]); leaf = (b[0], b[1], b[2], b[3][lt]); f = c[side & ~sand & (c[:, 1] < c[side & ~sand][:, 1].min() + .5)].mean(0); sc = 1.55
    fix = lambda q: ((q[0] - [f[0], f[1] + .02, f[2]]) * sc, q[1], q[2], q[3]); return fix(wood), fix(leaf), im
if __name__ == "__main__":
    import sys; S = os.environ.get("SCRATCH", os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../build")); sys.path[:0] = [S]; from cards import *
    o, im = palm(S); a, b = o['Palme'], o['Palme_Blaetter']; print('trunk', a[0].min(0), a[0].max(0), 'leaf', b[0].min(0), b[0].max(0), {k: v.shape for k, v in im.items()})
    out = []
    def show(P, N, U, T, tid, tx, h, cy, cx=0):
        t = Tree(P, N, U, T, tid, None, tx.pack()); r = []
        for az in (0, 1.3): R = np.stack([[np.cos(az), 0, np.sin(az)], [0, 1., 0], [-np.sin(az), 0, np.cos(az)]]); k = 560 / h; c, cv, n, _ = view(t, np.arange(len(T)), R, k, (R[0] @ np.array([cx, 0, 0]) - h * .5, cy), 560, 560); r.append((np.clip(c * (.45 + .6 * np.clip(n @ R @ np.array([.4, .7, .6]), 0, 1)[..., None] if False else c) + (1 - cv[..., None]) * np.array([.35, .45, .6]), 0, 1) ** (1 / 2.2) * 255).astype(np.uint8))
        out.append(np.concatenate(r))
    tx = Textures(); tx.add('a', im['Palme']); tx.add('b', im['Palme_Blaetter']); P = np.concatenate([a[0], b[0]]); show(P - (P.min(0) + P.max(0)) / 2 * [1, 0, 1] - [0, P[:, 1].min(), 0], np.concatenate([a[1], b[1]]), np.concatenate([a[2], b[2]]), np.concatenate([a[3], b[3] + len(a[0])]), np.r_[np.zeros(len(a[3]), int), np.ones(len(b[3]), int)], tx, np.ptp(P[:, 1]) * 1.15, np.ptp(P[:, 1]) * 1.08)
    w, l = joshua(); tx = Textures(); z = np.full((64, 64, 1), 255, np.uint8); tx.add('w', np.dstack([np.full((64, 64, 3), (110, 92, 74), np.uint8), z])); tx.add('l', np.dstack([leaf_tex(), z])); show(np.concatenate([w[0], l[0]]), np.concatenate([w[1], l[1]]), np.concatenate([w[2], l[2]]), np.concatenate([w[3], l[3] + len(w[0])]), np.r_[np.zeros(len(w[3]), int), np.ones(len(l[3]), int)], tx, 7, 6.4)
    s = saguaro(); tx = Textures(); tx.add('s', np.dstack([saguaro_tex(), np.full((256, 256, 1), 255, np.uint8)])); show(*s, np.zeros(len(s[3]), int), tx, 7.6, 7.2); print('joshua', len(w[3]), len(l[3]), 'saguaro', len(s[3]))
    cv2.imwrite(f"{S}/shots/extra.jpg", cv2.cvtColor(np.concatenate(out, 1), cv2.COLOR_RGB2BGR), [1, 88])
